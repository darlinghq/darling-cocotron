// An application can hold back the question for its first window while it launches, as Mail does.
// Link with the candidate AppKit, without ARC. Prints PASS, or the failures with a non-zero exit status.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

@interface NSApplication (ReopeningProbe)
- (void) _delayReopening;
- (void) _continueReopening;
@end

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Delegate : NSObject <NSApplicationDelegate>
@end

@implementation Delegate {
    int asked;
}

- (BOOL) applicationOpenUntitledFile: (NSApplication *) sender {
    asked++;
    return YES;
}

- (void) applicationWillFinishLaunching: (NSNotification *) note {
    [NSApp _delayReopening];
}

- (void) applicationDidFinishLaunching: (NSNotification *) note {
    CHECK(asked == 0);
    [self performSelector: @selector(goOn) withObject: nil afterDelay: 0.5];
}

- (void) goOn {
    CHECK(asked == 0);
    [NSApp _continueReopening];
    CHECK(asked == 1);
    [NSApp _continueReopening];
    CHECK(asked == 1);

    // Nothing was held back during this delay.
    [NSApp _delayReopening];
    [NSApp _continueReopening];
    CHECK(asked == 1);
    puts(failures ? "FAILED" : "PASS");
    fflush(stdout);
    exit(failures != 0);
}

@end

int main(void) {
    @autoreleasepool {
        setenv("SCDontUseServer", "1", 1); // no launch event comes, so do not wait for one
        alarm(60); // an exception inside -run is only logged, and the application would go on
        [NSApplication sharedApplication];
        if (![NSApp respondsToSelector: @selector(_delayReopening)] || ![NSApp respondsToSelector: @selector(_continueReopening)]) {
            puts("FAILED: NSApplication lacks the methods");
            return 1;
        }
        [NSApp setDelegate: [Delegate new]];
        [NSApp run];
    }
    puts("FAILED: the application stopped");
    return 1;
}
