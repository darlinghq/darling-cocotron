/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The private AppKit methods SwiftUI relies on for the views of its hosting view:
 *  - -setIgnoreHitTest: (a view that ignores hit testing is never the result of -hitTest:, its subviews are),
 *  - -setFlipped: (-isFlipped answers the flag for a class that does not override it),
 *  - the class _NSConstraintBasedLayoutHostingView, base of SwiftUI's PlatformViewHost.
 * Without them SwiftUI's hosting view sends -setFlipped: to its drawing views (an unrecognized selector, an exception
 * through Swift frames), mouse events land on those views instead of the hosting view, and the first button, slider
 * or toggle fails to load its base class.
 *
 * Needs a display (Xvfb).
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

// The API under test, declared here so that the test also builds against an SDK that predates it.
@interface NSView (SwiftUISPITest)
- (BOOL) ignoreHitTest;
- (void) setIgnoreHitTest: (BOOL) ignore;
- (void) setFlipped: (BOOL) flipped;
@end

typedef struct { CGFloat firstTextBaseline, lastTextBaseline; } BaselineOffsets;

@interface _NSConstraintBasedLayoutHostingView : NSView
@property(retain) NSView *hostedView;
- (instancetype) initWithHostedView: (NSView *) view;
- (NSSize) sizeThatFits: (NSSize) size;
- (BaselineOffsets) _baselineOffsetsAtSize: (NSSize) size;
@end

@interface NSView (SwiftUISPIMeasureTest)
- (void) measureMin: (NSSize *) min max: (NSSize *) max ideal: (NSSize *) ideal;
- (void) measureMin: (NSSize *) min max: (NSSize *) max ideal: (NSSize *) ideal stretchingPriority: (NSLayoutPriority) priority;
@end

@interface NSWindow (SwiftUISPITest)
- (void) _latchView: (NSView *) view forEvent: (NSEvent *) event;
@end

@interface RecordingView : NSView {
@public
	int drags;
}
@end
@implementation RecordingView
- (void) mouseDown: (NSEvent *) event {}
- (void) mouseDragged: (NSEvent *) event { drags++; }
@end

// Has an intrinsic size, as a control does.
@interface FixedSizeView : NSView
@end
@implementation FixedSizeView
- (NSSize) intrinsicContentSize { return NSMakeSize(50, 20); }
@end

static int failures;

