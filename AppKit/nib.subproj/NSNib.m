/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import "NSCustomObject.h"
#import "NSIBObjectData.h"
#import "NSNibHelpConnector.h"
#import "UINibCoding.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSNib.h>
#import <AppKit/NSNibLoading.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSTableCornerView.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSProcessInfo.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSThread.h>
#import <objc/runtime.h>

NSString *const NSNibOwner = @"NSOwner";

/*
 * Real AppKit resolves a nib's named resources (NSCustomResource images,
 * sounds) against the bundle the nib was loaded from, not just the main
 * bundle.  Xcode's own windows live in nibs inside IDEKit.framework and friends,
 * so we remember the nib's path and publish its enclosing bundle in the thread
 * dictionary while it is being decoded.  NSCustomResource reads it back via
 * NSNibCurrentLoadingBundle().
 */
static char NSNibPathKey;
static NSString *const NSNibLoadingBundleKey = @"__NSNibLoadingBundle";

static NSBundle *NSNibBundleForPath(NSString *path) {
    NSString *dir = path;

    while ([dir length] > 1) {
        NSString *ext = [dir pathExtension];

        if ([ext isEqualToString: @"framework"] ||
            [ext isEqualToString: @"app"] || [ext isEqualToString: @"bundle"] ||
            [ext isEqualToString: @"plugin"] ||
            [ext isEqualToString: @"ideplugin"] ||
            [ext isEqualToString: @"xcplugin"] ||
            [ext isEqualToString: @"appex"])
        {
            NSBundle *bundle = [NSBundle bundleWithPath: dir];
            if (bundle != nil)
                return bundle;
        }
        dir = [dir stringByDeletingLastPathComponent];
    }
    return nil;
}

/*
 * A nib directory can have an archive per system version, named after the oldest
 * one that reads it (keyedobjects-101300.nib is for 10.13.0 and later), and
 * keyedobjects.nib for systems older than all of these.  Returns the archive for
 * the running system, or nil if the nib isn't keyed.
 */
static NSString *NSNibKeyedObjectsPath(NSString *directory) {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *plain = [directory stringByAppendingPathComponent: @"keyedobjects.nib"];
    NSOperatingSystemVersion system = [[NSProcessInfo processInfo] operatingSystemVersion];
    NSInteger running = system.majorVersion * 10000 + system.minorVersion * 100 + system.patchVersion;
    NSInteger bestVersion = 0, oldestVersion = NSIntegerMax;
    NSString *best = nil, *oldest = nil;

    for (NSString *name in [files contentsOfDirectoryAtPath: directory error: NULL]) {
        if (![name hasPrefix: @"keyedobjects-"] || ![name hasSuffix: @".nib"])
            continue;
        NSInteger version = [[name substringFromIndex: [@"keyedobjects-" length]] integerValue];
        if (version <= running && version > bestVersion) {
            bestVersion = version;
            best = name;
        }
        if (version < oldestVersion) {
            oldestVersion = version;
            oldest = name;
        }
    }

    if (best != nil)
        return [directory stringByAppendingPathComponent: best];
    if ([files fileExistsAtPath: plain])
        return plain;
    return oldest != nil ? [directory stringByAppendingPathComponent: oldest] : nil;
}

NSBundle *NSNibCurrentLoadingBundle(void) {
    return [[[NSThread currentThread] threadDictionary]
            objectForKey: NSNibLoadingBundleKey];
}
NSString *const NSNibTopLevelObjects = @"NSNibTopLevelObjects";

@implementation NSNib

- initWithCoder: (NSCoder *) coder {
    _allObjects = [NSMutableArray new];
    if ([coder allowsKeyedCoding]) {
        _data = [[coder decodeObjectForKey: @"NSNibFileData"] retain];

        // TODO: NSNibFileIsKeyed
        // NSNibFileUseParentBundle
        // NSNibFileBundleName
        // NSNibFileImages
        // NSNibFileSounds
    } else {
        NSString *bundleIdentifier;
        BOOL isKeyed;
        NSArray *imageBlobs, *soundBlobs;
        NSArray *images, *sounds;

        [coder decodeValuesOfObjCTypes: "@s@@@@@", &_data, &isKeyed,
                                        &bundleIdentifier, &images, &imageBlobs,
                                        &sounds, &soundBlobs];

        // TODO
        [imageBlobs release];
        [images release];
        [soundBlobs release];
        [sounds release];
    }

    return self;
}

