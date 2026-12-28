// Copyright (C) 2026 Darling contributors
// Host test of CoreGraphics/X11.backend/X11InputState.h against a real X server, which XTest drives: what the input
// state answers, and how many requests it costs. Run by tests/cg-input-state-x11.sh.
#include "../CoreGraphics/X11.backend/X11InputState.h"

#include <X11/extensions/XTest.h>
#include <X11/keysym.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>

// The process under test, and the client that drives the server and owns the other window.
static Display *display, *driver;
static Window window, other;
static CGSInputState state;
static int failures;
#define CHECK(what) do { if (!(what)) { printf("FAIL line %d: %s\n", __LINE__, #what); failures++; } } while (0)

static uint64_t now(void) {
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    return (uint64_t) time.tv_sec * 1000000000u + time.tv_nsec;
}

static Bool drains(Display *ignored, XEvent *event, XPointer drain) {
    return X11InputStateDrains(event, (X11InputDrain *) drain);
}

static const uint8_t toKeycode[2] = { 0, 50 }; // virtual key code 1 is the left Shift key

// What a state query does on the main thread (refreshHardwareState), with no round trip before the queue is taken.
static void drain(void) {
    X11InputDrain what = { .xkbEventBase = -1 };
    XEvent event;
    while (XCheckIfEvent(display, &event, drains, (XPointer) &what))
        X11InputStateTrackEvent(&state, DefaultRootWindow(display), &event);
    X11InputStateDrained(&state, &what);
    char keymap[32];
    XQueryKeymap(display, keymap);
}

// What the run loop takes: everything.
static void runLoop(void) {
    XEvent event;
    XSync(display, False);
    while (XPending(display)) {
        XNextEvent(display, &event);
        X11InputStateTrackEvent(&state, DefaultRootWindow(display), &event);
    }
}

// What the other client did has reached the queue of the process.
static void delivered(void) {
    XSync(driver, False);
    XSync(display, False);
}

static void motion(int x, int y) {
    XTestFakeMotionEvent(driver, -1, x, y, CurrentTime);
    delivered();
}

static void button(int number, Bool down) {
    XTestFakeButtonEvent(driver, number, down, CurrentTime);
    delivered();
}

static void later(void) {
    usleep(2 * CGS_INPUT_STATE_MAX_AGE / 1000);
}

static int isAt(int wantX, int wantY) {
    double x, y;
    X11InputStatePosition(display, &state, now, &x, &y);
    if (x != wantX || y != wantY)
        printf("     the pointer is said to be at %g,%g, not %d,%d\n", x, y, wantX, wantY);
    return x == wantX && y == wantY;
}

static uint32_t buttons(void) {
    return X11InputStateButtonsDown(display, &state, now);
}

static Window makeWindow(Display *of, int x, long events) {
    XSetWindowAttributes attributes = { .override_redirect = True, .event_mask = events };
    Window made = XCreateWindow(of, DefaultRootWindow(of), x, 0, 300, 300, 0, CopyFromParent, InputOutput,
                                CopyFromParent, CWOverrideRedirect | CWEventMask, &attributes);
    XMapRaised(of, made);
    XSync(of, False);
    return made;
}

// Requests for 1000 questions, of which buttons are the ones that cost: one for each millisecond at most.
static unsigned long ask(const char *what, int buttonsToo, unsigned long *milliseconds) {
    unsigned long before = NextRequest(display);
    uint64_t started = now();
    for (int i = 0; i < 1000; i++) {
        double x, y;
        X11InputStatePosition(display, &state, now, &x, &y);
        if (buttonsToo)
            buttons();
    }
    unsigned long requests = NextRequest(display) - before;
    *milliseconds = (now() - started) / CGS_INPUT_STATE_MAX_AGE;
    printf("%s: %lu requests for 1000 questions in %lu ms\n", what, requests, *milliseconds);
    return requests;
}

static void testRequests(void) {
    unsigned long milliseconds;
    motion(100, 100);
    runLoop();
    motion(100, 101);
    motion(100, 100);
    drain();
    // Xwayland sends an EnterNotify with a motion of XTest, which stays queued: the server is asked then.
    int opcode, event, error;
    int xwayland = XQueryExtension(display, "XWAYLAND", &opcode, &event, &error);
    unsigned long requests = ask("position, over the own window", 0, &milliseconds);
    CHECK(requests <= (xwayland ? milliseconds + 1 : 0));
    requests = ask("position and buttons, over the own window", 1, &milliseconds);
    CHECK(requests <= milliseconds + 1);
    CHECK(isAt(100, 100));
    CGSInputStateForget(&state, CGSInputAll);
    requests = ask("position and buttons, not known from events", 1, &milliseconds);
    CHECK(requests >= 1 && requests <= milliseconds + 1);
}

