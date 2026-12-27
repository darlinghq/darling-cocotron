// Copyright (C) 2026 Lubos Dolezel
//
// CAEmitterCell: +emitterCell, the default values, the property storage (a value that was set, then
// the style dictionary, then the default), key-value coding, copying and keyed archiving.
// Passes on macOS 26.7.3. `enabled` is only used through its accessors: on macOS key-value coding
// and archiving raise for it.
// darling issue 5662: Keka hung in +[CAEmitterCell emitterCell], an unrecognized selector.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #cond); } } while (0)

@interface SparkCell : CAEmitterCell
@end
@implementation SparkCell
@end

static BOOL isWhite(CGColorRef color) {
    if (color == NULL || CGColorGetNumberOfComponents(color) != 4)
        return NO;
    const CGFloat *c = CGColorGetComponents(color);
    return c[0] == 1 && c[1] == 1 && c[2] == 1 && c[3] == 1;
}

static void testDefaults(void) {
    CAEmitterCell *cell = [CAEmitterCell emitterCell];

    CHECK([cell isMemberOfClass: [CAEmitterCell class]]);
    CHECK([[SparkCell emitterCell] isMemberOfClass: [SparkCell class]]);
    CHECK(cell.name == nil && cell.contents == nil && cell.emitterCells == nil && cell.style == nil);
    CHECK(cell.enabled);
    CHECK(isWhite(cell.color));
    CHECK(CGRectEqualToRect(cell.contentsRect, CGRectMake(0, 0, 1, 1)));
    CHECK(cell.contentsScale == 1 && cell.minificationFilterBias == 0);
    CHECK([cell.minificationFilter isEqualToString: kCAFilterLinear]);
    CHECK([cell.magnificationFilter isEqualToString: kCAFilterLinear]);
    CHECK(cell.birthRate == 0 && cell.lifetime == 0 && cell.lifetimeRange == 0);
    CHECK(cell.velocity == 0 && cell.emissionRange == 0 && cell.yAcceleration == 0);
    CHECK(cell.scale == 1 && cell.scaleRange == 0 && cell.scaleSpeed == 0 && cell.spin == 0);
    CHECK(cell.redRange == 0 && cell.alphaSpeed == 0);
    CHECK(cell.speed == 1 && isinf(cell.duration) && cell.beginTime == 0 && !cell.autoreverses);
    CHECK([cell.fillMode isEqualToString: kCAFillModeRemoved]);

    CHECK([[CAEmitterCell defaultValueForKey: @"scale"] isEqual: @1]);
    CHECK([[CAEmitterCell defaultValueForKey: @"enabled"] isEqual: @YES]);
    CHECK([CAEmitterCell defaultValueForKey: @"birthRate"] == nil);
}

static void testStorage(void) {
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    NSMutableString *name = [NSMutableString stringWithString: @"a"];
    NSMutableArray *cells = [NSMutableArray arrayWithObject: [CAEmitterCell emitterCell]];

    CHECK(![cell shouldArchiveValueForKey: @"name"] && ![cell shouldArchiveValueForKey: @"scale"]);
    cell.name = name;
    [name appendString: @"b"];
    CHECK([cell.name isEqualToString: @"a"] && [cell shouldArchiveValueForKey: @"name"]);
    cell.emitterCells = cells;
    [cells removeAllObjects];
    CHECK([cell.emitterCells count] == 1);
    cell.scale = 1;
    CHECK([cell shouldArchiveValueForKey: @"scale"]);

    // nil is a value of its own: the default does not come back.
    cell.color = NULL;
    CHECK(cell.color == NULL);
    cell.magnificationFilter = nil;
    CHECK(cell.magnificationFilter == nil);
    [cell setValue: nil forKey: @"scale"];
    CHECK(cell.scale == 0);
    [cell setValue: nil forKey: @"contentsRect"];
    CHECK(CGRectIsEmpty(cell.contentsRect));

    cell.enabled = NO;
    CHECK(!cell.enabled);

    cell = [CAEmitterCell emitterCell];
    cell.style = @{@"velocity": @12, @"scale": @3};
    CHECK(cell.velocity == 12 && cell.scale == 3);
    cell.scale = 2;
    CHECK(cell.scale == 2);
}

static void testKeyValueCoding(void) {
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 0.5);

    [cell setValue: @"2.5" forKey: @"birthRate"];
    CHECK(cell.birthRate == 2.5f);
    [cell setValue: (id) red forKey: @"color"];
    CHECK(cell.color == red && [cell valueForKey: @"color"] == (id) red);
    [cell setValue: [NSValue valueWithRect: NSMakeRect(0, 0, 0.25, 1)] forKey: @"contentsRect"];
    CHECK(cell.contentsRect.size.width == 0.25);
    CHECK([[cell valueForKey: @"contentsRect"] rectValue].size.width == 0.25);

    CHECK([cell valueForKey: @"madeUp"] == nil);
    [cell setValue: @"v" forKey: @"madeUp"];
    CHECK([[cell valueForKey: @"madeUp"] isEqual: @"v"]);
    CGColorRelease(red);
}

