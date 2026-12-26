#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Carbon/Carbon.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

enum {
    TEST_WP_KEYBOARD_EV_ENTER = 1,
    TEST_WP_KEYBOARD_EV_KEY = 3,
    TEST_WP_KEYBOARD_KEY_STATE_RELEASED = 0,
    TEST_WP_KEYBOARD_KEY_STATE_PRESSED = 1,
    TEST_UNMODIFIED_KEYCODE_FIELD = 184,
};

struct test_wl_array {
    size_t size;
    size_t alloc;
    void *data;
};

union test_wl_argument {
    int32_t i;
    uint32_t u;
    void *o;
    struct test_wl_array *a;
};

@interface CGSWaylandKeymap : NSObject
- (instancetype) init;
- (void) installKeymapWithFormat: (uint32_t) format fd: (int) fd size: (uint32_t) size;
- (uint32_t) keysymForKeycode: (uint32_t) keycode;
@end

@interface CGSWaylandKeyboard : NSObject
- (instancetype) initWithConnection: (id) connection keymap: (CGSWaylandKeymap *) keymap;
- (void) keyboardEvent: (uint32_t) opcode arguments: (union test_wl_argument *) args;
- (void) postKeyEventForKeycode: (uint32_t) keycode
                        pressed: (BOOL) pressed
                         repeat: (BOOL) repeat
                         serial: (uint32_t) serial
                           text: (NSString *) text;
- (BOOL) takeKeyAsHotKey: (uint32_t) keycode pressed: (BOOL) pressed;
- (BOOL) isKeyDown: (unsigned short) carbonKeyCode;
@end

@interface StubWaylandConnection : NSObject {
@public
    unsigned short _lastHotKeyQueryCode;
    int _hotKeyQueryCount;
}
- (void) flushPendingPointerEvents;
- (void) pointerLockTargetMayHaveChanged;
- (void) inputPressedWithSerial: (uint32_t) serial;
- (NSArray *) activeHotKeyUIDsForKeyCode: (unsigned short) keyCode flags: (uint64_t) flags;
- (void *) keyboardTargetSurfaceForFocus: (void *) focus;
@end

@implementation StubWaylandConnection
- (void) flushPendingPointerEvents {}
- (void *) keyboardTargetSurfaceForFocus: (void *) focus { return focus; }
- (void) pointerLockTargetMayHaveChanged {}
- (void) inputPressedWithSerial: (uint32_t) serial { (void) serial; }
- (NSArray *) activeHotKeyUIDsForKeyCode: (unsigned short) keyCode flags: (uint64_t) flags {
    (void) flags;
    _lastHotKeyQueryCode = keyCode;
    _hotKeyQueryCount++;
    return nil;
}
@end

static int capturedDownCount;
static int capturedUpCount;
static CGKeyCode capturedKeyCode;
static int64_t capturedUnmodifiedKeyCode;
static UniChar capturedChar;
static UniCharCount capturedCharLen;

static CGEventRef tapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    (void) proxy;
    (void) info;
    if (type == kCGEventKeyDown || type == kCGEventKeyUp) {
        if (type == kCGEventKeyDown)
            capturedDownCount++;
        else
            capturedUpCount++;
        capturedKeyCode = (CGKeyCode) CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        capturedUnmodifiedKeyCode = CGEventGetIntegerValueField(event, TEST_UNMODIFIED_KEYCODE_FIELD);
        capturedCharLen = 0;
        CGEventKeyboardGetUnicodeString(event, 1, &capturedCharLen, &capturedChar);
    }
    return event;
}

