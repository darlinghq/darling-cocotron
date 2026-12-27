// Copyright (C) 2026 Lubos Dolezel
//
// CAScrollLayer moves the origin of its bounds in the axes of its mode; CALayer's scrolling methods scroll the closest
// scroll layer around the receiver. Values observed on macOS 26.7.3.
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
#define CHECK_ORIGIN(ox, oy) do { CGRect b = [scroll bounds]; if (b.origin.x != (ox) || b.origin.y != (oy) || \
    b.size.width != 100 || b.size.height != 50) { printf("FAIL line %d: %g,%g %gx%g\n", __LINE__, b.origin.x, \
    b.origin.y, b.size.width, b.size.height); failures++; } } while (0)
#define RESET(ox, oy) [scroll setBounds: CGRectMake(ox, oy, 100, 50)]

int main(void)
{
    @autoreleasepool {
        CAScrollLayer *scroll = [CAScrollLayer layer];
        [scroll setFrame: CGRectMake(10, 10, 100, 50)];
        if (![[scroll scrollMode] isEqualToString: kCAScrollBoth]) {
            puts("FAIL default mode");
            failures++;
        }
        CALayer *content = [CALayer layer];
        [content setFrame: CGRectMake(0, 0, 400, 300)];
        [scroll addSublayer: content];
        CALayer *inner = [CALayer layer];
        [inner setFrame: CGRectMake(200, 100, 30, 20)];
        [content addSublayer: inner];

        [scroll scrollToPoint: CGPointMake(30, 40)];
        CHECK_ORIGIN(30, 40);
        [scroll scrollToPoint: CGPointMake(-30, 1000)];
        CHECK_ORIGIN(-30, 1000);

        RESET(0, 0);
        [scroll setScrollMode: kCAScrollNone];
        [scroll scrollToPoint: CGPointMake(7, 9)];
        CHECK_ORIGIN(0, 0);
        [scroll setScrollMode: kCAScrollVertically];
        [scroll scrollToPoint: CGPointMake(7, 9)];
        CHECK_ORIGIN(0, 9);
        RESET(0, 0);
        [scroll setScrollMode: kCAScrollHorizontally];
        [scroll scrollToPoint: CGPointMake(7, 9)];
        CHECK_ORIGIN(7, 0);
        [scroll setScrollMode: kCAScrollBoth];

        RESET(0, 0);
        [scroll scrollToRect: CGRectMake(150, 100, 20, 20)];
        CHECK_ORIGIN(70, 70);
        RESET(0, 0);
        [scroll scrollToRect: CGRectMake(10, 10, 20, 20)];
        CHECK_ORIGIN(0, 0);
        [scroll scrollToRect: CGRectMake(90, 40, 20, 20)];
        CHECK_ORIGIN(10, 10);
        RESET(0, 0);
        [scroll scrollToRect: CGRectMake(50, 60, 300, 200)];
        CHECK_ORIGIN(50, 60);
        RESET(100, 100);
        [scroll scrollToRect: CGRectMake(20, 30, 10, 10)];
        CHECK_ORIGIN(20, 30);

        RESET(0, 0);
        [inner scrollPoint: CGPointMake(5, 6)];
        CHECK_ORIGIN(205, 106);
        RESET(0, 0);
        [inner scrollRectToVisible: CGRectMake(0, 0, 30, 20)];
        CHECK_ORIGIN(130, 70);
        RESET(0, 0);
        [scroll scrollPoint: CGPointMake(5, 6)];
        CHECK_ORIGIN(5, 6);
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
