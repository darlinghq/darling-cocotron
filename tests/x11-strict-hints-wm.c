// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// A minimal X11 window manager for tests: maps windows where they ask and applies their configure requests, except
// that a request which resizes a window outside its *current* WM_NORMAL_HINTS size limits is refused (nothing is done).
// A window manager that checks a request against the hints at the time of the request (Mutter does) behaves like this.
// Build: cc -o x11-strict-hints-wm x11-strict-hints-wm.c -lX11
// Usage: DISPLAY=:N x11-strict-hints-wm   (the display must have no window manager)
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <stdlib.h>

static int failed;

static int onError(Display *d, XErrorEvent *e) {
    (void) d;
    (void) e;
    return 0;
}

static int onStartupError(Display *d, XErrorEvent *e) {
    (void) d;
    if (e->error_code == BadAccess)
        failed = 1;
    return 0;
}

int main(void) {
    Display *dpy = XOpenDisplay(NULL);
    if (dpy == NULL) {
        fprintf(stderr, "x11-strict-hints-wm: cannot open the display\n");
        return 1;
    }
    Window root = DefaultRootWindow(dpy);
    XSetErrorHandler(onStartupError);
    XSelectInput(dpy, root, SubstructureRedirectMask | SubstructureNotifyMask);
    XSync(dpy, False);
    if (failed) {
        fprintf(stderr, "x11-strict-hints-wm: another window manager is running\n");
        return 1;
    }
    XSetErrorHandler(onError);
    printf("READY\n");
    fflush(stdout);

    for (;;) {
        XEvent ev;
        XNextEvent(dpy, &ev);
        if (ev.type == MapRequest) {
            XMapWindow(dpy, ev.xmaprequest.window);
        } else if (ev.type == ConfigureRequest) {
            XConfigureRequestEvent *r = &ev.xconfigurerequest;
            XSizeHints hints;
            long supplied;
            int refuse = 0;
            if (XGetWMNormalHints(dpy, r->window, &hints, &supplied) && (hints.flags & PMinSize) && (hints.flags & PMaxSize)) {
                XWindowAttributes attr;
                XGetWindowAttributes(dpy, r->window, &attr);
                int width = (r->value_mask & CWWidth) ? r->width : attr.width;
                int height = (r->value_mask & CWHeight) ? r->height : attr.height;
                if (width < hints.min_width || width > hints.max_width || height < hints.min_height || height > hints.max_height)
                    refuse = 1;
            }
            if (!refuse) {
                XWindowChanges changes;
                changes.x = r->x;
                changes.y = r->y;
                changes.width = r->width;
                changes.height = r->height;
                changes.border_width = r->border_width;
                changes.sibling = r->above;
                changes.stack_mode = r->detail;
                XConfigureWindow(dpy, r->window, r->value_mask, &changes);
            }
        }
    }
}
