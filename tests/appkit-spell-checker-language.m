// CFLAGS: -framework AppKit
// -[NSSpellChecker setLanguage:] keeps a language the user prefers and the checker has, and it is the one a
// nil language stands for. The test stands in for the languages and the spell engine. No window server needed.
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

@interface Engine : NSObject {
@public
    NSString *language;
}
@end

@implementation Engine
- (NSArray *) checkString: (NSString *) string offset: (NSUInteger) offset types: (NSTextCheckingTypes) types
                  options: (NSDictionary *) options orthography: (NSOrthography *) orthography
                wordCount: (NSInteger *) wordCount
{
    language = [[[orthography languagesForScript: @"Latn"] firstObject] copy];
    return @[];
}

- (NSArray *) suggestCompletionsForPartialWordRange: (NSRange) range inString: (NSString *) string
                                           language: (NSString *) aLanguage
{
    language = [aLanguage copy];
    return @[];
}
@end

static Engine *engine;

static id currentEngine(id self, SEL _cmd)
{
    return engine;
}

static id available(id self, SEL _cmd)
{
    return @[ @"de", @"en", @"fr" ];
}

static id preferred(id self, SEL _cmd)
{
    return @[ @"fr", @"en", @"it" ];
}

int main(void)
{
    @autoreleasepool {
        method_setImplementation(class_getClassMethod([NSSpellChecker class],
                                                      NSSelectorFromString(@"_currentSpellEngine")),
                                 (IMP) currentEngine);
        method_setImplementation(class_getInstanceMethod([NSSpellChecker class], @selector(availableLanguages)),
                                 (IMP) available);
        method_setImplementation(class_getClassMethod([NSLocale class], @selector(preferredLanguages)),
                                 (IMP) preferred);
        engine = [Engine new];
        NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];

        expect([[checker userPreferredLanguages] isEqual: (@[ @"fr", @"en" ])],
               "the preferred languages the checker has");
        expect([checker setLanguage: @"fr"] && [[checker language] isEqualToString: @"fr"], "a language is kept");
        [checker completionsForPartialWordRange: NSMakeRange(0, 2) inString: @"wo" language: nil
                         inSpellDocumentWithTag: 0];
        expect([engine->language isEqualToString: @"fr"], "a nil language is the kept one");
        [checker checkSpellingOfString: @"wo" startingAt: 0];
        expect([engine->language isEqualToString: @"fr"], "the search uses the kept language");
        engine->language = nil;
        [checker checkSpellingOfString: @"wo" startingAt: 0 language: nil wrap: NO inSpellDocumentWithTag: 0
                             wordCount: NULL];
        expect([engine->language isEqualToString: @"fr"], "so does the search with a nil language");
        expect([checker setLanguage: @"de"] && [[checker language] isEqualToString: @"fr"],
               "a language the user does not prefer is not kept");
        expect(![checker setLanguage: @"it"] && [[checker language] isEqualToString: @"fr"],
               "a language the checker does not have is refused");
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
