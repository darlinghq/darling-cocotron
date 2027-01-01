// Copyright (C) 2026 Darling Developers
//
// guest test (darling#3432, darling#3439): -[NSWorkspace iconForFile:] and iconForContentType: give the files an
// Xcode project holds (a folder, a .swift file, a .plist and a .xcodeproj package) their type icons, not the generic
// document icon (the public.data one). Icons are compared by their pixels, drawn at 32x32. Needs the
// LaunchServices type registry (launchservicesd); without it every type lookup fails and the icons fall back to
// the generic one, which is what both issues showed. Prints one line per check and exits 1 if any failed.
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, NSString *what)
{
    printf("%s: %s\n", ok ? "ok" : "FAIL", [what UTF8String]);
    fflush(stdout);
    if (!ok)
        failures++;
}

static NSData *pixels(NSImage *image)
{
    if (image == nil)
        return nil;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 32 pixelsHigh: 32
        bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
        bytesPerRow: 32 * 4 bitsPerPixel: 32] autorelease];
    unsigned char *data = [rep bitmapData];
    if (rep == nil || data == NULL)
        return nil;
    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
    if (ctx == nil)
        return nil;
    memset(data, 0, 32 * 32 * 4);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: ctx];
    [image drawInRect: NSMakeRect(0, 0, 32, 32) fromRect: NSZeroRect operation: NSCompositingOperationSourceOver fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    return [NSData dataWithBytes: data length: 32 * 32 * 4];
}

static BOOL same(NSImage *a, NSImage *b)
{
    NSData *pa = pixels(a);
    return pa != nil && [pa isEqual: pixels(b)];
}

// The type is looked up by name so the test links with AppKit alone; AppKit loads UniformTypeIdentifiers.
static UTType *typeWithIdentifier(NSString *identifier)
{
    return [NSClassFromString(@"UTType") typeWithIdentifier: identifier];
}

int main(void)
{
    @autoreleasepool
    {
        NSWorkspace *ws = [NSWorkspace sharedWorkspace];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"xcode-file-icons-%d", getpid()]];
        NSString *folder = [dir stringByAppendingPathComponent: @"Sources"];
        NSString *swift = [dir stringByAppendingPathComponent: @"main.swift"];
        NSString *plist = [dir stringByAppendingPathComponent: @"Info.plist"];
        NSString *project = [dir stringByAppendingPathComponent: @"App.xcodeproj"];
        @try {
            expect([fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL],
                @"create fixture Sources directory");
            expect([fm createDirectoryAtPath: project withIntermediateDirectories: YES attributes: nil error: NULL],
                @"create fixture App.xcodeproj directory");
            expect([@"print(1)\n" writeToFile: swift atomically: NO encoding: NSUTF8StringEncoding error: NULL],
                @"write fixture main.swift");
            expect([@"// !$*UTF8*$!\n{}\n" writeToFile: [project stringByAppendingPathComponent: @"project.pbxproj"]
                                           atomically: NO encoding: NSUTF8StringEncoding error: NULL],
                @"write fixture project.pbxproj");
            expect([@{ @"CFBundleName": @"App" } writeToFile: plist atomically: NO],
                @"write fixture Info.plist");

            NSImage *generic = [ws iconForFileType: @"public.data"];
            expect(generic != nil, @"the generic document icon (public.data) exists");

            NSImage *folderIcon = [ws iconForFile: folder];
            expect(folderIcon != nil && !same(folderIcon, generic), @"iconForFile: of a folder is not the generic icon");
            expect(same(folderIcon, [NSImage imageNamed: NSImageNameFolder]), @"iconForFile: of a folder is the folder image");
            UTType *folderType = typeWithIdentifier(@"public.folder");
            expect(folderType != nil, @"public.folder is a declared type");
            if (folderType != nil) {
                expect(same([ws iconForContentType: folderType], folderIcon),
                    @"iconForContentType: public.folder is the folder's icon");
            }

            NSImage *swiftIcon = [ws iconForFile: swift];
            expect(swiftIcon != nil && !same(swiftIcon, generic), @"iconForFile: of a .swift file is not the generic icon");
            UTType *swiftType = typeWithIdentifier(@"public.swift-source");
            expect(swiftType != nil, @"public.swift-source is a declared type");
            if (swiftType != nil) {
                NSImage *swiftByType = [ws iconForContentType: swiftType];
                expect(swiftByType != nil && !same(swiftByType, generic),
                    @"iconForContentType: public.swift-source is not the generic icon");
                expect(same(swiftByType, swiftIcon), @"iconForContentType: public.swift-source is the .swift file's icon");
            }

            // Darling ships no property list icon: com.apple.property-list conforms to public.data only, so a .plist
            // gets the generic icon (macOS draws one of its own). Only the two lookups are checked to agree.
            NSImage *plistIcon = [ws iconForFile: plist];
            expect(plistIcon != nil, @"iconForFile: of a .plist gives an icon");
            UTType *plistType = typeWithIdentifier(@"com.apple.property-list");
            expect(plistType != nil, @"com.apple.property-list is a declared type");
            if (plistType != nil) {
                expect(same([ws iconForContentType: plistType], plistIcon),
                    @"iconForContentType: com.apple.property-list is the .plist file's icon");
            }
            printf("info: the .plist icon %s the generic icon\n", same(plistIcon, generic) ? "is" : "is not");
            fflush(stdout);

            NSImage *projectIcon = [ws iconForFile: project];
            expect(projectIcon != nil && !same(projectIcon, generic), @"iconForFile: of a .xcodeproj is not the generic icon");
            // com.apple.xcode.project is declared by Xcode; without Xcode registered there is no such type.
            UTType *projectType = typeWithIdentifier(@"com.apple.xcode.project");
            if (projectType != nil) {
                NSImage *projectByType = [ws iconForContentType: projectType];
                expect(projectByType != nil && !same(projectByType, generic),
                    @"iconForContentType: com.apple.xcode.project is not the generic icon");
            } else {
                printf("skip: com.apple.xcode.project is not declared (Xcode is not registered)\n");
                fflush(stdout);
            }
        } @finally {
            [fm removeItemAtPath: dir error: NULL];
        }
    }
    printf("rc=%d\n", failures ? 1 : 0);
    fflush(stdout);
    return failures ? 1 : 0;
}
