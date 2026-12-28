// Copyright (C) 2026 Lubos Dolezel
//
// A panel of the desktop, for tests: a dock window along one edge of the screen that reserves its thickness with
// _NET_WM_STRUT_PARTIAL. Runs until it is killed.
//
//   x11-desktop-panel top|bottom|left|right THICKNESS
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    static const char *const edges[] = {"left", "right", "top", "bottom"};
    int edge = 0, thickness = argc > 2 ? atoi(argv[2]) : 0;
    Display *display = XOpenDisplay(NULL);

    while (edge < 4 && (argc < 2 || strcmp(argv[1], edges[edge]) != 0))
        edge++;
    if (edge == 4 || thickness <= 0 || display == NULL)
        return 2;

    int screen = DefaultScreen(display), width = DisplayWidth(display, screen), height = DisplayHeight(display, screen);
    int x = edge == 1 ? width - thickness : 0, y = edge == 3 ? height - thickness : 0;
    int w = edge < 2 ? thickness : width, h = edge < 2 ? height : thickness;
    Window window = XCreateSimpleWindow(display, DefaultRootWindow(display), x, y, w, h, 0, 0, WhitePixel(display, screen));

    Atom dock = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DOCK", False);
    XChangeProperty(display, window, XInternAtom(display, "_NET_WM_WINDOW_TYPE", False), XA_ATOM, 32, PropModeReplace,
                    (const unsigned char *) &dock, 1);
    long strut[12] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
    strut[edge] = thickness;
    strut[4 + 2 * edge + 1] = (edge < 2 ? height : width) - 1;
    XChangeProperty(display, window, XInternAtom(display, "_NET_WM_STRUT_PARTIAL", False), XA_CARDINAL, 32,
                    PropModeReplace, (const unsigned char *) strut, 12);
    XMapWindow(display, window);
    XFlush(display);
    for (;;) {
        XEvent event;
        XNextEvent(display, &event);
    }
}
