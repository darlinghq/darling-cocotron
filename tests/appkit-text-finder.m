/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * NSTextFinder performs its documented actions on an NSTextFinderClient and shows its find bar in an
 * NSTextFinderBarContainer: find next and previous (they wrap around the ends of the string), the search
 * options on the find pasteboard (case, matching type), replace, replace all (the number of replacements),
 * replace all in the selection, select all, the replace interface that grows the bar. NSTextView is such a
 * client with usesFindBar, and NSScrollView is the container that gives the bar its room.
 * Expected values come from the documentation of NSTextFinder, NSTextFinderClient, NSTextFinderBarContainer
 * and NSScrollView (findBarPosition); nothing here was observed on macOS. What the bar looks like and the
 * find indicator are not tested (the documentation leaves them open).
 *
 * Needs no window; uses the find pasteboard. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

static void setSearch(NSString *string, BOOL ignoreCase, NSTextFinderMatchingType type)
{
	NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSPasteboardNameFind];
	NSDictionary *options = @{ NSTextFinderCaseInsensitiveKey : @(ignoreCase), NSTextFinderMatchingTypeKey : @(type) };

	[pasteboard declareTypes: @[ NSPasteboardTypeString, NSPasteboardTypeTextFinderOptions ] owner: nil];
	[pasteboard setString: string forType: NSPasteboardTypeString];
	[pasteboard setPropertyList: options forType: NSPasteboardTypeTextFinderOptions];
}

static NSTextField *replaceFieldOf(NSView *bar)
{
	for (NSView *view in [bar subviews])
		if ([view isKindOfClass: [NSTextField class]] && ![view isKindOfClass: [NSSearchField class]])
			return (NSTextField *) view;
	return nil;
}

@interface Document : NSObject <NSTextFinderClient> {
@public
	NSMutableString *text;
	NSArray *ranges;
	NSRange scrolledTo;
	NSUInteger replacements;
	NSUInteger didReplace;
	BOOL editable;
}
@end
@implementation Document
- (instancetype) initWithString: (NSString *) string
{
	self = [super init];
	text = [string mutableCopy];
	ranges = [@[ [NSValue valueWithRange: NSMakeRange(0, 0)] ] retain];
	editable = YES;
	return self;
}
- (void) dealloc
{
	[text release];
	[ranges release];
	[super dealloc];
}
- (NSString *) string { return text; }
- (BOOL) isEditable { return editable; }
- (NSRange) firstSelectedRange { return [[ranges objectAtIndex: 0] rangeValue]; }
- (NSArray *) selectedRanges { return ranges; }
- (void) setSelectedRanges: (NSArray *) value
{
	[value retain];
	[ranges release];
	ranges = value;
}
- (void) scrollRangeToVisible: (NSRange) range { scrolledTo = range; }
- (void) replaceCharactersInRange: (NSRange) range withString: (NSString *) string
{
	[text replaceCharactersInRange: range withString: string];
	replacements++;
}
- (void) didReplaceCharacters { didReplace++; }
@end

@interface Container : NSObject <NSTextFinderBarContainer> {
@public
	NSView *bar;
	BOOL visible;
	NSUInteger heightChanges;
}
@end
@implementation Container
- (NSView *) findBarView { return bar; }
- (void) setFindBarView: (NSView *) view
{
	[view retain];
	[bar release];
	bar = view;
}
- (BOOL) isFindBarVisible { return visible; }
- (void) setFindBarVisible: (BOOL) value { visible = value; }
- (void) findBarViewDidChangeHeight { heightChanges++; }
- (void) dealloc
{
	[bar release];
	[super dealloc];
}
@end

static BOOL selectionIs(Document *document, NSUInteger location, NSUInteger length)
{
	return NSEqualRanges([document firstSelectedRange], NSMakeRange(location, length));
}

