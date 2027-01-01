// Copyright (C) 2026 Lubos Dolezel
//
// +[NSSegmentedControl segmentedControlWithLabels:trackingMode:target:action:] and the one with images. The checks are
// what macOS 10.14.4 and 27.3 answer.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Target : NSObject
- (void) go: (id) sender;
@end
@implementation Target
- (void) go: (id) sender {
}
@end

static void common(NSSegmentedControl *control, NSInteger count, id target) {
	CHECK([control segmentCount] == count);
	CHECK([control selectedSegment] == -1);
	CHECK([control target] == target);
	CHECK([control action] == @selector(go:));
	CHECK([control frame].origin.x == 0 && [control frame].origin.y == 0);
	CHECK([control frame].size.width > 0 && [control frame].size.height > 0);
	NSSize size = [control frame].size;
	[control sizeToFit];
	CHECK(NSEqualSizes(size, [control frame].size));
	for (NSInteger i = 0; i < count; i++) {
		CHECK([control tagForSegment: i] == i);
		CHECK([control widthForSegment: i] == 0);
		CHECK([control isEnabledForSegment: i]);
	}
}

int main(void) {
	@autoreleasepool {
		[NSApplication sharedApplication];
		Target *target = [[[Target alloc] init] autorelease];

		NSMutableString *label = [NSMutableString stringWithString: @"One"];
		NSSegmentedControl *control = [NSSegmentedControl
		        segmentedControlWithLabels: @[ label, @"Twelve hundred" ]
		                      trackingMode: NSSegmentSwitchTrackingSelectAny
		                            target: target
		                            action: @selector(go:)];
		[label appendString: @"X"];
		common(control, 2, target);
		CHECK([control trackingMode] == NSSegmentSwitchTrackingSelectAny);
		CHECK([[control labelForSegment: 0] isEqualToString: @"One"]);
		CHECK([[control labelForSegment: 1] isEqualToString: @"Twelve hundred"]);
		CHECK([control imageForSegment: 0] == nil);
		CHECK([control imageScalingForSegment: 0] == NSImageScaleNone);

		NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
		control = [NSSegmentedControl segmentedControlWithImages: @[ image, image, image ]
		                                            trackingMode: NSSegmentSwitchTrackingMomentary
		                                                  target: target
		                                                  action: @selector(go:)];
		common(control, 3, target);
		CHECK([control trackingMode] == NSSegmentSwitchTrackingMomentary);
		CHECK([control imageForSegment: 2] == image);
		CHECK([control labelForSegment: 0] == nil);
		CHECK([control imageScalingForSegment: 0] == NSImageScaleProportionallyDown);

		control = [NSSegmentedControl segmentedControlWithLabels: @[]
		                                           trackingMode: NSSegmentSwitchTrackingSelectOne
		                                                 target: nil
		                                                 action: NULL];
		CHECK([control segmentCount] == 0);
		CHECK(NSEqualSizes([control frame].size, NSZeroSize));
	}
	printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
	return failures != 0;
}
