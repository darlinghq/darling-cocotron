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
#import <AppKit/NSDynamicNamedColor.h>

@interface TestDynamicColor : NSDynamicNamedColor
@end
@implementation TestDynamicColor
- (NSColor *) resolvedColor {
    return [NSColor redColor];
}
@end

// A subclass that leaves the name nil, as Xcode's may, and resolves to another dynamic color.
@interface NilNameColor : NSDynamicNamedColor
@end
@implementation NilNameColor
- (NSColor *) resolvedColor {
    return [[[TestDynamicColor alloc] initWithName: @"inner"] autorelease];
}
@end

@interface NoResolveColor : NSDynamicNamedColor
@end
@implementation NoResolveColor
@end

int main(void) {
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSColor *c = [[[TestDynamicColor alloc] initWithName: @"test"] autorelease];
        NSColor *rgb = nil;
        @try {
            rgb = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil];
        } @catch (NSException *e) {
            printf("FAIL: colorUsingColorSpaceName:device: raised %s\n", [[e reason] UTF8String]);
            failures++;
        }
        CGFloat r = -1, g = -1, b = -1, a = -1;
        [rgb getRed: &r green: &g blue: &b alpha: &a];
        if (rgb == nil || r != 1 || g != 0 || b != 0 || a != 1) {
            printf("FAIL: components %g %g %g %g\n", r, g, b, a);
            failures++;
        }
        @try {
            [c set];
        } @catch (NSException *e) {
            printf("FAIL: -set raised %s\n", [[e reason] UTF8String]);
            failures++;
        }
        if (![[c colorNameComponent] isEqualToString: @"test"] || [c type] != NSColorTypeCatalog ||
            [c numberOfComponents] != 4 || [c CGColor] == NULL) {
            printf("FAIL: name/type/numberOfComponents/CGColor\n");
            failures++;
        }
        NSColor *nilName = [[[NilNameColor alloc] init] autorelease];
        if ([nilName colorNameComponent] != nil || [[nilName description] length] == 0 ||
            [nilName redComponent] != 1 || [nilName alphaComponent] != 1) {
            printf("FAIL: nil-name color\n");
            failures++;
        }
        // Archiving and the catalog names must not raise (the resolved sRGB color is tagged NSNamedColorSpace)
        @try {
            NSData *data = [NSKeyedArchiver archivedDataWithRootObject: nilName requiringSecureCoding: NO error: NULL];
            NSColor *back = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSColor class] fromData: data error: NULL];
            CGFloat br = -1;
            [[back colorUsingColorSpaceName: NSCalibratedRGBColorSpace] getRed: &br green: NULL blue: NULL alpha: NULL];
            if (br != 1) {
                printf("FAIL: archive round trip red %g\n", br);
                failures++;
            }
            (void)[c localizedCatalogNameComponent];
        } @catch (NSException *e) {
            printf("FAIL: archive/catalog name raised %s\n", [[e reason] UTF8String]);
            failures++;
        }
        BOOL raised = NO;
        @try {
            [[[[NoResolveColor alloc] initWithName: @"none"] autorelease] colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil];
        } @catch (NSException *e) {
            raised = YES;
        }
        if (!raised) {
            printf("FAIL: no resolved color did not raise\n");
            failures++;
        }
    }
    if (failures) {
        printf("FAIL: %d failure(s)\n", failures);
        return 1;
    }
    printf("PASS: appkit-dynamic-named-color\n");
    return 0;
}
