// Copyright (C) 2026 Lubos Dolezel
//
// -[NSProgressIndicator setAnimationDelay:] sets the time between the steps; it does not start the animation of a stopped
// indicator, and it changes the rate of a running one.
// https://developer.apple.com/documentation/appkit/nsprogressindicator/animationdelay
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface CountingIndicator : NSProgressIndicator {
@public
    int steps;
}
@end
@implementation CountingIndicator
- (void) animate: (id) sender {
    steps++;
    [super animate: sender];
}
@end

static void run(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CountingIndicator *bar = [[CountingIndicator alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)];

        [bar setUsesThreadedAnimation: NO];
        [bar setIndeterminate: YES];
        [bar setAnimationDelay: 0.02];
        run(0.3);
        CHECK(bar->steps == 0);

        [bar startAnimation: nil];
        run(0.5);
        CHECK(bar->steps >= 3);

        [bar setAnimationDelay: 100];
        bar->steps = 0;
        run(0.3);
        CHECK(bar->steps == 0);

        [bar setAnimationDelay: 0.02];
        run(0.5);
        CHECK(bar->steps >= 3);
        [bar stopAnimation: nil];
        bar->steps = 0;
        run(0.3);
        CHECK(bar->steps == 0);

        printf(failures ? "FAILED: %d checks\n" : "OK\n", failures);
        return failures != 0;
    }
}
