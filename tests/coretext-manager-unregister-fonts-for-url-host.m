// Checks what CTFontManagerUnregisterFontsForURL returns and reports, with a
// stand-in for Onyx2D's list of registered files. Run
// tests/coretext-manager-unregister-fonts-for-url-host.sh, which extracts the
// function from CoreText/CTFontManager.m.

#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

#define nil ((id) 0)
#define YES ((BOOL) 1)
#define NO ((BOOL) 0)
typedef signed char BOOL;
typedef struct objc_class *Class;
typedef struct objc_object {
    Class isa;
} *id;
extern id class_createInstance(Class cls, size_t extra);

@interface NSString {
    Class isa;
}
+ (Class) class;
@end
@implementation NSString
+ (Class) class {
    return self;
}
@end

@interface NSURL {
  @public
    Class isa;
    BOOL file;
    NSString *path;
}
+ (Class) class;
- (BOOL) isFileURL;
- (NSString *) path;
@end
@implementation NSURL
+ (Class) class {
    return self;
}
- (BOOL) isFileURL {
    return file;
}
- (NSString *) path {
    return path;
}
@end

// Only ever one object.
@interface NSArray {
  @public
    Class isa;
    id object;
}
+ (Class) class;
+ (id) arrayWithObject: (id) object;
@end
@implementation NSArray
+ (Class) class {
    return self;
}
+ (id) arrayWithObject: (id) object {
    NSArray *array = (NSArray *) class_createInstance(self, 0);
    array->object = object;
    return (id) array;
}
@end

@interface NSDictionary {
  @public
    Class isa;
    id object, key;
}
+ (Class) class;
+ (id) dictionaryWithObject: (id) object forKey: (id) key;
@end
@implementation NSDictionary
+ (Class) class {
    return self;
}
+ (id) dictionaryWithObject: (id) object forKey: (id) key {
    NSDictionary *dictionary = (NSDictionary *) class_createInstance(self, 0);
    dictionary->object = object;
    dictionary->key = key;
    return (id) dictionary;
}
@end

@interface NSIndexSet {
  @public
    Class isa;
    unsigned long count;
}
+ (Class) class;
- (unsigned long) count;
@end
@implementation NSIndexSet
+ (Class) class {
    return self;
}
- (unsigned long) count {
    return count;
}
@end

static NSString *registered; // the one registered file, or nil
static int helperCalls;

static NSIndexSet *O2FontUnregisterFontFiles(NSArray *paths) {
    NSIndexSet *notRegistered = (NSIndexSet *) class_createInstance([NSIndexSet class], 0);
    helperCalls++;
    if ((NSString *) paths->object == registered)
        registered = nil;
    else
        notRegistered->count = 1;
    return notRegistered;
}

typedef unsigned CTFontManagerScope;
typedef long CFIndex;
typedef const struct __CFURL *CFURLRef;
typedef const struct __CFDictionary *CFDictionaryRef;
typedef const void *CFStringRef;
typedef struct {
    CFStringRef domain;
    long code;
    NSDictionary *userInfo;
} *CFErrorRef;
#define kCFAllocatorDefault NULL
enum { kCTFontManagerErrorInvalidFontData = 104, kCTFontManagerErrorNotRegistered = 201 };
static const char domain[] = "domain", urlsKey[] = "urls";
static CFStringRef kCTFontManagerErrorDomain = domain;
static CFStringRef kCTFontManagerErrorFontURLsKey = urlsKey;

static CFErrorRef CFErrorCreate(const void *allocator, CFStringRef errorDomain, long code, CFDictionaryRef userInfo) {
    static __typeof__(*(CFErrorRef) 0) errors[32];
    static int used;
    CFErrorRef error = &errors[used++];
    error->domain = errorDomain;
    error->code = code;
    error->userInfo = (NSDictionary *) userInfo;
    return error;
}

static const char removedKey[] = "removed";
static CFStringRef kCTFontManagerAvailableFontURLsRemovedKey = removedKey;
static int posts;
static id postedURL;

// Stands in for the posting of kCTFontManagerRegisteredFontsChangedNotification.
static void postFontsChanged(CFStringRef key, NSArray *urls) {
    if (key == kCTFontManagerAvailableFontURLsRemovedKey)
        posts++;
    postedURL = urls->object;
}

#include "function.inc"

static int failures;
#define CHECK(c)                                        \
    do {                                                \
        if (!(c)) {                                     \
            printf("FAIL line %d: %s\n", __LINE__, #c); \
            failures++;                                 \
        }                                               \
    } while (0)

static NSURL *makeURL(BOOL file, BOOL hasPath) {
    NSURL *url = (NSURL *) class_createInstance([NSURL class], 0);
    url->file = file;
    if (hasPath)
        url->path = (NSString *) class_createInstance([NSString class], 0);
    return url;
}

static BOOL unregister(NSURL *url, CTFontManagerScope scope, CFErrorRef *error) {
    return CTFontManagerUnregisterFontsForURL((CFURLRef) url, scope, error);
}

// The code in the CoreText domain, naming the URL.
static BOOL isError(CFErrorRef error, NSURL *url, long code) {
    if (error == NULL || error->domain != kCTFontManagerErrorDomain || error->code != code)
        return NO;
    if (url == nil)
        return error->userInfo == nil;
    NSDictionary *info = error->userInfo;
    return info != nil && (const void *) info->key == (const void *) urlsKey &&
           ((NSArray *) info->object)->object == (id) url;
}

int main(void) {
    NSURL *font = makeURL(YES, YES);
    CFErrorRef stale = CFErrorCreate(NULL, NULL, 0, NULL);
    CFErrorRef error;

    error = NULL;
    CHECK(!unregister(font, 1, &error));
    CHECK(isError(error, font, 201));
    CHECK(posts == 0);

    registered = font->path;
    error = stale;
    CHECK(unregister(font, 1, &error));
    CHECK(error == NULL);
    CHECK(posts == 1 && postedURL == (id) font);
    CHECK(registered == nil);

    // A second unregistration of the same file.
    error = NULL;
    CHECK(!unregister(font, 1, &error));
    CHECK(isError(error, font, 201));

    // No error pointer, on success and on failure.
    registered = font->path;
    CHECK(unregister(font, 1, NULL));
    CHECK(!unregister(font, 1, NULL));

    // Every scope behaves as the process one.
    for (CTFontManagerScope scope = 0; scope <= 3; scope++) {
        registered = font->path;
        CHECK(unregister(font, scope, NULL));
    }

    // What names no file does not reach the list of files.
    NSURL *others[] = {makeURL(NO, YES), makeURL(YES, NO), nil};
    int calls = helperCalls;
    for (int i = 0; i < 3; i++) {
        error = NULL;
        CHECK(!unregister(others[i], 1, &error));
        CHECK(isError(error, others[i], i == 0 ? 104 : 201));
        CHECK(!unregister(others[i], 1, NULL));
    }
    CHECK(helperCalls == calls);
    // One notification for each successful unregistration above, none for a failed one.
    CHECK(posts == 6);

    if (failures != 0)
        return 1;
    printf("PASS: coretext-manager-unregister-fonts-for-url-host\n");
    return 0;
}
