/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSButtonCell setAttributedAlternateTitle:] stores the attributed string; the attributed getter
 * answers it, -alternateTitle answers its plain string, and a later -setAlternateTitle: replaces it
 * (public NSButtonCell documentation).
 *
 * Usage: appkit-buttoncell-attributed-alternate-title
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

	NSButtonCell *cell = [[[NSButtonCell alloc] initTextCell: @"T"] autorelease];
	if (![cell respondsToSelector: @selector(setAttributedAlternateTitle:)]) {
		expect(NO, "NSButtonCell responds to setAttributedAlternateTitle:");
		return 1;
	}

	NSDictionary *attrs = [NSDictionary dictionaryWithObject: [NSColor redColor] forKey: NSForegroundColorAttributeName];
	NSAttributedString *alt = [[[NSAttributedString alloc] initWithString: @"Alt" attributes: attrs] autorelease];
	[cell setAttributedAlternateTitle: alt];

	NSAttributedString *got = [cell attributedAlternateTitle];
	expect([[got string] isEqualToString: @"Alt"], "attributedAlternateTitle string round-trips");
	NSColor *color = [got attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
	expect([color isEqual: [NSColor redColor]], "attributedAlternateTitle keeps the foreground color");
	expect([[cell alternateTitle] isEqualToString: @"Alt"], "alternateTitle answers the attributed string's text");

	[cell setAlternateTitle: @"Plain"];
	expect([[cell alternateTitle] isEqualToString: @"Plain"], "setAlternateTitle: replaces the title");
	got = [cell attributedAlternateTitle];
	expect([[got string] isEqualToString: @"Plain"], "attributedAlternateTitle reflects the plain title");
	color = [got attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
	expect(![color isEqual: [NSColor redColor]], "the earlier attributes are gone");

	[pool drain];
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures != 0;
}
