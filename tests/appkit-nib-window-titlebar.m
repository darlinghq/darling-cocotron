// Copyright (C) 2026 Lubos Dolezel
//
// A window loaded from a nib has the transparent title bar and the title visibility that the nib says, which
// Interface Builder offers for every window. macOS 26.7.3 applies both (black-box observation on a compiled nib).
// The nib content is a keyed archive of a window template written out here. It orders no window in.
// Prints PASS, or the failures with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static NSString *uid(int n)
{
    return [NSString stringWithFormat: @"<dict><key>CF$UID</key><integer>%d</integer></dict>", n];
}

// The archive of a nib with one top-level object, a window template
static NSData *nibArchive(NSUInteger mask, BOOL transparent, NSInteger visibility)
{
    NSString *xml = [NSString stringWithFormat:
        @"<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>"
        @"<key>$version</key><integer>100000</integer><key>$archiver</key><string>NSKeyedArchiver</string>"
        @"<key>$top</key><dict><key>IB.objectdata</key>%@</dict>"
        @"<key>$objects</key><array><string>$null</string>"
        // 1: the object data: the template is a child of the file's owner (4)
        @"<dict><key>$class</key>%@<key>NSRoot</key>%@<key>NSObjectsKeys</key>%@<key>NSObjectsValues</key>%@"
        @"<key>NSConnections</key>%@<key>NSVisibleWindows</key>%@</dict>"
        // 2: its class
        @"<dict><key>$classname</key><string>NSIBObjectData</string><key>$classes</key>"
        @"<array><string>NSIBObjectData</string><string>NSObject</string></array></dict>"
        // 3: the template
        @"<dict><key>$class</key>%@<key>NSWindowStyleMask</key><integer>%lu</integer>"
        @"<key>NSWindowBacking</key><integer>2</integer><key>NSWindowRect</key>%@"
        @"<key>NSScreenRect</key>%@<key>NSWindowTitle</key>%@<key>NSWindowClass</key>%@"
        @"<key>NSTitlebarAppearsTransparent</key>%@<key>NSWindowTitleVisibility</key><integer>%ld</integer></dict>"
        // 4: the file's owner
        @"<dict><key>$class</key>%@<key>NSClassName</key>%@</dict>"
        // 5 to 7: the arrays and the set of the object data
        @"<dict><key>$class</key>%@<key>NS.objects</key><array>%@</array></dict>"
        @"<dict><key>$class</key>%@<key>NS.objects</key><array>%@</array></dict>"
        @"<dict><key>$class</key>%@<key>NS.objects</key><array/></dict>"
        // 8 to 10: the classes of the template, the owner, arrays
        @"<dict><key>$classname</key><string>NSWindowTemplate</string><key>$classes</key>"
        @"<array><string>NSWindowTemplate</string><string>NSObject</string></array></dict>"
        @"<dict><key>$classname</key><string>NSCustomObject</string><key>$classes</key>"
        @"<array><string>NSCustomObject</string><string>NSObject</string></array></dict>"
        @"<dict><key>$classname</key><string>NSMutableArray</string><key>$classes</key>"
        @"<array><string>NSMutableArray</string><string>NSArray</string><string>NSObject</string></array></dict>"
        // 11 to 14: strings
        @"<string>{{100, 100}, {300, 200}}</string><string>{{0, 0}, {1600, 1000}}</string>"
        @"<string>title</string><string>NSWindow</string><string>NSObject</string>"
        @"<dict><key>$class</key>%@<key>NS.objects</key><array>%@</array></dict>"
        @"<dict><key>$classname</key><string>NSMutableSet</string><key>$classes</key>"
        @"<array><string>NSMutableSet</string><string>NSSet</string><string>NSObject</string></array></dict>"
        @"</array></dict></plist>",
        uid(1), uid(2), uid(4), uid(5), uid(6), uid(7), uid(16),
        uid(8), (unsigned long) mask, uid(11), uid(12), uid(13), uid(14),
        transparent ? @"<true/>" : @"<false/>", (long) visibility,
        uid(9), uid(15),
        uid(10), uid(3), uid(10), uid(4), uid(10), uid(17), uid(3)];
    return [xml dataUsingEncoding: NSUTF8StringEncoding];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        static const struct { BOOL transparent; NSInteger visibility; } cases[] = {
            {NO, NSWindowTitleVisible}, {YES, NSWindowTitleVisible}, {NO, NSWindowTitleHidden}, {YES, NSWindowTitleHidden},
        };

        for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            NSUInteger mask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskFullSizeContentView;
            NSNib *nib = [[NSNib alloc] initWithNibData: nibArchive(mask, cases[i].transparent, cases[i].visibility)
                                                 bundle: nil];
            NSArray *top = nil;
            NSWindow *window = nil;

            if ([nib instantiateWithOwner: nil topLevelObjects: &top]) {
                for (id object in top)
                    if ([object isKindOfClass: [NSWindow class]])
                        window = object;
            }
            if (window == nil || [window titlebarAppearsTransparent] != cases[i].transparent ||
                [window titleVisibility] != cases[i].visibility) {
                printf("FAIL: transparent %d, visibility %ld load as %d, %ld\n", cases[i].transparent,
                       (long) cases[i].visibility, (int) [window titlebarAppearsTransparent],
                       (long) [window titleVisibility]);
                failures++;
            }
            [nib release];
        }
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
