// -[NSMenu propertiesToUpdate] (NSMenuProperties): valid only while the delegate's -menuNeedsUpdate: runs; anywhere
// else (outside a menu callback, in -menuHasKeyEquivalent:forEvent:target:action:, after -update, on a copy) it raises
// NSGenericException. Behaviour of macOS 10.14.4 and 26.7.3 through the public API. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

// -1 when it raised NSGenericException, -2 for another exception, else the mask
static long long maskOf(NSMenu *menu) {
    @try {
        return (long long) [menu propertiesToUpdate];
    } @catch (NSException *e) {
        return [[e name] isEqualToString: NSGenericException] ? -1 : -2;
    }
}

static const NSMenuProperties kSix = NSMenuPropertyItemTitle | NSMenuPropertyItemAttributedTitle |
        NSMenuPropertyItemKeyEquivalent | NSMenuPropertyItemImage | NSMenuPropertyItemEnabled |
        NSMenuPropertyItemAccessibilityDescription;

@interface PropDelegate : NSObject <NSMenuDelegate> {
@public
    long long inNeedsUpdate;
    int needsUpdateCalls;
    long long inKeyEquivalent;
    int keyEquivalentCalls;
}
@end

@implementation PropDelegate
- (void) menuNeedsUpdate: (NSMenu *) menu {
    needsUpdateCalls++;
    inNeedsUpdate = maskOf(menu);
}

- (void) menuWillOpen: (NSMenu *) menu {
    [menu performSelector: @selector(cancelTracking)
               withObject: nil
               afterDelay: 0.2
                  inModes: [NSArray arrayWithObjects: NSEventTrackingRunLoopMode, NSDefaultRunLoopMode, nil]];
}

- (BOOL) menuHasKeyEquivalent: (NSMenu *) menu forEvent: (NSEvent *) event target: (id *) target action: (SEL *) action {
    keyEquivalentCalls++;
    inKeyEquivalent = maskOf(menu);
    return NO;
}
@end

@interface PropTarget : NSObject
@end
@implementation PropTarget
- (void) act: (id) sender {}
@end

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"menu"] autorelease];
        PropDelegate *delegate = [[[PropDelegate alloc] init] autorelease];
        PropTarget *target = [[[PropTarget alloc] init] autorelease];
        [menu setDelegate: delegate];
        NSMenuItem *item = [menu addItemWithTitle: @"a" action: @selector(act:) keyEquivalent: @"k"];
        [item setTarget: target];

        expect(maskOf(menu) == -1, "outside a menu callback raises NSGenericException");

        [menu update];
        expect(maskOf(menu) == -1, "after -update raises NSGenericException");
        expect(delegate->needsUpdateCalls == 0, "-update does not send -menuNeedsUpdate:");

        NSEvent *event = [NSEvent keyEventWithType: NSEventTypeKeyDown
                                          location: NSZeroPoint
                                     modifierFlags: NSEventModifierFlagCommand
                                         timestamp: 0
                                      windowNumber: 0
                                           context: nil
                                        characters: @"k"
                       charactersIgnoringModifiers: @"k"
                                         isARepeat: NO
                                           keyCode: 40];
        [menu performKeyEquivalent: event];
        expect(delegate->keyEquivalentCalls >= 1, "the delegate is asked for key equivalents");
        expect(delegate->inKeyEquivalent == -1, "inside -menuHasKeyEquivalent:... raises NSGenericException");
        expect(maskOf(menu) == -1, "after -performKeyEquivalent: raises NSGenericException");

        [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(100, 100) inView: nil];
        expect(delegate->needsUpdateCalls >= 1, "showing the menu sends -menuNeedsUpdate:");
        expect(delegate->inNeedsUpdate >= 0 && ((NSMenuProperties) delegate->inNeedsUpdate & kSix) == kSix,
               "inside -menuNeedsUpdate: every NSMenuPropertyItem flag is set");
        expect(maskOf(menu) == -1, "after the menu was shown raises NSGenericException");

        expect(maskOf([[menu copy] autorelease]) == -1, "a copy raises NSGenericException outside a callback");
    }

    printf("%s\n", failures == 0 ? "ALL PASSED" : "FAILED");
    return failures == 0 ? 0 : 1;
}
