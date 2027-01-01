// CFLAGS: -framework Foundation -framework AppKit
//
// The scrollers a scroll view makes are vertical and horizontal whatever size
// the scroll view has when it makes them: a scroll view made with a zero frame
// is laid out later, and the orientation of an NSScroller is fixed by the shape
// of its first frame.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSScroller (Orientation)
- (BOOL) isVertical;
@end

static int failures;

static void expect(const char *scene, const char *what, BOOL ok) {
    if (!ok) {
        fprintf(stderr, "FAIL %s: %s\n", scene, what);
        failures++;
    }
}

static void test_scene(const char *name, NSSize firstSize, NSScrollerStyle style) {
    char scene[64];
    snprintf(scene, sizeof scene, "%s, style %ld", name, (long) style);

    NSScrollView *sv = [[[NSScrollView alloc]
            initWithFrame: NSMakeRect(0, 0, firstSize.width, firstSize.height)] autorelease];
    [sv setScrollerStyle: style];
    [sv setHasVerticalScroller: YES];
    [sv setHasHorizontalScroller: YES];
    [sv setFrameSize: NSMakeSize(200, 300)];
    [sv setDocumentView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1000, 2000)] autorelease]];
    [sv tile];

    NSScroller *vertical = [sv verticalScroller];
    NSScroller *horizontal = [sv horizontalScroller];
    BOOL overlay = style == NSScrollerStyleOverlay;

    expect(scene, "vertical scroller is vertical", [vertical isVertical]);
    expect(scene, "horizontal scroller is horizontal", ![horizontal isVertical]);
    expect(scene, "vertical scroller frame",
           NSEqualRects([vertical frame], overlay ? NSMakeRect(184, 0, 16, 300) : NSMakeRect(185, 0, 15, 285)));
    expect(scene, "horizontal scroller frame",
           NSEqualRects([horizontal frame], overlay ? NSMakeRect(0, 284, 200, 16) : NSMakeRect(0, 285, 185, 15)));

    // A knob spans its scroller across and covers part of its length.
    NSRect knob = [vertical rectForPart: NSScrollerKnob];
    expect(scene, "vertical knob", knob.size.width == [vertical bounds].size.width
                   && knob.size.height > knob.size.width && knob.size.height < [vertical bounds].size.height);
    knob = [horizontal rectForPart: NSScrollerKnob];
    expect(scene, "horizontal knob", knob.size.height == [horizontal bounds].size.height
                   && knob.size.width > knob.size.height && knob.size.width < [horizontal bounds].size.width);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSScrollerStyle styles[] = { NSScrollerStyleLegacy, NSScrollerStyleOverlay };
        for (int i = 0; i < 2; i++) {
            test_scene("zero frame", NSMakeSize(0, 0), styles[i]);
            test_scene("very low", NSMakeSize(200, 10), styles[i]);
            test_scene("very narrow", NSMakeSize(10, 300), styles[i]);
            test_scene("normal", NSMakeSize(200, 300), styles[i]);
        }
    }
    if (failures) {
        printf("FAIL (%d)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
