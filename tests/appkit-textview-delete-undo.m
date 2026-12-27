// Copyright (C) 2026 Lubos Dolezel
//
// Edit > Delete in a text view removes the selection as typing does: the delegate is asked and told, and undo brings the text back.
// Without a selection, or when the delegate refuses or the view is not editable, nothing changes. Passes on macOS 26. Needs a window
// server.
//
// CFLAGS: -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures, asked, changed;
static BOOL allowed;

@interface Delegate : NSObject <NSTextViewDelegate>
@end

@implementation Delegate
- (BOOL) textView: (NSTextView *) view shouldChangeTextInRange: (NSRange) range replacementString: (NSString *) string
{
	asked++;
	return allowed;
}
- (void) textDidChange: (NSNotification *) note
{
	changed++;
}
@end

static void checkUndo(const char *name, NSRange selection, BOOL allow, BOOL editable, NSString *expected, int asks, int changes)
{
	NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSTitledWindowMask
	                                                 backing: NSBackingStoreBuffered defer: NO];
	NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
	[view setAllowsUndo: YES];
	[[window contentView] addSubview: view];
	[window makeFirstResponder: view];
	[view setString: @"abcdef"];
	[view setSelectedRange: selection];
	[view setEditable: editable];
	[view setDelegate: [[Delegate alloc] init]];
	NSUndoManager *undo = [view undoManager];
	[undo removeAllActions];
	[undo setGroupsByEvent: NO];
	asked = changed = 0;
	allowed = allow;

	[undo beginUndoGrouping];
	[view delete: nil];
	[undo endUndoGrouping];
	if (![[view string] isEqualToString: expected] || asked != asks || changed != changes) {
		printf("FAIL: %s: \"%s\", asked %d, told %d, expected \"%s\", %d and %d\n", name, [[view string] UTF8String], asked, changed,
		       [expected UTF8String], asks, changes);
		failures++;
	}
	if (changes > 0) {
		[undo undo];
		if (![[view string] isEqualToString: @"abcdef"]) {
			printf("FAIL: %s: \"%s\" after undo\n", name, [[view string] UTF8String]);
			failures++;
		}
	}
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
		checkUndo("selection", NSMakeRange(1, 3), YES, YES, @"aef", 1, 1);
		checkUndo("everything", NSMakeRange(0, 6), YES, YES, @"", 1, 1);
		checkUndo("no selection", NSMakeRange(3, 0), YES, YES, @"abcdef", 0, 0);
		checkUndo("refused", NSMakeRange(1, 3), NO, YES, @"abcdef", 1, 0);
		checkUndo("not editable", NSMakeRange(1, 3), YES, NO, @"abcdef", 0, 0);
	}
	printf("%s\n", failures == 0 ? "PASS" : "FAILED");
	return failures != 0;
}
