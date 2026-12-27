// Copyright (C) 2026 Lubos Dolezel
// CFLAGS: -mmacosx-version-min=10.15 -framework Foundation -framework AppKit -framework Carbon
//
// What a key gives depends on the keyboard layout, which in a Darling guest is that of the X11 or Wayland server.
// Fixed values are checked only where they do not: function keys, arrows, Home, Delete, Return, Tab, Escape, forward
// delete, keypad Enter, unknown key codes, the exceptions, and Control with a Latin letter. Everything else is
// compared with UCKeyTranslate and kUCKeyTranslateNoDeadKeysMask on the layout that
// TISCopyCurrentKeyboardLayoutInputSource gives. With Command held macOS applies Shift or not depending on the
// layout (black-box observation on macOS 26.7.3 over its 251 layouts), so that is the layout's business too.
// Each event's own strings and flags contradict the requested translation.
//
// With the argument "type" the last check needs real keyboard input on a layout with a dead acute on the quote key,
// such as US International. After READY, type it, wait at least 0.2 seconds, then type E. The program queries the dead
// key between the events and checks that the real sequence still produces e acute.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#include <stdio.h>
#include <string.h>

static int gFailures;
static NSString *gTyped;

#define CHECK(condition, ...) do { \
    if (!(condition)) { \
        gFailures++; \
        printf("FAIL line %d: ", __LINE__); \
        printf(__VA_ARGS__); \
        printf("\n"); \
    } \
} while (0)

enum Expect {
    FromLayout,    // what UCKeyTranslate gives for the current layout
    AnyLayout,         // the value in the table, on any layout
    Empty,         // a key code no layout has
    ControlLetter  // Control with a key that types a Latin letter gives its control code
};

typedef struct {
    const char *name;
    NSEventType type;
    unsigned short key;
    NSEventModifierFlags modifiers;
    enum Expect expect;
    unichar character;
} ObservedCase;

