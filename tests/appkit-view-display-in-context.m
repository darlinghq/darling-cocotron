// Copyright (C) 2027 Lubos Dolezel
// CFLAGS: -framework Cocoa
// -[NSView displayRectIgnoringOpacity:inContext:] draws the view and its subviews into the given context.
//
// Observed on macOS 10.14.4 (black-box):
//  - the view's coordinates are the context's: neither the frame nor the rect's origin moves the drawing;
//  - if the view and the context differ in flippedness, the drawing is mirrored within the view's bounds;
//  - the rect is cut to the bounds and passed to drawRect:; a subview gets its part of it;
//  - hidden subviews are not drawn, a hidden receiver is;
//  - the current context is the one from before afterwards.
// macOS 26.7.3 differs only in not cutting the rects to the bounds. This test passes unchanged on both.
#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <string.h>

enum { W = 100, H = 100 };
static int failures;

static void expect(const char *label, BOOL ok)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

@interface FillView : NSView {
@public
    BOOL flipped;
    int channel, draws;
    NSRect passed, being;
    BOOL contextFlipped, focused, needs;
}
@end

@implementation FillView
- (BOOL) isFlipped { return flipped; }
- (void) drawRect: (NSRect) rect
{
    const NSRect *rects;
    NSInteger count;
    [self getRectsBeingDrawn: &rects count: &count];
    draws++;
    passed = rect;
    being = count == 1 ? rects[0] : NSZeroRect;
    needs = [self needsToDrawRect: rect];
    contextFlipped = [[NSGraphicsContext currentContext] isFlipped];
    focused = [NSView focusView] == self;
    [[NSColor colorWithDeviceRed: channel == 0 green: channel == 1 blue: channel == 2 alpha: 1] set];
    // a mark in the corner at the view's origin
    NSRectFill(NSMakeRect(0, 0, 6, 4));
}
@end

static FillView *make(NSRect frame, BOOL flipped, int channel)
{
    FillView *view = [[FillView alloc] initWithFrame: frame];
    view->flipped = flipped;
    view->channel = channel;
    return view;
}

static unsigned char data[W * H * 4];

// The pixels of one color as a rectangle with the origin in the lower left corner
static NSRect box(int channel)
{
    int x0 = W, y0 = H, x1 = -1, y1 = -1;
    for (int row = 0; row < H; row++) {
        for (int x = 0; x < W; x++) {
            unsigned char *p = data + (row * W + x) * 4;
            if (p[channel] > 200 && p[(channel + 1) % 3] < 100 && p[(channel + 2) % 3] < 100 && p[3] > 200) {
                int y = H - 1 - row;
                x0 = MIN(x0, x);
                x1 = MAX(x1, x);
                y0 = MIN(y0, y);
                y1 = MAX(y1, y);
            }
        }
    }
    return x1 < 0 ? NSZeroRect : NSMakeRect(x0, y0, x1 - x0 + 1, y1 - y0 + 1);
}

static void display(NSView *view, NSRect rect, BOOL flippedContext, CGFloat tx, CGFloat ty)
{
    memset(data, 0, sizeof data);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef port = CGBitmapContextCreate(data, W, H, 8, W * 4, space, kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(port, tx, ty);
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithGraphicsPort: port flipped: flippedContext];
    NSGraphicsContext *before = [NSGraphicsContext currentContext];

    [view displayRectIgnoringOpacity: rect inContext: context];

    expect("the current context is restored", [NSGraphicsContext currentContext] == before);
    CGAffineTransform after = CGContextGetCTM(port);
    // macOS leaves the mirroring in the context when the two differ in flippedness, which is not asserted
    if ([view isFlipped] == flippedContext)
        expect("the transform is kept", after.tx == tx && after.ty == ty && after.d == 1);
    CGContextRelease(port);
    CGColorSpaceRelease(space);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (int flipped = 0; flipped < 2; flipped++) {
            printf("view flipped: %d\n", flipped);
            FillView *view = make(NSMakeRect(7, 9, 40, 30), flipped, 0);
            FillView *child = make(NSMakeRect(12, 8, 20, 10), NO, 1);
            FillView *hidden = make(NSMakeRect(20, 20, 10, 8), NO, 2);
            [hidden setHidden: YES];
            [view addSubview: child];
            [view addSubview: hidden];
            // where the frame of the subview is in the view's coordinates, seen from below
            CGFloat childY = flipped ? 30 - 18 : 8;
            CGFloat markY = flipped ? 26 : 0;

            display(view, [view bounds], NO, 0, 0);
            expect("the view is drawn at its origin", NSEqualRects(box(0), NSMakeRect(0, markY, 6, 4)));
            expect("the subview is drawn at its place", NSEqualRects(box(1), NSMakeRect(12, childY, 6, 4)));
            expect("a hidden subview is not drawn", hidden->draws == 0);
            expect("drawRect: gets the rect", NSEqualRects(view->passed, [view bounds]));
            expect("so do the rects being drawn", NSEqualRects(view->being, [view bounds]) && view->needs);
            expect("the context has the view's flippedness", view->contextFlipped == flipped);
            expect("the view has the focus", view->focused);

            display(view, NSMakeRect(10, 5, 20, 20), NO, 30, 40);
            expect("the rect does not move the drawing, the context's transform does",
                   NSEqualRects(box(1), NSMakeRect(42, 40 + childY, 6, 4)));
            expect("part of the view: its rect", NSEqualRects(view->passed, NSMakeRect(10, 5, 20, 20)));
            expect("part of the view: the subview's rect",
                   NSEqualRects(NSIntersectionRect(child->passed, [child bounds]), NSMakeRect(0, 0, 18, 10)));

            display(view, NSMakeRect(-10, -10, 80, 60), NO, 20, 20);
            // macOS 26.7.3 passes the rect as given
            expect("a rect beyond the bounds", NSContainsRect(view->passed, [view bounds]));

            display(view, [view bounds], YES, 0, 0);
            expect("into a flipped context: the view", NSEqualRects(box(0), NSMakeRect(0, 26 - markY, 6, 4)));
            expect("into a flipped context: the subview",
                   NSEqualRects(box(1), NSMakeRect(12, flipped ? 14 : 18, 6, 4)));

            view->draws = 0;
            display(view, NSZeroRect, NO, 0, 0);
            expect("an empty rect draws nothing", view->draws == 0);

            [view setHidden: YES];
            display(view, [view bounds], NO, 0, 0);
            expect("a hidden receiver is drawn", view->draws == 1);
        }
    }
    return failures != 0;
}
