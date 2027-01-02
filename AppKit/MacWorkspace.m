#import "MacWorkspace.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSRunningApplication.h>
#import <AppKit/NSWorkspace+Private.h>
#import <AppKit/NSRaise.h>
#import "NSWorkspaceVolumeEvents.h"
#include <LaunchServices/LaunchServices.h>
#include <LaunchServices/LaunchServicesPriv.h>
// The ppc slice does not use DiskArbitration: Darling's client talks to diskarbitrationd over XPC with libdispatch
// and Blocks, none of which Mac OS X 10.4 and 10.5 had, and AppKit uses it only to eject volumes and to post volume
// notifications. There volumes are not ejected and no volume notifications are posted.
#ifndef __ppc__
#include <DiskArbitration/DiskArbitration.h>
#endif /* __ppc__ */
#include <CarbonCore/MacErrors.h>
#include <stdlib.h>
#include <dispatch/dispatch.h>
// UniformTypeIdentifiers (macOS 11) is not in the ppc slice, which finds types through LaunchServices' functions.
#ifndef __ppc__
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#endif /* __ppc__ */
#include <string.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <errno.h>
#include <sys/xattr.h>
#include <unistd.h>
#include <pthread.h>
#include <dlfcn.h>
#include "darling-ustring.h"

@interface NSRunningApplication (Launch)
+ (NSRunningApplication *) _applicationWithLaunchedProcess: (pid_t) pid;
@end

static NSCache *_workspaceIconCache;

static pthread_once_t WorkspaceIconCacheOnce = PTHREAD_ONCE_INIT;

static void WorkspaceIconCacheInit(void) {
    _workspaceIconCache = [[NSCache alloc] init];
}

static NSCache *WorkspaceIconCache(void) {
    pthread_once(&WorkspaceIconCacheOnce, WorkspaceIconCacheInit);
    return _workspaceIconCache;
}

static NSImage *ImageFromIconFile(NSString *file) {
    NSImage *icon = nil;
    @try {
        icon = [[[NSImage alloc] initWithContentsOfFile: file] autorelease];
    } @catch (NSException *exception) {
        icon = nil;
    }
    if (icon != nil && (icon.size.width <= 0.0 || icon.size.height <= 0.0))
        icon = nil;
    return icon;
}

static NSImage *ImageFromIcnsData(NSData *data) {
    if (data == nil)
        return nil;

    const unsigned char *bytes = (const unsigned char *)[data bytes];
    NSUInteger length = [data length];
    uint32_t declaredLength = (length >= 8)
            ? (((uint32_t)bytes[4] << 24) | ((uint32_t)bytes[5] << 16) |
               ((uint32_t)bytes[6] << 8) | bytes[7])
            : 0;

    if (length < 8 || memcmp(bytes, "icns", 4) != 0 ||
        declaredLength < 8 || declaredLength > length)
        return nil;

    NSImage *best = nil;
    CGFloat bestArea = 0.0;
    NSUInteger offset = 8;
    while (offset + 8 <= declaredLength) {
        uint32_t chunkLength = ((uint32_t)bytes[offset + 4] << 24) |
                ((uint32_t)bytes[offset + 5] << 16) |
                ((uint32_t)bytes[offset + 6] << 8) | bytes[offset + 7];
        if (chunkLength < 8 || chunkLength > declaredLength - offset)
            break;

        BOOL pngChunk = (memcmp(bytes + offset, "ic13", 4) == 0 ||
                         memcmp(bytes + offset, "ic12", 4) == 0 ||
                         memcmp(bytes + offset, "ic11", 4) == 0 ||
                         memcmp(bytes + offset, "ic10", 4) == 0 ||
                         memcmp(bytes + offset, "ic09", 4) == 0 ||
                         memcmp(bytes + offset, "ic08", 4) == 0 ||
                         memcmp(bytes + offset, "ic07", 4) == 0);
        if (pngChunk && chunkLength > 8) {
            NSData *payload =
                    [data subdataWithRange: NSMakeRange(offset + 8, chunkLength - 8)];
            if (payload.length >= 8 &&
                memcmp([payload bytes], "\x89PNG\r\n\x1a\n", 8) == 0) {
                NSImage *candidate = nil;
                @try {
                    candidate = [[[NSImage alloc] initWithData: payload] autorelease];
                } @catch (NSException *exception) {
                    candidate = nil;
                }
                CGFloat area = (candidate != nil)
                        ? candidate.size.width * candidate.size.height : 0.0;
                if (candidate != nil && area > bestArea) {
                    best = candidate;
                    bestArea = area;
                }
            }
        }
        offset += chunkLength;
    }
    return best;
}

static NSImage *ImageFromIcnsFile(NSString *file) {
    return ImageFromIcnsData([NSData dataWithContentsOfFile: file]);
}

// Custom icons. An item's custom icon is an 'icns' resource (ID -16455) in its resource fork, and the
// Finder flag kHasCustomIcon is set in its FinderInfo. A folder cannot hold a resource fork of its own, so
// the resource fork is on an invisible file named "Icon\r" inside it, and only the flag is on the folder.
static NSString *const kFinderInfoName = @"com.apple.FinderInfo";
static NSString *const kResourceForkName = @"com.apple.ResourceFork";
static const uint16_t kHasCustomIconFlag = 0x0400;
static const uint16_t kIsInvisibleFlag = 0x4000;
static const int16_t kCustomIconResourceID = -16455;
static const NSUInteger kFinderInfoLength = 32;
static const NSUInteger kResourceForkHeaderLength = 256;
static const NSUInteger kResourceMapLength = 50;

static NSString *CustomIconFilePath(NSString *folder) {
    return [folder stringByAppendingPathComponent: @"Icon\r"];
}

static NSData *CopyXattr(NSString *path, NSString *name) {
    const char *fsPath = [path fileSystemRepresentation];
    ssize_t length = getxattr(fsPath, [name UTF8String], NULL, 0, 0, 0);
    if (length < 0)
        return nil;
    NSMutableData *data = [NSMutableData dataWithLength: (NSUInteger)length];
    if (length > 0 && getxattr(fsPath, [name UTF8String], [data mutableBytes], (size_t)length, 0, 0) != length)
        return nil;
    return data;
}

static BOOL SetXattr(NSString *path, NSString *name, NSData *data) {
    return setxattr([path fileSystemRepresentation], [name UTF8String], [data bytes], [data length], 0, 0) == 0;
}

static BOOL RemoveXattr(NSString *path, NSString *name) {
    return removexattr([path fileSystemRepresentation], [name UTF8String], 0) == 0 || errno == ENOATTR;
}

static uint32_t ReadBE32(const unsigned char *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static void WriteBE32(unsigned char *p, uint32_t v) {
    p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v;
}

static uint16_t FinderFlags(NSData *finderInfo) {
    if ([finderInfo length] < kFinderInfoLength)
        return 0;
    const unsigned char *b = [finderInfo bytes];
    return (uint16_t)((b[8] << 8) | b[9]);
}

// Returns FinderInfo with the Finder flags changed; the other bytes are kept. Nil when nothing is left set.
static NSData *FinderInfoWithFlags(NSData *finderInfo, uint16_t set, uint16_t clear) {
    NSMutableData *info = [NSMutableData dataWithLength: kFinderInfoLength];
    if ([finderInfo length] == kFinderInfoLength)
        [info setData: finderInfo];
    unsigned char *b = [info mutableBytes];
    uint16_t flags = (uint16_t)(((b[8] << 8) | b[9]) & ~clear) | set;
    b[8] = flags >> 8;
    b[9] = flags & 0xff;
    for (NSUInteger i = 0; i < kFinderInfoLength; i++)
        if (b[i] != 0)
            return info;
    return nil;
}

// A resource fork that holds just the custom icon: the 256 byte header area, the length-prefixed icns data,
// and a resource map with one 'icns' resource.
static NSData *ResourceForkForIcns(NSData *icns) {
    uint32_t dataLength = (uint32_t)([icns length] + 4);
    uint32_t mapOffset = (uint32_t)kResourceForkHeaderLength + dataLength;
    NSMutableData *fork = [NSMutableData dataWithLength: mapOffset + kResourceMapLength];
    unsigned char *b = [fork mutableBytes];

    WriteBE32(b, (uint32_t)kResourceForkHeaderLength);
    WriteBE32(b + 4, mapOffset);
    WriteBE32(b + 8, dataLength);
    WriteBE32(b + 12, (uint32_t)kResourceMapLength);
    WriteBE32(b + kResourceForkHeaderLength, (uint32_t)[icns length]);
    memcpy(b + kResourceForkHeaderLength + 4, [icns bytes], [icns length]);

    unsigned char *map = b + mapOffset;
    memcpy(map, b, 16);
    map[24] = 0; map[25] = 28;           // offset of the type list
    map[26] = 0; map[27] = 50;           // offset of the name list
    unsigned char *types = map + 28;
    types[0] = 0; types[1] = 0;          // one type
    memcpy(types + 2, "icns", 4);
    types[6] = 0; types[7] = 0;          // one resource of that type
    types[8] = 0; types[9] = 10;         // offset of its reference list
    types[10] = (unsigned char)((uint16_t)kCustomIconResourceID >> 8);
    types[11] = (unsigned char)((uint16_t)kCustomIconResourceID & 0xff);
    types[12] = 0xff; types[13] = 0xff;  // no name
    return fork;
}

// The 'icns' resource of a resource fork, preferring the custom icon ID. Nil if there is none.
static NSData *IcnsFromResourceFork(NSData *fork) {
    const unsigned char *b = [fork bytes];
    NSUInteger length = [fork length];
    if (length < kResourceForkHeaderLength + 30)
        return nil;

    uint32_t dataOffset = ReadBE32(b), mapOffset = ReadBE32(b + 4), dataLength = ReadBE32(b + 8), mapLength = ReadBE32(b + 12);
    if ((uint64_t)mapOffset + mapLength > length || (uint64_t)dataOffset + dataLength > length || mapLength < 30)
        return nil;

    const unsigned char *map = b + mapOffset;
    uint32_t typeListOffset = (map[24] << 8) | map[25];
    if (typeListOffset + 2 > mapLength)
        return nil;
    const unsigned char *types = map + typeListOffset;
    uint32_t typeCount = (uint32_t)(((types[0] << 8) | types[1]) + 1) & 0xffff;

    NSData *found = nil;
    for (uint32_t t = 0; t < typeCount; t++) {
        if (typeListOffset + 2 + (t + 1) * 8 > mapLength)
            return found;
        const unsigned char *type = types + 2 + t * 8;
        if (memcmp(type, "icns", 4) != 0)
            continue;
        uint32_t count = (uint32_t)(((type[4] << 8) | type[5]) + 1) & 0xffff;
        uint32_t refOffset = typeListOffset + ((type[6] << 8) | type[7]);
        for (uint32_t r = 0; r < count; r++) {
            if (refOffset + (r + 1) * 12 > mapLength)
                break;
            const unsigned char *ref = map + refOffset + r * 12;
            int16_t resourceID = (int16_t)((ref[0] << 8) | ref[1]);
            uint32_t offset = ((uint32_t)ref[5] << 16) | ((uint32_t)ref[6] << 8) | ref[7];
            if ((uint64_t)offset + 4 > dataLength)
                continue;
            uint32_t size = ReadBE32(b + dataOffset + offset);
            if ((uint64_t)offset + 4 + size > dataLength)
                continue;
            found = [NSData dataWithBytes: b + dataOffset + offset + 4 length: size];
            if (resourceID == kCustomIconResourceID)
                return found;
        }
    }
    return found;
}

static NSImage *CustomIconForPath(NSString *path, BOOL isDirectory) {
    if ((FinderFlags(CopyXattr(path, kFinderInfoName)) & kHasCustomIconFlag) == 0)
        return nil;
    NSData *fork = CopyXattr(isDirectory ? CustomIconFilePath(path) : path, kResourceForkName);
    NSData *icns = fork != nil ? IcnsFromResourceFork(fork) : nil;
    if (icns == nil)
        return nil;
    NSImage *icon = ImageFromIcnsData(icns);
    return icon;
}

// The PNG elements of an icns file for the image, smallest first. Each element is scaled to fit its
// pixel size.
static NSArray *IcnsElementsForImage(NSImage *image) {
    static const struct { const char *type; NSInteger pixels; } elements[] = {
        { "ic11", 32 }, { "ic12", 64 }, { "ic07", 128 }, { "ic08", 256 }, { "ic09", 512 },
    };
    NSMutableArray *result = [NSMutableArray array];

    for (size_t i = 0; i < sizeof(elements) / sizeof(elements[0]); i++) {
        NSInteger pixels = elements[i].pixels;
        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
                initWithBitmapDataPlanes: NULL pixelsWide: pixels pixelsHigh: pixels bitsPerSample: 8
                         samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
                             bytesPerRow: 0 bitsPerPixel: 32] autorelease];
        NSGraphicsContext *context = rep != nil ? [NSGraphicsContext graphicsContextWithBitmapImageRep: rep] : nil;
        if (context == nil)
            return nil;

        NSSize size = [image size];
        CGFloat scale = MIN((CGFloat)pixels / size.width, (CGFloat)pixels / size.height);
        NSRect target = NSMakeRect(((CGFloat)pixels - size.width * scale) / 2.0, ((CGFloat)pixels - size.height * scale) / 2.0,
                size.width * scale, size.height * scale);

        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: context];
        [image drawInRect: target fromRect: NSZeroRect operation: NSCompositingOperationSourceOver fraction: 1.0];
        [context flushGraphics];
        [NSGraphicsContext restoreGraphicsState];

        NSData *png = [rep representationUsingType: NSPNGFileType properties: [NSDictionary dictionary]];
        if ([png length] == 0)
            return nil;
        NSMutableData *element = [NSMutableData dataWithCapacity: [png length] + 8];
        unsigned char header[8];
        memcpy(header, elements[i].type, 4);
        WriteBE32(header + 4, (uint32_t)([png length] + 8));
        [element appendBytes: header length: 8];
        [element appendData: png];
        [result addObject: element];
    }
    return result;
}

