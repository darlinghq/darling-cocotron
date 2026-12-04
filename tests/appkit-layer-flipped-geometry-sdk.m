// CFLAGS: -framework Foundation -framework AppKit -framework QuartzCore
/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The geometry of the layers of layer-backed views, in the two layouts AppKit has: the old one for programs linked against
 * SDK 10.7 or earlier, and the new one for programs linked against SDK 10.8 or later (see the QUIRK at
 * layersUseGeometryFlipped in NSView.m). The test finds out which one it is linked against and checks that layout, so it is
 * built twice, for x86_64 and i386:
 *   old layout (SDK 10.7):  -mmacosx-version-min=10.8 -Wl,-sdk_version,10.7
 *   new layout (SDK 26.0):  -Wl,-platform_version,macos,10.13,26.0   (any SDK from 10.8 on gives the same)
 *
 * New layout (observed on macOS 26.7.3, and on macOS 10.14.4 for x86_64 and i386 programs linked against SDK 10.8 and later,
 * through the public CALayer/NSView API): the layer of a view has anchor point (0, 0), position equal to the view's frame
 * origin and the frame of the view, whatever the flipping of the superview; its bounds are the view's bounds;
 * geometryFlipped is YES when the view's flipping differs from the superview's (a view without superview counts as being in an
 * unflipped one), contentsAreFlipped is the view's own flipping. An application's own value of geometryFlipped on such a layer
 * is replaced. A frame transform is the layer's affine transform as it is, also in a flipped superview.
 * -convertPointToLayer: returns the point as it is.
 * Old layout (macOS 10.14.4, program linked against SDK 10.7 or earlier): geometryFlipped is never set, a layer in a flipped
 * superview hangs from its mirrored top-left corner (anchor point (0, 1)), and an application's geometryFlipped is kept
 * (appkit-layer-flipped-view-own-layer).
 *
 * Both layouts put the views at the same places on screen, which the pixel part checks when PIXEL_GRAB is set (a command
 * taking the window title and "label x y" triples, window points with the top-left origin, and printing "pixel <label>
 * RRGGBB", as in appkit-layer-flipped-superview): nested plain and flipped views in a flipped layer-backed view, each with
 * the marker of its own drawing at the corner its own flipping puts the origin in.
 *
 * Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern uint32_t dyld_get_program_sdk_version(void);


static int failures;
static BOOL newLayout;

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL)isFlipped { return YES; }
@end

@interface Swatch : NSView {
	NSColor *color;
}
- (id)initWithFrame:(NSRect)frame color:(NSColor *)c;
@end
@implementation Swatch
- (id)initWithFrame:(NSRect)frame color:(NSColor *)c
{
	if ((self = [super initWithFrame:frame]))
		color = [c retain];
	return self;
}
- (void)dealloc
{
	[color release];
	[super dealloc];
}
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)rect
{
	[color setFill];
	NSRectFill(rect);
}
@end

// Gray, with a magenta 8 x 8 marker at the origin of the view's own coordinates.
@interface Corner : NSView
@end
@implementation Corner
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)rect
{
	[[NSColor colorWithSRGBRed:0.8 green:0.8 blue:0.8 alpha:1] setFill];
	NSRectFill([self bounds]);
	[[NSColor colorWithSRGBRed:1 green:0 blue:1 alpha:1] setFill];
	NSRectFill(NSMakeRect(0, 0, 8, 8));
}
@end
@interface FlippedCorner : Corner
@end
@implementation FlippedCorner
- (BOOL)isFlipped { return YES; }
@end

// A layer that draws a red 10 x 10 square at the origin of its own coordinates.
@interface DrawLayer : CALayer
@end
@implementation DrawLayer
- (void)drawInContext:(CGContextRef)context
{
	CGContextSetRGBFillColor(context, 1, 0, 0, 1);
	CGContextFillRect(context, CGRectMake(0, 0, 10, 10));
}
@end

static void spin(NSTimeInterval seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
	[CATransaction flush];
}

static BOOL near(CGFloat a, CGFloat b)
{
	return fabs(a - b) < 0.01;
}

