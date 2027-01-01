/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The toolbar of a window with a full-size content view lies over the content: the content view keeps the whole
 * content rectangle and the frame its size when a toolbar comes, goes or changes, and contentLayoutRect, its key-value
 * observers, contentLayoutGuide, the content view's safe area and the automatic content insets of scroll views follow.
 * A window without full-size content gets the toolbar above its content, as before.
 *
 * The heights are those of the QUIRK in NSWindowFullSizeContent.m: measured on macOS 26.7.3 x86_64 as the distance from
 * the top of the frame to the top of contentLayoutRect, for programs built with the macOS 15 and 26 SDKs. The scroll
 * view values are those of the QUIRK in NSScrollView.m, from the same system. This program is built with an older SDK
 * than 26. Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

static void check(BOOL ok, NSString *what)
{
	printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
	failures += !ok;
}

static void checkNumber(CGFloat value, CGFloat expected, NSString *what)
{
	if (value != expected)
		what = [what stringByAppendingFormat:@" (%g, not %g)", value, expected];
	check(value == expected, what);
}

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL)isFlipped { return YES; }
@end

@interface Source : NSObject <NSToolbarDelegate> {
@public
	CGFloat viewHeight; // of an item's own view, 0 for an item with an image
	int layoutRects;
	CGFloat oldHeight, newHeight;
}
@end
@implementation Source
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
	return [NSArray arrayWithObjects:@"one", NSToolbarFlexibleSpaceItemIdentifier, @"two", nil];
}
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar { return [self toolbarDefaultItemIdentifiers:toolbar]; }
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier willBeInsertedIntoToolbar:(BOOL)flag
{
	NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:identifier] autorelease];
	[item setLabel:identifier];
	if (viewHeight > 0)
		[item setView:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 60, viewHeight)] autorelease]];
	else
		[item setImage:[NSImage imageNamed:NSImageNameActionTemplate]];
	if (viewHeight > 0) {
		[item setMinSize:NSMakeSize(60, viewHeight)];
		[item setMaxSize:NSMakeSize(60, viewHeight)];
	}
	[item setTarget:self];
	[item setAction:@selector(act:)];
	return item;
}
- (void)act:(id)sender {}
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
	layoutRects++;
	oldHeight = NSHeight([[change objectForKey:NSKeyValueChangeOldKey] rectValue]);
	newHeight = NSHeight([[change objectForKey:NSKeyValueChangeNewKey] rectValue]);
}
@end

static Source *source;

static NSWindow *makeWindow(BOOL fullSize)
{
	NSWindow *window = [[NSWindow alloc]
		initWithContentRect:NSMakeRect(200, 200, 600, 400)
		          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
		                    NSWindowStyleMaskResizable | (fullSize ? NSWindowStyleMaskFullSizeContentView : 0)
		            backing:NSBackingStoreBuffered
		              defer:YES];
	[window setReleasedWhenClosed:NO];
	[window setTitle:@"full-size-content"];
	return window;
}

static NSToolbar *makeToolbar(NSToolbarDisplayMode mode)
{
	static int number;
	NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier:[NSString stringWithFormat:@"t%d", number++]] autorelease];
	[toolbar setDelegate:source];
	[toolbar setDisplayMode:mode];
	return toolbar;
}

// How much of the content view the title bar and toolbar cover. A title bar that is not part of the frame counts
// neither here nor on macOS, where the frame has it.
static CGFloat covered(NSWindow *window)
{
	NSView *content = [window contentView];
	return NSMaxY([content convertRect:[content bounds] toView:nil]) - NSMaxY([window contentLayoutRect]);
}

static NSView *toolbarView(NSWindow *window)
{
	for (NSView *view in [[[window contentView] superview] subviews])
		if ([NSStringFromClass([view class]) isEqual:@"NSToolbarView"])
			return view;
	return nil;
}

static void spin(double seconds)
{
	NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
	NSEvent *event;
	while ((event = [NSApp nextEventMatchingMask:NSAnyEventMask untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES]))
		[NSApp sendEvent:event];
}