// "alpha beta Alpha gamma alphabet alpha": alpha at 0, 11 (capital), 23 (inside alphabet) and 32.
static void test_find_next_previous(void)
{
	Document *document = [[Document alloc] initWithString: @"alpha beta Alpha gamma alphabet alpha"];
	NSTextFinder *finder = [[NSTextFinder alloc] init];

	[finder setClient: document];
	setSearch(@"alpha", YES, NSTextFinderMatchingTypeContains);
	expect([finder validateAction: NSTextFinderActionNextMatch], "next match is available with a search string");
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 0, 5), "next from the start selects the first match");
	expect(NSEqualRanges(document->scrolledTo, NSMakeRange(0, 5)), "the match is scrolled to");
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 11, 5), "next: the second match ignores case");
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 23, 5), "next: the third match is inside a longer word");
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 32, 5), "next: the last match");
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 0, 5), "next after the last match wraps to the first");
	[finder performAction: NSTextFinderActionPreviousMatch];
	expect(selectionIs(document, 32, 5), "previous before the first match wraps to the last");
	[finder performAction: NSTextFinderActionPreviousMatch];
	expect(selectionIs(document, 23, 5), "previous selects the match before the selection");

	setSearch(@"alpha", NO, NSTextFinderMatchingTypeContains);
	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(0, 5)] ]];
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 23, 5), "case sensitive: the capital A is skipped");

	setSearch(@"alpha", YES, NSTextFinderMatchingTypeFullWord);
	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(11, 5)] ]];
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 32, 5), "full word: alpha inside alphabet is skipped");
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 0, 5), "full word: wraps to the first");

	setSearch(@"alpha", YES, NSTextFinderMatchingTypeStartsWith);
	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(11, 5)] ]];
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 23, 5), "starts with: alphabet counts");

	setSearch(@"alpha", YES, NSTextFinderMatchingTypeEndsWith);
	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(11, 5)] ]];
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 32, 5), "ends with: alphabet does not count");

	setSearch(@"zzz", YES, NSTextFinderMatchingTypeContains);
	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(11, 5)] ]];
	[finder performAction: NSTextFinderActionNextMatch];
	expect(selectionIs(document, 11, 5), "no match: the selection stays");

	setSearch(@"alpha", YES, NSTextFinderMatchingTypeContains);
	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(0, 5)] ]];
	[finder performAction: NSTextFinderActionSelectAll];
	expect([[document selectedRanges] count] == 4, "select all selects the four matches");
	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(11, 13)] ]];
	[finder performAction: NSTextFinderActionSelectAllInSelection];
	expect([[document selectedRanges] count] == 1 && selectionIs(document, 11, 5), "select all in selection keeps the matches inside it");

	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(14, 8)] ]];
	[finder performAction: NSTextFinderActionSetSearchString];
	expect([[[NSPasteboard pasteboardWithName: NSPasteboardNameFind] stringForType: NSPasteboardTypeString]
	        isEqualToString: [document->text substringWithRange: NSMakeRange(14, 8)]],
	       "set search string takes the selection");

	[finder setClient: nil];
	[finder release];
	[document release];
}

static void test_replace(void)
{
	Document *document = [[Document alloc] initWithString: @"alpha beta Alpha gamma alphabet alpha"];
	Container *container = [[Container alloc] init];
	NSTextFinder *finder = [[NSTextFinder alloc] init];

	[finder setClient: document];
	[finder setFindBarContainer: container];
	setSearch(@"alpha", YES, NSTextFinderMatchingTypeContains);

	expect(![finder validateAction: NSTextFinderActionReplaceAll], "replace all needs the replace interface");
	[finder performAction: NSTextFinderActionShowFindInterface];
	expect(container->bar != nil && container->visible, "show find interface gives the container a bar and shows it");
	expect(![finder validateAction: NSTextFinderActionReplaceAll], "replace all is not available with the replace row hidden");
	[finder performAction: NSTextFinderActionShowReplaceInterface];
	expect(container->heightChanges > 0, "showing the replace row tells the container the bar changed its height");
	NSTextField *replaceField = replaceFieldOf(container->bar);
	expect(replaceField != nil, "the bar has a replace field");
	[replaceField setStringValue: @"X"];

	[finder performAction: NSTextFinderActionReplaceAll];
	expect([document->text isEqualToString: @"X beta X gamma Xbet X"], "replace all replaced every match");
	expect(document->replacements == 4 && document->didReplace == 1, "replace all: four replacements, one did-replace");

	[document->text setString: @"alpha beta Alpha gamma alphabet alpha"];
	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(0, 16)] ]];
	document->replacements = 0;
	[finder performAction: NSTextFinderActionReplaceAllInSelection];
	expect([document->text isEqualToString: @"X beta X gamma alphabet alpha"] && document->replacements == 2,
	       "replace all in selection replaced the two matches inside it");

	[document->text setString: @"alpha beta Alpha gamma alphabet alpha"];
	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(0, 5)] ]];
	[finder performAction: NSTextFinderActionReplace];
	expect([document->text hasPrefix: @"X beta"] && selectionIs(document, 1, 0), "replace replaces the selection and leaves the caret after it");
	[document setSelectedRanges: @[ [NSValue valueWithRange: NSMakeRange(0, 1)] ]];
	[replaceField setStringValue: @"alpha"];
	[finder performAction: NSTextFinderActionReplaceAndFind];
	expect([document->text hasPrefix: @"alpha beta"] && selectionIs(document, 11, 5), "replace and find replaces, then selects the next match");

	document->editable = NO;
	expect(![finder validateAction: NSTextFinderActionReplaceAll], "replace all is not available on a client that is not editable");
	document->editable = YES;

	[finder performAction: NSTextFinderActionHideReplaceInterface];
	expect(![finder validateAction: NSTextFinderActionReplaceAll], "hiding the replace row ends replace all");
	[finder performAction: NSTextFinderActionHideFindInterface];
	expect(!container->visible, "hide find interface hides the bar");

	[finder setClient: nil];
	[finder setFindBarContainer: nil];
	[finder release];
	[container release];
	[document release];
}

