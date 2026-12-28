// Copyright (C) 2026 Darling contributors
// Guest test of what the hardware state functions and the pointer location answer on Wayland when the pointer or the
// keyboard is taken away: the protocol events are given to the decoders of the Wayland backend by hand, so that each
// case is the same with any compositor. The seat has to have a pointer and a keyboard with a keymap: see
// cgs-input-state.sh.
// CFLAGS: -framework AppKit -framework ApplicationServices
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

union Argument { int32_t i; uint32_t u; const char *s; void *o; void *a; int h; };
struct Array { size_t size, alloc; void *data; };
typedef uint32_t CGSConnectionID;
extern CGSConnectionID CGSMainConnectionID(void);
extern id _CGSConnectionForID(CGSConnectionID cid);
@interface NSObject (InputStateFixture)
- (id)platformWindow;
- (void *)surface;
- (void)keyboardEvent:(uint32_t)opcode arguments:(union Argument *)args;
- (void)pointerEvent:(uint32_t)opcode arguments:(union Argument *)args;
- (void)seatCapabilities:(uint32_t)capabilities;
- (void)processPendingEvents;
- (int32_t)beginToplevelMoveByWindowSystem;
- (void)nativeObjectDestroyed:(void *)object;
- (void)sourceEvent:(uint32_t)opcode proxy:(void *)proxy arguments:(union Argument *)args;
@end

// The key codes of the compositor's events (evdev) and the virtual key codes they stand for.
enum { EvdevA = 30, EvdevShift = 42, ButtonLeft = 0x110, KeyA = 0, KeyShift = 56 };
enum { PointerEnter, PointerLeave, PointerMotion, PointerButton };
enum { DragCancelled = 2, DragDropped, DragFinished };
enum { KeyboardEnter = 1, KeyboardLeave, KeyboardKey, KeyboardModifiers };

static id connection, pointer;
static NSWindow *first, *second;
static int failures;
#define CHECK(what) do { if (!(what)) { printf("FAIL line %d: %s\n", __LINE__, #what); failures++; } } while (0)

static void *surfaceOf(NSWindow *window) {
    return [[window platformWindow] surface];
}

static id decoder(const char *name) {
    Ivar ivar = class_getInstanceVariable(object_getClass(connection), name);
    return ivar ? object_getIvar(connection, ivar) : nil;
}

static void enterPointer(NSWindow *window, int x, int y) {
    union Argument a[4] = {{.u = 1}, {.o = surfaceOf(window)}, {.i = x * 256}, {.i = y * 256}};
    [pointer pointerEvent:PointerEnter arguments:a];
}
static void leavePointer(NSWindow *window) {
    union Argument a[2] = {{.u = 2}, {.o = surfaceOf(window)}};
    [pointer pointerEvent:PointerLeave arguments:a];
}
static void motion(int x, int y) {
    union Argument a[3] = {{.u = 0}, {.i = x * 256}, {.i = y * 256}};
    [pointer pointerEvent:PointerMotion arguments:a];
}
static void button(BOOL down) {
    union Argument a[4] = {{.u = 3}, {.u = 0}, {.u = ButtonLeft}, {.u = down}};
    [pointer pointerEvent:PointerButton arguments:a];
}
static void enterKeyboard(NSWindow *window, uint32_t *keys, size_t count) {
    struct Array array = {count * sizeof(uint32_t), count * sizeof(uint32_t), keys};
    union Argument a[3] = {{.u = 1}, {.o = surfaceOf(window)}, {.a = &array}};
    [connection keyboardEvent:KeyboardEnter arguments:a];
}
static void leaveKeyboard(NSWindow *window) {
    union Argument a[2] = {{.u = 2}, {.o = surfaceOf(window)}};
    [connection keyboardEvent:KeyboardLeave arguments:a];
}
static void key(uint32_t code, BOOL down) {
    union Argument a[4] = {{.u = 1}, {.u = 0}, {.u = code}, {.u = down}};
    [connection keyboardEvent:KeyboardKey arguments:a];
}
static void modifiers(uint32_t depressed) {
    union Argument a[5] = {{.u = 1}, {.u = depressed}, {.u = 0}, {.u = 0}, {.u = 0}};
    [connection keyboardEvent:KeyboardModifiers arguments:a];
}
static void holdShiftAndA(void) {
    key(EvdevShift, YES);
    modifiers(1);
    key(EvdevA, YES);
}

