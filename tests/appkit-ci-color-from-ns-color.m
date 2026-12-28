// Copyright (C) 2026 Lubos Dolezel
//
// -[CIColor initWithColor:] (AppKit) makes a Core Image color from an NSColor. Which colors give nil and which keep
// their components is black-box observation of macOS 10.14.4.
#import <AppKit/AppKit.h>
#import <QuartzCore/CoreImage.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static BOOL near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.01; }

int main(void)
{
    @autoreleasepool {
        CIColor *c = [[CIColor alloc] initWithColor: [NSColor colorWithDeviceRed: 0.25 green: 0.5 blue: 0.75 alpha: 0.5]];
        CHECK(c != nil && near([c red], 0.25) && near([c green], 0.5) && near([c blue], 0.75) && near([c alpha], 0.5));
        [c release];
        c = [[CIColor alloc] initWithColor: [NSColor blackColor]];
        CHECK(c != nil && near([c red], 0) && near([c green], 0) && near([c blue], 0) && near([c alpha], 1));
        [c release];
        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(2, 2)] autorelease];
        [image lockFocus];
        [[NSColor redColor] set];
        NSRectFill(NSMakeRect(0, 0, 2, 2));
        [image unlockFocus];
        CHECK([[CIColor alloc] initWithColor: [NSColor colorWithPatternImage: image]] == nil);
        CHECK([[CIColor alloc] initWithColor: nil] == nil);
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
