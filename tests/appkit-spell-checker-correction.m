// CFLAGS: -framework AppKit
// -[NSSpellChecker correctionForWordRange:inString:language:inSpellDocumentWithTag:] gives the correction that
// the spell engine's text checking finds for the word, and nil otherwise. Darling installs no engine, so the
// test stands in for one. No window server needed.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

// Corrects "teh", only calls "wrold" misspelled, and has a guess for everything.
@interface Engine : NSObject
@end

@implementation Engine
- (NSArray *) checkString: (NSString *) string offset: (NSUInteger) offset types: (NSTextCheckingTypes) types
                  options: (NSDictionary *) options orthography: (NSOrthography *) orthography
                wordCount: (NSInteger *) wordCount
{
    NSRange teh = [string rangeOfString: @"teh" options: 0 range: NSMakeRange(offset, string.length - offset)];
    NSRange wrold = [string rangeOfString: @"wrold" options: 0 range: NSMakeRange(offset, string.length - offset)];
    if (teh.length && (types & NSTextCheckingTypeCorrection))
        return @[ [NSTextCheckingResult correctionCheckingResultWithRange: teh replacementString: @"the"] ];
    if (wrold.length)
        return @[ [NSTextCheckingResult spellCheckingResultWithRange: wrold] ];
    return @[];
}

- (NSArray *) suggestGuessesForWord: (NSString *) word inLanguage: (NSString *) language
{
    return @[ @"world" ];
}
@end

static Engine *engine;

static id currentEngine(id self, SEL _cmd)
{
    return engine;
}

static NSString *correction(NSString *string, NSRange range, NSInteger tag)
{
    return [[NSSpellChecker sharedSpellChecker] correctionForWordRange: range inString: string language: @"en"
                                                 inSpellDocumentWithTag: tag];
}

int main(void)
{
    @autoreleasepool {
        method_setImplementation(class_getClassMethod([NSSpellChecker class],
                                                      NSSelectorFromString(@"_currentSpellEngine")),
                                 (IMP) currentEngine);
        expect(correction(@"teh", NSMakeRange(0, 3), 0) == nil, "no correction without an engine");

        engine = [Engine new];
        NSInteger tag = [NSSpellChecker uniqueSpellDocumentTag];
        expect([correction(@"I like teh", NSMakeRange(7, 3), tag) isEqualToString: @"the"], "the engine's correction");
        expect(correction(@"hello wrold", NSMakeRange(6, 5), tag) == nil, "a guess alone is no correction");
        // The engine sees "teh" in the range, which is not the word asked about.
        expect(correction(@"teh cat", NSMakeRange(0, 7), tag) == nil, "no correction for another word");

        NSRange outside[] = { NSMakeRange(1, 5), NSMakeRange(NSNotFound, 0), NSMakeRange(1, NSUIntegerMax) };
        for (size_t i = 0; i < sizeof(outside) / sizeof(outside[0]); i++) {
            BOOL raised = NO;
            @try {
                correction(@"teh", outside[i], tag);
            } @catch (NSException *exception) {
                raised = [exception.name isEqualToString: NSRangeException];
            }
            expect(raised, "a range outside the string raises");
        }

        [[NSSpellChecker sharedSpellChecker] ignoreWord: @"teh" inSpellDocumentWithTag: tag];
        expect(correction(@"teh", NSMakeRange(0, 3), tag) == nil, "an ignored word is not corrected");
        NSInteger other = [NSSpellChecker uniqueSpellDocumentTag];
        expect([correction(@"teh", NSMakeRange(0, 3), other) isEqualToString: @"the"], "ignored in its document only");
        [[NSSpellChecker sharedSpellChecker] learnWord: @"teh"];
        expect(correction(@"teh", NSMakeRange(0, 3), other) == nil, "a learned word is not corrected");
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
