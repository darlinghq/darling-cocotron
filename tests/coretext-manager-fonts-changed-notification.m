// CFLAGS: -framework CoreText -framework Foundation -framework CoreGraphics
/* kCTFontManagerRegisteredFontsChangedNotification, as measured on macOS 15.8.3: the local centre posts it on the main
 * thread after the call has returned, with a nil object and the URLs that changed, once per call that changed
 * something, not for graphics fonts. Unlike there, enabling posts once, and not for an enabled file. */
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString *const Added = @"CTFontManagerAvailableFontURLsAdded";
static NSString *const Removed = @"CTFontManagerAvailableFontURLsRemoved";

static NSMutableArray *received;
static int offMain, withObject;

static void spin(void)
{
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

static void expectNone(int line)
{
    NSUInteger during = [received count];
    spin();
    if (during != 0 || [received count] != 0) {
        fprintf(stderr, "FAIL line %d: %d during the call, %d after, expected none\n", line, (int) during,
                (int) [received count]);
        failures++;
    }
    [received removeAllObjects];
}

// One notification with this key and these URLs, in any order if the paths alone are asked for.
static void expectOne(int line, NSString *key, NSArray *urls, BOOL pathsOnly)
{
    NSUInteger during = [received count];
    spin();
    NSDictionary *userInfo = [received count] == 1 ? [received objectAtIndex: 0] : nil;
    NSArray *got = [userInfo objectForKey: key];
    BOOL same = pathsOnly
        ? [got count] == [urls count]
            && [[NSSet setWithArray: [got valueForKey: @"path"]] isEqual: [NSSet setWithArray: [urls valueForKey: @"path"]]]
        : [got isEqual: urls];
    if (during != 0 || [userInfo count] != 1 || !same || offMain != 0 || withObject != 0) {
        fprintf(stderr, "FAIL line %d: %d during the call, %d after, off main %d, with object %d: %s\n", line,
                (int) during, (int) [received count], offMain, withObject, [[received description] UTF8String]);
        failures++;
    }
    [received removeAllObjects];
    offMain = withObject = 0;
}
#define NONE() expectNone(__LINE__)
#define ADDED(...) expectOne(__LINE__, Added, __VA_ARGS__, NO)
#define REMOVED(...) expectOne(__LINE__, Removed, __VA_ARGS__, NO)

// A handler that runs the run loop must not get the notification early.
static bool (^handler(CFIndex expectedErrors, int line))(CFArrayRef, bool)
{
    return [[^bool(CFArrayRef errors, bool done) {
        spin();
        if (CFArrayGetCount(errors) != expectedErrors || [received count] != 0) {
            fprintf(stderr, "FAIL line %d: %d errors, %d notifications in the handler\n", line,
                    (int) CFArrayGetCount(errors), (int) [received count]);
            failures++;
        }
        return true;
    } copy] autorelease];
}
#define HANDLER(errors) handler(errors, __LINE__)

static NSArray *descriptorsFor(NSArray *urls)
{
    NSMutableArray *descriptors = [NSMutableArray array];
    for (NSURL *url in urls) {
        CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(
                (CFDictionaryRef) @{(id) kCTFontURLAttribute: url});
        [descriptors addObject: (id) descriptor];
        CFRelease(descriptor);
    }
    return descriptors;
}

static void *registerOnThread(void *url)
{
    @autoreleasepool {
        CHECK(CTFontManagerRegisterFontsForURL((CFURLRef) url, kCTFontManagerScopeProcess, NULL));
    }
    return NULL;
}

int main(void)
{
    @autoreleasepool {
        NSFileManager *files = [NSFileManager defaultManager];
        CTFontRef helvetica = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        NSURL *installed = nil;
        if (helvetica != NULL) {
            installed = [(NSURL *) CTFontCopyAttribute(helvetica, kCTFontURLAttribute) autorelease];
            CFRelease(helvetica);
        }
        char temporary[PATH_MAX];
        if (![installed isFileURL] || realpath([NSTemporaryDirectory() fileSystemRepresentation], temporary) == NULL) {
            printf("FAIL: coretext-manager-fonts-changed-notification: no Helvetica font file or temporary directory\n");
            return 1;
        }
        NSString *directory = [[NSString stringWithUTF8String: temporary] stringByAppendingPathComponent:
                [NSString stringWithFormat: @"notify-fonts-%d", getpid()]];
        if (![files createDirectoryAtPath: directory withIntermediateDirectories: NO attributes: nil error: NULL]) {
            printf("FAIL: coretext-manager-fonts-changed-notification: cannot create the directory\n");
            return 1;
        }
        NSMutableArray *fonts = [NSMutableArray array];
        for (int i = 0; i < 2; i++) {
            NSURL *font = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent:
                    [NSString stringWithFormat: @"notify-%d.%@", i, [[installed path] pathExtension]]]];
            CHECK([files copyItemAtURL: installed toURL: font error: NULL]);
            [fonts addObject: font];
        }
        NSURL *first = [fonts objectAtIndex: 0];
        // The caller's URL is reported, not one made from the path.
        NSArray *one = @[[NSURL URLWithString: [[first absoluteString] stringByAppendingString: @"#given"]]];
        NSURL *missing = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent: @"missing.ttf"]];
        NSArray *partly = @[[fonts objectAtIndex: 0], missing, [fonts objectAtIndex: 1]];
        CFURLRef url = (CFURLRef) [one objectAtIndex: 0];
        CTFontManagerScope process = kCTFontManagerScopeProcess;

        received = [NSMutableArray array];
        id observer = [[NSNotificationCenter defaultCenter]
                addObserverForName: (NSString *) kCTFontManagerRegisteredFontsChangedNotification
                            object: nil
                             queue: nil
                        usingBlock: ^(NSNotification *notification) {
            offMain += ![NSThread isMainThread];
            withObject += [notification object] != nil;
            [received addObject: [notification userInfo] ?: @{}];
        }];

        CHECK(CTFontManagerRegisterFontsForURL(url, process, NULL));
        ADDED(one);
        CHECK(!CTFontManagerRegisterFontsForURL(url, process, NULL));
        NONE();
        CTFontManagerEnableFontDescriptors((CFArrayRef) descriptorsFor(one), false);
        expectOne(__LINE__, Removed, one, YES);
        CTFontManagerEnableFontDescriptors((CFArrayRef) descriptorsFor(one), false);
        NONE();
        CTFontManagerEnableFontDescriptors((CFArrayRef) descriptorsFor(one), true);
        expectOne(__LINE__, Added, one, YES);
        CTFontManagerEnableFontDescriptors((CFArrayRef) descriptorsFor(one), true);
        NONE();
        CHECK(CTFontManagerUnregisterFontsForURL(url, process, NULL));
        REMOVED(one);
        CHECK(!CTFontManagerUnregisterFontsForURL(url, process, NULL));
        NONE();

        CTFontManagerRegisterFontURLs((CFArrayRef) fonts, process, true, HANDLER(0));
        ADDED(fonts);
        CTFontManagerRegisterFontURLs((CFArrayRef) fonts, process, true, HANDLER(2));
        NONE();
        CTFontManagerEnableFontDescriptors((CFArrayRef) descriptorsFor(fonts), false);
        expectOne(__LINE__, Removed, fonts, YES);
        CTFontManagerEnableFontDescriptors((CFArrayRef) descriptorsFor(fonts), true);
        expectOne(__LINE__, Added, fonts, YES);
        CTFontManagerUnregisterFontURLs((CFArrayRef) fonts, process, HANDLER(0));
        REMOVED(fonts);
        CTFontManagerUnregisterFontURLs((CFArrayRef) fonts, process, HANDLER(2));
        NONE();
        CTFontManagerRegisterFontURLs((CFArrayRef) partly, process, true, HANDLER(1));
        ADDED(fonts);
        CTFontManagerUnregisterFontURLs((CFArrayRef) partly, process, HANDLER(1));
        REMOVED(fonts);

        CTFontManagerRegisterFontDescriptors((CFArrayRef) descriptorsFor(fonts), process, true, HANDLER(0));
        ADDED(fonts);
        CTFontManagerRegisterFontDescriptors((CFArrayRef) descriptorsFor(fonts), process, true, HANDLER(2));
        NONE();
        CTFontManagerUnregisterFontURLs((CFArrayRef) fonts, process, HANDLER(0));
        REMOVED(fonts);
        CTFontManagerRegisterFontDescriptors((CFArrayRef) descriptorsFor(partly), process, true, HANDLER(1));
        ADDED(fonts);
        CTFontManagerUnregisterFontURLs((CFArrayRef) fonts, process, HANDLER(0));
        REMOVED(fonts);

        NSData *bytes = [NSData dataWithContentsOfURL: installed];
        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) bytes);
        CGFontRef graphicsFont = CGFontCreateWithDataProvider(provider);
        CGDataProviderRelease(provider);
        CHECK(graphicsFont != NULL);
        if (graphicsFont != NULL) {
            CHECK(CTFontManagerRegisterGraphicsFont(graphicsFont, NULL));
            NONE();
            CHECK(CTFontManagerUnregisterGraphicsFont(graphicsFont, NULL));
            NONE();
            CGFontRelease(graphicsFont);
        }
        // Font data and a file in one call: the file alone is reported.
        CTFontDescriptorRef data = CTFontManagerCreateFontDescriptorFromData((CFDataRef) bytes);
        CHECK(data != NULL);
        if (data != NULL) {
            NSArray *mixed = [@[(id) data] arrayByAddingObjectsFromArray: descriptorsFor(one)];
            CTFontManagerRegisterFontDescriptors((CFArrayRef) mixed, process, true, HANDLER(0));
            ADDED(one);
            CHECK(CTFontManagerUnregisterFontsForURL(url, process, NULL));
            REMOVED(one);
            CFRelease(data);
        }

        pthread_t thread;
        CHECK(pthread_create(&thread, NULL, registerOnThread, (void *) url) == 0 && pthread_join(thread, NULL) == 0);
        ADDED(one);
        CHECK(CTFontManagerUnregisterFontsForURL(url, process, NULL));
        REMOVED(one);

        [[NSNotificationCenter defaultCenter] removeObserver: observer];
        CHECK([files removeItemAtPath: directory error: NULL]);
    }
    if (failures == 0)
        printf("PASS: coretext-manager-fonts-changed-notification\n");
    return failures != 0;
}
