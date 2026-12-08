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

		/* Syntax colouring with temporary attributes: one range per line. */
		NSColor *keyword = [NSColor redColor];
		t = nowMs();
		NSUInteger index = 0;
		NSString *string = [storage string];
		for (int i = 0; i < LINES; i++) {
			NSRange paragraph = [string paragraphRangeForRange: NSMakeRange(index, 0)];
			[layoutManager addTemporaryAttribute: NSForegroundColorAttributeName
										   value: keyword
							   forCharacterRange: NSMakeRange(paragraph.location, MIN((NSUInteger) 3, paragraph.length))];
			index = NSMaxRange(paragraph);
		}
		budget("add one temporary attribute range per line", nowMs() - t, 1500.0 * MAX(1, LINES / 20000));
		NSRange effective;
		id color = [layoutManager temporaryAttribute: NSForegroundColorAttributeName
									 atCharacterIndex: offsetOfLine(string, LINES * 3 / 4)
									   effectiveRange: &effective];
		expect([color isEqual: keyword] && effective.length == 3, "a temporary attribute reads back with its range");
		expect([layoutManager temporaryAttribute: NSForegroundColorAttributeName
								 atCharacterIndex: offsetOfLine(string, LINES * 3 / 4) + 5
								   effectiveRange: NULL] == nil,
			   "text next to it has none");

		/* Colouring changes no layout. */
		CGFloat y15000 = [layoutManager lineFragmentRectForGlyphAtIndex: offsetOfLine(string, LINES * 3 / 4) effectiveRange: NULL].origin.y;
		t = nowMs();
		[layoutManager addTemporaryAttribute: NSBackgroundColorAttributeName
									   value: [NSColor yellowColor]
						   forCharacterRange: NSMakeRange(offsetOfLine(string, 5), 10)];
		budget("one more temporary attribute", nowMs() - t, 100);
		expect([layoutManager lineFragmentRectForGlyphAtIndex: offsetOfLine(string, LINES * 3 / 4) effectiveRange: NULL].origin.y == y15000,
			   "temporary attributes do not move any line");

		/* Temporary attributes follow the text through an edit. */
		NSUInteger tokenAt = offsetOfLine(string, LINES * 3 / 4);
		[textView setSelectedRange: NSMakeRange(offsetOfLine(string, 40), 0)];
		typeText(editor->undo, textView, @"12345", NSMakeRange(NSNotFound, 0));
		expect([[layoutManager temporaryAttribute: NSForegroundColorAttributeName
								 atCharacterIndex: tokenAt + 5
								   effectiveRange: NULL] isEqual: keyword],
			   "temporary attributes move with the text typed before them");

		/* A full layout reached through a query that does not size views: the views follow through the main queue, and
		 * are then as tall as the text and not as the estimate that was made when the document was opened. */
		CGFloat estimatedHeight = [textView frame].size.height;
		(void) [layoutManager glyphRangeForTextContainer: container];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
		NSRect usedLaid = NSUnionRect([layoutManager usedRectForTextContainer: container], [layoutManager extraLineFragmentUsedRect]);
		printf("INFO view height %.0f was estimated, %.0f is the text\n", estimatedHeight, NSMaxY(usedLaid));
		expect(fabs([textView frame].size.height - NSMaxY(usedLaid)) < 2, "the view is as tall as the text once the text is laid out, not as the estimate");

		/* Scrolling to the end of the document. */
		t = nowMs();
		[textView scrollRangeToVisible: NSMakeRange([storage length], 0)];
		rep = drawVisible(textView);
		budget("scroll to the end and draw", nowMs() - t, 3000);
		NSRect visible = visibleOf(textView);
		NSRect lastLine = [layoutManager lineFragmentRectForGlyphAtIndex: [storage length] - 2 effectiveRange: NULL];
		expect(NSMaxY(visible) >= NSMaxY(lastLine) - 1, "the last line is in the visible rect after scrolling to the end");
		expect(hasInk(rep), "the last screen has text");

		/* Once the text is laid out down to its end the view is as tall as the text, not as tall as the estimate. */
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
		NSRect usedAtEnd = NSUnionRect([layoutManager usedRectForTextContainer: container], [layoutManager extraLineFragmentUsedRect]);
		CGFloat exactHeight = NSMaxY(usedAtEnd) + 2 * [textView textContainerInset].height;
		printf("INFO view height %.0f, text height %.0f\n", [textView frame].size.height, exactHeight);
		expect(fabs([textView frame].size.height - exactHeight) < 2, "the view is as tall as the laid out text after scrolling to the end");

		/* Typing at the end of the document, viewport at the end. */
		[textView setSelectedRange: NSMakeRange([storage length], 0)];
		t = nowMs();
		for (int i = 0; i < 20; i++)
			typeText(editor->undo, textView, @"y", NSMakeRange(NSNotFound, 0));
		budget("type 20 characters at the end, per keystroke x20", nowMs() - t, 20 * 30);
		/* Where a keystroke at the end goes: the parts, each repeated 20 times. */
		t = nowMs();
		for (int i = 0; i < 20; i++)
			[storage replaceCharactersInRange: NSMakeRange([storage length], 0) withString: @"z"];
		printf("INFO storage edit at the end %.2f ms each\n", (nowMs() - t) / 20);
		t = nowMs();
		for (int i = 0; i < 20; i++)
			(void) [layoutManager usedRectForTextContainer: container];
		printf("INFO usedRectForTextContainer %.2f ms each\n", (nowMs() - t) / 20);
		t = nowMs();
		for (int i = 0; i < 20; i++)
			[textView sizeToFit];
		printf("INFO sizeToFit %.2f ms each\n", (nowMs() - t) / 20);
		t = nowMs();
		for (int i = 0; i < 20; i++)
			[textView scrollRangeToVisible: NSMakeRange([storage length], 0)];
		printf("INFO scrollRangeToVisible at the end %.2f ms each\n", (nowMs() - t) / 20);
		t = nowMs();
		for (int i = 0; i < 20; i++)
			[textView setSelectedRange: NSMakeRange([storage length], 0)];
		budget("setSelectedRange at the end, x20 (it removes the spelling state of the whole text)", nowMs() - t, 20 * 5);
		t = nowMs();
		for (int i = 0; i < 20; i++)
			[layoutManager addTemporaryAttribute: NSBackgroundColorAttributeName value: [NSColor greenColor] forCharacterRange: NSMakeRange([storage length] - 3, 2)];
		printf("INFO addTemporaryAttribute at the end %.2f ms each\n", (nowMs() - t) / 20);
		t = nowMs();
		rep = drawVisible(textView);
		budget("draw the screen at the end after typing there", nowMs() - t, 100);

		/* An edit by the model far from the viewport (a refactoring, a format run): the next draw must not lay out
		 * the whole file again. */
		[storage replaceCharactersInRange: NSMakeRange(offsetOfLine([storage string], LINES / 100), 0) withString: @"// inserted\n"];
		t = nowMs();
		rep = drawVisible(textView);
		budget("draw the end after an edit near the top", nowMs() - t, 100);
		expect(hasInk(rep), "the screen still has text after an edit far above");

		/* A line number ruler. */
		NumberRuler *ruler = [[NumberRuler alloc] initWithScrollView: scrollView orientation: NSVerticalRuler];
		[ruler setRuleThickness: 40];
		[scrollView setVerticalRulerView: ruler];
		[scrollView setHasVerticalRuler: YES];
		[scrollView setRulersVisible: YES];
		[scrollView tile];
		expect([[scrollView contentView] frame].origin.x >= 40 - 0.01, "the ruler takes its thickness from the content view");
		[textView scrollRangeToVisible: NSMakeRange(offsetOfLine([storage string], LINES * 3 / 5), 0)];
		t = nowMs();
		[ruler drawHashMarksAndLabelsInRect: [ruler bounds]];
		budget("the ruler counts the visible lines", nowMs() - t, 1000);
		printf("INFO ruler: %lu lines from number %lu\n", (unsigned long) ruler->numbersDrawn, (unsigned long) ruler->firstNumber);
		expect(ruler->numbersDrawn > 5 && ruler->numbersDrawn < 100, "the ruler sees only the visible lines");
		expect(ruler->firstNumber > LINES * 3 / 5 - 1000 && ruler->firstNumber < LINES * 3 / 5 + 100, "the first visible line number is near the scroll position");

		/* The text view reports the character under a point and the rect of a range. */
		NSPoint viewPoint = NSMakePoint(30, NSMinY(visibleOf(textView)) + lineHeight * 3 + 2);
		NSUInteger hit = [textView characterIndexForInsertionAtPoint: viewPoint];
		NSRect hitLine = [layoutManager lineFragmentRectForGlyphAtIndex: hit effectiveRange: NULL];
		expect(hit != NSNotFound && hitLine.origin.y <= viewPoint.y && NSMaxY(hitLine) > viewPoint.y - 0.01,
			   "the insertion point index under a point is on that line");

		/* Select all and replace everything, as a paste of the whole file does. */
		NSString *everything = [[[storage string] copy] autorelease];
		[textView setSelectedRange: NSMakeRange(0, [storage length])];
		[editor->undo removeAllActions];
		t = nowMs();
		typeText(editor->undo, textView, everything, NSMakeRange(NSNotFound, 0));
		rep = drawVisible(textView);
		budget("replace the whole text and draw", nowMs() - t, 2500.0 * MAX(1, LINES / 20000));
		expect([[storage string] isEqualToString: everything], "the whole text is replaced");

		/* A text storage is released with its layout manager and the view. */
		[scrollView release];
		[textView release];
		[ruler release];
		[container release];
		[layoutManager release];
		[editor release];
		[storage release];
	}
	printf("%s\n", failures == 0 ? "ALL PASSED" : "FAILED");
	return failures == 0 ? 0 : 1;
}
