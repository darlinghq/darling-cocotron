/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * What a view that is not opaque draws shows once, however often and wherever it is drawn: -[NSView setNeedsDisplay:]
 * and -display start at the nearest opaque ancestor (https://developer.apple.com/documentation/appkit/nsview/opaqueancestor),
 * a pass for some areas of the parent draws no other part of the view, and a view that gets a layer
 * (https://developer.apple.com/documentation/appkit/nsview/wantslayer) after it was drawn does not stay in the window's
 * backing store under that layer.
 *
 * A view fills itself with black at 20/255 over a parent of (236,236,236): (217,217,217) once, (200,200,200) twice.
 * It is drawn, redrawn, drawn in passes for two separate areas of the parent, given a layer of its own, redrawn in it,
 * has the layer taken away, and gets one because a sibling below it has one, also when only a part of the parent is
 * redrawn then. After each step the window is read with CGWindowListCreateImage; -drawRect: of the parent records
 * whether it repaints what is behind the view.
 *
 * Where the window server gives no image of a window (Wayland), the pixels are read with PIXEL_GRAB, a host command that
 * takes the window title and "label x y" and prints "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * Without it those checks are skipped, with a SKIP line, and the ones on the parent's drawing remain.
 *
 * Needs a display. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define TITLE "translucent-view-drawn-once"

static int failures;
static NSRect repainted; // the union of what the parent drew since the last step

@interface Backdrop : NSView
@end
@implementation Backdrop
- (BOOL) isOpaque {
    return YES;
}
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithDeviceWhite: 236 / 255.0 alpha: 1] setFill];
    NSRectFill(rect);
    repainted = NSUnionRect(repainted, rect);
}
@end

@interface Translucent : NSView
@end
@implementation Translucent
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithDeviceWhite: 0 alpha: 20 / 255.0] setFill];
    NSRectFillUsingOperation([self bounds], NSCompositeSourceOver);
}
@end

static void check(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static void settle(NSWindow *window) {
    [window displayIfNeeded];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

// The gray at a point of the window, from the lower left corner; -1 when the window cannot be read.
static int pixel(NSWindow *window, CGFloat x, CGFloat y) {
    CGImageRef image = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow, (CGWindowID) [window windowNumber],
                                               kCGWindowImageBoundsIgnoreFraming);
    if (image == NULL) {
        const char *grab = getenv("PIXEL_GRAB");
        char command[1024], line[256];
        unsigned value = 0;
        int gray = -1;

        if (grab == NULL)
            return -1;
        snprintf(command, sizeof command, "%s %s p %d %d", grab, TITLE, (int) x, (int) (NSHeight([window frame]) - y));
        FILE *pipe = popen(command, "r");
        while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL)
            if (sscanf(line, "pixel p %x", &value) == 1)
                gray = (int) (value >> 16);
        if (pipe != NULL)
            pclose(pipe);
        return gray;
    }
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage: image] autorelease];
    CGFloat scale = [rep pixelsWide] / NSWidth([window frame]);
    CGFloat red = [[[rep colorAtX: (NSInteger) (x * scale) y: (NSInteger) ((NSHeight([window frame]) - y) * scale)]
            colorUsingColorSpaceName: NSDeviceRGBColorSpace] redComponent];
    CGImageRelease(image);
    return (int) lround(red * 255);
}

static void checkOnce(NSWindow *window, NSView *view, const char *step) {
    NSRect frame = [view convertRect: [view bounds] toView: nil];
    int inside = pixel(window, NSMidX(frame) + 7, NSMidY(frame) + 7), outside = pixel(window, NSMinX(frame) - 5, NSMidY(frame));
    char what[200];

    if (inside < 0 && getenv("PIXEL_GRAB") == NULL) {
        printf("SKIP %s: no pixels of the window\n", step);
        return;
    }
    snprintf(what, sizeof what, "%s: the view shows once (%d on %d)", step, inside, outside);
    check(abs(inside - 217) <= 3 && abs(outside - 236) <= 3, what);
}

static void checkRepainted(NSView *view, const char *step) {
    char what[200];

    snprintf(what, sizeof what, "%s: the parent repaints what is behind the view", step);
    check(NSContainsRect(repainted, [view frame]), what);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 120)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        Backdrop *backdrop = [[[Backdrop alloc] initWithFrame: NSMakeRect(0, 0, 300, 120)] autorelease];
        Translucent *view = [[[Translucent alloc] initWithFrame: NSMakeRect(20, 30, 60, 60)] autorelease];
        Translucent *second = [[[Translucent alloc] initWithFrame: NSMakeRect(180, 30, 60, 60)] autorelease];

        [window setTitle: @TITLE];
        [[window contentView] addSubview: backdrop];
        [backdrop addSubview: view];
        [window orderFront: nil];
        settle(window);
        checkOnce(window, view, "drawn");

        [view setNeedsDisplay: YES];
        settle(window);
        [view display];
        settle(window);
        checkOnce(window, view, "drawn again");

        // Two areas of the parent, drawn in one pass. What the view has between them is not repainted behind it.
        [backdrop setNeedsDisplayInRect: NSMakeRect(0, 0, 50, 120)];
        [backdrop setNeedsDisplayInRect: NSMakeRect(100, 0, 200, 120)];
        settle(window);
        checkOnce(window, view, "one of two areas reaches into the view");
        [backdrop setNeedsDisplayInRect: NSMakeRect(0, 0, 14, 120)];
        [backdrop setNeedsDisplayInRect: NSMakeRect(82, 0, 218, 120)];
        settle(window);
        checkOnce(window, view, "the view is between two areas");
        [backdrop setNeedsDisplayInRect: NSMakeRect(0, 0, 14, 120)];
        [backdrop setNeedsDisplayInRect: NSMakeRect(82, 0, 218, 120)];
        repainted = NSZeroRect;
        [view display];
        checkRepainted(view, "displayed while two other areas wait");
        settle(window);
        checkOnce(window, view, "displayed while two other areas wait");

        repainted = NSZeroRect;
        [view setWantsLayer: YES];
        settle(window);
        checkRepainted(view, "layer turned on");
        checkOnce(window, view, "layer turned on");

        [view setNeedsDisplay: YES];
        settle(window);
        checkOnce(window, view, "drawn again in its layer");

        repainted = NSZeroRect;
        [view setWantsLayer: NO];
        settle(window);
        checkRepainted(view, "layer turned off");
        check([view layer] == nil, "layer turned off: the view has none");
        checkOnce(window, view, "layer turned off");

        // a layer of the application's own shows its contents only: there are none
        repainted = NSZeroRect;
        [view setLayer: [CALayer layer]];
        settle(window);
        checkRepainted(view, "own layer set");
        repainted = NSZeroRect;
        [view setLayer: nil];
        settle(window);
        checkRepainted(view, "own layer removed");
        checkOnce(window, view, "own layer removed");

        // a view gets a layer because it lies over a sibling that has one
        [backdrop addSubview: second];
        settle(window);
        checkOnce(window, second, "second view drawn");
        NSView *layered = [[[NSView alloc] initWithFrame: NSMakeRect(230, 80, 40, 30)] autorelease];
        [layered setWantsLayer: YES];
        repainted = NSZeroRect;
        [backdrop addSubview: layered positioned: NSWindowBelow relativeTo: second];
        [backdrop setNeedsDisplayInRect: NSMakeRect(230, 80, 4, 4)];
        settle(window);
        check([second layer] != nil, "a view over a sibling with a layer has a layer");
        checkRepainted(second, "layer because of a sibling");
        checkOnce(window, second, "layer because of a sibling");

        [window orderOut: nil];
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
