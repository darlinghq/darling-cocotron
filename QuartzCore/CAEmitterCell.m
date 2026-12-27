/*
 This file is part of Darling.

 Copyright (C) 2025 Darling Developers

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <QuartzCore/CAEmitterCell.h>
#import <QuartzCore/CALayer.h>
#include <pthread.h>
#import "CAKeyedCoding.h"
#import "CALayerInternal.h"

// A cell stores the values that were set, by property name. A property that was never set reads as
// its entry in the style dictionary, then as its default. Defaults, storage and the archive layout
// were observed on macOS 26.7.3. Test: tests/quartzcore-emitter-cell.m.

static NSDictionary *cellDefaults;

static void makeCellDefaults(void) {
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat components[4] = {1, 1, 1, 1};
    CGColorRef white = CGColorCreate(srgb, components);
    CGColorSpaceRelease(srgb);
    cellDefaults = [[NSDictionary alloc] initWithObjectsAndKeys:
            (id) white, @"color",
            [NSNumber numberWithBool: YES], @"enabled",
            [NSNumber numberWithDouble: 1.0], @"scale",
            [NSValue valueWithRect: NSMakeRect(0, 0, 1, 1)], @"contentsRect",
            [NSNumber numberWithDouble: 1.0], @"contentsScale",
            kCAFilterLinear, @"minificationFilter",
            kCAFilterLinear, @"magnificationFilter",
            [NSNumber numberWithFloat: 1.0f], @"speed",
            [NSNumber numberWithDouble: INFINITY], @"duration",
            kCAFillModeRemoved, @"fillMode",
            nil];
    CGColorRelease(white);
}

// The properties archived as plain numbers.
static NSArray *numberKeys(void) {
    return [NSArray arrayWithObjects:
        @"birthRate", @"lifetime", @"lifetimeRange", @"emissionLatitude", @"emissionLongitude",
        @"emissionRange", @"velocity", @"velocityRange", @"xAcceleration", @"yAcceleration",
        @"zAcceleration", @"scale", @"scaleRange", @"scaleSpeed", @"spin", @"spinRange", @"redRange",
        @"greenRange", @"blueRange", @"alphaRange", @"redSpeed", @"greenSpeed", @"blueSpeed", @"alphaSpeed",
        @"contentsScale", @"minificationFilterBias", @"enabled", @"autoreverses", @"beginTime", @"duration",
        @"repeatCount", @"repeatDuration", @"speed", @"timeOffset",
        nil];
}

static NSArray *stringKeys(void) {
    return [NSArray arrayWithObjects: @"name", @"minificationFilter", @"magnificationFilter", @"fillMode", nil];
}

@implementation CAEmitterCell

+ (instancetype) emitterCell {
    return [[[self alloc] init] autorelease];
}

+ (id) defaultValueForKey: (NSString *) key {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, makeCellDefaults);
    return [cellDefaults objectForKey: key];
}

- (instancetype) init {
    self = [super init];
    if (self != nil) {
        NS_EXTRA(CAEmitterCell, self)->_values = [[NSMutableDictionary alloc] init];
        NS_EXTRA(CAEmitterCell, self)->_undefinedKeyValues = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (void) dealloc {
    [NS_EXTRA(CAEmitterCell, self)->_values release];
    [NS_EXTRA(CAEmitterCell, self)->_undefinedKeyValues release];
    NS_EXTRA_FREE(CAEmitterCell, self);
    [super dealloc];
}

- (id) copyWithZone: (NSZone *) zone {
    CAEmitterCell *copy = [[[self class] allocWithZone: zone] init];
    @synchronized(self) {
        [NS_EXTRA(CAEmitterCell, copy)->_values setDictionary: NS_EXTRA(CAEmitterCell, self)->_values];
        [NS_EXTRA(CAEmitterCell, copy)->_undefinedKeyValues
                setDictionary: NS_EXTRA(CAEmitterCell, self)->_undefinedKeyValues];
    }
    return copy;
}

#pragma mark - Values

- (id) _cellValueForKey: (NSString *) key {
    id value;
    @synchronized(self) {
        value = [[[NS_EXTRA(CAEmitterCell, self)->_values objectForKey: key] retain] autorelease];
    }
    if (value == nil && ![key isEqualToString: @"style"])
        value = [[self style] objectForKey: key];
    if (value == nil)
        value = [[self class] defaultValueForKey: key];
    // A property set to nil is stored as a null, so that its default does not come back.
    if (value == [NSNull null])
        return nil;
    return value;
}

- (void) _setCellValue: (id) value forKey: (NSString *) key {
    @synchronized(self) {
        [NS_EXTRA(CAEmitterCell, self)->_values setObject: value ?: [NSNull null] forKey: key];
    }
}

- (BOOL) shouldArchiveValueForKey: (NSString *) key {
    @synchronized(self) {
        return [NS_EXTRA(CAEmitterCell, self)->_values objectForKey: key] != nil ||
               [NS_EXTRA(CAEmitterCell, self)->_undefinedKeyValues objectForKey: key] != nil;
    }
}

// Key-value coding calls this for numbers and rectangles: nil sets them to zero.
- (void) setNilValueForKey: (NSString *) key {
    if ([key isEqualToString: @"contentsRect"])
        [self setContentsRect: CGRectZero];
    else
        [self _setCellValue: [NSNumber numberWithInt: 0] forKey: key];
}

// Colors are objects to key-value coding.
- (id) valueForKey: (NSString *) key {
    if ([key isEqualToString: @"color"])
        return (id) [self color];
    return [super valueForKey: key];
}

- (void) setValue: (id) value forKey: (NSString *) key {
    if ([key isEqualToString: @"color"])
        [self setColor: (CGColorRef) value];
    else
        [super setValue: value forKey: key];
}

// A cell is a key-value coding container, as a layer is: it holds any value set for a key it has no
// property for.
- (id) valueForUndefinedKey: (NSString *) key {
    @synchronized(self) {
        return [[[NS_EXTRA(CAEmitterCell, self)->_undefinedKeyValues objectForKey: key] retain] autorelease];
    }
}

- (void) setValue: (id) value forUndefinedKey: (NSString *) key {
    @synchronized(self) {
        if (value != nil)
            [NS_EXTRA(CAEmitterCell, self)->_undefinedKeyValues setObject: value forKey: key];
        else
            [NS_EXTRA(CAEmitterCell, self)->_undefinedKeyValues removeObjectForKey: key];
    }
}

#pragma mark - Properties

#define NUMBER_PROPERTY(type, getter, setter, key, kind)                       \
    -(type) getter {                                                           \
        return (type) [[self _cellValueForKey: @ #key] doubleValue];           \
    }                                                                          \
    -(void) setter: (type) value {                                             \
        [self _setCellValue: [NSNumber numberWith##kind: value] forKey: @ #key]; \
    }

#define OBJECT_PROPERTY(type, getter, setter, ownership)                       \
    -(type) getter {                                                           \
        return [self _cellValueForKey: @ #getter];                             \
    }                                                                          \
    -(void) setter: (type) value {                                             \
        [self _setCellValue: [[value ownership] autorelease] forKey: @ #getter]; \
    }

NUMBER_PROPERTY(float, birthRate, setBirthRate, birthRate, Float)
NUMBER_PROPERTY(float, lifetime, setLifetime, lifetime, Float)
NUMBER_PROPERTY(float, lifetimeRange, setLifetimeRange, lifetimeRange, Float)
NUMBER_PROPERTY(CGFloat, emissionLatitude, setEmissionLatitude, emissionLatitude, Double)
NUMBER_PROPERTY(CGFloat, emissionLongitude, setEmissionLongitude, emissionLongitude, Double)
NUMBER_PROPERTY(CGFloat, emissionRange, setEmissionRange, emissionRange, Double)
NUMBER_PROPERTY(CGFloat, velocity, setVelocity, velocity, Double)
NUMBER_PROPERTY(CGFloat, velocityRange, setVelocityRange, velocityRange, Double)
NUMBER_PROPERTY(CGFloat, xAcceleration, setXAcceleration, xAcceleration, Double)
NUMBER_PROPERTY(CGFloat, yAcceleration, setYAcceleration, yAcceleration, Double)
NUMBER_PROPERTY(CGFloat, zAcceleration, setZAcceleration, zAcceleration, Double)
NUMBER_PROPERTY(CGFloat, scale, setScale, scale, Double)
NUMBER_PROPERTY(CGFloat, scaleRange, setScaleRange, scaleRange, Double)
NUMBER_PROPERTY(CGFloat, scaleSpeed, setScaleSpeed, scaleSpeed, Double)
NUMBER_PROPERTY(CGFloat, spin, setSpin, spin, Double)
NUMBER_PROPERTY(CGFloat, spinRange, setSpinRange, spinRange, Double)
NUMBER_PROPERTY(float, redRange, setRedRange, redRange, Float)
NUMBER_PROPERTY(float, greenRange, setGreenRange, greenRange, Float)
NUMBER_PROPERTY(float, blueRange, setBlueRange, blueRange, Float)
NUMBER_PROPERTY(float, alphaRange, setAlphaRange, alphaRange, Float)
NUMBER_PROPERTY(float, redSpeed, setRedSpeed, redSpeed, Float)
NUMBER_PROPERTY(float, greenSpeed, setGreenSpeed, greenSpeed, Float)
NUMBER_PROPERTY(float, blueSpeed, setBlueSpeed, blueSpeed, Float)
NUMBER_PROPERTY(float, alphaSpeed, setAlphaSpeed, alphaSpeed, Float)
NUMBER_PROPERTY(CGFloat, contentsScale, setContentsScale, contentsScale, Double)
NUMBER_PROPERTY(float, minificationFilterBias, setMinificationFilterBias, minificationFilterBias, Float)
NUMBER_PROPERTY(BOOL, isEnabled, setEnabled, enabled, Bool)
NUMBER_PROPERTY(BOOL, autoreverses, setAutoreverses, autoreverses, Bool)
NUMBER_PROPERTY(CFTimeInterval, beginTime, setBeginTime, beginTime, Double)
NUMBER_PROPERTY(CFTimeInterval, duration, setDuration, duration, Double)
NUMBER_PROPERTY(float, repeatCount, setRepeatCount, repeatCount, Float)
NUMBER_PROPERTY(CFTimeInterval, repeatDuration, setRepeatDuration, repeatDuration, Double)
NUMBER_PROPERTY(float, speed, setSpeed, speed, Float)
NUMBER_PROPERTY(CFTimeInterval, timeOffset, setTimeOffset, timeOffset, Double)

OBJECT_PROPERTY(NSString *, name, setName, copy)
OBJECT_PROPERTY(NSArray *, emitterCells, setEmitterCells, copy)
OBJECT_PROPERTY(NSDictionary *, style, setStyle, copy)
OBJECT_PROPERTY(id, contents, setContents, retain)
OBJECT_PROPERTY(NSString *, minificationFilter, setMinificationFilter, copy)
OBJECT_PROPERTY(NSString *, magnificationFilter, setMagnificationFilter, copy)
OBJECT_PROPERTY(CAMediaTimingFillMode, fillMode, setFillMode, copy)

- (CGRect) contentsRect {
    return NSRectToCGRect([[self _cellValueForKey: @"contentsRect"] rectValue]);
}

- (void) setContentsRect: (CGRect) value {
    [self _setCellValue: [NSValue valueWithRect: NSRectFromCGRect(value)] forKey: @"contentsRect"];
}

- (CGColorRef) color {
    return (CGColorRef) [self _cellValueForKey: @"color"];
}

- (void) setColor: (CGColorRef) value {
    [self _setCellValue: (id) value forKey: @"color"];
}

#pragma mark - Key paths

- (id) valueForKeyPath: (NSString *) path {
    id value = nil;

    if ([path hasPrefix: @"contentsRect."])
        value = CALayerGetRectComponent([self contentsRect], [path substringFromIndex: [@"contentsRect." length]]);
    else if (CALayerGetNamedElementPath(self, path, &value))
        return value;
    return value != nil ? value : [super valueForKeyPath: path];
}

- (void) setValue: (id) value forKeyPath: (NSString *) path {
    if ([path hasPrefix: @"contentsRect."]) {
        CGRect rect = [self contentsRect];

        if (CALayerSetRectComponent(&rect, [path substringFromIndex: [@"contentsRect." length]], value)) {
            [self setContentsRect: rect];
            return;
        }
    } else if (CALayerSetNamedElementPath(self, path, value)) {
        return;
    }
    [super setValue: value forKeyPath: path];
}

#pragma mark - Archiving

+ (BOOL) supportsSecureCoding {
    return YES;
}

// Only the values that were set are written; values of unknown keys are not.
- (void) encodeWithCoder: (NSCoder *) coder {
    CAArchiveWriter *writer = [CAArchiveWriter writerWithCoder: coder];

    for (NSString *key in [numberKeys() arrayByAddingObjectsFromArray: stringKeys()])
        if ([self shouldArchiveValueForKey: key] && [self _cellValueForKey: key] != nil)
            [writer encodeObject: [self _cellValueForKey: key] forKey: key];
    if ([self shouldArchiveValueForKey: @"contentsRect"])
        [writer encodeRect: [self contentsRect] forKey: @"contentsRect"];
    if ([self shouldArchiveValueForKey: @"color"])
        [writer encodeColor: [self color] forKey: @"color"];
    if ([self shouldArchiveValueForKey: @"contents"])
        [writer encodeContents: [self contents] forKey: @"contents"];
    if ([self shouldArchiveValueForKey: @"emitterCells"])
        [writer encodeArray: [self emitterCells] forKey: @"emitterCells"];
    if ([self shouldArchiveValueForKey: @"style"] && [self style] != nil) {
        LKNSDictionaryCodingProxy *proxy = [[LKNSDictionaryCodingProxy alloc] init];
        proxy->dict = [[NSMutableDictionary alloc] initWithDictionary: [self style]];
        [writer encodeObject: proxy forKey: @"style"];
        [proxy release];
    }
    [writer finish];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    CAArchiveReader *reader = [CAArchiveReader readerWithCoder: coder];
    self = [self init];
    if (self == nil)
        return nil;

    for (NSString *key in numberKeys()) {
        double number;
        if ([reader decodeDouble: &number forKey: key])
            [self setValue: [NSNumber numberWithDouble: number] forKey: key];
    }
    for (NSString *key in stringKeys()) {
        NSString *string = [reader decodeStringForKey: key];
        if (string != nil)
            [self setValue: string forKey: key];
    }
    CGRect rect;
    if ([reader decodeRect: &rect forKey: @"contentsRect"])
        [self setContentsRect: rect];
    CGColorRef color = [reader copyColorForKey: @"color"];
    if (color != NULL)
        [self setColor: color];
    CGColorRelease(color);
    id contents = [reader copyContentsForKey: @"contents"];
    if (contents != nil)
        [self setContents: contents];
    [contents release];
    NSArray *cells = [reader decodeArrayForKey: @"emitterCells"];
    if (cells != nil)
        [self setEmitterCells: cells];
    LKNSDictionaryCodingProxy *style =
            [reader decodeObjectOfClasses: [NSSet setWithObject: [LKNSDictionaryCodingProxy class]] forKey: @"style"];
    if (style != nil && style->dict != nil)
        [self setStyle: style->dict];
    return self;
}

@end
