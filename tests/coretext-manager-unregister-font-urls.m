/* CTFontManagerUnregisterFontURLs removes fonts that CTFontManagerRegisterFontURLs added, so that they no longer
 * take part in descriptor matching. Its handler gets an empty array when every file was unregistered, else errors
 * whose kCTFontManagerErrorFontURLsKey names the files that were not (CTFontManager.h). A path through a symlinked
 * directory names the same file. */
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <dlfcn.h>
#include <stdio.h>
#include <unistd.h>

typedef void (*UnregisterFontURLs)(CFArrayRef, CTFontManagerScope, bool (^)(CFArrayRef errors, bool done));

static UnregisterFontURLs unregisterFunction;
static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The errors of the one handler call, or nil when the handler was not called exactly once, with done, before
// the function returned.
static NSArray *unregisterURLs(NSArray *urls)
{
    __block int calls = 0;
    __block BOOL done = NO;
    __block NSArray *errors = nil;
    unregisterFunction((CFArrayRef) urls, kCTFontManagerScopeProcess, ^bool(CFArrayRef list, bool last) {
        calls++;
        done = last;
        errors = [[(NSArray *) list copy] autorelease];
        return true;
    });
    return calls == 1 && done ? errors : nil;
}

static BOOL isNotRegistered(NSArray *errors, NSURL *url)
{
    if ([errors count] != 1)
        return NO;
    NSError *error = [errors objectAtIndex: 0];
    NSArray *urls = [[error userInfo] objectForKey: (NSString *) kCTFontManagerErrorFontURLsKey];
    return [[error domain] isEqualToString: (NSString *) kCTFontManagerErrorDomain]
        && [error code] == kCTFontManagerErrorNotRegistered && [urls count] == 1
        && [[urls objectAtIndex: 0] isEqual: url];
}

// Foundation raises when it standardizes a path this long.
static BOOL isOverLong(NSURL *url)
{
    return [url isFileURL] && [[url path] length] >= 1023;
}

static BOOL registerURL(NSURL *url)
{
    return CTFontManagerRegisterFontsForURL((CFURLRef) url, kCTFontManagerScopeProcess, NULL);
}

// Replaces the PostScript name, at the same length, wherever the file holds it, as single bytes or as UTF-16BE.
// The table checksums go stale; FreeType does not check them.
static BOOL renameFont(NSURL *font, NSString *oldName, NSString *newName)
{
    NSMutableData *data = [NSMutableData dataWithContentsOfURL: font];
    NSStringEncoding encodings[] = {NSASCIIStringEncoding, NSUTF16BigEndianStringEncoding};
    NSUInteger replaced = 0;
    for (int i = 0; i < 2; i++) {
        NSData *old = [oldName dataUsingEncoding: encodings[i]];
        NSRange rest = NSMakeRange(0, [data length]);
        NSRange found;
        while ((found = [data rangeOfData: old options: 0 range: rest]).location != NSNotFound) {
            [data replaceBytesInRange: found withBytes: [[newName dataUsingEncoding: encodings[i]] bytes]];
            rest = NSMakeRange(NSMaxRange(found), [data length] - NSMaxRange(found));
            replaced++;
        }
    }
    return replaced > 0 && [data writeToURL: font atomically: YES];
}

// Whether asking for the name gives a font of that name, not a substitute.
static BOOL nameResolves(NSString *name)
{
    CTFontRef font = CTFontCreateWithName((CFStringRef) name, 12, NULL);
    if (font == NULL)
        return NO;
    NSString *found = [(NSString *) CTFontCopyPostScriptName(font) autorelease];
    CFRelease(font);
    return [found isEqualToString: name];
}

// The file and PostScript name of every face that matching reports, sorted.
static NSArray *installedFaces(void)
{
    CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
    NSArray *matches = (NSArray *) CTFontCollectionCreateMatchingFontDescriptors(collection);
    NSMutableArray *faces = [NSMutableArray array];
    for (id match in matches) {
        NSURL *url = [(NSURL *) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) match, kCTFontURLAttribute) autorelease];
        NSString *name = [(NSString *) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) match, kCTFontNameAttribute) autorelease];
        [faces addObject: [NSString stringWithFormat: @"%@\n%@", [url path], name]];
    }
    [matches release];
    CFRelease(collection);
    return [faces sortedArrayUsingSelector: @selector(compare:)];
}

static BOOL hasFile(NSArray *faces, NSString *fileName)
{
    NSString *part = [NSString stringWithFormat: @"/%@\n", fileName];
    for (NSString *face in faces) {
        if ([face rangeOfString: part].location != NSNotFound)
            return YES;
    }
    return NO;
}

