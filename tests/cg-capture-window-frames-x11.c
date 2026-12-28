// Copyright (C) 2026 Darling contributors
// Host helper for tests/cg-capture-window-frames-x11.sh: takes the two windows of cg-capture-window-frames.m, 320 x 220 and
// 300 x 200 pixels, into frames as window managers make them, and says how much of the second one the screen shows.
// usage: cg-capture-window-frames-x11 plain|pid|deep|tabs
//   pid: the frame has _NET_WM_PID, as an application's window has      deep: three more windows between frame and window
//   tabs: both windows are in one frame, the first in front until the second has a sharing type
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static Display *display;
static Window root;

static int ignore(Display *failed, XErrorEvent *event) {
    return 0; // a window of the test can be gone
}

static Window find(int width, int height) {
    Window ignored, *children = NULL, found = None;
    unsigned count = 0;
    XQueryTree(display, root, &ignored, &ignored, &children, &count);
    for (unsigned i = 0; i < count; i++) {
        XWindowAttributes attributes;
        if (XGetWindowAttributes(display, children[i], &attributes) && attributes.width == width &&
            attributes.height == height && attributes.map_state == IsViewable)
            found = children[i];
    }
    if (children != NULL)
        XFree(children);
    return found;
}

static Window frame(Window parent, int x, int y) {
    XSetWindowAttributes attributes = { .override_redirect = True, .background_pixel = 0x404040 };
    Window window = XCreateWindow(display, parent, x, y, 340, 260, 0, CopyFromParent, InputOutput, CopyFromParent,
        CWOverrideRedirect | CWBackPixel, &attributes);
    XMapWindow(display, window);
    return window;
}

// Into a frame, with the mark that says it is an application's window (ICCCM, 4.1.3.1)
static void manage(Window window, Window parent, int x, int y) {
    Atom state = XInternAtom(display, "WM_STATE", False);
    long normal[2] = { NormalState, None };
    XChangeProperty(display, window, state, state, 32, PropModeReplace, (unsigned char *) normal, 2);
    XReparentWindow(display, window, parent, x, y);
    XMapRaised(display, window);
}

static int magentaOnScreen(void) {
    XWindowAttributes attributes;
    int result = 0;
    XGetWindowAttributes(display, root, &attributes);
    XImage *image = XGetImage(display, root, 0, 0, attributes.width, attributes.height, AllPlanes, ZPixmap);
    for (int y = 0; y < attributes.height; y++)
        for (int x = 0; x < attributes.width; x++)
            result += (XGetPixel(image, x, y) & 0xffffff) == 0xff00ff;
    XDestroyImage(image);
    return result;
}

static int hasSharingType(Window window) {
    Atom type = None;
    int format;
    unsigned long count, rest;
    unsigned char *data = NULL;
    XGetWindowProperty(display, window, XInternAtom(display, "_DARLING_CGS_WINDOW_SHARING", False), 0, 1, False,
        AnyPropertyType, &type, &format, &count, &rest, &data);
    if (data != NULL)
        XFree(data);
    return type != None;
}

int main(int argc, char **argv) {
    Window green = None, window = None;
    if (argc != 2 || (display = XOpenDisplay(NULL)) == NULL)
        return 2;
    root = DefaultRootWindow(display);
    XSetErrorHandler(ignore);
    for (int i = 0; i < 1200 && (green == None || window == None); i++, usleep(50000)) {
        green = find(320, 220);
        window = find(300, 200);
    }
    if (green == None || window == None)
        return 2;
    Window outer = frame(root, 380, 280), inner = outer;
    if (strcmp(argv[1], "pid") == 0) {
        long pid = getpid();
        XChangeProperty(display, outer, XInternAtom(display, "_NET_WM_PID", False), XA_CARDINAL, 32, PropModeReplace,
            (unsigned char *) &pid, 1);
    }
    for (int i = 0; strcmp(argv[1], "deep") == 0 && i < 3; i++)
        inner = frame(inner, 0, 0);
    manage(window, inner, 10, 30);
    if (strcmp(argv[1], "tabs") == 0)
        manage(green, outer, 0, 20);
    XSync(display, False);
    for (int i = 0; i < 1200 && !hasSharingType(window); i++)
        usleep(50000);
    XRaiseWindow(display, window);
    XSync(display, False);
    sleep(1);
    printf("on the screen: %d pixels of the window\n", magentaOnScreen());
    fflush(stdout);
    sleep(60); // the frames go with this process
    return 0;
}