static NSData *IcnsDataFromElements(NSArray *elements, NSUInteger count) {
    NSMutableData *icns = [NSMutableData data];
    unsigned char header[8] = { 'i', 'c', 'n', 's' };
    NSUInteger total = 8;

    for (NSUInteger i = 0; i < count; i++)
        total += [[elements objectAtIndex: i] length];
    WriteBE32(header + 4, (uint32_t)total);
    [icns appendBytes: header length: 8];
    for (NSUInteger i = 0; i < count; i++)
        [icns appendData: [elements objectAtIndex: i]];
    return icns;
}

// Stores the icns data as the resource fork of path. The filesystem limits the size of an extended
// attribute, so when the fork does not fit, the largest elements are left out until it does.
static BOOL SetIcnsResourceFork(NSString *path, NSArray *elements) {
    for (NSUInteger count = [elements count]; count > 0; count--) {
        if (SetXattr(path, kResourceForkName, ResourceForkForIcns(IcnsDataFromElements(elements, count))))
            return YES;
        if (errno != ENOSPC && errno != E2BIG && errno != ERANGE)
            return NO;
    }
    return NO;
}

static CFDataRef (*CopyClassicIconData)(const char *);
static pthread_once_t CopyClassicIconOnce = PTHREAD_ONCE_INIT;

static void CopyClassicIconLookup(void) {
    CopyClassicIconData = (CFDataRef (*)(const char *)) dlsym(RTLD_DEFAULT, "_LSCopyClassicIconData");
}

// The icon that a file of the classic Mac OS brings in its resource fork, as Icon Services draws it; nil if it has
// none. Looked up at run time for the same reason as -_LSCopyIconURLForContentType below.
static NSImage *ClassicIconForPath(NSString *path) {
    pthread_once(&CopyClassicIconOnce, CopyClassicIconLookup);
    if (CopyClassicIconData == NULL)
        return nil;

    CFDataRef classic = CopyClassicIconData([path fileSystemRepresentation]);
    if (classic == NULL)
        return nil;

    // The bitmaps of the classic system are turned into images by Icon Services; a family of every size it can give
    // has them as a PNG image too
    IconRef icon = NULL;
    IconFamilyHandle family = NULL;
    NSImage *image = nil;
    if (GetIconRefFromIconFamilyPtr((const IconFamilyResource *) CFDataGetBytePtr(classic), CFDataGetLength(classic),
                &icon) == noErr &&
            IconRefToIconFamily(icon, kSelectorAllAvailableData, &family) == noErr) {
        image = ImageFromIcnsData([NSData dataWithBytes: *family length: GetHandleSize((Handle) family)]);
        [image setSize: NSMakeSize(32, 32)];
        DisposeHandle((Handle) family);
    }
    if (icon != NULL)
        ReleaseIconRef(icon);
    CFRelease(classic);
    return image;
}

@implementation NSWorkspace (macos)

+ allocWithZone: (NSZone *) zone {
    return NSAllocateObject([MacWorkspace class], 0, NULL);
}

@end

@interface MacWorkspace ()
- (BOOL) _openFile: (nullable NSString *) path withApplication: (NSString *) application andDeactivate: (BOOL) deactivate;
@end

@implementation MacWorkspace

static NSImage *ImageForGenericIcon(NSString *name);

// The icon of a mount point (one for removable volumes, one for the others), or nil for any other directory.
static NSImage *VolumeIconForPath(NSString *path) {
    NSDictionary *volume = [[NSURL fileURLWithPath: path isDirectory: YES]
        resourceValuesForKeys: [NSArray arrayWithObjects: NSURLIsVolumeKey, NSURLVolumeIsRemovableKey, nil] error: NULL];
    if (![[volume objectForKey: NSURLIsVolumeKey] boolValue])
        return nil;
    return ImageForGenericIcon([[volume objectForKey: NSURLVolumeIsRemovableKey] boolValue] ? @"NSVolumeRemovable" : @"NSVolumeInternal");
}

// The icon of a file that has no icon of its own: the one for its type, which comes from the filename
// extension. A path that is empty or does not exist still gets one, as on macOS.
- (NSImage *) _iconByTypeForPath: (NSString *) path isDirectory: (BOOL) isDirectory {
    NSString *extension = [path pathExtension];

    if (isDirectory)
        return [self iconForFileType: [extension isEqualToString: @"app"] ? @"app" : @"public.folder"];

    return [self iconForFileType: [extension length] > 0 ? extension : @"public.data"];
}

- (NSImage *) iconForFile: (NSString *) path {
    if (path == nil || [path length] == 0)
        return [self _iconByTypeForPath: @"" isDirectory: NO];

    NSImage *cached = [WorkspaceIconCache() objectForKey: path];
    if (cached != nil)
        return cached;

    BOOL isDirectory = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath: path isDirectory: &isDirectory])
        return [self _iconByTypeForPath: path isDirectory: NO];

    NSImage *custom = CustomIconForPath(path, isDirectory);
    if (custom != nil) {
        [WorkspaceIconCache() setObject: custom forKey: path];
        return custom;
    }
    if (!isDirectory) {
        NSImage *classic = ClassicIconForPath(path);
        if (classic != nil) {
            [WorkspaceIconCache() setObject: classic forKey: path];
            return classic;
        }
        return [self _iconByTypeForPath: path isDirectory: NO];
    }

    NSImage *volumeIcon = VolumeIconForPath(path);
    if (volumeIcon != nil)
        return volumeIcon;

    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
            [path stringByAppendingPathComponent: @"Contents/Info.plist"]];
    if (info == nil)
        return [self _iconByTypeForPath: path isDirectory: YES];

    NSMutableArray *names = [NSMutableArray array];
    id value = [info objectForKey: @"CFBundleIconName"];
    if ([value isKindOfClass: [NSString class]])
        [names addObject: value];
    value = [info objectForKey: @"CFBundleIconFile"];
    if ([value isKindOfClass: [NSString class]] && ![names containsObject: value])
        [names addObject: value];
    value = [info objectForKey: @"CFBundleIconFiles"];
    if ([value isKindOfClass: [NSArray class]])
        for (id item in value)
            if ([item isKindOfClass: [NSString class]])
                [names addObject: item];

    NSString *resources =
            [path stringByAppendingPathComponent: @"Contents/Resources"];
    for (NSString *name in names) {
        NSString *candidate = ([name pathExtension].length > 0)
                ? name : [name stringByAppendingPathExtension: @"icns"];
        NSString *file = [resources stringByAppendingPathComponent: candidate];
        NSImage *icon = ImageFromIconFile(file);
        if (icon == nil)
            icon = ImageFromIcnsFile(file);
        if (icon != nil) {
            [WorkspaceIconCache() setObject: icon forKey: path];
            return icon;
        }
    }

    return [self _iconByTypeForPath: path isDirectory: YES];
}

// No files have no icon, one file its own, and several the multiple documents image (as on macOS 26).
- (NSImage *) iconForFiles: (NSArray *) array {
    if ([array count] == 0)
        return nil;
    if ([array count] == 1)
        return [self iconForFile: [array objectAtIndex: 0]];
    return [NSImage imageNamed: NSImageNameMultipleDocuments];
}

