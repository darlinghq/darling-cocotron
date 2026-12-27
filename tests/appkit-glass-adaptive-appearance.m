// Copyright (C) 2026 Darling contributors
// CFLAGS: -framework AppKit
//
// The private _adaptiveAppearance of NSGlassEffectView (QUIRK in AppKit/NSGlassEffectView.m): it starts at 2 and keeps
// 0, 1 and 2, as on macOS 26.7.3. It makes no window. Exit status: the number of failed checks.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

@interface NSGlassEffectView (Private)
- (NSInteger) _adaptiveAppearance;
- (void) set_adaptiveAppearance: (NSInteger) value;
@end

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void) {
    @autoreleasepool {
        Class glass = [NSGlassEffectView class];
        BOOL implemented = [glass instancesRespondToSelector: @selector(_adaptiveAppearance)] &&
                           [glass instancesRespondToSelector: @selector(set_adaptiveAppearance:)];
        expect(implemented, "NSGlassEffectView has the property");
        expect(![NSView instancesRespondToSelector: @selector(set_adaptiveAppearance:)], "NSView does not have it");
        if (implemented) {
            NSMethodSignature *setter = [glass instanceMethodSignatureForSelector: @selector(set_adaptiveAppearance:)];
            expect(strcmp([setter getArgumentTypeAtIndex: 2], @encode(NSInteger)) == 0, "the value is an NSInteger");

            NSGlassEffectView *view = [[[NSGlassEffectView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
            expect([view _adaptiveAppearance] == 2, "it starts at 2");
            for (NSInteger value = 0; value <= 2; value++) {
                [view set_adaptiveAppearance: value];
                expect([view _adaptiveAppearance] == value, "it keeps the value");
            }
        }
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures;
}
