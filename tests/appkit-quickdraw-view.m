/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// NSQuickDrawView (32-bit only, as on macOS): the view's QuickDraw port, its
// pixels shown in the view, and QDFlushPortBuffer. Needs a display. Exit code
// 0 is success, otherwise the number of the failed check.
#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <string.h>

#ifdef __LP64__

int main(void) {
    printf("SKIP: NSQuickDrawView is 32-bit only\n");
    return 0;
}

#else

#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

static void pixelAt(NSBitmapImageRep *rep, int x, int y, int *r, int *g, int *b) {
    unsigned char *data = [rep bitmapData];
    NSInteger bytesPerPixel = [rep bitsPerPixel] / 8;
    unsigned char *p = data + y * [rep bytesPerRow] + x * bytesPerPixel;
    *r = p[0];
    *g = p[1];
    *b = p[2];
}

// What the window system reports, without -setFrame:display:.
@interface NSWindow (QuickDrawViewTest)
- (void) platformWindow: (void *) window frameChanged: (NSRect) frame didSize: (BOOL) didSize;
@end

// SDL 1.2's address of the view's first pixel (SDL_QuartzVideo.m): the port's base
// address taken as the window's, plus the view's offset in it.
static int checkSDL(NSWindow *window, NSView *view) {
    void *port = [(NSQuickDrawView *) view qdPort];
    CHECK(14, port != NULL && [(NSQuickDrawView *) view qdPort] == port);
    int width = [view frame].size.width, height = [view frame].size.height;
    int top = [window frame].size.height - [view frame].size.height - [view frame].origin.y;
    int left = [view frame].origin.x;

    Rect bounds, pixels;
    GetPortBounds(port, &bounds);
    PixMapHandle pixMap = GetPortPixMap(port);
    GetPixBounds(pixMap, &pixels);
    CHECK(15, bounds.top == 0 && bounds.left == 0 && bounds.bottom == height && bounds.right == width);
    CHECK(16, pixels.top == -top && pixels.left == -left);
    CHECK(17, pixels.bottom - pixels.top >= top + height && pixels.right - pixels.left >= left + width);
    // QUIRK (see -qdPort): the bounds of the pixel map are the window frame, as observed on Mac OS X 10.14.4.
    CHECK(28, pixels.bottom - pixels.top == (int) [window frame].size.height
              && pixels.right - pixels.left == (int) [window frame].size.width);

    long rowBytes = GetPixRowBytes(pixMap);
    unsigned char *first = (unsigned char *) GetPixBaseAddr(pixMap) + top * rowBytes + left * 4;
    CHECK(18, LockPortBits(port) == noErr);
    for (int y = 0; y < height; y++)
        for (int x = 0; x < width; x++)
            memcpy(first + y * rowBytes + x * 4, "\0\377\0\0", 4);

    // QuickDraw's local (0,0) is the same pixel.
    GrafPtr saved;
    GetPort(&saved);
    SetPort(port);
    RGBColor green = {0, 0xFFFF, 0};
    RGBForeColor(&green);
    Rect corner = {0, 0, 2, 2};
    PaintRect(&corner);
    SetPort(saved);
    CHECK(19, first[1] == 0 && first[2] == 255);
    CHECK(20, UnlockPortBits(port) == noErr);
    QDFlushPortBuffer(port, NULL);

    NSRect rect = [view bounds];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: rect];
    [view cacheDisplayInRect: rect toBitmapImageRep: rep];
    int r, g, b;
    pixelAt(rep, 0, 0, &r, &g, &b);
    CHECK(21, g > 200 && r < 40 && b < 40);
    pixelAt(rep, width - 1, height - 1, &r, &g, &b);
    CHECK(22, r > 200 && g < 40 && b < 40);
    return 0;
}