static void testHeights(void)
{
	struct {
		const char *name;
		NSWindowToolbarStyle style;
		BOOL hiddenTitle;
		CGFloat viewHeight, icons, labels;
	} cases[] = {
		{"automatic", NSWindowToolbarStyleAutomatic, NO, 0, 52, 52},
		{"automatic, hidden title", NSWindowToolbarStyleAutomatic, YES, 0, 38, 38},
		{"unified", NSWindowToolbarStyleUnified, NO, 0, 52, 52},
		{"unified, hidden title", NSWindowToolbarStyleUnified, YES, 0, 52, 52},
		{"unified, 60 point views", NSWindowToolbarStyleUnified, NO, 60, 52, 52},
		{"compact", NSWindowToolbarStyleUnifiedCompact, NO, 0, 38, 38},
		{"preference", NSWindowToolbarStylePreference, NO, 0, 80, 80},
		{"expanded", NSWindowToolbarStyleExpanded, NO, 0, 56, 70},
		{"expanded, 60 point views", NSWindowToolbarStyleExpanded, NO, 60, 108, 0},
		{"expanded, 90 point views", NSWindowToolbarStyleExpanded, NO, 90, 138, 0},
	};
	for (size_t i = 0; i < sizeof(cases) / sizeof(*cases); i++) {
		for (int labels = 0; labels < 2; labels++) {
			CGFloat expected = labels ? cases[i].labels : cases[i].icons;
			if (expected == 0)
				continue;
			NSString *name = [NSString stringWithFormat:@"%s, %s", cases[i].name, labels ? "labels" : "icons only"];
			NSWindow *window = makeWindow(YES);
			NSRect frame = [window frame], content = [[window contentView] frame];
			source->viewHeight = cases[i].viewHeight;
			[window setToolbarStyle:cases[i].style];
			[window setTitleVisibility:cases[i].hiddenTitle ? NSWindowTitleHidden : NSWindowTitleVisible];
			[window setToolbar:makeToolbar(labels ? NSToolbarDisplayModeIconAndLabel : NSToolbarDisplayModeIconOnly)];
			checkNumber(covered(window), expected, [name stringByAppendingString:@": covers"]);
			checkNumber([[window contentView] safeAreaInsets].top, expected, [name stringByAppendingString:@": safe area"]);
			check(NSEqualRects([window frame], frame) && NSEqualRects([[window contentView] frame], content),
			      [name stringByAppendingString:@": the frame and the content view keep their sizes"]);
			NSRect rect = [window contentRectForFrameRect:[window frame]];
			check(NSEqualRects([window frameRectForContentRect:rect], [window frame]),
			      [name stringByAppendingString:@": the content and frame rectangles convert into each other"]);
			[window release];
		}
	}
	source->viewHeight = 0;
}

