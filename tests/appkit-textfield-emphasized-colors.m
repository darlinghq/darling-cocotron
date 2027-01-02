// NSTextFieldCell system text colours on an emphasized background (selected row).
// The colours are the ones that macOS 26.7.3 and Mac OS X 10.14.4 draw with. There -attributedStringValue still has the
// secondary, tertiary and quaternary colours as they were set.
// CFLAGS: -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    if (!ok) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

static NSTextFieldCell *makeLabelCell(NSColor *color, NSBackgroundStyle style) {
    NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell: @"Row"] autorelease];
    [cell setBezeled: NO];
    [cell setBordered: NO];
    [cell setDrawsBackground: NO];
    [cell setTextColor: color];
    [cell setBackgroundStyle: style];
    return cell;
}

static BOOL isLightColor(NSColor *c, CGFloat minAlpha, CGFloat maxAlpha) {
    NSColor *rgb = [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    if (rgb == nil)
        return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [rgb getRed: &r green: &g blue: &b alpha: &a];
    return r > 0.9 && g > 0.9 && b > 0.9 && a >= minAlpha && a <= maxAlpha;
}

static NSColor *fgColorOf(NSTextFieldCell *cell) {
    return [[cell attributedStringValue] attribute: NSForegroundColorAttributeName
                                           atIndex: 0
                                    effectiveRange: NULL];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // Colours that lighten on emphasized background
        expect(isLightColor(fgColorOf(makeLabelCell(nil, NSBackgroundStyleEmphasized)), 0.95, 1.0),
               "nil turns opaque white");
        expect(isLightColor(fgColorOf(makeLabelCell([NSColor controlTextColor], NSBackgroundStyleEmphasized)), 0.95, 1.0),
               "controlTextColor turns opaque white");
        expect(isLightColor(fgColorOf(makeLabelCell([NSColor labelColor], NSBackgroundStyleEmphasized)), 0.95, 1.0),
               "labelColor turns opaque white");
        expect(isLightColor(fgColorOf(makeLabelCell([NSColor secondaryLabelColor], NSBackgroundStyleEmphasized)), 0.70, 0.85),
               "secondaryLabelColor turns translucent white");
        NSColor *disabled = [fgColorOf(makeLabelCell([NSColor disabledControlTextColor], NSBackgroundStyleEmphasized))
                colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
        expect(fabs([disabled redComponent] - 0.82) < 0.01 && fabs([disabled blueComponent] - 0.82) < 0.01 &&
                       [disabled alphaComponent] == 1,
               "disabledControlTextColor turns light grey");
        expect(isLightColor(fgColorOf(makeLabelCell([NSColor tertiaryLabelColor], NSBackgroundStyleEmphasized)), 0.35, 0.50),
               "tertiaryLabelColor turns translucent white");
        expect(isLightColor(fgColorOf(makeLabelCell([NSColor quaternaryLabelColor], NSBackgroundStyleEmphasized)), 0.20, 0.32),
               "quaternaryLabelColor turns translucent white");

        // Colours that stay unchanged on emphasized background
        NSColor *custom = [NSColor colorWithSRGBRed: 0.3 green: 0.3 blue: 0.3 alpha: 1.0];
        NSColor *unchanged[] = {
            [NSColor textColor],
            [NSColor placeholderTextColor],
            [NSColor systemGrayColor],
            [NSColor blackColor],
            custom,
        };
        const char *names[] = {
            "textColor stays unchanged",
            "placeholderTextColor stays unchanged",
            "systemGrayColor stays unchanged",
            "blackColor stays unchanged",
            "custom colour stays unchanged",
        };
        for (int i = 0; i < 5; i++) {
            NSColor *got = fgColorOf(makeLabelCell(unchanged[i], NSBackgroundStyleEmphasized));
            expect([got isEqual: unchanged[i]], names[i]);
        }

        // Attributed string runs: tertiaryLabelColor lightens, custom stays unchanged
        NSMutableAttributedString *attr = [[[NSMutableAttributedString alloc] initWithString: @"AB"] autorelease];
        [attr addAttribute: NSForegroundColorAttributeName value: [NSColor tertiaryLabelColor] range: NSMakeRange(0, 1)];
        [attr addAttribute: NSForegroundColorAttributeName value: custom range: NSMakeRange(1, 1)];
        NSTextFieldCell *acell = makeLabelCell([NSColor labelColor], NSBackgroundStyleEmphasized);
        [acell setAttributedStringValue: attr];
        NSAttributedString *out = [acell attributedStringValue];
        expect(isLightColor([out attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL], 0.35, 0.50),
               "attributed tertiaryLabelColor lightens");
        expect([[out attribute: NSForegroundColorAttributeName atIndex: 1 effectiveRange: NULL] isEqual: custom],
               "attributed custom colour stays unchanged");

        // Normal background leaves tertiaryLabelColor untouched
        expect([fgColorOf(makeLabelCell([NSColor tertiaryLabelColor], NSBackgroundStyleNormal))
                isEqual: [NSColor tertiaryLabelColor]],
               "normal background keeps tertiaryLabelColor");
    }
    printf(failures ? "FAIL appkit-textfield-emphasized-colors\n" : "PASS appkit-textfield-emphasized-colors\n");
    return failures != 0;
}
