// CFLAGS: -framework Foundation -framework AppKit -framework Carbon -framework ApplicationServices
// Copyright (C) 2026 Lubos Dolezel
// Copyright (C) 2027 Marco Rolappe
//
// The window system's key events carry the numeric pad flag (kCGEventFlagMaskNumericPad, which AppKit
// reports as NSEventModifierFlagNumericPad) for the keys of the numeric keypad and for the arrow keys, as
// the NSEvent documentation describes the flag, and not for the keys of the main block that type the same
// characters. Likewise the function flag (kCGEventFlagMaskSecondaryFn, NSEventModifierFlagFunction) for the
// arrow keys and function keys. Driven by appkit-keyboard-numeric-pad-x11.sh (XTest key codes) or
// appkit-keyboard-numeric-pad-wayland.sh (a virtual keyboard, wtype): the program prints READY, then reads
// events until the key "q" comes up or 25 seconds have passed, and checks, by virtual key code:
//   keypad +, 1 and =, left arrow    the flag on the key down and key up, in the event tap and in AppKit
//   1 and = of the main block        no flag
//   left arrow, F5, Home             the function flag on the key down and key up; not on the other keys
//   keypad Enter (key code 76)        the Enter character U+0003, not Return's U+000D, in the tap's Unicode
//                                     string and in AppKit's characters and charactersIgnoringModifiers
// Usage: appkit-keyboard-numeric-pad (no arguments)
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>

typedef struct {
    CGEventType type;
    int keyCode;
    uint64_t flags;
    unichar tapChar;       // the first character of the event's Unicode string, 0 if none
    unichar nsChars;       // AppKit: the first character of characters, 0 if none
    unichar nsPlainChars;  // AppKit: the first character of charactersIgnoringModifiers, 0 if none
} Seen;

static Seen tapSeen[256], nsSeen[256];
static int tapCount, nsCount;
static BOOL quit;

static CGEventRef tapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    if ((type == kCGEventKeyDown || type == kCGEventKeyUp) && tapCount < 256) {
        Seen *seen = &tapSeen[tapCount++];
        seen->type = type;
        seen->keyCode = (int) CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        seen->flags = CGEventGetFlags(event);
        UniChar chars[4];
        UniCharCount length = 0;
        CGEventKeyboardGetUnicodeString(event, 4, &length, chars);
        seen->tapChar = length > 0 ? chars[0] : 0;
    }
    return event;
}

@interface KeyApplication : NSApplication
@end

@implementation KeyApplication
- (void) sendEvent: (NSEvent *) event {
    NSEventType type = [event type];
    if ((type == NSEventTypeKeyDown || type == NSEventTypeKeyUp) && nsCount < 256) {
        Seen *seen = &nsSeen[nsCount++];
        seen->type = (CGEventType) type;
        seen->keyCode = [event keyCode];
        seen->flags = [event modifierFlags];
        NSString *chars = [event characters], *plain = [event charactersIgnoringModifiers];
        seen->nsChars = [chars length] > 0 ? [chars characterAtIndex: 0] : 0;
        seen->nsPlainChars = [plain length] > 0 ? [plain characterAtIndex: 0] : 0;
        if (type == NSEventTypeKeyUp && [event keyCode] == kVK_ANSI_Q)
            quit = YES;
    }
    [super sendEvent: event];
}
@end