static void report(BOOL ok, const char *name, const char *detail)
{
	printf("%s %s: %s\n", ok ? "PASS" : "FAIL", name, detail);
	if (!ok)
		failures++;
}

// A layer's frame, anchor point, bounds and flags, against what is expected.
static void expectLayer(const char *name, CALayer *layer, CGRect frame, CGPoint anchor, int geometryFlipped,
                        int contentsFlipped)
{
	char detail[256];
	if (layer == nil) {
		report(NO, name, "no layer");
		return;
	}
	CGRect f = [layer frame];
	CGPoint a = [layer anchorPoint];
	BOOL ok = near(f.origin.x, frame.origin.x) && near(f.origin.y, frame.origin.y) &&
	          near(f.size.width, frame.size.width) && near(f.size.height, frame.size.height) &&
	          near(a.x, anchor.x) && near(a.y, anchor.y) && [layer isGeometryFlipped] == geometryFlipped &&
	          [layer contentsAreFlipped] == contentsFlipped;
	snprintf(detail, sizeof detail,
	         "frame {%g,%g,%g,%g} anchor {%g,%g} geometryFlipped %d contentsAreFlipped %d (expected {%g,%g,%g,%g} {%g,%g} %d %d)",
	         f.origin.x, f.origin.y, f.size.width, f.size.height, a.x, a.y, [layer isGeometryFlipped],
	         [layer contentsAreFlipped], frame.origin.x, frame.origin.y, frame.size.width, frame.size.height, anchor.x,
	         anchor.y, geometryFlipped, contentsFlipped);
	report(ok, name, detail);
}

// What a view's layer must be in the new layout, from the views alone.
static void expectViewLayer(const char *name, NSView *view)
{
	char detail[256];
	CALayer *layer = [view layer];
	if (layer == nil) {
		report(NO, name, "no layer");
		return;
	}
	BOOL superFlipped = [view superview] != nil && [[view superview] isFlipped];
	BOOL flipped = [view isFlipped];
	CGPoint a = [layer anchorPoint], p = [layer position];
	CGRect b = [layer bounds], vb = NSRectToCGRect([view bounds]);
	NSRect fr = [view frame];
	BOOL ok = near(a.x, 0) && near(a.y, 0) && near(p.x, NSMinX(fr)) && near(p.y, NSMinY(fr)) &&
	          near(b.origin.x, vb.origin.x) && near(b.origin.y, vb.origin.y) && near(b.size.width, vb.size.width) &&
	          near(b.size.height, vb.size.height) && [layer isGeometryFlipped] == (flipped != superFlipped) &&
	          [layer contentsAreFlipped] == flipped;
	snprintf(detail, sizeof detail, "position {%g,%g} anchor {%g,%g} bounds {%g,%g,%g,%g} geometryFlipped %d contentsAreFlipped %d",
	         p.x, p.y, a.x, a.y, b.origin.x, b.origin.y, b.size.width, b.size.height, [layer isGeometryFlipped],
	         [layer contentsAreFlipped]);
	report(ok, name, detail);
}

// The layers of the views below a view, for views that have one.
static void expectTree(const char *name, NSView *view)
{
	if ([view layer] != nil)
		expectViewLayer(name, view);
	for (NSView *child in [view subviews])
		expectTree(name, child);
}

struct point {
	const char *label;
	int x, y; // window points, top-left origin
	unsigned expected;
};

