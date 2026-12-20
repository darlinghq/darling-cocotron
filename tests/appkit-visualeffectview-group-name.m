/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSVisualEffectView _setGroupName:] is a private selector sent by Xcode to its effect-view
 * subclass. Darling stores a copy of the name and answers it from -_groupName (store-only); none reads as the empty string (macOS 26.7.3).
 *
 * Usage: appkit-visualeffectview-group-name
 * Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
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

int main(void)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

	NSVisualEffectView *view = [[[NSVisualEffectView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
	SEL setter = NSSelectorFromString(@"_setGroupName:");
	SEL getter = NSSelectorFromString(@"_groupName");
	BOOL has = [view respondsToSelector: setter] && [view respondsToSelector: getter];
	expect(has, "NSVisualEffectView responds to _setGroupName: and _groupName");

	if (has) {
		expect([[view performSelector: getter] isEqualToString: @""], "a new view's group name is the empty string");
		NSMutableString *name = [NSMutableString stringWithString: @"group"];
		[view performSelector: setter withObject: name];
		[name appendString: @"-mutated"];
		NSString *got = [view performSelector: getter];
		expect([got isEqualToString: @"group"], "the group name is copied, not retained");

		[view performSelector: setter withObject: nil];
		expect([[view performSelector: getter] isEqualToString: @""], "a nil group name reads back as the empty string");
	}

	[pool drain];
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures != 0;
}
