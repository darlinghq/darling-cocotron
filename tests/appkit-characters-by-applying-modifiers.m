// Copyright (C) 2026 Lubos Dolezel
// CFLAGS: -mmacosx-version-min=10.15 -framework Foundation -framework AppKit -framework Carbon
//
// The table is the result of public-API black-box observation on macOS 26.7.3, x86_64, with
// the US layout. The test runs it before connecting to a display, when CoreGraphics uses its US
// fallback. Each event's own strings and flags contradict the requested translation.
//
// The last check needs real keyboard input on the US International-PC layout. After READY, type the
// dead acute key, wait at least 0.2 seconds, then type E. The program queries the dead key between
// events and checks that the real sequence still produces e acute.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#include <stdio.h>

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

typedef struct {
    const char *name;
    NSEventType type;
    unsigned short key;
    NSEventModifierFlags modifiers;
    BOOL hasCharacter;
    unichar character;
} ObservedCase;

// QUIRK: these are the keyboard layout's no-dead-key results, not NSEvent.characters.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: testObservedResults.
static const ObservedCase gObserved[] = {
    { "07 Control+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagControl, YES, 0x0001 },
    { "08 Control+[", NSEventTypeKeyDown, kVK_ANSI_LeftBracket, NSEventModifierFlagControl, YES, 0x001b },
    { "09 Control+backslash", NSEventTypeKeyDown, kVK_ANSI_Backslash, NSEventModifierFlagControl, YES, 0x001c },
    { "10 Control+]", NSEventTypeKeyDown, kVK_ANSI_RightBracket, NSEventModifierFlagControl, YES, 0x001d },
    { "11 Control+Space", NSEventTypeKeyDown, kVK_Space, NSEventModifierFlagControl, YES, 0x0020 },
    { "12 Control+6", NSEventTypeKeyDown, kVK_ANSI_6, NSEventModifierFlagControl, YES, '6' },
    { "13 Command+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagCommand, YES, 'a' },
    { "14 Command+Shift+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagCommand | NSEventModifierFlagShift, YES, 'a' },
    { "15 Command+Option+E", NSEventTypeKeyDown, kVK_ANSI_E, NSEventModifierFlagCommand | NSEventModifierFlagOption, YES, 0x00b4 },
    { "16 Caps Lock+1", NSEventTypeKeyDown, kVK_ANSI_1, NSEventModifierFlagCapsLock, YES, '1' },
    { "17 Caps Lock+2", NSEventTypeKeyDown, kVK_ANSI_2, NSEventModifierFlagCapsLock, YES, '2' },
    { "18 Option+E dead key", NSEventTypeKeyDown, kVK_ANSI_E, NSEventModifierFlagOption, YES, 0x00b4 },
    { "19 Option+U dead key", NSEventTypeKeyDown, kVK_ANSI_U, NSEventModifierFlagOption, YES, 0x00a8 },
    { "20 A after dead-key queries", NSEventTypeKeyDown, kVK_ANSI_A, 0, YES, 'a' },
    { "21 Function+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagFunction, YES, 'a' },
    { "22 Help+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagHelp, YES, 'a' },
    { "23 Function+F1", NSEventTypeKeyDown, kVK_F1, NSEventModifierFlagFunction, YES, 0x0010 },
    { "24 Function+Left", NSEventTypeKeyDown, kVK_LeftArrow, NSEventModifierFlagFunction, YES, 0x001c },
    { "25 unknown key 127", NSEventTypeKeyDown, 127, 0, NO, 0 },
    { "26 unknown key 128", NSEventTypeKeyDown, 128, 0, NO, 0 },
    { "27 unknown key 65535", NSEventTypeKeyDown, 65535, 0, NO, 0 },
    { "28 key-up A shift", NSEventTypeKeyUp, kVK_ANSI_A, NSEventModifierFlagShift, YES, 'A' },
    { "29 Return", NSEventTypeKeyDown, kVK_Return, 0, YES, 0x000d },
    { "30 Delete", NSEventTypeKeyDown, kVK_Delete, 0, YES, 0x0008 },
    { "31 Shift+Tab", NSEventTypeKeyDown, kVK_Tab, NSEventModifierFlagShift, YES, 0x0009 },
    { "32 Escape", NSEventTypeKeyDown, kVK_Escape, 0, YES, 0x001b },
    { "33 F1", NSEventTypeKeyDown, kVK_F1, 0, YES, 0x0010 },
    { "34 Up", NSEventTypeKeyDown, kVK_UpArrow, 0, YES, 0x001e },
    { "35 Keypad Enter", NSEventTypeKeyDown, kVK_ANSI_KeypadEnter, 0, YES, 0x0003 },
    { "36 Control+Shift+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagControl | NSEventModifierFlagShift, YES, 0x0001 },
    { "37 Caps+Shift+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagCapsLock | NSEventModifierFlagShift, YES, 'A' },
    { "38 Command+Caps+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagCommand | NSEventModifierFlagCapsLock, YES, 'a' },
    { "39 Control+1", NSEventTypeKeyDown, kVK_ANSI_1, NSEventModifierFlagControl, YES, '1' },
    { "40 Command+Shift+1", NSEventTypeKeyDown, kVK_ANSI_1, NSEventModifierFlagCommand | NSEventModifierFlagShift, YES, '1' },
    { "41 Option+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagOption, YES, 0x00e5 },
    { "42 Home", NSEventTypeKeyDown, kVK_Home, 0, YES, 0x0001 },
    { "43 Forward delete", NSEventTypeKeyDown, kVK_ForwardDelete, 0, YES, 0x007f },
    { "44 Control+Option+A", NSEventTypeKeyDown, kVK_ANSI_A, NSEventModifierFlagControl | NSEventModifierFlagOption, YES, 0x0001 }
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

static void testObservedResults(void) {
    size_t index;
    for (index = 0; index < sizeof(gObserved) / sizeof(gObserved[0]); index++) {
        const ObservedCase *observed = &gObserved[index];
        NSString *got = [keyEvent(observed->type, observed->key)
                charactersByApplyingModifiers: observed->modifiers];
        NSString *wanted = observed->hasCharacter ?
                [NSString stringWithCharacters: &observed->character length: 1] : @"";
        CHECK([got isEqualToString: wanted], "%s: got %s, want %s", observed->name,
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

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    testNonKeyEventTypesRaise();
    testObservedResults();

    [NSApplication sharedApplication];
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
    testDeadKeyStateIsUnchanged();

    printf(gFailures == 0 ? "ALL PASSED\n" : "FAILED %d\n", gFailures);
    [gTyped release];
    [view release];
    [window release];
    [pool drain];
    return gFailures == 0 ? 0 : 1;
}
