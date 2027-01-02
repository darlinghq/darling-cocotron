// Link with AppKit and Foundation. Run with no arguments.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int g_failures = 0;

static void check(BOOL cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        g_failures++;
    } else {
        printf("PASS: %s\n", msg);
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    // 1. NSButton getPeriodicDelay:interval: and setPeriodicDelay:interval:
    NSButton *btn = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 30)];
    float delay = -1.0f, interval = -1.0f;
    [btn getPeriodicDelay: &delay interval: &interval];
    check(fabsf(delay - 0.4f) < 0.001f && fabsf(interval - 0.075f) < 0.001f,
          "NSButton getPeriodicDelay:interval: returns cell defaults (0.4, 0.075)");

    [btn setPeriodicDelay: 0.25f interval: 0.05f];
    delay = -1.0f;
    interval = -1.0f;
    [btn getPeriodicDelay: &delay interval: &interval];
    check(fabsf(delay - 0.25f) < 0.001f && fabsf(interval - 0.05f) < 0.001f,
          "NSButton setPeriodicDelay:interval: updates cell values");

    // Values above Apple's documented 60-second maximum are clamped to 60.0
    [btn setPeriodicDelay: 100.0f interval: 120.0f];
    [btn getPeriodicDelay: &delay interval: &interval];
    check(fabsf(delay - 60.0f) < 0.001f && fabsf(interval - 60.0f) < 0.001f,
          "NSButton setPeriodicDelay:interval: clamps values above 60.0s to 60.0s");

    // NULL pointer arguments must be tolerated safely
    [btn getPeriodicDelay: NULL interval: &interval];
    [btn getPeriodicDelay: &delay interval: NULL];
    [btn getPeriodicDelay: NULL interval: NULL];
    check(fabsf(delay - 60.0f) < 0.001f && fabsf(interval - 60.0f) < 0.001f,
          "NSButton getPeriodicDelay:interval: tolerates NULL out-params");
    [btn release];

    // 2. NSCursor mouseEntered: and mouseExited:
    NSCursor *arrow = [NSCursor arrowCursor];
    NSCursor *ibeam = [NSCursor IBeamCursor];
    NSCursor *cross = [NSCursor crosshairCursor];

    [arrow set];
    check([NSCursor currentCursor] == arrow, "currentCursor starts as arrow");

    [ibeam setOnMouseEntered: NO];
    [ibeam mouseEntered: nil];
    check([NSCursor currentCursor] == arrow, "mouseEntered: does not set cursor when isSetOnMouseEntered is NO");

    [ibeam setOnMouseEntered: YES];
    [ibeam mouseEntered: nil];
    check([NSCursor currentCursor] == ibeam, "mouseEntered: sets cursor when isSetOnMouseEntered is YES");
    [NSCursor pop];
    check([NSCursor currentCursor] == ibeam, "mouseEntered: replaces top of cursor stack via set (not push)");
    [ibeam setOnMouseEntered: NO];

    [cross setOnMouseExited: NO];
    [cross mouseExited: nil];
    check([NSCursor currentCursor] == ibeam, "mouseExited: does not set cursor when isSetOnMouseExited is NO");

    [cross setOnMouseExited: YES];
    [cross mouseExited: nil];
    check([NSCursor currentCursor] == cross, "mouseExited: sets cursor when isSetOnMouseExited is YES");
    [NSCursor pop];
    check([NSCursor currentCursor] == cross, "mouseExited: replaces top of cursor stack via set (not push)");
    [cross setOnMouseExited: NO];

    [pool drain];
    if (g_failures == 0) {
        puts("ALL PASSED");
        return 0;
    }
    fprintf(stderr, "TOTAL FAILURES: %d\n", g_failures);
    return 1;
}
