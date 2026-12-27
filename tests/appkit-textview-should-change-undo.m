// Copyright (C) 2026 Lubos Dolezel
//
// An application changes the text of a text view by asking with shouldChangeTextInRange:replacementString:, changing the text storage
// and calling didChangeText. Asking records the undo. The text view's own commands, which ask in the same way, record it once.
// Observed on macOS 26, where the test runs too. Needs a window server.
//
// Build: clang -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static BOOL allowed = YES;

@interface Delegate : NSObject <NSTextViewDelegate>
@end

@implementation Delegate
- (BOOL) textView: (NSTextView *) view shouldChangeTextInRange: (NSRange) range replacementString: (NSString *) string
{
	return allowed;
}
@end

// The text, with '_' after each underlined character.
static NSString *contents(NSTextView *view)
{
	NSTextStorage *storage = [view textStorage];
	NSMutableString *result = [NSMutableString string];
	for (NSUInteger i = 0; i < [storage length]; i++) {
		[result appendString: [[storage string] substringWithRange: NSMakeRange(i, 1)]];
		if ([[storage attribute: NSUnderlineStyleAttributeName atIndex: i effectiveRange: NULL] intValue] != 0)
			[result appendString: @"_"];
	}
	return result;
}

static void expect(const char *name, const char *when, NSTextView *view, NSString *expected)
{
	if (![contents(view) isEqualToString: expected]) {
		printf("FAIL: %s: \"%s\" %s, expected \"%s\"\n", name, [contents(view) UTF8String], when, [expected UTF8String]);
		failures++;
	}
}

static void check(const char *name, NSString *edited, NSString *undone, void (^edit)(NSTextView *, NSTextStorage *))
{
	NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSTitledWindowMask
	                                                 backing: NSBackingStoreBuffered defer: NO];
	NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
	[view setAllowsUndo: YES];
	[view setDelegate: [[Delegate alloc] init]];
	[[window contentView] addSubview: view];
	[window makeFirstResponder: view];
	[[view textStorage] replaceCharactersInRange: NSMakeRange(0, 0) withString: @"abcdefgh"];
	[view setSelectedRange: NSMakeRange(1, 2)];
	NSUndoManager *undo = [view undoManager];
	[undo removeAllActions];
	[undo setGroupsByEvent: NO];

	[undo beginUndoGrouping];
	edit(view, [view textStorage]);
	[undo endUndoGrouping];
	expect(name, "after the change", view, edited);
	[undo undo];
	expect(name, "after undo", view, undone);
	if (![undone isEqualToString: edited]) {
		[undo redo];
		expect(name, "after redo", view, edited);
	}
}

static NSArray *twoRanges(void)
{
	return [NSArray arrayWithObjects: [NSValue valueWithRange: NSMakeRange(1, 2)], [NSValue valueWithRange: NSMakeRange(5, 1)], nil];
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSString *const before = @"abcdefgh", *const after = @"aXYZdefgh";
		NSRange const bc = NSMakeRange(1, 2);
		NSNumber *const one = [NSNumber numberWithInt: 1];

		check("text storage", after, before, ^(NSTextView *v, NSTextStorage *t) {
			[v shouldChangeTextInRange: bc replacementString: @"XYZ"];
			[t replaceCharactersInRange: bc withString: @"XYZ"];
			[v didChangeText];
		});
		check("the view's method", after, before, ^(NSTextView *v, NSTextStorage *t) {
			[v shouldChangeTextInRange: bc replacementString: @"XYZ"];
			[v replaceCharactersInRange: bc withString: @"XYZ"];
			[v didChangeText];
		});
		check("without asking", after, after, ^(NSTextView *v, NSTextStorage *t) {
			[t replaceCharactersInRange: bc withString: @"XYZ"];
			[v didChangeText];
		});
		check("attributes", @"ab_c_defgh", before, ^(NSTextView *v, NSTextStorage *t) {
			[v shouldChangeTextInRange: bc replacementString: nil];
			[t addAttribute: NSUnderlineStyleAttributeName value: one range: bc];
			[v didChangeText];
		});
		check("two ranges", @"aXYZdegh", before, ^(NSTextView *v, NSTextStorage *t) {
			[v shouldChangeTextInRanges: twoRanges() replacementStrings: [NSArray arrayWithObjects: @"XYZ", @"", nil]];
			[t replaceCharactersInRange: NSMakeRange(5, 1) withString: @""];
			[t replaceCharactersInRange: bc withString: @"XYZ"];
			[v didChangeText];
		});
		check("attributes of two ranges", @"ab_c_def_gh", before, ^(NSTextView *v, NSTextStorage *t) {
			[v shouldChangeTextInRanges: twoRanges() replacementStrings: nil];
			for (NSValue *range in twoRanges())
				[t addAttribute: NSUnderlineStyleAttributeName value: one range: [range rangeValue]];
			[v didChangeText];
		});
		check("two changes", @"aXYZdXYZgh", before, ^(NSTextView *v, NSTextStorage *t) {
			for (int i = 0; i < 2; i++) {
				NSRange range = NSMakeRange(1 + 4 * i, 2);
				[v shouldChangeTextInRange: range replacementString: @"XYZ"];
				[t replaceCharactersInRange: range withString: @"XYZ"];
				[v didChangeText];
			}
		});
		check("undo not allowed", after, after, ^(NSTextView *v, NSTextStorage *t) {
			[v setAllowsUndo: NO];
			[v shouldChangeTextInRange: bc replacementString: @"XYZ"];
			[t replaceCharactersInRange: bc withString: @"XYZ"];
		});
		allowed = NO;
		check("refused", after, after, ^(NSTextView *v, NSTextStorage *t) {
			if ([v shouldChangeTextInRange: bc replacementString: @"XYZ"])
				failures++;
			[t replaceCharactersInRange: bc withString: @"XYZ"];
		});
		allowed = YES;

		// Commands. A second record of one would take more away on undo.
		check("insertText:replacementRange:", after, before, ^(NSTextView *v, NSTextStorage *t) { [v insertText: @"XYZ" replacementRange: bc]; });
		check("deleteBackward:", @"adefgh", before, ^(NSTextView *v, NSTextStorage *t) { [v deleteBackward: nil]; });
		check("delete:", @"adefgh", before, ^(NSTextView *v, NSTextStorage *t) { [v delete: nil]; });
		check("underline:", @"ab_c_defgh", before, ^(NSTextView *v, NSTextStorage *t) { [v underline: nil]; });
		check("performValidatedReplacementInRange:withAttributedString:", after, before, ^(NSTextView *v, NSTextStorage *t) {
			[v performValidatedReplacementInRange: bc withAttributedString: [[[NSAttributedString alloc] initWithString: @"XYZ"] autorelease]];
		});
		check("rich text from a pasteboard", after, before, ^(NSTextView *v, NSTextStorage *t) {
			NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
			NSAttributedString *text = [[[NSAttributedString alloc] initWithString: @"XYZ"] autorelease];
			[pasteboard declareTypes: [NSArray arrayWithObject: NSRTFPboardType] owner: nil];
			[pasteboard setData: [text RTFFromRange: NSMakeRange(0, 3) documentAttributes: nil] forType: NSRTFPboardType];
			[v readSelectionFromPasteboard: pasteboard type: NSRTFPboardType];
			[pasteboard releaseGlobally];
		});
	}
	printf("%s\n", failures == 0 ? "PASS" : "FAILED");
	return failures != 0;
}