// A press posted on the connection of the process while a motion waits in its queue: the drain takes the motion, and
// the event of the press is not there yet.
static void testPostedPress(void) {
    int missed = 0;
    for (int i = 0; i < 200; i++) {
        motion(100, 100 + i % 50);
        runLoop();
        motion(101, 100 + i % 50);
        XTestFakeButtonEvent(display, 1, True, CurrentTime);
        XFlush(display);
        CGSInputStateForget(&state, CGSInputAll); // as the backend does for a posted event
        drain();
        missed += buttons() != 1;
        XTestFakeButtonEvent(display, 1, False, CurrentTime);
        XSync(display, False);
        runLoop();
    }
    if (missed != 0)
        printf("     %d of 200 posted presses were not seen\n", missed);
    CHECK(missed == 0);
}

// Events that XTest does not bring about here, fed by hand: each forgets the pointer, and those that the drain leaves
// in the queue mark it stale.
static void testByHand(void) {
    static const int types[] = { KeyPress, KeyRelease, ButtonPress, ButtonRelease, EnterNotify, LeaveNotify,
                                 FocusIn, FocusOut, KeymapNotify };
    for (unsigned int i = 0; i < sizeof(types) / sizeof(types[0]); i++) {
        double x, y;
        XEvent event = { .xmotion = { .type = MotionNotify, .root = DefaultRootWindow(display), .same_screen = True } };
        X11InputStateTrackEvent(&state, DefaultRootWindow(display), &event);
        CHECK(CGSInputStateReadPosition(&state, now(), &x, &y));
        event.type = types[i];
        X11InputDrain what = { .xkbEventBase = -1 };
        Bool taken = X11InputStateDrains(&event, &what);
        CHECK(taken == (types[i] <= ButtonRelease));
        CHECK(what.pointerStale == !taken);
        X11InputStateTrackEvent(&state, DefaultRootWindow(display), &event);
        if (CGSInputStateReadPosition(&state, now(), &x, &y)) {
            printf("FAIL: an event of type %d left the pointer known\n", types[i]);
            failures++;
        }
    }
}

static void testDelivered(void) {
    motion(110, 100);
    drain();
    // A delivered press is seen however new the reply in hand.
    CHECK(buttons() == 0);
    button(1, True);
    drain();
    CHECK(buttons() == 1);
    motion(120, 130);
    drain();
    CHECK(isAt(120, 130));
    CHECK(buttons() == 1);
    button(1, False);
    drain();
    CHECK(buttons() == 0);
    for (int x = 2; x <= 3; x++) {
        motion(120, 130 + x);
        drain();
        button(x, True);
        drain();
        CHECK(buttons() == (x == 2 ? 4 : 2)); // X: 2 is the center button, 3 the right one
        button(x, False);
    }
}

static void testOtherClient(void) {
    motion(100, 100);
    drain();
    CHECK(isAt(100, 100));
    // The LeaveNotify stays in the queue, where only the drain sees it.
    motion(450, 100);
    drain();
    CHECK(isAt(450, 100));
    later();
    motion(460, 110);
    CHECK(isAt(460, 110));
    button(1, True);
    later();
    CHECK(buttons() == 1);
    button(1, False);
    // Back at another place, and out again with the run loop taking the events.
    motion(30, 40);
    runLoop();
    CHECK(isAt(30, 40));
    CHECK(buttons() == 0);
    motion(470, 120);
    runLoop();
    CHECK(isAt(470, 120));
}

static void testPressLeavesWindow(void) {
    motion(100, 100);
    drain();
    button(1, True);
    motion(480, 130);
    drain();
    CHECK(isAt(480, 130));
    CHECK(buttons() == 1);
    button(1, False);
    drain();
    CHECK(buttons() == 0);
}

static void testSynthetic(void) {
    motion(100, 100);
    runLoop();
    motion(100, 101);
    motion(100, 100);
    drain();
    CHECK(isAt(100, 100));
    XEvent event = { .xmotion = { .type = MotionNotify, .window = window, .root = DefaultRootWindow(driver),
                                  .x_root = 7, .y_root = 8, .same_screen = True } };
    XSendEvent(driver, window, False, PointerMotionMask, &event);
    delivered();
    drain();
    CHECK(isAt(100, 100));
}

static void testWindowClosedUnderPointer(void) {
    motion(100, 100);
    drain();
    XDestroyWindow(display, window);
    runLoop();
    later();
    motion(200, 210);
    runLoop();
    CHECK(isAt(200, 210));
    CHECK(buttons() == 0);
}

int main(void) {
    display = XOpenDisplay(NULL);
    driver = XOpenDisplay(NULL);
    if (display == NULL || driver == NULL) {
        printf("FAIL: no display\n");
        return 1;
    }
    CGSInputStateInit(&state);
    other = makeWindow(driver, 400, 0);
    // The events a window of the process selects (CGSWindowX11.m).
    window = makeWindow(display, 0, KeyPressMask | KeyReleaseMask | FocusChangeMask | ButtonPressMask |
                        ButtonReleaseMask | PointerMotionMask | EnterWindowMask | LeaveWindowMask | ExposureMask |
                        StructureNotifyMask);
    XSetInputFocus(display, window, RevertToPointerRoot, CurrentTime);
    runLoop();

    testByHand();
    testPostedPress();
    testRequests();
    testDelivered();
    testOtherClient();
    testPressLeavesWindow();
    testSynthetic();
    testWindowClosedUnderPointer();
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
