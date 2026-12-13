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
