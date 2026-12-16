#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        EXPECT([NSFont respondsToSelector: @selector(preferredFontForTextStyle:options:)],
               "NSFont responds to preferredFontForTextStyle:options:");
        EXPECT([NSFontDescriptor respondsToSelector: @selector(preferredFontDescriptorForTextStyle:options:)],
               "NSFontDescriptor responds to preferredFontDescriptorForTextStyle:options:");

        struct {
            NSFontTextStyle const *style;
            const char *name;
            CGFloat expectedSize;
            BOOL expectedBold;
        } cases[] = {
            { &NSFontTextStyleLargeTitle, "LargeTitle", 26.0, NO },
            { &NSFontTextStyleTitle1, "Title1", 22.0, NO },
            { &NSFontTextStyleTitle2, "Title2", 17.0, NO },
            { &NSFontTextStyleTitle3, "Title3", 15.0, NO },
            { &NSFontTextStyleHeadline, "Headline", 13.0, YES },
            { &NSFontTextStyleSubheadline, "Subheadline", 11.0, NO },
            { &NSFontTextStyleBody, "Body", 13.0, NO },
            { &NSFontTextStyleCallout, "Callout", 12.0, NO },
            { &NSFontTextStyleFootnote, "Footnote", 10.0, NO },
            { &NSFontTextStyleCaption1, "Caption1", 10.0, NO },
            { &NSFontTextStyleCaption2, "Caption2", 10.0, NO },
        };

        for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            NSFont *font = [NSFont preferredFontForTextStyle: *cases[i].style options: @{}];
            EXPECT(font != nil, "preferredFontForTextStyle returns non-nil font");
            if (fabs([font pointSize] - cases[i].expectedSize) > 0.01) {
                printf("FAIL: %s expected pointSize %.1f, got %.1f\n",
                       cases[i].name, cases[i].expectedSize, [font pointSize]);
                return 1;
            }

            BOOL isBold = (CTFontGetSymbolicTraits((CTFontRef) font) & kCTFontTraitBold) != 0;
            if ([*cases[i].style isEqualToString: NSFontTextStyleCaption2]) {
                NSFont *mediumRef = [NSFont systemFontOfSize: 10.0 weight: NSFontWeightMedium];
                if (CTFontGetSymbolicTraits((CTFontRef) font) != CTFontGetSymbolicTraits((CTFontRef) mediumRef)) {
                    printf("FAIL: Caption2 traits differ from systemFontOfSize:10.0 weight:NSFontWeightMedium\n");
                    return 1;
                }
            } else if (isBold != cases[i].expectedBold) {
                printf("FAIL: %s expected bold=%d, got %d\n",
                       cases[i].name, cases[i].expectedBold, isBold);
                return 1;
            }

            NSFontDescriptor *desc = [NSFontDescriptor preferredFontDescriptorForTextStyle: *cases[i].style options: @{}];
            EXPECT(desc != nil, "preferredFontDescriptorForTextStyle returns non-nil descriptor");
            if (fabs([desc pointSize] - cases[i].expectedSize) > 0.01) {
                printf("FAIL: %s descriptor expected pointSize %.1f, got %.1f\n",
                       cases[i].name, cases[i].expectedSize, [desc pointSize]);
                return 1;
            }
            BOOL descBold = ([desc symbolicTraits] & NSFontDescriptorTraitBold) != 0;
            if (descBold != cases[i].expectedBold) {
                printf("FAIL: %s descriptor expected bold=%d, got %d\n",
                       cases[i].name, cases[i].expectedBold, descBold);
                return 1;
            }
        }

        // Caption2 carries medium weight without the bold symbolic trait.
        NSFontDescriptor *caption2Desc = [NSFontDescriptor preferredFontDescriptorForTextStyle: NSFontTextStyleCaption2 options: @{}];
        NSDictionary *caption2Traits = [caption2Desc objectForKey: NSFontTraitsAttribute];
        double caption2Weight = [[caption2Traits objectForKey: NSFontWeightTrait] doubleValue];
        EXPECT(caption2Weight > 0.15 && caption2Weight < 0.35, "Caption2 descriptor carries medium weight");

        // Verify string equality rather than pointer identity.
        id nilArg = nil;
        NSString *copiedStyle = [NSString stringWithFormat: @"%@", NSFontTextStyleTitle1];
        NSFont *copiedFont = [NSFont preferredFontForTextStyle: copiedStyle options: nilArg];
        EXPECT(copiedFont != nil && fabs([copiedFont pointSize] - 22.0) < 0.01,
               "copied NSFontTextStyleTitle1 resolves by string equality and accepts nil options");

        // Unknown and nil styles fall back safely to systemFontSize without throwing.
        NSFont *unknownFont = [NSFont preferredFontForTextStyle: @"UnknownTextStyle" options: @{}];
        EXPECT(unknownFont != nil && fabs([unknownFont pointSize] - [NSFont systemFontSize]) < 0.01,
               "unknown text style falls back to systemFontSize");

        NSFont *nilStyleFont = [NSFont preferredFontForTextStyle: nilArg options: nilArg];
        EXPECT(nilStyleFont != nil && fabs([nilStyleFont pointSize] - [NSFont systemFontSize]) < 0.01,
               "nil text style falls back to systemFontSize");

        NSFontDescriptor *nilDesc = [NSFontDescriptor preferredFontDescriptorForTextStyle: nilArg options: nilArg];
        EXPECT(nilDesc != nil && fabs([nilDesc pointSize] - [NSFont systemFontSize]) < 0.01,
               "nil text style descriptor falls back to systemFontSize");

        printf("PASS: preferredFontForTextStyle:options:\n");
        return 0;
    }
}
