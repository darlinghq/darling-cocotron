// Copyright (C) 2026 Lubos Dolezel
//
// Paragraph styles in a text view: what undo brings back after two paragraphs were joined, and that a command for paragraphs changes
// the whole paragraph around a line separator. Observed on macOS 26, where the test runs too. Needs a window server.
//
// Build: clang -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;

static NSTextView *textView(NSString *string, NSUInteger second, NSRange selection)
{
	NSMutableAttributedString *text = [[[NSMutableAttributedString alloc] initWithString: string] autorelease];
	for (int i = 0; i < 2; i++) {
		NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
		[style setLineSpacing: i + 1];
		[text addAttribute: NSParagraphStyleAttributeName value: style
		             range: i == 0 ? NSMakeRange(0, second) : NSMakeRange(second, [string length] - second)];
	}
	NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSTitledWindowMask
	                                                 backing: NSBackingStoreBuffered defer: NO];
	NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
	[view setAllowsUndo: YES];
	[[window contentView] addSubview: view];
	[window makeFirstResponder: view];
	[[view textStorage] setAttributedString: text];
	[view setSelectedRange: selection];
	[[view undoManager] removeAllActions];
	[[view undoManager] setGroupsByEvent: NO];
	return view;
}

static void expect(const char *name, NSTextView *view, const char *expected)
{
	char found[32] = "";
	NSTextStorage *storage = [view textStorage];
	for (NSUInteger i = 0; i < [storage length] && i < sizeof(found) - 1; i++) {
		NSParagraphStyle *style = [storage attribute: NSParagraphStyleAttributeName atIndex: i effectiveRange: NULL];
		found[i] = style == nil ? '.' : '0' + (int) [style lineSpacing];
	}
	if (strcmp(found, expected) != 0) {
		printf("FAIL: %s: %s, expected %s\n", name, found, expected);
		failures++;
	}
}

static void expectJoined(const char *name, NSRange selection, SEL command, const char *joined, const char *undone)
{
	NSTextView *view = textView(@"abcd\nefgh", 5, selection);
	[[view undoManager] beginUndoGrouping];
	[view doCommandBySelector: command];
	[view breakUndoCoalescing];
	[[view undoManager] endUndoGrouping];
	expect(name, view, joined);
	[[view undoManager] undo];
	expect(name, view, undone);
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
		expectJoined("newline deleted", NSMakeRange(5, 0), @selector(deleteBackward:), "11111111", "111111111");
		expectJoined("newline deleted with text on both sides", NSMakeRange(3, 3), @selector(deleteBackward:), "111111", "111112222");

		NSTextView *view = textView([NSString stringWithFormat: @"ab%Ccd\nefgh", (unichar) 0x2028], 6, NSMakeRange(4, 0));
		NSRange range = [view rangeForUserParagraphAttributeChange];
		if (!NSEqualRanges(range, NSMakeRange(0, 6))) {
			printf("FAIL: after a line separator, paragraph commands change %s\n", [NSStringFromRange(range) UTF8String]);
			failures++;
		}
	}
	printf("%s\n", failures == 0 ? "PASS" : "FAILED");
	return failures != 0;
}
