// Copyright (C) 2026 Lubos Dolezel
//
// The attributes of a layer's filters are changed and animated through the key path filters.<name>.<attribute>,
// where the name is that of the filter. The layer changes a copy of the filter. Passes on macOS 26.7.3.
#import <CoreImage/CoreImage.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #cond); } } while (0)

// Answers with an animation from the present value, as a layer in a window does by itself.
@interface Delegate : NSObject {
@public
    NSMutableArray *_keys;
}
@end

@implementation Delegate
- (id) actionForLayer: (CALayer *) layer forKey: (NSString *) key {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: key];
    [_keys addObject: key];
    animation.fromValue = [layer valueForKeyPath: key];
    return animation;
}
@end

static CIFilter *blurNamed(NSString *name, int radius) {
    CIFilter *filter = [CIFilter filterWithName: @"CIGaussianBlur"];
    [filter setValue: [NSNumber numberWithInt: radius] forKey: @"inputRadius"];
    [filter setName: name];
    return filter;
}

int main(void) {
    @autoreleasepool {
        CALayer *layer = [CALayer layer];
        CIFilter *a = blurNamed(@"a", 1), *b = blurNamed(@"b", 2);
        CHECK(a != nil && b != nil);
        if (failures)
            return 1;
        layer.filters = @[a, b];
        CHECK([[layer valueForKeyPath: @"filters.b.inputRadius"] isEqual: @2]);
        CHECK([layer valueForKeyPath: @"filters.none.inputRadius"] == nil);

        Delegate *delegate = [Delegate new];
        delegate->_keys = [NSMutableArray new];
        layer.delegate = (id) delegate;
        [layer setValue: @5 forKeyPath: @"filters.b.inputRadius"];
        CHECK([[layer valueForKeyPath: @"filters.b.inputRadius"] isEqual: @5]);
        CHECK([[b valueForKey: @"inputRadius"] isEqual: @2]);
        CHECK([layer.filters count] == 2 && [layer.filters objectAtIndex: 0] == a && [layer.filters objectAtIndex: 1] != b);
        CHECK([delegate->_keys containsObject: @"filters.b.inputRadius"]);
        CABasicAnimation *animation = (CABasicAnimation *) [layer animationForKey: @"filters.b.inputRadius"];
        CHECK([animation.keyPath isEqual: @"filters.b.inputRadius"] && [animation.fromValue isEqual: @2]);
        layer.delegate = nil;

        [layer setValue: @NO forKeyPath: @"filters.a.enabled"];
        CHECK([[layer valueForKeyPath: @"filters.a.enabled"] isEqual: @NO] && [a isEnabled]);
        [layer setValue: @7 forKeyPath: @"filters.none.inputRadius"];
        CHECK([layer.filters count] == 2);
        CIFilter *c = blurNamed(@"c", 3);
        [layer setValue: c forKeyPath: @"filters.a"];
        CHECK([layer.filters objectAtIndex: 0] == c && [layer.filters count] == 2);

        layer.backgroundFilters = @[a];
        [layer setValue: @4 forKeyPath: @"backgroundFilters.a.inputRadius"];
        CHECK([[layer valueForKeyPath: @"backgroundFilters.a.inputRadius"] isEqual: @4]);
        CHECK([[a valueForKey: @"inputRadius"] isEqual: @1]);
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