// A file type is a UTI, a filename extension, or an HFS type code in quotes. Returns the identifier of the type, or
// nil.
static NSString *TypeForFileType(NSString *type) {
#ifndef __ppc__
    if ([type length] == 6 && [type hasPrefix: @"'"] && [type hasSuffix: @"'"])
        return [[UTType typeWithTag: [type substringWithRange: NSMakeRange(1, 4)]
                           tagClass: @"com.apple.ostype"
                   conformingToType: nil] identifier];

    UTType *uti = [UTType typeWithIdentifier: type];
    return [(uti ? uti : [UTType typeWithFilenameExtension: type]) identifier];
#else
    CFStringRef tagClass = kUTTagClassFilenameExtension;
    NSString *tag = type;
    if ([type length] == 6 && [type hasPrefix: @"'"] && [type hasSuffix: @"'"]) {
        tagClass = kUTTagClassOSType;
        tag = [type substringWithRange: NSMakeRange(1, 4)];
    } else {
        // a declared identifier, as +[UTType typeWithIdentifier:] finds it
        CFDictionaryRef declaration = UTTypeCopyDeclaration((CFStringRef) type);
        if (declaration != NULL) {
            CFRelease(declaration);
            return type;
        }
    }
    return [(NSString *) UTTypeCreatePreferredIdentifierForTag(tagClass, (CFStringRef) tag, NULL) autorelease];
#endif /* __ppc__ */
}

static BOOL TypeConformsTo(NSString *identifier, CFStringRef other) {
    return identifier != nil && UTTypeConformsTo((CFStringRef) identifier, other);
}

static NSImage *ImageForGenericIcon(NSString *name) {
    NSString *path = [[NSBundle bundleForClass: [NSWorkspace class]]
            pathForResource: name ofType: @"png"];
    return path ? [[[NSImage alloc] initWithContentsOfFile: path] autorelease] : nil;
}

static CFURLRef (*CopyIconURLForContentType)(CFStringRef);
static pthread_once_t CopyIconURLOnce = PTHREAD_ONCE_INIT;

static void CopyIconURLLookup(void) {
    CopyIconURLForContentType = (CFURLRef (*)(CFStringRef)) dlsym(RTLD_DEFAULT, "_LSCopyIconURLForContentType");
}

// The icon the applications declare for a type, which LaunchServices locates; nil when none does.
static NSImage *DeclaredIconForType(NSString *identifier) {
    if (identifier == nil)
        return nil;

    // A LaunchServices imported from macOS has no such call (the registry of declared icons is Darling's); looking
    // it up here instead of binding it lazily keeps the file panel from aborting where the call is missing.
    pthread_once(&CopyIconURLOnce, CopyIconURLLookup);
    if (CopyIconURLForContentType == NULL)
        return nil;

    NSURL *url = (NSURL *) CopyIconURLForContentType((CFStringRef) identifier);
    if (url == nil)
        return nil;

    NSString *file = [url path];
    NSImage *icon = ImageFromIconFile(file);
    if (icon == nil)
        icon = ImageFromIcnsFile(file);
    [url release];
    // Like the generic icons, the icon starts out at 32x32 points; the larger representations stay.
    [icon setSize: NSMakeSize(32, 32)];
    return icon;
}

- (NSImage *) iconForFileType: (NSString *) type {
    if (type == nil)
        return nil;

    NSString *cacheKey = [@"type:" stringByAppendingString: type];
    NSImage *icon = [WorkspaceIconCache() objectForKey: cacheKey];
    if (icon != nil)
        return icon;

    NSString *uti = TypeForFileType(type);
    // applications and volumes are directories too
    if (TypeConformsTo(uti, kUTTypeVolume))
        icon = ImageForGenericIcon(@"NSVolumeInternal");
    else if (TypeConformsTo(uti, kUTTypeApplication))
        icon = ImageForGenericIcon(@"application-x-executable");
    else if (TypeConformsTo(uti, kUTTypeDirectory))
        icon = [NSImage imageNamed: NSImageNameFolder];
    else if (TypeConformsTo(uti, kUTTypeDiskImage))
        icon = ImageForGenericIcon(@"NSDiskImage");
    else {
        icon = DeclaredIconForType(uti);
        if (icon == nil) {
            static const struct {
                const CFStringRef *type;
                NSString *icon;
            } generic[] = {
                { &kUTTypeApplication, @"application-x-executable" },
                { &kUTTypeImage, @"image-x-generic" },
                { &kUTTypeAudio, @"audio-x-generic" },
                { &kUTTypeMovie, @"video-x-generic" },
                { &kUTTypeText, @"text-x-generic" },
                { &kUTTypeArchive, @"package-x-generic" },
            };
            NSString *name = @"application-x-generic";
            for (size_t i = 0; i < sizeof generic / sizeof generic[0]; i++)
                if (TypeConformsTo(uti, *generic[i].type)) {
                    name = generic[i].icon;
                    break;
                }
            icon = ImageForGenericIcon(name);
        }
    }

    if (icon == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"AppKit's file type icons are not installed"];
    [WorkspaceIconCache() setObject: icon forKey: cacheKey];
    return icon;
}

- (NSString *) localizedDescriptionForType: (NSString *) type {
    if (type == nil)
        return nil;
    return [(NSString *) UTTypeCopyDescription((CFStringRef) type) autorelease];
}

- (BOOL) filenameExtension: (NSString *) extension
            isValidForType: (NSString *) type
{
    if (extension == nil || type == nil || [extension length] == 0)
        return NO;

    // The types declared for the extension, any case. Dynamic identifiers
    // stand in for undeclared extensions and do not make an extension valid.
    NSArray *identifiers = [(NSArray *) UTTypeCreateAllIdentifiersForTag(
        kUTTagClassFilenameExtension, (CFStringRef) extension, NULL) autorelease];
    for (NSString *identifier in identifiers) {
        if ([identifier hasPrefix: @"dyn."])
            continue;
        if (UTTypeConformsTo((CFStringRef) identifier, (CFStringRef) type))
            return YES;
    }
    return NO;
}

- (NSString *) preferredFilenameExtensionForType: (NSString *) type {
    if (type == nil)
        return nil;
    return [(NSString *) UTTypeCopyPreferredTagWithClass(
        (CFStringRef) type, kUTTagClassFilenameExtension) autorelease];
}

- (BOOL) type: (NSString *) type conformsToType: (NSString *) conformsToType {
    if (type == nil || conformsToType == nil)
        return NO;
    return UTTypeConformsTo((CFStringRef) type, (CFStringRef) conformsToType);
}

- (NSString *) typeOfFile: (NSString *) path error: (NSError **) error {
    // The type is the file's content type as NSURL reports it, so it is the
    // same one LaunchServices gives for the item. A missing item is a
    // read error, as it is for the file manager.
    NSString *type = nil;
    NSInteger code = NSFileReadUnknownError;

    if ([path length] > 0) {
        struct stat st;
        if (lstat([path fileSystemRepresentation], &st) != 0) {
            if (errno == ENOENT)
                code = NSFileReadNoSuchFileError;
        } else {
            NSURL *url = [NSURL fileURLWithPath: path];
            id value = nil;
            if ([url getResourceValue: &value forKey: NSURLTypeIdentifierKey error: NULL] &&
                [value isKindOfClass: [NSString class]])
                type = value;
        }
    }

    if (type == nil && error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain code: code userInfo: nil];
    return type;
}

- (BOOL) openFile: (NSString *) path {
    return [self openFile: path withApplication: nil];
}

- (BOOL) openFile: (NSString *) path withApplication: (NSString *) application {
    return [self openFile: path
            withApplication: application
              andDeactivate: YES];
}

- (BOOL) openTempFile: (NSString *) path {
    return [self openFile: path withApplication: nil andDeactivate: YES];
}

- (BOOL) openFile: (NSString *) path
        fromImage: (NSImage *) image
               at: (NSPoint) point
           inView: (NSView *) view
{
    NSUnimplementedMethod();
    return NO;
}

- (BOOL) openFile: (NSString *) path
        withApplication: (NSString *) application
          andDeactivate: (BOOL) deactivate
{
    return [self _openFile: path
            withApplication: application
              andDeactivate: deactivate];
}

// Shared by -openFile:withApplication:andDeactivate: and the
// -launchApplication: family, which launch an application without a file.
- (BOOL) _openFile: (nullable NSString *) path
        withApplication: (NSString *) application
          andDeactivate: (BOOL) deactivate
{
    // TODO: Implement handling `deactivate` flag
    // TODO: Implement handling race-condition between inter-application (when target app is terminating)

    // On macOS, a nil path with a valid application simply launches the
    // application (and returns YES), so the file URL is only added when a
    // path was given.
    NSURL *url = nil;
    NSURL *appURL = nil;

    if (path != nil) {
        url = [NSURL fileURLWithPath:path];
    }

    if (application != nil) {
        // A name that finds nothing must not be taken as a file in the current folder
        NSString *applicationPath = [self fullPathForApplication: application];
        if (applicationPath == nil)
            return NO;
        appURL = [NSURL fileURLWithPath: applicationPath];
    } else if (path == nil) {
        return NO;
    }

    LSLaunchURLSpec spec;
    memset(&spec, 0, sizeof(spec));

    NSArray *urlArray = (url != nil) ? [NSArray arrayWithObject:url] : nil;
    spec.itemURLs = (CFArrayRef)urlArray;
    spec.appURL = (CFURLRef)appURL;
    spec.launchFlags = kLSLaunchDefaults;

    OSStatus status = LSOpenFromURLSpec(&spec, NULL);

    return (status == noErr);
}

- (BOOL) openURL: (NSURL *) url {
    if (url == nil) {
        return NO;
    }

    LSLaunchURLSpec spec;
    memset(&spec, 0, sizeof(spec));

    NSArray *urlArray = [NSArray arrayWithObject:url];
    spec.itemURLs = (CFArrayRef)urlArray;
    spec.launchFlags = kLSLaunchDefaults;

    OSStatus status = LSOpenFromURLSpec(&spec, NULL);

    return (status == noErr);
}

