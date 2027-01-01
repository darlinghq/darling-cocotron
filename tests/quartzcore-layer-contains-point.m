/* Copyright (C) 2026 Lubos Dolezel
 *
 * -[CALayer containsPoint:] and -preferredFrameSize.  The expectations hold on
 * macOS 26.7.3. */
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); return 1; } } while (0)

int main(void)
{
	@autoreleasepool {
		CALayer *layer = [CALayer layer];
		layer.frame = CGRectMake(10, 20, 30, 40);
		CHECK([layer containsPoint: CGPointZero]);
		CHECK([layer containsPoint: CGPointMake(29.9, 39.9)]);
		CHECK(![layer containsPoint: CGPointMake(30, 10)]);
		CHECK(![layer containsPoint: CGPointMake(10, 40)]);
		CHECK(![layer containsPoint: CGPointMake(-0.1, 0)]);
		layer.bounds = CGRectMake(5, 5, 30, 40);
		CHECK(![layer containsPoint: CGPointZero]);
		CHECK([layer containsPoint: CGPointMake(34, 44)]);
		layer.hidden = YES;
		CHECK([layer containsPoint: CGPointMake(6, 6)]);

		CHECK(CGSizeEqualToSize([layer preferredFrameSize], CGSizeMake(30, 40)));
		layer.transform = CATransform3DMakeScale(2, 3, 1);
		CHECK(CGSizeEqualToSize([layer preferredFrameSize], CGSizeMake(60, 120)));
	}
	puts("PASS");
	return 0;
}
