/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */
#import <AppKit/NSNib.h>
#import <AppKit/NSNibLoading.h>
#import <AppKit/NSRaise.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSString.h>
#import <dispatch/dispatch.h>
#include <pthread.h>

static NSMutableArray<NSBundle *> *nibLoadingBundles;
static pthread_once_t _nibLoadingBundlesOnce = PTHREAD_ONCE_INIT;

static void _nibLoadingBundlesInit(void) {
  nibLoadingBundles = [[NSMutableArray alloc] init];
}

static NSMutableArray<NSBundle *> *_nibLoadingBundles(void) {
    pthread_once(&_nibLoadingBundlesOnce, _nibLoadingBundlesInit);

    return nibLoadingBundles;
}

static NSMutableArray<NSString *> *nibPaths;
static pthread_once_t _nibPathsOnce = PTHREAD_ONCE_INIT;

static void _nibPathsInit(void) {
  nibPaths = [[NSMutableArray alloc] init];
}

static NSMutableArray<NSString *> *_nibPaths(void) {
    pthread_once(&_nibPathsOnce, _nibPathsInit);

    return nibPaths;
}

// The bundle that holds the nib at path: the one above the closest "Resources" directory (above
// "Contents" too, for a bundle with a contents directory). A nib outside any bundle belongs to the
// main bundle.
static NSBundle *_bundleOfNibPath(NSString *path) {
    NSString *directory = [path stringByDeletingLastPathComponent];

    while ([directory length] > 1) {
        if ([[directory lastPathComponent] isEqualToString: @"Resources"]) {
            NSString *root = [directory stringByDeletingLastPathComponent];

            if ([[root lastPathComponent] isEqualToString: @"Contents"])
                root = [root stringByDeletingLastPathComponent];
            return [NSBundle bundleWithPath: root] ?: [NSBundle mainBundle];
        }
        directory = [directory stringByDeletingLastPathComponent];
    }
    return [NSBundle mainBundle];
}

@interface NSNib (NSNibLoadingPrivate)
- (id) initWithContentsOfFile: (NSString *) path;
@end

@implementation NSObject (NSNibLoading)

- (void) awakeFromNib {
    // do nothing
}

@end
@interface NSBundle (NSNibLoadingPrivate)
- (BOOL) _loadNibAtPath: (NSString *) path
        externalNameTable: (NSDictionary *) nameTable
                 withZone: (NSZone *) zone;
@end

@implementation NSBundle (NSNibLoading)

+ (BOOL) loadNibFile: (NSString *) path
        externalNameTable: (NSDictionary *) nameTable
                 withZone: (NSZone *) zone
{

    NIBDEBUG(@"+ loadNibFile: '%@' externalNameTable: withZone:", path);

    if (path == nil)
        return NO;

    [NSBundle pushNibPath: path];
    [NSBundle pushNibLoadingBundle: _bundleOfNibPath(path)];

    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    BOOL result = NO;

    @try {
        NSNib *nib = [[[NSNib allocWithZone: zone] initWithContentsOfFile: path]
                autorelease];

        result = [nib instantiateNibWithExternalNameTable: nameTable];
    } @finally {
        [NSBundle popNibPath];
        [NSBundle popNibLoadingBundle];
    }
    // Not in the @finally: on an exception the pool stays, as before, since releasing it could free
    // the exception in flight on the legacy runtime.
    [pool release];

    return result;
}

+ (BOOL) loadNibNamed: (NSString *) name owner: owner {
    NIBDEBUG(@"+ loadNibNamed: '%@'", name);

    NSDictionary *nameTable = [NSDictionary dictionaryWithObject: owner
                                                          forKey: NSNibOwner];
    NSBundle *bundle = [NSBundle bundleForClass: [owner class]];
    return [bundle loadNibFile: name
             externalNameTable: nameTable
                      withZone: NSDefaultMallocZone()];
}

- (BOOL) loadNibFile: (NSString *) fileName
        externalNameTable: (NSDictionary *) nameTable
                 withZone: (NSZone *) zone
{
    NIBDEBUG(@"- loadNibNamed: '%@' externalNameTable: withZone:", fileName);

    if (fileName == nil)
        return NO;

    // Like on macOS, the argument names a nib resource of the bundle, with or without its
    // extension; a full path is not looked up as a file and names no nib.
    NSString *name = [fileName stringByDeletingPathExtension];

    NSString *path = [self pathForResource: name ofType: @"nib"];
    if (path == nil)
        path = [[NSBundle mainBundle] pathForResource: name ofType: @"nib"];

    return [self _loadNibAtPath: path externalNameTable: nameTable withZone: zone];
}

- (BOOL) _loadNibAtPath: (NSString *) path
        externalNameTable: (NSDictionary *) nameTable
                 withZone: (NSZone *) zone
{
    // A nib that cannot be found is a failed load, not a nil entry on the nib-path stack.
    if (path == nil)
        return NO;

    [NSBundle pushNibPath: path];
    [NSBundle pushNibLoadingBundle: self];

    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSNib *nib = [[[NSNib allocWithZone: zone] initWithContentsOfFile: path]
            autorelease];

    BOOL result = [nib instantiateNibWithExternalNameTable: nameTable];
    [pool release];

    [NSBundle popNibPath];
    [NSBundle popNibLoadingBundle];

    return result;
}

- (BOOL) loadNibNamed: (NSString *) name
                  owner: (id) owner
        topLevelObjects: (NSArray **) topLevelObjects
{
    NSString *path = [self pathForResource: name ofType: @"nib"];
    if (path == nil)
        return NO;

    [NSBundle pushNibPath: path];
    [NSBundle pushNibLoadingBundle: self];

    NSNib *nib = [[NSNib alloc] initWithNibNamed: name bundle: self];
    BOOL res = [nib instantiateWithOwner: owner
                         topLevelObjects: topLevelObjects];
    [nib release];

    [NSBundle popNibPath];
    [NSBundle popNibLoadingBundle];

    return res;
}

@end

@implementation NSBundle (UINSBundleLocalizableStringAdditions)
+ (id) currentNibLoadingBundle {
    return [_nibLoadingBundles() lastObject];
}

+ (void) popNibLoadingBundle {
    [_nibLoadingBundles() removeLastObject];
}

+ (void) pushNibLoadingBundle: (id) bundle {
    [_nibLoadingBundles() addObject: bundle];
}

+ (id) currentStringsTableName {
    // TODO
    return nil;
}

+ (id) currentNibPath {
    return [_nibPaths() lastObject];
}

+ (void) popNibPath {
    [_nibPaths() removeLastObject];
}

+ (void) pushNibPath: (id) path {
    [_nibPaths() addObject: path];
}

+ (BOOL) _loadNibFile: (id) file
        externalNameTable: (id) tableName
                  options: (id) options
                 withZone: (struct _NSZone *) zone
{
    // TODO: work with options
    return [NSBundle loadNibFile: file
               externalNameTable: tableName
                        withZone: zone];
}

- (BOOL) loadNibFile: (id) file
        externalNameTable: (id) tableName
                  options: (id) options
                 withZone: (struct _NSZone *) zone
{
    // TODO: work with options
    return [self loadNibFile: file externalNameTable: tableName withZone: zone];
}
@end