// Opens urls with LaunchServices; appURL nil means each URL's default
// application.
static OSStatus openURLsWithParameters(NSArray *urls, NSURL *appURL,
                                       LSLaunchFlags flags,
                                       NSArray<NSString *> *arguments,
                                       NSDictionary<NSString *, NSString *> *environment) {
    if (arguments != nil || environment != nil) {
        FSRef appRef;
        FSRef *appRefPtr = NULL;
        if (appURL != nil) {
            // LSOpenURLsWithRole turns the FSRef back into a path and, if that fails, opens
            // the items with their default application instead; fail here instead.
            UInt8 path[PATH_MAX];
            if (!CFURLGetFSRef((CFURLRef) [appURL absoluteURL], &appRef) ||
                FSRefMakePath(&appRef, path, sizeof(path)) != noErr)
                return kLSApplicationNotFoundErr;
            appRefPtr = &appRef;
        }
        LSApplicationParameters params;
        memset(&params, 0, sizeof(params));
        params.version = 0;
        params.flags = flags;
        params.application = appRefPtr;
        params.environment = (CFDictionaryRef) environment;
        params.argv = (CFArrayRef) arguments;
        return LSOpenURLsWithRole((CFArrayRef) urls, kLSRolesAll, NULL, &params, NULL, 0);
    }
    LSLaunchURLSpec spec;
    memset(&spec, 0, sizeof(spec));
    spec.appURL = (CFURLRef) appURL;
    spec.itemURLs = (CFArrayRef) urls;
    spec.launchFlags = flags;
    return LSOpenFromURLSpec(&spec, NULL);
}

// The error of a launch that LaunchServices refused with status; url names what was to be launched.
// QUIRK: an application that cannot be run gets an NSCocoaErrorDomain error with the LaunchServices status
// underneath. Not documented. Evidence: black-box observation of launchApplicationAtURL:options:configuration:error:
// on macOS 10.14.4 (tier 2). macOS 26.7.3 gives the same but for two codes (a "#!" interpreter that is not there:
// 256 over kLSUnknownErr; a missing executable: 259); the older ones are kept. Test: tests/appkit-workspace-launch-errors.m
static NSError *errorForLaunchStatus(OSStatus status, NSURL *url) {
    NSInteger code;

    switch (status) {
        case fnfErr:
            code = NSFileNoSuchFileError;
            break;
        case kLSExecutableIncorrectFormat:
        case kLSNoExecutableErr:
            code = NSExecutableNotLoadableError;
            break;
        case kLSUnknownErr:
        case kLSNoRosettaEnvironmentErr:
            code = NSFileReadUnknownError;
            break;
        default:
            return [NSError errorWithDomain: NSOSStatusErrorDomain code: status userInfo: nil];
    }
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:
            [NSError errorWithDomain: NSOSStatusErrorDomain code: status userInfo: nil]
                                                                   forKey: NSUnderlyingErrorKey];
    [info setValue: url forKey: NSURLErrorKey];
    return [NSError errorWithDomain: NSCocoaErrorDomain code: code userInfo: info];
}

static OSStatus openURLsWithFlags(NSArray *urls, NSURL *appURL,
                                  LSLaunchFlags flags) {
    return openURLsWithParameters(urls, appURL, flags, nil, nil);
}

#if __BLOCKS__
// Empty means "nothing to forward". Entries are not filtered: LaunchServices rejects
// non-string ones with paramErr, which reaches the completion handler.
static NSArray<NSString *> *argumentsForConfiguration(
        NSWorkspaceOpenConfiguration *configuration) {
    NSArray *arguments = configuration != nil ? [configuration arguments] : nil;
    return [arguments count] > 0 ? arguments : nil;
}

static NSDictionary<NSString *, NSString *> *environmentForConfiguration(
        NSWorkspaceOpenConfiguration *configuration) {
    NSDictionary *environment = configuration != nil ? [configuration environment] : nil;
    return [environment count] > 0 ? environment : nil;
}
#endif /* __BLOCKS__ */

static LSLaunchFlags launchFlagsForConfiguration(
        NSWorkspaceOpenConfiguration *configuration) {
    LSLaunchFlags flags = kLSLaunchDefaults;
    if (configuration == nil)
        return flags;
    if (![configuration activates])
        flags |= kLSLaunchDontSwitch;
    if ([configuration hides])
        flags |= kLSLaunchAndHide;
    if ([configuration hidesOthers])
        flags |= kLSLaunchAndHideOthers;
    if ([configuration createsNewApplicationInstance])
        flags |= kLSLaunchNewInstance;
    if (![configuration addsToRecentItems])
        flags |= kLSLaunchDontAddToRecents;
    if ([configuration isForPrinting])
        flags |= kLSLaunchAndPrint;

    // QUIRK: _additionalLSOpenOptions carries a _kLSOpenOptionBackgroundLaunchKey whose truthy value keeps
    // the launched application in the background. Not documented. Evidence: Chromium's BSD-licensed
    // launch_application.mm and WebKit's BSD-licensed LaunchServicesSPI.h declare and set it (tier 3,
    // public source of independent Cocoa clients). No OS-version dependence is known. The public equivalent
    // used here is kLSLaunchDontSwitch; only a true NSNumber counts.
    // https://chromium.googlesource.com/chromium/src/+/731fa51dac6814748b0943d8e4a61698fbe099c5/base/mac/launch_services_spi.h
    // https://github.com/WebKit/WebKit/blob/main/Source/WebCore/PAL/pal/spi/cocoa/LaunchServicesSPI.h
    // Test: appkit-launchservices-background-option
    NSDictionary<NSString *, id> *options = [configuration _additionalLSOpenOptions];
    id background = [options objectForKey: (NSString *) _kLSOpenOptionBackgroundLaunchKey];
    if ([background isKindOfClass: [NSNumber class]] && [background boolValue])
        flags |= kLSLaunchDontSwitch;
    return flags;
}

#if __BLOCKS__
// The handler runs asynchronously, on a concurrent queue, as documented.
// Which application took the URL is not known here, so it gets nil.
- (void) openURL: (NSURL *) url
        configuration: (NSWorkspaceOpenConfiguration *) configuration
    completionHandler: (void (^)(NSRunningApplication *app, NSError *error)) completionHandler
{
    LSLaunchFlags flags = launchFlagsForConfiguration(configuration);
    NSArray<NSString *> *arguments = [argumentsForConfiguration(configuration) copy];
    NSDictionary<NSString *, NSString *> *environment = [environmentForConfiguration(configuration) copy];
    [url retain];
    void (^handler)(NSRunningApplication *, NSError *) = [completionHandler copy];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        OSStatus status = url == nil
                ? paramErr
                : openURLsWithParameters([NSArray arrayWithObject: url], nil, flags, arguments, environment);
        if (handler != nil) {
            NSError *error = nil;
            if (status != noErr)
                error = errorForLaunchStatus(status, url);
            handler(nil, error);
        }
        [handler release];
        [url release];
        [environment release];
        [arguments release];
    });
}
#endif /* __BLOCKS__ */

- (BOOL) openURLs: (NSArray<NSURL *> *) urls
           withAppBundleIdentifier: (NSString *) bundleIdentifier
                           options: (NSWorkspaceLaunchOptions) options
    additionalEventParamDescriptor: (NSAppleEventDescriptor *) descriptor
                 launchIdentifiers: (NSArray<NSNumber *> * _Nullable * _Nullable) identifiers
{
    if (identifiers != NULL)
        *identifiers = nil;
    if ([urls count] == 0)
        return NO;

    NSURL *appURL = nil;
    if (bundleIdentifier != nil) {
        appURL = [self URLForApplicationWithBundleIdentifier: bundleIdentifier];
        if (appURL == nil)
            return NO;
    }

    // The launch options share their values with LaunchServices' launch flags.
    LSLaunchFlags flags = kLSLaunchDefaults |
            (options & (NSWorkspaceLaunchAndPrint |
                        NSWorkspaceLaunchWithoutAddingToRecents |
                        NSWorkspaceLaunchWithoutActivation |
                        NSWorkspaceLaunchAsync |
                        NSWorkspaceLaunchNewInstance |
                        NSWorkspaceLaunchAndHide |
                        NSWorkspaceLaunchAndHideOthers));
    return openURLsWithFlags(urls, appURL, flags) == noErr;
}

// Private LaunchServices: shows a file in the host desktop's file manager (not in older LaunchServices).
extern OSStatus _LSOpenFileOnHost(CFURLRef fileURL, Boolean reveal) __attribute__((weak_import));

// The file viewer is the application named by NSFileViewer in the global defaults (a bundle identifier), or the
// Finder. It is asked to show items by the events that open them (observed on macOS 26.7.3, tier 2): an open-documents
// event listing the items as bookmark data (file URLs where no bookmark can be made), or a reopen event for no items,
// both with the boolean parameter 'aapd' set to true, which tells a reveal from an open.

static NSAppleEventDescriptor *makeRevealEvent(NSString *bundleIdentifier, NSArray<NSURL *> *urls) {
    NSAppleEventDescriptor *target = [NSAppleEventDescriptor
            descriptorWithDescriptorType: typeApplicationBundleID
                                    data: [bundleIdentifier dataUsingEncoding: NSUTF8StringEncoding]];
    NSAppleEventDescriptor *event = [NSAppleEventDescriptor
            appleEventWithEventClass: kCoreEventClass
                             eventID: [urls count] > 0 ? kAEOpenDocuments : kAEReopenApplication
                    targetDescriptor: target
                            returnID: kAutoGenerateReturnID
                       transactionID: kAnyTransactionID];
    if ([urls count] > 0) {
        NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
        for (NSURL *url in urls) {
            NSData *bookmark = [url bookmarkDataWithOptions: 0
                             includingResourceValuesForKeys: nil
                                              relativeToURL: nil
                                                      error: NULL];
            NSAppleEventDescriptor *item = bookmark != nil
                    ? [NSAppleEventDescriptor descriptorWithDescriptorType: 'bmrk' data: bookmark]
                    : [NSAppleEventDescriptor descriptorWithDescriptorType: typeFileURL
                                                                      data: [[url absoluteString]
                                                                                dataUsingEncoding: NSUTF8StringEncoding]];
            [list insertDescriptor: item atIndex: 0];
        }
        [event setParamDescriptor: list forKeyword: keyDirectObject];
    }
    [event setParamDescriptor: [NSAppleEventDescriptor descriptorWithBoolean: YES] forKeyword: 'aapd'];
    return event;
}

// Sends the event to the file viewer, launching it when it is not running. A launched viewer gets the event as the
// launch's initial event, so it receives only that event and no open-application event (as on macOS 26.7.3: the reveal
// is the first and only event a file viewer started by it gets).
static OSStatus sendRevealEvent(NSURL *viewerURL, NSAppleEventDescriptor *event) {
    OSStatus status = AESendMessage([event aeDesc], NULL, kAENoReply, 5 * 60);
    FSRef viewer;
    if (status != procNotFound || !CFURLGetFSRef((CFURLRef) viewerURL, &viewer))
        return status;
    LSApplicationParameters parameters = {
        .version = 0,
        .flags = kLSLaunchDefaults,
        .application = &viewer,
        .initialEvent = (AppleEvent *) [event aeDesc],
    };
    return LSOpenApplication(&parameters, NULL);
}

