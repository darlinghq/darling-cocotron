/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * SwiftUI's button sends -_setUsesCautionaryAppearanceWhenActionIsDestructive: and -_baselineOffsetsAtSize: to its
 * NSButton. The flag is stored and read back (no drawing change); the baselines follow the size asked for, as macOS 26.7.3 answers them.
 *
 * Usage: appkit-button-cautionary-appearance
 * Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

typedef struct { CGFloat firstTextBaseline, lastTextBaseline; } BaselineOffsets;

@interface NSButton (CautionaryTest)
- (void) _setUsesCautionaryAppearanceWhenActionIsDestructive: (BOOL) flag;
- (BOOL) _usesCautionaryAppearanceWhenActionIsDestructive;
- (BaselineOffsets) _baselineOffsetsAtSize: (NSSize) size;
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
	setvbuf(stdout, NULL, _IOLBF, 0);
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

	NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)] autorelease];
	[button setTitle: @"Delete"];
	// The baselines are answered for a button laid out in a window (macOS 26.7.3 answers a placeholder for one that is not).
	NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
	                                                styleMask: NSWindowStyleMaskTitled
	                                                  backing: NSBackingStoreBuffered
	                                                    defer: YES] autorelease];
	[[window contentView] addSubview: button];
	[window layoutIfNeeded];

	BOOL setter = [button respondsToSelector: @selector(_setUsesCautionaryAppearanceWhenActionIsDestructive:)];
	BOOL getter = [button respondsToSelector: @selector(_usesCautionaryAppearanceWhenActionIsDestructive)];
	BOOL baseline = [button respondsToSelector: @selector(_baselineOffsetsAtSize:)];
	expect(setter, "NSButton responds to _setUsesCautionaryAppearanceWhenActionIsDestructive:");
	expect(getter, "NSButton responds to _usesCautionaryAppearanceWhenActionIsDestructive");
	expect(baseline, "NSButton responds to _baselineOffsetsAtSize:");

	if (setter && getter) {
		expect(![button _usesCautionaryAppearanceWhenActionIsDestructive], "the flag starts NO");
		[button _setUsesCautionaryAppearanceWhenActionIsDestructive: YES];
		expect([button _usesCautionaryAppearanceWhenActionIsDestructive], "the flag reads back YES");
		[button _setUsesCautionaryAppearanceWhenActionIsDestructive: NO];
		expect(![button _usesCautionaryAppearanceWhenActionIsDestructive], "the flag reads back NO");
	}

	if (baseline) {
		// macOS 26.7.3: the first baseline is the button's own and the two offsets add up to the height asked for.
		const CGFloat heights[] = { 24, 30, 80 };
		for (int i = 0; i < 3; i++) {
			BaselineOffsets b = [button _baselineOffsetsAtSize: NSMakeSize(100, heights[i])];
			expect(isfinite(b.firstTextBaseline) && isfinite(b.lastTextBaseline), "baselines are finite");
			expect(b.firstTextBaseline == [button firstBaselineOffsetFromTop], "the first baseline is the button's own");
			expect(fabs(b.firstTextBaseline + b.lastTextBaseline - heights[i]) < 0.001,
				"the first and last baselines add up to the height asked for");
		}
	}

	[pool drain];
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures != 0;
}
