/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * SwiftUI's button sends -_setUsesCautionaryAppearanceWhenActionIsDestructive: and -_baselineOffsetsAtSize: to its
 * NSButton. The flag is stored and read back (no drawing change); the baselines are the button's own first and last
 * text baselines, as _NSConstraintBasedLayoutHostingView answers them.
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
		BaselineOffsets b = [button _baselineOffsetsAtSize: NSMakeSize(100, 24)];
		expect(isfinite(b.firstTextBaseline) && isfinite(b.lastTextBaseline), "baselines are finite");
		expect(b.firstTextBaseline == [button firstBaselineOffsetFromTop]
			&& b.lastTextBaseline == [button lastBaselineOffsetFromBottom],
			"baselines are the button's own first and last baselines");
	}

	[pool drain];
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures != 0;
}