- (void) _revealURLs: (NSArray<NSURL *> *) urls {
    NSString *viewerID = [[NSUserDefaults standardUserDefaults] stringForKey: @"NSFileViewer"];
    if ([viewerID length] == 0)
        viewerID = @"com.apple.finder";

    NSURL *viewerURL = [self URLForApplicationWithBundleIdentifier: viewerID];
    if (viewerURL != nil) {
        if (sendRevealEvent(viewerURL, makeRevealEvent(viewerID, urls)) == noErr)
            return;
    }

    // No usable viewer (a prefix may have no Finder): the host's file manager shows the items, selected in their
    // folders. Items that it cannot show have their folders opened instead.
    NSMutableSet *folders = [NSMutableSet set];
    for (NSURL *url in urls) {
        if (![url isFileURL])
            continue;
        if (_LSOpenFileOnHost != NULL && _LSOpenFileOnHost((CFURLRef) url, true) == noErr)
            continue;
        NSString *path = [[url path] stringByDeletingLastPathComponent];
        if ([path length] > 0 && [folders member: path] == nil) {
            [folders addObject: path];
            [self openFile: path];
        }
    }
}

// Documented to return YES when the file was selected; the viewer is asked and not waited for, and a viewer that
// cannot be found is not an error (observed on macOS 26.7.3, tier 2: YES in every case, the root path is not sent).
- (BOOL) selectFile: (NSString *) path
        inFileViewerRootedAtPath: (NSString *) rootedAtPath
{
    if ([path length] > 0) {
        [self _revealURLs: [NSArray arrayWithObject: [NSURL fileURLWithPath: path]]];
        return YES;
    }
    // no file: the viewer is only brought to the front
    if ([rootedAtPath length] > 0) {
        [self _revealURLs: [NSArray array]];
        return YES;
    }
    return NO;
}

- (void) slideImage: (NSImage *) image from: (NSPoint) from to: (NSPoint) to {
}

- (BOOL) performFileOperation: (NSString *) operation
                       source: (NSString *) source
                  destination: (NSString *) destination
                        files: (NSArray *) files
                          tag: (NSInteger *) tag
{
    if (tag != NULL)
        *tag = -1;

    BOOL isCopy = [operation isEqualToString: NSWorkspaceCopyOperation];
    BOOL isMove = !isCopy && [operation isEqualToString: NSWorkspaceMoveOperation];
    BOOL isLink = !isCopy && !isMove && [operation isEqualToString: NSWorkspaceLinkOperation];
    BOOL isRecycle = !isCopy && !isMove && !isLink && [operation isEqualToString: NSWorkspaceRecycleOperation];
    BOOL isDestroy = !isCopy && !isMove && !isLink && !isRecycle && [operation isEqualToString: NSWorkspaceDestroyOperation];
    if (!isCopy && !isMove && !isLink && !isRecycle && !isDestroy) {
        NSUnimplementedMethod();
        return NO;
    }

    BOOL needsDestination = isCopy || isMove || isLink;
    if (![source isAbsolutePath] || (needsDestination && ![destination isAbsolutePath]) || files == nil)
        return NO;

    for (NSString *name in files) {
        if (![name isKindOfClass: [NSString class]] || [name length] == 0 ||
            [name rangeOfString: @"/" options: NSLiteralSearch].location != NSNotFound ||
            [name isEqualToString: @"."] || [name isEqualToString: @".."])
            return NO;
    }

    NSFileManager *fileManager = [[[NSFileManager alloc] init] autorelease];
    BOOL succeeded = YES;
    BOOL performedAny = NO;
    for (NSString *name in files) {
        NSString *sourcePath = [source stringByAppendingPathComponent: name];
        BOOL ok = NO;
        if (isCopy)
            ok = [fileManager copyItemAtPath: sourcePath
                                      toPath: [destination stringByAppendingPathComponent: name]
                                       error: NULL];
        else if (isMove)
            ok = [fileManager moveItemAtPath: sourcePath
                                      toPath: [destination stringByAppendingPathComponent: name]
                                       error: NULL];
        else if (isLink)
            ok = [fileManager linkItemAtPath: sourcePath
                                      toPath: [destination stringByAppendingPathComponent: name]
                                       error: NULL];
        else if (isRecycle)
            ok = [fileManager trashItemAtURL: [NSURL fileURLWithPath: sourcePath]
                            resultingItemURL: NULL
                                       error: NULL];
        else
            ok = [fileManager removeItemAtPath: sourcePath error: NULL];

        if (!ok) {
            succeeded = NO;
            break;
        }
        performedAny = YES;
    }

    if (succeeded && tag != NULL)
        *tag = 0;
    if (performedAny) {
        // QUIRK: one completion notification uses operation number 1, even if a later item failed.
        // Evidence: public API observation on macOS 26.7.3 (tier 2) for copy.
        // Test: nsworkspace-copy.m, nsworkspace-file-operations.m.
        [[self notificationCenter] postNotificationName: NSWorkspaceDidPerformFileOperationNotification
                                                 object: self
                                               userInfo: [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 1] forKey: @"NSOperationNumber"]];
    }
    return succeeded;
}

- (BOOL) getFileSystemInfoForPath: (NSString *) path
                      isRemovable: (BOOL *) isRemovable
                       isWritable: (BOOL *) isWritable
                    isUnmountable: (BOOL *) isUnmountable
                      description: (NSString **) description
                             type: (NSString **) type
{
    if (!path)
        return NO;

    NSDictionary *values = [[NSURL fileURLWithPath: path]
        resourceValuesForKeys: [NSArray arrayWithObjects: NSURLVolumeURLKey, NSURLVolumeIsRemovableKey, NSURLVolumeIsReadOnlyKey,
                                 NSURLVolumeTypeNameKey, nil]
                        error: NULL];
    if ([values objectForKey: NSURLVolumeURLKey] == nil)
        return NO;

    BOOL removable = [[values objectForKey: NSURLVolumeIsRemovableKey] boolValue];
    if (isRemovable)
        *isRemovable = removable;
    if (isWritable)
        *isWritable = ![[values objectForKey: NSURLVolumeIsReadOnlyKey] boolValue];
    // A removable volume (a disk image) is the one kind that can be unmounted and ejected.
    if (isUnmountable)
        *isUnmountable = removable;
    if (description)
        *description = [values objectForKey: NSURLVolumeTypeNameKey];
    if (type)
        *type = [values objectForKey: NSURLVolumeTypeNameKey];
    return YES;
}

// The type is the file type constant for a mount point, an application or another folder, and the name extension of a
// file (NSPlainFileType, which is empty, without one). HFS type codes are not read (NSHFSTypeOfFile gives none).
- (BOOL) getInfoForFile: (NSString *) path
            application: (NSString **) application
                   type: (NSString **) type
{
    if (application != NULL)
        *application = nil;
    if (type != NULL)
        *type = nil;

    // Full paths only: anything else would be looked for in the current folder
    BOOL isDirectory = NO;
    if (![path hasPrefix: @"/"] || ![[NSFileManager defaultManager] fileExistsAtPath: path isDirectory: &isDirectory])
        return NO;

    NSURL *url = [NSURL fileURLWithPath: path isDirectory: isDirectory];
    NSNumber *isVolume = nil;
    if (isDirectory)
        [url getResourceValue: &isVolume forKey: NSURLIsVolumeKey error: NULL];
    // Assumption: a folder named .app is an application. The documentation says nothing of other packages, so they answer as folders.
    BOOL isApplication = isDirectory && [[path pathExtension] caseInsensitiveCompare: @"app"] == NSOrderedSame;

    // Assumption: an application is what opens itself.
    NSString *opener = isApplication ? path : [[self URLForApplicationToOpenURL: url] path];
    // Documented: NO without an associated application (folders and volumes have the Finder)
    if (opener == nil)
        return NO;

    if (application != NULL)
        *application = opener;
    if (type != NULL) {
        if ([isVolume boolValue])
            *type = NSFilesystemFileType;
        else if (isApplication)
            *type = NSApplicationFileType;
        else if (isDirectory)
            *type = NSDirectoryFileType;
        else
            *type = [[path pathExtension] length] > 0 ? [path pathExtension] : NSPlainFileType;
    }
    return YES;
}

- (void) checkForRemovableMedia {
}

- (NSArray *) mountNewRemovableMedia {
    return [self mountedRemovableMedia];
}

- (NSArray *) mountedRemovableMedia {
    NSArray *volumes = [[NSFileManager defaultManager]
        mountedVolumeURLsIncludingResourceValuesForKeys: [NSArray arrayWithObject: NSURLVolumeIsRemovableKey] options: 0];
    NSMutableArray *paths = [NSMutableArray array];
    for (NSURL *volume in volumes) {
        NSNumber *removable = nil;
        [volume getResourceValue: &removable forKey: NSURLVolumeIsRemovableKey error: NULL];
        if ([removable boolValue])
            [paths addObject: [volume path]];
    }
    return paths;
}

- (NSArray *) mountedLocalVolumePaths {
    // Every volume, hidden ones included (macOS lists even its automounted ones here).
    NSArray *volumes = [[NSFileManager defaultManager] mountedVolumeURLsIncludingResourceValuesForKeys: nil options: 0];
    NSMutableArray *paths = [NSMutableArray arrayWithCapacity: [volumes count]];
    for (NSURL *volume in volumes)
        [paths addObject: [volume path]];
    return paths;
}

// QUIRK: the failures of a recycle are listed under the userInfo key "NSUnderlyingErrors", not under the documented
// NSMultipleUnderlyingErrorsKey (whose value is a different string). Not documented. Evidence: black-box observation
// on macOS 26.7.3 (tier 2): a recycle of a file and a missing file gives an error whose userInfo has exactly
// NSLocalizedDescription and NSUnderlyingErrors. Test: nsworkspace-recycle.m.
static NSString *const RecycleUnderlyingErrorsKey = @"NSUnderlyingErrors";