static void installKeymapWithKey9(CGSWaylandKeymap *keymap, const char *symName) {
    char buf[1024];
    int len = snprintf(buf, sizeof(buf),
        "xkb_keymap {\n"
        "  xkb_keycodes { minimum = 8; maximum = 255; <K9> = 9; };\n"
        "  xkb_types { virtual_modifiers NumLock; type \"ONE_LEVEL\" { modifiers = none; map[none] = Level1; level_name[Level1] = \"Any\"; }; };\n"
        "  xkb_compatibility { interpret Any+AnyOf(all) { action=NoAction(); }; };\n"
        "  xkb_symbols { key <K9> { [ %s ] }; };\n"
        "};\n", symName);
    char path[] = "/tmp/xkb-keymap-XXXXXX";
    int fd = mkstemp(path);
    CHECK(fd >= 0);
    if (fd >= 0) {
        unlink(path);
        ssize_t written = write(fd, buf, (size_t) len + 1);
        CHECK(written == (ssize_t) len + 1);
        lseek(fd, 0, SEEK_SET);
        [keymap installKeymapWithFormat: 1 fd: fd size: (uint32_t)(len + 1)];
    }
}

static void pumpRunLoopForCount(int *counter, int expected) {
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + 0.5;
    while (*counter < expected && CFAbsoluteTimeGetCurrent() < deadline)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, true);
}

static void sendEvdevKey(CGSWaylandKeyboard *kbd, uint32_t serial, uint32_t evdevCode, BOOL pressed) {
    union test_wl_argument args[4] = {
        { .u = serial },
        { .u = 0 },
        { .u = evdevCode },
        { .u = pressed ? TEST_WP_KEYBOARD_KEY_STATE_PRESSED : TEST_WP_KEYBOARD_KEY_STATE_RELEASED },
    };
    [kbd keyboardEvent: TEST_WP_KEYBOARD_EV_KEY arguments: args];
}