static void checkPixels(const char *name, const char *grab, const char *title, const struct point *points, unsigned count)
{
	char command[1024];
	int length = snprintf(command, sizeof command, "%s %s", grab, title);
	for (unsigned i = 0; i < count; i++)
		length += snprintf(command + length, sizeof command - length, " %s %d %d", points[i].label,
		                   points[i].x, points[i].y);

	BOOL seen[count];
	memset(seen, 0, sizeof seen);
	FILE *pipe = popen(command, "r");
	char line[256];
	while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
		char label[64];
		unsigned value;
		if (sscanf(line, "pixel %63s %x", label, &value) != 2)
			continue;
		for (unsigned i = 0; i < count; i++) {
			if (strcmp(label, points[i].label) != 0)
				continue;
			seen[i] = YES;
			BOOL match = YES;
			for (int shift = 0; shift < 24; shift += 8)
				if (abs((int) ((value >> shift) & 0xFF) - (int) ((points[i].expected >> shift) & 0xFF)) > 8)
					match = NO;
			printf("%s %s, %s: %06X (expected %06X)\n", match ? "PASS" : "FAIL", name, points[i].label, value,
			       points[i].expected);
			if (!match)
				failures++;
		}
	}
	if (pipe != NULL)
		pclose(pipe);
	for (unsigned i = 0; i < count; i++) {
		if (!seen[i]) {
			printf("FAIL %s, %s: no pixel read\n", name, points[i].label);
			failures++;
		}
	}
}

@interface NSView (FrameTransformDeclaration)
- (void)setFrameTransform:(CGAffineTransform)transform;
@end

// Nested views in a flipped layer-backed view at x 240..390, y 160..280 from the top left of a 400 x 300 window.
static void pixels(const char *grab, const char *title, BOOL layerBackedContent)
{
	NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
	                                               styleMask:NSWindowStyleMaskBorderless
	                                                 backing:NSBackingStoreBuffered
	                                                   defer:NO];
	[window setTitle:[NSString stringWithUTF8String:title]];
	[window setBackgroundColor:[NSColor whiteColor]];
	NSView *content = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)] autorelease];
	[window setContentView:content];
	if (layerBackedContent)
		[content setWantsLayer:YES];

	FlippedView *stack = [[[FlippedView alloc] initWithFrame:NSMakeRect(240, 20, 150, 120)] autorelease];
	[content addSubview:stack];
	Swatch *top = [[[Swatch alloc] initWithFrame:NSMakeRect(0, 0, 150, 40)
	                                       color:[NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1]] autorelease];
	Swatch *panel = [[[Swatch alloc] initWithFrame:NSMakeRect(10, 50, 40, 60)
	                                         color:[NSColor colorWithSRGBRed:0 green:1 blue:0 alpha:1]] autorelease];
	Swatch *yellow = [[[Swatch alloc] initWithFrame:NSMakeRect(0, 0, 20, 10)
	                                          color:[NSColor colorWithSRGBRed:1 green:1 blue:0 alpha:1]] autorelease];
	FlippedCorner *flippedCorner = [[[FlippedCorner alloc] initWithFrame:NSMakeRect(60, 50, 40, 30)] autorelease];
	Corner *plainCorner = [[[Corner alloc] initWithFrame:NSMakeRect(60, 90, 40, 30)] autorelease];
	[stack addSubview:top];
	[stack addSubview:panel];
	[panel addSubview:yellow];
	[stack addSubview:flippedCorner];
	[stack addSubview:plainCorner];
	// A flipped view that hosts a layer of its own which draws at its origin: the origin is the layer's top-left corner when
	// the layout flips the layer's coordinates, and its bottom-left corner when it does not.
	FlippedView *hosting = [[[FlippedView alloc] initWithFrame:NSMakeRect(110, 50, 30, 30)] autorelease];
	DrawLayer *drawing = [DrawLayer layer];
	[stack addSubview:hosting];
	[hosting setLayer:drawing];
	[hosting setWantsLayer:YES];
	[drawing setNeedsDisplay];
	[stack setWantsLayer:YES];
	[window orderFront:nil];
	[window display];
	spin(1.5);
	struct point points[] = {
	        {"flipped-top", 315, 180, 0xFF0000},
	        // the green panel is 40 x 60 at 10, 50 from the top of the flipped view
	        {"panel-top-left", 255, 215, 0x00FF00},
	        {"panel-bottom-right", 285, 265, 0x00FF00},
	        // the yellow view at the origin of the plain panel is at the panel's bottom-left corner
	        {"yellow-bottom-left", 255, 265, 0xFFFF00},
	        // the marker in the flipped view is at its top-left corner, in the plain view at its bottom-left corner
	        {"flipped-marker", 304, 214, 0xFF00FF},
	        {"flipped-below-marker", 304, 236, 0xCCCCCC},
	        {"plain-marker", 304, 276, 0xFF00FF},
	        {"plain-above-marker", 304, 254, 0xCCCCCC},
	        // the hosted layer spans x 350..380, y 210..240: its square is at the top-left or at the bottom-left
	        {"hosted-layer-square", 355, newLayout ? 215 : 235, 0xFF0000},
	        {"hosted-layer-other-corner", 355, newLayout ? 235 : 215, 0xFFFFFF},
	};
	checkPixels(title, grab, title, points, sizeof points / sizeof points[0]);
	[window orderOut:nil];
	[window release];
}

