/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Which menu item an event made from a CGEvent (+eventWithCGEvent:, what the window system delivers) performs, for letter
// equivalents: Shift is respected exactly (an equivalent asks for Shift when it is uppercase or its mask has Shift), the
// letter is compared ignoring case, and a matching item that is disabled or fails validation does not consume the key:
// the search goes on to an enabled twin. Events built with +keyEventWithType: keep the rule of
// appkit-menu-key-equivalent-shifted-characters.m (Shift ignored, the disabled match consumes the key); a few rows pin
// that beside the others.
//
// Every row is a layout ("title:key:mask:opts" separated by blanks; mask letters c Command, s Shift; opts x disabled
// by setEnabled:NO (the menu does not enable its items itself), v fails validation (the menu does)) and the item that
// each event performs ("." no match, "!" consumed without performing anything). The CGEvent rows are the observations of
// macOS 26.1 (tier 2, probe p31-keyequiv-matrix.m, columns "real Cmd" and "real CmdShift" of the same layouts) for the
// key codes 11 (b) and 16 (y) of a US layout. They are consistent with Command+B performing Build on a Mac in
// the menu of a real application that lists Analyze ("b", Command and Shift) before Build ("b", Command), if such an
// application sets its items as it does under this AppKit (an inference, not part of the probe).
// CONFLICT: the "real" rows pinned from macOS 26.7.3 in appkit-menu-key-equivalent-shifted-characters.m (observations of
// events AppKit made from a CGEvent as well) say the opposite for an "z" item with Command and Shift (it takes Command+z
// there). 26.7.3 is the newer system. The source of the older probe is not available here to compare event construction,
// dispatch path or key window state with p31, so the two are not reconciled; the older rows are built there with
// +keyEventWithType: and are kept as they are for such events. Whether a +keyEventWithType: event that is posted and
// dequeued follows the CGEvent rule, and what Caps Lock, Option and Control do to letters, was not probed.
// Test: this program (test_quirk_cgevent_key_equivalents_respect_shift_and_skip_disabled)
// Needs no window server.
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;

@interface Target : NSObject {
@public
    NSString *last;
}
- (void) fire: (id) sender;
- (BOOL) validateMenuItem: (NSMenuItem *) item;
@end

@implementation Target
- (void) fire: (id) sender { last = [(NSMenuItem *) sender title]; }
// tag 99 fails validation
- (BOOL) validateMenuItem: (NSMenuItem *) item { return [item tag] != 99; }
@end

static Target *target;

static NSEvent *cgEvent(unsigned short code, NSUInteger flags) {
    CGEventRef cg = CGEventCreateKeyboardEvent(NULL, code, true);
    CGEventSetFlags(cg, (CGEventFlags) flags);
    NSEvent *event = [NSEvent eventWithCGEvent: cg];
    CFRelease(cg);
    return event;
}

static NSEvent *handEvent(NSString *characters, NSString *ignoring, NSUInteger flags, unsigned short code) {
    return [NSEvent keyEventWithType: NSKeyDown
                            location: NSZeroPoint
                       modifierFlags: flags
                           timestamp: 0
                        windowNumber: 0
                             context: nil
                          characters: characters
         charactersIgnoringModifiers: ignoring
                           isARepeat: NO
                             keyCode: code];
}

static NSMenu *build(NSString *layout, BOOL autoenable, BOOL submenu) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle: @"M"];
    NSMenu *top = menu;

    [menu setAutoenablesItems: autoenable];
    if (submenu) {
        top = [[NSMenu alloc] initWithTitle: @"Top"];
        [[top addItemWithTitle: @"H" action: NULL keyEquivalent: @""] setSubmenu: menu];
    }
    for (NSString *spec in [layout componentsSeparatedByString: @" "]) {
        NSArray *f = [spec componentsSeparatedByString: @":"];
        NSString *opts = [f count] > 3 ? f[3] : @"";
        NSMenuItem *item = [menu addItemWithTitle: f[0] action: @selector(fire:) keyEquivalent: f[1]];
        NSUInteger mask = 0;
        if ([f[2] containsString: @"c"]) mask |= NSCommandKeyMask;
        if ([f[2] containsString: @"s"]) mask |= NSShiftKeyMask;
        [item setKeyEquivalentModifierMask: mask];
        [item setTarget: target];
        if ([opts containsString: @"v"]) [item setTag: 99];
        if ([opts containsString: @"x"]) [item setEnabled: NO];
    }
    return top;
}