int main(void) {
    @autoreleasepool {
        NSApplicationLoad();
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 40, 30)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *view = [[NSQuickDrawView alloc] initWithFrame: NSMakeRect(0, 0, 40, 30)];
        [window setContentView: view];
        [window orderFront: nil];
        for (int i = 0; i < 3; i++)
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        [view display];

        CHECK(1, [view isFlipped]);
        void *port = [(NSQuickDrawView *) view qdPort];
        CHECK(2, port != NULL);
        CHECK(3, [(NSQuickDrawView *) view qdPort] == port);

        // The port is as large as the view, with the origin at the top left.
        Rect bounds;
        GetPortBounds(port, &bounds);
        CHECK(4, bounds.top == 0 && bounds.left == 0 && bounds.bottom == 30 && bounds.right == 40);
        PixMapHandle pixMap = GetPortPixMap(port);
        CHECK(5, pixMap != NULL && GetPixDepth(pixMap) == 32);

        // Paint the top-left quarter red (ARGB, alpha byte ignored) and flush.
        CHECK(6, LockPortBits(port) == noErr);
        unsigned char *base = (unsigned char *) GetPixBaseAddr(pixMap);
        long rowBytes = GetPixRowBytes(pixMap);
        CHECK(7, base != NULL && rowBytes >= 40 * 4);
        memset(base, 0, rowBytes * 30);
        for (int y = 0; y < 15; y++) {
            for (int x = 0; x < 20; x++) {
                unsigned char *p = base + y * rowBytes + x * 4;
                p[0] = 0;
                p[1] = 255;
                p[2] = 0;
                p[3] = 0;
            }
        }
        CHECK(8, UnlockPortBits(port) == noErr);
        QDFlushPortBuffer(port, NULL);

        NSRect rect = [view bounds];
        NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: rect];
        [view cacheDisplayInRect: rect toBitmapImageRep: rep];
        int r, g, b;
        pixelAt(rep, 5, 5, &r, &g, &b);
        CHECK(9, r > 200 && g < 40 && b < 40);
        pixelAt(rep, 30, 20, &r, &g, &b);
        CHECK(10, !(r > 200 && g < 40 && b < 40));
        pixelAt(rep, 30, 5, &r, &g, &b);
        CHECK(11, !(r > 200 && g < 40 && b < 40));
        pixelAt(rep, 5, 20, &r, &g, &b);
        CHECK(12, !(r > 200 && g < 40 && b < 40));

        // A flush of part of the port keeps the rest of the pixels.
        RgnHandle part = NewRgn();
        SetRectRgn(part, 0, 0, 10, 10);
        QDFlushPortBuffer(port, part);
        DisposeRgn(part);
        rep = [view bitmapImageRepForCachingDisplayInRect: rect];
        [view cacheDisplayInRect: rect toBitmapImageRep: rep];
        pixelAt(rep, 15, 12, &r, &g, &b);
        CHECK(13, r > 200 && g < 40 && b < 40);

        [window orderOut: nil];
        [window release];
        [view release];

        // A titled window with a menu strip, the view off its corner, then resized.
        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
        [menu addItemWithTitle: @"Test" action: NULL keyEquivalent: @""];
        [NSApp setMainMenu: menu];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 80, 60)
                                             styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        view = [[NSQuickDrawView alloc] initWithFrame: NSMakeRect(10, 5, 40, 30)];
        [view setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [[window contentView] addSubview: view];
        [window orderFront: nil];
        int failed = checkSDL(window, view);
        if (failed)
            return failed;
        // A program keeps the port, the base address and the row size across changes.
        void *held = [(NSQuickDrawView *) view qdPort];
        PixMapHandle heldMap = GetPortPixMap(held);
        unsigned char *heldBase = (unsigned char *) GetPixBaseAddr(heldMap);
        long heldRowBytes = GetPixRowBytes(heldMap);
        for (int i = 0; i < 2; i++) {
            [window setContentSize: i == 0 ? NSMakeSize(200, 150) : NSMakeSize(70, 50)];
            if ((failed = checkSDL(window, view)))
                return failed;
            CHECK(23, [(NSQuickDrawView *) view qdPort] == held && GetPortPixMap(held) == heldMap);
            CHECK(24, (unsigned char *) GetPixBaseAddr(heldMap) == heldBase && GetPixRowBytes(heldMap) == heldRowBytes);
        }

        // A resize by the window system, which sends no -setFrame:display:, then a menu strip change.
        NSRect frame = [window frame];
        frame.size.width += 30;
        frame.size.height += 20;
        [window platformWindow: nil frameChanged: frame didSize: YES];
        if ((failed = checkSDL(window, view)))
            return failed;
        heldBase[0] = 123;
        [NSApp setMainMenu: [[[NSMenu alloc] initWithTitle: @""] autorelease]];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        CHECK(25, [(NSQuickDrawView *) view qdPort] == held && heldBase[0] == 123);
        if ((failed = checkSDL(window, view)))
            return failed;

        // The program's SetOrigin stays across a resize, and its PortSize until the next one.
        GrafPtr saved;
        GetPort(&saved);
        SetPort(held);
        SetOrigin(5, 7);
        [window setContentSize: NSMakeSize(100, 80)];
        GetPortBounds([(NSQuickDrawView *) view qdPort], &bounds);
        CHECK(26, bounds.left == 5 && bounds.top == 7 && bounds.right - bounds.left == [view frame].size.width);
        PortSize(20, 10);
        SetPort(saved);
        GetPortBounds([(NSQuickDrawView *) view qdPort], &bounds);
        CHECK(27, bounds.right - bounds.left == 20 && bounds.bottom - bounds.top == 10);

        [window orderOut: nil];
        [window release];
        [view release];
    }
    printf("PASS\n");
    return 0;
}

#endif
