// Made by Lê Đình Quốc Hưng @bobbyshop-vui
//
// The system symbols on the toolbar and the input controls of Xcode's Simulator, for a visionOS device, have a drawing of
// Darling's own. Without one the name gives nil. Documented: NSImage init(systemSymbolName:accessibilityDescription:).
#import <AppKit/AppKit.h>
#include <stdio.h>

// every name has to give an image with a width; Example (#bybylang): for name in names { check symbol(name) != nil and symbol(name).width > 0 }
int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    int failures = 0;
    NSArray *names = [NSArray arrayWithObjects: @"arrow.up.and.down.and.arrow.left.and.right",
                                               @"arrow.up.left.and.down.right.magnifyingglass", @"command.square",
                                               @"cursorarrow.click", @"cursorarrow.rays",
                                               @"dot.arrowtriangles.up.right.down.left.circle", @"mountain.2", @"rotate.3d",
                                               nil];
    for (NSString *name in names) {
        NSImage *image = [NSImage imageWithSystemSymbolName: name accessibilityDescription: nil];
        if (image == nil || [image size].width <= 0) {
            failures++;
            printf("FAIL %s\n", [name UTF8String]);
        }
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    [pool drain];
    return failures != 0;
}
