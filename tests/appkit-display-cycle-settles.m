// Copyright (C) 2026 Lubos Dolezel
//
// What a document view that no constraint sizes (translatesAutoresizingMaskIntoConstraints = NO, pinned content held up
// by a >= 200 x 200 minimum) ends at while a window that is on screen goes through display cycles, and that the cycles
// stop. Measured on macOS 26.1 (black-box program, a borderless window ordered in far off every screen, the run loop
// spun 1 s per step): the document view is at 200 x 200 after the window is shown, after its content view grows by 100 x 100 and
// after two more idle spins, whether nothing sizes it, the host's -setFrameSize: sizes it, or the top view's
// -viewWillDraw changes the host's frame (height alternating by 0.25 pt) so that the host's -setFrameSize: sizes it;
// it is at the host's size (1188 x 1124, then 1288 x 1224 after the window grows) only when the host's -layout sets it
// after [super layout]. In every mode the host's -layout, the top view's -viewWillDraw and the document view's
// -drawRect: counts stop growing after the window grew: the idle spins add none, however a display-time hook changed
// frames.
// Build: clang -framework AppKit appkit-display-cycle-settles.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s: ", __LINE__, #c); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); failures++; } } while (0)

static int hostLayouts, topWillDraws, docDraws, gMode;
static BOOL gJitter;

@interface DocView : NSView @end
@implementation DocView
- (void) drawRect: (NSRect) rect { docDraws++; }
@end

@interface HostView : NSView {
@public
    NSView *doc;
}
@end
@implementation HostView
- (void) layout {
    [super layout];
    hostLayouts++;
    if (gMode == 3 && doc != nil)
        [doc setFrame: [self bounds]];
}
- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    if ((gMode == 1 || gMode == 2) && doc != nil)
        [doc setFrame: NSMakeRect(0, 0, size.width, size.height)];
}
@end

@interface TopView : NSView {
@public
    NSView *host;
}
@end
@implementation TopView
- (void) viewWillDraw {
    topWillDraws++;
    if (gMode == 2 && host != nil) {
        NSRect frame = [self bounds];
        gJitter = !gJitter;
        frame.size.height += gJitter ? 0.25 : 0;
        [host setFrame: frame];
    }
    [super viewWillDraw];
}
@end

static void spin(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

static BOOL sameFrame(NSRect actual, NSRect expected, BOOL wholeFrame) {
    return wholeFrame ? NSEqualRects(actual, expected) : NSEqualSizes(actual.size, expected.size);
}

static void runCase(int mode) {
    gMode = mode;
    hostLayouts = topWillDraws = docDraws = 0;
    gJitter = NO;
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(-30000, -30000, 1300, 1200)
                                                   styleMask: NSBorderlessWindowMask backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    TopView *top = [[[TopView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [top setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    HostView *host = [[[HostView alloc] initWithFrame: [top bounds]] autorelease];
    [host setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    DocView *doc = [[[DocView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    [doc setTranslatesAutoresizingMaskIntoConstraints: NO];
    NSView *inner = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    [inner setTranslatesAutoresizingMaskIntoConstraints: NO];
    [doc addSubview: inner];
    [NSLayoutConstraint activateConstraints: @[
        [[inner leadingAnchor] constraintEqualToAnchor: [doc leadingAnchor]],
        [[inner trailingAnchor] constraintEqualToAnchor: [doc trailingAnchor]],
        [[inner topAnchor] constraintEqualToAnchor: [doc topAnchor]],
        [[inner bottomAnchor] constraintEqualToAnchor: [doc bottomAnchor]],
        [[inner widthAnchor] constraintGreaterThanOrEqualToConstant: 200],
        [[inner heightAnchor] constraintGreaterThanOrEqualToConstant: 200]]];
    [host addSubview: doc];
    host->doc = doc;
    [top addSubview: host];
    top->host = host;
    [[window contentView] addSubview: top];

    [window orderFront: nil];
    spin(1.0);
    // When the solver sizes the document view (modes 0 to 2) no constraint places it, so its position is ambiguous: only
    // its size is compared then, as in appkit-layout-superview-layout-after-solve. Where the host's -layout sets the frame
    // (mode 3) the whole frame is compared.
    NSRect minimum = NSMakeRect(0, 0, 200, 200);
    CHECK(sameFrame([doc frame], mode == 3 ? NSMakeRect(0, 0, 1188, 1124) : minimum, mode == 3), "mode %d shown: %g,%g,%g,%g", mode,
          [doc frame].origin.x, [doc frame].origin.y, [doc frame].size.width, [doc frame].size.height);

    // Not the window system's resize (it answers asynchronously): the content view's size grows by 100 x 100.
    [[window contentView] setFrameSize: NSMakeSize(1400, 1300)];
    spin(1.0);
    CHECK(sameFrame([doc frame], mode == 3 ? NSMakeRect(0, 0, 1288, 1224) : minimum, mode == 3), "mode %d grow: %g,%g,%g,%g", mode,
          [doc frame].origin.x, [doc frame].origin.y, [doc frame].size.width, [doc frame].size.height);

    int layouts = hostLayouts, willDraws = topWillDraws, draws = docDraws;
    spin(1.0);
    spin(1.0);
    CHECK(hostLayouts == layouts && topWillDraws == willDraws && docDraws == draws,
          "mode %d idle spins changed the counts: layouts %d -> %d, willDraws %d -> %d, draws %d -> %d", mode, layouts,
          hostLayouts, willDraws, topWillDraws, draws, docDraws);
    CHECK(sameFrame([doc frame], mode == 3 ? NSMakeRect(0, 0, 1288, 1224) : minimum, mode == 3), "mode %d idle", mode);
    [window orderOut: nil];
    [window close];
    [window release];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    [NSApp finishLaunching];
    for (int mode = 0; mode < 4; mode++)
        runCase(mode);
    if (failures == 0)
        printf("PASS appkit-display-cycle-settles\n");
    [pool release];
    return failures != 0;
}
