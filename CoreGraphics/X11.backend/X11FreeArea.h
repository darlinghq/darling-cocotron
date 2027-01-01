/* What the desktop's panels leave free of a monitor, for the X11 backend.
 *
 * A panel reserves a strip along an edge of the root window with _NET_WM_STRUT_PARTIAL (EWMH: left, right, top,
 * bottom, then the start and end of each strip along its edge), or with the older _NET_WM_STRUT, whose strips run
 * along the whole edge. The window manager's _NET_WORKAREA is one rectangle for all monitors, so it cannot say
 * that a panel is on one monitor only: it is used only when no window has a strut.
 *
 * Darling's own menu bar is a dock window with a strut as well. It is marked with _DARLING_MENU_BAR and not
 * counted here, because AppKit takes the menu bar off the visible frame itself.
 *
 * A strip is taken off a monitor when its inner edge lies inside that monitor, so that a panel on an inner edge
 * of a lower or right monitor does not empty the monitor before it.
 *
 * Only Xlib, no Objective-C. */
#ifndef X11_FREE_AREA_H
#define X11_FREE_AREA_H

#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <stdbool.h>
#include <stdlib.h>

#define X11_FREE_AREA_MENU_BAR_PROPERTY "_DARLING_MENU_BAR"

typedef struct {
    long x, y, width, height; /* root coordinates, device pixels */
} X11Area;

typedef struct {
    Window window;
    long strut[12]; /* as _NET_WM_STRUT_PARTIAL */
} X11Strut;

typedef struct {
    X11Strut *struts; /* of other programs' panels */
    int count;
    bool ownMenuBar;  /* a marked menu bar reserves space */
    long rootWidth, rootHeight;
    bool hasWorkArea;
    X11Area workArea; /* of the current desktop */
} X11Panels;

/* Up to max 32-bit items of a property into values; the number read. */
static inline int X11FreeAreaRead(Display *display, Window window, const char *name, Atom wanted, long offset,
                                  long *values, int max) {
    Atom type = None;
    int format = 0;
    unsigned long count = 0, after = 0;
    unsigned char *data = NULL;
    int read = 0;
    if (XGetWindowProperty(display, window, XInternAtom(display, name, False), offset, max, False, wanted, &type,
                           &format, &count, &after, &data) == Success &&
        data != NULL && type == wanted && format == 32) {
        for (; read < (int) count && read < max; read++)
            values[read] = ((long *) data)[read];
    }
    if (data != NULL)
        XFree(data);
    return read;
}

/* Reads the panels of the screen. A window of the list may be gone already: the caller ignores BadWindow.
 * Free the struts with free(). */
static inline void X11PanelsRead(Display *display, X11Panels *panels) {
    Window root = DefaultRootWindow(display), ignored;
    int x, y;
    unsigned int width = 0, height = 0, border, depth;
    *panels = (X11Panels) {0};
    if (XGetGeometry(display, root, &ignored, &x, &y, &width, &height, &border, &depth)) {
        panels->rootWidth = width;
        panels->rootHeight = height;
    }

    static const int kMaxClients = 4096;
    long *clients = malloc(kMaxClients * sizeof *clients);
    if (clients == NULL)
        return;
    int clientCount = X11FreeAreaRead(display, root, "_NET_CLIENT_LIST", XA_WINDOW, 0, clients, kMaxClients);
    panels->struts = calloc(clientCount > 0 ? clientCount : 1, sizeof *panels->struts);
    for (int i = 0; panels->struts != NULL && i < clientCount; i++) {
        X11Strut strut = {(Window) clients[i], {0, 0, 0, 0, 0, 0x7fffffffL, 0, 0x7fffffffL, 0, 0x7fffffffL, 0, 0x7fffffffL}};
        if (X11FreeAreaRead(display, strut.window, "_NET_WM_STRUT_PARTIAL", XA_CARDINAL, 0, strut.strut, 12) != 12 &&
            X11FreeAreaRead(display, strut.window, "_NET_WM_STRUT", XA_CARDINAL, 0, strut.strut, 4) != 4)
            continue;
        long mark = 0;
        if (X11FreeAreaRead(display, strut.window, X11_FREE_AREA_MENU_BAR_PROPERTY, XA_CARDINAL, 0, &mark, 1) == 1)
            panels->ownMenuBar = true;
        else
            panels->struts[panels->count++] = strut;
    }
    free(clients);

    long desktop = 0, area[4];
    X11FreeAreaRead(display, root, "_NET_CURRENT_DESKTOP", XA_CARDINAL, 0, &desktop, 1);
    if (X11FreeAreaRead(display, root, "_NET_WORKAREA", XA_CARDINAL, desktop * 4, area, 4) == 4) {
        panels->hasWorkArea = true;
        panels->workArea = (X11Area) {area[0], area[1], area[2], area[3]};
    }
}

/* The part of the monitor that the panels leave free. */
static inline X11Area X11PanelsFreeArea(const X11Panels *panels, X11Area monitor) {
    long left = monitor.x, top = monitor.y;
    long right = monitor.x + monitor.width, bottom = monitor.y + monitor.height;

    for (int i = 0; i < panels->count; i++) {
        const long *s = panels->struts[i].strut;
        /* The ends of a strip are inclusive. */
        bool besideLeft = s[4] < monitor.y + monitor.height && s[5] >= monitor.y;
        bool besideRight = s[6] < monitor.y + monitor.height && s[7] >= monitor.y;
        bool underTop = s[8] < monitor.x + monitor.width && s[9] >= monitor.x;
        bool overBottom = s[10] < monitor.x + monitor.width && s[11] >= monitor.x;
        long edge = s[0];
        if (besideLeft && edge > left && edge < monitor.x + monitor.width)
            left = edge;
        edge = panels->rootWidth - s[1];
        if (s[1] > 0 && besideRight && edge < right && edge > monitor.x)
            right = edge;
        edge = s[2];
        if (underTop && edge > top && edge < monitor.y + monitor.height)
            top = edge;
        edge = panels->rootHeight - s[3];
        if (s[3] > 0 && overBottom && edge < bottom && edge > monitor.y)
            bottom = edge;
    }
    /* With no strut of anybody, a window manager's own panels are still in the work area. With only our menu bar,
     * the work area would count that bar, so it is not used. */
    if (panels->count == 0 && !panels->ownMenuBar && panels->hasWorkArea) {
        const X11Area *work = &panels->workArea;
        long l = work->x > left ? work->x : left, t = work->y > top ? work->y : top;
        long r = work->x + work->width < right ? work->x + work->width : right;
        long b = work->y + work->height < bottom ? work->y + work->height : bottom;
        if (r > l && b > t) {
            left = l;
            top = t;
            right = r;
            bottom = b;
        }
    }
    if (right <= left || bottom <= top)
        return monitor;
    return (X11Area) {left, top, right - left, bottom - top};
}

#endif