static void test_text_view(void)
{
	NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
	NSTextView *view = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: @"" action: NULL keyEquivalent: @""];

	if (![view respondsToSelector: @selector(performTextFinderAction:)] || ![scroll respondsToSelector: @selector(setFindBarVisible:)]) {
		expect(NO, "NSTextView answers performTextFinderAction: and NSScrollView is a find bar container");
		return;
	}
	[view setString: @"alpha beta gamma beta delta"];
	[scroll setDocumentView: view];
	[view setUsesFindBar: YES];
	[scroll setHasVerticalScroller: YES];
	[scroll tile];
	NSRect before = [[scroll contentView] frame];

	[item setTag: NSTextFinderActionShowFindInterface];
	[view performTextFinderAction: item];
	NSView *bar = [scroll findBarView];
	expect([scroll isFindBarVisible] && bar != nil && [bar superview] == scroll, "show find interface shows a find bar in the scroll view");
	NSRect clip = [[scroll contentView] frame];
	CGFloat barHeight = [bar frame].size.height;
	expect(barHeight > 0 && clip.origin.y == before.origin.y + barHeight && clip.size.height == before.size.height - barHeight,
	       "the content gives the bar its room above it");
	expect([bar frame].origin.y == 0 && [bar frame].size.width == [scroll bounds].size.width, "the bar spans the width at the top");

	[scroll setFindBarPosition: NSScrollViewFindBarPositionBelowContent];
	clip = [[scroll contentView] frame];
	expect(clip.origin.y == before.origin.y && clip.size.height == before.size.height - barHeight &&
	       [bar frame].origin.y == NSMaxY([scroll bounds]) - barHeight, "below the content: the bar is at the bottom");
	[scroll setFindBarPosition: NSScrollViewFindBarPositionAboveHorizontalRuler];

	[item setTag: NSTextFinderActionShowReplaceInterface];
	[view performTextFinderAction: item];
	expect([[scroll findBarView] frame].size.height > barHeight && [[scroll contentView] frame].size.height < before.size.height - barHeight,
	       "the replace row makes the bar taller and the content shorter");

	setSearch(@"beta", YES, NSTextFinderMatchingTypeContains);
	[item setTag: NSTextFinderActionNextMatch];
	[view performTextFinderAction: item];
	expect(NSEqualRanges([view selectedRange], NSMakeRange(6, 4)), "next match selects the match in the text view");
	expect(NSEqualRanges([view firstSelectedRange], NSMakeRange(6, 4)), "firstSelectedRange is the selection");
	[view performTextFinderAction: item];
	expect(NSEqualRanges([view selectedRange], NSMakeRange(17, 4)), "next match goes on to the second match");
	[view performTextFinderAction: item];
	expect(NSEqualRanges([view selectedRange], NSMakeRange(6, 4)), "next match wraps");

	[replaceFieldOf([scroll findBarView]) setStringValue: @"BETA"];
	[item setTag: NSTextFinderActionReplaceAll];
	[view performTextFinderAction: item];
	expect([[view string] isEqualToString: @"alpha BETA gamma BETA delta"], "replace all changed the text view's text");

	// The field editor of the bar's search field hands the action to the bar (to the document, not to itself).
	NSTextView *fieldEditor = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 50, 20)];
	[fieldEditor setFieldEditor: YES];
	[fieldEditor setString: @"beta beta"];
	[fieldEditor setNextResponder: [scroll findBarView]];
	[view setSelectedRange: NSMakeRange(0, 0)];
	[item setTag: NSTextFinderActionNextMatch];
	[fieldEditor performTextFinderAction: item];
	expect(NSEqualRanges([view selectedRange], NSMakeRange(6, 4)) && [fieldEditor selectedRange].length == 0,
	       "a field editor under the bar passes next match on to the bar's finder");
	[fieldEditor release];

	[scroll setFindBarPosition: NSScrollViewFindBarPositionAboveContent];
	barHeight = [[scroll findBarView] frame].size.height;
	expect([[scroll findBarView] frame].origin.y == 0 && [[scroll contentView] frame].origin.y == before.origin.y + barHeight,
	       "above the content: the content starts below the bar");
	[scroll setFindBarPosition: NSScrollViewFindBarPositionAboveHorizontalRuler];

	NSRange range;
	expect([view contentViewAtIndex: 0 effectiveCharacterRange: &range] == view && NSEqualRanges(range, NSMakeRange(0, [[view string] length])),
	       "the content view is the text view, over the whole string");
	NSArray *rects = [view rectsForCharacterRange: NSMakeRange(0, 5)];
	expect([rects count] > 0 && [[rects objectAtIndex: 0] rectValue].size.width > 0, "rectsForCharacterRange: answers the rect of the characters");

	[item setTag: NSTextFinderActionHideFindInterface];
	[view performTextFinderAction: item];
	clip = [[scroll contentView] frame];
	expect(![scroll isFindBarVisible] && [bar superview] == nil && clip.origin.y == before.origin.y && clip.size.height == before.size.height,
	       "hide find interface removes the bar and gives the room back");

	[scroll release];
	[view release];
	[item release];
}

