/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// CGSOrderWindow() with a sibling (X11): a window is put directly above or below another one of the process, whether or not a
// window manager runs (with one, the two windows live in frames of their own and are not siblings, so the request is
// the ICCCM one), and a window that is not on the screen yet is shown first and put in its place. Needs an X server (the program
// prints SKIP on any other window system) and is for 64-bit processes, which use the process's own connection to read the
// stacking order of the root window's children.
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CGSServerSPI.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#ifdef __LP64__
extern int _CGSNativeConnectionKind(void); // 1: X11, 2: Wayland (CGSNativeConnection.h, which is Objective-C)
extern int XQueryTree(void *display, unsigned long w, unsigned long *root, unsigned long *parent, unsigned long **children,
                      unsigned int *count);
extern int XFree(void *data);
extern int XSync(void *display, int discard);
extern unsigned long XDefaultRootWindow(void *display);
#endif

typedef CFTypeRef RegionRef;
extern CGError CGSNewRegionWithRect(const CGRect *rect, RegionRef *newRegion);
extern void CGSRegionRelease(RegionRef region);
extern CGError CGSNewWindow(CGSConnectionID cid, CFIndex flags, float x, float y, const RegionRef region, CGSWindowID *windowID);
extern OSStatus CGSOrderWindow(CGSConnectionID cid, CGSWindowID wid, int place, CGSWindowID relativeTo);
extern void *_CGSNativeWindowForID(CGSConnectionID cid, CGSWindowID wid);
extern void *_CGSNativeDisplay(CGSConnectionID cid);

enum { OrderBelow = -1, OrderOut = 0, OrderAbove = 1, OrderIn = 2 };

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

#ifdef __LP64__
static void *g_display;
static CGSConnectionID g_cid;

// The position of the window in the stacking order of the root's children (0 is the bottom), where the window or its
// frame (the child of the root that has it as a child) is the child; -1 if it is not stacked. One look at the root's children and
// at theirs, so that the answers agree with each other.
static int positions(const CGSWindowID *wids, int count, int *out)
{
    unsigned long root = XDefaultRootWindow(g_display), r, parent, *kids = NULL;
    unsigned int n = 0;
    XSync(g_display, 0);
    if (!XQueryTree(g_display, root, &r, &parent, &kids, &n))
        return 0;
    for (int i = 0; i < count; i++)
        out[i] = -1;
    for (unsigned int k = 0; k < n; k++) {
        unsigned long *inside = NULL, r2, p2;
        unsigned int m = 0;
        XQueryTree(g_display, kids[k], &r2, &p2, &inside, &m);
        for (int i = 0; i < count; i++) {
            unsigned long native = (unsigned long) (uintptr_t) _CGSNativeWindowForID(g_cid, wids[i]);
            int has = kids[k] == native;
            for (unsigned int j = 0; j < m && !has; j++)
                has = inside[j] == native;
            if (has)
                out[i] = (int) k;
        }
        if (inside)
            XFree(inside);
    }
    if (kids)
        XFree(kids);
    return 1;
}

static CGSWindowID g_all[8];
static int g_count;
static int g_pos[8];

static void look(void)
{
    usleep(400000);
    positions(g_all, g_count, g_pos);
}

static int pos(CGSWindowID wid)
{
    for (int i = 0; i < g_count; i++)
        if (g_all[i] == wid)
            return g_pos[i];
    return -1;
}

// True if `above` is stacked over `below` with no window of the process that is on the screen between them
static int directly_above(CGSWindowID above, CGSWindowID below)
{
    int a = pos(above), b = pos(below);
    if (a < 0 || b < 0 || a <= b)
        return 0;
    for (int i = 0; i < g_count; i++)
        if (g_pos[i] > b && g_pos[i] < a)
            return 0;
    return 1;
}

static CGSWindowID make(int x)
{
    CGRect frame = CGRectMake(x, 120, 120, 90);
    RegionRef region = NULL;
    CGSWindowID wid = 0;
    CGSNewRegionWithRect(&frame, &region);
    if (CGSNewWindow(g_cid, 0, 0, 0, region, &wid) != kCGErrorSuccess)
        wid = 0;
    CGSRegionRelease(region);
    return wid;
}
#endif

int main(void)
{
#ifndef __LP64__
    printf("SKIP coregraphics-x11-order-relative (64-bit only)\n");
    return 0;
#else
    g_cid = CGSMainConnectionID();
    g_display = g_cid ? _CGSNativeDisplay(g_cid) : NULL;
    if (!g_display || _CGSNativeConnectionKind() != 1) {
        printf("SKIP coregraphics-x11-order-relative (no X server)\n");
        return 0;
    }
    CGSWindowID a = make(40), b = make(90), c = make(140), d = make(190);
    CHECK(a && b && c && d);
    CHECK(CGSOrderWindow(g_cid, a, OrderIn, 0) == kCGErrorSuccess);
    CHECK(CGSOrderWindow(g_cid, b, OrderIn, 0) == kCGErrorSuccess);
    CHECK(CGSOrderWindow(g_cid, c, OrderIn, 0) == kCGErrorSuccess);
    // the windows that are on the screen
    g_all[0] = a; g_all[1] = b; g_all[2] = c; g_count = 3;
    look();
    CHECK(pos(a) >= 0 && pos(b) >= 0 && pos(c) >= 0);

    // a above c, then a below b, then c below a: directly above or below, among the windows of the process
    CHECK(CGSOrderWindow(g_cid, a, OrderAbove, c) == kCGErrorSuccess);
    look();
    CHECK(directly_above(a, c) && pos(b) < pos(c));
    CHECK(CGSOrderWindow(g_cid, a, OrderBelow, b) == kCGErrorSuccess);
    look();
    CHECK(directly_above(b, a) && pos(b) < pos(c));
    CHECK(CGSOrderWindow(g_cid, c, OrderBelow, a) == kCGErrorSuccess);
    look();
    CHECK(directly_above(a, c) && directly_above(b, a));

    // a window that is not on the screen is shown by ordering it relative to one that is, and put directly below it
    CHECK(CGSOrderWindow(g_cid, d, OrderBelow, a) == kCGErrorSuccess);
    g_all[3] = d; g_count = 4;
    look();
    CHECK(pos(d) >= 0 && directly_above(a, d) && pos(c) < pos(d));

    // relative to a window that is not on the screen there is no place: the window is just shown
    CGSWindowID g = make(340), h = make(390);
    CHECK(g && h && CGSOrderWindow(g_cid, g, OrderBelow, h) == kCGErrorSuccess);
    g_all[4] = g; g_count = 5;
    look();
    CHECK(pos(g) >= 0);

    // a mode that is no place relative to a window is an error
    CHECK(CGSOrderWindow(g_cid, a, OrderOut, b) != kCGErrorSuccess);
    if (failures) {
        printf("FAILED %d checks\n", failures);
        return 1;
    }
    printf("PASSED (CGSOrderWindow relative to another window, X11)\n");
    return 0;
#endif
}