- initWithContentsOfFile: (NSString *) path {

    NIBDEBUG(@"initWithContentsOfFile: %@", path);

    NSString *objects = path;
    BOOL isDirectory = NO;

    if (![[NSFileManager defaultManager] fileExistsAtPath: path
                                              isDirectory: &isDirectory]) {
        [self release];
        return nil;
    }
    if (isDirectory) {
        objects = NSNibKeyedObjectsPath(path);

        if (objects != nil)
            _flags._isKeyed = TRUE;
        else
            objects = [[path stringByAppendingPathComponent: @"objects"]
                    stringByAppendingPathExtension: @"nib"];
    } else {
        // FIXME: Should we try to infer keyed-ness form the file itself in this
        // case?
        _flags._isKeyed = TRUE;
    }

    if (!objects && !isDirectory) {
        objects = path; // assume new-style compiled xib
        _flags._isKeyed = TRUE;
    }

    if ((_data = [[NSData alloc] initWithContentsOfFile: objects]) == nil) {
        [self release];
        return nil;
    }

    _allObjects = [NSMutableArray new];
    objc_setAssociatedObject(self, &NSNibPathKey, path,
                             OBJC_ASSOCIATION_COPY);

    return self;
}

- initWithContentsOfURL: (NSURL *) url {

    NIBDEBUG(@"initWithContentsOfURL: %@", url);

    if (![url isFileURL]) {
        [self release];
        return nil;
    }

    return [self initWithContentsOfFile: [url path]];
}

- initWithNibNamed: (NSString *) name bundle: (NSBundle *) bundle {

    NIBDEBUG(@"initWithNibNamed: %@ bundle: %@", name, bundle);

    if (bundle == nil)
        bundle = [NSBundle mainBundle];

    NSString *path = [bundle pathForResource: name ofType: @"nib"];

    if (path == nil) {
        NSLog(@"%s: unable to init nib with name '%@'", __PRETTY_FUNCTION__,
              name);
        [self release];
        return nil;
    }

    return [self initWithContentsOfFile: path];
}

- (void) dealloc {
    [_data release];
    [_allObjects release];
    [super dealloc];
}

- unarchiver: (NSKeyedUnarchiver *) unarchiver didDecodeObject: object {
    if (object != nil)
        [_allObjects addObject: object];
    return object;
}

- (void) unarchiver: (NSKeyedUnarchiver *) unarchiver
        willReplaceObject: object
               withObject: replacement
{
    if (object != nil && replacement != nil) {
        NSUInteger index = [_allObjects indexOfObjectIdenticalTo: object];
        if (index != NSNotFound)
            [_allObjects replaceObjectAtIndex: index withObject: replacement];
    }
}

- (NSDictionary *) externalNameTable {
    return _nameTable;
}

