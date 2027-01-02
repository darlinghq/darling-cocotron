// CFLAGS: -framework AppKit
// -[NSSpellChecker countWordsInString:language:] counts the words the text views move over.
// No window server needed.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(NSString *string, NSString *language, NSInteger words, const char *what)
{
    NSInteger count = [[NSSpellChecker sharedSpellChecker] countWordsInString: string language: language];
    if (count != words) {
        fprintf(stderr, "FAIL: %s: %ld words, expected %ld\n", what, (long) count, (long) words);
        failures++;
    }
}

static NSString *utf8(const char *bytes)
{
    return [NSString stringWithUTF8String: bytes];
}

int main(void)
{
    @autoreleasepool {
        expect(@"", @"en", 0, "an empty string");
        expect(@" \n\t", @"en", 0, "only white space");
        expect(@"... - !", @"en", 0, "only punctuation");
        expect(@"one", @"en", 1, "one word");
        expect(@"Hello, world!", @"en", 2, "punctuation between and after words");
        expect(@"  don't stop\n42 times.  ", nil, 4, "an apostrophe, digits and no language");
        expect(utf8("\xe2\x9d\xa4\xef\xb8\x8f"), @"en", 0, "a symbol with a variation selector");
        expect(utf8("a \xe2\x9d\xa4\xef\xb8\x8f b"), @"en", 2, "a variation selector between words");
        expect(utf8("\xf0\xa0\x80\x80\xf0\xa0\x80\x81 \xf0\xa0\x80\x82"), @"ja", 2, "letters outside the basic plane");
        expect(utf8("one \xf0\x9f\x98\x80"), @"en", 1, "an emoji is no word");
        expect(utf8("\xe4\xb8\xad\xe6\x96\x87\xe5\x88\x86\xe8\xaf\x8d"), @"zh", 1, "limit: an unspaced run is one word");
    }

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
