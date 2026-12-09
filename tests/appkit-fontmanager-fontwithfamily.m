/*
 * Verify -[NSFontManager fontWithFamily:traits:weight:size:] does not invent
 * unknown font families into availableFontFamilies, resolves standard
 * families via installed stand-ins without adding bogus entries, and preserves
 * -[NSFontManager convertFont:toFamily:]'s nonnull fallback contract.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *label) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", label);
        failures++;
    }
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSFontManager *fm = [NSFontManager sharedFontManager];

    NSArray *before = [fm availableFontFamilies];
    NSUInteger countBefore = [before count];

    NSFont *unknown = [fm fontWithFamily: @"NonExistentTestFamily123"
                                  traits: 0
                                  weight: 5
                                    size: 12];
    expect(unknown == nil, "unknown family returns nil");

    NSArray *afterUnknown = [fm availableFontFamilies];
    expect(![afterUnknown containsObject: @"NonExistentTestFamily123"],
           "unknown family is not added to availableFontFamilies");
    expect([afterUnknown count] == countBefore,
           "availableFontFamilies count unchanged after unknown family lookup");

    NSFont *emptyFamily = [fm fontWithFamily: @""
                                      traits: 0
                                      weight: 5
                                        size: 12];
    expect(emptyFamily == nil, "empty family returns nil");
    expect([[fm availableFontFamilies] count] == countBefore,
           "availableFontFamilies count unchanged after empty family lookup");

    NSFont *nilFamily = [fm fontWithFamily: nil
                                    traits: 0
                                    weight: 5
                                      size: 12];
    expect(nilFamily == nil, "nil family returns nil");

    NSFont *helvetica = [fm fontWithFamily: @"Helvetica"
                                    traits: 0
                                    weight: 5
                                      size: 12];
    expect(helvetica != nil, "standard family Helvetica resolves to a font");
    expect([helvetica pointSize] == 12.0,
           "resolved Helvetica font preserves requested pointSize");
    expect([[helvetica familyName] length] > 0,
           "resolved Helvetica font has a non-empty familyName");

    NSArray *afterStandard = [fm availableFontFamilies];
    expect([afterStandard count] == countBefore,
           "availableFontFamilies count unchanged after Helvetica lookup");

    if (countBefore > 0) {
        NSString *firstListed = [before objectAtIndex: 0];
        NSFont *listedFont = [fm fontWithFamily: firstListed
                                         traits: 0
                                         weight: 5
                                           size: 14];
        expect(listedFont != nil, "listed family resolves to a font");
        expect([listedFont pointSize] == 14.0,
               "listed family font preserves requested pointSize");
        expect([[fm availableFontFamilies] count] == countBefore,
               "availableFontFamilies count unchanged after listed family lookup");
    }

    if (helvetica != nil) {
        NSFont *convertedUnknown = [fm convertFont: helvetica
                                          toFamily: @"NonExistentTestFamily123"];
        expect(convertedUnknown == helvetica,
               "convertFont:toFamily: returns original font for unknown family");
        expect(![[fm availableFontFamilies] containsObject: @"NonExistentTestFamily123"],
               "convertFont:toFamily: does not invent unknown family");
    }

    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool release];
    return failures ? 1 : 0;
}
