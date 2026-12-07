/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A view-based NSOutlineView whose cell views are an NSTableCellView subclass that has no textField: the label is a
 * plain subview. The data source answers each question with a new object for the same item (items that are equal, as
 * a bridged value type is), and the cell views come from the reuse queue (makeViewWithIdentifier:owner:) once the
 * table gave them up.
 *
 * Application cell views place their label in -viewWillDraw, from the frames they were made with (none), not with
 * constraints: the label of such a cell view is drawn, with a frame that has a size, when its row is first shown,
 * again after -reloadData, after an item is expanded, and when the row is scrolled into view. NSView documents that
 * in response to a display method the view recurses down the view hierarchy sending -viewWillDraw to the views
 * involved, for such a placement of subviews; the table makes its row views and cell views while it draws, so it
 * has to send it to the ones it makes before they are drawn. The labels placed with constraints or an autoresizing
 * mask are drawn too.
 *
 * The window is displayed with -displayIfNeeded, the display the run loop makes at the end of an event (it sends
 * -viewWillDraw down the hierarchy).
 *
 * Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;

typedef enum { PlacedByConstraints, PlacedByAutoresizing, PlacedInViewWillDraw } Placement;
static Placement placement;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

static void spin(NSTimeInterval seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

// An item identified by its name: equal items are different objects.
@interface Item : NSObject {
@public
	NSString *name;
	BOOL expandable;
}
+ (Item *)named:(NSString *)name expandable:(BOOL)expandable;
@end
@implementation Item
+ (Item *)named:(NSString *)name expandable:(BOOL)expandable
{
	Item *item = [[[Item alloc] init] autorelease];
	item->name = [name copy];
	item->expandable = expandable;
	return item;
}
- (void)dealloc
{
	[name release];
	[super dealloc];
}
- (BOOL)isEqual:(id)other
{
	return [other isKindOfClass:[Item class]] && [((Item *) other)->name isEqual:name];
}
- (NSUInteger)hash
{
	return [name hash];
}
@end

// The label of a cell view: counts its drawing, with the size it had.
@interface LabelField : NSTextField {
@public
	int draws;
	NSRect lastFrame;
}
@end
@implementation LabelField
- (void)drawRect:(NSRect)rect
{
	draws++;
	lastFrame = [self frame];
	[super drawRect:rect];
}
@end

@interface ProjectCellView : NSTableCellView {
@public
	LabelField *label;
}
@end
@implementation ProjectCellView
- (id)initWithFrame:(NSRect)frame
{
	if ((self = [super initWithFrame:frame])) {
		label = [[[LabelField alloc] initWithFrame:placement == PlacedInViewWillDraw ? NSZeroRect : NSMakeRect(4, 0, 100, 17)] autorelease];
		[label setBordered:NO];
		[label setEditable:NO];
		[label setDrawsBackground:NO];
		[label setStringValue:@"(empty)"];
		[self addSubview:label];
		if (placement == PlacedByConstraints) {
			[label setTranslatesAutoresizingMaskIntoConstraints:NO];
			[self addConstraint:[NSLayoutConstraint constraintWithItem:label attribute:NSLayoutAttributeLeading
			                                                 relatedBy:NSLayoutRelationEqual toItem:self
			                                                 attribute:NSLayoutAttributeLeading multiplier:1 constant:4]];
			[self addConstraint:[NSLayoutConstraint constraintWithItem:label attribute:NSLayoutAttributeTrailing
			                                                 relatedBy:NSLayoutRelationEqual toItem:self
			                                                 attribute:NSLayoutAttributeTrailing multiplier:1 constant:-4]];
			[self addConstraint:[NSLayoutConstraint constraintWithItem:label attribute:NSLayoutAttributeCenterY
			                                                 relatedBy:NSLayoutRelationEqual toItem:self
			                                                 attribute:NSLayoutAttributeCenterY multiplier:1 constant:0]];
		} else if (placement == PlacedByAutoresizing) {
			[label setAutoresizingMask:NSViewWidthSizable];
		} else {
			[self setAutoresizesSubviews:NO];
		}
	}
	return self;
}
- (void)viewWillDraw
{
	if (placement == PlacedInViewWillDraw)
		[label setFrame:NSInsetRect([self bounds], 4, 1)];
	[super viewWillDraw];
}
// As an application's cell view does: it shows the item it is given.
- (void)setObjectValue:(id)value
{
	[super setObjectValue:value];
	[label setStringValue:[value isKindOfClass:[Item class]] ? ((Item *) value)->name : @"(none)"];
}
@end

@interface Source : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
	NSInteger plainRows; // when not 0, this many top-level items without children
}
@end
@implementation Source
- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
	if (item == nil)
		return plainRows ? plainRows : 1;
	return ((Item *) item)->expandable ? 2 : 0;
}
- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item
{
	if (item == nil)
		return plainRows ? [Item named:[NSString stringWithFormat:@"row %ld", (long) index] expandable:NO]
		                 : [Item named:@"Project" expandable:YES];
	return [Item named:index ? @"b.swift" : @"a.swift" expandable:NO];
}
- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
	return ((Item *) item)->expandable;
}
- (NSView *)outlineView:(NSOutlineView *)outlineView viewForTableColumn:(NSTableColumn *)column item:(id)item
{
	ProjectCellView *view = [outlineView makeViewWithIdentifier:@"cell" owner:self];
	if (view == nil) {
		view = [[[ProjectCellView alloc] initWithFrame:placement == PlacedInViewWillDraw ? NSZeroRect : NSMakeRect(0, 0, 100, 17)] autorelease];
		[view setIdentifier:@"cell"];
	}
	[view setObjectValue:item];
	return view;
}
@end

