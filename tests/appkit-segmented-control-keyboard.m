// CFLAGS: -framework Foundation -framework AppKit
//
// -[NSSegmentedCell makeNextSegmentKey] and -makePreviousSegmentKey select the segment to the right or to the left and
// wrap at the ends (documented). With full keyboard access on, the arrow keys do the same on a focused control that
// selects one segment, and send the action; any other arrow press goes to the superview. The choice of arrow keys,
// passing over disabled segments, starting at an end when nothing is selected and leaving the other tracking modes alone
// are Darling's choices, not measured on macOS.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface Target : NSObject {
@public
    int actions;
}
- (void) act: (id) sender;
@end

@implementation Target
- (void) act: (id) sender
{
    actions++;
}
@end

// A superview that counts the keys the control passes up
@interface Catcher : NSView {
@public
    int keys;
}
@end

@implementation Catcher
- (void) keyDown: (NSEvent *) event
{
    keys++;
}
@end

static void set_mode(id value)
{
    CFPreferencesSetValue(CFSTR("AppleKeyboardUIMode"), (CFPropertyListRef) value, kCFPreferencesAnyApplication,
                          kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
}

static void press(NSWindow *window, unichar key, NSUInteger modifiers)
{
    NSString *characters = [NSString stringWithCharacters: &key length: 1];

    [window sendEvent: [NSEvent keyEventWithType: NSKeyDown
                                        location: NSZeroPoint
                                   modifierFlags: modifiers
                                       timestamp: 0
                                    windowNumber: [window windowNumber]
                                         context: nil
                                      characters: characters
                     charactersIgnoringModifiers: characters
                                       isARepeat: NO
                                         keyCode: key == NSLeftArrowFunctionKey ? 123 : 124]];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        id saved = [(id) CFPreferencesCopyValue(CFSTR("AppleKeyboardUIMode"), kCFPreferencesAnyApplication,
                                                 kCFPreferencesCurrentUser, kCFPreferencesAnyHost) autorelease];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: YES];
        NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(10, 40, 240, 24)];
        NSSegmentedCell *cell = [control cell];
        Target *target = [[Target alloc] init];

        [control setSegmentCount: 4];
        [control setEnabled: NO forSegment: 2];
        [control setTarget: target];
        [control setAction: @selector(act:)];
        Catcher *catcher = [[Catcher alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)];

        [[window contentView] addSubview: catcher];
        [catcher addSubview: control];

        [control setNeedsDisplay: NO];
        [cell makeNextSegmentKey];
        expect([control selectedSegment] == 0, "next with no selection selects the first segment");
        expect([control needsDisplay], "the control is redrawn");
        [cell makeNextSegmentKey];
        expect([control selectedSegment] == 1, "next selects the segment to the right");
        [cell makeNextSegmentKey];
        expect([control selectedSegment] == 3, "next passes over a disabled segment");
        [cell makeNextSegmentKey];
        expect([control selectedSegment] == 0, "next wraps from the last segment");
        [cell makePreviousSegmentKey];
        expect([control selectedSegment] == 3, "previous wraps from the first segment");
        [cell makePreviousSegmentKey];
        expect([control selectedSegment] == 1, "previous passes over a disabled segment");
        expect(![control isSelectedForSegment: 3], "the segment left behind is not selected");
        [control setSelectedSegment: -1];
        [cell makePreviousSegmentKey];
        expect([control selectedSegment] == 3, "previous with no selection selects the last segment");
        [control setSegmentCount: 2];
        // Removing the selected segment leaves none selected
        [control setSelectedSegment: 0];
        [control setEnabled: NO forSegment: 0];
        [control setEnabled: NO forSegment: 1];
        [cell makeNextSegmentKey];
        expect([control selectedSegment] == 0, "with every segment disabled the selection stays");
        [control setSegmentCount: 0];
        [cell makeNextSegmentKey];
        [cell makePreviousSegmentKey];
        expect([control segmentCount] == 0, "no segments is harmless");
        expect(target->actions == 0, "the cell methods send no action");

        [control setSegmentCount: 3];
        [control setSelectedSegment: 0];
        expect([window makeFirstResponder: control], "the control takes focus");

        set_mode(nil);
        press(window, NSRightArrowFunctionKey, NSFunctionKeyMask | NSNumericPadKeyMask);
        expect([control selectedSegment] == 0 && target->actions == 0 && catcher->keys == 1,
               "without full keyboard access an arrow goes to the superview");

        set_mode([NSNumber numberWithInt: 2]);
        press(window, NSRightArrowFunctionKey, NSFunctionKeyMask | NSNumericPadKeyMask);
        expect([control selectedSegment] == 1 && target->actions == 1, "right arrow selects the next segment and acts");
        press(window, NSLeftArrowFunctionKey, NSFunctionKeyMask | NSNumericPadKeyMask);
        expect([control selectedSegment] == 0 && target->actions == 2, "left arrow selects the previous segment and acts");
        expect(catcher->keys == 1, "a handled arrow stops at the control");

        static const NSUInteger modifiers[4] = {NSShiftKeyMask, NSControlKeyMask, NSAlternateKeyMask, NSCommandKeyMask};
        static const char *const modified[4] = {"Shift arrow is passed up", "Control arrow is passed up",
                                                "Option arrow is passed up", "Command arrow is passed up"};
        for (int i = 0; i < 4; i++) {
            int keys = catcher->keys;

            press(window, NSRightArrowFunctionKey, NSFunctionKeyMask | modifiers[i]);
            expect([control selectedSegment] == 0 && target->actions == 2 && catcher->keys == keys + 1, modified[i]);
        }

        [control setEnabled: NO forSegment: 1];
        [control setEnabled: NO forSegment: 2];
        press(window, NSRightArrowFunctionKey, NSFunctionKeyMask);
        expect([control selectedSegment] == 0 && target->actions == 2, "an arrow that moves nothing sends no action");
        [control setEnabled: YES forSegment: 1];

        int keys = catcher->keys;
        [control setEnabled: NO];
        press(window, NSRightArrowFunctionKey, NSFunctionKeyMask);
        expect([control selectedSegment] == 0 && target->actions == 2 && catcher->keys == keys + 1,
               "a disabled control passes arrows up");
        [control setEnabled: YES];

        static const NSSegmentSwitchTracking others[2] = {NSSegmentSwitchTrackingSelectAny,
                                                          NSSegmentSwitchTrackingMomentary};
        for (int i = 0; i < 2; i++) {
            [control setTrackingMode: others[i]];
            keys = catcher->keys;
            press(window, NSRightArrowFunctionKey, NSFunctionKeyMask);
            expect(catcher->keys == keys + 1 && target->actions == 2,
                   i == 0 ? "a select-any control passes arrows up" : "a momentary control passes arrows up");
            [cell makeNextSegmentKey];
            expect([control selectedSegment] == 0, i == 0 ? "next leaves a select-any control alone"
                                                          : "next leaves a momentary control alone");
            [cell makePreviousSegmentKey];
            expect([control selectedSegment] == 0, i == 0 ? "previous leaves a select-any control alone"
                                                          : "previous leaves a momentary control alone");
        }

        [window makeFirstResponder: nil];
        set_mode(saved);
    }
    if (failures)
        printf("FAILED %d\n", failures);
    else
        puts("ALL PASSED");
    return failures ? 1 : 0;
}
