// CFLAGS: -framework Foundation -framework QuartzCore -framework CoreGraphics
// -[CALayer setNeedsDisplay] calls -setNeedsDisplayInRect: with CGRectInfinite, and -setNeedsDisplayInRect: does not
// call -setNeedsDisplay. Qt's Metal layer forwards the first to the second itself; with the calls the other way round
// the two never returned and MuseScore Studio 4 ran out of stack at start. Every expected value was measured on macOS
// 26.7.3 with this file. Needs no display.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures, plain, inRect;
static CGRect last;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    fflush(stdout);
    if (!ok) failures++;
}

@interface RectLayer : CALayer
@end
@implementation RectLayer
- (void) setNeedsDisplayInRect: (CGRect) rect { inRect++; last = rect; [super setNeedsDisplayInRect: rect]; }
@end

@interface PlainLayer : CALayer
@end
@implementation PlainLayer
- (void) setNeedsDisplay { plain++; [super setNeedsDisplay]; }
@end

// Does not call super, so nothing marks the layer.
@interface SwallowLayer : CALayer
@end
@implementation SwallowLayer
- (void) setNeedsDisplayInRect: (CGRect) rect { inRect++; }
@end

// The shape of Qt's QMetalLayer.
@interface ForwardingLayer : CAMetalLayer
@end
@implementation ForwardingLayer
- (void) setNeedsDisplay { plain++; [self setNeedsDisplayInRect: CGRectInfinite]; }
- (void) setNeedsDisplayInRect: (CGRect) rect { inRect++; last = rect; [super setNeedsDisplayInRect: rect]; }
@end

static CALayer *fresh(Class class) {
    plain = inRect = 0;
    last = CGRectZero;
    return [class layer];
}

int main(void) {
    @autoreleasepool {
        CGRect part = CGRectMake(1, 2, 3, 4);

        CALayer *layer = fresh([CALayer class]);
        expect(![layer needsDisplay], "a new layer does not need display");
        [layer setNeedsDisplayInRect: CGRectZero];
        expect([layer needsDisplay], "an empty rectangle marks the layer too");

        layer = fresh([RectLayer class]);
        [layer setNeedsDisplay];
        expect(inRect == 1 && CGRectIsInfinite(last), "-setNeedsDisplay calls -setNeedsDisplayInRect: with CGRectInfinite");
        expect([layer needsDisplay], "-setNeedsDisplay marks the layer");

        layer = fresh([RectLayer class]);
        [layer setNeedsDisplayInRect: part];
        expect(inRect == 1 && CGRectEqualToRect(last, part), "-setNeedsDisplayInRect: runs once with its rectangle");

        layer = fresh([PlainLayer class]);
        [layer setNeedsDisplayInRect: part];
        expect(plain == 0, "-setNeedsDisplayInRect: does not call -setNeedsDisplay");
        expect([layer needsDisplay], "-setNeedsDisplayInRect: marks the layer");

        layer = fresh([SwallowLayer class]);
        [layer setNeedsDisplay];
        expect(inRect == 1 && ![layer needsDisplay], "an override that does not call super keeps the layer unmarked");

        layer = fresh([ForwardingLayer class]);
        [layer setNeedsDisplay];
        expect(plain == 1 && inRect == 1 && [layer needsDisplay], "a subclass that forwards the same way returns");
    }
    return failures ? 1 : 0;
}