#if __BLOCKS__
- (void) recycleURLs: (NSArray<NSURL *> *) URLs
   completionHandler: (void (^)(NSDictionary<NSURL *, NSURL *> *newURLs, NSError *error)) handler {
    NSArray *items = [[URLs copy] autorelease];
    void (^completion)(NSDictionary *, NSError *) = [[handler copy] autorelease];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSFileManager *fileManager = [[[NSFileManager alloc] init] autorelease];
            NSMutableDictionary *moved = [NSMutableDictionary dictionary];
            NSMutableArray *failures = [NSMutableArray array];
            NSURL *firstFailed = nil;

            for (NSURL *item in items) {
                NSURL *result = nil;
                NSError *error = nil;
                if ([fileManager trashItemAtURL: item resultingItemURL: &result error: &error] && result != nil)
                    [moved setObject: result forKey: item];
                else {
                    if (firstFailed == nil)
                        firstFailed = item;
                    [failures addObject: error ?: [NSError errorWithDomain: NSCocoaErrorDomain
                                                                      code: NSFileWriteUnknownError
                                                                  userInfo: nil]];
                }
            }

            NSError *error = nil;
            if ([failures count] > 0) {
                NSString *description = [NSString stringWithFormat:
                    DARLING_USTR("The file \u201C%@\u201D could not be moved to the trash."), [firstFailed lastPathComponent]];
                error = [NSError errorWithDomain: NSCocoaErrorDomain
                                            code: [[failures objectAtIndex: 0] code]
                                        userInfo: [NSDictionary dictionaryWithObjectsAndKeys:
                                            description, NSLocalizedDescriptionKey,
                                            failures, RecycleUnderlyingErrorsKey,
                                        nil]];
            }

            if (completion != nil) {
                NSDictionary *newURLs = [[moved copy] autorelease];
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(newURLs, error);
                });
            }
        }
    });
}
#endif /* __BLOCKS__ */

- (BOOL) unmountAndEjectDeviceAtPath: (NSString *) path {
    if (!path)
        return NO;
    return [self unmountAndEjectDeviceAtURL: [NSURL fileURLWithPath: path] error: NULL];
}

#ifndef __ppc__
// The run loop mode an eject waits in: only its own DiskArbitration session, and the one that posts the mount
// notifications (NSWorkspaceVolumeEvents.h), are scheduled in it.
static NSString *const NSWorkspaceEjectRunLoopMode = @"NSWorkspaceEjectRunLoopMode";

struct eject_request {
    BOOL done;
    BOOL dissented;
};

static void eject_request_completed(DADiskRef disk, DADissenterRef dissenter, void *context) {
    struct eject_request *request = context;
    request->dissented = dissenter != NULL;
    request->done = YES;
}

// Waits for a DiskArbitration request; a request always completes (diskarbitrationd answers within its approval
// timeout), but the wait is bounded so that a daemon that has gone away cannot hang the caller.
static BOOL eject_request_wait(struct eject_request *request) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 60];
    while (!request->done && [limit timeIntervalSinceNow] > 0)
        CFRunLoopRunInMode((CFStringRef) NSWorkspaceEjectRunLoopMode, 0.25, true);
    return request->done && !request->dissented;
}
#endif /* __ppc__ */

- (BOOL) unmountAndEjectDeviceAtURL: (NSURL *) url error: (NSError **) error {
    char resolved[PATH_MAX];
    if (error)
        *error = nil;
    if (![url isFileURL] || realpath([url fileSystemRepresentation], resolved) == NULL) {
        if (error)
            *error = [NSError errorWithDomain: NSOSStatusErrorDomain code: ioErr userInfo: nil];
        return NO;
    }

    NSURL *volume = nil;
    [[NSURL fileURLWithPath: [[NSFileManager defaultManager] stringWithFileSystemRepresentation: resolved
                                                                                       length: strlen(resolved)]]
        getResourceValue: &volume forKey: NSURLVolumeURLKey error: NULL];

    BOOL ejected = NO;
#ifndef __ppc__
    DASessionRef session = DASessionCreate(kCFAllocatorDefault);
    DADiskRef disk = (session && volume) ? DADiskCreateFromVolumePath(kCFAllocatorDefault, session, (CFURLRef) volume) : NULL;
    DADiskRef whole = disk ? DADiskCopyWholeDisk(disk) : NULL;
    if (whole) {
        CFRunLoopRef runLoop = CFRunLoopGetCurrent();
        struct eject_request unmount = { NO, NO }, eject = { NO, NO };

        DASessionScheduleWithRunLoop(session, runLoop, (CFStringRef) NSWorkspaceEjectRunLoopMode);
        // On the main thread, the process's own notification session must answer the unmount approval (and post
        // the notifications) while the eject waits, or the request would wait for its approval timeout.
        BOOL onMain = runLoop == CFRunLoopGetMain();
        if (onMain)
            NSWorkspaceVolumeEventsSchedule((CFStringRef) NSWorkspaceEjectRunLoopMode, YES);
        DADiskUnmount(whole, kDADiskUnmountOptionWhole, eject_request_completed, &unmount);
        if (eject_request_wait(&unmount)) {
            DADiskEject(whole, kDADiskEjectOptionDefault, eject_request_completed, &eject);
            ejected = eject_request_wait(&eject);
        }
        // A request that timed out can no longer call back: its session is unscheduled and released here.
        if (onMain)
            NSWorkspaceVolumeEventsSchedule((CFStringRef) NSWorkspaceEjectRunLoopMode, NO);
        DASessionUnscheduleFromRunLoop(session, runLoop, (CFStringRef) NSWorkspaceEjectRunLoopMode);
    }
    if (whole)
        CFRelease(whole);
    if (disk)
        CFRelease(disk);
    if (session)
        CFRelease(session);
#endif /* __ppc__ */

    if (!ejected && error)
        *error = [NSError errorWithDomain: NSOSStatusErrorDomain code: fBsyErr userInfo: nil];
    return ejected;
}

- (BOOL) fileSystemChanged {
    return NO;
}

- (BOOL) userDefaultsChanged {
    return NO;
}

- (void) noteFileSystemChanged {
    [self noteFileSystemChanged: @"/"];
}

- (void) noteFileSystemChanged: (NSString *) path {
    // TODO: call FNNotifyByPath()
    NSUnimplementedMethod();
}

- (void) noteUserDefaultsChanged {
}

// A package is a folder that is presented as one file. This is the same answer
// as NSURLIsPackageKey, which LaunchServices gives from the type registry and the
// running program's own type declarations; an item that cannot be read, and a symbolic
// link, are not packages. Trailing slashes in the path do not matter.
- (BOOL) isFilePackageAtPath: (NSString *) path {
    if ([path length] == 0)
        return NO;

    NSString *trimmed = path;
    while ([trimmed length] > 1 && [trimmed hasSuffix: @"/"])
        trimmed = [trimmed substringToIndex: [trimmed length] - 1];

    char fsPath[PATH_MAX];
    struct stat st;
    if (![trimmed getFileSystemRepresentation: fsPath maxLength: sizeof(fsPath)] ||
        lstat(fsPath, &st) != 0 || !S_ISDIR(st.st_mode))
        return NO;

    NSNumber *isPackage = nil;
    NSURL *url = [NSURL fileURLWithPath: trimmed isDirectory: YES];
    if (![url getResourceValue: &isPackage
                        forKey: NSURLIsPackageKey
                         error: NULL])
        return NO;
    return [isPackage boolValue];
}

- (NSString *) absolutePathForAppBundleWithIdentifier: (NSString *) identifier {
    // Classic applications are registered with an empty identifier
    if ([identifier length] == 0)
        return nil;
    return [[self URLForApplicationWithBundleIdentifier: identifier] path];
}

- (NSString *) pathForApplication: (NSString *) application {
    // This method doesn't exist on macOS?!
    return NULL;
}

// The documented keys, as far as they are known: there are no process serial numbers to give.
static NSDictionary *applicationDictionary(NSRunningApplication *application) {
    NSMutableDictionary *info = [NSMutableDictionary
            dictionaryWithObject: [NSNumber numberWithInt: [application processIdentifier]]
                          forKey: @"NSApplicationProcessIdentifier"];
    NSURL *url = [application bundleURL];
    // Assumption: the name is CFBundleName, else the bundle's file name; a program outside a bundle has its own.
    NSString *name = url != nil ? [[NSBundle bundleWithURL: url] objectForInfoDictionaryKey: @"CFBundleName"] : nil;
    if (name == nil)
        name = url != nil ? [[[url path] lastPathComponent] stringByDeletingPathExtension] : [application localizedName];
    [info setValue: name forKey: @"NSApplicationName"];
    [info setValue: [url path] forKey: @"NSApplicationPath"];
    [info setValue: [application bundleIdentifier] forKey: @"NSApplicationBundleIdentifier"];
    return info;
}

- (NSArray *) launchedApplications {
    NSMutableArray *result = [NSMutableArray array];
    for (NSRunningApplication *application in [self runningApplications])
        // Assumption: programs that are background only are left out, and agents (LSUIElement) are listed.
        if ([application activationPolicy] != NSApplicationActivationPolicyProhibited)
            [result addObject: applicationDictionary(application)];
    return result;
}

- (BOOL) launchApplication: (NSString *) application {
    return [self _openFile: nil
            withApplication: application
              andDeactivate: YES];
}

- (BOOL) launchApplication: (NSString *) application
                  showIcon: (BOOL) showIcon
                autolaunch: (BOOL) autolaunch
{
    return [self _openFile: nil
            withApplication: application
              andDeactivate: YES];
}

- (void) findApplications {
}

- (NSDictionary *) activeApplication {
    NSRunningApplication *front = [self frontmostApplication];
    return front != nil ? applicationDictionary(front) : nil;
}

- (void) hideOtherApplications {
    [NSApp hideOtherApplications: self];
}

- (NSInteger) extendPowerOffBy: (NSInteger) milliseconds {
    return 0;
}

- (BOOL) setIcon: (NSImage *) image
         forFile: (NSString *) fullPath
         options: (NSWorkspaceIconCreationOptions) options
{
    // The icon is written as PNG elements only, so neither the 10.4 nor the QuickDraw elements
    // are ever included and the options need no handling.
    if (fullPath == nil || [fullPath length] == 0)
        return NO;

    BOOL isDirectory = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath: fullPath isDirectory: &isDirectory])
        return NO;

    [WorkspaceIconCache() removeObjectForKey: fullPath];
    NSData *finderInfo = CopyXattr(fullPath, kFinderInfoName);
    NSString *forkPath = isDirectory ? CustomIconFilePath(fullPath) : fullPath;

    if (image == nil) {
        if ((FinderFlags(finderInfo) & kHasCustomIconFlag) == 0)
            return YES;
        // The fork of a file may hold other resources, so only a fork that is exactly the icon is removed.
        NSData *fork = CopyXattr(forkPath, kResourceForkName);
        NSData *icns = fork != nil ? IcnsFromResourceFork(fork) : nil;
        if (isDirectory) {
            if (unlink([forkPath fileSystemRepresentation]) != 0 && errno != ENOENT)
                return NO;
        } else if (icns != nil && [fork isEqualToData: ResourceForkForIcns(icns)] && !RemoveXattr(fullPath, kResourceForkName))
            return NO;

        NSData *remaining = FinderInfoWithFlags(finderInfo, 0, kHasCustomIconFlag);
        return remaining != nil ? SetXattr(fullPath, kFinderInfoName, remaining) : RemoveXattr(fullPath, kFinderInfoName);
    }

    NSSize size = [image size];
    NSArray *elements = (size.width > 0.0 && size.height > 0.0) ? IcnsElementsForImage(image) : nil;
    if ([elements count] == 0)
        return NO;

    if (isDirectory) {
        // The file is invisible both through its Finder flags and the hidden file flag.
        int fd = open([forkPath fileSystemRepresentation], O_WRONLY | O_CREAT, 0644);
        if (fd < 0)
            return NO;
        close(fd);
        chflags([forkPath fileSystemRepresentation], UF_HIDDEN);
        if (!SetXattr(forkPath, kFinderInfoName, FinderInfoWithFlags(nil, kIsInvisibleFlag, 0)))
            return NO;
    }
    if (!SetIcnsResourceFork(forkPath, elements))
        return NO;
    return SetXattr(fullPath, kFinderInfoName, FinderInfoWithFlags(finderInfo, kHasCustomIconFlag, 0));
}

