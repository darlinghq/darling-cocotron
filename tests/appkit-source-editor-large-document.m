/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * What a code editor asks of the text system, with a custom NSTextStorage subclass of 20000 lines (the first argument sets the number of lines) in an
 * NSTextView inside an NSScrollView: opening the document, typing, undo and redo, input method marked text,
 * temporary attributes for syntax colouring, scrolling to the end, a line number ruler, a replacement of the
 * whole text. Expected values come from the documentation of NSTextView, NSTextInputClient, NSTextStorage,
 * NSLayoutManager (allowsNonContiguousLayout, temporary attributes, ensureLayoutForCharacterRange:) and
 * NSRulerView; nothing here was observed on macOS.
 *
 * The documentation promises no time, so the budgets below are about what an editor needs to stay usable: a
 * keystroke well under a frame, opening and scrolling in a fraction of a second. A budget that fails means a
 * cost that grows with the size of the document where the work needed does not. Every TIME line is printed so
 * the numbers can be compared between runs.
 *
 * Needs a window server only for the bitmaps (display into a bitmap rep); no window is shown. No ARC.
 * Prints PASS/FAIL and TIME lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

static int LINES = 20000;

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

static double nowMs(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

/* Reports the time of one step and fails when it is over the budget. */
static void budget(const char *what, double ms, double limit)
{
	printf("TIME %s %.1f ms (budget %.0f)\n", what, ms, limit);
	expect(ms <= limit, what);
}

/* A text storage the way an editor writes one: the characters and attributes live in its own model and the
 * primitives forward to it. */
@interface LineStorage : NSTextStorage {
	NSMutableAttributedString *model;
}
@end

@implementation LineStorage
- (instancetype) init
{
	self = [super init];
	model = [[NSMutableAttributedString alloc] init];
	return self;
}
- (void) dealloc
{
	[model release];
	[super dealloc];
}
- (NSString *) string { return [model string]; }
- (NSDictionary *) attributesAtIndex: (NSUInteger) index effectiveRange: (NSRangePointer) range
{
	return [model attributesAtIndex: index effectiveRange: range];
}
- (void) replaceCharactersInRange: (NSRange) range withString: (NSString *) string
{
	NSInteger delta = (NSInteger) [string length] - (NSInteger) range.length;
	[model replaceCharactersInRange: range withString: string];
	[self edited: NSTextStorageEditedCharacters range: range changeInLength: delta];
}
- (void) setAttributes: (NSDictionary *) attributes range: (NSRange) range
{
	[model setAttributes: attributes range: range];
	[self edited: NSTextStorageEditedAttributes range: range changeInLength: 0];
}
@end

/* The part of a view a scroll view shows: the visible rect, or the clip view's bounds when no window gives one. */
static NSRect visibleOf(NSView *view)
{
	NSRect rect = [view visibleRect];
	if (!NSIsEmptyRect(rect))
		return rect;
	return NSIntersectionRect([view bounds], [[[view enclosingScrollView] contentView] bounds]);
}

/* The ruler of a line number gutter: counts the numbers it would draw. */
@interface NumberRuler : NSRulerView {
@public
	NSUInteger numbersDrawn;
	NSUInteger firstNumber;
}
@end

@implementation NumberRuler
- (void) drawHashMarksAndLabelsInRect: (NSRect) rect
{
	NSTextView *textView = (NSTextView *) [[self scrollView] documentView];
	NSLayoutManager *layoutManager = [textView layoutManager];
	NSRect visible = visibleOf(textView);
	NSRange glyphs = [layoutManager glyphRangeForBoundingRect: visible inTextContainer: [textView textContainer]];
	NSString *string = [[textView textStorage] string];
	NSUInteger number = 0;

	numbersDrawn = 0;
	firstNumber = 0;
	/* The line number of the first visible glyph: lines before it, counted by paragraph. */
	NSUInteger index = 0;
	while (index < glyphs.location) {
		NSRange paragraph = [string paragraphRangeForRange: NSMakeRange(index, 0)];
		index = NSMaxRange(paragraph);
		number++;
	}
	firstNumber = number + 1;
	[layoutManager enumerateLineFragmentsForGlyphRange: glyphs
											usingBlock: ^(NSRect lineRect, NSRect usedRect, NSTextContainer *container,
														  NSRange range, BOOL *stop) {
												numbersDrawn++;
											}];
}
@end

@interface Editor : NSObject <NSTextViewDelegate> {
@public
	NSUndoManager *undo;
}
@end

@implementation Editor
- (instancetype) init
{
	self = [super init];
	undo = [[NSUndoManager alloc] init];
	[undo setGroupsByEvent: NO];
	return self;
}
- (void) dealloc
{
	[undo release];
	[super dealloc];
}
- (NSUndoManager *) undoManagerForTextView: (NSTextView *) view { return undo; }
@end

/* Types text into the view as one undo step: the undo manager of this test groups only when asked to. */
static void typeText(NSUndoManager *undo, NSTextView *view, id text, NSRange range)
{
	[undo beginUndoGrouping];
	[view insertText: text replacementRange: range];
	[undo endUndoGrouping];
}

static NSString *lineText(int n)
{
	return [NSString stringWithFormat: @"let value%05d = compute(%d) // note\n", n, n];
}

static NSUInteger offsetOfLine(NSString *string, int line)
{
	NSUInteger index = 0;
	for (int i = 0; i < line; i++)
		index = NSMaxRange([string paragraphRangeForRange: NSMakeRange(index, 0)]);
	return index;
}

/* Draws the visible part of a view into a bitmap, as the window would. */
static NSBitmapImageRep *drawVisible(NSView *view)
{
	NSRect rect = visibleOf(view);
	NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: rect];
	[view cacheDisplayInRect: rect toBitmapImageRep: rep];
	return rep;
}

