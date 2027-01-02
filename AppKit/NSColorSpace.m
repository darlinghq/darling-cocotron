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

#import <AppKit/NSColorSpace.h>
#import <ColorSync/ColorSync.h>
#import <objc/runtime.h>
#import <Foundation/NSRaise.h>
#import <dispatch/dispatch.h>
#include <pthread.h>

// not sure where these belong
NSString *const _NSColorCoreUICatalogMainBundleID =
        @"_NSColorCoreUICatalogMainBundleID";
NSString *const _NSColorCoreUICatalogNamePrefix =
        @"_NSColorCoreUICatalogNamePrefix";

@implementation NSColorSpace

+ (NSColorSpace *) displayP3ColorSpace {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    if (space == NULL)
        return nil;
    NSColorSpace *result =
            [[[self alloc] initWithCGColorSpace: space] autorelease];
    CGColorSpaceRelease(space);
    return result;
}

+ (NSColorSpace *) sRGBColorSpace {
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    NSColorSpace *colorSpace =
            [[[self alloc] initWithCGColorSpace: srgb] autorelease];
    CGColorSpaceRelease(srgb);
    return colorSpace;
}

+ (NSColorSpace *) extendedSRGBColorSpace {
    static NSColorSpace *shared = nil;
    static BOOL made;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

    // made once, by the class first asked
    pthread_mutex_lock(&lock);
    if (!made) {
      made = YES;
      CGColorSpaceRef space =
              CGColorSpaceCreateWithName(kCGColorSpaceExtendedSRGB);
      if (space != NULL) {
          shared = [[self alloc] initWithCGColorSpace: space];
          CGColorSpaceRelease(space);
      }
    }
    pthread_mutex_unlock(&lock);
    return shared;
}

// The generic spaces fall back to sRGB / device gray if the named space cannot be created.
+ (NSColorSpace *) genericRGBColorSpace {
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceGenericRGB);
    if (rgb == NULL)
        return [self sRGBColorSpace];

    NSColorSpace *result =
            [[[self alloc] initWithCGColorSpace: rgb] autorelease];
    CGColorSpaceRelease(rgb);
    return result;
}

+ (NSColorSpace *) genericGrayColorSpace {
    CGColorSpaceRef gray = CGColorSpaceCreateWithName(kCGColorSpaceGenericGray);
    if (gray == NULL)
        gray = CGColorSpaceCreateDeviceGray();
    NSColorSpace *result =
            [[[self alloc] initWithCGColorSpace: gray] autorelease];
    CGColorSpaceRelease(gray);
    return result;
}

+ (NSColorSpace *) genericGamma22GrayColorSpace {
    CGColorSpaceRef gray =
            CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2);
    if (gray == NULL)
        return [self genericGrayColorSpace];

    NSColorSpace *result =
            [[[self alloc] initWithCGColorSpace: gray] autorelease];
    CGColorSpaceRelease(gray);
    return result;
}

+ (NSColorSpace *) deviceRGBColorSpace {
    CGColorSpaceRef device = CGColorSpaceCreateDeviceRGB();
    NSColorSpace *result =
            [[[self alloc] initWithCGColorSpace: device] autorelease];

    CGColorSpaceRelease(device);

    return result;
}

+ (NSColorSpace *) deviceGrayColorSpace {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceGray();
    NSColorSpace *result =
            [[[self alloc] initWithCGColorSpace: space] autorelease];
    CGColorSpaceRelease(space);
    return result;
}

+ (NSColorSpace *) deviceCMYKColorSpace {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceCMYK();
    NSColorSpace *result =
            [[[self alloc] initWithCGColorSpace: space] autorelease];
    CGColorSpaceRelease(space);
    return result;
}

+ (NSColorSpace *) _colorSpaceWithCGName: (CFStringRef) name {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(name);
    if (space == NULL)
        return nil;
    NSColorSpace *result =
            [[[self alloc] initWithCGColorSpace: space] autorelease];
    CGColorSpaceRelease(space);
    return result;
}

