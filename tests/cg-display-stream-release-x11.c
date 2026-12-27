// Copyright (C) 2026 Darling contributors
// Host helper for tests/cg-display-stream-release-x11.sh: copies the output of cg-display-stream-release.m, and after the
// lines "before", "kept" and "released" looks at the windows as another client of the X server. Only after "kept" is there
// a window whose pixels the server keeps (Composite), and the capture's own window. It has a window with a border, in the
// colour of the test's own and with nothing but a background, which has to be in the frames too, without the border.
#include <X11/Xlib.h>
#include <stdio.h>
#include <string.h>

// Of libXcomposite, declared here because its headers are not always there
extern Pixmap XCompositeNameWindowPixmap(Display *display, Window window);

static int refused;

static int note(Display *display, XErrorEvent *event) {
    refused = 1; // a window without such pixels has no pixmap; one that has gone neither
    return 0;
}

int main(void) {
    Display *display = XOpenDisplay(NULL);
    char line[256];
    int failures = 0, looks = 0;
    if (display == NULL)
        return 1;
    XSetErrorHandler(note);
    XSetWindowAttributes magenta = { .background_pixel = 0xff00ff, .border_pixel = 0xff00ff, .override_redirect = True };
    XMapWindow(display, XCreateWindow(display, DefaultRootWindow(display), 10, 10, 50, 50, 3, CopyFromParent, InputOutput,
        CopyFromParent, CWBackPixel | CWBorderPixel | CWOverrideRedirect, &magenta));
    XSync(display, False);
    while (fgets(line, sizeof(line), stdin) != NULL) {
        int kept = strcmp(line, "kept\n") == 0;
        fputs(line, stdout);
        if (!kept && strcmp(line, "before\n") != 0 && strcmp(line, "released\n") != 0)
            continue;
        Window root, parent, *children = NULL;
        unsigned count = 0;
        int pixmaps = 0, readers = 0;
        XQueryTree(display, DefaultRootWindow(display), &root, &parent, &children, &count);
        for (unsigned i = 0; i < count; i++) {
            XWindowAttributes attributes;
            int properties = 0;
            if (!XGetWindowAttributes(display, children[i], &attributes) || attributes.map_state != IsViewable)
                continue;
            Atom *names = XListProperties(display, children[i], &properties);
            for (int j = 0; j < properties; j++)
                readers += names[j] == XInternAtom(display, "_DARLING_CGS_SCREEN_READER", False);
            if (names != NULL)
                XFree(names);
            refused = 0;
            Pixmap pixmap = XCompositeNameWindowPixmap(display, children[i]);
            XSync(display, False);
            if (!refused)
                XFreePixmap(display, pixmap);
            pixmaps += !refused;
        }
        if (children != NULL)
            XFree(children);
        looks++;
        printf("  windows with pixels of their own: %d, of the capture: %d\n", pixmaps, readers);
        if (kept ? pixmaps < 2 || readers != 1 : pixmaps != 0 || readers != 0) {
            printf("FAIL: %s", line);
            failures++;
        }
        fflush(stdout);
    }
    return failures != 0 || looks != 4;
}