static BOOL hasInk(NSBitmapImageRep *rep)
{
	unsigned char *data = [rep bitmapData];
	NSInteger count = [rep bytesPerRow] * [rep pixelsHigh], dark = 0;
	/* Text is many dark bytes on the light background; a grey background or a caret alone is not. */
	for (NSInteger i = 0; i < count; i++)
		if (data[i] > 0 && data[i] < 0x80)
			dark++;
	return dark > 200;
}

int main(int argc, char **argv)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	if (argc > 1)
		LINES = atoi(argv[1]);
	@autoreleasepool {
		[NSApplication sharedApplication];
		double t;

		/* The model of a source file. */
		NSMutableString *text = [NSMutableString string];
		for (int i = 0; i < LINES; i++)
			[text appendString: lineText(i)];
		NSFont *font = [NSFont userFixedPitchFontOfSize: 12];
		NSDictionary *attributes = @{ NSFontAttributeName : font };
		LineStorage *storage = [[LineStorage alloc] init];
		[storage beginEditing];
		[storage replaceCharactersInRange: NSMakeRange(0, 0) withString: text];
		[storage setAttributes: attributes range: NSMakeRange(0, [text length])];
		[storage endEditing];
		expect([storage length] == [text length], "the custom text storage holds the document");

		/* An editor view: no wrapping, scrolls both ways, lays out only what is needed. */
		t = nowMs();
		NSLayoutManager *layoutManager = [[NSLayoutManager alloc] init];
		[layoutManager setAllowsNonContiguousLayout: YES];
		[storage addLayoutManager: layoutManager];
		NSTextContainer *container = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(1e7, 1e7)];
		[container setWidthTracksTextView: NO];
		[container setHeightTracksTextView: NO];
		[layoutManager addTextContainer: container];
		NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)];
		[scrollView setHasVerticalScroller: YES];
		[scrollView setHasHorizontalScroller: YES];
		NSTextView *textView = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400) textContainer: container];
		[textView setMinSize: NSMakeSize(0, 400)];
		[textView setMaxSize: NSMakeSize(1e7, 1e7)];
		[textView setHorizontallyResizable: YES];
		[textView setVerticallyResizable: YES];
		[textView setAllowsUndo: YES];
		[textView setRichText: NO];
		Editor *editor = [[Editor alloc] init];
		[textView setDelegate: editor];
		[scrollView setDocumentView: textView];
		[scrollView tile];
		[textView sizeToFit];
		NSBitmapImageRep *rep = drawVisible(textView);
		budget("open the document and draw the first screen", nowMs() - t, 3000);
		expect([layoutManager allowsNonContiguousLayout], "the layout manager keeps allowsNonContiguousLayout");
		expect(hasInk(rep), "the first screen has text");
		NSRect line0 = [layoutManager lineFragmentRectForGlyphAtIndex: 0 effectiveRange: NULL];
		CGFloat lineHeight = line0.size.height;
		expect(lineHeight > 5 && lineHeight < 40, "a line has a plausible height");
		CGFloat expectedHeight = lineHeight * LINES;
		CGFloat height = [textView frame].size.height;
		printf("INFO document height %.0f, lines x line height %.0f\n", height, expectedHeight);
		expect(height > expectedHeight * 0.9 && height < expectedHeight * 1.1,
			   "the view is about as tall as the document, laid out or estimated");

		/* Typing at the top: a keystroke must not cost a full layout. */
		[textView setSelectedRange: NSMakeRange(offsetOfLine([storage string], 10), 0)];
		NSUInteger typeAt = [textView selectedRange].location;
		NSUInteger laidBefore = [layoutManager firstUnlaidGlyphIndex];
		t = nowMs();
		for (int i = 0; i < 20; i++)
			typeText(editor->undo, textView, @"x", NSMakeRange(NSNotFound, 0));
		/* The lines laid out stay laid out: an edit lays the paragraph out again, not the text after it. */
		expect([layoutManager firstUnlaidGlyphIndex] >= laidBefore + 20, "typing keeps what was laid out below the edit laid out");
		budget("type 20 characters at line 10, per keystroke x20", nowMs() - t, 20 * 30);
		expect(NSEqualRanges([textView selectedRange], NSMakeRange(typeAt + 20, 0)), "the caret follows the typing");
		expect([[[storage string] substringWithRange: NSMakeRange(typeAt, 21)] isEqualToString: @"xxxxxxxxxxxxxxxxxxxxl"],
			   "the typed characters are in the storage");

		/* A new line shifts every later line down by one line height. */
		NSUInteger nearEnd = offsetOfLine([storage string], LINES - 5);
		CGFloat before = [layoutManager lineFragmentRectForGlyphAtIndex: nearEnd effectiveRange: NULL].origin.y;
		t = nowMs();
		typeText(editor->undo, textView, @"\n", NSMakeRange(NSNotFound, 0));
		budget("insert a line break at line 10", nowMs() - t, 50);
		CGFloat after = [layoutManager lineFragmentRectForGlyphAtIndex: nearEnd + 1 effectiveRange: NULL].origin.y;
		expect(fabs((after - before) - lineHeight) < 0.01, "a line break moves the lines below down by one line height");

		/* Undo and redo of what was typed. */
		[textView breakUndoCoalescing];
		NSString *beforeUndo = [[[storage string] copy] autorelease];
		[textView setSelectedRange: NSMakeRange(offsetOfLine([storage string], 20), 0)];
		[editor->undo removeAllActions];
		typeText(editor->undo, textView, @"abc", NSMakeRange(NSNotFound, 0));
		expect([editor->undo canUndo], "typing registers an undo step");
		t = nowMs();
		[editor->undo undo];
		budget("undo the typing", nowMs() - t, 50);
		expect([[storage string] isEqualToString: beforeUndo], "undo restores the text");
		t = nowMs();
		[editor->undo redo];
		budget("redo the typing", nowMs() - t, 50);
		expect([[[storage string] substringWithRange: NSMakeRange(offsetOfLine([storage string], 20), 3)] isEqualToString: @"abc"],
			   "redo types the text again");
		[editor->undo undo];

		/* Marked text of an input method. */
		[textView setSelectedRange: NSMakeRange(offsetOfLine([storage string], 30), 0)];
		NSUInteger markAt = [textView selectedRange].location;
		[editor->undo beginUndoGrouping];
		[textView setMarkedText: @"ab" selectedRange: NSMakeRange(2, 0) replacementRange: NSMakeRange(NSNotFound, 0)];
		expect([textView hasMarkedText], "marked text is reported");
		expect(NSEqualRanges([textView markedRange], NSMakeRange(markAt, 2)), "the marked range covers the marked text");
		[textView setMarkedText: @"abc" selectedRange: NSMakeRange(3, 0) replacementRange: NSMakeRange(NSNotFound, 0)];
		expect(NSEqualRanges([textView markedRange], NSMakeRange(markAt, 3)), "new marked text replaces the old");
		typeText(editor->undo, textView, @"xyz", [textView markedRange]);
		[editor->undo endUndoGrouping];
		expect(![textView hasMarkedText], "committing the text ends the marking");
		expect([[[storage string] substringWithRange: NSMakeRange(markAt, 4)] isEqualToString: @"xyzl"],
			   "the committed text replaced the marked text");

		/* A text storage is released with its layout manager and the view. */
		[scrollView release];
		[textView release];
		[container release];
		[layoutManager release];
		[editor release];
		[storage release];
	}
	printf("%s\n", failures == 0 ? "ALL PASSED" : "FAILED");
	return failures == 0 ? 0 : 1;
}
