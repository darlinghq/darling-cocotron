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

int main(void)
{
    @autoreleasepool
    {
        __block int calls = 0;
        NSColor *color = [NSColor colorWithName:@"testColor"
                                dynamicProvider:^NSColor *(NSAppearance *appearance) {
                                    calls++;
                                    if ([[appearance name] isEqual:NSAppearanceNameDarkAqua])
                                        return [NSColor colorWithCalibratedRed:0 green:0 blue:1 alpha:1];
                                    return [NSColor colorWithCalibratedRed:1 green:0 blue:0 alpha:1];
                                }];
        expect(color != nil && [[color colorNameComponent] isEqual:@"testColor"], @"name");

        [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:NSAppearanceNameAqua]];
        expect([color redComponent] == 1 && [color blueComponent] == 0, @"resolves for Aqua");
        NSColor *rgb = [color colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
        expect(rgb != nil && [rgb redComponent] == 1, @"colorUsingColorSpaceName: resolves");
        const CGFloat *components = CGColorGetComponents([color CGColor]);
        expect(components != NULL && components[0] == 1 && components[2] == 0, @"CGColor for Aqua");

        [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua]];
        expect([color redComponent] == 0 && [color blueComponent] == 1, @"resolves again for Dark Aqua");
        components = CGColorGetComponents([color CGColor]);
        expect(components != NULL && components[2] == 1, @"CGColor for Dark Aqua");

        NSColor *faded = [color colorWithAlphaComponent:0.5];
        expect([faded alphaComponent] == 0.5 && [faded blueComponent] == 1, @"alpha variant resolves");
        [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:NSAppearanceNameAqua]];
        expect([faded alphaComponent] == 0.5 && [faded redComponent] == 1, @"alpha variant stays dynamic");
        expect(calls > 0, @"provider called");

        BOOL raised = NO;
        @try
        {
            [[NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *a) { return nil; }] redComponent];
        }
        @catch (NSException *exception)
        {
            raised = [[exception name] isEqual:NSInternalInconsistencyException];
        }
        expect(raised, @"a nil result raises");

        // Observed on macOS 26.1 (colorWithName:@"MyColor" dynamicProvider:).
        NSColor *(^redBlock)(NSAppearance *) = ^NSColor *(NSAppearance *a) { return [NSColor redColor]; };
        NSColor *mine = [NSColor colorWithName:@"MyColor" dynamicProvider:redBlock];
        expect([mine type] == NSColorTypeCatalog, @"type is catalog (2)");
        expect([[mine colorSpaceName] isEqual:NSNamedColorSpace], @"colorSpaceName is NSNamedColorSpace");
        expect([[mine catalogNameComponent] isEqual:@"#$customDynamic"], @"catalogNameComponent");
        // test_quirk_custom_dynamic_color_is_a_dynamic_named_color (macOS 26.7.3: NSCustomDynamicColor > NSDynamicNamedColor)
        expect([mine isKindOfClass:NSClassFromString(@"NSDynamicNamedColor")], @"a custom dynamic color is an NSDynamicNamedColor");
        expect([mine respondsToSelector:NSSelectorFromString(@"resolvedColor")], @"it answers -resolvedColor");
        expect([[mine localizedCatalogNameComponent] isEqual:@"#$customDynamic"], @"localizedCatalogNameComponent");
        expect([[mine colorNameComponent] isEqual:@"MyColor"], @"colorNameComponent");
        expect([[mine localizedColorNameComponent] isEqual:@"MyColor"], @"localizedColorNameComponent");

        NSString *expected = @"*** -numberOfComponents not valid for the NSColor Catalog color: #$customDynamic MyColor; need to first convert colorspace.";
        for (int dark = 0; dark < 2; dark++)
        {
            [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua]];
            NSString *reason = nil, *name = nil, *reason2 = nil;
            @try { [mine numberOfComponents]; } @catch (NSException *e) { name = [e name]; reason = [e reason]; }
            expect([name isEqual:NSInvalidArgumentException] && [reason isEqual:expected], @"numberOfComponents raises");
            CGFloat buffer[8];
            @try { [mine getComponents:buffer]; } @catch (NSException *e) { reason2 = [e reason]; }
            expect([reason2 isEqual:[expected stringByReplacingOccurrencesOfString:@"-numberOfComponents" withString:@"-getComponents:"]], @"getComponents: raises");
        }

        // A color made without a name is named by a generated UUID.
        NSColor *anonymous = [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *a) { return [NSColor redColor]; }];
        expect([[anonymous colorNameComponent] length] == 36 && [[[NSUUID alloc] initWithUUIDString:[anonymous colorNameComponent]] autorelease] != nil, @"nil name is a UUID");
        expect([[anonymous localizedColorNameComponent] isEqual:[anonymous colorNameComponent]], @"localized UUID name");

        // Observed on macOS 26.1: the same name is equal with an equal hash; nil names are never equal.
        NSColor *mine2 = [NSColor colorWithName:@"MyColor" dynamicProvider:redBlock];
        expect([mine isEqual:mine] && [mine isEqual:mine2] && [mine hash] == [mine2 hash], @"same name is equal");
        expect(![mine isEqual:[NSColor colorWithName:@"Other" dynamicProvider:^NSColor *(NSAppearance *a) { return [NSColor redColor]; }]], @"other name differs");
        NSColor *anonymous2 = [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *a) { return [NSColor redColor]; }];
        expect([anonymous isEqual:anonymous] && ![anonymous isEqual:anonymous2] && [anonymous hash] != [anonymous2 hash], @"nil names are not equal");

        // Observed on macOS 26.1: a nil-name color comes back as the color it was archived as, equal to the original.
        // A named color stays dynamic there; that is not reproduced (GAPS), so it is not asserted either way.
        [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:NSAppearanceNameAqua]];
        NSColor *back = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSColor class]
                                                 fromData:[NSKeyedArchiver archivedDataWithRootObject:color requiringSecureCoding:NO error:NULL]
                                                    error:NULL];
        expect(back != nil && [back isEqual:color] && [[back catalogNameComponent] isEqual:@"#$customDynamic"], @"named round trip");

        // An alpha variant keeps its alpha through the round trip.
        [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:NSAppearanceNameAqua]];
        back = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSColor class]
                                                 fromData:[NSKeyedArchiver archivedDataWithRootObject:[color colorWithAlphaComponent:0.5] requiringSecureCoding:NO error:NULL]
                                                    error:NULL];
        expect(back != nil && [back alphaComponent] == 0.5 && [back redComponent] == 1, @"alpha variant round trip keeps alpha");

        NSColor *anonymousRed = [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *a) {
            return [[a name] isEqual:NSAppearanceNameDarkAqua] ? [NSColor colorWithCalibratedRed:0 green:0 blue:1 alpha:1]
                                                               : [NSColor colorWithCalibratedRed:1 green:0 blue:0 alpha:1];
        }];
        [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:NSAppearanceNameAqua]];
        back = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSColor class]
                                                 fromData:[NSKeyedArchiver archivedDataWithRootObject:anonymousRed requiringSecureCoding:NO error:NULL]
                                                    error:NULL];
        expect(back != nil && [back isEqual:anonymousRed], @"nil-name round trip is equal");
        [NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua]];
        expect([back redComponent] == 1 && [back blueComponent] == 0, @"nil-name round trip is fixed to the archived appearance");

        NSLog(@"PASS appkit-color-dynamic-provider");
    }
    return 0;
}