static CAEmitterCell *configuredCell(void) {
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 0.5);
    SparkCell *spark = [SparkCell emitterCell];

    spark.name = @"spark";
    cell.name = @"fire";
    cell.contents = @"picture";
    cell.birthRate = 7;
    cell.scale = 0.25;
    cell.velocity = 100;
    cell.speed = 2;
    cell.contentsRect = CGRectMake(0, 0, 0.5, 0.5);
    cell.fillMode = kCAFillModeBoth;
    cell.style = @{@"lifetime": @4};
    cell.color = red;
    cell.emitterCells = @[spark];
    [cell setValue: @"v" forKey: @"madeUp"];
    CGColorRelease(red);
    return cell;
}

// Every number has storage of its own, and survives an archive.
static void testNumbers(void) {
    NSArray *keys = @[@"birthRate", @"lifetime", @"lifetimeRange", @"emissionLatitude", @"emissionLongitude",
        @"emissionRange", @"velocity", @"velocityRange", @"xAcceleration", @"yAcceleration", @"zAcceleration", @"scale",
        @"scaleRange", @"scaleSpeed", @"spin", @"spinRange", @"redRange", @"greenRange", @"blueRange", @"alphaRange",
        @"redSpeed", @"greenSpeed", @"blueSpeed", @"alphaSpeed", @"contentsScale", @"minificationFilterBias",
        @"beginTime", @"duration", @"repeatCount", @"repeatDuration", @"speed", @"timeOffset"];
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    for (NSUInteger i = 0; i < [keys count]; i++)
        [cell setValue: @(i + 2.5) forKey: [keys objectAtIndex: i]];
    cell.autoreverses = YES;

    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: cell requiringSecureCoding: YES error: NULL];
    CHECK(data != nil);
    CAEmitterCell *decoded =
            data ? [NSKeyedUnarchiver unarchivedObjectOfClass: [CAEmitterCell class] fromData: data error: NULL] : nil;
    for (NSUInteger i = 0; i < [keys count]; i++) {
        NSString *key = [keys objectAtIndex: i];
        if ([[cell valueForKey: key] doubleValue] != i + 2.5 || [[decoded valueForKey: key] doubleValue] != i + 2.5) {
            failures++;
            printf("FAIL: %s is %s, decoded %s, expected %g\n", [key UTF8String],
                   [[[cell valueForKey: key] description] UTF8String],
                   [[[decoded valueForKey: key] description] UTF8String], i + 2.5);
        }
    }
    CHECK(decoded.autoreverses);

    // nil sets a number to zero, and the zero is archived.
    cell = [CAEmitterCell emitterCell];
    [cell setValue: nil forKey: @"speed"];
    data = [NSKeyedArchiver archivedDataWithRootObject: cell requiringSecureCoding: YES error: NULL];
    CHECK(data != nil);
    decoded = data ? [NSKeyedUnarchiver unarchivedObjectOfClass: [CAEmitterCell class] fromData: data error: NULL] : nil;
    CHECK(decoded != nil && decoded.speed == 0);
}

static void testCopy(void) {
    CAEmitterCell *cell = configuredCell();
    CAEmitterCell *copy = [cell copy];

    CHECK(copy != cell && [copy isMemberOfClass: [CAEmitterCell class]]);
    CHECK(copy.birthRate == 7 && copy.scale == 0.25 && [copy.name isEqualToString: @"fire"]);
    CHECK(copy.color == cell.color);
    CHECK([copy.emitterCells objectAtIndex: 0] == [cell.emitterCells objectAtIndex: 0]);
    CHECK([[copy valueForKey: @"madeUp"] isEqual: @"v"]);
    copy.birthRate = 9;
    CHECK(cell.birthRate == 7);
}

static void testArchive(void) {
    NSError *error = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: configuredCell() requiringSecureCoding: YES error: &error];
    NSSet *classes = [NSSet setWithObjects: [CAEmitterCell class], [SparkCell class], nil];
    CHECK(data != nil);
    CAEmitterCell *cell = data ? [NSKeyedUnarchiver unarchivedObjectOfClasses: classes fromData: data error: &error] : nil;

    CHECK([cell isMemberOfClass: [CAEmitterCell class]]);
    CHECK([cell.name isEqualToString: @"fire"]);
    CHECK(cell.birthRate == 7 && cell.scale == 0.25 && cell.velocity == 100 && cell.speed == 2);
    CHECK(cell.contentsRect.size.width == 0.5 && [cell.fillMode isEqualToString: kCAFillModeBoth]);
    CHECK(cell.lifetime == 4);
    CHECK([cell.contents isEqual: @"picture"]);
    CHECK(cell.color != NULL && fabs(CGColorGetAlpha(cell.color) - 0.5) < 0.001);
    CHECK([cell.emitterCells count] == 1);
    CHECK([[cell.emitterCells firstObject] isKindOfClass: [SparkCell class]]);
    CHECK([[[cell.emitterCells firstObject] name] isEqualToString: @"spark"]);
    // Unset values stay unset, values of unknown keys are not archived.
    CHECK(![cell shouldArchiveValueForKey: @"spin"]);
    CHECK([cell valueForKey: @"madeUp"] == nil);
}

int main(void) {
    @autoreleasepool {
        testDefaults();
        testStorage();
        testKeyValueCoding();
        testNumbers();
        testCopy();
        testArchive();
    }
    printf(failures ? "FAIL: %d checks\n" : "PASS\n", failures);
    return failures != 0;
}
