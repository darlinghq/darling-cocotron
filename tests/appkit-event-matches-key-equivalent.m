/*
 * Copyright (C) 2026 Cristian Magherusan-Stanciu
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// Verifies -[NSEvent _matchesKeyEquivalent:modifierMask:] across key down,
// key up, flags changed, mouse, and other/periodic events, nil/empty key
// equivalents, Command/Option/Control exact matching, Shift-ignored matching,
// uppercase equivalents, and Caps Lock case folding.
// The expectations are what the method answers on macOS 26.7.3 and 10.14.4;
// macOS raises an assertion for an event that is not a key event or has no
// characters where Darling answers NO, so those cases only require "not YES".
// QUIRK test: test_quirk_matches_key_equivalent_rules (NSEvent.m).
// No window server needed.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSEvent (PrivateKeyEquivalentMatching)
- (BOOL) _matchesKeyEquivalent: (NSString *) keyEquivalent
                  modifierMask: (NSEventModifierFlags) modifierMask;
@end

static int failures;

#define CHECK(cond, ...)                                                       \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: ", __LINE__);                       \
            fprintf(stderr, __VA_ARGS__);                                      \
            fprintf(stderr, "\n");                                             \
            failures++;                                                        \
        }                                                                      \
    } while (0)

// YES/NO as answered, or -1 when the call raised (macOS does for events without key characters).
static int match(NSEvent *event, NSString *key, NSEventModifierFlags mask)
{
    @try {
        return [event _matchesKeyEquivalent: key modifierMask: mask] ? 1 : 0;
    } @catch (NSException *e) {
        return -1;
    }
}

static NSEvent *keyEvent(NSEventType type, NSString *chars, NSString *ignoring,
                         NSEventModifierFlags flags)
{
    return [NSEvent keyEventWithType: type
                            location: NSZeroPoint
                       modifierFlags: flags
                           timestamp: 0
                        windowNumber: 0
                             context: nil
                          characters: chars
         charactersIgnoringModifiers: ignoring
                           isARepeat: NO
                             keyCode: 0];
}

int main(void)
{
    @autoreleasepool {
        NSEventModifierFlags cmd = NSEventModifierFlagCommand;
        NSEventModifierFlags opt = NSEventModifierFlagOption;
        NSEventModifierFlags ctrl = NSEventModifierFlagControl;
        NSEventModifierFlags shift = NSEventModifierFlagShift;
        NSEventModifierFlags caps = NSEventModifierFlagCapsLock;

        // Basic keyDown matching and exact Command/Option/Control checks.
        NSEvent *cmdA = keyEvent(NSEventTypeKeyDown, @"a", @"a", cmd);
        CHECK([cmdA _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "Cmd+a should match keyEquivalent 'a' with Cmd mask");
        CHECK(![cmdA _matchesKeyEquivalent: @"a" modifierMask: 0],
              "Cmd+a should not match zero modifier mask");
        CHECK(![cmdA _matchesKeyEquivalent: @"a" modifierMask: cmd | opt],
              "Cmd+a should not match Cmd+Opt mask");
        CHECK(![cmdA _matchesKeyEquivalent: @"a" modifierMask: cmd | ctrl],
              "Cmd+a should not match Cmd+Ctrl mask");
        CHECK(![cmdA _matchesKeyEquivalent: @"b" modifierMask: cmd],
              "Cmd+a should not match 'b'");

        NSEvent *plainA = keyEvent(NSEventTypeKeyDown, @"a", @"a", 0);
        CHECK([plainA _matchesKeyEquivalent: @"a" modifierMask: 0],
              "plain 'a' should match zero modifier mask");
        CHECK(![plainA _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "plain 'a' should not match Cmd mask");

        NSEvent *allMods = keyEvent(NSEventTypeKeyDown, @"k", @"k", cmd | opt | ctrl);
        CHECK([allMods _matchesKeyEquivalent: @"k" modifierMask: cmd | opt | ctrl],
              "Cmd+Opt+Ctrl+k should match exact mask");
        CHECK(![allMods _matchesKeyEquivalent: @"k" modifierMask: cmd | opt],
              "Cmd+Opt+Ctrl+k should not match Cmd+Opt");

        // Extra non-command/option/control flags (e.g. numeric pad, function) are ignored.
        NSEvent *numPad = keyEvent(NSEventTypeKeyDown, @"1", @"1",
                                   cmd | NSEventModifierFlagNumericPad | NSEventModifierFlagFunction);
        CHECK([numPad _matchesKeyEquivalent: @"1" modifierMask: cmd],
              "extra NumericPad/Function flags should still match");

        // nil and empty keyEquivalent never match.
        CHECK(![cmdA _matchesKeyEquivalent: nil modifierMask: cmd],
              "nil keyEquivalent must not match");
        CHECK(![cmdA _matchesKeyEquivalent: @"" modifierMask: cmd],
              "empty keyEquivalent must not match");
        NSEvent *emptyKey = keyEvent(NSEventTypeKeyDown, @"", @"", cmd);
        CHECK([emptyKey _matchesKeyEquivalent: @"" modifierMask: cmd],
              "empty event characters match an empty keyEquivalent, as on macOS");
        CHECK(![emptyKey _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "empty event characters do not match 'a'");
        CHECK(![emptyKey _matchesKeyEquivalent: nil modifierMask: cmd],
              "empty event characters must not match nil keyEquivalent");

        NSEvent *nilChars = keyEvent(NSEventTypeKeyDown, nil, nil, cmd);
        CHECK(match(nilChars, @"a", cmd) != 1, "nil charactersIgnoringModifiers must not match");

        // Shift bit in event or mask is ignored; character case/shifted glyph decides.
        NSEvent *cmdShiftLowerA = keyEvent(NSEventTypeKeyDown, @"A", @"a", cmd | shift);
        CHECK([cmdShiftLowerA _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "Shift flag with 'a' ignoringModifiers matches 'a' without Shift in mask");
        CHECK([cmdA _matchesKeyEquivalent: @"a" modifierMask: cmd | shift],
              "event without Shift matches 'a' even when Shift is in mask");
        CHECK(![cmdShiftLowerA _matchesKeyEquivalent: @"A" modifierMask: cmd],
              "Shift flag with 'a' ignoringModifiers does not match 'A'");

        NSEvent *cmdShiftUpperA = keyEvent(NSEventTypeKeyDown, @"A", @"A", cmd | shift);
        CHECK([cmdShiftUpperA _matchesKeyEquivalent: @"A" modifierMask: cmd],
              "Shift+Cmd with 'A' ignoringModifiers matches uppercase 'A'");
        CHECK([cmdShiftUpperA _matchesKeyEquivalent: @"A" modifierMask: cmd | shift],
              "Shift+Cmd with 'A' matches uppercase 'A' with Shift in mask");
        CHECK(![cmdShiftUpperA _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "Shift+Cmd with 'A' ignoringModifiers does not match lowercase 'a'");

        NSEvent *cmdUpperANoShiftFlag = keyEvent(NSEventTypeKeyDown, @"A", @"A", cmd);
        CHECK([cmdUpperANoShiftFlag _matchesKeyEquivalent: @"A" modifierMask: cmd],
              "uppercase 'A' matches 'A' ignoringModifiers regardless of Shift flag");

        NSEvent *shiftedBrace = keyEvent(NSEventTypeKeyDown, @"{", @"{", cmd | shift);
        CHECK([shiftedBrace _matchesKeyEquivalent: @"{" modifierMask: cmd],
              "shifted punctuation '{' matches '{'");
        CHECK(![shiftedBrace _matchesKeyEquivalent: @"[" modifierMask: cmd],
              "shifted punctuation '{' does not match '['");

        // Caps Lock without Shift turns the characters to lower case; with Shift they are compared as they are.
        NSEvent *capsUpperNoShift = keyEvent(NSEventTypeKeyDown, @"A", @"A", cmd | caps);
        CHECK([capsUpperNoShift _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "CapsLock without Shift folds 'A' to lowercase 'a'");
        CHECK(![capsUpperNoShift _matchesKeyEquivalent: @"A" modifierMask: cmd],
              "CapsLock without Shift does not match uppercase 'A'");

        NSEvent *capsLowerWithShift = keyEvent(NSEventTypeKeyDown, @"a", @"a", cmd | caps | shift);
        CHECK([capsLowerWithShift _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "CapsLock with Shift keeps lowercase 'a' as it is");
        CHECK(![capsLowerWithShift _matchesKeyEquivalent: @"A" modifierMask: cmd],
              "CapsLock with Shift does not turn 'a' into 'A'");
        NSEvent *capsUpperWithShift = keyEvent(NSEventTypeKeyDown, @"A", @"A", cmd | caps | shift);
        CHECK([capsUpperWithShift _matchesKeyEquivalent: @"A" modifierMask: cmd],
              "CapsLock with Shift keeps uppercase 'A' as it is");

        // The German sharp s has no one-letter upper case form: it stays as it is.
        NSEvent *capsSharpS = keyEvent(NSEventTypeKeyDown, @"\u00df", @"\u00df", cmd | caps | shift);
        CHECK([capsSharpS _matchesKeyEquivalent: @"\u00df" modifierMask: cmd],
              "CapsLock+Shift keeps the sharp s");

        // NSKeyUp matches just like NSKeyDown when characters and modifiers match.
        NSEvent *keyUpA = keyEvent(NSEventTypeKeyUp, @"a", @"a", cmd);
        CHECK([keyUpA _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "keyUp with matching characters and modifiers matches");
        CHECK(![keyUpA _matchesKeyEquivalent: @"a" modifierMask: 0],
              "keyUp with mismatched modifiers does not match");

        // NSFlagsChanged never matches, even if constructed with characters.
        NSEvent *flagsReal = keyEvent(NSEventTypeFlagsChanged, @"", @"", cmd);
        CHECK(match(flagsReal, @"a", cmd) != 1,
              "NSFlagsChanged with empty chars does not match");
        NSEvent *flagsSynth = keyEvent(NSEventTypeFlagsChanged, @"a", @"a", cmd);
        CHECK(match(flagsSynth, @"a", cmd) != 1,
              "NSFlagsChanged with synthetic chars must not match");

        // Non-keyboard events (mouse, other, periodic) never match.
        NSEvent *mouseDown = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown
                                                location: NSZeroPoint
                                           modifierFlags: cmd
                                               timestamp: 0
                                            windowNumber: 0
                                                 context: nil
                                             eventNumber: 0
                                              clickCount: 1
                                                pressure: 1.0];
        CHECK(match(mouseDown, @"a", cmd) != 1,
              "NSLeftMouseDown must not match");
        CHECK(match(mouseDown, @"", cmd) != 1,
              "NSLeftMouseDown must not match empty keyEquivalent");

        NSEvent *otherEvt = [NSEvent otherEventWithType: NSEventTypeApplicationDefined
                                               location: NSZeroPoint
                                          modifierFlags: cmd
                                              timestamp: 0
                                           windowNumber: 0
                                                context: nil
                                                subtype: 0
                                                  data1: 0
                                                  data2: 0];
        CHECK(match(otherEvt, @"a", cmd) != 1,
              "NSApplicationDefined other event must not match");

        NSEvent *periodicEvt = [NSEvent otherEventWithType: NSEventTypePeriodic
                                                  location: NSZeroPoint
                                             modifierFlags: cmd
                                                 timestamp: 0
                                              windowNumber: 0
                                                   context: nil
                                                   subtype: 0
                                                     data1: 0
                                                     data2: 0];
        CHECK(match(periodicEvt, @"a", cmd) != 1,
              "NSPeriodic event must not match");
    }

    if (failures != 0)
        return 1;
    printf("PASS: appkit-event-matches-key-equivalent\n");
    return 0;
}
