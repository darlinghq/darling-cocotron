// CFLAGS: -framework CoreText -framework Foundation -framework CoreGraphics
/* CTFontManagerEnableFontDescriptors, as measured on macOS 26.7.3: disabling an installed font changes nothing
 * visible; a font registered for the process has no scope while disabled and its name finds the installed copy;
 * enabling restores it. Empty and NULL arrays return. */
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CTFontManagerScope scopeOf(NSURL *url)
{
    return CTFontManagerGetScopeForURL((CFURLRef) url);
}

static void enable(NSArray *descriptors, bool enabled)
{
    CTFontManagerEnableFontDescriptors((CFArrayRef) descriptors, enabled);
}

static NSArray *descriptorsOf(NSURL *url)
{
    return [(NSArray *) CTFontManagerCreateFontDescriptorsFromURL((CFURLRef) url) autorelease];
}

// The number of faces that matching reports for a file of this name.
static NSUInteger facesOfFile(NSString *fileName)
{
    CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
    NSArray *matches = (NSArray *) CTFontCollectionCreateMatchingFontDescriptors(collection);
    NSUInteger count = 0;
    for (id match in matches) {
        NSURL *url = [(NSURL *) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) match, kCTFontURLAttribute) autorelease];
        if ([[[url path] lastPathComponent] isEqualToString: fileName])
            count++;
    }
    [matches release];
    CFRelease(collection);
    return count;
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

// The graphics font that a font made by this name uses, or NULL. The caller releases it.
static CGFontRef copyGraphicsFontByName(NSString *name)
{
    CTFontRef font = CTFontCreateWithName((CFStringRef) name, 12, NULL);
    if (font == NULL)
        return NULL;
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    CFRelease(font);
    return graphicsFont;
}

