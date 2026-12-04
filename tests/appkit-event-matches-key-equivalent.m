/*
 * Copyright (C) 2026 Cristian Magherusan-Stanciu
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// Verifies -[NSEvent _matchesKeyEquivalent:modifierMask:] across key down,
// key up, flags changed, mouse, and other/periodic events, nil/empty key
// equivalents, Command/Option/Control exact matching, Shift-ignored matching,
// uppercase equivalents, and Caps Lock case folding.
// No window server needed.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSEvent (PrivateKeyEquivalentMatching)
- (BOOL) _matchesKeyEquivalent: (NSString *) keyEquivalent
                  modifierMask: (NSEventModifierFlags) modifierMask;
@end

@interface CustomKeyEvent : NSEvent {
    NSEventType _customType;
    NSEventModifierFlags _customFlags;
    NSString *_customChars;
}
- (instancetype) initWithType: (NSEventType) type
                modifierFlags: (NSEventModifierFlags) flags
  charactersIgnoringModifiers: (NSString *) chars;
@end

@implementation CustomKeyEvent
- (instancetype) initWithType: (NSEventType) type
                modifierFlags: (NSEventModifierFlags) flags
  charactersIgnoringModifiers: (NSString *) chars
{
    self = [super init];
    if (self != nil) {
        _customType = type;
        _customFlags = flags;
        _customChars = [chars copy];
    }
    return self;
}
- (void) dealloc {
    [_customChars release];
    [super dealloc];
}
- (NSEventType) type { return _customType; }
- (NSEventModifierFlags) modifierFlags { return _customFlags; }
- (NSString *) charactersIgnoringModifiers { return _customChars; }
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
        CHECK(![emptyKey _matchesKeyEquivalent: @"" modifierMask: cmd],
              "empty event characters must not match empty keyEquivalent");
        CHECK(![emptyKey _matchesKeyEquivalent: nil modifierMask: cmd],
              "empty event characters must not match nil keyEquivalent");

        NSEvent *nilChars = keyEvent(NSEventTypeKeyDown, nil, nil, cmd);
        CHECK(![nilChars _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "nil charactersIgnoringModifiers must not match");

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

        // Caps Lock folds letter case according to the Shift flag.
        NSEvent *capsUpperNoShift = keyEvent(NSEventTypeKeyDown, @"A", @"A", cmd | caps);
        CHECK([capsUpperNoShift _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "CapsLock without Shift folds 'A' to lowercase 'a'");
        CHECK(![capsUpperNoShift _matchesKeyEquivalent: @"A" modifierMask: cmd],
              "CapsLock without Shift does not match uppercase 'A'");

        NSEvent *capsLowerWithShift = keyEvent(NSEventTypeKeyDown, @"a", @"a", cmd | caps | shift);
        CHECK([capsLowerWithShift _matchesKeyEquivalent: @"A" modifierMask: cmd],
              "CapsLock with Shift folds 'a' to uppercase 'A'");
        CHECK(![capsLowerWithShift _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "CapsLock with Shift does not match lowercase 'a'");

        // Sharp s whose uppercase changes string length is preserved under CapsLock.
        NSEvent *capsSharpS = keyEvent(NSEventTypeKeyDown, @"ß", @"ß", cmd | caps | shift);
        CHECK([capsSharpS _matchesKeyEquivalent: @"ß" modifierMask: cmd],
              "CapsLock+Shift preserves sharp s when uppercase length differs");

        // NSKeyUp matches just like NSKeyDown when characters and modifiers match.
        NSEvent *keyUpA = keyEvent(NSEventTypeKeyUp, @"a", @"a", cmd);
        CHECK([keyUpA _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "keyUp with matching characters and modifiers matches");
        CHECK(![keyUpA _matchesKeyEquivalent: @"a" modifierMask: 0],
              "keyUp with mismatched modifiers does not match");

        // NSFlagsChanged never matches, even if constructed with characters.
        NSEvent *flagsReal = keyEvent(NSEventTypeFlagsChanged, @"", @"", cmd);
        CHECK(![flagsReal _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "NSFlagsChanged with empty chars does not match");
        NSEvent *flagsSynth = keyEvent(NSEventTypeFlagsChanged, @"a", @"a", cmd);
        CHECK(![flagsSynth _matchesKeyEquivalent: @"a" modifierMask: cmd],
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
        CHECK(![mouseDown _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "NSLeftMouseDown must not match");
        CHECK(![mouseDown _matchesKeyEquivalent: @"" modifierMask: cmd],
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
        CHECK(![otherEvt _matchesKeyEquivalent: @"a" modifierMask: cmd],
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
        CHECK(![periodicEvt _matchesKeyEquivalent: @"a" modifierMask: cmd],
              "NSPeriodic event must not match");

        // Custom NSEvent subclass dispatching through -type/-modifierFlags/-charactersIgnoringModifiers.
        CustomKeyEvent *customDown = [[[CustomKeyEvent alloc] initWithType: NSEventTypeKeyDown
                                                             modifierFlags: opt | ctrl
                                               charactersIgnoringModifiers: @"f"] autorelease];
        CHECK([customDown _matchesKeyEquivalent: @"f" modifierMask: opt | ctrl],
              "custom NSEvent subclass matches Opt+Ctrl+f");
        CHECK(![customDown _matchesKeyEquivalent: @"f" modifierMask: opt],
              "custom NSEvent subclass rejects partial Opt mask");

        CustomKeyEvent *customFlags = [[[CustomKeyEvent alloc] initWithType: NSEventTypeFlagsChanged
                                                              modifierFlags: cmd
                                                charactersIgnoringModifiers: @"f"] autorelease];
        CHECK(![customFlags _matchesKeyEquivalent: @"f" modifierMask: cmd],
              "custom NSEvent subclass with NSFlagsChanged does not match");
    }

    if (failures != 0)
        return 1;
    printf("PASS: appkit-event-matches-key-equivalent\n");
    return 0;
}
