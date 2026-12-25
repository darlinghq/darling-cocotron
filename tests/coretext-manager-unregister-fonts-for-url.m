// CFLAGS: -framework CoreText -framework Foundation
/* CTFontManagerUnregisterFontsForURL removes a font that CTFontManagerRegisterFontsForURL added, so that it no
 * longer takes part in descriptor matching. It returns false with kCTFontManagerErrorNotRegistered, naming the
 * URL, for a file that is not registered, and with kCTFontManagerErrorInvalidFontData for a URL that is no file. */
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL registerURL(NSURL *url)
{
    return CTFontManagerRegisterFontsForURL((CFURLRef) url, kCTFontManagerScopeProcess, NULL);
}

static BOOL unregisterURL(NSURL *url, CFErrorRef *error)
{
    return CTFontManagerUnregisterFontsForURL((CFURLRef) url, kCTFontManagerScopeProcess, error);
}

static void checkRefused(NSURL *url, CFIndex code)
{
    CFErrorRef error = NULL;
    CHECK(!unregisterURL(url, &error));
    NSError *failure = [(NSError *) error autorelease];
    CHECK([[failure domain] isEqualToString: (NSString *) kCTFontManagerErrorDomain]);
    CHECK([failure code] == code);
    CHECK([[[failure userInfo] objectForKey: (NSString *) kCTFontManagerErrorFontURLsKey] isEqual: @[url]]);
    CHECK(!unregisterURL(url, NULL));
}

static void checkNotRegistered(NSURL *url)
{
    checkRefused(url, kCTFontManagerErrorNotRegistered);
}

// Whether matching reports a face of the file.
static BOOL isMatched(NSString *fileName)
{
    CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
    NSArray *matches = (NSArray *) CTFontCollectionCreateMatchingFontDescriptors(collection);
    BOOL found = NO;
    for (id match in matches) {
        NSURL *url = [(NSURL *) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) match, kCTFontURLAttribute) autorelease];
        if ([[[url path] lastPathComponent] isEqualToString: fileName])
            found = YES;
    }
    [matches release];
    CFRelease(collection);
    return found;
}

int main(void)
{
    @autoreleasepool {
        CTFontRef installed = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        NSURL *source = nil;
        if (installed != NULL) {
            source = [(NSURL *) CTFontCopyAttribute(installed, kCTFontURLAttribute) autorelease];
            CFRelease(installed);
        }
        if (![source isFileURL]) {
            printf("FAIL: coretext-manager-unregister-fonts-for-url: no Helvetica font file\n");
            return 1;
        }

        NSString *name = [NSString stringWithFormat: @"unregister-for-url-%d.%@", getpid(), [[source path] pathExtension]];
        NSURL *font = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent: name]];
        CHECK([[NSFileManager defaultManager] copyItemAtURL: source toURL: font error: NULL]);

        checkNotRegistered(font);
        checkNotRegistered(source);
        checkNotRegistered([NSURL fileURLWithPath: @"/nonexistent/font.ttf"]);
        checkRefused([NSURL URLWithString: @"http://localhost/font.ttf"], kCTFontManagerErrorInvalidFontData);

        CHECK(registerURL(font));
        CHECK(isMatched(name));
        CFErrorRef error = NULL;
        CHECK(unregisterURL(font, &error));
        CHECK(error == NULL);
        CHECK(!isMatched(name));
        checkNotRegistered(font);

        // The second registration is refused, so one unregistration removes the font.
        CHECK(registerURL(font));
        CHECK(!registerURL(font));
        CHECK(unregisterURL(font, NULL));
        CHECK(!isMatched(name));
        checkNotRegistered(font);

        CHECK([[NSFileManager defaultManager] removeItemAtURL: font error: NULL]);
    }
    if (failures == 0)
        printf("PASS: coretext-manager-unregister-fonts-for-url\n");
    return failures != 0;
}
