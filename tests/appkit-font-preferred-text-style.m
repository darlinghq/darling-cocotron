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

        // Verify string equality rather than pointer identity.
        id nilArg = nil;
        NSString *copiedStyle = [NSString stringWithFormat: @"%@", NSFontTextStyleTitle1];
        NSFont *copiedFont = [NSFont preferredFontForTextStyle: copiedStyle options: nilArg];
        EXPECT(copiedFont != nil && fabs([copiedFont pointSize] - 22.0) < 0.01,
               "copied NSFontTextStyleTitle1 resolves by string equality and accepts nil options");

        // Unknown and nil styles fall back to 12 points without throwing (macOS 26.7.3 answers 12.0, not systemFontSize).
        NSFont *unknownFont = [NSFont preferredFontForTextStyle: @"UnknownTextStyle" options: @{}];
        EXPECT(unknownFont != nil && fabs([unknownFont pointSize] - 12.0) < 0.01,
               "unknown text style falls back to 12 points");

        NSFont *nilStyleFont = [NSFont preferredFontForTextStyle: nilArg options: nilArg];
        EXPECT(nilStyleFont != nil && fabs([nilStyleFont pointSize] - 12.0) < 0.01,
               "nil text style falls back to 12 points");

        NSFontDescriptor *nilDesc = [NSFontDescriptor preferredFontDescriptorForTextStyle: nilArg options: nilArg];
        // macOS 26.7.3 gives a descriptor without a size for a nil style (pointSize 0), 12 for an unknown one.
        EXPECT(nilDesc != nil, "nil text style gives a descriptor");

        printf("PASS: preferredFontForTextStyle:options:\n");
        return 0;
    }
}
