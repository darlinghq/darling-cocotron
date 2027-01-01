// Build: clang -fno-objc-arc -framework AppKit -framework Foundation tests/appkit-pathcell-set-object-value.m -o appkit-pathcell-set-object-value
// Verifies that -[NSPathCell setObjectValue:] accepts NSURL and NSString
// values without throwing and rejects unsupported types.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static void report(int cond, const char *desc) {
    if (cond) {
        printf("PASS: %s\n", desc);
    } else {
        printf("FAIL: %s\n", desc);
        failures++;
    }
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSPathCell *cell = [[NSPathCell alloc] init];

    NSURL *tmpURL = [NSURL fileURLWithPath: @"/tmp"];
    BOOL threw = NO;
    @try {
        [cell setObjectValue: tmpURL];
    } @catch (NSException *ex) {
        (void) ex;
        threw = YES;
    }
    report(!threw, "setObjectValue: with NSURL does not throw");
    report([[cell URL] isEqual: tmpURL], "URL matches NSURL passed to setObjectValue:");
    report([[cell objectValue] isEqual: tmpURL], "objectValue matches NSURL");
    report([[cell pathComponentCells] count] > 0, "NSURL populates pathComponentCells");

    threw = NO;
    @try {
        [cell setObjectValue: @"/usr/bin"];
    } @catch (NSException *ex) {
        (void) ex;
        threw = YES;
    }
    report(!threw, "setObjectValue: with NSString does not throw");
    report([[cell URL] isFileURL], "URL from NSString is a file URL");
    report([[[cell URL] path] isEqualToString: @"/usr/bin"], "URL path matches NSString path");
    report([[cell objectValue] isEqual: [cell URL]], "objectValue matches URL for NSString path");
    report([[cell pathComponentCells] count] > 0, "NSString populates pathComponentCells");

    NSURL *webURL = [NSURL URLWithString: @"https://example.com/a/b"];
    threw = NO;
    @try {
        [cell setObjectValue: webURL];
    } @catch (NSException *ex) {
        (void) ex;
        threw = YES;
    }
    report(!threw, "setObjectValue: with non-file NSURL does not throw");
    report([[cell URL] isEqual: webURL], "URL matches non-file NSURL");
    report([[cell objectValue] isEqual: webURL], "objectValue matches non-file NSURL");

    NSURL *prevURL = [[[cell URL] retain] autorelease];
    threw = NO;
    @try {
        [cell setObjectValue: [NSNumber numberWithInt: 42]];
    } @catch (NSException *ex) {
        threw = [[ex name] isEqualToString: NSInternalInconsistencyException];
    }
    report(threw, "setObjectValue: with unsupported NSNumber throws");
    report([[cell URL] isEqual: prevURL], "failed setObjectValue: preserves previous URL");

    [cell release];
    [pool drain];
    return failures == 0 ? 0 : 1;
}
