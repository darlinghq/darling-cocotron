// CFLAGS: -framework CoreText -framework Foundation -framework CoreGraphics
/* CTFontManagerEnableFontDescriptors, as measured on macOS 26.7.3: disabling an installed font changes nothing
 * visible; a font registered for the process has no scope while disabled and its name finds the installed copy;
 * enabling restores it. Empty and NULL arrays return. As measured on macOS 15.8.3: a descriptor with a name alone
 * disables and enables the registered file of that name, and a disabled file cannot be unregistered. The name is
 * taken in any letter case, as fontconfig does. */
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

// Exported, but in no public header.
extern const CFStringRef kCTFontPostScriptNameAttribute;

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
        // Neither a URL nor a name that is a string.
        CTFontDescriptorRef sizeOnly = CTFontDescriptorCreateWithAttributes(
                (CFDictionaryRef) @{(id) kCTFontSizeAttribute: @12, (id) kCTFontNameAttribute: @1});
        enable(@[(id) sizeOnly], false);
        enable(@[(id) sizeOnly], true);
        CFRelease(sizeOnly);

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
        if (data != NULL)
            enable(@[(id) data], false);
        CHECK(scopeOf(font) == kCTFontManagerScopeProcess);

        // Two descriptors of the one file in one call.
        NSArray *twice = [descriptors arrayByAddingObjectsFromArray: descriptorsOf(font)];
        enable(twice, false);
        CHECK(scopeOf(font) == kCTFontManagerScopeNone);
        CHECK(facesOfFile(name) == 0);
        // Nor does it enable the file of its name.
        if (data != NULL) {
            enable(@[(id) data], true);
            CFRelease(data);
        }
        CHECK(scopeOf(font) == kCTFontManagerScopeNone);
        CTFontRef byName = CTFontCreateWithName((CFStringRef) postScriptName, 12, NULL);
        CHECK(byName != NULL);
        if (byName != NULL) {
            CHECK([[(NSString *) CTFontCopyPostScriptName(byName) autorelease] isEqualToString: postScriptName]);
            CFRelease(byName);
        }
        enable(twice, true);
        CHECK(scopeOf(font) == kCTFontManagerScopeProcess);
        CHECK(facesOfFile(name) == faces);

        // The name the file shares with the installed one reaches the registered file.
        CTFontDescriptorRef shared = CTFontDescriptorCreateWithNameAndSize((CFStringRef) postScriptName, 12);
        enable(@[(id) shared], false);
        CHECK(scopeOf(font) == kCTFontManagerScopeNone);
        CHECK(scopeOf(installed) == kCTFontManagerScopeUser);
        enable(@[(id) shared], true);
        CHECK(scopeOf(font) == kCTFontManagerScopeProcess);

        // A copy under a PostScript name no other font has, so that the name can only find this file.
        NSString *unique = [[NSString stringWithFormat: @"Q%d", getpid()]
                stringByPaddingToLength: [postScriptName length] withString: @"Q" startingAtIndex: 0];
        NSURL *renamed = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent:
                [NSString stringWithFormat: @"enable-%d-renamed.%@", getpid(), [[installed path] pathExtension]]]];
        CHECK([files copyItemAtURL: installed toURL: renamed error: NULL]);
        CHECK(renameFont(renamed, postScriptName, unique));
        CHECK(CTFontManagerRegisterFontsForURL((CFURLRef) renamed, kCTFontManagerScopeProcess, NULL));

        // The PostScript name attribute does as well as the name attribute.
        CTFontDescriptorRef psOnly = CTFontDescriptorCreateWithAttributes(
                (CFDictionaryRef) @{(id) kCTFontPostScriptNameAttribute: unique});
        enable(@[(id) psOnly], false);
        CHECK(scopeOf(renamed) == kCTFontManagerScopeNone);
        enable(@[(id) psOnly], true);
        CHECK(scopeOf(renamed) == kCTFontManagerScopeProcess);
        CFRelease(psOnly);

        CTFontDescriptorRef nameOnly = CTFontDescriptorCreateWithNameAndSize(
                (CFStringRef) [unique lowercaseString], 12);
        // Disabling forgets what the name resolved to. The first font is kept, so its address is not reused.
        CGFontRef before = copyGraphicsFontByName(unique);
        CHECK(before != NULL);
        enable(@[(id) nameOnly], false);
        CHECK(scopeOf(renamed) == kCTFontManagerScopeNone);
        CGFontRef after = copyGraphicsFontByName(unique);
        CHECK(after != before);
        CGFontRelease(before);
        CGFontRelease(after);
        // Enabling by the name leaves a disabled file of another name alone.
        enable(descriptors, false);
        enable(@[(id) nameOnly], true);
        CHECK(scopeOf(renamed) == kCTFontManagerScopeProcess);
        CHECK(scopeOf(font) == kCTFontManagerScopeNone);
        enable(descriptors, true);
        CFRelease(nameOnly);

        // Enabling an enabled file changes nothing, so what the name resolved to is kept.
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

        // A file that vanished while disabled is still enabled by its name, also after being disabled once more.
        NSURL *away = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent: @"away"]];
        enable(descriptors, false);
        CHECK([files moveItemAtURL: font toURL: away error: NULL]);
        CHECK(scopeOf(font) == kCTFontManagerScopeNone);
        enable(@[(id) shared], true);
        CHECK(scopeOf(font) == kCTFontManagerScopeSession);
        enable(descriptors, false);
        enable(@[(id) shared], true);
        CHECK(scopeOf(font) == kCTFontManagerScopeSession);
        CHECK([files moveItemAtURL: away toURL: font error: NULL]);
        CFRelease(shared);

        // A descriptor with a URL stands for that file alone, not for others of its name.
        NSURL *sameName = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent:
                [NSString stringWithFormat: @"enable-%d-copy.%@", getpid(), [[installed path] pathExtension]]]];
        CHECK([files copyItemAtURL: font toURL: sameName error: NULL]);
        CHECK(CTFontManagerRegisterFontsForURL((CFURLRef) sameName, kCTFontManagerScopeProcess, NULL));
        enable(descriptorsOf(sameName), false);
        enable(descriptors, false);
        enable(descriptors, true);
        CHECK(scopeOf(sameName) == kCTFontManagerScopeNone);

        // A disabled file does not count as registered: unregistering it fails, and it stays to be enabled.
        enable(descriptors, false);
        __block CFIndex code = 0;
        CTFontManagerUnregisterFontURLs((CFArrayRef) @[font], kCTFontManagerScopeProcess, ^bool(CFArrayRef errors, bool done) {
            if (CFArrayGetCount(errors) == 1)
                code = CFErrorGetCode((CFErrorRef) CFArrayGetValueAtIndex(errors, 0));
            return true;
        });
        CHECK(code == kCTFontManagerErrorNotRegistered);
        enable(descriptors, true);
        CHECK(scopeOf(font) == kCTFontManagerScopeSession);
        CHECK(facesOfFile(name) == faces);

        CHECK([files removeItemAtPath: directory error: NULL]);
    }
    if (failures == 0)
        printf("PASS: coretext-manager-enable-font-descriptors\n");
    return failures != 0;
}