+ (NSColorSpace *) genericCMYKColorSpace {
    return [self _colorSpaceWithCGName: kCGColorSpaceGenericCMYK];
}

+ (NSColorSpace *) adobeRGB1998ColorSpace {
    return [self _colorSpaceWithCGName: kCGColorSpaceAdobeRGB1998];
}

+ (NSColorSpace *) extendedGenericGamma22GrayColorSpace {
    return [self _colorSpaceWithCGName: kCGColorSpaceExtendedGray];
}

static NSComparisonResult compareColorSpaceNames(id left, id right, void *context) {
    return [[left localizedName] caseInsensitiveCompare: [right localizedName]];
}

// The spaces of this class that CoreGraphics can create, by name; all of them for an unknown model. The extended ones are
// not listed, as on macOS 10.14.4 and 26.7.3, where the spaces of the installed profiles are listed too.
+ (NSArray *) availableColorSpacesWithModel: (NSColorSpaceModel) model {
    SEL factories[] = {@selector(sRGBColorSpace), @selector(genericRGBColorSpace),
        @selector(deviceRGBColorSpace), @selector(displayP3ColorSpace),
        @selector(adobeRGB1998ColorSpace), @selector(genericGrayColorSpace), @selector(genericGamma22GrayColorSpace),
        @selector(deviceGrayColorSpace), @selector(genericCMYKColorSpace), @selector(deviceCMYKColorSpace)};
    NSMutableArray *spaces = [NSMutableArray array];
    for (size_t i = 0; i < sizeof factories / sizeof factories[0]; i++) {
        NSColorSpace *space = [self performSelector: factories[i]];
        if (space != nil && (model == NSColorSpaceModelUnknown || [space colorSpaceModel] == model) && ![spaces containsObject: space])
            [spaces addObject: space];
    }
    return [spaces sortedArrayUsingFunction: compareColorSpaceNames context: NULL];
}

static char colorSyncProfileKey;

- (instancetype) initWithColorSyncProfile: (void *) profile {
    CFDataRef data = profile != NULL ? ColorSyncProfileCopyData((ColorSyncProfileRef)profile, NULL) : NULL;
    self = [self initWithICCProfileData: (NSData *)data];
    if (data != NULL)
        CFRelease(data);
    if (self != nil)
        objc_setAssociatedObject(self, &colorSyncProfileKey, (id)profile, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return self;
}

- (void *) colorSyncProfile {
    ColorSyncProfileRef profile;
    @synchronized (self) {
        profile = (ColorSyncProfileRef)objc_getAssociatedObject(self, &colorSyncProfileKey);
        if (profile == NULL) {
            NSData *data = [self ICCProfileData];
            profile = data != nil ? ColorSyncProfileCreate((CFDataRef)data, NULL) : NULL;
            if (profile != NULL) {
                objc_setAssociatedObject(self, &colorSyncProfileKey, (id)profile, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                CFRelease(profile);
            }
        }
    }
    return profile;
}

- initWithCGColorSpace: (CGColorSpaceRef) cgColorSpace {
    _cgColorSpace = CGColorSpaceRetain(cgColorSpace);
    return self;
}

- (void) dealloc {
    CGColorSpaceRelease(_cgColorSpace);
    [super dealloc];
}

- (CGColorSpaceRef) CGColorSpace {
    return _cgColorSpace;
}

- (NSColorSpaceModel) colorSpaceModel {
    switch (CGColorSpaceGetModel(_cgColorSpace)) {
    case kCGColorSpaceModelMonochrome:
        return NSColorSpaceModelGray;
    case kCGColorSpaceModelRGB:
        return NSColorSpaceModelRGB;
    case kCGColorSpaceModelCMYK:
        return NSColorSpaceModelCMYK;
    case kCGColorSpaceModelLab:
        return NSColorSpaceModelLAB;
    case kCGColorSpaceModelDeviceN:
        return NSColorSpaceModelDeviceN;
    case kCGColorSpaceModelIndexed:
        return NSColorSpaceModelIndexed;
    case kCGColorSpaceModelPattern:
        return NSColorSpaceModelPatterned;
    default:
        return NSColorSpaceModelUnknown;
    }
}

// An indexed space reports the components of its base space, as CGColorSpaceGetNumberOfComponents does.
- (NSInteger) numberOfColorComponents {
    return (NSInteger) CGColorSpaceGetNumberOfComponents(_cgColorSpace);
}

- (nullable instancetype) initWithICCProfileData: (NSData *) iccData {
    CGColorSpaceRef space = iccData != nil ? CGColorSpaceCreateWithICCProfile((CFDataRef) iccData) : NULL;
    if (space == NULL) {
        [self release];
        return nil;
    }
    self = [self initWithCGColorSpace: space];
    CGColorSpaceRelease(space);
    return self;
}

// Only sRGB is archived so far: NSID 7, as in an archive made on macOS 26.7.3.
enum { NSColorSpaceArchiveSRGB = 7 };

+ (BOOL) supportsSecureCoding {
    return YES;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding] || ![self isEqual: [NSColorSpace sRGBColorSpace]])
        [NSException raise: NSInvalidArgumentException format: @"%@ cannot be encoded", self];
    [coder encodeInt: NSColorSpaceArchiveSRGB forKey: @"NSID"];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    BOOL isSRGB = [coder allowsKeyedCoding] && [coder decodeIntForKey: @"NSID"] == NSColorSpaceArchiveSRGB;
    [self release];
    return isSRGB ? [[NSColorSpace sRGBColorSpace] retain] : nil;
}

