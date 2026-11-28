// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
// Host helper for tests/appkit-x11-active-window-gone.sh: windows of another client that are the focused one
// (_NET_ACTIVE_WINDOW on the root window, set here so that no window manager is needed) for a moment and are
// destroyed while the property still names them, as when a window closes before the window manager has
// updated the property. Rounds of that run for the given number of seconds.
// usage: x11-active-window-gone <seconds>
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(int argc, char **argv) {
    double seconds = argc > 1 ? atof(argv[1]) : 6;
    Display *dpy = XOpenDisplay(NULL);
    if (dpy == NULL) {
        fprintf(stderr, "cannot open the display\n");
        return 1;
    }
    Window root = DefaultRootWindow(dpy);
    Atom active = XInternAtom(dpy, "_NET_ACTIVE_WINDOW", False);
    for (int round = 0; round < (int) (seconds * 50); round++) {
        Window win = XCreateSimpleWindow(dpy, root, 500, 400, 300, 200, 0, 0, 0);
        XMapWindow(dpy, win);
        unsigned long id = win;
        XChangeProperty(dpy, root, active, XA_WINDOW, 32, PropModeReplace, (unsigned char *) &id, 1);
        XSync(dpy, False);
        usleep(round % 3 * 2000);
        XDestroyWindow(dpy, win);
        XSync(dpy, False);
        usleep(round % 5 * 1500);
        XDeleteProperty(dpy, root, active);
        XSync(dpy, False);
        usleep(10000);
    }
    XCloseDisplay(dpy);
    return 0;
}
