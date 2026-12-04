// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// A minimal X11 window manager for tests: maps windows where they ask and applies their configure requests, except
// that a request which resizes a window outside the WM_NORMAL_HINTS size limits in force when the request was made is
// refused (nothing is done). The hints are kept from the property events the window manager has seen so far, so a
// hints update that a client sends after its configure request does not count for that request, however fast the
// window manager is. A window manager that caches the hints and checks a request against them (Mutter does) behaves
// like this.
// Build: cc -o x11-strict-hints-wm x11-strict-hints-wm.c -lX11
// Usage: DISPLAY=:N x11-strict-hints-wm   (the display must have no window manager)
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <stdlib.h>

static int failed;

// The last hints seen for each window the window manager has been asked to map.
#define MAX_WINDOWS 64
static struct {
    Window window;
    XSizeHints hints;
    int valid;
} known[MAX_WINDOWS];

// The slot of a window, -1 when it has none (and none is free to make, or none is wanted).
static int slotFor(Window w, int create) {
    int free_slot = -1;
    for (int i = 0; i < MAX_WINDOWS; i++) {
        if (known[i].window == w)
            return i;
        if (known[i].window == 0 && free_slot < 0)
            free_slot = i;
    }
    if (create && free_slot >= 0)
        known[free_slot].window = w;
    return create ? free_slot : -1;
}

static void readHints(Display *dpy, Window w) {
    int i = slotFor(w, 1);
    long supplied;
    if (i >= 0)
        known[i].valid = XGetWMNormalHints(dpy, w, &known[i].hints, &supplied) ? 1 : 0;
}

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
            readHints(dpy, ev.xmaprequest.window);
            XSelectInput(dpy, ev.xmaprequest.window, PropertyChangeMask);
            XMapWindow(dpy, ev.xmaprequest.window);
        } else if (ev.type == PropertyNotify && ev.xproperty.atom == XA_WM_NORMAL_HINTS) {
            readHints(dpy, ev.xproperty.window);
        } else if (ev.type == ConfigureRequest) {
            XConfigureRequestEvent *r = &ev.xconfigurerequest;
            int refuse = 0;
            int slot = slotFor(r->window, 0);
            if (slot >= 0 && known[slot].valid && (known[slot].hints.flags & PMinSize) && (known[slot].hints.flags & PMaxSize)) {
                XSizeHints hints = known[slot].hints;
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