static NSString *outcome(NSMenu *menu, NSEvent *event) {
    target->last = nil;
    BOOL handled = [menu performKeyEquivalent: event];
    return target->last ?: (handled ? @"!" : @".");
}

typedef struct { const char *layout; BOOL autoenable; const char *key; const char *real, *hand; } Row;

// real: "Cmd,CmdShift" events from the key code; hand: "Cmd lo/lo, CmdShift lo/lo" built by hand.
static const Row ROWS[] = {
    { "I:y:c", NO, "y", "I,.", "I,I" },
    { "I:y:cs", NO, "y", ".,I", "I,I" },
    { "I:Y:c", NO, "y", ".,I", ".,." },
    { "I:Y:cs", NO, "y", ".,I", ".,." },
    // Analyze before Build, as an application with a build menu orders them
    { "A:b:cs B:b:c", NO, "b", "B,A", "A,A" },
    { "B:b:c A:b:cs", NO, "b", "B,A", "B,B" },
    { "A:B:c B:b:c", NO, "b", "B,A", "B,B" },
    { "B:b:c A:B:c", NO, "b", "B,A", "B,B" },
    // a matching item that is disabled: the CGEvent goes on, the hand-built event is consumed
    { "D:b:c:x E:b:c", NO, "b", "E,.", "!,!" },
    { "E:b:c D:b:c:x", NO, "b", "E,.", "E,E" },
    { "D:b:cs:x E:b:c", NO, "b", "E,.", "!,!" },
    { "E:b:c D:b:cs:x", NO, "b", "E,.", "E,E" },
    { "D:b:c:x", NO, "b", ".,.", "!,!" },
    // and one that fails validation
    { "D:b:c:v E:b:c", YES, "b", "E,.", "!,!" },
    { "E:b:c D:b:c:v", YES, "b", "E,.", "E,E" },
    { "D:b:cs:v E:b:c", YES, "b", "E,.", "!,!" },
    { "D:b:c:v", YES, "b", ".,.", "!,!" },
    { NULL, NO, NULL, NULL, NULL }
};

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        target = [[Target alloc] init];

        for (const Row *row = ROWS; row->layout != NULL; row++) {
            NSString *layout = @(row->layout);
            NSString *key = @(row->key);
            unsigned short code = [key isEqualToString: @"b"] ? 11 : 16;
            NSArray *real = [@(row->real) componentsSeparatedByString: @","];
            NSArray *hand = [@(row->hand) componentsSeparatedByString: @","];
            NSUInteger flags[2] = { NSCommandKeyMask, NSCommandKeyMask | NSShiftKeyMask };

            for (int submenu = 0; submenu < 2; submenu++)
                for (int i = 0; i < 2; i++) {
                    NSEvent *event = cgEvent(code, flags[i]);
                    NSString *ign = [[event charactersIgnoringModifiers] lowercaseString];
                    NSMenu *menu = build(layout, row->autoenable, submenu);
                    NSString *got = outcome(menu, event);

                    if (![ign isEqualToString: key]) {
                        printf("FAIL the event of key code %d has characters ignoring modifiers '%s', expected '%s'\n", code,
                               [[event charactersIgnoringModifiers] UTF8String], row->key);
                        failures++;
                    } else if (![got isEqualToString: real[i]]) {
                        printf("FAIL [%s]%s CGEvent %s: got %s expected %s\n", row->layout, submenu ? " in a submenu" : "",
                               i ? "Cmd+Shift" : "Cmd", [got UTF8String], [real[i] UTF8String]);
                        failures++;
                    }

                    NSString *lower = key;
                    NSEvent *built = handEvent(lower, lower, flags[i], code);
                    got = outcome(build(layout, row->autoenable, submenu), built);
                    if (![got isEqualToString: hand[i]]) {
                        printf("FAIL [%s]%s hand-built %s: got %s expected %s\n", row->layout, submenu ? " in a submenu" : "",
                               i ? "Cmd+Shift" : "Cmd", [got UTF8String], [hand[i] UTF8String]);
                        failures++;
                    }
                }
        }
    }
    if (failures) {
        printf("%d failures\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
