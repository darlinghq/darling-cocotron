// Copyright (C) 2026 Darling contributors
//
// A layer that is displayed at an empty size, or at one that is far too large for a bitmap, is not drawn, and the contents it
// had before are gone. Observed on macOS 26.7.3. The large sizes cannot be reserved anywhere, so the test needs no memory.
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int draws;

@interface DrawnLayer : CALayer
@end

@implementation DrawnLayer
- (void) drawInContext: (CGContextRef) context {
    draws++;
}
@end

int main(void) {
    @autoreleasepool {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(NULL, 4, 4, 8, 0, space, kCGImageAlphaPremultipliedFirst);
        CGImageRef image = CGBitmapContextCreateImage(context);
        static const CGSize sizes[] = {{20, 20}, {0, 0}, {0, 34}, {34, 0}, {4.95e16, 34}, {INFINITY, 34}};
        int failures = 0;

        for (int i = 0; i < 6; i++) {
            DrawnLayer *layer = [DrawnLayer layer];
            BOOL usual = i == 0;

            draws = 0;
            [layer setContents: (id) image];
            [layer setBounds: CGRectMake(0, 0, sizes[i].width, sizes[i].height)];
            [layer setNeedsDisplay];
            [layer displayIfNeeded];
            BOOL ok = draws == usual && ([layer contents] != nil) == usual && [layer contents] != (id) image;
            printf("%s: %gx%g: drawn %d times, contents %s\n", ok ? "ok" : "FAIL", sizes[i].width, sizes[i].height, draws,
                   [layer contents] == nil ? "none" : [layer contents] == (id) image ? "the old image" : "new");
            failures += !ok;
        }
        printf(failures ? "FAILED\n" : "ALL PASSED\n");
        return failures != 0;
    }
}