- (NSData *) ICCProfileData {
    return [(NSData *) CGColorSpaceCopyICCData(_cgColorSpace) autorelease];
}

// Equality and hash are those of the CoreGraphics space, so the same space reached through NSColorSpace or through
// a bitmap's CGImage compares equal.
- (BOOL) isEqual: (id) other {
    if (other == self)
        return YES;
    if (![other isKindOfClass: [NSColorSpace class]])
        return NO;
    CGColorSpaceRef otherSpace = [(NSColorSpace *) other CGColorSpace];
    if (otherSpace == _cgColorSpace)
        return YES;
    return otherSpace != NULL && _cgColorSpace != NULL && CFEqual(_cgColorSpace, otherSpace);
}

- (NSUInteger) hash {
    return _cgColorSpace != NULL ? (NSUInteger) CFHash(_cgColorSpace) : 0;
}

// The name macOS shows for the space (its profile description). Only the named spaces of this class
// are told apart; any other space gets the name of its model.
- (NSString *) localizedName {
    struct {
        CFStringRef creator;
        NSString *name;
    } named[] = {
        { kCGColorSpaceSRGB, @"sRGB IEC61966-2.1" },
        { kCGColorSpaceDisplayP3, @"Display P3" },
        { kCGColorSpaceGenericRGB, @"Generic RGB Profile" },
        { kCGColorSpaceGenericGray, @"Generic Gray Profile" },
        { kCGColorSpaceGenericGrayGamma2_2, @"Generic Gray Gamma 2.2 Profile" },
    };
    for (size_t i = 0; i < sizeof(named) / sizeof(named[0]); i++) {
        CGColorSpaceRef space = CGColorSpaceCreateWithName(named[i].creator);
        BOOL same = space != NULL && CFEqual(space, _cgColorSpace);
        CGColorSpaceRelease(space);
        if (same)
            return named[i].name;
    }
    switch (CGColorSpaceGetModel(_cgColorSpace)) {
    case kCGColorSpaceModelMonochrome:
        return @"Gray";
    case kCGColorSpaceModelRGB:
        return @"RGB";
    case kCGColorSpaceModelCMYK:
        return @"CMYK";
    default:
        return @"Color Space";
    }
}

@end

NSString* _NSColorSpaceNameFromNum(void) {
    NSUnimplementedFunction();
    return nil;
};
