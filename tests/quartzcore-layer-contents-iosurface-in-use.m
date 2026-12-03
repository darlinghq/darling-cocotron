// Copyright (C) 2026 Lubos Dolezel
//
// A layer that shows an IOSurface uses it, as the window server does on macOS: IOSurfaceIsInUse
// is true for a surface that is a layer's contents, and false again once the layer shows
// something else, is cleared, or goes away. A process that rotates through a pool of surfaces
// (Chromium's software compositor) asks IOSurfaceIsInUse to pick one it may draw into; if a layer
// that shows a surface does not count, it is drawn into while it is on screen.
// Exit 1: the surface is not in use (or wrong count) while a layer shows it; 2: replaced surface
// still in use; 3: cleared surface still in use; 4: freed layer still uses its surface;
// 5: setting the same surface again (including after a seed bump) changed its count;
// 6: multi-layer sharing use count wrong; 7: non-IOSurface contents broke use count; 0: correct.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <IOSurface/IOSurface.h>
#include <stdio.h>

static IOSurfaceRef makeSurface(void) {
    NSDictionary *properties = @{
        (id) kIOSurfaceWidth: @16,
        (id) kIOSurfaceHeight: @16,
        (id) kIOSurfaceBytesPerElement: @4,
        (id) kIOSurfacePixelFormat: @((uint32_t) 'BGRA'),
    };
    return IOSurfaceCreate((CFDictionaryRef) properties);
}

int main(void) {
    @autoreleasepool {
        IOSurfaceRef first = makeSurface(), second = makeSurface();
        if (first == NULL || second == NULL) {
            fprintf(stderr, "cannot create surfaces\n");
            return 100;
        }
        if (IOSurfaceIsInUse(first) || IOSurfaceIsInUse(second)) {
            fprintf(stderr, "a new surface is in use\n");
            return 101;
        }

        CALayer *layer = [[CALayer alloc] init];
        layer.contents = (id) first;
        if (!IOSurfaceIsInUse(first) || IOSurfaceGetUseCount(first) != 1) {
            fprintf(stderr, "a surface a layer shows is not in use (count=%d)\n", IOSurfaceGetUseCount(first));
            return 1;
        }

        // Re-setting the same surface before switching must not double-increment its count.
        layer.contents = (id) first;
        layer.contents = (id) second;
        if (IOSurfaceIsInUse(first) || IOSurfaceGetUseCount(first) != 0) {
            fprintf(stderr, "a surface the layer replaced is still in use (count=%d)\n", IOSurfaceGetUseCount(first));
            return 2;
        }
        if (!IOSurfaceIsInUse(second) || IOSurfaceGetUseCount(second) != 1) {
            fprintf(stderr, "the new surface is not in use (count=%d)\n", IOSurfaceGetUseCount(second));
            return 1;
        }

        // Non-IOSurface contents must replace an IOSurface cleanly and release without crashing.
        NSObject *plain = [[NSObject alloc] init];
        layer.contents = plain;
        if (IOSurfaceIsInUse(second) || IOSurfaceGetUseCount(second) != 0) {
            fprintf(stderr, "replacing an IOSurface with a plain object left it in use\n");
            return 7;
        }
        layer.contents = (id) first;
        [plain release];
        if (!IOSurfaceIsInUse(first) || IOSurfaceGetUseCount(first) != 1) {
            fprintf(stderr, "replacing a plain object with an IOSurface did not increment use count\n");
            return 7;
        }

        layer.contents = nil;
        if (IOSurfaceIsInUse(first) || IOSurfaceIsInUse(second)) {
            fprintf(stderr, "a surface is still in use after the contents were cleared\n");
            return 3;
        }

        // Re-setting the same surface after a write lock bumps its seed must keep use count at 1.
        layer.contents = (id) second;
        uint32_t seedBefore = IOSurfaceGetSeed(second);
        IOSurfaceLock(second, 0, NULL);
        IOSurfaceUnlock(second, 0, NULL);
        if (IOSurfaceGetSeed(second) == seedBefore) {
            fprintf(stderr, "write lock did not bump surface seed\n");
            return 102;
        }
        int32_t before = IOSurfaceGetUseCount(second);
        layer.contents = (id) second;
        if (before != 1 || IOSurfaceGetUseCount(second) != 1 || !IOSurfaceIsInUse(second)) {
            fprintf(stderr, "setting the same surface after a seed bump changed its count (%d -> %d)\n",
                    before, IOSurfaceGetUseCount(second));
            return 5;
        }

        // Two layers sharing the same surface hold independent use counts (1 -> 2 -> 1 -> 0).
        CALayer *other = [[CALayer alloc] init];
        other.contents = (id) second;
        if (IOSurfaceGetUseCount(second) != 2 || !IOSurfaceIsInUse(second)) {
            fprintf(stderr, "second layer did not increment shared surface count (count=%d)\n",
                    IOSurfaceGetUseCount(second));
            return 6;
        }
        [layer release];
        if (IOSurfaceGetUseCount(second) != 1 || !IOSurfaceIsInUse(second)) {
            fprintf(stderr, "releasing first layer broke shared surface count (count=%d)\n",
                    IOSurfaceGetUseCount(second));
            return 6;
        }
        [other release];
        if (IOSurfaceIsInUse(second) || IOSurfaceGetUseCount(second) != 0) {
            fprintf(stderr, "a surface is still in use after its last layer was freed (count=%d)\n",
                    IOSurfaceGetUseCount(second));
            return 4;
        }

        CFRelease(first);
        CFRelease(second);
        puts("PASS: a layer uses the IOSurface it shows");
        return 0;
    }
}
