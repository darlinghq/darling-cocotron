#import <AppKit/AppKit.h>
#include <math.h>
#include <stdlib.h>

// Private selector, declared only here so the test compiles, and fails at run
// time, without the addition.
@interface NSColor (SelectionMaterialTintProbe)
+ (NSColor *) _selectionMaterialTintColor;
@end

static int failures;

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        failures++;
    }
}

static BOOL sameRGBA(NSColor *a, NSColor *b)
{
    NSColor *x = [a colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    NSColor *y = [b colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    return x != nil && y != nil && fabs([x redComponent] - [y redComponent]) < 0.002 &&
           fabs([x greenComponent] - [y greenComponent]) < 0.002 && fabs([x blueComponent] - [y blueComponent]) < 0.002 &&
           fabs([x alphaComponent] - [y alphaComponent]) < 0.002;
}

static void checkAppearance(NSString *name, NSString *accent)
{
    [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:name]];
    NSColor *tint = [NSColor _selectionMaterialTintColor];
    expect(sameRGBA(tint, [NSColor controlAccentColor]),
           [NSString stringWithFormat:@"%@, accent %@: the tint has the accent colour's value", name, accent]);
    expect(!sameRGBA(tint, [NSColor selectedContentBackgroundColor]),
           [NSString stringWithFormat:@"%@, accent %@: the tint is not the selected content background", name, accent]);
}

// QUIRK test (test_quirk_selection_material_tint_is_accent): on macOS 10.14.4 and 26.7.3
// +_selectionMaterialTintColor is the System catalog color "_selectionMaterialTintColor", not equal to
// +controlAccentColor but of the same value in both appearances, following AppleAccentColor.
int main(void)
{
    @autoreleasepool
    {
        expect([NSColor respondsToSelector:@selector(_selectionMaterialTintColor)],
               @"+_selectionMaterialTintColor is implemented");
        NSColor *tint = [NSColor _selectionMaterialTintColor];
        expect(tint != nil, @"the tint color exists");
        expect([tint type] == NSColorTypeCatalog, @"the tint is a catalog color");
        expect([[tint catalogNameComponent] isEqualToString:@"System"], @"the tint is in the System catalog");
        expect([[tint colorNameComponent] isEqualToString:@"_selectionMaterialTintColor"], @"the tint has its own name");
        expect(![tint isEqual:[NSColor controlAccentColor]], @"the tint is not equal to +controlAccentColor");

        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        for (NSNumber *code in @[ @4, @0, @3, @5 ])
        {
            [defaults setVolatileDomain:@{ @"AppleAccentColor": code } forName:NSArgumentDomain];
            [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:NSAppearanceNameAqua]];
            NSColor *rgb = [[NSColor _selectionMaterialTintColor] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
            BOOL blue = [rgb redComponent] < 0.1 && [rgb blueComponent] > 0.9;
            expect(([code intValue] == 4) == blue,
                   [NSString stringWithFormat:@"accent %@: the tint is the default blue only for the Blue accent", code]);
            checkAppearance(NSAppearanceNameAqua, [code stringValue]);
            checkAppearance(NSAppearanceNameDarkAqua, [code stringValue]);
        }

        NSLog(failures == 0 ? @"PASS" : @"FAILED");
    }
    return failures == 0 ? 0 : 1;
}