static const CGEventSourceStateID hid = kCGEventSourceStateHIDSystemState;
static BOOL keyDown(CGKeyCode code) {
    return CGEventSourceKeyState(hid, code);
}
static BOOL buttonDown(void) {
    return CGEventSourceButtonState(hid, kCGMouseButtonLeft);
}
static BOOL shiftFlag(void) {
    return (CGEventSourceFlagsState(hid) & kCGEventFlagMaskShift) != 0;
}
static CGPoint location(void) {
    CGEventRef event = CGEventCreate(NULL);
    CGPoint point = CGEventGetLocation(event);
    CFRelease(event);
    return point;
}
// Where the pointer should be said to be: the window's origin, as the backend has it, plus the point in the surface.
static BOOL isAt(CGPoint origin, int x, int y) {
    CGPoint at = location();
    if (at.x != origin.x + x || at.y != origin.y + y)
        printf("     the pointer is said to be at %g,%g, not %g,%g\n", at.x, at.y, origin.x + x, origin.y + y);
    return at.x == origin.x + x && at.y == origin.y + y;
}
static CGPoint originOf(NSWindow *window) {
    enterPointer(window, 0, 0);
    CGPoint origin = location();
    leavePointer(window);
    return origin;
}

@interface FixtureApplication : NSApplication
@end
@implementation FixtureApplication
- (void)test:(id)sender {
    connection = _CGSConnectionForID(CGSMainConnectionID());
    pointer = decoder("_pointerDecoder");
    CHECK(pointer != nil && decoder("_keyboardDecoder") != nil);
    CGPoint one = originOf(first), two = originOf(second);

    // Out of the surfaces the last known point, and the new place on the way back.
    enterPointer(first, 10, 60);
    CHECK(isAt(one, 10, 60));
    leavePointer(first);
    CHECK(isAt(one, 10, 60));
    enterPointer(first, 100, 50);
    CHECK(isAt(one, 100, 50));
    // A press that leaves the surface keeps the pointer until the release.
    button(YES);
    motion(-30, -10);
    CHECK(buttonDown() && isAt(one, -30, -10));
    button(NO);
    CHECK(!buttonDown());
    leavePointer(first);
    // Two windows. A press that goes over to the other one (as under a popup grab) stays down.
    enterPointer(second, 50, 60);
    CHECK(isAt(two, 50, 60));
    button(YES);
    leavePointer(second);
    enterPointer(first, 60, 70);
    CHECK(buttonDown());
    button(NO);
    CHECK(!buttonDown());
    // A drag takes the pointer and the release is not sent: its end releases the button.
    for (uint32_t end = DragCancelled; end <= DragDropped; end++) {
        enterPointer(first, 60, 70);
        button(YES);
        leavePointer(first);
        CHECK(buttonDown());
        [[[NSClassFromString(@"CGSWaylandDragSession") alloc] init] sourceEvent:end proxy:NULL arguments:NULL];
        CHECK(!buttonDown());
    }

    // The finished event of a drop does not end a newer press.
    id session = [[NSClassFromString(@"CGSWaylandDragSession") alloc] init];
    [session sourceEvent:DragDropped proxy:NULL arguments:NULL];
    enterPointer(first, 60, 70);
    button(YES);
    [session sourceEvent:DragFinished proxy:NULL arguments:NULL];
    CHECK(buttonDown());
    button(NO);
    // Out of a popup's surfaces and back in later: the button is still down.
    button(YES);
    leavePointer(first);
    [connection processPendingEvents];
    enterPointer(second, 60, 70);
    CHECK(buttonDown());
    button(NO);
    // A window move takes the pointer and the release: the pointer comes back later.
    union Argument press[4] = {{.u = 3}, {.u = 0}, {.u = ButtonLeft}, {.u = YES}};
    leavePointer(second);
    enterPointer(first, 60, 70);
    [pointer pointerEvent:PointerButton arguments:press];
    CHECK([[first platformWindow] beginToplevelMoveByWindowSystem] == 0);
    leavePointer(first);
    CHECK(buttonDown());
    enterPointer(first, 60, 70);
    CHECK(!buttonDown());
    // A move the compositor did not take: the next press is the program's again.
    [pointer pointerEvent:PointerButton arguments:press];
    CHECK([[first platformWindow] beginToplevelMoveByWindowSystem] == 0);
    button(NO);
    button(YES);
    leavePointer(first);
    enterPointer(first, 60, 70);
    CHECK(buttonDown());
    button(NO);
    leavePointer(first);

    // A key and a modifier held when the focus leaves, and let go while it is away.
    enterKeyboard(first, NULL, 0);
    modifiers(0);
    holdShiftAndA();
    CHECK(keyDown(KeyA) && keyDown(KeyShift) && shiftFlag());
    leaveKeyboard(first);
    CHECK(!keyDown(KeyA) && !keyDown(KeyShift) && !shiftFlag());
    // The focus comes with keys still held, which the enter event lists.
    uint32_t held[] = {EvdevShift, EvdevA};
    enterKeyboard(first, held, 2);
    modifiers(1);
    CHECK(keyDown(KeyA) && keyDown(KeyShift) && shiftFlag());
    key(EvdevA, NO);
    key(EvdevShift, NO);
    modifiers(0);
    CHECK(!keyDown(KeyA) && !keyDown(KeyShift) && !shiftFlag());
    // The focus moves to the other window with the keys held.
    holdShiftAndA();
    leaveKeyboard(first);
    enterKeyboard(second, held, 2);
    modifiers(1);
    CHECK(keyDown(KeyA) && keyDown(KeyShift) && shiftFlag());

    // The seat takes pointer and keyboard away, with no leave before it.
    enterPointer(second, 70, 80);
    button(YES);
    [connection seatCapabilities:0];
    CHECK(!buttonDown() && isAt(two, 70, 80));
    CHECK(!keyDown(KeyA) && !keyDown(KeyShift) && !shiftFlag());
    [connection seatCapabilities:3];
    pointer = decoder("_pointerDecoder");

    // The window is closed with a button and keys held, before any leave.
    enterPointer(first, 40, 50);
    button(YES);
    enterKeyboard(first, NULL, 0);
    modifiers(0);
    holdShiftAndA();
    void *gone = surfaceOf(first);
    [connection nativeObjectDestroyed:gone];
    CHECK(!buttonDown() && isAt(one, 40, 50));
    CHECK(!keyDown(KeyA) && !keyDown(KeyShift) && !shiftFlag());

    printf("%s (%d failures)\n", failures ? "FAILED" : "ALL PASSED", failures);
    fflush(stdout);
    exit(failures != 0);
}
@end

static NSWindow *makeWindow(int x) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(x, 100, 300, 200)
            styleMask:NSTitledWindowMask backing:NSBackingStoreBuffered defer:NO];
    [window makeKeyAndOrderFront:nil];
    return window;
}

int main(void) {
    [NSAutoreleasePool new];
    [FixtureApplication sharedApplication];
    first = makeWindow(0);
    second = makeWindow(350);
    [NSTimer scheduledTimerWithTimeInterval:3 target:NSApp selector:@selector(test:) userInfo:nil repeats:NO];
    [NSApp run];
    return 2;
}