static void testChanges(void)
{
	NSWindow *window = makeWindow(YES);
	NSView *content = [window contentView];
	NSRect frame = [window frame];
	[window setToolbarStyle:NSWindowToolbarStyleUnified];
	NSLayoutGuide *guide = [window contentLayoutGuide];
	NSView *follower = [[[NSView alloc] init] autorelease];
	[follower setTranslatesAutoresizingMaskIntoConstraints:NO];
	[content addSubview:follower];
	[NSLayoutConstraint activateConstraints:[NSArray arrayWithObjects:
		[[follower topAnchor] constraintEqualToAnchor:[guide topAnchor]],
		[[follower bottomAnchor] constraintEqualToAnchor:[guide bottomAnchor]],
		[[follower leadingAnchor] constraintEqualToAnchor:[guide leadingAnchor]],
		[[follower widthAnchor] constraintEqualToConstant:10], nil]];
	[window layoutIfNeeded];
	CGFloat bare = covered(window), height = NSHeight([window contentLayoutRect]) + bare;
	checkNumber(NSHeight([follower frame]), height - bare, @"the layout guide without a toolbar");

	[window addObserver:source forKeyPath:@"contentLayoutRect"
	            options:NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context:NULL];
	NSToolbar *toolbar = makeToolbar(NSToolbarDisplayModeIconOnly);
	[window setToolbar:toolbar];
	check(source->layoutRects >= 1 && source->oldHeight == height - bare && source->newHeight == height - 52,
	      @"observers of contentLayoutRect hear of the toolbar, with the old and new values");
	[window layoutIfNeeded];
	checkNumber(NSHeight([follower frame]), height - 52, @"the layout guide leaves the toolbar out");

	source->layoutRects = 0;
	[window setToolbarStyle:NSWindowToolbarStyleUnified];
	[toolbar setVisible:YES];
	checkNumber(source->layoutRects, 0, @"observers hear nothing when nothing changes");
	[window setToolbarStyle:NSWindowToolbarStyleUnifiedCompact];
	checkNumber(covered(window), 38, @"changed to compact: covers");
	checkNumber([toolbar displayMode], NSToolbarDisplayModeIconOnly, @"a compact toolbar shows icons only");
	check(source->layoutRects >= 1 && source->newHeight == height - 38, @"observers hear of the style");
	[window setToolbarStyle:NSWindowToolbarStyleAutomatic];
	checkNumber(covered(window), 52, @"changed to automatic: covers");
	[window setTitleVisibility:NSWindowTitleHidden];
	checkNumber(covered(window), 38, @"title hidden, automatic style: covers");
	[window setTitleVisibility:NSWindowTitleVisible];
	checkNumber(covered(window), 52, @"title shown again: covers");

	source->layoutRects = 0;
	[toolbar setVisible:NO];
	checkNumber(covered(window), bare, @"a hidden toolbar covers nothing");
	check(source->layoutRects >= 1 && source->newHeight == height - bare, @"observers hear that the toolbar is hidden");
	[toolbar setVisible:YES];
	checkNumber(covered(window), 52, @"shown again: covers");

	source->layoutRects = 0;
	[window setFrame:NSInsetRect(frame, 0, 20) display:NO];
	check(source->layoutRects >= 1 && source->newHeight == height - 52 - 40, @"observers hear of a new window size");
	[window setFrame:frame display:NO];

	[window setToolbar:nil];
	checkNumber(covered(window), bare, @"without its toolbar again: covers");
	check(NSEqualRects([window frame], frame), @"the frame is the first one after all of this");
	[window removeObserver:source forKeyPath:@"contentLayoutRect"];

	NSView *other = [[[NSView alloc] init] autorelease];
	[window setToolbar:toolbar];
	[window setContentView:other];
	checkNumber(covered(window), 52, @"another content view: covered");
	NSArray *siblings = [[other superview] subviews];
	if (toolbarView(window) != nil) // Darling's own structure
		check([siblings indexOfObjectIdenticalTo:toolbarView(window)] > [siblings indexOfObjectIdenticalTo:other],
		      @"the toolbar stays in front of another content view");
	[window release];
}

static NSScrollView *addScrollView(NSWindow *window, NSRect frame, Class documentClass)
{
	NSScrollView *view = [[[NSScrollView alloc] initWithFrame:frame] autorelease];
	[view setHasVerticalScroller:YES];
	[view setScrollerStyle:NSScrollerStyleLegacy];
	[view setDocumentView:[[[documentClass alloc] initWithFrame:NSMakeRect(0, 0, 100, 2000)] autorelease]];
	[[window contentView] addSubview:view];
	return view;
}

// The document's point at the lower edge of the toolbar, from the top of the document.
static CGFloat firstVisible(NSScrollView *view)
{
	return NSMinY([[view contentView] bounds]) + [view contentInsets].top;
}

