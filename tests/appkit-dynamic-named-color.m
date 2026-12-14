/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

// NSDynamicNamedColor subclasses (Xcode's _DVTDynamicColor) override -resolvedColor; the color's value is that color.
#import <AppKit/AppKit.h>
#import <AppKit/NSDynamicNamedColor+Private.h> // private header, found through the AppKit source dir

@interface TestDynamicColor : NSDynamicNamedColor
@end
@implementation TestDynamicColor
- (NSColor *) resolvedColor {
    return [NSColor redColor];
}
@end

// Leaves the name nil, as Xcode's subclasses may. An sRGB color is tagged NSNamedColorSpace, which is what made
// -encodeWithCoder: reach the abstract -catalogNameComponent when the class reported itself a catalog color.
@interface SRGBColor : NSDynamicNamedColor
@end
@implementation SRGBColor
- (NSColor *) resolvedColor {
    return [NSColor colorWithSRGBRed: 1 green: 0 blue: 0 alpha: 1];
}
@end

// Overrides -colorSpace: -numberOfComponents still raises as for any catalog color (macOS 26.7.3 and Mojave).
@interface GrayColorSpaceColor : TestDynamicColor
@end
@implementation GrayColorSpaceColor
- (NSColorSpace *) colorSpace {
    return [NSColorSpace genericGrayColorSpace];
}
@end

@interface NestedColor : NSDynamicNamedColor
@end
@implementation NestedColor
- (NSColor *) resolvedColor {
    return [[[TestDynamicColor alloc] initWithName: @"inner"] autorelease];
}
@end

@interface SelfColor : NSDynamicNamedColor
@end
@implementation SelfColor
- (NSColor *) resolvedColor {
    return self;
}
@end

@interface NoResolveColor : NSDynamicNamedColor
@end
@implementation NoResolveColor
@end

static int failures = 0;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static BOOL raises(NSColor *c) {
    @try {
        [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil];
    } @catch (NSException *e) {
        return YES;
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSColor *c = [[[TestDynamicColor alloc] initWithName: @"test"] autorelease];
        NSColor *rgb = nil;
        @try {
            rgb = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil];
        } @catch (NSException *e) {
            CHECK(0, "colorUsingColorSpaceName:device: raised %s", [[e reason] UTF8String]);
        }
        CGFloat r = -1, g = -1, b = -1, a = -1;
        [rgb getRed: &r green: &g blue: &b alpha: &a];
        CHECK(rgb != nil && r == 1 && g == 0 && b == 0 && a == 1, "components %g %g %g %g", r, g, b, a);
        @try {
            [c set];
        } @catch (NSException *e) {
            CHECK(0, "-set raised %s", [[e reason] UTF8String]);
        }
        CHECK([[c colorNameComponent] isEqualToString: @"test"], "name");
        CHECK([c type] == NSColorTypeCatalog, "type");
        CHECK([c CGColor] != NULL, "CGColor");
        // test_quirk_components_raise_like_a_catalog_color
        {
            BOOL raisedCount = NO, raisedComponents = NO;
            NSString *reason = nil;
            @try { [c numberOfComponents]; } @catch (NSException *e) { raisedCount = [[e name] isEqualToString: NSInvalidArgumentException]; reason = [e reason]; }
            CGFloat components[8];
            @try { [c getComponents: components]; } @catch (NSException *e) { raisedComponents = [[e name] isEqualToString: NSInvalidArgumentException]; }
            CHECK(raisedCount && raisedComponents, "numberOfComponents and getComponents: raise NSInvalidArgumentException");
            CHECK([reason isEqualToString: @"*** -numberOfComponents not valid for the NSColor Catalog color: (null) test; need to first convert colorspace."], "reason: %s", [reason UTF8String]);
            CHECK([c catalogNameComponent] == nil, "catalogNameComponent is nil");
        }

        NSColor *gray = [[[GrayColorSpaceColor alloc] initWithName: @"gray"] autorelease];
        {
            BOOL raised = NO;
            @try { [gray numberOfComponents]; } @catch (NSException *e) { raised = YES; }
            CHECK(raised, "numberOfComponents of a color that overrides colorSpace raises too");
        }

        NSColor *nested = [[[NestedColor alloc] init] autorelease];
        CHECK([nested colorNameComponent] == nil && [[nested description] length] > 0, "nil name");
        CHECK([nested redComponent] == 1 && [nested alphaComponent] == 1, "nested dynamic color");

        // Archiving a nil-named color that resolves to sRGB must not raise, and decodes to the resolved color.
        NSColor *srgb = [[[SRGBColor alloc] init] autorelease];
        @try {
            NSData *data = [NSKeyedArchiver archivedDataWithRootObject: srgb requiringSecureCoding: NO error: NULL];
            NSColor *back = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSColor class] fromData: data error: NULL];
            CGFloat br = -1;
            [[back colorUsingColorSpaceName: NSCalibratedRGBColorSpace] getRed: &br green: NULL blue: NULL alpha: NULL];
            CHECK(br == 1, "archive round trip red %g", br);
        } @catch (NSException *e) {
            CHECK(0, "archiving raised %s", [[e reason] UTF8String]);
        }

        CHECK(raises([[[NoResolveColor alloc] init] autorelease]), "no resolved color did not raise");
        CHECK(raises([[[SelfColor alloc] init] autorelease]), "self-resolving color did not raise");
    }
    if (failures) {
        printf("FAIL: %d failure(s)\n", failures);
        return 1;
    }
    printf("PASS: appkit-dynamic-named-color\n");
    return 0;
}