int main(void)
{
	@autoreleasepool {
		uint32_t sdk = dyld_get_program_sdk_version();
		newLayout = sdk >= 0x000a0800;
		printf("linked SDK version 0x%x: %s layout\n", sdk, newLayout ? "new" : "old");

		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
		                                               styleMask:NSWindowStyleMaskBorderless
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window setTitle:@"layer-flipped-geometry-sdk-model"];
		[window setBackgroundColor:[NSColor whiteColor]];
		NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)] autorelease];
		[window setContentView:root];
		[root setWantsLayer:YES];

		// A plain and a flipped parent, each with a plain and a flipped child, and a plain grandchild in the flipped child.
		NSView *pp = [[[NSView alloc] initWithFrame:NSMakeRect(10, 20, 200, 100)] autorelease];
		NSView *pc = [[[NSView alloc] initWithFrame:NSMakeRect(5, 10, 50, 30)] autorelease];
		FlippedView *pf = [[[FlippedView alloc] initWithFrame:NSMakeRect(60, 0, 40, 25)] autorelease];
		[root addSubview:pp];
		[pp addSubview:pc];
		[pp addSubview:pf];
		FlippedView *fp = [[[FlippedView alloc] initWithFrame:NSMakeRect(220, 20, 150, 100)] autorelease];
		NSView *fc = [[[NSView alloc] initWithFrame:NSMakeRect(5, 10, 50, 30)] autorelease];
		FlippedView *ff = [[[FlippedView alloc] initWithFrame:NSMakeRect(60, 0, 40, 25)] autorelease];
		NSView *fg = [[[NSView alloc] initWithFrame:NSMakeRect(1, 2, 10, 5)] autorelease];
		[root addSubview:fp];
		[fp addSubview:fc];
		[fp addSubview:ff];
		[ff addSubview:fg];
		for (NSView *v in @[pp, pc, pf, fp, fc, ff, fg])
			[v setWantsLayer:YES];
		[window orderFront:nil];
		spin(1);

		if (newLayout) {
			// Values observed on macOS 26.7.3 and 10.14.4 (SDK 10.14).
			expectLayer("plain in plain", [pp layer], CGRectMake(10, 20, 200, 100), CGPointZero, 0, 0);
			expectLayer("plain in plain parent", [pc layer], CGRectMake(5, 10, 50, 30), CGPointZero, 0, 0);
			expectLayer("flipped in plain", [pf layer], CGRectMake(60, 0, 40, 25), CGPointZero, 1, 1);
			expectLayer("flipped view in a plain view", [fp layer], CGRectMake(220, 20, 150, 100), CGPointZero, 1, 1);
			expectLayer("plain in flipped", [fc layer], CGRectMake(5, 10, 50, 30), CGPointZero, 1, 0);
			expectLayer("flipped in flipped", [ff layer], CGRectMake(60, 0, 40, 25), CGPointZero, 0, 1);
			expectLayer("plain in flipped in flipped", [fg layer], CGRectMake(1, 2, 10, 5), CGPointZero, 1, 0);
		} else {
			// Values observed on macOS 10.14.4 (SDK 10.7): geometryFlipped is never set, the layers in a flipped view are mirrored.
			expectLayer("plain in plain", [pp layer], CGRectMake(10, 20, 200, 100), CGPointZero, 0, 0);
			expectLayer("plain in plain parent", [pc layer], CGRectMake(5, 10, 50, 30), CGPointZero, 0, 0);
			expectLayer("flipped in plain", [pf layer], CGRectMake(60, 0, 40, 25), CGPointZero, 0, 0);
			expectLayer("flipped view in a plain view", [fp layer], CGRectMake(220, 20, 150, 100), CGPointZero, 0, 0);
			expectLayer("plain in flipped", [fc layer], CGRectMake(5, 60, 50, 30), CGPointMake(0, 1), 0, 0);
			expectLayer("flipped in flipped", [ff layer], CGRectMake(60, 75, 40, 25), CGPointMake(0, 1), 0, 0);
			expectLayer("plain in flipped in flipped", [fg layer], CGRectMake(1, 18, 10, 5), CGPointMake(0, 1), 0, 0);
		}

		// Resizing the flipped parent and giving it a bounds origin leaves the sublayers where the views say.
		[fp setFrameSize:NSMakeSize(150, 150)];
		spin(0.3);
		if (newLayout)
			expectLayer("plain in flipped after the parent's resize", [fc layer], CGRectMake(5, 10, 50, 30), CGPointZero, 1, 0);
		else
			expectLayer("plain in flipped after the parent's resize", [fc layer], CGRectMake(5, 110, 50, 30),
			            CGPointMake(0, 1), 0, 0);
		if (newLayout) {
			[fp setBoundsOrigin:NSMakePoint(3, 7)];
			spin(0.3);
			CGRect b = [[fp layer] bounds];
			report(near(b.origin.x, 3) && near(b.origin.y, 7) && near(b.size.height, 150), "flipped parent's bounds origin",
			       "layer bounds {3,7,150,150}");
			expectLayer("plain in flipped, parent with a bounds origin", [fc layer], CGRectMake(5, 10, 50, 30), CGPointZero,
			            1, 0);
			[fp setBoundsOrigin:NSZeroPoint];
		}

		// A view moved to another superview, and the layer of a flipped view detached from any.
		FlippedView *mover = [[[FlippedView alloc] initWithFrame:NSMakeRect(150, 150, 60, 40)] autorelease];
		[mover setWantsLayer:YES];
		if (newLayout)
			expectLayer("detached flipped view", [mover layer], CGRectMake(150, 150, 60, 40), CGPointZero, 1, 1);
		[root addSubview:mover];
		spin(0.3);
		if (newLayout)
			expectLayer("flipped view added to a plain view", [mover layer], CGRectMake(150, 150, 60, 40), CGPointZero, 1, 1);
		[mover removeFromSuperview];
		[fp addSubview:mover];
		spin(0.3);
		if (newLayout)
			expectLayer("flipped view moved to a flipped view", [mover layer], CGRectMake(150, 150, 60, 40), CGPointZero, 0, 1);
		else
			expectLayer("flipped view moved to a flipped view", [mover layer], CGRectMake(150, -40, 60, 40),
			            CGPointMake(0, 1), 0, 0);
		if (newLayout) {
			CALayer *replacement = [CALayer layer];
			[mover setLayer:replacement];
			spin(0.3);
			expectLayer("layer set in place of another one", replacement, CGRectMake(150, 150, 60, 40), CGPointZero, 0, 1);
		}
		[mover removeFromSuperview];

		if (newLayout) {
			// The view owns geometryFlipped of its layer: a value the application gives it is replaced when the view is placed.
			FlippedView *own = [[[FlippedView alloc] initWithFrame:NSMakeRect(20, 150, 60, 40)] autorelease];
			CALayer *custom = [CALayer layer];
			[root addSubview:own];
			[own setLayer:custom];
			[own setWantsLayer:YES];
			spin(0.3);
			expectLayer("custom layer set on a flipped view", custom, CGRectMake(20, 150, 60, 40), CGPointZero, 1, 1);
			[custom setGeometryFlipped:NO];
			[own setFrameOrigin:NSMakePoint(30, 150)];
			spin(0.3);
			expectLayer("geometryFlipped cleared by the application", custom, CGRectMake(30, 150, 60, 40), CGPointZero, 1, 1);
			[own removeFromSuperview];

			// A frame transform is the layer's transform as it is, about the frame origin, under either kind of superview.
			NSView *turned[3] = {pc, fc, ff};
			CGAffineTransform quarter = CGAffineTransformMakeRotation(M_PI_2);
			for (int i = 0; i < 3; i++) {
				char name[64];
				snprintf(name, sizeof name, "frame transform of view %d", i);
				[turned[i] setFrameTransform:quarter];
				spin(0.2);
				CALayer *layer = [turned[i] layer];
				CGAffineTransform t = [layer affineTransform];
				CGPoint p = [layer position];
				BOOL ok = near(t.a, 0) && near(t.b, 1) && near(t.c, -1) && near(t.d, 0) && near(t.tx, 0) && near(t.ty, 0) &&
				          near(p.x, NSMinX([turned[i] frame])) && near(p.y, NSMinY([turned[i] frame])) &&
				          near([layer anchorPoint].x, 0) && near([layer anchorPoint].y, 0);
				report(ok, name, "affine transform {0,1,-1,0,0,0} about the frame origin");
			}

			// The layer's own coordinates are those of the view.
			NSPoint cp = [ff convertPointToLayer:NSMakePoint(5, 10)];
			NSRect cr = [ff convertRectToLayer:NSMakeRect(5, 10, 20, 30)];
			report(near(cp.x, 5) && near(cp.y, 10) && NSEqualRects(cr, NSMakeRect(5, 10, 20, 30)),
			       "convertPointToLayer: and convertRectToLayer: of a flipped view", "values unchanged");
		} else {
			NSPoint cp = [ff convertPointToLayer:NSMakePoint(5, 10)];
			// the flipped view ff is 40 x 25
			report(near(cp.x, 5) && near(cp.y, 15), "convertPointToLayer: of a flipped view", "y mirrored in the bounds (15)");
		}

		// A layer-backed scroll view with a flipped document view and a table, scrolled: every layer follows the rules of
		// the layout from its view's flipping and frame.
		NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(10, 150, 220, 140)] autorelease];
		FlippedView *doc = [[[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 200, 400)] autorelease];
		NSView *docPlain = [[[NSView alloc] initWithFrame:NSMakeRect(5, 5, 50, 20)] autorelease];
		FlippedView *docFlipped = [[[FlippedView alloc] initWithFrame:NSMakeRect(5, 100, 50, 20)] autorelease];
		[doc addSubview:docPlain];
		[doc addSubview:docFlipped];
		[scroll setDocumentView:doc];
		[root addSubview:scroll];
		[scroll setWantsLayer:YES];
		spin(0.5);
		[[scroll contentView] scrollToPoint:NSMakePoint(0, 30)];
		[scroll reflectScrolledClipView:[scroll contentView]];
		spin(0.5);
		if (newLayout) {
			expectTree("scroll view tree", scroll);
			CGRect clipBounds = [[[scroll contentView] layer] bounds];
			report(near(clipBounds.origin.y, 30), "clip view layer follows the scroll", "bounds origin y 30");
			CGPoint docPosition = [[doc layer] position];
			report(near(docPosition.x, 0) && near(docPosition.y, 0), "document layer stays at the frame origin", "{0,0}");
		} else {
			for (NSView *v in @[scroll, [scroll contentView], doc, docPlain, docFlipped])
				if ([[v layer] isGeometryFlipped]) {
					report(NO, "no geometryFlipped in the scroll view tree", "a layer is flipped");
					break;
				}
		}

		[window orderOut:nil];
		[window release];

		const char *grab = getenv("PIXEL_GRAB");
		if (grab == NULL) {
			printf("SKIP pixels: PIXEL_GRAB is not set\n");
		} else {
			// With a layer-backed content view, the flipped view's layer is a sublayer; without one it is the root layer
			// of a native window of its own.
			pixels(grab, "layer-flipped-geometry-sdk-sublayer", YES);
			pixels(grab, "layer-flipped-geometry-sdk-root", NO);
		}
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
