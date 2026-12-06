/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
/*
 * -[NSColor CGColor] is a property getter: the caller does not own the color it returns and does not release it (the Core
 * Foundation "Get" rule, also for colors that stand for another color: catalog and dynamic colors). Before, the color of a
 * component-based NSColor was returned retained, so every call leaked a reference. Retain counts of the CGColor are compared
 * across many calls, after their autorelease pool is drained; the CGColor stays valid while its NSColor lives. Only public
 * API is used. No display needed. No ARC. Passes on macOS 26.7.3.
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

// Gets the CGColor of the color 50 times without releasing it, and checks that once the autorelease pool of the calls is
// drained the retain count of the color is where it was (macOS may hand the color out autoreleased, and may make a new
// one per call for some colors: macOS 26.7.3 does both, so only the first color, held here, is counted).
static void expectNoLeak(NSColor *color, const char *what)
{
	CGColorRef first = CGColorRetain([color CGColor]);
	char message[160];

	if (first == NULL) {
		snprintf(message, sizeof message, "%s has a CGColor", what);
		expect(NO, message);
		return;
	}
	CFIndex before = CFGetRetainCount(first);
	@autoreleasepool {
		for (int i = 0; i < 50; i++)
			[color CGColor];
	}
	CFIndex after = CFGetRetainCount(first);
	CGColorRelease(first);
	snprintf(message, sizeof message, "%s: 50 CGColor calls leave the retain count alone (%ld before, %ld after)", what,
	         (long) before, (long) after);
	expect(after == before, message);
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];

		NSColor *rgb = [NSColor colorWithCalibratedRed:0.2 green:0.4 blue:0.6 alpha:0.5];
		expectNoLeak(rgb, "a calibrated RGB color");
		expectNoLeak([NSColor colorWithCalibratedWhite:0.3 alpha:1], "a calibrated gray color");
		expectNoLeak([NSColor colorWithDeviceRed:0.1 green:0.2 blue:0.3 alpha:1], "a device RGB color");
		expectNoLeak([NSColor colorWithSRGBRed:0.7 green:0.1 blue:0.2 alpha:1], "an sRGB color");

		NSColor *dynamic = [NSColor colorWithName:@"test.color" dynamicProvider:^NSColor *(NSAppearance *appearance) {
			static NSColor *fixed;
			if (fixed == nil)
				fixed = [[NSColor colorWithCalibratedRed:0.9 green:0.8 blue:0.7 alpha:1] retain];
			return fixed;
		}];
		expectNoLeak(dynamic, "a dynamic color");
		expectNoLeak([NSColor controlTextColor], "a catalog color");

		const CGFloat *components = CGColorGetComponents([rgb CGColor]);
		expect(components != NULL && components[0] > 0.19 && components[0] < 0.21, "the CGColor is valid while its NSColor lives");
	}
	if (failures)
		printf("%d failures\n", failures);
	else
		printf("all passed\n");
	return failures ? 1 : 0;
}
