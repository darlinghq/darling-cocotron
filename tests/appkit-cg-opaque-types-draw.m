/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Smoke test for drawing through the public CoreGraphics reference types in a
// real window: a CGContext from the window's graphics context, a CGPath, a
// CGColor, a CGImage made from a bitmap context, a CGGradient and a layer
// with a CGColor and CGPath. Run it with DARLING_APPKIT_BACKEND=x11 and
// =wayland; it prints the backend it got and checks pixels read back through
// the view.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s: %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition) {
        failures++;
    }
}

@interface DrawView : NSView
@end

@implementation DrawView

- (void)drawRect:(NSRect)dirty {
    CGContextRef context = [[NSGraphicsContext currentContext] CGContext];

    CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
    CGContextSetFillColorWithColor(context, red);
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, CGRectMake(0, 0, 40, 40));
    CGContextAddPath(context, path);
    CGContextFillPath(context);
    CGPathRelease(path);
    CGColorRelease(red);

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(NULL, 8, 8, 8, 0, space, kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(bitmap, 0, 0, 1, 1);
    CGContextFillRect(bitmap, CGRectMake(0, 0, 8, 8));
    CGImageRef image = CGBitmapContextCreateImage(bitmap);
    CGContextDrawImage(context, CGRectMake(50, 0, 40, 40), image);
    CGImageRelease(image);
    CGContextRelease(bitmap);

    CGFloat components[8] = {0, 1, 0, 1, 0, 1, 0, 1};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, NULL, 2);
    CGContextSaveGState(context);
    CGContextClipToRect(context, CGRectMake(100, 0, 40, 40));
    CGContextDrawLinearGradient(context, gradient, CGPointMake(100, 0), CGPointMake(140, 0), 0);
    CGContextRestoreGState(context);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
}

@end

static BOOL pixelIs(NSBitmapImageRep *rep, NSInteger x, NSInteger y, CGFloat r, CGFloat g, CGFloat b) {
    NSColor *color = [[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace genericRGBColorSpace]];
    return color && fabs(color.redComponent - r) < 0.05 && fabs(color.greenComponent - g) < 0.05 &&
           fabs(color.blueComponent - b) < 0.05;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        id display = [NSClassFromString(@"NSDisplay") performSelector:@selector(currentDisplay)];
        printf("backend: %s\n", NSStringFromClass([display class]).UTF8String);

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        DrawView *view = [[DrawView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        view.wantsLayer = YES;
        window.contentView = view;

        CAShapeLayer *shape = [CAShapeLayer layer];
        CGColorRef green = CGColorCreateGenericRGB(0, 1, 0, 1);
        shape.fillColor = green;
        CGPathRef rect = CGPathCreateWithRect(CGRectMake(0, 0, 10, 10), NULL);
        shape.path = rect;
        expect(CGColorEqualToColor(shape.fillColor, green), "a CAShapeLayer keeps the CGColor it was given");
        expect(CGPathEqualToPath(shape.path, rect), "a CAShapeLayer keeps the CGPath it was given");
        CGPathRelease(rect);
        CGColorRelease(green);

        [window orderFront:nil];
        [view display];

        NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
        [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
        expect(pixelIs(rep, 20, 80, 1, 0, 0), "a filled CGPath shows in the view");
        expect(pixelIs(rep, 70, 80, 0, 0, 1), "a CGImage drawn into the context shows in the view");
        expect(pixelIs(rep, 120, 80, 0, 1, 0), "a CGGradient drawn into the context shows in the view");
        [window close];
    }
    printf(failures ? "FAIL: %d checks failed\n" : "PASS: drawing through the CG reference types works\n", failures);
    return failures ? 1 : 0;
}
