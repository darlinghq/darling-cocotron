// Copyright (C) 2026 Lubos Dolezel
//
// Key paths that start at a CAEmitterCell: emitterCells.<name>.<key> goes to the first nested cell with
// the name, as from a layer, and contentsRect.size.width reaches the member of the rect.
// Passes on macOS 26.7.3.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #cond); } } while (0)

static CAEmitterCell *cellNamed(NSString *name, float birthRate) {
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    cell.name = name;
    cell.birthRate = birthRate;
    return cell;
}

static NSString *raised(void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *exception) {
        return [exception name];
    }
    return nil;
}

int main(void) {
    @autoreleasepool {
        CAEmitterCell *root = cellNamed(@"root", 1);

        // No nested cells yet.
        CHECK([root valueForKeyPath: @"emitterCells.fire.birthRate"] == nil);
        [root setValue: @1 forKeyPath: @"emitterCells.fire.birthRate"];

        CAEmitterCell *fire = cellNamed(@"fire", 2), *smoke = cellNamed(@"smoke", 3), *secondFire = cellNamed(@"fire", 4);
        CAEmitterCell *deep = cellNamed(@"deep", 5);
        smoke.emitterCells = @[deep];
        root.emitterCells = @[fire, smoke, secondFire];

        CHECK([root valueForKeyPath: @"emitterCells.fire"] == fire);
        CHECK([[root valueForKeyPath: @"emitterCells.fire.birthRate"] isEqual: @2]);
        [root setValue: @20 forKeyPath: @"emitterCells.fire.birthRate"];
        CHECK(fire.birthRate == 20 && smoke.birthRate == 3 && secondFire.birthRate == 4);
        [root setValue: @50 forKeyPath: @"emitterCells.smoke.emitterCells.deep.birthRate"];
        CHECK(deep.birthRate == 50);
        CHECK([[root valueForKeyPath: @"emitterCells.smoke.emitterCells.deep.birthRate"] isEqual: @50]);

        // From the layer down.
        CAEmitterLayer *layer = [CAEmitterLayer layer];
        layer.emitterCells = @[root];
        [layer setValue: @0.5 forKeyPath: @"emitterCells.root.emitterCells.smoke.contentsRect.size.width"];
        CHECK(smoke.contentsRect.size.width == 0.5 && smoke.contentsRect.size.height == 1);

        // The component after the array is always a name.
        CHECK([root valueForKeyPath: @"emitterCells.none"] == nil);
        CHECK([root valueForKeyPath: @"emitterCells.none.birthRate"] == nil);
        [root setValue: @1 forKeyPath: @"emitterCells.none.birthRate"];
        CHECK([root valueForKeyPath: @"emitterCells.birthRate"] == nil);
        CHECK([root valueForKeyPath: @"emitterCells.@count"] == nil);

        // A path that ends at a cell replaces it.
        CAEmitterCell *water = cellNamed(@"water", 9);
        [root setValue: water forKeyPath: @"emitterCells.fire"];
        [root setValue: cellNamed(@"other", 1) forKeyPath: @"emitterCells.none"];
        CHECK([root.emitterCells count] == 3 && [root.emitterCells objectAtIndex: 0] == water);
        CHECK([root valueForKeyPath: @"emitterCells.fire"] == secondFire);
        CHECK([raised(^{ [root setValue: nil forKeyPath: @"emitterCells.water"]; }) isEqual: NSInvalidArgumentException]);
        CHECK([root.emitterCells count] == 3);

        // The members of contentsRect.
        CAEmitterCell *cell = cellNamed(@"cell", 1);
        CHECK([[cell valueForKeyPath: @"contentsRect.size.width"] isEqual: @1]);
        [cell setValue: @0.25 forKeyPath: @"contentsRect.origin.x"];
        [cell setValue: @0.5 forKeyPath: @"contentsRect.size.height"];
        CHECK(CGRectEqualToRect(cell.contentsRect, CGRectMake(0.25, 0, 1, 0.5)));
        CHECK([[cell valueForKeyPath: @"contentsRect.origin"] isEqual: [NSValue valueWithPoint: NSMakePoint(0.25, 0)]]);
        CHECK([[cell valueForKeyPath: @"contentsRect.size"] isEqual: [NSValue valueWithSize: NSMakeSize(1, 0.5)]]);
        [cell setValue: [NSValue valueWithPoint: NSMakePoint(0.5, 0.125)] forKeyPath: @"contentsRect.origin"];
        [cell setValue: [NSValue valueWithSize: NSMakeSize(0.25, 0.75)] forKeyPath: @"contentsRect.size"];
        CHECK(CGRectEqualToRect(cell.contentsRect, CGRectMake(0.5, 0.125, 0.25, 0.75)));
        [cell setValue: @0.375 forKeyPath: @"contentsRect.origin.y"];
        CHECK([[cell valueForKeyPath: @"contentsRect.origin.y"] isEqual: @0.375] && cell.contentsRect.origin.x == 0.5);
        [cell setValue: nil forKeyPath: @"contentsRect.origin.x"];
        CHECK(CGRectEqualToRect(cell.contentsRect, CGRectMake(0, 0.375, 0.25, 0.75)));
        CHECK([raised(^{ [cell valueForKeyPath: @"contentsRect.other"]; }) isEqual: NSUndefinedKeyException]);
        CHECK([raised(^{ [cell setValue: @1 forKeyPath: @"contentsRect.size.other"]; }) isEqual: NSUndefinedKeyException]);

        // A cell has no position; other keys hold any object.
        CHECK([cell valueForKeyPath: @"position.x"] == nil);
        [cell setValue: @[deep, smoke] forKey: @"mine"];
        CHECK([[cell valueForKeyPath: @"mine.smoke.birthRate"] isEqual: @3]);
        cell.style = @{@"some": @{@"key": @7}};
        CHECK([[cell valueForKeyPath: @"style.some.key"] isEqual: @7]);
        CHECK([[cell valueForKeyPath: @"name.length"] isEqual: @4]);
    }
    printf(failures ? "FAIL: %d checks\n" : "PASS\n", failures);
    return failures != 0;
}