int main(void)
{
    @autoreleasepool {
        NSFileManager *files = [NSFileManager defaultManager];
        CTFontRef helvetica = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        NSURL *installed = nil;
        NSString *postScriptName = nil;
        if (helvetica != NULL) {
            installed = [(NSURL *) CTFontCopyAttribute(helvetica, kCTFontURLAttribute) autorelease];
            postScriptName = [(NSString *) CTFontCopyPostScriptName(helvetica) autorelease];
            CFRelease(helvetica);
        }
        char temporary[PATH_MAX];
        if (![installed isFileURL] || postScriptName == nil
                || realpath([NSTemporaryDirectory() fileSystemRepresentation], temporary) == NULL) {
            printf("FAIL: coretext-manager-enable-font-descriptors: no Helvetica font file or temporary directory\n");
            return 1;
        }

        NSString *directory = [[NSString stringWithUTF8String: temporary] stringByAppendingPathComponent:
                [NSString stringWithFormat: @"enable-fonts-%d", getpid()]];
        CHECK([files createDirectoryAtPath: directory withIntermediateDirectories: YES attributes: nil error: NULL]);
        NSString *name = [NSString stringWithFormat: @"enable-%d.%@", getpid(), [[installed path] pathExtension]];
        NSURL *font = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent: name]];
        CHECK([files copyItemAtURL: installed toURL: font error: NULL]);

        enable(nil, false);
        enable(@[], false);

        NSArray *descriptors = descriptorsOf(installed);
        CHECK([descriptors count] > 0);
        NSUInteger installedFaces = facesOfFile([[installed path] lastPathComponent]);
        enable(descriptors, false);
        CHECK(scopeOf(installed) == kCTFontManagerScopeUser);
        CHECK(facesOfFile([[installed path] lastPathComponent]) == installedFaces);
        enable(descriptors, true);
        CHECK(scopeOf(installed) == kCTFontManagerScopeUser);
        CHECK(facesOfFile([[installed path] lastPathComponent]) == installedFaces);

        CHECK(CTFontManagerRegisterFontsForURL((CFURLRef) font, kCTFontManagerScopeProcess, NULL));
        NSUInteger faces = facesOfFile(name);
        CHECK(faces > 0);
        descriptors = descriptorsOf(font);
        CHECK([descriptors count] > 0);

        // Descriptors of data alone name no file.
        CTFontDescriptorRef data = CTFontManagerCreateFontDescriptorFromData(
                (CFDataRef) [NSData dataWithContentsOfURL: font]);
        CHECK(data != NULL);
        if (data != NULL) {
            enable(@[(id) data], false);
            CFRelease(data);
        }
        CHECK(scopeOf(font) == kCTFontManagerScopeProcess);

        // Two descriptors of the one file in one call.
        NSArray *twice = [descriptors arrayByAddingObjectsFromArray: descriptorsOf(font)];
        enable(twice, false);
        CHECK(scopeOf(font) == kCTFontManagerScopeNone);
        CHECK(facesOfFile(name) == 0);
        CTFontRef byName = CTFontCreateWithName((CFStringRef) postScriptName, 12, NULL);
        CHECK(byName != NULL);
        if (byName != NULL) {
            CHECK([[(NSString *) CTFontCopyPostScriptName(byName) autorelease] isEqualToString: postScriptName]);
            CFRelease(byName);
        }
        enable(twice, true);
        CHECK(scopeOf(font) == kCTFontManagerScopeProcess);
        CHECK(facesOfFile(name) == faces);

        // A copy under a PostScript name no other font has, so that the name can only find this file.
        NSString *unique = [[NSString stringWithFormat: @"Q%d", getpid()]
                stringByPaddingToLength: [postScriptName length] withString: @"Q" startingAtIndex: 0];
        NSURL *renamed = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent:
                [NSString stringWithFormat: @"enable-%d-renamed.%@", getpid(), [[installed path] pathExtension]]]];
        CHECK([files copyItemAtURL: installed toURL: renamed error: NULL]);
        CHECK(renameFont(renamed, postScriptName, unique));
        CHECK(CTFontManagerRegisterFontsForURL((CFURLRef) renamed, kCTFontManagerScopeProcess, NULL));

        // A descriptor with a name alone names no file.
        CTFontDescriptorRef nameOnly = CTFontDescriptorCreateWithNameAndSize((CFStringRef) unique, 12);
        NSURL *found = [(NSURL *) CTFontDescriptorCopyAttribute(nameOnly, kCTFontURLAttribute) autorelease];
        CHECK([[found path] isEqualToString: [renamed path]]);
        enable(@[(id) nameOnly], false);
        CHECK(scopeOf(renamed) == kCTFontManagerScopeProcess);

        // Disabling forgets what the name resolved to. The first font is kept, so its address is not reused.
        CGFontRef before = copyGraphicsFontByName(unique);
        CHECK(before != NULL);
        enable(descriptorsOf(renamed), false);
        CGFontRef after = copyGraphicsFontByName(unique);
        CHECK(after != before);
        found = [(NSURL *) CTFontDescriptorCopyAttribute(nameOnly, kCTFontURLAttribute) autorelease];
        CHECK(![[found path] isEqualToString: [renamed path]]);
        CGFontRelease(before);
        CGFontRelease(after);
        CFRelease(nameOnly);

        // Enabling an enabled file changes nothing, so what the name resolved to is kept.
        enable(descriptorsOf(renamed), true);
        before = copyGraphicsFontByName(unique);
        enable(descriptorsOf(renamed), true);
        after = copyGraphicsFontByName(unique);
        CHECK(before != NULL && after == before);
        CGFontRelease(before);
        CGFontRelease(after);

        // Registering a disabled file registers it afresh.
        enable(descriptors, false);
        CHECK(CTFontManagerRegisterFontsForURL((CFURLRef) font, kCTFontManagerScopeSession, NULL));
        CHECK(scopeOf(font) == kCTFontManagerScopeSession);
        CHECK(facesOfFile(name) == faces);

        // A file that vanished while disabled answers again once enabled.
        NSURL *away = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent: @"away"]];
        enable(descriptors, false);
        CHECK([files moveItemAtURL: font toURL: away error: NULL]);
        CHECK(scopeOf(font) == kCTFontManagerScopeNone);
        enable(descriptors, true);
        CHECK(scopeOf(font) == kCTFontManagerScopeSession);
        CHECK([files moveItemAtURL: away toURL: font error: NULL]);

        // A disabled file can be unregistered, after which enabling does nothing.
        enable(descriptors, false);
        __block BOOL unregistered = NO;
        CTFontManagerUnregisterFontURLs((CFArrayRef) @[font], kCTFontManagerScopeProcess, ^bool(CFArrayRef errors, bool done) {
            unregistered = CFArrayGetCount(errors) == 0;
            return true;
        });
        CHECK(unregistered);
        enable(descriptors, true);
        CHECK(scopeOf(font) == kCTFontManagerScopeNone);
        CHECK(facesOfFile(name) == 0);

        CHECK([files removeItemAtPath: directory error: NULL]);
    }
    if (failures == 0)
        printf("PASS: coretext-manager-enable-font-descriptors\n");
    return failures != 0;
}
