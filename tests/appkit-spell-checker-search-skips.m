// CFLAGS: -framework AppKit
// -[NSSpellChecker checkSpellingOfString:startingAt:...] and a text view's spell checking pass over ignored and
// learned words. Darling installs no spell engine, so the test stands in for one.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;

// Calls "teh" and "wrold" misspelled, as in "teh wrold".
@interface Engine : NSObject
@end

@implementation Engine
- (NSArray *) checkString: (NSString *) string offset: (NSUInteger) offset types: (NSTextCheckingTypes) types
                  options: (NSDictionary *) options orthography: (NSOrthography *) orthography
                wordCount: (NSInteger *) wordCount
{
    NSMutableArray *results = [NSMutableArray array];

    for (NSValue *value in @[ [NSValue valueWithRange: NSMakeRange(0, 3)],
                              [NSValue valueWithRange: NSMakeRange(4, 5)] ]) {
        NSRange range = [value rangeValue];
        if (range.location >= offset && NSMaxRange(range) <= [string length])
            [results addObject: [NSTextCheckingResult spellCheckingResultWithRange: range]];
    }
    return results;
}
@end

// Records the ranges a text view marks as misspelled.
@interface Delegate : NSObject <NSTextViewDelegate> {
@public
    NSMutableArray *marked;
}
@end

@implementation Delegate
- (NSInteger) textView: (NSTextView *) textView shouldSetSpellingState: (NSInteger) value range: (NSRange) range
{
    [marked addObject: [NSValue valueWithRange: range]];
    return value;
}
@end

static Engine *engine;

static id currentEngine(id self, SEL _cmd)
{
    return engine;
}

// There is no panel to show the word in.
static void updatePanel(id self, SEL _cmd, NSString *word)
{
}

static void confirm(BOOL ok, const char *what)
{
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static void textViewPasses(void)
{
    NSTextView *view = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
    Delegate *delegate = [[Delegate alloc] init];
    delegate->marked = [NSMutableArray array];
    view.delegate = delegate;
    view.string = @"teh wrold ok";
    view.selectedRange = NSMakeRange(12, 0);
    [[NSSpellChecker sharedSpellChecker] ignoreWord: @"teh" inSpellDocumentWithTag: view.spellCheckerDocumentTag];

    view.continuousSpellCheckingEnabled = YES;
    confirm([delegate->marked isEqual: @[ [NSValue valueWithRange: NSMakeRange(4, 5)] ]],
          "continuous checking marks the later word only");
    view.continuousSpellCheckingEnabled = NO;

    // From the end of the text the search starts over.
    [view checkSpelling: nil];
    confirm(NSEqualRanges(view.selectedRange, NSMakeRange(4, 5)), "checkSpelling: passes over an ignored word");
    [view checkSpelling: nil];
    confirm(NSEqualRanges(view.selectedRange, NSMakeRange(4, 5)), "nothing follows the wrong word");

    [[NSSpellChecker sharedSpellChecker] ignoreWord: @"wrold" inSpellDocumentWithTag: view.spellCheckerDocumentTag];
    view.selectedRange = NSMakeRange(12, 0);
    [view checkSpelling: nil];
    confirm(NSEqualRanges(view.selectedRange, NSMakeRange(0, 0)), "with every word ignored none is selected");
}

static void expect(NSInteger tag, NSRange range, const char *what)
{
    NSRange found = [[NSSpellChecker sharedSpellChecker] checkSpellingOfString: @"teh wrold" startingAt: 0
                                                                      language: @"en" wrap: NO
                                                        inSpellDocumentWithTag: tag wordCount: NULL];
    if (!NSEqualRanges(found, range)) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

int main(void)
{
    @autoreleasepool {
        method_setImplementation(class_getClassMethod([NSSpellChecker class],
                                                      NSSelectorFromString(@"_currentSpellEngine")),
                                 (IMP) currentEngine);
        method_setImplementation(class_getInstanceMethod([NSSpellChecker class],
                                                         @selector(updateSpellingPanelWithMisspelledWord:)),
                                 (IMP) updatePanel);
        [NSApplication sharedApplication];
        engine = [Engine new];
        textViewPasses();
        NSInteger tag = [NSSpellChecker uniqueSpellDocumentTag];

        expect(tag, NSMakeRange(0, 3), "the first misspelling");
        [[NSSpellChecker sharedSpellChecker] ignoreWord: @"teh" inSpellDocumentWithTag: tag];
        expect(tag, NSMakeRange(4, 5), "an ignored word is passed over");
        [[NSSpellChecker sharedSpellChecker] learnWord: @"wrold"];
        expect(tag, NSMakeRange(0, 0), "a learned word is passed over");
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
