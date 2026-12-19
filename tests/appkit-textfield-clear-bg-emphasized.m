/*
 * Copyright (C) 2026 Darling Developers
 *
 * Regression test verifying that a non-bezeled NSTextFieldCell on an
 * emphasized background with drawsBackground=YES and a clear backgroundColor
 * (alphaComponent == 0.0) renders system text colors as light selected text,
 * matching drawsBackground=NO, while opaque or nil backgroundColor keeps dark
 * text.
 *
 * Source: public NSTextFieldCell and NSCell documentation (drawsBackground,
 * backgroundColor, backgroundStyle, attributedStringValue).
 *
 * Needs a display.
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int gFailures = 0;

static void expect(BOOL cond, const char *msg)
{
    printf("%s %s\n", cond ? "PASS" : "FAIL", msg);
    if (!cond)
        gFailures++;
}

static BOOL isLightColor(NSColor *color)
{
    if (color == nil)
        return NO;
    NSColor *s = [color colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    if (s == nil)
        return NO;
    return [s alphaComponent] > 0.85 &&
           [s redComponent] > 0.85 &&
           [s greenComponent] > 0.85 &&
           [s blueComponent] > 0.85;
}

static BOOL isDarkColor(NSColor *color)
{
    if (color == nil)
        return NO;
    NSColor *s = [color colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    if (s == nil)
        return NO;
    return [s alphaComponent] > 0.5 &&
           [s redComponent] < 0.25 &&
           [s greenComponent] < 0.25 &&
           [s blueComponent] < 0.25;
}

static BOOL isDisabledColor(NSColor *color)
{
    if (color == nil)
        return NO;
    NSColor *s = [color colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    NSColor *dis = [[NSColor disabledControlTextColor] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    if (s == nil || dis == nil)
        return NO;
    return fabs([s redComponent] - [dis redComponent]) < 0.05 &&
           fabs([s greenComponent] - [dis greenComponent]) < 0.05 &&
           fabs([s blueComponent] - [dis blueComponent]) < 0.05 &&
           fabs([s alphaComponent] - [dis alphaComponent]) < 0.05;
}

static BOOL isRedColor(NSColor *color)
{
    if (color == nil)
        return NO;
    NSColor *s = [color colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    if (s == nil)
        return NO;
    return [s redComponent] > 0.85 && [s greenComponent] < 0.15 && [s blueComponent] < 0.15;
}

@interface BlueRowHostView : NSView
@end

@implementation BlueRowHostView
- (void) drawRect: (NSRect) dirtyRect
{
    [[NSColor colorWithSRGBRed: 0.0 green: 0.39 blue: 0.88 alpha: 1.0] setFill];
    NSRectFill([self bounds]);
}
@end

static void inspectRenderedText(NSTextField *tf, NSWindow *win, BlueRowHostView *host,
                                int *brightWhiteCountOut, int *darkTextCountOut)
{
    [host addSubview: tf];
    [win displayIfNeeded];

    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                     pixelsWide: 160
                                                                     pixelsHigh: 32
                                                                  bitsPerSample: 8
                                                                samplesPerPixel: 4
                                                                       hasAlpha: YES
                                                                       isPlanar: NO
                                                                 colorSpaceName: NSDeviceRGBColorSpace
                                                                    bytesPerRow: 0
                                                                   bitsPerPixel: 0] autorelease];
    [host cacheDisplayInRect: [host bounds] toBitmapImageRep: rep];

    int brightWhite = 0;
    int darkText = 0;
    for (NSInteger y = 0; y < 32; y++) {
        for (NSInteger x = 0; x < 160; x++) {
            NSColor *px = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
            if (px == nil)
                continue;
            double r = [px redComponent];
            double g = [px greenComponent];
            double b = [px blueComponent];
            if (r > 0.80 && g > 0.80 && b > 0.80)
                brightWhite++;
            if (r < 0.30 && g < 0.30 && b < 0.30)
                darkText++;
        }
    }
    [tf removeFromSuperview];
    *brightWhiteCountOut = brightWhite;
    *darkTextCountOut = darkText;
}

static NSTextFieldCell *makeConfiguredCell(BOOL bezeled, BOOL drawsBg, NSColor *bgColor,
                                           NSColor *textColor, NSBackgroundStyle bgStyle, BOOL enabled)
{
    NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell: @"main.swift"] autorelease];
    [cell setBordered: NO];
    [cell setBezeled: bezeled];
    [cell setDrawsBackground: drawsBg];
    [cell setBackgroundColor: bgColor];
    [cell setTextColor: textColor];
    [cell setBackgroundStyle: bgStyle];
    [cell setEnabled: enabled];
    [cell setFont: [NSFont systemFontOfSize: 13.0]];
    return cell;
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *win = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 160, 32)
                                                     styleMask: NSWindowStyleMaskBorderless
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO] autorelease];
        BlueRowHostView *host = [[[BlueRowHostView alloc] initWithFrame: NSMakeRect(0, 0, 160, 32)] autorelease];
        [win setContentView: host];
        [win orderFront: nil];

        /* Case 1: drawsBackground=YES with clearColor + emphasized bg -> light text & white pixels over blue. */
        NSTextFieldCell *c1 = makeConfiguredCell(NO, YES, [NSColor clearColor], [NSColor labelColor],
                                                 NSBackgroundStyleEmphasized, YES);
        NSColor *c1Fg = [[c1 attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect(isLightColor(c1Fg),
               "case 1: clear backgroundColor + emphasized bg resolves attributedStringValue foreground to white");

        NSTextField *tf1 = [[[NSTextField alloc] initWithFrame: NSMakeRect(4, 4, 152, 24)] autorelease];
        [tf1 setBezeled: NO];
        [tf1 setBordered: NO];
        [tf1 setDrawsBackground: YES];
        [tf1 setBackgroundColor: [NSColor clearColor]];
        [tf1 setTextColor: [NSColor labelColor]];
        [tf1 setEditable: NO];
        [tf1 setStringValue: @"main.swift"];
        [tf1 setFont: [NSFont systemFontOfSize: 13.0]];
        [[tf1 cell] setBackgroundStyle: NSBackgroundStyleEmphasized];
        int white1 = 0, dark1 = 0;
        inspectRenderedText(tf1, win, host, &white1, &dark1);
        expect(white1 > 10 && dark1 == 0,
               "case 1: clear backgroundColor renders white ink with zero black ink over blue");

        /* Case 2: NSAttributedString with labelColor run + no-color run both resolve to white. */
        NSMutableAttributedString *attr = [[[NSMutableAttributedString alloc] initWithString: @"HelloWorld"] autorelease];
        [attr addAttribute: NSForegroundColorAttributeName value: [NSColor labelColor] range: NSMakeRange(0, 5)];
        NSTextFieldCell *c2 = makeConfiguredCell(NO, YES, [NSColor clearColor], [NSColor labelColor],
                                                 NSBackgroundStyleEmphasized, YES);
        [c2 setObjectValue: attr];
        NSAttributedString *c2Res = [c2 attributedStringValue];
        NSColor *run0 = [c2Res attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        NSColor *run1 = [c2Res attribute: NSForegroundColorAttributeName atIndex: 5 effectiveRange: NULL];
        expect(isLightColor(run0) && isLightColor(run1),
               "case 2: attributedString runs with labelColor and no foreground color both turn white");

        /* Case 3: opaque white backgroundColor keeps dark text and renders dark ink on white background. */
        NSTextFieldCell *c3 = makeConfiguredCell(NO, YES, [NSColor whiteColor], [NSColor labelColor],
                                                 NSBackgroundStyleEmphasized, YES);
        NSColor *c3Fg = [[c3 attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect(isDarkColor(c3Fg),
               "case 3: opaque white backgroundColor keeps dark foreground color");

        NSTextField *tf3 = [[[NSTextField alloc] initWithFrame: NSMakeRect(4, 4, 152, 24)] autorelease];
        [tf3 setBezeled: NO];
        [tf3 setBordered: NO];
        [tf3 setDrawsBackground: YES];
        [tf3 setBackgroundColor: [NSColor whiteColor]];
        [tf3 setTextColor: [NSColor labelColor]];
        [tf3 setEditable: NO];
        [tf3 setStringValue: @"main.swift"];
        [tf3 setFont: [NSFont systemFontOfSize: 13.0]];
        [[tf3 cell] setBackgroundStyle: NSBackgroundStyleEmphasized];
        int white3 = 0, dark3 = 0;
        inspectRenderedText(tf3, win, host, &white3, &dark3);
        expect(white3 > 100 && dark3 > 10,
               "case 3: opaque white backgroundColor renders white fill and dark text pixels");

        /* Case 4: nil backgroundColor with drawsBackground=YES defaults to opaque controlColor -> dark text. */
        NSTextFieldCell *c4 = makeConfiguredCell(NO, YES, nil, [NSColor labelColor],
                                                 NSBackgroundStyleEmphasized, YES);
        NSColor *c4Fg = [[c4 attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect(isDarkColor(c4Fg),
               "case 4: nil backgroundColor with drawsBackground=YES keeps dark text");

        /* Case 5: bezeled cell with clearColor and drawsBackground=YES -> keeps dark text. */
        NSTextFieldCell *c5 = makeConfiguredCell(YES, YES, [NSColor clearColor], [NSColor labelColor],
                                                 NSBackgroundStyleEmphasized, YES);
        NSColor *c5Fg = [[c5 attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect([c5 isBezeled] && isDarkColor(c5Fg),
               "case 5: bezeled cell with clearColor keeps dark text");

        /* Case 6: disabled cell with clearColor and emphasized bg -> disabledControlTextColor. */
        NSTextFieldCell *c6 = makeConfiguredCell(NO, YES, [NSColor clearColor], [NSColor labelColor],
                                                 NSBackgroundStyleEmphasized, NO);
        NSColor *c6Fg = [[c6 attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect(isDisabledColor(c6Fg),
               "case 6: disabled cell resolves to disabledControlTextColor instead of white");

        /* Case 7: NSBackgroundStyleNormal with clearColor -> keeps dark text. */
        NSTextFieldCell *c7 = makeConfiguredCell(NO, YES, [NSColor clearColor], [NSColor labelColor],
                                                 NSBackgroundStyleNormal, YES);
        NSColor *c7Fg = [[c7 attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect(isDarkColor(c7Fg),
               "case 7: unemphasized backgroundStyle keeps dark text even with clearColor");

        /* Case 8: drawsBackground=NO with emphasized bg -> white text preserved. */
        NSTextFieldCell *c8 = makeConfiguredCell(NO, NO, [NSColor whiteColor], [NSColor labelColor],
                                                 NSBackgroundStyleEmphasized, YES);
        NSColor *c8Fg = [[c8 attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect(isLightColor(c8Fg),
               "case 8: drawsBackground=NO on emphasized background continues resolving to white");

        /* Case 9: explicit non-system red textColor stays red with clearColor + emphasized bg. */
        NSTextFieldCell *c9 = makeConfiguredCell(NO, YES, [NSColor clearColor], [NSColor redColor],
                                                 NSBackgroundStyleEmphasized, YES);
        NSColor *c9Fg = [[c9 attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect(isRedColor(c9Fg),
               "case 9: custom red textColor is preserved on emphasized background");

        /* Case 10: translucent (0.0 < alpha < 1.0) backgroundColor counts as visible background -> dark text. */
        NSColor *translucent = [NSColor colorWithSRGBRed: 1.0 green: 1.0 blue: 1.0 alpha: 0.5];
        NSTextFieldCell *c10 = makeConfiguredCell(NO, YES, translucent, [NSColor labelColor],
                                                  NSBackgroundStyleEmphasized, YES);
        NSColor *c10Fg = [[c10 attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect(isDarkColor(c10Fg),
               "case 10: translucent 0.5-alpha backgroundColor keeps dark text");

        /* Case 11: dynamic NSColor resolving to clearColor turns text white. */
        NSColor *dynClear = [NSColor colorWithName: nil dynamicProvider: ^NSColor *(NSAppearance *app) {
            return [NSColor clearColor];
        }];
        NSTextFieldCell *c11 = makeConfiguredCell(NO, YES, dynClear, [NSColor labelColor],
                                                  NSBackgroundStyleEmphasized, YES);
        NSColor *c11Fg = [[c11 attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect(isLightColor(c11Fg),
               "case 11: dynamic backgroundColor resolving to clearColor yields white text");
    }
    return gFailures != 0 ? 1 : 0;
}
