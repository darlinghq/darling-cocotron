// CFLAGS: -framework AppKit -framework Foundation
// Reading RTF asks whether the font of a \f is installed. Listing the installed
// fonts is slow, so the reader asks once per name in a document, not at every
// switch. The asks are counted, not timed. The fonts of a document with many
// switches must be those of documents that hold a single switch each.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static IMP originalAvailableFonts;
static int fontListAsks;

static NSArray *countingAvailableFonts(id self, SEL _cmd) {
    fontListAsks++;
    return ((NSArray * (*) (id, SEL)) originalAvailableFonts)(self, _cmd);
}

static NSAttributedString *readRTF(NSString *rtf) {
    return [[[NSAttributedString alloc]
               initWithRTF: [rtf dataUsingEncoding: NSASCIIStringEncoding]
        documentAttributes: NULL] autorelease];
}

// Font table entries. The first four are the table at the start; the last two
// redefine \f0 and \f2 further down. \f9 is in no table.
enum { HELVETICA, COURIER, MISSING, NAMELESS, NEW_F0, NEW_F2, UNKNOWN, KINDS };

static NSString *const entries[KINDS] = {
    @"\\f0\\fswiss\\fcharset0 Helvetica;",
    @"\\f1\\fmodern\\fcharset0 Courier;",
    @"\\f2\\froman\\fcharset0 NoSuchFontOfThisTest;",
    @"\\f3\\fnil\\fcharset0 ;",
    @"\\f0\\froman\\fcharset0 Times-Roman;",
    @"\\f2\\fswiss\\fcharset0 Courier;",
    @"",
};
static const int numbers[KINDS] = {0, 1, 2, 3, 0, 2, 9};

static NSDictionary *singleSwitch(NSString *entry, int number) {
    NSString *rtf = [NSString stringWithFormat:
            @"{\\rtf1\\ansi{\\fonttbl%@}\\fs24\\f%d x}", entry, number];
    return [readRTF(rtf) attributesAtIndex: 0 effectiveRange: NULL];
}

static NSMutableString *body;
static NSMutableString *text;
static NSMutableArray *kinds; // the entry of each token of text

static void token(int kind) {
    NSString *word = [NSString stringWithFormat: @"w%03d ", (int) [kinds count]];
    [body appendString: word];
    [text appendString: word];
    [kinds addObject: [NSNumber numberWithInt: kind]];
}

static void fontSwitch(int kind) {
    [body appendFormat: @"\\f%d ", numbers[kind]];
    token(kind);
}

int main(void) {
    @autoreleasepool {
        NSDictionary *expected[KINDS];
        for (int k = 0; k < KINDS; k++) {
            expected[k] = singleSwitch(entries[k], numbers[k]);
            expect([expected[k] objectForKey: NSFontAttributeName] != nil,
                   "a single switch gives a font");
        }

        // A reader that keeps answers by \f number goes unseen if the new \f2,
        // Courier, looks like what it gets when Courier is taken for not
        // installed. Darling brings no Courier: it is the host's.
        NSDictionary *fallback =
                singleSwitch(@"\\f2\\fswiss\\fcharset0 NoSuchFontOfThisTest;", 2);
        BOOL compare = ![[[expected[NEW_F2] objectForKey: NSFontAttributeName] fontName]
                isEqualToString: [[fallback objectForKey: NSFontAttributeName] fontName]];
        if (!compare)
            puts("SKIP attribute comparison: fonts missing on the host");

        body = [NSMutableString stringWithFormat:
                @"{\\rtf1\\ansi{\\fonttbl%@%@%@%@}\\fs24 ", entries[HELVETICA],
                entries[COURIER], entries[MISSING], entries[NAMELESS]];
        text = [NSMutableString string];
        kinds = [NSMutableArray array];
        for (int i = 0; i < 40; i++) {
            fontSwitch(HELVETICA);
            fontSwitch(COURIER);
            fontSwitch(MISSING);
            fontSwitch(NAMELESS);
            fontSwitch(UNKNOWN);
        }
        // the font of a group ends with it
        fontSwitch(MISSING);
        [body appendString: @"{"];
        fontSwitch(COURIER);
        [body appendString: @"}"];
        token(MISSING);
        // redefined entries, whose names were or were not asked before
        [body appendFormat: @"{\\fonttbl%@%@}", entries[NEW_F0], entries[NEW_F2]];
        for (int i = 0; i < 40; i++) {
            fontSwitch(NEW_F0);
            fontSwitch(COURIER);
            fontSwitch(NEW_F2);
        }
        [body appendString: @"}"];

        Method method = class_getInstanceMethod([NSFontManager class],
                                                @selector(availableFonts));
        originalAvailableFonts = method_setImplementation(
                method, (IMP) countingAvailableFonts);
        NSAttributedString *result = readRTF(body);
        method_setImplementation(method, originalAvailableFonts);

        expect([[result string] isEqualToString: text], "the text is read");
        if (failures != 0)
            return 1;
        for (NSUInteger i = 0; compare && i < [kinds count]; i++) {
            NSDictionary *want = expected[[[kinds objectAtIndex: i] intValue]];
            for (NSUInteger c = i * 5; c < i * 5 + 5; c++) {
                if (![[result attributesAtIndex: c effectiveRange: NULL] isEqual: want]) {
                    fprintf(stderr, "FAIL: attributes of token %d\n", (int) i);
                    failures++;
                    break;
                }
            }
        }
        // Helvetica, Courier, NoSuchFontOfThisTest and Times-Roman
        printf("the font list was asked %d times\n", fontListAsks);
        expect(fontListAsks >= 1 && fontListAsks <= 4,
               "the font list is asked at most once per font name");
    }
    if (failures != 0)
        return 1;
    puts("rtf font switch lookups: PASS");
    return 0;
}
