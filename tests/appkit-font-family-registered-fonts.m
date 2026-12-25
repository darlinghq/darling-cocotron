// CFLAGS: -framework AppKit -framework CoreText -framework Foundation
// A font registered after the font families were first listed is listed by NSFontManager, and one that is
// unregistered is listed no more. Families handed out before such a change stay valid.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <unistd.h>

// Cocotron's NSFontFamily (AppKit/NSFontFamily.h).
@protocol FontFamily
+ (NSArray *) fontFamilies;
+ (id) fontFamilyWithName: (NSString *) name;
+ (id) installedFontFamilyWithName: (NSString *) name;
+ (id) fontFamilyWithTypefaceName: (NSString *) name;
- (id) initWithName: (NSString *) name;
- (NSString *) name;
@end

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL: %s (line %d)\n", #c, __LINE__); failures++; } } while (0)

// Families the test holds without retaining them.
static id held[2];
static int heldFreed;
static IMP originalDealloc;

static void watchingDealloc(id self, SEL _cmd) {
    if (self == held[0] || self == held[1])
        heldFreed++;
    ((void (*)(id, SEL)) originalDealloc)(self, _cmd);
}

static NSURL *fontToRegister;
static IMP originalInit;

static BOOL registerFont(NSURL *font) {
    return CTFontManagerRegisterFontsForURL((CFURLRef) font, kCTFontManagerScopeProcess, NULL);
}

typedef void (*UnregisterFontURLs)(CFArrayRef, CTFontManagerScope, bool (^)(CFArrayRef errors, bool done));

static BOOL unregisterFont(NSURL *font) {
    UnregisterFontURLs unregister = (UnregisterFontURLs) dlsym(RTLD_DEFAULT, "CTFontManagerUnregisterFontURLs");
    __block BOOL unregistered = NO;
    if (unregister != NULL) {
        unregister((CFArrayRef) [NSArray arrayWithObject: font], kCTFontManagerScopeProcess,
                   ^bool(CFArrayRef errors, bool done) {
                       unregistered = CFArrayGetCount(errors) == 0;
                       return true;
                   });
    }
    return unregistered;
}

// Registers fontToRegister while the list of families is being built.
static id registeringInit(id self, SEL _cmd, NSString *name) {
    if (fontToRegister != nil) {
        NSURL *font = fontToRegister;
        fontToRegister = nil;
        CHECK(registerFont(font));
    }
    return ((id (*)(id, SEL, NSString *)) originalInit)(self, _cmd, name);
}

// A name of the same length that no installed font has.
static NSString *uniqueName(NSString *name, NSString *letter) {
    return [[NSString stringWithFormat: @"%@%d", letter, getpid()]
            stringByPaddingToLength: [name length] withString: letter startingAtIndex: 0];
}

// Replaces a name, at the same length, wherever the font data holds it, as single bytes or as UTF-16BE.
static void rename_(NSMutableData *data, NSString *oldName, NSString *newName) {
    NSStringEncoding encodings[] = {NSASCIIStringEncoding, NSUTF16BigEndianStringEncoding};
    for (int i = 0; i < 2; i++) {
        NSData *old = [oldName dataUsingEncoding: encodings[i]];
        NSRange rest = NSMakeRange(0, [data length]);
        NSRange found;
        while ((found = [data rangeOfData: old options: 0 range: rest]).location != NSNotFound) {
            [data replaceBytesInRange: found withBytes: [[newName dataUsingEncoding: encodings[i]] bytes]];
            rest = NSMakeRange(NSMaxRange(found), [data length] - NSMaxRange(found));
        }
    }
}

// Writes a copy of the font file under a family and PostScript name of its own.
static NSURL *copyFont(NSURL *source, NSString *family, NSString *name, NSString *letter,
                       NSString **newFamily, NSString **newName) {
    NSMutableData *data = [NSMutableData dataWithContentsOfURL: source];
    *newFamily = uniqueName(family, letter);
    rename_(data, family, *newFamily);
    // The PostScript name may hold the family name, and then has changed already.
    *newName = [name stringByReplacingOccurrencesOfString: family withString: *newFamily];
    if ([*newName isEqualToString: name]) {
        *newName = uniqueName(name, letter);
        rename_(data, name, *newName);
    }
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"registered-fonts-%d-%@.%@", getpid(), letter, [source pathExtension]]];
    CHECK([data writeToFile: path atomically: YES]);
    return [NSURL fileURLWithPath: path];
}

static BOOL listsFamily(NSString *family) {
    return [[[NSFontManager sharedFontManager] availableFontFamilies] containsObject: family];
}

static BOOL hasMember(NSString *family, NSString *name) {
    for (NSArray *member in [[NSFontManager sharedFontManager] availableMembersOfFontFamily: family]) {
        if ([[member objectAtIndex: 0] isEqualToString: name])
            return YES;
    }
    return NO;
}

