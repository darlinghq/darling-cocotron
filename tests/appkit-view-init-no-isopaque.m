// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: LGPL-2.1-or-later
//
// A view without a superview has nothing behind it to redraw, so marking it for display does not ask it whether
// it is opaque. Subclasses rely on this: they call setters such as -setFocusRingType: (which marks the view for
// display) in their -initWithFrame: before the state their -isOpaque reads exists.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int isOpaqueBeforeInit;

@interface LateStateView : NSView {
	BOOL ready;
}
@end

@implementation LateStateView
- (instancetype) initWithFrame: (NSRect) frame {
	self = [super initWithFrame: frame];
	if (!self)
		return nil;
	[self setFocusRingType: NSFocusRingTypeNone];
	[self setNeedsDisplay: YES];
	[self setNeedsDisplayInRect: NSMakeRect(1, 1, 5, 5)];
	ready = YES;
	return self;
}
- (BOOL) isOpaque {
	if (!ready)
		isOpaqueBeforeInit++;
	return YES;
}
@end

int main(void) {
	@autoreleasepool {
		[NSApplication sharedApplication];
		int fail = 0;

		LateStateView *v = [[LateStateView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
		if (isOpaqueBeforeInit != 0) {
			printf("FAIL: -isOpaque called %d times while a view without a superview was marked for display\n", isOpaqueBeforeInit);
			fail = 1;
		}
		printf(fail ? "FAIL\n" : "PASS: marking a view without a superview for display does not call -isOpaque\n");
		[v release];
		return fail;
	}
}