// The label of a row's cell view when it has one.
static LabelField *labelAtRow(NSOutlineView *outline, NSInteger row)
{
	ProjectCellView *view = (ProjectCellView *) [outline viewAtColumn:0 row:row makeIfNecessary:NO];
	return [view isKindOfClass:[ProjectCellView class]] ? view->label : nil;
}

// The rows of the range have a cell view with a drawn label that has a size and shows the item of its row.
static void checkLabels(NSOutlineView *outline, NSRange rows, const char *when)
{
	char what[240];

	for (NSInteger row = rows.location; row < (NSInteger) NSMaxRange(rows) && row < [outline numberOfRows]; row++) {
		LabelField *label = labelAtRow(outline, row);
		NSString *expected = ((Item *) [outline itemAtRow:row])->name;

		snprintf(what, sizeof what, "%s: row %ld has a cell view with its label", when, (long) row);
		expect(label != nil, what);
		if (label == nil)
			continue;
		snprintf(what, sizeof what, "%s: row %ld label '%s' was drawn (%d times) with a size (last frame %s)", when,
		         (long) row, [[label stringValue] UTF8String], label->draws,
		         [NSStringFromRect(label->lastFrame) UTF8String]);
		expect([[label stringValue] isEqual:expected] && label->draws > 0 && label->lastFrame.size.width > 20 &&
		           label->lastFrame.size.height > 5,
		       what);
		if (placement == PlacedInViewWillDraw) {
			// a cell view reused for a row of another indentation is placed again for its new width
			NSRect inset = NSInsetRect([[label superview] bounds], 4, 1);
			snprintf(what, sizeof what, "%s: row %ld label frame %s is the cell view's bounds inset by 4 and 1", when,
			         (long) row, [NSStringFromRect(label->lastFrame) UTF8String]);
			expect(NSEqualRects(label->lastFrame, inset), what);
		}
	}
}

static void resetDraws(NSOutlineView *outline)
{
	for (NSInteger row = 0; row < [outline numberOfRows]; row++)
		if (labelAtRow(outline, row) != nil)
			labelAtRow(outline, row)->draws = 0;
}