// A standard family that only a stand-in provides keeps its members after +fontFamilyWithName: invented it.
static void checkInventedStandardFamily(Class<FontFamily> families) {
    NSFontManager *manager = [NSFontManager sharedFontManager];
    for (NSString *standard in [NSArray arrayWithObjects: @"Times", @"Helvetica", @"Courier", @"Arial",
                                @"Times New Roman", @"Courier New", @"Lucida Grande", @"Geneva", @"Monaco",
                                @"Menlo", @"Georgia", @"Verdana", nil]) {
        if (!listsFamily(standard) || [families installedFontFamilyWithName: standard] != nil)
            continue;
        NSArray *members = [manager availableMembersOfFontFamily: standard];
        CHECK([members count] > 0);
        CHECK([families fontFamilyWithName: standard] != nil);
        CHECK([[manager availableMembersOfFontFamily: standard] isEqualToArray: members]);
        return;
    }
    printf("SKIP: no standard family with a stand-in\n");
}

static NSString *familyNameFor(Class<FontFamily> families, NSString *fontName) {
    return [(id<FontFamily>) [families fontFamilyWithTypefaceName: fontName] name];
}

int main(void) {
    @autoreleasepool {
        CTFontRef installed = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        NSURL *source = nil;
        NSString *family = nil, *name = nil;
        if (installed != NULL) {
            source = [(NSURL *) CTFontCopyAttribute(installed, kCTFontURLAttribute) autorelease];
            family = [(NSString *) CTFontCopyFamilyName(installed) autorelease];
            name = [(NSString *) CTFontCopyPostScriptName(installed) autorelease];
            CFRelease(installed);
        }
        Class<FontFamily> families = (Class<FontFamily>) NSClassFromString(@"NSFontFamily");
        if (![source isFileURL] || [family length] == 0 || [name length] == 0 || families == Nil) {
            printf("FAIL: appkit-font-family-registered-fonts: no font to copy\n");
            return 1;
        }
        NSString *newFamily, *newName, *lateFamily, *lateName;
        NSURL *font = copyFont(source, family, name, @"Q", &newFamily, &newName);
        NSURL *late = copyFont(source, family, name, @"Z", &lateFamily, &lateName);
        NSFontManager *manager = [NSFontManager sharedFontManager];

        // Everything that is cached is filled before the font is registered.
        NSString *otherFamily = nil;
        @autoreleasepool {
            for (id<FontFamily> listed in [families fontFamilies]) {
                if (![[listed name] isEqualToString: family])
                    otherFamily = [[listed name] retain];
            }
            CHECK(otherFamily != nil);
            CHECK(!listsFamily(newFamily));
            CHECK(![[manager availableFonts] containsObject: newName]);
            CHECK(![familyNameFor(families, newFamily) isEqualToString: newFamily]);
            CHECK(![familyNameFor(families, newName) isEqualToString: newFamily]);
        }

        @autoreleasepool {
            checkInventedStandardFamily(families);
        }

        Method dealloc = class_getInstanceMethod((Class) families, @selector(dealloc));
        originalDealloc = method_setImplementation(dealloc, (IMP) watchingDealloc);

        // Families handed out stay valid after the list they came from is dropped.
        held[0] = [[families fontFamilies] objectAtIndex: 0];
        CHECK(registerFont(font));
        CHECK(listsFamily(newFamily));
        CHECK(heldFreed == 0);
        CHECK(hasMember(newFamily, newName));
        CHECK([[manager availableFonts] containsObject: newName]);
        CHECK([familyNameFor(families, newFamily) isEqualToString: newFamily]);
        CHECK([familyNameFor(families, newName) isEqualToString: newFamily]);

        held[0] = held[1] = nil;
        @autoreleasepool {
            CHECK(unregisterFont(font));
            [families fontFamilies];
        }
        held[0] = [families fontFamilyWithName: family];
        held[1] = [families installedFontFamilyWithName: otherFamily];
        CHECK(held[0] != nil && held[1] != nil);
        @autoreleasepool {
            CHECK(registerFont(font));
            [families fontFamilies];
            CHECK(heldFreed == 0);
            CHECK(unregisterFont(font));
        }
        held[0] = held[1] = nil;
        method_setImplementation(dealloc, originalDealloc);

        CHECK(!listsFamily(newFamily));
        CHECK(!hasMember(newFamily, newName));
        CHECK(![[manager availableFonts] containsObject: newName]);
        CHECK(![familyNameFor(families, newFamily) isEqualToString: newFamily]);
        CHECK(![familyNameFor(families, newName) isEqualToString: newFamily]);

        // A font registered while the list is being built is listed by the next question, and nothing twice.
        Method init = class_getInstanceMethod((Class) families, @selector(initWithName:));
        originalInit = method_setImplementation(init, (IMP) registeringInit);
        CHECK(registerFont(font));
        fontToRegister = late;
        [families fontFamilies];
        CHECK(fontToRegister == nil);
        method_setImplementation(init, originalInit);
        NSArray *all = [manager availableFontFamilies];
        CHECK([all containsObject: lateFamily]);
        CHECK([all count] == [[NSSet setWithArray: all] count]);

        CHECK(unregisterFont(font));
        CHECK(unregisterFont(late));
        [[NSFileManager defaultManager] removeItemAtURL: font error: NULL];
        [[NSFileManager defaultManager] removeItemAtURL: late error: NULL];
    }
    printf(failures ? "FAILED\n" : "PASS: appkit-font-family-registered-fonts\n");
    return failures != 0;
}