static void test_quirk_scroll_view_automatic_insets(void)
{
	NSWindow *window = makeWindow(YES);
	NSToolbar *toolbar = makeToolbar(NSToolbarDisplayModeIconOnly);
	[window setToolbarStyle:NSWindowToolbarStyleUnified];
	CGFloat height = NSHeight([[window contentView] bounds]);
	NSScrollView *full = addScrollView(window, NSMakeRect(0, 0, 100, height), [FlippedView class]);
	NSScrollView *lower = addScrollView(window, NSMakeRect(100, 0, 100, height - 20), [FlippedView class]);
	NSScrollView *below = addScrollView(window, NSMakeRect(200, 0, 100, height - 100), [FlippedView class]);
	NSScrollView *manual = addScrollView(window, NSMakeRect(300, 0, 100, height), [FlippedView class]);
	[manual setAutomaticallyAdjustsContentInsets:NO];
	CGFloat bare = covered(window);
	[window setToolbar:toolbar];
	[window layoutIfNeeded];

	checkNumber([full contentInsets].top, 52, @"scroll view up to the top: content inset");
	checkNumber(NSMinY([[full contentView] bounds]), -52, @"its document starts below the toolbar");
	checkNumber(NSHeight([[full contentView] frame]), height, @"its clip view reaches under the toolbar");
	checkNumber(NSMinY([[full verticalScroller] frame]), 52, @"its scroller starts below the toolbar");
	checkNumber([lower contentInsets].top, 32, @"scroll view 20 points lower: content inset");
	checkNumber([below contentInsets].top, 0, @"scroll view below the toolbar: content inset");
	checkNumber([manual contentInsets].top, 0, @"without automatic insets: content inset");
	checkNumber(NSMinY([[manual contentView] bounds]), 0, @"without automatic insets: not moved");

	[[full contentView] scrollToPoint:NSMakePoint(0, 500)];
	[full reflectScrolledClipView:[full contentView]];
	[toolbar setVisible:NO];
	[window layoutIfNeeded];
	checkNumber([full contentInsets].top, bare, @"toolbar hidden: content inset");
	checkNumber(firstVisible(full), 552, @"a scrolled document keeps its place below the toolbar");
	[toolbar setVisible:YES];
	[window layoutIfNeeded];
	checkNumber(firstVisible(full), 552, @"and when the toolbar is shown again");
	[full setFrameSize:NSMakeSize(100, height - 60)];
	[window layoutIfNeeded];
	checkNumber([full contentInsets].top, 0, @"moved below the toolbar: content inset");
	[window release];
}

static void testOrdinaryWindow(void)
{
	NSWindow *window = makeWindow(NO);
	NSSize content = [[window contentView] frame].size;
	NSScrollView *view = addScrollView(window, [[window contentView] bounds], [FlippedView class]);
	[window setToolbar:makeToolbar(NSToolbarDisplayModeIconOnly)];
	[window layoutIfNeeded];
	check(NSEqualSizes([[window contentView] frame].size, content), @"an ordinary window grows by its toolbar");
	checkNumber(covered(window), 0, @"which covers none of the content");
	checkNumber([[window contentView] safeAreaInsets].top, 0, @"ordinary window: safe area");
	checkNumber([view contentInsets].top, 0, @"ordinary window: content inset of a scroll view");
	[window release];
}

static void testTransparentTitlebar(void)
{
	NSWindow *window = makeWindow(YES);
	[window setTitlebarAppearsTransparent:YES];
	checkNumber([[window contentView] safeAreaInsets].top, 28, @"transparent title bar alone: safe area");
	[window setToolbarStyle:NSWindowToolbarStyleUnified];
	[window setToolbar:makeToolbar(NSToolbarDisplayModeIconOnly)];
	checkNumber([[window contentView] safeAreaInsets].top, 52, @"transparent title bar and toolbar: safe area");
	[window makeKeyAndOrderFront:nil];
	spin(0.3);
	NSButton *zoom = [window standardWindowButton:NSWindowZoomButton];
	NSRect button = [zoom convertRect:[zoom bounds] toView:nil];
	check(NSMinY(button) >= NSMaxY([window contentLayoutRect]), @"the window buttons are in the title bar area");
	for (NSToolbarItem *item in [[window toolbar] visibleItems]) {
		if (![[item itemIdentifier] isEqual:@"one"] || toolbarView(window) == nil)
			continue;
		// Darling's own structure: the item views are the toolbar view's subviews, in order.
		NSView *first = [[toolbarView(window) subviews] objectAtIndex:0];
		check(NSMinX([first convertRect:[first bounds] toView:nil]) >= NSMaxX(button),
		      @"the first toolbar item is beside the window buttons");
	}
	[window close];
	[window release];
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		source = [[Source alloc] init];
		testHeights();
		testChanges();
		test_quirk_scroll_view_automatic_insets();
		testOrdinaryWindow();
		testTransparentTitlebar();
	}
	printf("%s\n", failures ? "FAILED" : "ALL PASSED");
	return failures != 0;
}
