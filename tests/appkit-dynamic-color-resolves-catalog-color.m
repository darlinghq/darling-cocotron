/*
 * Copyright (C) 2026 Darling Developers
 *
 * A dynamic color whose provider returns a catalog color resolves through to the component-based
 * color that catalog color stands for, in the Aqua and Dark Aqua appearances. No window server needed.
 */
#import <AppKit/AppKit.h>
#include <stdlib.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

static void checkAppearance(NSString *appearanceName)
{
    [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:appearanceName]];
    NSColor *dynamic = [NSColor colorWithName:nil
                              dynamicProvider:^NSColor *(NSAppearance *appearance) {
                                  return [NSColor labelColor];
                              }];
    NSColor *converted = [dynamic colorUsingType:NSColorTypeComponentBased];
    expect(converted != nil, [appearanceName stringByAppendingString:@": colorUsingType:ComponentBased is nil"]);
    expect([converted type] == NSColorTypeComponentBased, @"result is component based");

    NSColor *rgb = [converted colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    expect(rgb != nil, @"result converts to calibrated RGB");
    CGFloat red = [rgb redComponent], green = [rgb greenComponent], blue = [rgb blueComponent];
    expect(red >= 0 && red <= 1 && green >= 0 && green <= 1 && blue >= 0 && blue <= 1 &&
               [rgb alphaComponent] > 0,
           @"components are in range");

    // The label color is dark on a light appearance and light on a dark one.
    BOOL dark = [appearanceName isEqual:NSAppearanceNameDarkAqua];
    CGFloat brightness = (red + green + blue) / 3;
    expect(dark ? brightness > 0.5 : brightness < 0.5,
           [NSString stringWithFormat:@"%@: label brightness %f", appearanceName, brightness]);
}

int main(void)
{
    @autoreleasepool
    {
        [NSApplication sharedApplication];
        NSAppearance *saved = [NSAppearance currentAppearance];
        checkAppearance(NSAppearanceNameAqua);
        checkAppearance(NSAppearanceNameDarkAqua);
        [NSAppearance setCurrentAppearance:saved];
        NSLog(@"PASS appkit-dynamic-color-resolves-catalog-color");
    }
    return 0;
}