int main(void)
{
    unregisterFunction = (UnregisterFontURLs) dlsym(RTLD_DEFAULT, "CTFontManagerUnregisterFontURLs");
    if (unregisterFunction == NULL) {
        printf("FAIL CTFontManagerUnregisterFontURLs\n");
        return 1;
    }

    @autoreleasepool {
        NSFileManager *files = [NSFileManager defaultManager];
        CTFontRef installed = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        NSURL *source = nil;
        NSString *original = nil;
        if (installed != NULL) {
            source = [(NSURL *) CTFontCopyAttribute(installed, kCTFontURLAttribute) autorelease];
            original = [(NSString *) CTFontCopyPostScriptName(installed) autorelease];
            CFRelease(installed);
        }
        if (![source isFileURL] || [original length] == 0) {
            printf("FAIL: coretext-manager-unregister-font-urls: no Helvetica font file\n");
            return 1;
        }

        NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"unregister-font-urls-%d", getpid()]];
        NSString *real = [directory stringByAppendingPathComponent: @"real"];
        NSString *link = [directory stringByAppendingPathComponent: @"link"];
        CHECK([files createDirectoryAtPath: real withIntermediateDirectories: YES attributes: nil error: NULL]);
        CHECK(symlink("real", [link fileSystemRepresentation]) == 0);

        // Copies of an installed font's file, under names no other font has.
        NSString *extension = [[source path] pathExtension];
        NSString *names[3];
        NSURL *fonts[3];
        for (int i = 0; i < 3; i++) {
            names[i] = [NSString stringWithFormat: @"unregister-%d-%d.%@", getpid(), i, extension];
            fonts[i] = [NSURL fileURLWithPath: [real stringByAppendingPathComponent: names[i]]];
            CHECK(fonts[i] != nil);
            CHECK([files copyItemAtURL: source toURL: fonts[i] error: NULL]);
        }

        NSArray *before = installedFaces();
        CHECK([before count] > 0);
        CHECK(isNotRegistered(unregisterURLs(@[fonts[0]]), fonts[0]));

        CHECK(registerURL(fonts[0]));
        CHECK(hasFile(installedFaces(), names[0]));
        CHECK(registerURL(fonts[1]));

        NSArray *errors = unregisterURLs(@[fonts[0]]);
        CHECK(errors != nil && [errors count] == 0);
        NSArray *faces = installedFaces();
        CHECK(!hasFile(faces, names[0]));
        CHECK(hasFile(faces, names[1]));
        CHECK(isNotRegistered(unregisterURLs(@[fonts[0]]), fonts[0]));

        // An error each, in order, for the URL that is no file and the file that is not registered.
        NSURL *web = [NSURL URLWithString: @"http://example.invalid/font.ttf"];
        CHECK(web != nil);
        errors = unregisterURLs(@[web, fonts[1], fonts[0]]);
        CHECK([errors count] == 2);
        if ([errors count] == 2) {
            CHECK(isNotRegistered([errors subarrayWithRange: NSMakeRange(0, 1)], web));
            CHECK(isNotRegistered([errors subarrayWithRange: NSMakeRange(1, 1)], fonts[0]));
        }
        CHECK([installedFaces() isEqualToArray: before]);

        // Foundation raises when it makes a file system path of "/..", which standardizes to nothing.
        NSURL *dotDot = [NSURL fileURLWithPath: @"/.." isDirectory: NO];
        CHECK([dotDot isFileURL]);
        // Without this the checks below could pass because NSURL changed the path.
        CHECK([[dotDot path] isEqualToString: @"/.."]);
        CHECK(!registerURL(dotDot));
        CHECK(registerURL(fonts[0]));
        errors = unregisterURLs(@[fonts[0], dotDot, fonts[1]]);
        CHECK([errors count] == 2);
        if ([errors count] == 2) {
            CHECK(isNotRegistered([errors subarrayWithRange: NSMakeRange(0, 1)], dotDot));
            CHECK(isNotRegistered([errors subarrayWithRange: NSMakeRange(1, 1)], fonts[1]));
        }
        CHECK([installedFaces() isEqualToArray: before]);

        // Longer than any path the system takes. NSURL can give nil for such a path.
        const NSUInteger lengths[] = {1100, 5000};
        for (int i = 0; i < 2; i++) {
            NSString *longPath = [@"/" stringByPaddingToLength: lengths[i] withString: @"a" startingAtIndex: 0];
            // isDirectory: keeps NSURL from calling stat, which in older builds overflows on a path this long.
            NSURL *overLong = [NSURL fileURLWithPath: longPath isDirectory: NO];
            if (overLong == nil)
                overLong = [NSURL URLWithString: [@"file://" stringByAppendingString: longPath]];
            if (overLong == nil) {
                printf("SKIP over-long path: no URL for %lu characters\n", (unsigned long) lengths[i]);
                continue;
            }
            CHECK(isOverLong(overLong));
            CHECK(isNotRegistered(unregisterURLs(@[overLong]), overLong));
            CHECK(registerURL(fonts[0]));
            errors = unregisterURLs(@[fonts[0], overLong, fonts[1]]);
            CHECK([errors count] == 2);
            if ([errors count] == 2) {
                CHECK(isNotRegistered([errors subarrayWithRange: NSMakeRange(0, 1)], overLong));
                CHECK(isNotRegistered([errors subarrayWithRange: NSMakeRange(1, 1)], fonts[1]));
            }
            CHECK([installedFaces() isEqualToArray: before]);
        }

        // What a name resolved to is forgotten when its font is unregistered.
        NSString *unique = [[NSString stringWithFormat: @"Q%d", getpid()]
                stringByPaddingToLength: [original length] withString: @"Q" startingAtIndex: 0];
        NSURL *renamed = [NSURL fileURLWithPath: [real stringByAppendingPathComponent:
                [NSString stringWithFormat: @"unregister-%d-renamed.%@", getpid(), extension]]];
        CHECK(renamed != nil);
        CHECK([files copyItemAtURL: source toURL: renamed error: NULL]);
        CHECK(renameFont(renamed, original, unique));
        CHECK(registerURL(renamed));
        CHECK(nameResolves(unique));
        errors = unregisterURLs(@[renamed]);
        CHECK(errors != nil && [errors count] == 0);
        CHECK(!nameResolves(unique));

        NSURL *throughLink = [NSURL fileURLWithPath: [link stringByAppendingPathComponent: names[2]]];
        CHECK(throughLink != nil);
        CHECK(registerURL(throughLink));
        errors = unregisterURLs(@[fonts[2]]);
        CHECK(errors != nil && [errors count] == 0);
        CHECK([installedFaces() isEqualToArray: before]);

        CHECK([files removeItemAtPath: directory error: NULL]);
    }
    if (failures == 0)
        printf("PASS: coretext-manager-unregister-font-urls\n");
    return failures != 0;
}
