/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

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

#import <AppKit/NSDynamicNamedColor.h>

#define MAX_DYNAMIC_NAMED_ACTIVE 16

@interface NSColor (NSDynamicNamedColorPrivate)
- (NSColor *) _resolvedColor;
@end

typedef struct {
    const void *items[MAX_DYNAMIC_NAMED_ACTIVE];
    int count;
} DynamicActiveStack;

static __thread DynamicActiveStack gDynamicActiveStack = {{NULL}, 0};

static BOOL dynamicStackContains(const void *obj) {
    for (int i = 0; i < gDynamicActiveStack.count; i++) {
        if (gDynamicActiveStack.items[i] == obj)
            return YES;
    }
    return NO;
}

static NSColor *beginDynamicResolve(NSDynamicNamedColor *self) {
    NSColor *current = self;
    while ([current isKindOfClass: [NSDynamicNamedColor class]]) {
        if (gDynamicActiveStack.count >= MAX_DYNAMIC_NAMED_ACTIVE || dynamicStackContains(current))
            return nil;
        gDynamicActiveStack.items[gDynamicActiveStack.count++] = current;
        NSColor *next = [(NSDynamicNamedColor *) current resolvedColor];
        if (next == nil || dynamicStackContains(next))
            return nil;
        current = next;
    }
    return current;
}

// Keep all active dynamic receivers on the per-thread stack across the delegated
// call so cross-class cycles (e.g. NSDynamicNamedColor -> NSColor_dynamic -> self) unwind safely.
static void withResolvedColor(NSDynamicNamedColor *self, void (^body)(NSColor *resolved)) {
    int saved = gDynamicActiveStack.count;
    @try {
        NSColor *resolved = beginDynamicResolve(self);
        if (resolved != nil)
            body(resolved);
    }
    @finally {
        gDynamicActiveStack.count = saved;
    }
}

@implementation NSDynamicNamedColor

- (NSColor *) resolvedColor {
    return nil;
}

- (NSColor *) _resolvedColor {
    __block NSColor *result = nil;
    withResolvedColor(self, ^(NSColor *resolved) {
        result = [resolved _resolvedColor];
    });
    return result;
}

- (NSColorType) type {
    return NSColorTypeCatalog;
}

- (NSColorSpaceName) colorSpaceName {
    __block NSColorSpaceName result = nil;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved colorSpaceName]; });
    return result;
}

- (NSColorSpace *) colorSpace {
    __block NSColorSpace *result = nil;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved colorSpace]; });
    return result;
}

- (NSInteger) numberOfComponents {
    __block NSInteger result = 0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved numberOfComponents]; });
    return result;
}

- (void) getComponents: (CGFloat *) components {
    withResolvedColor(self, ^(NSColor *resolved) { [resolved getComponents: components]; });
}

- (void) getWhite: (CGFloat *) white alpha: (CGFloat *) alpha {
    __block BOOL ok = NO;
    withResolvedColor(self, ^(NSColor *resolved) {
        [resolved getWhite: white alpha: alpha];
        ok = YES;
    });
    if (!ok) {
        if (white != NULL) *white = 0.0;
        if (alpha != NULL) *alpha = 0.0;
    }
}

- (void) getRed: (CGFloat *) red
          green: (CGFloat *) green
           blue: (CGFloat *) blue
          alpha: (CGFloat *) alpha
{
    __block BOOL ok = NO;
    withResolvedColor(self, ^(NSColor *resolved) {
        [resolved getRed: red green: green blue: blue alpha: alpha];
        ok = YES;
    });
    if (!ok) {
        if (red != NULL) *red = 0.0;
        if (green != NULL) *green = 0.0;
        if (blue != NULL) *blue = 0.0;
        if (alpha != NULL) *alpha = 0.0;
    }
}

- (void) getHue: (CGFloat *) hue
        saturation: (CGFloat *) saturation
        brightness: (CGFloat *) brightness
             alpha: (CGFloat *) alpha
{
    __block BOOL ok = NO;
    withResolvedColor(self, ^(NSColor *resolved) {
        [resolved getHue: hue saturation: saturation brightness: brightness alpha: alpha];
        ok = YES;
    });
    if (!ok) {
        if (hue != NULL) *hue = 0.0;
        if (saturation != NULL) *saturation = 0.0;
        if (brightness != NULL) *brightness = 0.0;
        if (alpha != NULL) *alpha = 0.0;
    }
}

- (void) getCyan: (CGFloat *) cyan
         magenta: (CGFloat *) magenta
          yellow: (CGFloat *) yellow
           black: (CGFloat *) black
           alpha: (CGFloat *) alpha
{
    __block BOOL ok = NO;
    withResolvedColor(self, ^(NSColor *resolved) {
        [resolved getCyan: cyan magenta: magenta yellow: yellow black: black alpha: alpha];
        ok = YES;
    });
    if (!ok) {
        if (cyan != NULL) *cyan = 0.0;
        if (magenta != NULL) *magenta = 0.0;
        if (yellow != NULL) *yellow = 0.0;
        if (black != NULL) *black = 0.0;
        if (alpha != NULL) *alpha = 0.0;
    }
}

- (CGFloat) whiteComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved whiteComponent]; });
    return result;
}

