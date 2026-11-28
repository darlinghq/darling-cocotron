/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import <AppKit/NSColor_CGColor.h>
#import <AppKit/NSColor_catalog.h>
#import <AppKit/NSDisplay.h>
#import <AppKit/NSGraphics.h>

@interface NSColor (NSAppKitPrivate)
- (CGColorRef) CGColorRef;
- (NSColor *) _resolvedColor;
@end

void NSColorSetCatalogColor(NSColorListName catalogName, NSColorName colorName,
                            NSColor *color);
NSColor *NSColorGetCatalogColor(NSColorListName catalogName,
                                NSColorName colorName);
void NSColorInitializeDynamicSystemColors(void);

@implementation NSColor_catalog

- (NSColorType) type {
    return NSColorTypeCatalog;
}

- initWithCatalogName: (NSColorListName) catalogName
            colorName: (NSColorName) colorName
                color: (NSColor *) color
{
    _catalogName = [catalogName copy];
    _colorName = [colorName copy];
    _color = [color copy];
    return self;
}

- (void) dealloc {
    [_colorName release];
    [_catalogName release];
    [_color release];
    NSDeallocateObject(self);
    return;
    [super dealloc];
}

- (BOOL) isEqual: otherObject {
    if (self == otherObject)
        return YES;

    if ([otherObject isKindOfClass: [self class]]) {
        NSColor_catalog *other = otherObject;

        return ([_catalogName isEqualToString: other->_catalogName] &&
                [_colorName isEqualToString: other->_colorName]);
    }

    return NO;
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ catalogName: %@ colorName: %@>",
                                       [[self class] description], _catalogName,
                                       _colorName];
}

+ (NSColor *) colorWithCatalogName: (NSColorListName) catalogName
                         colorName: (NSColorName) colorName
{
    NSColorInitializeDynamicSystemColors();

    // The display's own colors come first, then the ones registered through
    // +colorWithCatalogName:colorName:color:. A name in neither has no color.
    NSColor *color = [[NSDisplay currentDisplay] colorWithName: colorName];

    if (color == nil)
        color = NSColorGetCatalogColor(catalogName, colorName);
    if (color == nil)
        return nil;

    return [[[self alloc] initWithCatalogName: catalogName
                                    colorName: colorName
                                        color: color] autorelease];
}

+ (NSColor *) colorWithCatalogName: (NSColorListName) catalogName
                         colorName: (NSColorName) colorName
                             color: (NSColor *) color
{
    if (NSColorGetCatalogColor(catalogName, colorName) == nil)
        NSColorSetCatalogColor(catalogName, colorName, color);

    return [[[self alloc] initWithCatalogName: catalogName
                                    colorName: colorName
                                        color: color] autorelease];
}

+ (NSColor *) colorWithArchivedCatalogName: (NSColorListName) catalogName
                                 colorName: (NSColorName) colorName
                             fallbackColor: (NSColor *) fallback
{
    NSColorInitializeDynamicSystemColors();
    NSColor *named = NSColorGetCatalogColor(catalogName, colorName);

    return [[[self alloc] initWithCatalogName: catalogName
                                    colorName: colorName
                                        color: named ? named : fallback]
            autorelease];
}

- (NSColorSpaceName) colorSpaceName {
    return NSNamedColorSpace;
}

- (NSColorSpace *) colorSpace {
    // QUIRK: a catalog color has no color space of its own; asking for it raises
    // NSInvalidArgumentException (convert the color to a color space first). Not documented.
    // Evidence: black-box observation on macOS 26.7.3 (tier 2, MAC-EVIDENCE MC26.5).
    // Test: tests/appkit-api-batch.m (catalog color colorSpace raises)
    [NSException raise: NSInvalidArgumentException
                format: @"-[%@ colorSpace]: catalog colors have no color space; convert the color first",
                        NSStringFromClass([self class])];
    return nil;
}

- (NSColorListName) catalogNameComponent {
    return _catalogName;
}

- (NSColorName) colorNameComponent {
    return _colorName;
}

- (NSImage *) patternImage {
    return [_color patternImage];
}

- (CGColorRef) CGColor {
    if (_color != nil)
        return [_color CGColor];

    return nil;
}

- (NSColor *) colorUsingColorSpace: (NSColorSpace *) space {
    return [[self _resolvedColor] colorUsingColorSpace: space];
}

- (NSColor *) colorUsingColorSpaceName: (NSColorSpaceName) colorSpace {
    return [self colorUsingColorSpaceName: colorSpace device: nil];
}

- (NSColor *) colorUsingColorSpaceName: (NSColorSpaceName) colorSpace
                                device: (NSDictionary *) device
{
    if ([colorSpace isEqualToString: [self colorSpaceName]])
        return self;

    // Return the converted color without replacing _color: the result is
    // autoreleased, so storing it would leave this color with a dangling
    // backing color once the pool drains.
    return [_color colorUsingColorSpaceName: colorSpace device: device];
}

- (CGColorRef) CGColorRef {
    return [self CGColor];
}

- (void) setFill {
    [_color setFill];
}

- (void) setStroke {
    [_color setStroke];
}

// The color the catalog entry stands for now (a dynamic one resolves for the current appearance).
- (NSColor *) _resolvedColor {
    return [_color _resolvedColor];
}

- (CGFloat) alphaComponent {
    return [[self _resolvedColor] alphaComponent];
}

// A catalog color has no alpha of its own: the color it stands for now with the given alpha, as macOS answers (the
// base class has no color to give the alpha to, and answers nil).
- (NSColor *) colorWithAlphaComponent: (CGFloat) alpha {
    return [[self _resolvedColor] colorWithAlphaComponent: alpha];
}

@end