// Dark pixels in the area of a row right of the disclosure triangle, in the picture of the outline view.
static int darkPixelsInRow(NSOutlineView *outline, NSInteger row)
{
	NSRect rowRect = [outline rectOfRow:row];
	NSRect area = NSMakeRect(NSMinX(rowRect) + 20, NSMinY(rowRect), 150, NSHeight(rowRect));
	NSBitmapImageRep *rep = [outline bitmapImageRepForCachingDisplayInRect:area];
	int dark = 0;

	[outline cacheDisplayInRect:area toBitmapImageRep:rep];
	for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
		for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
			NSColor *color = [[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace genericRGBColorSpace]];
			if ([color redComponent] + [color greenComponent] + [color blueComponent] < 1.2)
				dark++;
		}
	return dark;
}

static NSOutlineView *makeOutline(NSWindow *window, Source *source, NSScrollView **scrollOut)
{
	NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 320, 200)] autorelease];
	NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
	NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];

	[column setWidth:300];
	[outline addTableColumn:column];
	[outline setOutlineTableColumn:column];
	[outline setHeaderView:nil];
	[outline setDelegate:source];
	[outline setDataSource:source];
	[scroll setDocumentView:outline];
	[[window contentView] addSubview:scroll];
	*scrollOut = scroll;
	return outline;
}

static NSWindow *makeWindow(void)
{
	return [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 320, 200)
	                                   styleMask:NSWindowStyleMaskTitled
	                                     backing:NSBackingStoreBuffered
	                                       defer:NO];
}

static void run(Placement kind, const char *kindName)
{
	char what[240];

	placement = kind;
	printf("== label placed %s\n", kindName);
	@autoreleasepool {
		NSWindow *window = makeWindow();
		NSScrollView *scroll;
		Source *source = [[[Source alloc] init] autorelease];
		NSOutlineView *outline = makeOutline(window, source, &scroll);

		[window orderFront:nil];
		[window displayIfNeeded];
		spin(0.7);
		checkLabels(outline, NSMakeRange(0, 1), "first display");
		expect(darkPixelsInRow(outline, 0) > 10, "first display: the first row's label has dark pixels in the picture");

		[outline expandItem:[outline itemAtRow:0]];
		[window displayIfNeeded];
		spin(0.7);
		expect([outline numberOfRows] == 3, "after expanding: 3 rows");
		checkLabels(outline, NSMakeRange(0, 3), "after expanding");
		expect(darkPixelsInRow(outline, 2) > 10, "after expanding: the last row's label has dark pixels in the picture");

		resetDraws(outline);
		[outline reloadData];
		if ([outline numberOfRows] == 1) // the table does not match the new equal items: expand again
			[outline expandItem:[outline itemAtRow:0]];
		[window displayIfNeeded];
		spin(0.7);
		snprintf(what, sizeof what, "after reloadData: %ld rows", (long) [outline numberOfRows]);
		expect([outline numberOfRows] == 3, what);
		checkLabels(outline, NSMakeRange(0, 3), "after reloadData");
		expect(darkPixelsInRow(outline, 1) > 10, "after reloadData: the second row's label has dark pixels in the picture");

		[outline collapseItem:[outline itemAtRow:0]];
		[window displayIfNeeded];
		spin(0.5);
		[outline expandItem:[outline itemAtRow:0]];
		[window displayIfNeeded];
		spin(0.7);
		checkLabels(outline, NSMakeRange(0, 3), "after collapsing and expanding");

		[window orderOut:nil];
		[window release];
	}

	@autoreleasepool {
		NSWindow *window = makeWindow();
		NSScrollView *scroll;
		Source *source = [[[Source alloc] init] autorelease];
		NSOutlineView *outline;

		source->plainRows = 60;
		outline = makeOutline(window, source, &scroll);
		[window orderFront:nil];
		[window displayIfNeeded];
		spin(0.7);
		[outline scrollRowToVisible:59];
		[window displayIfNeeded];
		spin(0.7);
		NSRange shown = [outline rowsInRect:[outline visibleRect]];
		snprintf(what, sizeof what, "scrolled to the end: rows %lu..%lu are visible", (unsigned long) shown.location,
		         (unsigned long) NSMaxRange(shown) - 1);
		expect(shown.location > 40 && NSMaxRange(shown) == 60, what);
		checkLabels(outline, shown, "scrolled to the end");
		[window orderOut:nil];
		[window release];
	}
}