// Above the content the bar sits below a table's header.
static void test_above_content_below_header(void)
{
	NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
	NSTableView *table = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
	NSView *bar = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 30)];

	if (![scroll respondsToSelector: @selector(setFindBarVisible:)])
		return;
	[scroll setDocumentView: table];
	[scroll setFindBarPosition: NSScrollViewFindBarPositionAboveContent];
	[scroll setFindBarView: bar];
	[scroll setFindBarVisible: YES];
	CGFloat header = [[table headerView] frame].size.height;
	expect(header > 0 && [bar frame].origin.y == header && [[scroll contentView] frame].origin.y == header + 30,
	       "above the content: the bar is below the table header and the content below the bar");
	[bar release];
	[table release];
	[scroll release];
}

// The bar belongs to the finder of the text view: when the text view goes, the bar goes too.
static void test_bar_goes_with_text_view(void)
{
	NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
	NSTextView *view = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: @"" action: NULL keyEquivalent: @""];

	if (![view respondsToSelector: @selector(performTextFinderAction:)])
		return;
	[scroll setDocumentView: view];
	[view setUsesFindBar: YES];
	[item setTag: NSTextFinderActionShowFindInterface];
	[view performTextFinderAction: item];
	NSView *bar = [[scroll findBarView] retain];
	@autoreleasepool {
		[view release];
		[scroll setDocumentView: nil];
	}
	expect([bar superview] == nil, "the bar leaves with the text view");
	[scroll tile];
	expect([[scroll contentView] frame].origin.y == 0, "the next layout gives the content its room back");
	[bar release];
	[scroll release];
	[item release];
}

int main(void)
{
	@autoreleasepool {
		test_find_next_previous();
		test_replace();
		test_text_view();
		test_above_content_below_header();
		test_bar_goes_with_text_view();
	}
	printf("%s\n", failures ? "FAILED" : "ALL PASSED");
	return failures != 0;
}
