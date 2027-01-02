// CFLAGS: -framework Foundation -framework AppKit
//
// The scrollers of a scroll view are vertical and horizontal by their role,
// whatever their frame is when the scroll view gets them: the ones it makes (a
// scroll view made with a zero frame is laid out later), the ones it decodes
// and the ones an app sets. A scroller outside a scroll view is oriented by the
// shape of its first frame.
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

// Gives the scroll view a real size and looks at what became of its scrollers.
static void expect_scrollers(const char *scene, NSScrollView *sv, NSScrollerStyle style) {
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

static NSScrollView *scroll_view(NSSize size, NSScrollerStyle style) {
    NSScrollView *sv = [[[NSScrollView alloc]
            initWithFrame: NSMakeRect(0, 0, size.width, size.height)] autorelease];
    [sv setScrollerStyle: style];
    [sv setHasVerticalScroller: YES];
    [sv setHasHorizontalScroller: YES];
    return sv;
}

static void test_scene(const char *name, NSSize firstSize, NSScrollerStyle style) {
    char scene[64];
    snprintf(scene, sizeof scene, "%s, style %ld", name, (long) style);
    expect_scrollers(scene, scroll_view(firstSize, style), style);
}

static void test_set_scrollers(const char *name, NSRect verticalFirst, NSRect horizontalFirst,
                               NSScrollerStyle style) {
    char scene[64];
    snprintf(scene, sizeof scene, "%s, style %ld", name, (long) style);

    NSScrollView *sv = scroll_view(NSZeroSize, style);
    NSScroller *vertical = [[[NSScroller alloc] initWithFrame: verticalFirst] autorelease];
    NSScroller *horizontal = [[[NSScroller alloc] initWithFrame: horizontalFirst] autorelease];
    [vertical setScrollerStyle: style];
    [horizontal setScrollerStyle: style];
    [sv setVerticalScroller: vertical];
    [sv setHorizontalScroller: horizontal];
    expect(scene, "scrollers are the ones set",
           [sv verticalScroller] == vertical && [sv horizontalScroller] == horizontal);
    expect_scrollers(scene, sv, style);
}

// NSScroller and NSScrollView cannot encode themselves here, so these write the
// keys their decoders read under their class names.
@interface ScrollerStandIn : NSObject <NSCoding> {
  @public
    NSRect frame;
    id scrollView;
}
@end
@implementation ScrollerStandIn
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeRect: frame forKey: @"NSFrame"];
    [coder encodeObject: scrollView forKey: @"NSNextResponder"];
    [coder encodeObject: scrollView forKey: @"NSSuperview"];
}
- (id) initWithCoder: (NSCoder *) coder {
    return [super init];
}
@end

@interface ScrollViewStandIn : NSObject <NSCoding> {
  @public
    ScrollerStandIn *vertical, *horizontal;
}
@end
@implementation ScrollViewStandIn
- (void) encodeWithCoder: (NSCoder *) coder {
    // NSsFlags: has a vertical (0x10) and a horizontal (0x20) scroller.
    [coder encodeInt: 0x30 forKey: @"NSsFlags"];
    [coder encodeObject: [NSArray arrayWithObjects: vertical, horizontal, nil] forKey: @"NSSubviews"];
    [coder encodeObject: vertical forKey: @"NSVScroller"];
    [coder encodeObject: horizontal forKey: @"NSHScroller"];
}
- (id) initWithCoder: (NSCoder *) coder {
    return [super init];
}
@end

// Which object the archive starts with. A scroller decoded first reaches its
// scroll view as its next responder, before its own decoding is done.
enum { SCROLL_VIEW_FIRST, VERTICAL_FIRST, HORIZONTAL_FIRST };

static void test_decoded(const char *name, int first, NSRect verticalStored, NSRect horizontalStored,
                         NSScrollerStyle style) {
    char scene[80];
    snprintf(scene, sizeof scene, "%s, %s, style %ld", name,
             first == SCROLL_VIEW_FIRST ? "scroll view first"
             : first == VERTICAL_FIRST  ? "vertical first"
                                        : "horizontal first",
             (long) style);

    ScrollViewStandIn *standIn = [[ScrollViewStandIn new] autorelease];
    standIn->vertical = [[ScrollerStandIn new] autorelease];
    standIn->horizontal = [[ScrollerStandIn new] autorelease];
    standIn->vertical->frame = verticalStored;
    standIn->horizontal->frame = horizontalStored;
    standIn->vertical->scrollView = standIn;
    standIn->horizontal->scrollView = standIn;

    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [archiver setClassName: @"NSScrollView" forClass: [ScrollViewStandIn class]];
    [archiver setClassName: @"NSScroller" forClass: [ScrollerStandIn class]];
    id root = first == SCROLL_VIEW_FIRST ? (id) standIn
              : first == VERTICAL_FIRST  ? (id) standIn->vertical
                                         : (id) standIn->horizontal;
    [archiver encodeObject: root forKey: @"root"];
    [archiver finishEncoding];

    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
    id decodedRoot = [unarchiver decodeObjectForKey: @"root"];
    NSScrollView *sv = first == SCROLL_VIEW_FIRST ? decodedRoot : (NSScrollView *) [decodedRoot nextResponder];
    BOOL decoded = [sv isKindOfClass: [NSScrollView class]]
            && [[sv verticalScroller] isKindOfClass: [NSScroller class]]
            && [[sv horizontalScroller] isKindOfClass: [NSScroller class]];
    expect(scene, "scroll view and scrollers decoded", decoded);
    if (!decoded)
        return;
    [sv setContentView: [[[NSClipView alloc] initWithFrame: NSZeroRect] autorelease]];
    [sv setScrollerStyle: style];
    expect_scrollers(scene, sv, style);
}

static void test_lone_scroller(NSRect frame, BOOL vertical) {
    NSScroller *scroller = [[[NSScroller alloc] initWithFrame: frame] autorelease];
    expect("lone scroller", vertical ? "tall is vertical" : "wide is horizontal",
           [scroller isVertical] == vertical);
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

            NSRect tall = NSMakeRect(0, 0, 15, 100), wide = NSMakeRect(0, 0, 100, 15);
            test_set_scrollers("set, zero frames", NSZeroRect, NSZeroRect, styles[i]);
            test_set_scrollers("set, crossed frames", wide, tall, styles[i]);
            for (int first = SCROLL_VIEW_FIRST; first <= HORIZONTAL_FIRST; first++) {
                test_decoded("decoded, zero frames", first, NSZeroRect, NSZeroRect, styles[i]);
                test_decoded("decoded, crossed frames", first, wide, tall, styles[i]);
            }
        }
        test_lone_scroller(NSMakeRect(0, 0, 15, 200), YES);
        test_lone_scroller(NSMakeRect(0, 0, 200, 15), NO);
    }
    if (failures) {
        printf("FAIL (%d)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
