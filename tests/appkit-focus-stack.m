/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * NSFocusStack is not public AppKit API, but it is exported by AppKit and
 * programs link to it for graphics contexts of their own. A new one has no
 * focused view.
 *
 * No display needed. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSFocusStack : NSObject
- (NSView *) focusedView;
@end

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

int main(void)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];

	NSFocusStack *stack = [[NSFocusStack alloc] init];
	expect(stack != nil, "a focus stack can be created");
	expect([stack focusedView] == nil, "a new stack has no focused view");
	[stack release];

	[pool drain];
	printf("%d failure(s)\n", failures);
	return failures != 0;
}