int main(void) {
    @autoreleasepool {
        NSBundle *backend = [NSBundle bundleWithPath:
            @"/System/Library/Frameworks/CoreGraphics.framework/Versions/A/Resources/Backends/Wayland.backend"];
        CHECK([backend load]);

        Class keymapCls = NSClassFromString(@"CGSWaylandKeymap");
        Class kbdCls = NSClassFromString(@"CGSWaylandKeyboard");
        CHECK(keymapCls != Nil && kbdCls != Nil);

        CGSWaylandKeymap *keymap = [[[keymapCls alloc] init] autorelease];
        CHECK(keymap != nil);
        StubWaylandConnection *conn = [[[StubWaylandConnection alloc] init] autorelease];
        CGSWaylandKeyboard *kbd = [[[kbdCls alloc] initWithConnection: conn keymap: keymap] autorelease];
        struct test_wl_array emptyKeys = {0, 0, NULL};
        union test_wl_argument enterArgs[3] = {
            { .u = 1 },
            { .o = (void *) 0x1234 },
            { .a = &emptyKeys },
        };
        [kbd keyboardEvent: TEST_WP_KEYBOARD_EV_ENTER arguments: enterArgs];

        CFMachPortRef tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap,
                                             kCGEventTapOptionListenOnly,
                                             CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp),
                                             tapCallback, NULL);
        CHECK(tap != NULL);
        CFRunLoopSourceRef tapSource = tap != NULL ? CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) : NULL;
        CHECK(tapSource != NULL);
        if (tapSource != NULL)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), tapSource, kCFRunLoopCommonModes);

        // 1. Virtual keyboard assigns evdev 1 (x11 = 9) to 'a' via WP_KEYBOARD_EV_KEY.
        installKeymapWithKey9(keymap, "a");
        capturedDownCount = 0;
        capturedUpCount = 0;
        sendEvdevKey(kbd, 1, 1, YES);
        pumpRunLoopForCount(&capturedDownCount, 1);
        CHECK(capturedDownCount == 1);
        CHECK(capturedKeyCode == kVK_ANSI_A);
        CHECK(capturedKeyCode != kVK_Escape);
        CHECK(capturedUnmodifiedKeyCode == kVK_ANSI_A);
        CHECK(capturedCharLen == 1 && capturedChar == 'a');
        CHECK(conn->_lastHotKeyQueryCode == kVK_ANSI_A);
        CHECK([kbd isKeyDown: kVK_ANSI_A]);
        CHECK(![kbd isKeyDown: kVK_Escape]);

        // Reload keymap while key 9 is held; release must keep press-time kVK_ANSI_A and clear isKeyDown:.
        installKeymapWithKey9(keymap, "Escape");
        sendEvdevKey(kbd, 2, 1, NO);
        pumpRunLoopForCount(&capturedUpCount, 1);
        CHECK(capturedUpCount == 1);
        CHECK(capturedKeyCode == kVK_ANSI_A);
        CHECK(capturedUnmodifiedKeyCode == kVK_ANSI_A);
        CHECK(![kbd isKeyDown: kVK_ANSI_A]);
        CHECK(![kbd isKeyDown: kVK_Escape]);

        // 2. Shifted uppercase 'A' on x11 = 9 -> kVK_ANSI_A, not kVK_Escape.
        installKeymapWithKey9(keymap, "A");
        capturedDownCount = 0;
        [kbd postKeyEventForKeycode: 9 pressed: YES repeat: NO serial: 2 text: nil];
        pumpRunLoopForCount(&capturedDownCount, 1);
        CHECK(capturedDownCount == 1);
        CHECK(capturedKeyCode == kVK_ANSI_A);
        CHECK(capturedUnmodifiedKeyCode == kVK_ANSI_A);

        // 3. Space on x11 = 9 -> kVK_Space, not kVK_Escape.
        installKeymapWithKey9(keymap, "space");
        capturedDownCount = 0;
        [kbd postKeyEventForKeycode: 9 pressed: YES repeat: NO serial: 3 text: nil];
        pumpRunLoopForCount(&capturedDownCount, 1);
        CHECK(capturedDownCount == 1);
        CHECK(capturedKeyCode == kVK_Space);
        CHECK(capturedUnmodifiedKeyCode == kVK_Space);

        // 4. Non-ASCII keysym on x11 = 9 -> 0xFFFF fallback, not kVK_Escape.
        installKeymapWithKey9(keymap, "eacute");
        capturedDownCount = 0;
        [kbd postKeyEventForKeycode: 9 pressed: YES repeat: NO serial: 4 text: nil];
        pumpRunLoopForCount(&capturedDownCount, 1);
        CHECK(capturedDownCount == 1);
        CHECK(capturedKeyCode == 0xFFFF);
        CHECK(capturedUnmodifiedKeyCode == 0xFFFF);

        // 5. Real Escape key on x11 = 9 -> stays kVK_Escape (53) and isKeyDown:kVK_Escape tracks it.
        installKeymapWithKey9(keymap, "Escape");
        capturedDownCount = 0;
        capturedUpCount = 0;
        sendEvdevKey(kbd, 5, 1, YES);
        pumpRunLoopForCount(&capturedDownCount, 1);
        CHECK(capturedDownCount == 1);
        CHECK(capturedKeyCode == kVK_Escape);
        CHECK(capturedUnmodifiedKeyCode == kVK_Escape);
        CHECK(conn->_lastHotKeyQueryCode == kVK_Escape);
        CHECK([kbd isKeyDown: kVK_Escape]);
        sendEvdevKey(kbd, 6, 1, NO);
        pumpRunLoopForCount(&capturedUpCount, 1);
        CHECK(capturedUpCount == 1);
        CHECK(![kbd isKeyDown: kVK_Escape]);

        if (tapSource != NULL) {
            CFRunLoopSourceInvalidate(tapSource);
            CFRelease(tapSource);
        }
        if (tap != NULL) {
            CFMachPortInvalidate(tap);
            CFRelease(tap);
        }
    }
    if (failures == 0)
        printf("PASS coregraphics-wayland-virtual-escape-keycode\n");
    return failures != 0;
}