static void expect(BOOL ok, const char *what)
{
	if (!ok) {
		fprintf(stderr, "FAIL: %s\n", what);
		failures++;
	}
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
		                                               styleMask: NSWindowStyleMaskTitled
		                                                 backing: NSBackingStoreBuffered
		                                                   defer: YES];
		NSView *parent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
		NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(20, 20, 100, 100)] autorelease];
		NSView *grandchild = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 30, 30)] autorelease];
		[window setContentView: parent];
		[parent addSubview: child];
		[child addSubview: grandchild];
		NSView *top = [parent superview];
		NSPoint inChild = NSMakePoint(25, 25);
		NSPoint inGrandchild = NSMakePoint(35, 35);   // 20 + 10 + 5 in both axes
		NSPoint inParent = NSMakePoint(150, 150);
		// Points are in the coordinates of the window's content, which the contentView's superview shares (the
		// window is not flipped and the content fills it, so a point of the parent is the point of the window).
		NSPoint offset = [parent frame].origin;
		inChild.x += offset.x; inChild.y += offset.y;
		inGrandchild.x += offset.x; inGrandchild.y += offset.y;
		inParent.x += offset.x; inParent.y += offset.y;

		expect([top hitTest: inChild] == child, "without ignoreHitTest the child is hit");
		expect([top hitTest: inGrandchild] == grandchild, "without ignoreHitTest the grandchild is hit");

		expect(![child ignoreHitTest], "ignoreHitTest is NO by default");
		[child setIgnoreHitTest: YES];
		expect([child ignoreHitTest], "setIgnoreHitTest: is read back");
		expect([top hitTest: inChild] == parent, "an ignoring child lets the point fall to its parent");
		expect([top hitTest: inGrandchild] == grandchild, "an ignoring child still has its subviews hit");
		expect([top hitTest: inParent] == parent, "a point outside the child hits the parent");
		[child setIgnoreHitTest: NO];
		expect([top hitTest: inChild] == child, "clearing ignoreHitTest restores the hit");

		expect(![child isFlipped], "a view is not flipped by default");
		[child setFlipped: YES];
		expect([child isFlipped], "setFlipped:YES flips the view");
		[child setFlipped: NO];
		expect(![child isFlipped], "setFlipped:NO unflips it");

		// -_latchView:forEvent: sends the drags of a press to the view given.
		RecordingView *a = [[[RecordingView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
		RecordingView *b = [[[RecordingView alloc] initWithFrame: NSMakeRect(100, 100, 50, 50)] autorelease];
		[parent addSubview: a];
		[parent addSubview: b];
		NSEvent *down = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: NSMakePoint(10, 10)
		                              modifierFlags: 0 timestamp: 0 windowNumber: [window windowNumber]
		                                    context: nil eventNumber: 1 clickCount: 1 pressure: 1];
		NSEvent *drag = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDragged location: NSMakePoint(20, 20)
		                              modifierFlags: 0 timestamp: 0 windowNumber: [window windowNumber]
		                                    context: nil eventNumber: 2 clickCount: 1 pressure: 1];
		[window sendEvent: down];
		[window _latchView: b forEvent: down];
		[window sendEvent: drag];
		expect(b->drags == 1 && a->drags == 0, "after _latchView:forEvent: the drag goes to the latched view");
		[window sendEvent: [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: NSMakePoint(20, 20)
		                                 modifierFlags: 0 timestamp: 0 windowNumber: [window windowNumber]
		                                       context: nil eventNumber: 3 clickCount: 1 pressure: 1]];
		// a latch made with a release does not stay: the next drag, with no press, goes nowhere
		NSEvent *up = [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: NSMakePoint(20, 20)
		                            modifierFlags: 0 timestamp: 0 windowNumber: [window windowNumber]
		                                  context: nil eventNumber: 4 clickCount: 1 pressure: 1];
		[window _latchView: b forEvent: up];
		[window sendEvent: drag];
		expect(b->drags == 1, "a release does not latch a view");

		Class hosting = NSClassFromString(@"_NSConstraintBasedLayoutHostingView");
		expect(hosting != Nil, "_NSConstraintBasedLayoutHostingView exists");
		if (hosting != Nil) {
			expect([hosting isSubclassOfClass: [NSView class]], "it is an NSView");
			// The geometry and the metrics below are what macOS 26.7.3 gives (observed with the same program, using the
			// class through the Objective-C runtime): the host starts as large as the hosted view, at the origin, and
			// so does the hosted view; the size asked for is the intrinsic size of the hosted view, or its frame size
			// when it has none, whatever size is offered; the baselines are the hosted view's; the host itself has no
			// intrinsic size and does not require constraint based layout.
			FixedSizeView *hosted = [[[FixedSizeView alloc] initWithFrame: NSMakeRect(3, 4, 10, 10)] autorelease];
			_NSConstraintBasedLayoutHostingView *host = [[[hosting alloc] initWithHostedView: hosted] autorelease];
			expect([host hostedView] == hosted, "hostedView is the view given");
			expect([hosted superview] == host, "the hosted view is a subview of the host");
			expect(NSEqualRects([host frame], NSMakeRect(0, 0, 10, 10)), "the host starts as large as the hosted view, at the origin");
			expect(NSEqualRects([hosted frame], NSMakeRect(0, 0, 10, 10)), "the hosted view fills the host");
			expect([hosted autoresizingMask] == (NSViewWidthSizable | NSViewHeightSizable), "the hosted view follows the host's size");
			expect(NSEqualSizes([host sizeThatFits: NSZeroSize], NSMakeSize(50, 20)), "sizeThatFits: is the intrinsic size of the hosted view");
			expect(NSEqualSizes([host sizeThatFits: NSMakeSize(1000, 1000)], NSMakeSize(50, 20)), "sizeThatFits: does not depend on the size offered");
			expect([host intrinsicContentSize].width == NSViewNoIntrinsicMetric && [host intrinsicContentSize].height == NSViewNoIntrinsicMetric,
			       "the host has no intrinsic size of its own");
			expect(![[hosting class] requiresConstraintBasedLayout], "the class does not require constraint based layout");
			// The baseline offsets of a text control are the control's own (on macOS the offsets of a view that has no
			// baseline of its own are a "none" value, not 0, which this does not reproduce).
			NSTextField *label = [NSTextField labelWithString: @"Baseline"];
			_NSConstraintBasedLayoutHostingView *labelHost = [[[hosting alloc] initWithHostedView: label] autorelease];
			BaselineOffsets baselines = [labelHost _baselineOffsetsAtSize: NSMakeSize(100, 100)];
			expect(baselines.firstTextBaseline == [label firstBaselineOffsetFromTop] &&
			       baselines.lastTextBaseline == [label lastBaselineOffsetFromBottom],
			       "the baseline offsets are those of the hosted view");
			[host setFrameSize: NSMakeSize(100, 60)];
			expect(NSEqualRects([hosted frame], NSMakeRect(0, 0, 100, 60)), "the hosted view follows the host's size");
			NSView *plain = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
			_NSConstraintBasedLayoutHostingView *plainHost = [[[hosting alloc] initWithHostedView: plain] autorelease];
			expect(NSEqualSizes([plainHost sizeThatFits: NSMakeSize(100, 100)], NSMakeSize(10, 10)), "a hosted view with no intrinsic size has the size of its frame");
			FixedSizeView *other = [[[FixedSizeView alloc] initWithFrame: NSZeroRect] autorelease];
			[host setHostedView: other];
			expect([hosted superview] == nil, "replacing the hosted view removes the old one");
			expect([other superview] == host, "the new hosted view is a subview");
			[host setHostedView: nil];
			expect([host hostedView] == nil && [[host subviews] count] == 0, "clearing the hosted view");
		}
		[window release];
	}
	{
		// -measureMin:max:ideal:, what SwiftUI measures a hosted view with
		FixedSizeView *measured = [[FixedSizeView alloc] initWithFrame: NSZeroRect];
		NSSize min = NSMakeSize(-1, -1), max = NSMakeSize(-1, -1), ideal = NSMakeSize(-1, -1);
		expect([measured respondsToSelector: @selector(measureMin:max:ideal:)], "measureMin:max:ideal: exists");
		expect([measured respondsToSelector: @selector(measureMin:max:ideal:stretchingPriority:)], "measureMin:max:ideal:stretchingPriority: exists");
		if ([measured respondsToSelector: @selector(measureMin:max:ideal:)]) {
			[measured measureMin: &min max: &max ideal: &ideal];
			expect(NSEqualSizes(ideal, NSMakeSize(50, 20)), "the ideal size is the intrinsic content size");
			expect(NSEqualSizes(min, NSMakeSize(50, 20)), "a view that resists compression is not smaller than its fitting size");
			expect(max.width > 1e6 && max.height > 1e6, "a view that does not hug its content has no maximum");
			[measured setContentHuggingPriority: NSLayoutPriorityDefaultHigh forOrientation: NSLayoutConstraintOrientationHorizontal];
			[measured measureMin: &min max: &max ideal: &ideal];
			expect(max.width == 50 && max.height > 1e6, "a view that hugs its content is not wider than its fitting size");
			[measured setContentCompressionResistancePriority: NSLayoutPriorityDefaultLow forOrientation: NSLayoutConstraintOrientationHorizontal];
			[measured measureMin: &min max: &max ideal: &ideal];
			expect(min.width == 0 && min.height == 20, "a view that can be compressed has no minimum on that axis");
			NSSize stretchedMin = NSMakeSize(-1, -1), stretchedMax = NSMakeSize(-1, -1), stretchedIdeal = NSMakeSize(-1, -1);
			[measured measureMin: &stretchedMin max: &stretchedMax ideal: &stretchedIdeal stretchingPriority: 0];
			expect(NSEqualSizes(stretchedMin, min) && NSEqualSizes(stretchedMax, max) && NSEqualSizes(stretchedIdeal, ideal),
			       "the variant with a stretching priority measures the same");
			[measured setContentHuggingPriority: NSLayoutPriorityRequired forOrientation: NSLayoutConstraintOrientationVertical];
			[measured measureMin: &min max: &max ideal: &ideal];
			expect(max.width == 50 && max.height == 20, "a view that hugs on both axes has the fitting size as its maximum (macOS 26.7.3)");
			NSView *plain = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 80, 30)];
			[plain measureMin: &min max: &max ideal: &ideal];
			expect(NSEqualSizes(ideal, NSZeroSize) && NSEqualSizes(min, NSZeroSize) && max.width > 1e6 && max.height > 1e6,
			       "a view without content measures 0 x 0 whatever its frame (macOS 26.7.3)");
			[plain release];
			ideal = NSMakeSize(-1, -1);
			[measured measureMin: NULL max: NULL ideal: &ideal];
			expect(NSEqualSizes(ideal, NSMakeSize(50, 20)), "the out parameters are optional");
		}
	}

	if (failures == 0)
		printf("PASS\n");
	return failures != 0;
}