static int failures;
static void expect(BOOL ok, NSString *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

// Whether the list has a key event of the type for the key, and every one of them has (or lacks) the flag
static BOOL keyHasFlag(Seen *list, int count, CGEventType type, int keyCode, uint64_t flag, BOOL set) {
    BOOL found = NO;
    for (int i = 0; i < count; i++) {
        if (list[i].type != type || list[i].keyCode != keyCode)
            continue;
        found = YES;
        if (((list[i].flags & flag) != 0) != set)
            return NO;
    }
    return found;
}

static void checkKey(int keyCode, const char *name, BOOL numericPad) {
    const char *what = numericPad ? "has" : "does not have";
    expect(keyHasFlag(tapSeen, tapCount, kCGEventKeyDown, keyCode, kCGEventFlagMaskNumericPad, numericPad),
           [NSString stringWithFormat: @"%s: the tap's key down %s kCGEventFlagMaskNumericPad", name, what]);
    expect(keyHasFlag(tapSeen, tapCount, kCGEventKeyUp, keyCode, kCGEventFlagMaskNumericPad, numericPad),
           [NSString stringWithFormat: @"%s: the tap's key up %s kCGEventFlagMaskNumericPad", name, what]);
    expect(keyHasFlag(nsSeen, nsCount, (CGEventType) NSEventTypeKeyDown, keyCode, NSEventModifierFlagNumericPad, numericPad),
           [NSString stringWithFormat: @"%s: AppKit's key down %s NSEventModifierFlagNumericPad", name, what]);
    expect(keyHasFlag(nsSeen, nsCount, (CGEventType) NSEventTypeKeyUp, keyCode, NSEventModifierFlagNumericPad, numericPad),
           [NSString stringWithFormat: @"%s: AppKit's key up %s NSEventModifierFlagNumericPad", name, what]);
}

static void checkFunctionFlag(int keyCode, const char *name, BOOL function) {
    const char *what = function ? "has" : "does not have";
    CGEventType types[] = {kCGEventKeyDown, kCGEventKeyUp};
    for (int i = 0; i < 2; i++) {
        const char *direction = i == 0 ? "down" : "up";
        expect(keyHasFlag(tapSeen, tapCount, types[i], keyCode, kCGEventFlagMaskSecondaryFn, function),
               [NSString stringWithFormat: @"%s: the tap's key %s %s kCGEventFlagMaskSecondaryFn", name, direction, what]);
        expect(keyHasFlag(nsSeen, nsCount, types[i], keyCode, NSEventModifierFlagFunction, function),
               [NSString stringWithFormat: @"%s: AppKit's key %s %s NSEventModifierFlagFunction", name, direction, what]);
    }
}

// Checks that every key down of the key carries the character in the tap and in AppKit, and that there is one of each
static void checkKeyCharacter(int keyCode, const char *name, unichar character) {
    BOOL tapFound = NO, tapOk = YES, nsFound = NO, nsOk = YES, plainOk = YES;
    for (int i = 0; i < tapCount; i++) {
        if (tapSeen[i].type != kCGEventKeyDown || tapSeen[i].keyCode != keyCode)
            continue;
        tapFound = YES;
        tapOk = tapOk && tapSeen[i].tapChar == character;
    }
    for (int i = 0; i < nsCount; i++) {
        if (nsSeen[i].type != (CGEventType) NSEventTypeKeyDown || nsSeen[i].keyCode != keyCode)
            continue;
        nsFound = YES;
        nsOk = nsOk && nsSeen[i].nsChars == character;
        plainOk = plainOk && nsSeen[i].nsPlainChars == character;
    }
    expect(tapFound && tapOk, [NSString stringWithFormat: @"%s: the tap's Unicode string is U+%04X", name, character]);
    expect(nsFound && nsOk, [NSString stringWithFormat: @"%s: AppKit's characters are U+%04X", name, character]);
    expect(nsFound && plainOk, [NSString stringWithFormat: @"%s: AppKit's charactersIgnoringModifiers are U+%04X", name, character]);
}

int main(void) {
    @autoreleasepool {
        KeyApplication *app = (KeyApplication *) [KeyApplication sharedApplication];
        [app setActivationPolicy: NSApplicationActivationPolicyRegular];

        CFMachPortRef tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionListenOnly,
                                             CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp),
                                             tapCallback, NULL);
        if (tap == NULL) {
            printf("FAIL no event tap\n");
            return 1;
        }
        CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, tap, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CGEventTapEnable(tap, true);

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                       styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"kbd-numpad"];
        [window makeKeyAndOrderFront: nil];
        [app finishLaunching];
        printf("READY\n");
        fflush(stdout);

        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 25];
        while (!quit && [deadline timeIntervalSinceNow] > 0) {
            NSEvent *event = [app nextEventMatchingMask: NSEventMaskAny
                                              untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]
                                                 inMode: NSDefaultRunLoopMode
                                                dequeue: YES];
            if (event != nil)
                [app sendEvent: event];
        }
        printf("tap events %d, NSEvents %d\n", tapCount, nsCount);
        for (int i = 0; i < tapCount; i++)
            printf("  tap: type %d key %3d flags %#llx char U+%04X\n", (int) tapSeen[i].type, tapSeen[i].keyCode,
                   (unsigned long long) tapSeen[i].flags, tapSeen[i].tapChar);
        for (int i = 0; i < nsCount; i++)
            printf("  ns:  type %d key %3d flags %#llx chars U+%04X plain U+%04X\n", (int) nsSeen[i].type,
                   nsSeen[i].keyCode, (unsigned long long) nsSeen[i].flags, nsSeen[i].nsChars, nsSeen[i].nsPlainChars);

        checkKey(kVK_ANSI_KeypadPlus, "keypad +", YES);
        checkKey(kVK_ANSI_Keypad1, "keypad 1", YES);
        checkKey(kVK_ANSI_KeypadEquals, "keypad =", YES);
        checkKey(kVK_LeftArrow, "left arrow", YES);
        checkKey(kVK_ANSI_1, "1 of the main block", NO);
        checkKey(kVK_ANSI_Equal, "= of the main block", NO);
        checkKey(kVK_ANSI_KeypadEnter, "keypad Enter", YES);
        checkFunctionFlag(kVK_LeftArrow, "left arrow", YES);
        checkFunctionFlag(kVK_F5, "F5", YES);
        checkFunctionFlag(kVK_Home, "Home", YES);
        checkFunctionFlag(kVK_ANSI_Keypad1, "keypad 1", NO);
        checkFunctionFlag(kVK_ANSI_1, "1 of the main block", NO);
        checkKeyCharacter(kVK_ANSI_KeypadEnter, "keypad Enter", 0x0003);
        expect(quit, @"the key q ended the run");
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures ? 1 : 0;
}
