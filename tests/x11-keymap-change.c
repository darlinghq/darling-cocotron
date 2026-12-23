// A change of the X server's keymap or layout group, made by another client, reaches a running client: Xlib's
// lookup follows it and the cached keyboard layout is dropped. The code under test is that of
// CGSConnectionX11.m, cut out of it by tests/x11-keymap-change.sh.
//
// Usage: probe <xkb|core>; "core" hides XKB from Xlib, so only the core protocol's MappingNotify arrives.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <X11/XKBlib.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/XTest.h>
#include <X11/keysym.h>

#define YES 1
#define NO 0
typedef int BOOL;

static Display *_display;
static int _xkbEventBase = -1;
static int _keyboardLayoutGroup;
static int layoutCached;
static int compositionPending;
static int xkbEvents;
static int failures;

static int regrabs;
static void dropLayout(void) { layoutCached = 0; }
static void _updateHotKeyGrabs(void) { regrabs++; }
static void resetComposition(void) { compositionPending = 0; }
#include "methods.inc"

static BOOL processXEvent(XEvent *event) {
    switch (event->type) {
#include "mapping.inc"
    default:
#include "xkb.inc"
    }
    return NO;
}

static void pump(void) {
    // The other client has had its reply, so the events are already on their way.
    usleep(500000);
    XSync(_display, False);
    while (XPending(_display) > 0) {
        XEvent event;
        XNextEvent(_display, &event);
        xkbEvents += event.type == _xkbEventBase;
        processXEvent(&event);
    }
}

static char lookup(unsigned group) {
    XKeyEvent key = {.type = KeyPress, .display = _display, .keycode = 24, .state = XkbBuildCoreState(0, group)};
    char text[8] = {0};
    XLookupString(&key, text, sizeof(text) - 1, NULL, NULL);
    return text[0];
}

static void report(const char *mode, const char *step, int ok) {
    printf("%s %s: %s: cached layout %s, composition %s, %d XKB events\n", ok ? "ok  " : "FAIL", mode, step,
           layoutCached ? "kept" : "dropped", compositionPending ? "kept" : "reset", xkbEvents);
    failures += !ok;
    regrabs = 0;
    layoutCached = 1;
    compositionPending = 1;
    xkbEvents = 0;
}

// A change of the keymap ends a composition; a change of the group leaves it pending.
static void check(const char *mode, const char *step, unsigned group, char expected, int keepsComposition) {
    pump();
    char typed = lookup(group);
    if (typed != expected)
        printf("FAIL %s: %s: keycode 24 gives '%c', want '%c'\n", mode, step, typed, expected);
    // Hot keys are grabbed again when the keymap changed (which ends the composition), not for another group.
    report(mode, step, typed == expected && !layoutCached && compositionPending == keepsComposition
            && (keepsComposition || regrabs > 0));
}

static void run(const char *command) {
    if (system(command) != 0) {
        fprintf(stderr, "FAIL: %s\n", command);
        exit(1);
    }
}

int main(int argc, char **argv) {
    const char *mode = argc > 1 ? argv[1] : "xkb";
    int xkb = strcmp(mode, "core") != 0;

    run("setxkbmap us");
    if (!xkb)
        XkbIgnoreExtension(True);
    _display = XOpenDisplay(NULL);
    if (_display == NULL) {
        printf("FAIL %s: cannot open the display\n", mode);
        return 1;
    }
    int major = XkbMajorVersion, minor = XkbMinorVersion;
    if (xkb) {
        if (!XkbQueryExtension(_display, NULL, &_xkbEventBase, NULL, &major, &minor))
            return 1;
#include "select.inc"
    }

    // Xlib reads the map when first asked: the client now holds the US one.
    if (lookup(0) != 'q') {
        printf("FAIL %s: the US keymap gives '%c' for keycode 24\n", mode, lookup(0));
        return 1;
    }
    layoutCached = 1;
    compositionPending = 1;

    run("setxkbmap fr");
    // A client without XKB is told of the new keymap by MappingNotify as well.
    check(mode, "setxkbmap fr", 0, 'a', 0);

    // What xmodmap does.
    Display *other = XOpenDisplay(NULL);
    KeySym symbols[] = {XK_b, XK_B};
    XChangeKeyboardMapping(other, 24, 2, symbols, 1);
    XSync(other, False);
    // The server also sends MappingNotify for this, whose handler does the same work, so neither a handler that
    // ignores XkbMapNotify nor one without XkbRefreshKeyboardMapping() fails here.
    pump();
    if (xkb && xkbEvents == 0) {
        printf("FAIL %s: XKB did not report the change of the map\n", mode);
        failures++;
    }
    check(mode, "XChangeKeyboardMapping", 0, 'b', 0);

    // A desktop's layout switch between two loaded layouts changes the group, not the map. A client without XKB
    // hears nothing of it.
    if (xkb) {
        run("setxkbmap -layout us,fr");
        check(mode, "setxkbmap us,fr", 0, 'q', 0);

        KeyCode shift = XKeysymToKeycode(other, XK_Shift_L);
        XTestFakeKeyEvent(other, shift, True, CurrentTime);
        XTestFakeKeyEvent(other, shift, False, CurrentTime);
        XSync(other, False);
        pump();
        // The first key of another device is announced as a new keyboard; only the taps after it count.
        layoutCached = 1;
        compositionPending = 1;
        xkbEvents = 0;
        XTestFakeKeyEvent(other, shift, True, CurrentTime);
        XTestFakeKeyEvent(other, shift, False, CurrentTime);
        XSync(other, False);
        pump();
        report(mode, "Shift tap", xkbEvents == 0 && layoutCached && compositionPending);

        XkbLockGroup(other, XkbUseCoreKbd, 1);
        XSync(other, False);
        check(mode, "layout group 2", 1, 'a', 1);
        XkbLockGroup(other, XkbUseCoreKbd, 0);
        XSync(other, False);
        check(mode, "layout group 1", 0, 'q', 1);

        // A layout asked for between a group change and its event is already the new group's.
        XkbLockGroup(other, XkbUseCoreKbd, 1);
        XSync(other, False);
        _keyboardLayoutGroup = 1;
        pump();
        report(mode, "event of a group the layout already has", xkbEvents > 0 && layoutCached && compositionPending);
    }

    XCloseDisplay(other);
    XCloseDisplay(_display);
    return failures != 0;
}
