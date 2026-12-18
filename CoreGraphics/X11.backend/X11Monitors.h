/* Monitor list and primary-monitor selection for the X11 backend.
 *
 * macOS lists the main display first ([NSScreen screens][0], CGMainDisplayID) and puts the global coordinate
 * origin at it; the other displays sit at offsets from it, possibly negative. X11 numbers outputs in server
 * order and positions CRTCs relative to the top-left of the root window. This header reads the RandR outputs and
 * decides which one plays the main display: the RandR primary if it is active, otherwise the first active
 * output.
 *
 * Only Xlib and RandR, so tests/x11-monitors.c can drive it against Xvfb. */
#ifndef X11_MONITORS_H
#define X11_MONITORS_H

#include <X11/Xlib.h>
#include "X11Xrandr.h"
#include <math.h>
#include <stdbool.h>
#include <stdlib.h>

typedef struct {
    RROutput output;
    bool active;  /* the output has a CRTC with a mode */
    int x, y;     /* root coordinates, device pixels; 0 when inactive */
    unsigned int width, height;
} X11Monitor;

/* Index of the monitor that is the main display, or -1 when none is active. primaryOutput is what
 * XRRGetOutputPrimary reported (None when the desktop has not chosen one). */
static inline int X11MonitorsPickPrimary(const X11Monitor *monitors, int count, RROutput primaryOutput) {
    int first = -1;
    for (int i = 0; i < count; i++) {
        if (!monitors[i].active)
            continue;
        if (primaryOutput != None && monitors[i].output == primaryOutput)
            return i;
        if (first < 0)
            first = i;
    }
    return first;
}

/* Fills order with indexes into monitors: the primary first, then the other active monitors in server order, then
 * the inactive outputs. order has room for count entries. */
static inline void X11MonitorsOrder(const X11Monitor *monitors, int count, int primary, int *order) {
    int next = 0;
    if (primary >= 0 && primary < count)
        order[next++] = primary;
    for (int i = 0; i < count; i++)
        if (i != primary && monitors[i].active)
            order[next++] = i;
    for (int i = 0; i < count; i++)
        if (i != primary && !monitors[i].active)
            order[next++] = i;
}

/* Reads the outputs in server order into a malloc'ed array of *count entries (free it), and sets *primary to
 * X11MonitorsPickPrimary's choice. Returns NULL when the server has no RandR or the query failed; *count is 0.
 * *resourcesOut (when given) receives the screen resources the outputs were read from, to be freed with
 * XRRFreeScreenResources: a caller that looks at the outputs further (their modes, their properties) uses these
 * and not a second query, because the output IDs of a later snapshot can differ (an output that went away or came
 * back since), and a request with an ID that is no longer there is a BadRROutput error. */
static inline X11Monitor *X11MonitorsCopyWithResources(Display *display, int *count, int *primary, XRRScreenResources **resourcesOut) {
    *count = 0;
    *primary = -1;
    if (resourcesOut)
        *resourcesOut = NULL;
    int eventBase, errorBase;
    if (!XRRQueryExtension(display, &eventBase, &errorBase))
        return NULL;
    Window root = DefaultRootWindow(display);
    /* The configuration the server already knows. XRRGetScreenResources would make the server poll every
     * output first, which is slow, and on some drivers the poll itself reports output changes, so a client
     * that re-reads the layout on those events would never stop polling. The server polls on hotplug by
     * itself and then sends the RandR events that make callers read this again. */
    XRRScreenResources *resources = XRRGetScreenResourcesCurrent(display, root);
    if (resources == NULL)
        return NULL;
    X11Monitor *monitors = calloc(resources->noutput > 0 ? (size_t) resources->noutput : 1, sizeof *monitors);
    if (monitors == NULL) {
        XRRFreeScreenResources(resources);
        return NULL;
    }
    for (int i = 0; i < resources->noutput; i++) {
        monitors[i].output = resources->outputs[i];
        XRROutputInfo *output = XRRGetOutputInfo(display, resources, resources->outputs[i]);
        if (output == NULL)
            continue;
        if (output->crtc != None) {
            XRRCrtcInfo *crtc = XRRGetCrtcInfo(display, resources, output->crtc);
            if (crtc != NULL) {
                if (crtc->mode != None && crtc->width > 0 && crtc->height > 0) {
                    monitors[i].active = true;
                    monitors[i].x = crtc->x;
                    monitors[i].y = crtc->y;
                    monitors[i].width = crtc->width;
                    monitors[i].height = crtc->height;
                }
                XRRFreeCrtcInfo(crtc);
            }
        }
        XRRFreeOutputInfo(output);
    }
    *count = resources->noutput;
    if (resourcesOut)
        *resourcesOut = resources;
    else
        XRRFreeScreenResources(resources);
    *primary = X11MonitorsPickPrimary(monitors, *count, XRRGetOutputPrimary(display, root));
    return monitors;
}

