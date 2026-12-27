// Copyright (C) 2026 Lubos Dolezel
//
// A key path of a layer that leads through an array, such as sublayers.<name>.opacity, goes to the
// first element with that name. A name that no element has reads as nil and is ignored when set.
// Passes on macOS 26.7.3.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #cond); } } while (0)

static CALayer *layerNamed(NSString *name, float opacity) {
    CALayer *layer = [CALayer layer];
    layer.name = name;
    layer.opacity = opacity;
    return layer;
}

int main(void) {
    @autoreleasepool {
        CALayer *layer = [CALayer layer];
        CALayer *a = layerNamed(@"a", 0.5), *b = layerNamed(@"b", 0.25), *secondA = layerNamed(@"a", 0.75);
        CALayer *c = layerNamed(@"c", 1);

        // No sublayers yet.
        CHECK([layer valueForKeyPath: @"sublayers.a.opacity"] == nil);
        [layer setValue: @1 forKeyPath: @"sublayers.a.opacity"];

        layer.sublayers = @[a, b, secondA];
        [b addSublayer: c];

        CHECK([layer valueForKeyPath: @"sublayers.a"] == a);
        CHECK([[layer valueForKeyPath: @"sublayers.a.opacity"] isEqual: @0.5]);
        [layer setValue: @0.125 forKeyPath: @"sublayers.a.opacity"];
        CHECK(a.opacity == 0.125 && b.opacity == 0.25 && secondA.opacity == 0.75);

        // Further arrays and struct members.
        [layer setValue: @7 forKeyPath: @"sublayers.b.sublayers.c.position.x"];
        CHECK(c.position.x == 7);
        CHECK([[layer valueForKeyPath: @"sublayers.b.sublayers.c.position.x"] isEqual: @7]);
        [layer setValue: @2 forKeyPath: @"sublayers.a.transform.scale"];
        CHECK(a.transform.m11 == 2);

        // The component after the array is always a name, never a key of all elements.
        CHECK([layer valueForKeyPath: @"sublayers.none"] == nil);
        CHECK([layer valueForKeyPath: @"sublayers.none.opacity"] == nil);
        [layer setValue: @1 forKeyPath: @"sublayers.none.opacity"];
        CHECK([layer valueForKeyPath: @"sublayers.opacity"] == nil);
        CHECK([layer valueForKeyPath: @"sublayers.@count"] == nil);
        [layer setValue: @1 forKeyPath: @"sublayers.opacity"];
        CHECK(a.opacity == 0.125 && b.opacity == 0.25 && secondA.opacity == 0.75);

        // A path that ends at an element replaces it.
        CALayer *newA = layerNamed(@"new", 1);
        [layer setValue: newA forKeyPath: @"sublayers.a"];
        [layer setValue: layerNamed(@"d", 1) forKeyPath: @"sublayers.none"];
        CHECK([layer.sublayers count] == 3 && [layer.sublayers objectAtIndex: 0] == newA);
        CHECK([layer.sublayers objectAtIndex: 1] == b && [layer.sublayers objectAtIndex: 2] == secondA);
        CHECK(newA.superlayer == layer && a.superlayer == nil);
        BOOL raised = NO;
        @try {
            [layer setValue: nil forKeyPath: @"sublayers.b"];
        } @catch (NSException *exception) {
            raised = [[exception name] isEqualToString: NSInvalidArgumentException];
        }
        CHECK(raised && [layer.sublayers count] == 3);

        // An array under a key of its own.
        [layer setValue: @[c] forKey: @"mine"];
        [layer setValue: @0.5 forKeyPath: @"mine.c.opacity"];
        CHECK(c.opacity == 0.5 && [layer valueForKeyPath: @"mine.c"] == c);
        // An element without a name ends the search.
        [layer setValue: @[b, @1, c] forKey: @"mine"];
        CHECK([layer valueForKeyPath: @"mine.b"] == b && [layer valueForKeyPath: @"mine.c"] == nil);

        // Paths that do not lead through an array.
        CALayer *mask = layerNamed(@"m", 1);
        layer.mask = mask;
        [layer setValue: @3 forKeyPath: @"mask.position.y"];
        CHECK(mask.position.y == 3 && [[layer valueForKeyPath: @"mask.name"] isEqual: @"m"]);
        [layer setValue: @4 forKeyPath: @"bounds.size.width"];
        CHECK(layer.bounds.size.width == 4);

        // Each rect goes through its own property.
        CALayer *rects = [CALayer layer];
        rects.bounds = CGRectMake(1, 2, 30, 40);
        rects.position = CGPointMake(115, 220);
        CHECK([[rects valueForKeyPath: @"frame.origin.x"] isEqual: @100]);
        CHECK([[rects valueForKeyPath: @"frame.origin"] isEqual: [NSValue valueWithPoint: NSMakePoint(100, 200)]]);
        CHECK([[rects valueForKeyPath: @"bounds.origin.y"] isEqual: @2]);
        CHECK([[rects valueForKeyPath: @"bounds.size"] isEqual: [NSValue valueWithSize: NSMakeSize(30, 40)]]);
        CHECK([[rects valueForKeyPath: @"contentsRect.size.height"] isEqual: @1]);
        [rects setValue: @10 forKeyPath: @"frame.origin.x"];
        CHECK(rects.position.x == 25 && rects.position.y == 220);
        [rects setValue: @0.5 forKeyPath: @"contentsRect.origin.y"];
        CHECK(CGRectEqualToRect(rects.contentsRect, CGRectMake(0, 0.5, 1, 1)));
        BOOL readRaised = NO, setRaised = NO;
        @try {
            [rects valueForKeyPath: @"bounds.other"];
        } @catch (NSException *exception) {
            readRaised = [[exception name] isEqualToString: NSUndefinedKeyException];
        }
        @try {
            [rects setValue: @1 forKeyPath: @"bounds.other"];
        } @catch (NSException *exception) {
            setRaised = [[exception name] isEqualToString: NSUndefinedKeyException];
        }
        CHECK(readRaised && setRaised);
    }
    printf(failures ? "FAIL: %d checks\n" : "PASS\n", failures);
    return failures != 0;
}