// A plain view-based table whose rows keep their row views while the cell views of rows are reloaded
// (-reloadDataForRowIndexes:columnIndexes:), so the cell views are made for a row view that exists.
@interface TableSource : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@end
@implementation TableSource
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
	return 3;
}
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	ProjectCellView *view = [tableView makeViewWithIdentifier:@"cell" owner:self];
	if (view == nil) {
		view = [[[ProjectCellView alloc] initWithFrame:NSZeroRect] autorelease];
		[view setIdentifier:@"cell"];
	}
	[view setObjectValue:[Item named:[NSString stringWithFormat:@"item %ld", (long) row] expandable:NO]];
	return view;
}
@end

static void runTable(void)
{
	printf("== label placed in viewWillDraw, cell views of a table's rows reloaded\n");
	placement = PlacedInViewWillDraw;
	@autoreleasepool {
		NSWindow *window = makeWindow();
		NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 320, 200)] autorelease];
		NSTableView *table = [[[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
		NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
		TableSource *source = [[[TableSource alloc] init] autorelease];

		[column setWidth:300];
		[table addTableColumn:column];
		[table setHeaderView:nil];
		[table setDelegate:source];
		[table setDataSource:source];
		[scroll setDocumentView:table];
		[[window contentView] addSubview:scroll];
		[window orderFront:nil];
		[window displayIfNeeded];
		spin(0.7);
		for (NSInteger row = 0; row < 3; row++) {
			ProjectCellView *view = [table viewAtColumn:0 row:row makeIfNecessary:NO];
			char what[200];
			snprintf(what, sizeof what, "table, first display: row %ld label drawn with a size (%s)", (long) row,
			         [NSStringFromRect(view->label->lastFrame) UTF8String]);
			expect(view->label->draws > 0 && view->label->lastFrame.size.width > 20, what);
		}

		NSMutableArray *old = [NSMutableArray array];
		for (NSInteger row = 0; row < 3; row++)
			[old addObject:[table viewAtColumn:0 row:row makeIfNecessary:NO]];
		[table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 3)]
		                 columnIndexes:[NSIndexSet indexSetWithIndex:0]];
		[window displayIfNeeded];
		spin(0.7);
		for (NSInteger row = 0; row < 3; row++) {
			ProjectCellView *view = [table viewAtColumn:0 row:row makeIfNecessary:NO];
			char what[200];
			snprintf(what, sizeof what, "table, after reloadDataForRowIndexes: row %ld label '%s' placed (%s)", (long) row,
			         [[view->label stringValue] UTF8String], [NSStringFromRect([view->label frame]) UTF8String]);
			expect(view != nil && NSEqualRects([view->label frame], NSInsetRect([view bounds], 4, 1)) &&
			           [[view->label stringValue] isEqual:[NSString stringWithFormat:@"item %ld", (long) row]],
			       what);
		}
		[window orderOut:nil];
		[window release];
	}
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		run(PlacedInViewWillDraw, "in viewWillDraw from a zero frame");
		run(PlacedByConstraints, "with constraints");
		run(PlacedByAutoresizing, "with an autoresizing mask");
		runTable();
	}
	printf("%s\n", failures ? "FAILED" : "ALL PASSED");
	return failures ? 1 : 0;
}
