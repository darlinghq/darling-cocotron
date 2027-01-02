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

#import "../private-include/AppKit/DarlingDisplay.h"
#import <AppKit/NSColor_CGColor.h>
#import <Foundation/NSLock.h>
#import <Foundation/NSNull.h>
#include <pthread.h>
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

@interface NSColor_catalog ()
- initWithCatalogName: (NSColorListName) catalogName
            colorName: (NSColorName) colorName
                color: (NSColor *) color;
@end

// QUIRK: the colors of the System catalog (+controlTextColor, +textColor, +windowBackgroundColor, ... and
// +colorWithCatalogName:@"System" colorName:...) are shared instances that live as long as the process: every call
// for a name answers the same object, and an application may keep one without retaining it, as it may keep the named
// constant colors (NSColor.m). Not documented. Evidence: black-box observation (tier 2) on macOS 26.7.3 (x86_64)
// and macOS 27.3 (arm64): tests/appkit-color-system-catalog-shared.m passes there, so each call for a name answers
// the same object, the catalog lookup answers that object too, and objects kept without a retain stay usable after
// the autorelease pools drain.
// Test: tests/appkit-color-system-catalog-shared.m
// A shared color stands for the catalog's entry: when the System color list replaces the color of a name, the next
// call answers a new shared color, and the old one stays alive for whoever kept it.
static NSMutableDictionary *systemCatalogColors;
static NSMutableDictionary *systemCatalogSources;
static NSMutableArray *retiredSystemCatalogColors;
static NSLock *systemCatalogLock;
static pthread_once_t systemCatalogOnce = PTHREAD_ONCE_INIT;
static pthread_once_t unknownSystemColorOnce = PTHREAD_ONCE_INIT;

// A system color of an archive that is missing here is a gap in Darling's
// catalog. Its name comes from the app's files, so it stays out of the log.
static void logUnknownSystemColor(void) {
    NSLog(@"AppKit: a system color of an archive is not in the catalog, its archived value is used");
}

static void systemCatalogSetUp(void) {
    systemCatalogColors = [[NSMutableDictionary alloc] init];
    systemCatalogSources = [[NSMutableDictionary alloc] init];
    retiredSystemCatalogColors = [[NSMutableArray alloc] init];
    systemCatalogLock = [[NSLock alloc] init];
}

// The shared System catalog color of the name, which stands for color. The display's colors are the same for a
// name for the life of the process (the display makes a new object for each lookup); a color of the System color
// list is the same entry while the list keeps that object.
static NSColor *sharedSystemCatalogColor(NSColorName colorName, NSColor *color, BOOL fromDisplay) {
    pthread_once(&systemCatalogOnce, systemCatalogSetUp);
    [systemCatalogLock lock];
    NSColor *shared = [systemCatalogColors objectForKey: colorName];
    id source = fromDisplay ? (id) [NSNull null] : (id) color;
    if (shared == nil || [systemCatalogSources objectForKey: colorName] != source) {
        if (shared != nil)
            [retiredSystemCatalogColors addObject: shared];
        shared = [[NSColor_catalog alloc] initWithCatalogName: @"System" colorName: colorName color: color];
        [systemCatalogColors setObject: shared forKey: colorName];
        [systemCatalogSources setObject: source forKey: colorName];
        [shared release];
    }
    [[shared retain] autorelease];
    [systemCatalogLock unlock];
    return shared;
}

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
    NSDisplay *display = [NSDisplay currentDisplay];
    NSColor *color =
            display != nil ? [display colorWithName: colorName] : [DarlingDisplay systemColorWithName: colorName];
    BOOL fromDisplay = color != nil;

    if (color == nil)
        color = NSColorGetCatalogColor(catalogName, colorName);
    if (color == nil)
        return nil;

    if ([catalogName isEqualToString: @"System"])
        return sharedSystemCatalogColor(colorName, color, fromDisplay);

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

    NSColor *named;
    if ([catalogName isEqualToString: @"System"]) {
        // Known as +colorWithCatalogName:colorName: knows it, the display's own
        // names included: the shared color of the name.
        NSColor *shared = [self colorWithCatalogName: catalogName colorName: colorName];
        if (shared != nil)
            return shared;
        pthread_once(&unknownSystemColorOnce, logUnknownSystemColor);
        named = nil;
    } else {
        named = NSColorGetCatalogColor(catalogName, colorName);
    }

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
