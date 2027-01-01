// Copyright (C) 2026 Darling contributors
//
// A layer-backed view draws into a bitmap of its size. For an empty size, one that is too large, infinity and NaN there is no
// bitmap. Displaying the view and locking its focus must not crash then, every -lockFocus still has its -unlockFocus, and
// the views around it are drawn as before. The layer does not keep the earlier picture of the view: a CALayer that is
// displayed at such a size has no contents afterwards (observed on macOS 26.7.3; not checked there for a view).
// All sizes here fail because they are empty, or far too large to reserve, so the test needs no memory.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *size, const char *what) {
    printf("%s: %s: %s\n", ok ? "ok" : "FAIL", size, what);
    failures += !ok;
}

@interface FilledView : NSView {
@public
    NSColor *color;
    int draws;
}
@end

@implementation FilledView
- (void) drawRect: (NSRect) rect {
    draws++;
    [color set];
    NSRectFill(rect);
}
@end

static FilledView *filledView(NSView *superview, NSRect frame, NSColor *color) {
    FilledView *view = [[[FilledView alloc] initWithFrame: frame] autorelease];
    view->color = color; // the constant colors live on
    [view setWantsLayer: YES];
    [superview addSubview: view];
    return view;
}

// The color of the middle of one half of the picture that the view's layer has: r, g, b, or - for none and ? for another.
static char colorOf(NSView *view, BOOL right) {
    id contents = [[view layer] contents];
    if (contents == nil)
        return '-';
    NSBitmapImageRep *image = [[[NSBitmapImageRep alloc] initWithCGImage: (CGImageRef) contents] autorelease];
    NSInteger wide = [image pixelsWide];
    NSColor *color = [[image colorAtX: right ? wide * 3 / 4 : wide / 4 y: [image pixelsHigh] / 2]
            colorUsingColorSpaceName: NSDeviceRGBColorSpace];
    BOOL r = [color redComponent] > 0.5, g = [color greenComponent] > 0.5, b = [color blueComponent] > 0.5;
    return [color alphaComponent] < 0.5 ? '-' : r && !g && !b ? 'r' : g && !r && !b ? 'g' : b && !r && !g ? 'b' : '?';
}

static void checkSize(NSView *content, const char *name, NSSize size, BOOL showsSubview) {
    FilledView *view = filledView(content, NSMakeRect(10, 10, 40, 40), [NSColor redColor]);
    FilledView *subview = filledView(view, NSMakeRect(4, 4, 20, 20), [NSColor greenColor]);
    FilledView *sibling = filledView(content, NSMakeRect(100, 100, 40, 40), [NSColor blueColor]);

    [content display];
    expect(colorOf(view, NO) == 'r' && colorOf(subview, NO) == 'g' && colorOf(sibling, NO) == 'b', name, "drawn at a usual size");

    [view setFrameSize: size];
    view->draws = subview->draws = sibling->draws = 0;
    [content display];
    expect(view->draws == 0, name, "nothing asks the view to draw");
    expect(sibling->draws > 0 && colorOf(sibling, NO) == 'b', name, "the view next to it is drawn");
    if (showsSubview)
        expect(subview->draws > 0 && colorOf(subview, NO) == 'g', name, "its subview is drawn");

    // The program draws into it by itself, while it draws into another view.
    [sibling lockFocus];
    NSGraphicsContext *context = [NSGraphicsContext currentContext];
    NSRectClip(NSMakeRect(0, 0, 20, 40));
    [view lockFocus];
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(NSMakeRect(0, 0, 5, 5));
    [[NSColor greenColor] set];
    NSRectFill([view bounds]);
    [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(0, 0, 10, 10)] stroke];
    [@"text" drawAtPoint: NSZeroPoint withAttributes: nil];
    [NSGraphicsContext restoreGraphicsState];
    expect([NSView focusView] == view, name, "the view has the focus");
    [view unlockFocus];
    expect([NSGraphicsContext currentContext] == context && [NSView focusView] == sibling, name, "the focus goes back");
    [[NSColor redColor] set];
    NSRectFill(NSMakeRect(0, 0, 40, 40));
    [sibling unlockFocus];
    expect(colorOf(sibling, NO) == 'r' && colorOf(sibling, YES) == 'b', name, "the other view has its clip again");
    expect([[view layer] contents] == nil, name, "the layer has no picture");

    if (isfinite(size.width)) { // the bounds do not come back from infinity or NaN here, also without a layer
        [view setFrameSize: NSMakeSize(40, 40)];
        [content display];
        expect(colorOf(view, NO) == 'r', name, "drawn again at a usual size");
    }
    [view removeFromSuperview];
    [sibling removeFromSuperview];
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 200)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *content = [window contentView];
        [content setWantsLayer: YES];
        [window orderFront: nil];

        NSGraphicsContext *before = [NSGraphicsContext currentContext];
        checkSize(content, "0x0", NSMakeSize(0, 0), NO);
        checkSize(content, "0x34", NSMakeSize(0, 34), NO);
        checkSize(content, "34x0", NSMakeSize(34, 0), NO);
        checkSize(content, "4.95e16x34", NSMakeSize(4.95e16, 34), YES);
        checkSize(content, "4.95e16x4.95e16", NSMakeSize(4.95e16, 4.95e16), YES);
        checkSize(content, "infinite", NSMakeSize(INFINITY, 34), NO);
        checkSize(content, "NaN", NSMakeSize(NAN, 34), NO);
        expect([NSGraphicsContext currentContext] == before, "all", "no context is left over");

        printf(failures ? "FAILED\n" : "ALL PASSED\n");
        return failures != 0;
    }
}