- (BOOL) instantiateNibWithExternalNameTable: (NSDictionary *) nameTable {

    NIBDEBUG(@"instantiateNibWithExternalNameTable: %@", nameTable);

    NSIBObjectData *objectData;
    NSMutableDictionary *threadDict = [[NSThread currentThread] threadDictionary];
    id previousBundle = [[threadDict objectForKey: NSNibLoadingBundleKey] retain];
    NSBundle *nibBundle =
            NSNibBundleForPath(objc_getAssociatedObject(self, &NSNibPathKey));

    if (nibBundle != nil)
        [threadDict setObject: nibBundle forKey: NSNibLoadingBundleKey];

    @autoreleasepool {
        NSData *archiveData = _data;
        BOOL isNibArchive = NSIsNibArchive(archiveData);
        if (isNibArchive) {
            archiveData = NSKeyedArchiveFromNibArchive(archiveData);
            if (archiveData == nil) {
                NSLog(@"Unable to read NIBArchive data");
                if (previousBundle != nil)
                    [threadDict setObject: previousBundle
                                   forKey: NSNibLoadingBundleKey];
                else
                    [threadDict removeObjectForKey: NSNibLoadingBundleKey];
                [previousBundle release];
                return NO;
            }
        }
        _nameTable = [nameTable retain];

        NSCoder *unarchiver;
        int i, count;
        NSMenu *menu;
        NSArray *topLevelObjects;

        if (_flags._isKeyed || isNibArchive) {
            NSKeyedUnarchiver *keyed;
            unarchiver = keyed = [[[NSKeyedUnarchiver alloc]
                    initForReadingWithData: archiveData] autorelease];
            [keyed setDelegate: self];

            /*
            TO DO:
            - utf8 in the multinational panel
            - misaligned objects in boxes everywhere
            */
            [keyed setClass: [NSTableCornerView class]
                    forClassName: @"_NSCornerView"];
            [keyed setClass: [NSNibHelpConnector class]
                    forClassName: @"NSIBHelpConnector"];

            objectData = [keyed decodeObjectForKey: @"IB.objectdata"];
        } else {
            NSUnarchiver *unkeyed;
            unarchiver = unkeyed = [[[NSUnarchiver alloc]
                    initForReadingWithData: _data] autorelease];

            [unkeyed decodeClassName: @"_NSCornerView"
                         asClassName: @"NSTableCornerView"];
            [unkeyed decodeClassName: @"NSIBHelpConnector"
                         asClassName: @"NSNibHelpConnector"];

            objectData = [unkeyed decodeObject];
        }

        if (objectData == nil) {
            [_nameTable release];
            _nameTable = nil;
            if (previousBundle != nil)
                [threadDict setObject: previousBundle
                               forKey: NSNibLoadingBundleKey];
            else
                [threadDict removeObjectForKey: NSNibLoadingBundleKey];
            [previousBundle release];
            return NO;
        }

        [objectData buildConnectionsWithNameTable: _nameTable];
        if ((menu = [objectData mainMenu]) != nil) {
            // Rename the first item to have the application name.
            if ([menu numberOfItems] > 0) {
                NSMenuItem *firstItem = [menu itemAtIndex: 0];
                NSString *appName = [[NSBundle mainBundle]
                        objectForInfoDictionaryKey: (NSString *)
                                                            kCFBundleNameKey];
                [firstItem setTitle: appName];
            }
            [NSApp setMainMenu: menu];
        }

        topLevelObjects = [objectData topLevelObjects];

        // Top-level objects are always retained - this echoes observed Cocoa
        // behaviour
        [topLevelObjects makeObjectsPerformSelector: @selector(retain)];

        // if external table contains a mutable array for key
        // NSNibTopLevelObjects, then this array also retains all top-level
        // objects,
        if ([_nameTable objectForKey: NSNibTopLevelObjects]) {
            [[_nameTable objectForKey: NSNibTopLevelObjects]
                    setArray: topLevelObjects];
        }

        // We do not need to add the objects from nameTable to allObjects as
        // they get put into the uid->object table already Do we send
        // awakeFromNib to objects in the nameTable *not* present in the nib ?

        count = [_allObjects count];

        for (i = 0; i < count; i++) {
            id object = [_allObjects objectAtIndex: i];

            if ([object respondsToSelector: @selector(awakeFromNib)])
                [object awakeFromNib];
        }

        for (i = 0; i < count; i++) {
            id object = [_allObjects objectAtIndex: i];

            if ([object respondsToSelector: @selector(postAwakeFromNib)])
                [object performSelector: @selector(postAwakeFromNib)];
        }

        [[objectData visibleWindows]
                makeObjectsPerformSelector: @selector(makeKeyAndOrderFront:)
                                withObject: nil];

        [_nameTable release];
        _nameTable = nil;
    }

    if (previousBundle != nil)
        [threadDict setObject: previousBundle forKey: NSNibLoadingBundleKey];
    else
        [threadDict removeObjectForKey: NSNibLoadingBundleKey];
    [previousBundle release];

    return (objectData != nil);
}

- (BOOL) instantiateNibWithOwner: owner topLevelObjects: (NSArray **) objects {

    NIBDEBUG(@"instantiateNibWithOwner: %@ topLevelObjects: ", owner);

    NSMutableArray *topLevelObjects =
            (objects != NULL ? [[NSMutableArray alloc] init] : nil);
    // The owner may be nil (NSCollectionView instantiates item nibs without
    // one); a nil first value would end -dictionaryWithObjectsAndKeys: early
    // and drop the top-level objects array.
    NSMutableDictionary *nameTable = [NSMutableDictionary dictionary];
    if (owner != nil)
        [nameTable setObject: owner forKey: NSNibOwner];
    if (topLevelObjects != nil)
        [nameTable setObject: topLevelObjects forKey: NSNibTopLevelObjects];
    BOOL result = [self instantiateNibWithExternalNameTable: nameTable];

    if (objects != NULL) {
        if (result)
            *objects = [NSArray arrayWithArray: topLevelObjects];
        [topLevelObjects release];
    }

    return result;
}

- (BOOL) instantiateWithOwner: (id) owner
              topLevelObjects: (NSArray **) objects
{
    NSArray *loaded = nil;
    BOOL result = [self instantiateNibWithOwner: owner topLevelObjects: &loaded];

    if (objects != NULL)
        *objects = result ? loaded : nil;

    return result;
}

@end
