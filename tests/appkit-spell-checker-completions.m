// CFLAGS: -framework AppKit
// -[NSSpellChecker completionsForPartialWordRange:inString:language:inSpellDocumentWithTag:] gives the spell
// engine's completions, in its order. Darling installs no engine, so the test stands in for one.
// No window server needed.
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
    NSArray *answer;
    NSRange range;
    NSString *string, *language;
}
@end

@implementation Engine
- (NSArray *) suggestCompletionsForPartialWordRange: (NSRange) aRange inString: (NSString *) aString
                                           language: (NSString *) aLanguage
{
    range = aRange;
    string = [aString copy];
    language = [aLanguage copy];
    return answer;
}
@end

static Engine *engine;

static id currentEngine(id self, SEL _cmd)
{
    return engine;
}

int main(void)
{
    @autoreleasepool {
        method_setImplementation(class_getClassMethod([NSSpellChecker class],
                                                      NSSelectorFromString(@"_currentSpellEngine")),
                                 (IMP) currentEngine);
        NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];

        expect([[checker completionsForPartialWordRange: NSMakeRange(0, 2) inString: @"wo" language: @"en"
                                 inSpellDocumentWithTag: 0] isEqual: @[]],
               "without an engine there are no completions");

        engine = [Engine new];
        engine->answer = @[ @"world", @"word" ];
        NSArray *completions = [checker completionsForPartialWordRange: NSMakeRange(6, 2) inString: @"Hello wo"
                                                              language: @"fr" inSpellDocumentWithTag: 0];
        expect([completions isEqual: (@[ @"world", @"word" ])], "the engine's completions, in its order");
        expect(NSEqualRanges(engine->range, NSMakeRange(6, 2)) && [engine->string isEqualToString: @"Hello wo"]
                   && [engine->language isEqualToString: @"fr"],
               "the engine gets the range, string and language");

        [checker completionsForPartialWordRange: NSMakeRange(0, 2) inString: @"wo" language: nil
                         inSpellDocumentWithTag: 0];
        expect(engine->language.length > 0, "a nil language is replaced");

        NSRange outside[] = { NSMakeRange(1, 5), NSMakeRange(3, 0), NSMakeRange(NSNotFound, 0),
                              NSMakeRange(1, NSUIntegerMax) };
        for (size_t i = 0; i < sizeof(outside) / sizeof(outside[0]); i++) {
            BOOL raised = NO;
            @try {
                [checker completionsForPartialWordRange: outside[i] inString: @"wo" language: @"en"
                                 inSpellDocumentWithTag: 0];
            } @catch (NSException *exception) {
                raised = [exception.name isEqualToString: NSRangeException];
            }
            expect(raised, "a range outside the string raises");
        }
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
