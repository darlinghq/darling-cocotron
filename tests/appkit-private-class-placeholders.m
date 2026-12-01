// Copyright (C) 2026 fr4nck
//
// NSToolbarItemViewer, NSSymbolImageRep and NSCGImageRep, three AppKit class names outside the public documentation that
// DEVONthink 4 looks up with NSClassFromString. GUESS: they exist as empty classes whose superclasses are the public classes the
// names suggest, and nothing creates instances of them, so a membership test of an ordinary view or image representation
// answers NO. The test checks the lookups, the superclasses, that an ordinary instance is not a member, and that an instance
// of each class can be made. It does not check any behavior (there is none).
// Build: clang -fobjc-arc -framework AppKit appkit-private-class-placeholders.m
// Not covered: anything on macOS. On master the lookups return nil.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        Class viewer = NSClassFromString(@"NSToolbarItemViewer");
        Class symbol = NSClassFromString(@"NSSymbolImageRep");
        Class cg = NSClassFromString(@"NSCGImageRep");

        CHECK(viewer != Nil);
        CHECK(symbol != Nil);
        CHECK(cg != Nil);
        CHECK([viewer isSubclassOfClass:[NSView class]]);
        CHECK([symbol isSubclassOfClass:[NSImageRep class]]);
        CHECK([cg isSubclassOfClass:[NSImageRep class]]);

        NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:2 pixelsHigh:2
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0
            bitsPerPixel:0];
        CHECK(![view isKindOfClass:viewer]);
        CHECK(![bitmap isKindOfClass:symbol]);
        CHECK(![bitmap isKindOfClass:cg]);

        CHECK([[viewer alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] != nil);
        CHECK([[symbol alloc] init] != nil);
        CHECK([[cg alloc] init] != nil);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
