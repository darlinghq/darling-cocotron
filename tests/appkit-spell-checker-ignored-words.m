// CFLAGS: -framework AppKit
// -[NSSpellChecker setIgnoredWords:inSpellDocumentWithTag:] replaces the document's ignored words.
// No window server needed.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(NSInteger tag, NSArray *words, const char *what)
{
    NSArray *ignored = [[NSSpellChecker sharedSpellChecker] ignoredWordsInSpellDocumentWithTag: tag];
    if (![[NSSet setWithArray: ignored] isEqual: [NSSet setWithArray: words]]) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

int main(void)
{
    @autoreleasepool {
        NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];
        NSInteger tag = [NSSpellChecker uniqueSpellDocumentTag];

        [checker setIgnoredWords: @[ @"teh", @"wrold" ] inSpellDocumentWithTag: tag];
        expect(tag, @[ @"teh", @"wrold" ], "the words set");
        [checker setIgnoredWords: @[ @"adn" ] inSpellDocumentWithTag: tag];
        expect(tag, @[ @"adn" ], "the words are replaced");
        [checker setIgnoredWords: @[] inSpellDocumentWithTag: tag];
        expect(tag, @[], "an empty list ignores nothing");
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