/* The same without the resources. */
static inline X11Monitor *X11MonitorsCopy(Display *display, int *count, int *primary) {
    return X11MonitorsCopyWithResources(display, count, primary, NULL);
}

/* Rectangles in one unit (device pixels or logical points, as long as the caller is consistent). */
typedef struct {
    double x, y, width, height;
} X11Frame;

/* Converts a frame in Cocoa's global space (origin at the bottom-left corner of the main monitor, y up) to a
 * rectangle in root coordinates (origin at the top-left of the root window, y down). primaryRoot is the main
 * monitor's rectangle in root coordinates. With the main monitor covering the whole root this is the plain
 * flip against the root's height. */
static inline X11Frame X11FrameToRoot(X11Frame primaryRoot, X11Frame frame) {
    X11Frame root = {frame.x + primaryRoot.x, (primaryRoot.y + primaryRoot.height) - frame.y - frame.height,
                     frame.width, frame.height};
    return root;
}

/* The inverse of X11FrameToRoot. */
static inline X11Frame X11FrameFromRoot(X11Frame primaryRoot, X11Frame root) {
    X11Frame frame = {root.x - primaryRoot.x, (primaryRoot.y + primaryRoot.height) - root.y - root.height,
                      root.width, root.height};
    return frame;
}

/* The global coordinate conventions, all with the main monitor as the origin (as on macOS):
 *   - Cocoa (AppKit): origin at the main monitor's bottom-left corner, y up. NSScreen frames, window frames and
 *     +[NSEvent mouseLocation].
 *   - CoreGraphics: origin at the main monitor's top-left corner, y down. CGDisplayBounds, CGEventGetLocation,
 *     CGWarpMouseCursorPosition.
 *   - Root: origin at the top-left of the X root window, y down. Everything Xlib reports.
 * primaryRoot is the main monitor's rectangle in root coordinates, in the same unit as the points converted. */
typedef struct {
    double x, y;
} X11Point;

/* Root point to Cocoa point. */
static inline X11Point X11PointFromRoot(X11Frame primaryRoot, X11Point root) {
    X11Point point = {root.x - primaryRoot.x, (primaryRoot.y + primaryRoot.height) - root.y};
    return point;
}

/* Cocoa point to root point. */
static inline X11Point X11PointToRoot(X11Frame primaryRoot, X11Point point) {
    X11Point root = {point.x + primaryRoot.x, (primaryRoot.y + primaryRoot.height) - point.y};
    return root;
}

/* Root point to CoreGraphics point. */
static inline X11Point X11CGPointFromRoot(X11Frame primaryRoot, X11Point root) {
    X11Point point = {root.x - primaryRoot.x, root.y - primaryRoot.y};
    return point;
}

/* CoreGraphics point to root point. */
static inline X11Point X11CGPointToRoot(X11Frame primaryRoot, X11Point point) {
    X11Point root = {point.x + primaryRoot.x, point.y + primaryRoot.y};
    return root;
}

/* The backing scale factor (device pixels per point) for the X11 backends. X11 has no scale protocol, so the value
 * is taken from the user's setting, `preferred` (a positive number; pass 0 when none is set), else from the GDK_SCALE
 * environment variable that desktop sessions export for the same purpose, else it is 1. The panel's physical size is
 * not used: a 4K panel reports about 140 DPI and a 13" 1x panel about 190, so DPI says nothing about whether the
 * display is scaled. An unparsable, non-finite or sub-1 value is ignored rather than trusted. Fractional scales are
 * honoured; window geometry is integral, so points are rounded to whole device pixels where X is called. *source
 * is set to "preference" or "GDK_SCALE" for the value used, or NULL for the default. */
static inline double X11ScaleChoose(double preferred, const char **source) {
    *source = NULL;
    if (isfinite(preferred) && preferred >= 1) {
        *source = "preference";
        return preferred;
    }
    const char *value = getenv("GDK_SCALE");
    if (value != NULL) {
        char *end = NULL;
        double parsed = strtod(value, &end);
        if (end != value && *end == '\0' && isfinite(parsed) && parsed >= 1) {
            *source = "GDK_SCALE";
            return parsed;
        }
    }
    return 1;
}

/* A display's CGDirectDisplayID is tied to the RandR output it drives (output index + 1), not to its place in the
 * listing: the mode functions address the output by that index, and the listing starts with the main monitor. */
static inline unsigned int X11MonitorDisplayID(int outputIndex) {
    return (unsigned int) outputIndex + 1;
}

#endif
