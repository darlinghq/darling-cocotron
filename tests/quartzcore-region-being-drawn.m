/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[CALayer regionBeingDrawn], the private method WebKit sends from
 * -drawInContext: for the region of the layer being drawn. Same results on
 * macOS 26.7.3: layers answer it; NULL outside drawing and while -display
 * draws a layer that is in no window. Without it every WebKit layer raised
 * when it drew.
 * No window server needed.
 */
#import <QuartzCore/QuartzCore.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;
static int draws;
static BOOL regionWhileDrawing = YES;

static void expect(BOOL ok, const char *what)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static void *regionBeingDrawn(CALayer *layer)
{
    return ((void *(*)(id, SEL)) objc_msgSend)(layer, sel_registerName("regionBeingDrawn"));
}

@interface DrawingLayer : CALayer
@end

@implementation DrawingLayer
- (void) drawInContext: (CGContextRef) context
{
    draws++;
    regionWhileDrawing = regionBeingDrawn(self) != NULL;
}
@end

int main(void)
{
    @autoreleasepool {
        DrawingLayer *layer = [DrawingLayer layer];
        expect([layer respondsToSelector: sel_registerName("regionBeingDrawn")], "a layer answers regionBeingDrawn");
        expect(regionBeingDrawn(layer) == NULL, "no region outside drawing");
        layer.bounds = CGRectMake(0, 0, 50, 50);
        [layer setNeedsDisplay];
        [layer displayIfNeeded];
        expect(draws == 1, "-displayIfNeeded drew the layer");
        expect(!regionWhileDrawing, "no region while -display draws a layer in no window");
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