- (void) activateFileViewerSelectingURLs: (NSArray<NSURL *> *) fileURLs {
    // one event for all the URLs, in order, even across folders (observed on macOS 26.7.3, tier 2)
    [self _revealURLs: fileURLs != nil ? fileURLs : [NSArray array]];
}

#pragma mark - Opening applications and items with an application

// An application URL that names nothing gets the error of a missing file, as the calls report it on
// macOS (observed on macOS 26.7.3: NSCocoaErrorDomain, NSFileReadNoSuchFileError).
static NSError *errorForMissingApplication(NSURL *applicationURL) {
    return [NSError errorWithDomain: NSCocoaErrorDomain
                               code: NSFileReadNoSuchFileError
                           userInfo: applicationURL != nil ? [NSDictionary dictionaryWithObject: applicationURL forKey: NSURLErrorKey] : nil];
}

static BOOL applicationExists(NSURL *applicationURL) {
    return [applicationURL isFileURL] &&
           [[NSFileManager defaultManager] fileExistsAtPath: [applicationURL path]];
}

// Launches the application (nil: the default one of each item) with the items (none: just launches) and returns it,
// whatever becomes of its process. The event (or nil) is the first one the application gets, before the items; one
// that is running gets it too (observed on macOS 26.7.3). Nil without an error means that the host's desktop opened the
// item, so there is no process.
// QUIRK: an application that exits at once, or that never connects to the window system, is still returned, without an error.
// Not documented. Evidence: black-box observation of launchApplicationAtURL:options:configuration:error: and
// openApplicationAtURL:configuration:completionHandler: on macOS 15.8.3 and 26.7.3 (tier 2).
// Test: tests/appkit-workspace-launch-result.m
static NSRunningApplication *launchApplication(NSURL *applicationURL, NSArray<NSURL *> *items, LSLaunchFlags flags,
                                               NSArray<NSString *> *arguments,
                                               NSDictionary<NSString *, NSString *> *environment,
                                               NSAppleEventDescriptor *event, NSError **error) {
    LSLaunchURLSpec spec = {
        .appURL = (CFURLRef) [applicationURL absoluteURL],
        .itemURLs = (CFArrayRef) items,
        .launchFlags = flags,
    };
    pid_t pid = 0;
    OSStatus status = _LSOpenFromURLSpecWithInitialEvent(&spec, (CFArrayRef) arguments, (CFDictionaryRef) environment,
                                                         [event aeDesc], NULL, &pid);

    if (error != NULL)
        *error = status == noErr ? nil : errorForLaunchStatus(status, applicationURL != nil ? applicationURL : [items firstObject]);
    return status == noErr && pid > 0 ? [NSRunningApplication _applicationWithLaunchedProcess: pid] : nil;
}

#if __BLOCKS__
static void runOnConcurrentQueue(dispatch_block_t block) {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), block);
}

- (void) openApplicationAtURL: (NSURL *) applicationURL
                configuration: (NSWorkspaceOpenConfiguration *) configuration
            completionHandler: (void (^)(NSRunningApplication *app, NSError *error)) completionHandler
{
    [self openURLs: nil
            withApplicationAtURL: applicationURL
                   configuration: configuration
               completionHandler: completionHandler];
}

- (void) openURLs: (NSArray<NSURL *> *) urls
        withApplicationAtURL: (NSURL *) applicationURL
               configuration: (NSWorkspaceOpenConfiguration *) configuration
           completionHandler: (void (^)(NSRunningApplication *app, NSError *error)) completionHandler
{
    LSLaunchFlags flags = launchFlagsForConfiguration(configuration);
    NSArray<NSString *> *arguments = [argumentsForConfiguration(configuration) copy];
    NSDictionary<NSString *, NSString *> *environment = [environmentForConfiguration(configuration) copy];
    NSAppleEventDescriptor *event = [[configuration appleEvent] copy];
    NSArray *items = [urls copy];
    NSURL *application = [applicationURL retain];
    void (^handler)(NSRunningApplication *, NSError *) = [completionHandler copy];

    runOnConcurrentQueue(^{
        NSError *error = nil;
        NSRunningApplication *running = nil;
        NSDate *start = [NSDate date];

        if (applicationExists(application))
            running = launchApplication(application, items, flags, arguments, environment, event, &error);
        else
            error = errorForMissingApplication(application);
        // QUIRK: the handler runs once a new process connected to the window system or ended, and after 30 s when it
        // does neither; it gets the application and no error. An instance that was running before is not waited for.
        // Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2): handler after 30 s for an
        // application that keeps running without connecting, at once for an instance that was already running.
        // Test: tests/appkit-workspace-launch-result.m
        // The start time of a process can be over a second early, because the boot time it is computed from is in
        // whole seconds.
        if (running != nil && [[running launchDate] timeIntervalSinceDate: start] > -2) {
            NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 30];

            while (![running isFinishedLaunching] && ![running isTerminated] && [limit timeIntervalSinceNow] > 0)
                usleep(100 * 1000);
        }

        if (handler != nil)
            handler(running, error);
        [handler release];
        [application release];
        [items release];
        [event release];
        [environment release];
        [arguments release];
    });
}
#endif /* __BLOCKS__ */

static NSRunningApplication *openWithLaunchConfiguration(NSURL *applicationURL, NSArray<NSURL *> *items,
        NSWorkspaceLaunchOptions options, NSDictionary<NSString *, id> *configuration, NSError **error) {
    // The launch options share their values with LaunchServices' launch flags, as for
    // -openURLs:withAppBundleIdentifier:options:additionalEventParamDescriptor:launchIdentifiers:.
    LSLaunchFlags flags = kLSLaunchDefaults |
            (options & (NSWorkspaceLaunchAndPrint |
                        NSWorkspaceLaunchWithoutAddingToRecents |
                        NSWorkspaceLaunchWithoutActivation |
                        NSWorkspaceLaunchAsync |
                        NSWorkspaceLaunchNewInstance |
                        NSWorkspaceLaunchAndHide |
                        NSWorkspaceLaunchAndHideOthers));
    return launchApplication(applicationURL, items, flags,
                             [configuration objectForKey: NSWorkspaceLaunchConfigurationArguments],
                             [configuration objectForKey: NSWorkspaceLaunchConfigurationEnvironment],
                             [configuration objectForKey: NSWorkspaceLaunchConfigurationAppleEvent], error);
}

- (BOOL) launchAppWithBundleIdentifier: (NSString *) bundleIdentifier
                               options: (NSWorkspaceLaunchOptions) options
        additionalEventParamDescriptor: (NSAppleEventDescriptor *) descriptor
                       launchIdentifier: (NSNumber **) identifier {
    if (identifier != NULL)
        *identifier = nil;
    NSURL *url = [self URLForApplicationWithBundleIdentifier: bundleIdentifier];
    if (url == nil)
        return NO;
    NSDictionary *configuration = descriptor != nil
            ? [NSDictionary dictionaryWithObject: descriptor forKey: NSWorkspaceLaunchConfigurationAppleEvent] : nil;
    if (!applicationExists(url))
        return NO;
    NSError *error = nil;
    NSRunningApplication *application = openWithLaunchConfiguration(url, nil, options, configuration, &error);
    if (error != nil)
        return NO;
    if (identifier != NULL && [application processIdentifier] > 0)
        *identifier = [NSNumber numberWithInt: [application processIdentifier]];
    return YES;
}

- (NSRunningApplication *) openURL: (NSURL *) url
                            options: (NSWorkspaceLaunchOptions) options
                      configuration: (NSDictionary<NSString *, id> *) configuration
                              error: (NSError **) error
{
    // A file URL that names nothing gets the error of a missing file (observed on macOS 26.7.3:
    // NSCocoaErrorDomain, NSFileReadNoSuchFileError), as for a missing application.
    if ([url isFileURL] && !applicationExists(url)) {
        if (error != NULL)
            *error = errorForMissingApplication(url);
        return nil;
    }
    return openWithLaunchConfiguration(nil, url != nil ? [NSArray arrayWithObject: url] : nil, options, configuration, error);
}

- (NSRunningApplication *) openURLs: (NSArray<NSURL *> *) urls
               withApplicationAtURL: (NSURL *) applicationURL
                            options: (NSUInteger) options
                      configuration: (NSDictionary *) configuration
                              error: (NSError **) error
{
    if (applicationURL != nil && !applicationExists(applicationURL)) {
        if (error != NULL)
            *error = errorForMissingApplication(applicationURL);
        return nil;
    }
    return openWithLaunchConfiguration(applicationURL, urls, options, configuration, error);
}

- (NSRunningApplication *) launchApplicationAtURL: (NSURL *) url
                                          options: (NSWorkspaceLaunchOptions) options
                                    configuration: (NSDictionary<NSString *, id> *) configuration
                                            error: (NSError **) error
{
    if (!applicationExists(url)) {
        if (error != NULL)
            *error = errorForMissingApplication(url);
        return nil;
    }
    return openWithLaunchConfiguration(url, nil, options, configuration, error);
}

#pragma mark - Applications for items and the default application

- (NSArray<NSURL *> *) URLsForApplicationsToOpenURL: (NSURL *) url {
    CFArrayRef apps = url != nil ? LSCopyApplicationURLsForURL((CFURLRef) url, kLSRolesAll) : NULL;

    return apps != NULL ? [(NSArray *) apps autorelease] : [NSArray array];
}

- (NSArray<NSURL *> *) URLsForApplicationsWithBundleIdentifier: (NSString *) bundleIdentifier {
    CFArrayRef apps = bundleIdentifier != nil
            ? LSCopyApplicationURLsForBundleIdentifier((CFStringRef) bundleIdentifier, NULL)
            : NULL;

    return apps != NULL ? [(NSArray *) apps autorelease] : [NSArray array];
}

