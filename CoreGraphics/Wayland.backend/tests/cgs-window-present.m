/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// A UI layer's window shows its backing through CoreGraphics (-[CGSWindow presentBackingBytes:...]) on Wayland: the
// backing given before the window is shown or configured is held and appears with the first frame, a scaled backing
// is shown at the window's size in points, and a later present replaces the content. The program prints "STAGE n"
// when a stage's content should be on the screen (the harness takes a screenshot then) and "RESULT" at the end.
// Colours: backing 400x200 pixels for a window of 200x100 points, four quadrants.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CGSWindow.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 400, H = 200 };
static uint32_t pixels[W * H];
static int applied;
static uint32_t scale120Seen;

static void fillQuadrants(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++)
            pixels[y * W + x] = y < H / 2 ? (x < W / 2 ? a : b) : (x < W / 2 ? c : d);
}

static void onEvent(CGSWindow *window, const CGSToplevelEvent *event, void *info) {
    if (event->kind == kCGSToplevelEventConfigured) {
        applied++;
        [window toplevelConfigureApplied];
    } else if (event->kind == kCGSToplevelEventPreferredScaleChanged) {
        scale120Seen = [window toplevelPreferredScale120];
    }
}

static void spin(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

// A holder the window retains for as long as the pixels are in use: a different object per backing.
@interface Backing : NSObject
@end
@implementation Backing
@end

int main(void) {
    @autoreleasepool {
        CGSToplevelAttributes attributes = {.frame = CGRectMake(100, 100, 200, 100), .unmanaged = NO, .translucent = YES};
        CGSWindow *window = _CGSNewToplevelWindow(&attributes);
        if (window == nil) {
            printf("RESULT failures=1 (no window)\n");
            return 1;
        }
        int failures = 0;
        [window setToplevelEventProc: onEvent info: NULL];
        [window setProperty: kCGSWindowTitle value: @"cgs-window-present"];
        // The window system's scale objects exist from the first question about the scale.
        uint32_t preferred = [window toplevelPreferredScale120];
        (void) preferred;
        [window setPresentedBackingScale: 240 integerScale: 2 logicalSize: CGSizeMake(200, 100)];

        // Before the window is shown: nothing is on the screen, the backing is held.
        Backing *first = [Backing new];
        fillQuadrants(0xFFFF0000, 0xFF00FF00, 0xFF0000FF, 0xFFFFFF00);
        if (![window presentBackingBytes: pixels width: W height: H bytesPerRow: W * 4 damage: CGRectMake(0, 0, W, H)
                                  opaque: YES owner: first]) {
            printf("FAIL presentBackingBytes refused a backing\n");
            failures++;
        }
        [first release];
        // A backing that does not fit is refused.
        if ([window presentBackingBytes: pixels width: W height: H bytesPerRow: W * 2 damage: CGRectMake(0, 0, W, H)
                                 opaque: YES owner: window]) {
            printf("FAIL a row shorter than the pixels was accepted\n");
            failures++;
        }
        if ([window presentBackingBytes: NULL width: W height: H bytesPerRow: W * 4 damage: CGRectMake(0, 0, W, H)
                                 opaque: YES owner: window]) {
            printf("FAIL a NULL backing was accepted\n");
            failures++;
        }

        [window orderWindow: kCGSOrderIn relativeTo: nil];
        for (int i = 0; i < 100 && applied == 0; i++)
            spin(0.05);
        if (applied == 0) {
            printf("FAIL no configure\n");
            failures++;
        }
        spin(1.5);
        printf("STAGE 1\n");
        fflush(stdout);
        spin(2.0);

        // The backing is read when it is shown: drawing into the same bytes and presenting the changed part shows the new content.
        fillQuadrants(0xFF000000, 0xFFFF8000, 0xFFFF00FF, 0xFF00FFFF);
        Backing *second = [Backing new];
        [window presentBackingBytes: pixels width: W height: H bytesPerRow: W * 4 damage: CGRectMake(0, 0, W, H / 2)
                             opaque: YES owner: second];
        [window presentBackingBytes: pixels width: W height: H bytesPerRow: W * 4 damage: CGRectMake(0, H / 2, W, H / 2)
                             opaque: YES owner: second];
        [second release];
        spin(1.5);
        printf("STAGE 2\n");
        fflush(stdout);
        spin(2.0);

        // A backing the owner replaced is not shown again, and the window shows nothing new until the next one.
        [window discardPresentedBacking];
        spin(0.3);
        printf("STAGE 3\n");
        fflush(stdout);
        spin(1.5);

        // After being hidden and shown again the backing that was last given appears again with the new role.
        fillQuadrants(0xFF800000, 0xFF008000, 0xFF000080, 0xFF808080);
        Backing *third = [Backing new];
        [window presentBackingBytes: pixels width: W height: H bytesPerRow: W * 4 damage: CGRectMake(0, 0, W, H) opaque: YES owner: third];
        [third release];
        spin(0.5);
        [window orderWindow: kCGSOrderOut relativeTo: nil];
        spin(0.5);
        applied = 0;
        [window orderWindow: kCGSOrderIn relativeTo: nil];
        for (int i = 0; i < 100 && applied == 0; i++)
            spin(0.05);
        spin(1.5);
        printf("STAGE 4\n");
        fflush(stdout);
        spin(2.0);

        printf("RESULT failures=%d\n", failures);
        return failures != 0;
    }
}
