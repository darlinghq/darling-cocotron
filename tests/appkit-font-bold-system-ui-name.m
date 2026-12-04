// A font asked for by the name ".AppleSystemUIFontBold" is the bold face of the family that ".AppleSystemUIFont" names, not the
// regular default face it fell back to, so text set in it is bold. A name that only ends in "Bold" (no leading dot) is not affected.
// QUIRK test (see the QUIRK comment in Onyx2D/O2Font_freetype.m); passes unchanged on macOS 26.7.3 and 10.14.4, which is the evidence.
// Needs a bold sans face in the prefix: prints SKIP and exits 0 when +boldSystemFontOfSize: is itself not bold.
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

static CGFloat widthOf(NSFont *font)
{
    NSDictionary *attributes = [NSDictionary dictionaryWithObject:font forKey:NSFontAttributeName];
    return [@"Application" sizeWithAttributes:attributes].width;
}

int main(void)
{
    @autoreleasepool
    {
        NSFontManager *fm = [NSFontManager sharedFontManager];
        NSFont *systemBold = [NSFont boldSystemFontOfSize:13];
        if (([fm traitsOfFont:systemBold] & NSBoldFontMask) == 0)
        {
            NSLog(@"SKIP: no bold system face is installed");
            return 0;
        }

        NSFont *regular = [NSFont fontWithName:@".AppleSystemUIFont" size:13];
        NSFont *bold = [NSFont fontWithName:@".AppleSystemUIFontBold" size:13];
        expect(regular != nil && bold != nil, @"both system UI font names make a font");
        expect([[bold fontName] isEqualToString:@".AppleSystemUIFontBold"], @"the font keeps the name it was asked for");
        expect(([fm traitsOfFont:regular] & NSBoldFontMask) == 0, @"the regular name is not bold");
        expect(([fm traitsOfFont:bold] & NSBoldFontMask) != 0, @"the bold name has the bold trait");
        expect(widthOf(bold) > widthOf(regular), @"text in the bold name is wider than in the regular name");
        expect(widthOf(bold) == widthOf(systemBold), @"the bold name measures like +boldSystemFontOfSize:");

        // Negative control: a name without the leading dot is resolved as before (no bold face is implied).
        NSFont *plain = [NSFont fontWithName:@"HelveticaBold" size:13];
        NSFont *plainRegular = [NSFont fontWithName:@"Helvetica" size:13];
        if (plain == nil || plainRegular == nil)
            NSLog(@"SKIP: negative control (a font for HelveticaBold or Helvetica is missing)");
        else
            expect(([fm traitsOfFont:plain] & NSBoldFontMask) == ([fm traitsOfFont:plainRegular] & NSBoldFontMask),
                   @"a non-dot name ending in Bold is not given the bold face");
        NSLog(@"appkit-font-bold-system-ui-name: ok");
    }
    return 0;
}