- (CGFloat) redComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved redComponent]; });
    return result;
}

- (CGFloat) greenComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved greenComponent]; });
    return result;
}

- (CGFloat) blueComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved blueComponent]; });
    return result;
}

- (CGFloat) hueComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved hueComponent]; });
    return result;
}

- (CGFloat) saturationComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved saturationComponent]; });
    return result;
}

- (CGFloat) brightnessComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved brightnessComponent]; });
    return result;
}

- (CGFloat) cyanComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved cyanComponent]; });
    return result;
}

- (CGFloat) magentaComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved magentaComponent]; });
    return result;
}

- (CGFloat) yellowComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved yellowComponent]; });
    return result;
}

- (CGFloat) blackComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved blackComponent]; });
    return result;
}

- (CGFloat) alphaComponent {
    __block CGFloat result = 0.0;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved alphaComponent]; });
    return result;
}

- (NSColorListName) catalogNameComponent {
    __block NSColorListName result = nil;
    withResolvedColor(self, ^(NSColor *resolved) {
        if ([resolved type] == NSColorTypeCatalog &&
            [resolved methodForSelector: _cmd] != [NSColor instanceMethodForSelector: _cmd])
            result = [resolved catalogNameComponent];
    });
    return result;
}

- (NSColorName) colorNameComponent {
    __block NSColorName result = nil;
    withResolvedColor(self, ^(NSColor *resolved) {
        if ([resolved type] == NSColorTypeCatalog &&
            [resolved methodForSelector: _cmd] != [NSColor instanceMethodForSelector: _cmd])
            result = [resolved colorNameComponent];
    });
    return result;
}

- (NSImage *) patternImage {
    __block NSImage *result = nil;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved patternImage]; });
    return result;
}

- (CGColorRef) CGColor {
    __block CGColorRef result = NULL;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved CGColor]; });
    return result;
}

- (NSColor *) colorUsingColorSpace: (NSColorSpace *) space {
    __block NSColor *result = nil;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved colorUsingColorSpace: space]; });
    return result;
}

- (NSColor *) colorUsingColorSpaceName: (NSColorSpaceName) colorSpace {
    return [self colorUsingColorSpaceName: colorSpace device: nil];
}

- (NSColor *) colorUsingColorSpaceName: (NSColorSpaceName) colorSpace
                                device: (NSDictionary<NSString *, id> *) device
{
    __block NSColor *result = nil;
    withResolvedColor(self, ^(NSColor *resolved) {
        result = [resolved colorUsingColorSpaceName: colorSpace device: device];
    });
    return result;
}

- (NSColor *) colorUsingType: (NSColorType) type {
    if ([self type] == type)
        return self;
    __block NSColor *result = nil;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved colorUsingType: type]; });
    return result;
}

- (NSColor *) colorWithAlphaComponent: (CGFloat) alpha {
    __block NSColor *result = nil;
    withResolvedColor(self, ^(NSColor *resolved) { result = [resolved colorWithAlphaComponent: alpha]; });
    return result;
}

- (void) set {
    withResolvedColor(self, ^(NSColor *resolved) { [resolved set]; });
}

- (void) setFill {
    withResolvedColor(self, ^(NSColor *resolved) { [resolved setFill]; });
}

- (void) setStroke {
    withResolvedColor(self, ^(NSColor *resolved) { [resolved setStroke]; });
}

- (void) encodeWithCoder: (NSCoder *) coder {
    NSColorListName catalogName = [self catalogNameComponent];
    NSColorName colorName = [self colorNameComponent];
    __block BOOL encoded = NO;

    withResolvedColor(self, ^(NSColor *resolved) {
        if (catalogName != nil && colorName != nil) {
            NSColor *fallback = [resolved colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if ([coder allowsKeyedCoding]) {
                [coder encodeInt: 6 forKey: @"NSColorSpace"];
                [coder encodeObject: catalogName forKey: @"NSCatalogName"];
                [coder encodeObject: colorName forKey: @"NSColorName"];
                if (fallback != nil && fallback != self)
                    [coder encodeObject: fallback forKey: @"NSColor"];
            } else {
                uint8_t space = 6;
                [coder encodeValueOfObjCType: "c" at: &space];
                [coder encodeValuesOfObjCTypes: "@@@", &catalogName, &colorName, &fallback];
            }
            encoded = YES;
            return;
        }
        [resolved encodeWithCoder: coder];
        encoded = YES;
    });

    if (!encoded) {
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ can not encodeWithCoder:%@: color has no resolved representation",
                            [self class], [coder class]];
    }
}

- (BOOL) respondsToSelector: (SEL) aSelector {
    if ([super respondsToSelector: aSelector])
        return YES;
    __block BOOL responds = NO;
    withResolvedColor(self, ^(NSColor *resolved) { responds = [resolved respondsToSelector: aSelector]; });
    return responds;
}

- (id) forwardingTargetForSelector: (SEL) aSelector {
    __block id target = nil;
    withResolvedColor(self, ^(NSColor *resolved) {
        if ([resolved respondsToSelector: aSelector])
            target = resolved;
    });
    if (target != nil)
        return target;
    return [super forwardingTargetForSelector: aSelector];
}

@end