- (NSImage *) iconForContentType: (UTType *) contentType {
    return contentType != nil ? [self iconForFileType: [contentType identifier]] : nil;
}

// The default handler is stored under the application's bundle identifier. An application that is
// not there, or has no identifier, cannot be made the default.
static NSError *errorForDefaultApplication(NSURL *applicationURL, NSString **bundleIdentifier) {
    if (!applicationExists(applicationURL))
        return errorForMissingApplication(applicationURL);
    *bundleIdentifier = [[NSBundle bundleWithURL: applicationURL] bundleIdentifier];
    if (*bundleIdentifier == nil)
        return [NSError errorWithDomain: NSOSStatusErrorDomain code: kLSApplicationNotFoundErr userInfo: nil];
    return nil;
}

#if __BLOCKS__
- (void) _setDefaultApplicationAtURL: (NSURL *) applicationURL
                           forScheme: (NSString *) scheme
                         contentType: (NSString *) contentType
                   completionHandler: (void (^)(NSError *error)) completionHandler
{
    NSURL *application = [applicationURL retain];
    NSString *schemeCopy = [scheme copy];
    NSString *typeCopy = [contentType copy];
    void (^handler)(NSError *) = [completionHandler copy];

    runOnConcurrentQueue(^{
        NSString *bundleIdentifier = nil;
        NSError *error = errorForDefaultApplication(application, &bundleIdentifier);

        if (error == nil) {
            OSStatus status = schemeCopy != nil
                    ? LSSetDefaultHandlerForURLScheme((CFStringRef) schemeCopy, (CFStringRef) bundleIdentifier)
                    : LSSetDefaultRoleHandlerForContentType((CFStringRef) typeCopy, kLSRolesAll,
                                                            (CFStringRef) bundleIdentifier);
            if (status != noErr)
                error = [NSError errorWithDomain: NSOSStatusErrorDomain code: status userInfo: nil];
        }
        if (handler != nil)
            handler(error);
        [handler release];
        [typeCopy release];
        [schemeCopy release];
        [application release];
    });
}

- (void) setDefaultApplicationAtURL: (NSURL *) applicationURL
               toOpenURLsWithScheme: (NSString *) urlScheme
                  completionHandler: (void (^)(NSError *error)) completionHandler
{
    [self _setDefaultApplicationAtURL: applicationURL
                            forScheme: urlScheme
                          contentType: nil
                    completionHandler: completionHandler];
}

- (void) setDefaultApplicationAtURL: (NSURL *) applicationURL
                  toOpenContentType: (UTType *) contentType
                  completionHandler: (void (^)(NSError *error)) completionHandler
{
    [self _setDefaultApplicationAtURL: applicationURL
                            forScheme: nil
                          contentType: [contentType identifier]
                    completionHandler: completionHandler];
}

// The content type of the file is the one its name extension stands for.
- (void) setDefaultApplicationAtURL: (NSURL *) applicationURL
                    toOpenFileAtURL: (NSURL *) url
                  completionHandler: (void (^)(NSError *error)) completionHandler
{
    UTType *type = [[url pathExtension] length] > 0
            ? [UTType typeWithFilenameExtension: [url pathExtension]]
            : nil;

    if (type == nil) {
        NSError *error = [NSError errorWithDomain: NSCocoaErrorDomain
                                             code: NSFileReadUnknownError
                                         userInfo: url != nil ? [NSDictionary dictionaryWithObject: url forKey: NSURLErrorKey] : nil];
        void (^handler)(NSError *) = [completionHandler copy];

        runOnConcurrentQueue(^{
            if (handler != nil)
                handler(error);
            [handler release];
        });
        return;
    }
    [self setDefaultApplicationAtURL: applicationURL toOpenContentType: type completionHandler: completionHandler];
}
#endif /* __BLOCKS__ */

- (NSURL *) URLForApplicationToOpenURL: (NSURL *) url {
    if (url == nil)
        return nil;
    CFErrorRef error = NULL;
    CFURLRef appURL = LSCopyDefaultApplicationURLForURL((CFURLRef) url, kLSRolesAll, &error);
    if (error != NULL)
        CFRelease(error);
    if (appURL != NULL)
        return [(NSURL *) appURL autorelease];
    return nil;
}

- (NSURL *) URLForApplicationToOpenContentType: (UTType *) contentType {
    if (contentType == nil)
        return nil;
    return [(NSURL *) LSCopyDefaultApplicationURLForContentType((CFStringRef) [contentType identifier], kLSRolesAll, NULL) autorelease];
}

- (NSURL *) URLForApplicationWithBundleIdentifier: (NSString *) bundleIdentifier
{
    CFURLRef url;
    OSStatus status = LSFindApplicationForInfo(kLSUnknownCreator,
                                               (CFStringRef) bundleIdentifier,
                                               NULL, NULL, &url);

    if (status != noErr)
        return nil;

    return [(NSURL *) url autorelease];
}

// appName is a full path or the name of a registered application, either with or without ".app".
- (NSString *) fullPathForApplication: (NSString *) appName {
    if ([appName length] == 0)
        return nil;

    // A full path is the caller's own choice, ".." included: what it names, else the same with ".app"
    if ([appName hasPrefix: @"/"]) {
        NSFileManager *fileManager = [NSFileManager defaultManager];
        if ([fileManager fileExistsAtPath: appName])
            return appName;
        NSString *bundlePath = [appName stringByAppendingPathExtension: @"app"];
        return [fileManager fileExistsAtPath: bundlePath] ? bundlePath : nil;
    }

    // A relative path is not a name
    if ([appName rangeOfString: @"/"].location != NSNotFound)
        return nil;

    NSArray *names = [[appName pathExtension] caseInsensitiveCompare: @"app"] == NSOrderedSame
            ? [NSArray arrayWithObject: appName]
            : [NSArray arrayWithObjects: [appName stringByAppendingPathExtension: @"app"], appName, nil];

    for (NSString *name in names) {
        // Launch Services matches the end of a path: the slash keeps "Edit" from finding "TextEdit". The comparison
        // rejects what "%" or "_" matched in a Launch Services that reads them as wildcards.
        CFURLRef url = NULL;
        if (LSFindApplicationForInfo(kLSUnknownCreator, NULL, (CFStringRef) [@"/" stringByAppendingString: name], NULL,
                                     &url) != noErr)
            continue;
        NSString *path = [[(NSURL *) url autorelease] path];
        // Assumption: names are compared without regard to case.
        if ([[path lastPathComponent] caseInsensitiveCompare: name] == NSOrderedSame)
            return path;
    }
    return nil;
}

- (NSArray *) URLsForApplicationsToOpenContentType: (UTType *) contentType {
#ifdef __ppc__
    // UniformTypeIdentifiers is unavailable in this slice.
    return [NSArray array];
#else
    // Resolve the registered role handlers through the same Launch Services
    // bundle lookup used by the rest of the workspace.
    NSString *identifier = [contentType identifier];
    if ([identifier length] == 0)
        return [NSArray array];
    CFArrayRef handlers = LSCopyAllRoleHandlersForContentType((CFStringRef) identifier, kLSRolesAll);
    NSMutableOrderedSet *urls = [NSMutableOrderedSet orderedSet];
    for (NSString *bundle in (NSArray *) handlers)
        [urls addObjectsFromArray: [self URLsForApplicationsWithBundleIdentifier: bundle]];
    if (handlers != NULL)
        CFRelease(handlers);
    return [urls array];
#endif
}

#if __BLOCKS__
- (void) setDefaultApplicationAtURL: (NSURL *) applicationURL
        toOpenContentTypeOfFileAtURL: (NSURL *) fileURL
                  completionHandler: (void (^)(NSError *)) handler {
    [self setDefaultApplicationAtURL: applicationURL toOpenFileAtURL: fileURL completionHandler: handler];
}

// The names are an observation on macOS 10.14.4, 26.7.3 and 27.3: "a copy.txt",
// "a copy 2.txt". An item that cannot be copied does not stop the others.
- (void) duplicateURLs: (NSArray *) urls
      completionHandler: (void (^)(NSDictionary<NSURL *, NSURL *> *, NSError *)) handler {
    NSArray *items = [[urls copy] autorelease];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSFileManager *manager = [[[NSFileManager alloc] init] autorelease];
            NSMutableDictionary *results = [NSMutableDictionary dictionary];
            NSError *firstError = nil;
            for (NSURL *item in items) {
                NSError *error = nil;
                NSURL *directory = [item URLByDeletingLastPathComponent];
                NSString *name = [item lastPathComponent];
                if (![item isFileURL] || [name length] == 0 || ![[directory path] isAbsolutePath]) {
                    error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFileWriteUnsupportedSchemeError
                                             userInfo: nil];
                } else {
                    NSString *extension = [name pathExtension];
                    BOOL folder = NO;
                    // A dot in the name of a plain folder starts no extension.
                    if ([manager fileExistsAtPath: [item path] isDirectory: &folder] && folder &&
                        ![[NSWorkspace sharedWorkspace] isFilePackageAtPath: [item path]])
                        extension = @"";
                    NSString *base = [extension length] != 0 ? [name stringByDeletingPathExtension] : name;
                    // A copy of a copy is numbered on.
                    NSRange suffix = [base rangeOfString: @" copy( [0-9]+)?$" options: NSRegularExpressionSearch];
                    if (suffix.location != NSNotFound && suffix.location != 0)
                        base = [base substringToIndex: suffix.location];
                    for (NSUInteger number = 1; number <= 10000; number++) {
                        NSString *candidate = number == 1 ? [base stringByAppendingString: @" copy"] :
                                [NSString stringWithFormat: @"%@ copy %lu", base, (unsigned long) number];
                        if ([extension length] != 0)
                            candidate = [candidate stringByAppendingPathExtension: extension];
                        NSURL *target = [directory URLByAppendingPathComponent: candidate];
                        if ([manager copyItemAtURL: item toURL: target error: &error]) {
                            [results setObject: target forKey: item];
                            error = nil;
                            break;
                        }
                        if (![[error domain] isEqualToString: NSCocoaErrorDomain] ||
                            [error code] != NSFileWriteFileExistsError)
                            break;
                    }
                    if ([results objectForKey: item] == nil && error == nil)
                        error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFileWriteUnknownError userInfo: nil];
                }
                if (firstError == nil)
                    firstError = error;
            }
            if (handler != nil) {
                NSDictionary *completed = [[results copy] autorelease];
                dispatch_async(dispatch_get_main_queue(), ^{ handler(completed, firstError); });
            }
        }
    });
}
#endif

@end

@implementation NSWorkspaceOpenConfiguration (NSLaunchServicesOptions)
- (LSLaunchFlags) _launchFlags {
    return launchFlagsForConfiguration(self);
}
@end
