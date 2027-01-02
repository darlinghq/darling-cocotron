/* Copyright (c) 2008 Sijmen Mulder

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/NSBezierPath.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSColorSpace.h>
#import <Foundation/Foundation.h>
#import <AppKit/NSGradient.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSRaise.h>

@implementation NSGradient

static void evaluate(void *info, CGFloat const *input, CGFloat *output) {
    NSGradient *self = (NSGradient *) info;
    CGFloat **components = self->_components;
    CGFloat *locations = self->_locations;

    // Find where we are within the gradient location range - this will
    // establish which color pair we are blending between
    NSInteger colorIndex = 0;
    for (colorIndex = 0; colorIndex < self->_numberOfColors; colorIndex++) {
        if (locations[colorIndex] >= input[0]) {
            // We've found the right side of the color range
            break;
        }
    }

    NSInteger startColorIndex = 0, endColorIndex = 0;
    // it could be right at the limit
    if (colorIndex >= self->_numberOfColors) {
        startColorIndex = endColorIndex = self->_numberOfColors - 1;
    } else {
        endColorIndex = colorIndex;
        // Start index must then be the preceding index
        startColorIndex = colorIndex - 1;
        if (startColorIndex < 0) {
            // Make sure we don't go out of range to the left
            startColorIndex = 0;
        }
    }

    // Now here's the tricky part, we need to find out the ratio between the two
    // colors. This means figuring out the distance between the two and then
    // figuring out how far along we are between them
    CGFloat start = locations[startColorIndex];
    CGFloat length = locations[endColorIndex] - locations[startColorIndex];
    CGFloat offset = input[0] - start;

    CGFloat ratio = 0;
    // Make sure we don't divide by 0!
    if (length > 0) {
        ratio = offset / length;
    }

    // now blend all the components using the ratio
    NSInteger componentIndex;
    for (componentIndex = 0; componentIndex < self->_numberOfComponents;
         componentIndex++) {
        output[componentIndex] =
                (components[startColorIndex][componentIndex] +
                 (ratio * (components[endColorIndex][componentIndex] -
                           components[startColorIndex][componentIndex])));
    }
}

- initWithStartingColor: (NSColor *) startingColor
            endingColor: (NSColor *) endingColor
{
    NSArray *colors =
            [NSArray arrayWithObjects: startingColor, endingColor, nil];
    CGFloat locations[2] = {0.0, 1.0};

    return [self initWithColors: colors
                    atLocations: locations
                     colorSpace: [NSColorSpace deviceRGBColorSpace]];
}

- initWithColors: (NSArray *) colors {
    NSAssert([colors count] > 1, @"A gradient needs at least 2 colors!");
    NSInteger count = [colors count];
    CGFloat locations[count];
    NSInteger i;

    for (i = 0; i < count; i++)
        locations[i] = i / (CGFloat)(count - 1);

    return [self initWithColors: colors
                    atLocations: locations
                     colorSpace: [NSColorSpace deviceRGBColorSpace]];
}

- initWithColorsAndLocations: (NSColor *) firstColor, ... {
    NSMutableArray *colors = [NSMutableArray array];
    CGFloat locations[256]; // FIXME: seems reasonable for now
    NSInteger i;

    va_list arguments;

    va_start(arguments, firstColor);

    NSColor *color = firstColor;
    for (i = 0; color != nil && i < 256; i++) {
        [colors addObject: color];
        locations[i] = va_arg(arguments, double);
        color = va_arg(arguments, NSColor *);
    }

    va_end(arguments);

    return [self initWithColors: colors
                    atLocations: locations
                     colorSpace: [NSColorSpace deviceRGBColorSpace]];
}

- initWithColors: (NSArray *) colors
        atLocations: (const CGFloat *) locations
         colorSpace: (NSColorSpace *) colorSpace
{
    if (colorSpace == nil)
        colorSpace = [NSColorSpace deviceRGBColorSpace];

    // nil for a color that cannot be converted, which includes every space
    // that is not gray, RGB or CMYK.
    NSMutableArray *converted = [NSMutableArray array];
    for (NSColor *color in colors) {
        NSColor *result = [color colorUsingColorSpace: colorSpace];
        if (result == nil) {
            [self release];
            return nil;
        }
        [converted addObject: result];
    }

    _colorSpace = [colorSpace retain];
    _numberOfColors = [converted count];
    _numberOfComponents = [colorSpace numberOfColorComponents] + 1;
    _components = NSZoneMalloc(NULL, sizeof(CGFloat *) * _numberOfColors);
    _locations = NSZoneMalloc(NULL, sizeof(CGFloat) * _numberOfColors);

    NSInteger i;

    for (i = 0; i < _numberOfColors; i++) {
        _components[i] =
                NSZoneMalloc(NULL, sizeof(CGFloat) * _numberOfComponents);
        [[converted objectAtIndex: i] getComponents: _components[i]];

        _locations[i] = locations[i];
    }

    return self;
}

+ (BOOL) supportsSecureCoding {
    return YES;
}

// The keys are those of an archive made on macOS: an array of dictionaries with a color and its place. The color space is
// left out, because the colors are always converted to device RGB here.
static NSString *const gradientColorsKey = @"NSGradientColorArray";
static NSString *const gradientColorKey = @"NSGradientColor";
static NSString *const gradientPositionKey = @"NSGradientPosition";

- (void) encodeWithCoder: (NSCoder *) coder {
    NSMutableArray *stops = [NSMutableArray arrayWithCapacity: _numberOfColors];
    for (NSInteger i = 0; i < _numberOfColors; i++) {
        NSColor *color = [NSColor colorWithDeviceRed: _components[i][0] green: _components[i][1] blue: _components[i][2]
                                               alpha: _components[i][3]];
        [stops addObject: [NSDictionary dictionaryWithObjectsAndKeys: color, gradientColorKey,
            [NSNumber numberWithDouble: _locations[i]], gradientPositionKey, nil]];
    }
    if ([coder allowsKeyedCoding])
        [coder encodeObject: stops forKey: gradientColorsKey];
    else
        [coder encodeObject: stops];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    NSArray *stops;
    if ([coder allowsKeyedCoding])
        stops = [coder decodeObjectOfClasses: [NSSet setWithObjects: [NSArray class], [NSDictionary class], [NSString class],
                                                                     [NSColor class], [NSNumber class], nil]
                                      forKey: gradientColorsKey];
    else
        stops = [coder decodeObject];

    NSUInteger count = [stops isKindOfClass: [NSArray class]] ? [stops count] : 0;
    NSMutableArray *colors = [NSMutableArray arrayWithCapacity: count];
    NSMutableData *data = [NSMutableData dataWithLength: count * sizeof(CGFloat)];
    CGFloat *locations = [data mutableBytes];
    for (NSDictionary *stop in count != 0 ? stops : nil) {
        if (![stop isKindOfClass: [NSDictionary class]])
            break;
        NSColor *color = [stop objectForKey: gradientColorKey];
        NSNumber *position = [stop objectForKey: gradientPositionKey];
        if (![color isKindOfClass: [NSColor class]] || ![position isKindOfClass: [NSNumber class]])
            break;
        locations[[colors count]] = [position doubleValue];
        [colors addObject: color];
    }
    if (count == 0 || [colors count] != count) {
        [self release];
        return nil;
    }
    return [self initWithColors: colors atLocations: locations colorSpace: [NSColorSpace deviceRGBColorSpace]];
}

- (void) dealloc {
    NSInteger i;

    [_colorSpace release];

    for (i = 0; i < _numberOfColors; i++)
        NSZoneFree(NULL, _components[i]);

    NSZoneFree(NULL, _components);
    NSZoneFree(NULL, _locations);

    [super dealloc];
}

- (CGFunctionRef) _newShadingFunction {
    CGFunctionCallbacks callbacks = {0, evaluate, NULL};

    return CGFunctionCreate(self, 1, NULL, _numberOfComponents, NULL,
                            &callbacks);
}

- (void) drawFromPoint: (NSPoint) startingPoint
               toPoint: (NSPoint) endingPoint
               options: (NSGradientDrawingOptions) options
{
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    CGFunctionRef function = [self _newShadingFunction];
    CGShadingRef shading = CGShadingCreateAxial(
            [_colorSpace CGColorSpace], startingPoint, endingPoint, function,
            (options & NSGradientDrawsBeforeStartingLocation) != 0,
            (options & NSGradientDrawsAfterEndingLocation) != 0);

    CGContextDrawShading(context, shading);

    CGFunctionRelease(function);
    CGShadingRelease(shading);
}

- (void) drawFromCenter: (NSPoint) startCenter
                 radius: (CGFloat) startRadius
               toCenter: (NSPoint) endCenter
                 radius: (CGFloat) endRadius
                options: (NSGradientDrawingOptions) options
{
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    CGFunctionRef function = [self _newShadingFunction];
    CGShadingRef shading = CGShadingCreateRadial(
            [_colorSpace CGColorSpace], startCenter, startRadius, endCenter,
            endRadius, function,
            (options & NSGradientDrawsBeforeStartingLocation) != 0,
            (options & NSGradientDrawsAfterEndingLocation) != 0);

    CGContextDrawShading(context, shading);

    CGFunctionRelease(function);
    CGShadingRelease(shading);
}

- (void) drawInRect: (NSRect) rect angle: (CGFloat) angle {
    if (_numberOfColors < 2 || NSIsEmptyRect(rect))
        return;

    CGPoint start; // start coordinate of gradient
    CGPoint end;   // end coordinate of gradient
    // tanSize is the rectangle size for atan2 operation. It is the size of the
    // rect in relation to the offset start point
    CGPoint tanSize;

    angle = (CGFloat) fmod(angle, 360);
    if (angle < 0)
        angle += 360;

    if (angle < 90) {
        start = CGPointMake(rect.origin.x, rect.origin.y);
        tanSize = CGPointMake(rect.size.width, rect.size.height);
    } else if (angle < 180) {
        start = CGPointMake(rect.origin.x + rect.size.width, rect.origin.y);
        tanSize = CGPointMake(-rect.size.width, rect.size.height);
    } else if (angle < 270) {
        start = CGPointMake(rect.origin.x + rect.size.width,
                            rect.origin.y + rect.size.height);
        tanSize = CGPointMake(-rect.size.width, -rect.size.height);
    } else {
        start = CGPointMake(rect.origin.x, rect.origin.y + rect.size.height);
        tanSize = CGPointMake(rect.size.width, -rect.size.height);
    }

    CGFloat radAngle = angle / 180 * M_PI; // Angle in radians
    // The trig for this is difficult to describe without an illustration, so
    // I'm attaching an illustration to Cocotron issue number 438 along with
    // this patch
    CGFloat distanceToEnd = cos(atan2(tanSize.y, tanSize.x) - radAngle) *
                            sqrt(rect.size.width * rect.size.width +
                                 rect.size.height * rect.size.height);
    end = CGPointMake(cos(radAngle) * distanceToEnd + start.x,
                      sin(radAngle) * distanceToEnd + start.y);

    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    CGContextSaveGState(context);
    CGContextClipToRect(context, rect);
    [self drawFromPoint: start
                toPoint: end
                options: NSGradientDrawsBeforeStartingLocation |
                         NSGradientDrawsAfterEndingLocation];
    CGContextRestoreGState(context);
}

- (void) drawInBezierPath: (NSBezierPath *) path angle: (CGFloat) angle {
    if ([NSGraphicsContext currentContext] == nil || [path isEmpty])
        return;

    NSRect rect = [path bounds];
    [NSGraphicsContext saveGraphicsState];

    [path addClip];
    [self drawInRect: rect angle: angle];

    [NSGraphicsContext restoreGraphicsState];
}

- (void) drawInRect: (NSRect) rect relativeCenterPosition: (NSPoint) center {
    if (_numberOfColors < 2 || NSIsEmptyRect(rect))
        return;

    // Documented: a point at the middle of the rectangle grows into the
    // smallest circle around the relative center that covers the rectangle.
    NSPoint middle = NSMakePoint(NSMidX(rect), NSMidY(rect));
    CGFloat dx = center.x * rect.size.width / 2;
    CGFloat dy = center.y * rect.size.height / 2;
    CGFloat radius = hypot(rect.size.width / 2 + fabs(dx),
                           rect.size.height / 2 + fabs(dy));

    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    CGContextSaveGState(context);
    CGContextClipToRect(context, rect);
    // Partly covered edge pixels can have their centers past the end circle
    [self drawFromCenter: middle
                  radius: 0
                toCenter: NSMakePoint(middle.x + dx, middle.y + dy)
                  radius: radius
                 options: NSGradientDrawsAfterEndingLocation];
    CGContextRestoreGState(context);
}

- (void) drawInBezierPath: (NSBezierPath *) path
        relativeCenterPosition: (NSPoint) center
{
    if ([NSGraphicsContext currentContext] == nil || [path isEmpty])
        return;

    [NSGraphicsContext saveGraphicsState];
    [path addClip];
    [self drawInRect: [path bounds] relativeCenterPosition: center];
    [NSGraphicsContext restoreGraphicsState];
}

- (NSColorSpace *) colorSpace {
    return _colorSpace;
}

- (NSInteger) numberOfColorStops {
    return _numberOfColors;
}

- (void) getColor: (NSColor **) color
         location: (CGFloat *) location
          atIndex: (NSInteger) index
{
    if (index < 0 || index >= _numberOfColors)
        [NSException raise: NSRangeException
                    format: @"-[NSGradient getColor:location:atIndex:]: "
                            @"no color stop %ld", (long) index];

    if (location)
        *location = _locations[index];

    if (color)
        *color = [NSColor colorWithColorSpace: _colorSpace
                                   components: _components[index]
                                        count: _numberOfComponents];
}

- (NSColor *) interpolatedColorAtLocation: (CGFloat) location {
    CGFloat input[1] = {location};
    // room for CMYK and alpha
    CGFloat output[5];

    evaluate(self, input, output);

    return [NSColor colorWithColorSpace: _colorSpace
                             components: output
                                  count: _numberOfComponents];
}

- (instancetype) copyWithZone: (NSZone *) zone {
    // NSGradient is immutable
    return [self retain];
}

@end
