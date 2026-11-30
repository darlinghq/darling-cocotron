/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// Prints the pixel of a window at each "x,y" argument as "x,y RRGGBB", read from the X server.
// Usage: coregraphics-x11-present-backing-probe <window id> <x,y>...
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    if (argc < 3)
        return 2;
    Display *display = XOpenDisplay(NULL);
    if (display == NULL)
        return 1;
    Window window = (Window) strtoul(argv[1], NULL, 0);
    for (int i = 2; i < argc; i++) {
        int x, y;
        if (sscanf(argv[i], "%d,%d", &x, &y) != 2)
            return 2;
        XImage *image = XGetImage(display, window, x, y, 1, 1, AllPlanes, ZPixmap);
        if (image == NULL)
            return 1;
        printf("%d,%d %06lX\n", x, y, XGetPixel(image, 0, 0) & 0xffffff);
        XDestroyImage(image);
    }
    return 0;
}