// QUIRK: these are the keyboard layout's no-dead-key results, not NSEvent.characters.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: testObservedResults.
static const ObservedCase gObserved[] = {
    { "07 Control+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagControl, ControlLetter, 0 },
    { "08 Control+[", NSEventTypeKeyDown, kVK_ANSI_LeftBracket, NSEventModifierFlagControl, FromLayout, 0 },
    { "09 Control+backslash", NSEventTypeKeyDown, kVK_ANSI_Backslash, NSEventModifierFlagControl, FromLayout, 0 },
    { "10 Control+]", NSEventTypeKeyDown, kVK_ANSI_RightBracket, NSEventModifierFlagControl, FromLayout, 0 },
    { "11 Control+Space", NSEventTypeKeyDown, kVK_Space, NSEventModifierFlagControl, FromLayout, 0 },
    { "12 Control+6", NSEventTypeKeyDown, kVK_ANSI_6, NSEventModifierFlagControl, FromLayout, 0 },
    { "13 Command+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagCommand, FromLayout, 0 },
    { "14 Command+Shift+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagCommand | NSEventModifierFlagShift, FromLayout, 0 },
    { "15 Command+Option+E", NSEventTypeKeyDown, kVK_ANSI_E, NSEventModifierFlagCommand | NSEventModifierFlagOption, FromLayout, 0 },
    { "16 Caps Lock+1", NSEventTypeKeyDown, kVK_ANSI_1, NSEventModifierFlagCapsLock, FromLayout, 0 },
    { "17 Caps Lock+2", NSEventTypeKeyDown, kVK_ANSI_2, NSEventModifierFlagCapsLock, FromLayout, 0 },
    { "18 Option+E dead key", NSEventTypeKeyDown, kVK_ANSI_E, NSEventModifierFlagOption, FromLayout, 0 },
    { "19 Option+U dead key", NSEventTypeKeyDown, kVK_ANSI_U, NSEventModifierFlagOption, FromLayout, 0 },
    { "20 A after dead-key queries", NSEventTypeKeyDown, kVK_ANSI_A, 0, FromLayout, 0 },
    { "21 Function+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagFunction, FromLayout, 0 },
    { "22 Help+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagHelp, FromLayout, 0 },
    { "23 Function+F1", NSEventTypeKeyDown, kVK_F1, NSEventModifierFlagFunction, AnyLayout, 0x0010 },
    { "24 Function+Left", NSEventTypeKeyDown, kVK_LeftArrow, NSEventModifierFlagFunction, AnyLayout, 0x001c },
    { "25 unknown key 127", NSEventTypeKeyDown, 127, 0, Empty, 0 },
    { "26 unknown key 128", NSEventTypeKeyDown, 128, 0, Empty, 0 },
    { "27 unknown key 65535", NSEventTypeKeyDown, 65535, 0, Empty, 0 },
    { "28 key-up A shift", NSEventTypeKeyUp, kVK_ANSI_A, NSEventModifierFlagShift, FromLayout, 0 },
    { "29 Return", NSEventTypeKeyDown, kVK_Return, 0, AnyLayout, 0x000d },
    { "30 Delete", NSEventTypeKeyDown, kVK_Delete, 0, AnyLayout, 0x0008 },
    { "31 Shift+Tab", NSEventTypeKeyDown, kVK_Tab, NSEventModifierFlagShift, AnyLayout, 0x0009 },
    { "32 Escape", NSEventTypeKeyDown, kVK_Escape, 0, AnyLayout, 0x001b },
    { "33 F1", NSEventTypeKeyDown, kVK_F1, 0, AnyLayout, 0x0010 },
    { "34 Up", NSEventTypeKeyDown, kVK_UpArrow, 0, AnyLayout, 0x001e },
    { "35 Keypad Enter", NSEventTypeKeyDown, kVK_ANSI_KeypadEnter, 0, AnyLayout, 0x0003 },
    { "36 Control+Shift+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagControl | NSEventModifierFlagShift, ControlLetter, 0 },
    { "37 Caps+Shift+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagCapsLock | NSEventModifierFlagShift, FromLayout, 0 },
    { "38 Command+Caps+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagCommand | NSEventModifierFlagCapsLock, FromLayout, 0 },
    { "39 Control+1", NSEventTypeKeyDown, kVK_ANSI_1, NSEventModifierFlagControl, FromLayout, 0 },
    { "40 Command+Shift+1", NSEventTypeKeyDown, kVK_ANSI_1, NSEventModifierFlagCommand | NSEventModifierFlagShift, FromLayout, 0 },
    { "41 Option+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagOption, FromLayout, 0 },
    { "42 Home", NSEventTypeKeyDown, kVK_Home, 0, AnyLayout, 0x0001 },
    { "43 Forward delete", NSEventTypeKeyDown, kVK_ForwardDelete, 0, AnyLayout, 0x007f },
    { "44 Control+Option+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagControl | NSEventModifierFlagOption, ControlLetter, 0 }
};

@interface ModifierTestView : NSView
@end

@implementation ModifierTestView
- (BOOL) acceptsFirstResponder {
    return YES;
}

- (void) keyDown: (NSEvent *) event {
    [gTyped release];
    gTyped = [[event characters] copy];
}
@end

static NSString *hexString(NSString *string) {
    if (string == nil)
        return @"nil";
    if ([string length] == 0)
        return @"empty";
    NSMutableString *result = [NSMutableString string];
    NSUInteger index;
    for (index = 0; index < [string length]; index++)
        [result appendFormat: @"%s%04X", index == 0 ? "" : "+", [string characterAtIndex: index]];
    return result;
}

static NSEvent *keyEvent(NSEventType type, unsigned short key) {
    NSString *contradiction = [NSString stringWithUTF8String: "contradiction"];
    return [NSEvent keyEventWithType: type
                           location: NSZeroPoint
                      modifierFlags: NSEventModifierFlagCommand | NSEventModifierFlagShift
                          timestamp: 0
                       windowNumber: 0
                            context: nil
                         characters: contradiction
        charactersIgnoringModifiers: contradiction
                          isARepeat: NO
                            keyCode: key];
}

static NSEvent *otherEvent(NSEventType type) {
    return [NSEvent otherEventWithType: type
                              location: NSZeroPoint
                         modifierFlags: 0
                             timestamp: 0
                          windowNumber: 0
                               context: nil
                               subtype: 0
                                 data1: 0
                                 data2: 0];
}

static void testNonKeyEventTypesRaise(void) {
    NSEvent *mouse = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown
                                        location: NSZeroPoint
                                   modifierFlags: 0
                                       timestamp: 0
                                    windowNumber: 0
                                         context: nil
                                     eventNumber: 0
                                      clickCount: 1
                                        pressure: 1];
    NSEvent *events[] = {
        otherEvent(NSEventTypeApplicationDefined),
        otherEvent(NSEventTypeAppKitDefined),
        otherEvent(NSEventTypeSystemDefined),
        otherEvent(NSEventTypePeriodic),
        mouse,
        keyEvent(NSEventTypeFlagsChanged, kVK_Shift)
    };
    size_t index;

    for (index = 0; index < sizeof(events) / sizeof(events[0]); index++) {
        BOOL raised = NO;
        @try {
            [events[index] charactersByApplyingModifiers: NSEventModifierFlagShift];
        }
        @catch (NSException *exception) {
            raised = [[exception name] isEqualToString: NSInternalInconsistencyException];
        }
        CHECK(raised, "non-key event %lu did not raise NSInternalInconsistencyException",
              (unsigned long) index + 1);
    }
}

// What the current layout has for the key, without dead keys.
static NSString *layoutCharacters(unsigned short key, NSEventModifierFlags modifiers) {
    TISInputSourceRef source = TISCopyCurrentKeyboardLayoutInputSource();
    CFDataRef data = source != NULL ? TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) : NULL;
    UniChar characters[8];
    UniCharCount length = 0;
    UInt32 deadKeyState = 0;
    UInt32 carbon = 0;

    if (modifiers & NSEventModifierFlagCommand)
        carbon |= cmdKey;
    if (modifiers & NSEventModifierFlagShift)
        carbon |= shiftKey;
    if (modifiers & NSEventModifierFlagCapsLock)
        carbon |= alphaLock;
    if (modifiers & NSEventModifierFlagOption)
        carbon |= optionKey;
    if (modifiers & NSEventModifierFlagControl)
        carbon |= controlKey;

    NSString *result = nil;
    if (data != NULL && UCKeyTranslate((const UCKeyboardLayout *) CFDataGetBytePtr(data), key, kUCKeyActionDown,
                                       (carbon >> 8) & 0xff, LMGetKbdType(), kUCKeyTranslateNoDeadKeysMask,
                                       &deadKeyState, 8, &length, characters) == noErr)
        result = [NSString stringWithCharacters: characters length: length];
    if (source != NULL)
        CFRelease(source);
    return result;
}

static void testObservedResults(void) {
    size_t index;
    for (index = 0; index < sizeof(gObserved) / sizeof(gObserved[0]); index++) {
        const ObservedCase *observed = &gObserved[index];
        NSString *got = [keyEvent(observed->type, observed->key)
                charactersByApplyingModifiers: observed->modifiers];
        NSString *wanted = @"";
        if (observed->expect == AnyLayout) {
            wanted = [NSString stringWithCharacters: &observed->character length: 1];
        } else if (observed->expect == FromLayout) {
            wanted = layoutCharacters(observed->key, observed->modifiers);
        } else if (observed->expect == ControlLetter) {
            NSString *plain = layoutCharacters(observed->key, 0);
            unichar letter = [plain length] == 1 ? [plain characterAtIndex: 0] : 0;
            if (letter < 'a' || letter > 'z') {
                wanted = layoutCharacters(observed->key, observed->modifiers);
            } else {
                unichar code = letter & 0x1f;
                wanted = [NSString stringWithCharacters: &code length: 1];
            }
        }
        CHECK(wanted != nil && [got isEqualToString: wanted], "%s: got %s, want %s", observed->name,
              [hexString(got) UTF8String], [hexString(wanted) UTF8String]);
    }
}

static void testDeadKeyStateIsUnchanged(void) {
    NSEvent *deadKey = keyEvent(NSEventTypeKeyDown, kVK_ANSI_Quote);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 25];

    printf("READY: type dead acute, wait, then E\n");
    fflush(stdout);
    while (gTyped == nil && [deadline timeIntervalSinceNow] > 0) {
        [deadKey charactersByApplyingModifiers: 0];
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }

    unichar eAcute = 0x00e9;
    NSString *wanted = [NSString stringWithCharacters: &eAcute length: 1];
    CHECK([gTyped isEqualToString: wanted], "dead acute then E after the query: got %s, want %s",
          [hexString(gTyped) UTF8String], [hexString(wanted) UTF8String]);
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    // Before asking for the layout: it is that of the display the application is connected to.
    [NSApplication sharedApplication];
    testNonKeyEventTypesRaise();
    testObservedResults();

    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 200)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    ModifierTestView *view = [[ModifierTestView alloc] initWithFrame: NSMakeRect(0, 0, 400, 200)];
    [window setContentView: view];
    [window makeKeyAndOrderFront: nil];
    [window makeFirstResponder: view];
    [NSApp finishLaunching];
    [NSApp activateIgnoringOtherApps: YES];
    if (argc > 1 && strcmp(argv[1], "type") == 0)
        testDeadKeyStateIsUnchanged();

    printf(gFailures == 0 ? "ALL PASSED\n" : "FAILED %d\n", gFailures);
    [gTyped release];
    [view release];
    [window release];
    [pool drain];
    return gFailures == 0 ? 0 : 1;
}
