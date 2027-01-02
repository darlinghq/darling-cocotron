#import <CoreText/CTFontManager.h>
#import "KTFontDescriptor.h"
#import "KTFontSuitcase.h"
#import <Foundation/Foundation.h>
#import "CTFontSPI.h"
#import <Onyx2D/O2Font_freetype.h>
#import <Onyx2D/O2ScopedPool.h>
#include <errno.h>
#include <pthread.h>

// The value on macOS 26.7.3.
const CFStringRef kCTFontManagerBundleIdentifier = CFSTR("com.apple.CoreText");
const CFStringRef kCTFontManagerErrorDomain = CFSTR("com.apple.CoreText.CTFontManagerErrorDomain");
const CFStringRef kCTFontManagerErrorFontURLsKey = CFSTR("CTFontManagerErrorFontURLs");
const CFStringRef kCTFontManagerRegisteredFontsChangedNotification = CFSTR("CTFontManagerFontChangedNotification");
extern const CFStringRef kCTFontManagerAvailableFontURLsAddedKey;
extern const CFStringRef kCTFontManagerAvailableFontURLsRemovedKey;

// Queued, so that it arrives on the main thread only after the call has returned, as on macOS 15.8.3.
static void postFontsChanged(CFStringRef key, NSArray *urls)
{
    if ([urls count] == 0)
        return;
    NSNotification *notification = [NSNotification
            notificationWithName: (NSString *) kCTFontManagerRegisteredFontsChangedNotification
                          object: nil
                        userInfo: [NSDictionary dictionaryWithObject: urls forKey: (NSString *) key]];
    [[NSNotificationCenter defaultCenter] performSelectorOnMainThread: @selector(postNotification:)
                                                           withObject: notification
                                                        waitUntilDone: NO];
}

// The registration lasts for the process. A font that was not made from font data (CGFontCreateWithDataProvider)
// has no data to register: kCTFontManagerErrorInvalidFontData. UNVERIFIED against macOS: the code for that case.
bool CTFontManagerRegisterGraphicsFont(CGFontRef font, CFErrorRef* error)
{
    O2FontRegistrationResult result = O2FontRegisterGraphicsFont((O2FontRef) font);
    if (result == O2FontRegistrationSucceeded) {
        if (error != NULL)
            *error = NULL;
        return true;
    }
    if (error != NULL) {
        CFIndex code = result == O2FontRegistrationAlreadyRegistered ? kCTFontManagerErrorAlreadyRegistered
                                                                     : kCTFontManagerErrorInvalidFontData;
        *error = CFErrorCreate(kCFAllocatorDefault, kCTFontManagerErrorDomain, code, NULL);
    }
    return false;
}

bool CTFontManagerUnregisterGraphicsFont(CGFontRef font, CFErrorRef *error)
{
    if (O2FontUnregisterGraphicsFont((O2FontRef) font) == O2FontRegistrationSucceeded) {
        if (error != NULL)
            *error = NULL;
        return true;
    }
    if (error != NULL)
        *error = CFErrorCreate(kCFAllocatorDefault, kCTFontManagerErrorDomain, kCTFontManagerErrorNotRegistered, NULL);
    return false;
}

// The distinct values the installed faces have for a key of O2FontCopyInstalledFaces().
static NSMutableSet *installedFaceValues(NSString *key)
{
    NSArray *faces = O2FontCopyInstalledFaces(nil, nil, nil, nil);
    NSMutableSet *values = [NSMutableSet set];
    for (NSDictionary *face in faces) {
        NSString *value = [face objectForKey: key];
        if (value != nil)
            [values addObject: value];
    }
    [faces release];
    return values;
}

CFArrayRef CTFontManagerCopyAvailableFontFamilyNames(void)
{
    O2_SCOPED_POOL;
    NSArray *sorted = [[installedFaceValues(@"family") allObjects]
            sortedArrayUsingSelector: @selector(localizedStandardCompare:)];
    return (CFArrayRef) [sorted copy];
}

static NSInteger compareCharacters(id a, id b, void *context)
{
    return [a compare: b options: NSLiteralSearch];
}

// As on macOS 26.7.3: each name once, in the order of its characters (capitals before small letters), without the names
// that start with a period. Measured there with its own names and three of ours, all ASCII. Fonts registered from data
// (CTFontManagerRegisterGraphicsFont) are not listed.
CFArrayRef CTFontManagerCopyAvailablePostScriptNames(void)
{
    O2_SCOPED_POOL;
    NSMutableSet *names = installedFaceValues(@"postScriptName");
    for (NSString *name in [names allObjects]) {
        if ([name hasPrefix: @"."])
            [names removeObject: name];
    }
    return (CFArrayRef) [[[names allObjects] sortedArrayUsingFunction: compareCharacters context: NULL] copy];
}

// One file URL per installed face, the face named by a "#postscript-name=" fragment (the form macOS 10.14.4 returns,
// observed through this function). Fonts registered from data (CTFontManagerRegisterGraphicsFont) have no file and are
// not listed.
CFArrayRef CTFontManagerCopyAvailableFontURLs(void)
{
    O2_SCOPED_POOL;
    NSArray *faces = O2FontCopyInstalledFaces(nil, nil, nil, nil);
    NSMutableArray *urls = [[NSMutableArray alloc] init];
    NSMutableSet *seen = [NSMutableSet set];
    // PostScript names are printable ASCII; everything but the URI unreserved characters is escaped.
    NSCharacterSet *unreserved = [NSCharacterSet characterSetWithCharactersInString:
            @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    for (NSDictionary *face in faces) {
        NSString *path = [face objectForKey: @"path"];
        NSString *name = [face objectForKey: @"postScriptName"];
        if (path == nil)
            continue;
        NSString *string = [[NSURL fileURLWithPath: path] absoluteString];
        if (name != nil) {
            string = [string stringByAppendingFormat: @"#postscript-name=%@",
                    [name stringByAddingPercentEncodingWithAllowedCharacters: unreserved]];
        }
        NSURL *url = [NSURL URLWithString: string];
        if (url != nil && ![seen containsObject: url]) {
            [seen addObject: url];
            [urls addObject: url];
        }
    }
    [faces release];
    return (CFArrayRef) urls;
}

// The registration lasts for the process whatever the scope asked for; CTFontManagerGetScopeForURL reports the scope.
static bool registerFontsForURL(CFURLRef fontURL, CTFontManagerScope scope, CFErrorRef *error)
{
    NSURL *url = (NSURL *) fontURL;
    O2FontRegistrationResult result = O2FontRegistrationNotFound;

    // Scope none is refused with paramErr, as on macOS 26.7.3 and 15.8.3.
    if (scope == kCTFontManagerScopeNone) {
        if (error != NULL)
            *error = CFErrorCreate(kCFAllocatorDefault, (CFStringRef) NSOSStatusErrorDomain, -50, NULL);
        return false;
    }

    if (url != nil && [url isFileURL])
        result = O2FontRegisterFontFile([url path], scope);
    if (result == O2FontRegistrationSucceeded) {
        if (error != NULL)
            *error = NULL;
        return true;
    }
    if (error != NULL) {
        CFIndex code = kCTFontManagerErrorFileNotFound;
        if (result == O2FontRegistrationUnrecognized)
            code = kCTFontManagerErrorUnrecognizedFormat;
        else if (result == O2FontRegistrationAlreadyRegistered)
            code = kCTFontManagerErrorAlreadyRegistered;
        NSDictionary *userInfo = url == nil ? nil
            : [NSDictionary dictionaryWithObject: [NSArray arrayWithObject: url]
                                          forKey: (NSString *) kCTFontManagerErrorFontURLsKey];
        *error = CFErrorCreate(kCFAllocatorDefault, kCTFontManagerErrorDomain, code,
                               (CFDictionaryRef) userInfo);
    }
    return false;
}

bool CTFontManagerRegisterFontsForURL(CFURLRef fontURL, CTFontManagerScope scope, CFErrorRef * error)
{
    O2_SCOPED_POOL;
    if (!registerFontsForURL(fontURL, scope, error))
        return false;
    postFontsChanged(kCTFontManagerAvailableFontURLsAddedKey, [NSArray arrayWithObject: (NSURL *) fontURL]);
    return true;
}

bool CTFontManagerRegisterFontsForURLs(CFArrayRef fontURLs, CTFontManagerScope scope, CFArrayRef * errors)
{
    O2_SCOPED_POOL;
    CFIndex count = fontURLs != NULL ? CFArrayGetCount(fontURLs) : 0;
    NSMutableArray *errList = [NSMutableArray array];
    NSMutableArray *added = [NSMutableArray array];
    bool failed = false;
    for (CFIndex i = 0; i < count; i++) {
        CFURLRef url = (CFURLRef) CFArrayGetValueAtIndex(fontURLs, i);
        CFErrorRef err = NULL;
        if (registerFontsForURL(url, scope, errors != NULL ? &err : NULL)) {
            if (url != NULL)
                [added addObject: (NSURL *) url];
        } else {
            failed = true;
            if (err != NULL) {
                [errList addObject: (NSError *) err];
                CFRelease(err);
            }
        }
    }
    if ([added count] > 0)
        postFontsChanged(kCTFontManagerAvailableFontURLsAddedKey, added);
    if (errors != NULL)
        *errors = [errList count] > 0 ? (CFArrayRef) [errList copy] : NULL;
    return !failed;
}

bool CTFontManagerUnregisterFontsForURLs(CFArrayRef fontURLs, CTFontManagerScope scope, CFArrayRef * errors)
{
    O2_SCOPED_POOL;
    CFIndex count = fontURLs != NULL ? CFArrayGetCount(fontURLs) : 0;
    NSMutableArray *errList = [NSMutableArray array];
    bool failed = false;
    for (CFIndex i = 0; i < count; i++) {
        CFURLRef url = (CFURLRef) CFArrayGetValueAtIndex(fontURLs, i);
        CFErrorRef err = NULL;
        if (!CTFontManagerUnregisterFontsForURL(url, scope, errors != NULL ? &err : NULL)) {
            failed = true;
            if (err != NULL) {
                [errList addObject: (NSError *) err];
                CFRelease(err);
            }
        }
    }
    if (errors != NULL)
        *errors = [errList count] > 0 ? (CFArrayRef) [errList copy] : NULL;
    return !failed;
}

// The codes are those of macOS 26.7.3, except that macOS also answers NotRegistered for a scope other than that of the
// registration (ignored here, as CTFontManagerRegisterFontsForURL does) and for a registered file that was deleted,
// and another code for a NULL URL.
bool CTFontManagerUnregisterFontsForURL(CFURLRef fontURL, CTFontManagerScope scope, CFErrorRef * error)
{
    O2_SCOPED_POOL;
    NSURL *url = (NSURL *) fontURL;
    NSString *path = [url isFileURL] ? [url path] : nil;

    if (path != nil && [O2FontUnregisterFontFiles([NSArray arrayWithObject: path]) count] == 0) {
        if (error != NULL)
            *error = NULL;
        postFontsChanged(kCTFontManagerAvailableFontURLsRemovedKey, [NSArray arrayWithObject: url]);
        return true;
    }
    if (error != NULL) {
        NSDictionary *userInfo = url == nil ? nil
            : [NSDictionary dictionaryWithObject: [NSArray arrayWithObject: url]
                                          forKey: (NSString *) kCTFontManagerErrorFontURLsKey];
        CFIndex code = url != nil && ![url isFileURL] ? kCTFontManagerErrorInvalidFontData : kCTFontManagerErrorNotRegistered;
        *error = CFErrorCreate(kCFAllocatorDefault, kCTFontManagerErrorDomain, code,
                               (CFDictionaryRef) userInfo);
    }
    return false;
}

#ifdef __BLOCKS__ // takes a Block: not in the ppc slice, as no PPC Mac had Blocks
// The handler is called once, before the function returns, with every error and done set, as on
// macOS 26.7.3 (tests/coretext-manager-register-font-urls.m). Without a URL to register, its one
// error is EINVAL, as there. The fonts are enabled whatever enabled says: the setting is for
// persistent registrations, and registrations last for the process here.
void CTFontManagerRegisterFontURLs(CFArrayRef fontURLs, CTFontManagerScope scope, bool enabled,
                                   bool (^registrationHandler)(CFArrayRef errors, bool done))
{
    NSMutableArray *errors = [NSMutableArray array];
    NSMutableArray *added = [NSMutableArray array];
    CFIndex count = fontURLs != NULL ? CFArrayGetCount(fontURLs) : 0;
    if (count == 0)
        [errors addObject: [NSError errorWithDomain: NSPOSIXErrorDomain code: EINVAL userInfo: nil]];
    for (CFIndex i = 0; i < count; i++) {
        CFErrorRef error = NULL;
        CFURLRef url = (CFURLRef) CFArrayGetValueAtIndex(fontURLs, i);
        if (registerFontsForURL(url, scope, &error)) {
            [added addObject: (id) url];
        } else if (error != NULL) {
            [errors addObject: (id) error];
            CFRelease(error);
        }
    }
    if (registrationHandler != NULL)
        registrationHandler((CFArrayRef) errors, true);
    // After the handler, which may run the run loop.
    postFontsChanged(kCTFontManagerAvailableFontURLsAddedKey, added);
}

// The handler is called once, before the function returns, with one error for each URL that was not registered and
// done set. The scope is ignored, as registrations are for the process whatever it was.
// GUESS (MC02 pending): a NULL or empty array gives no errors, a URL that is not a file URL is not registered, and the
// handler is called only once.
void CTFontManagerUnregisterFontURLs(CFArrayRef fontURLs, CTFontManagerScope scope,
                                     bool (^registrationHandler)(CFArrayRef errors, bool done))
{
    NSMutableArray *paths = [NSMutableArray array];
    for (NSURL *url in (NSArray *) fontURLs) {
        if ([url isFileURL] && [url path] != nil)
            [paths addObject: [url path]];
    }
    NSIndexSet *notRegistered = O2FontUnregisterFontFiles(paths);

    NSMutableArray *errors = [NSMutableArray array];
    NSMutableArray *removed = [NSMutableArray array];
    NSUInteger pathIndex = 0;
    for (NSURL *url in (NSArray *) fontURLs) {
        if ([url isFileURL] && [url path] != nil && ![notRegistered containsIndex: pathIndex++]) {
            [removed addObject: url];
            continue;
        }
        NSDictionary *userInfo = [NSDictionary dictionaryWithObject: [NSArray arrayWithObject: url]
                                                             forKey: (NSString *) kCTFontManagerErrorFontURLsKey];
        [errors addObject: [NSError errorWithDomain: (NSString *) kCTFontManagerErrorDomain
                                               code: kCTFontManagerErrorNotRegistered
                                           userInfo: userInfo]];
    }
    if (registrationHandler != NULL)
        registrationHandler((CFArrayRef) errors, true);
    postFontsChanged(kCTFontManagerAvailableFontURLsRemovedKey, removed);
}
#endif

#ifdef __BLOCKS__ // takes a Block: not in the ppc slice, as no PPC Mac had Blocks
// Registers the fonts that the descriptors name, as CTFontManagerRegisterFontURLs does for files: a descriptor
// that carries font data (CTFontManagerCreateFontDescriptorsFromData) registers that face, one that has only a
// file URL registers the file. The handler is called once, before the function returns, with the errors, one for
// each descriptor that could not be registered, and done set.
void CTFontManagerRegisterFontDescriptors(CFArrayRef fontDescriptors, CTFontManagerScope scope, bool enabled,
                                          bool (^registrationHandler)(CFArrayRef errors, bool done))
{
    NSMutableArray *errors = [NSMutableArray array];
    NSMutableArray *added = [NSMutableArray array];
    CFIndex count = fontDescriptors != NULL ? CFArrayGetCount(fontDescriptors) : 0;
    for (CFIndex i = 0; i < count; i++) {
        CTFontDescriptorRef descriptor = (CTFontDescriptorRef) CFArrayGetValueAtIndex(fontDescriptors, i);
        CFErrorRef error = NULL;
        bool registered = false;
        CFDataRef data = KTFontDescriptorGetFontData(descriptor);
        if (data != NULL) {
            CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
            CGFontRef font = provider == NULL ? NULL
                : (CGFontRef) O2FontCreateWithDataProviderAndFaceIndex((O2DataProviderRef) provider,
                                                                      KTFontDescriptorGetFaceIndex(descriptor));
            CGDataProviderRelease(provider);
            if (font != NULL) {
                registered = CTFontManagerRegisterGraphicsFont(font, &error);
                // The registry keeps what it needs: it holds the font, which holds the data.
                CGFontRelease(font);
            }
        } else {
            CFTypeRef url = CTFontDescriptorCopyAttribute(descriptor, kCTFontURLAttribute);
            if (url != NULL) {
                if ([(id) url isKindOfClass: [NSURL class]])
                    registered = registerFontsForURL((CFURLRef) url, scope, &error);
                if (registered)
                    [added addObject: (id) url];
                CFRelease(url);
            }
        }
        if (!registered) {
            if (error == NULL)
                error = CFErrorCreate(kCFAllocatorDefault, kCTFontManagerErrorDomain,
                                      kCTFontManagerErrorInvalidFontData, NULL);
            [errors addObject: (id) error];
            CFRelease(error);
        }
    }
    if (registrationHandler != NULL)
        registrationHandler((CFArrayRef) errors, true);
    postFontsChanged(kCTFontManagerAvailableFontURLsAddedKey, added);
}
#endif

// The descriptor of one face of font data: the naming attributes are those of the face, and the
// descriptor keeps the data and the face index, so CTFontCreateWithFontDescriptor makes its font
// from these bytes rather than looking the name up among the installed fonts.
static CTFontDescriptorRef createDescriptorForFace(CFDataRef data, int faceIndex,
                                                   NSString *postScriptName, NSURL *url)
{
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    if (provider == NULL)
        return NULL;
    CGFontRef font = (CGFontRef) O2FontCreateWithDataProviderAndFaceIndex(
            (O2DataProviderRef) provider, faceIndex);
    CGDataProviderRelease(provider);
    if (font == NULL)
        return NULL;

    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    NSString *name = (NSString *) CGFontCopyPostScriptName(font);
    NSString *family = (NSString *) O2FontCopyFamilyName((O2FontRef) font);
    NSString *fullName = (NSString *) O2FontCopyFullName((O2FontRef) font);
    NSString *style = (NSString *) O2FontCopyStyleName((O2FontRef) font);
    if (postScriptName != nil)
        [attributes setObject: postScriptName forKey: (NSString *) kCTFontNameAttribute];
    else if (name != nil)
        [attributes setObject: name forKey: (NSString *) kCTFontNameAttribute];
    if (family != nil)
        [attributes setObject: family forKey: (NSString *) kCTFontFamilyNameAttribute];
    if (fullName != nil)
        [attributes setObject: fullName forKey: (NSString *) kCTFontDisplayNameAttribute];
    if (style != nil)
        [attributes setObject: style forKey: (NSString *) kCTFontStyleNameAttribute];
    if (url != nil)
        [attributes setObject: url forKey: (NSString *) kCTFontURLAttribute];
    [name release];
    [family release];
    [fullName release];
    [style release];
    CGFontRelease(font);
    return KTFontDescriptorCreateWithFontDataAndFaceIndex((CFDictionaryRef) attributes, data,
                                                          faceIndex);
}

// One descriptor per face of the data: every face of a font collection, every 'sfnt' resource of a
// font suitcase (".dfont"), the one face of a plain font file. Returns an empty array for data
// that holds no font.
static CFArrayRef createDescriptorsFromData(CFDataRef data, NSURL *url)
{
    O2_SCOPED_POOL;
    // The caller may own the bytes of the data, or change it later. The descriptors of all faces share this copy.
    data = (CFDataRef) [[(NSData *) data copy] autorelease];
    NSMutableArray *descriptors = [NSMutableArray array];
    NSArray *suitcase = KTFontSuitcaseCopyFaces((NSData *) data);
    long count = suitcase != nil ? (long) [suitcase count]
                                 : O2FontFaceCountOfData(CFDataGetBytePtr(data),
                                                         (size_t) CFDataGetLength(data));
    for (long position = 0; position < count; position++) {
        // A suitcase lists its faces in the order of its family records, which is not the order
        // of the font resources that the face index counts.
        NSDictionary *entry = suitcase != nil ? [suitcase objectAtIndex: (NSUInteger) position] : nil;
        int faceIndex = entry != nil ? [[entry objectForKey: @"faceIndex"] intValue] : (int) position;
        CTFontDescriptorRef descriptor = createDescriptorForFace(
                data, faceIndex, [entry objectForKey: @"postScriptName"], url);
        if (descriptor != NULL) {
            [descriptors addObject: (id) descriptor];
            CFRelease(descriptor);
        }
    }
    [suitcase release];
    return (CFArrayRef) [descriptors copy];
}

CTFontDescriptorRef CTFontManagerCreateFontDescriptorFromData(CFDataRef data)
{
    if (data == NULL)
        return NULL;
    CFArrayRef descriptors = createDescriptorsFromData(data, nil);
    CTFontDescriptorRef first = NULL;
    if (CFArrayGetCount(descriptors) > 0)
        first = (CTFontDescriptorRef) CFRetain(CFArrayGetValueAtIndex(descriptors, 0));
    CFRelease(descriptors);
    return first;
}

CFArrayRef CTFontManagerCreateFontDescriptorsFromData(CFDataRef data)
{
    if (data == NULL)
        return CFArrayCreate(NULL, NULL, 0, &kCFTypeArrayCallBacks);
    return createDescriptorsFromData(data, nil);
}

CFArrayRef CTFontManagerCreateFontDescriptorsFromURL(CFURLRef fileURL)
{
    O2_SCOPED_POOL;
    if (fileURL == NULL)
        return NULL;
    NSData *data = [NSData dataWithContentsOfURL: (NSURL *) fileURL];
    if (data == nil)
        return NULL;
    // The descriptors report the file they came from.
    CFArrayRef descriptors = createDescriptorsFromData((CFDataRef) data, (NSURL *) fileURL);
    if (CFArrayGetCount(descriptors) == 0) {
        CFRelease(descriptors);
        return NULL;
    }
    return descriptors;
}

// The file name extensions of the font files CTFontManagerIsSupportedFont accepts
static NSSet *supportedFontExtensions;

static void createSupportedFontExtensions(void)
{
    supportedFontExtensions = [[NSSet alloc] initWithObjects: @"ttf", @"otf", @"ttc", @"otc", @"dfont", @"pfb", @"pfa",
                                                              @"suit", nil];
}

// CTFontManagerIsSupportedFont decides from the file name and the file's size, without looking at the font data: a
// regular file on the local file system whose name ends (in any letter case) in one of the extensions above, and which
// holds at least four bytes. A file URL for a missing file, a directory, an empty file or a name with another extension
// (including woff, woff2, fon, bdf, pcf) is not supported; neither is a URL that is not a file URL.
// QUIRK: the four-byte minimum is not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2): .ttf files
// of 0 to 3 bytes are refused and of 4 to 16 bytes accepted.
// Test: tests/coretext-manager-supported-font.c (test_quirk_four_byte_minimum)
bool CTFontManagerIsSupportedFont(CFURLRef fontURL)
{
    if (fontURL == NULL || ![(NSURL *) fontURL isFileURL])
        return false;
    NSString *path = [(NSURL *) fontURL path];
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, createSupportedFontExtensions);
    if (![supportedFontExtensions containsObject: [[path pathExtension] lowercaseString]])
        return false;
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath: path error: NULL];
    if (![[attributes fileType] isEqualToString: NSFileTypeRegular])
        return false;
    return [attributes fileSize] >= 4;
}

CTFontManagerScope CTFontManagerGetScopeForURL(CFURLRef fontURL)
{
    NSURL *url = (NSURL *) fontURL;
    if (![url isFileURL])
        return kCTFontManagerScopeNone;
    return O2FontScopeOfFontFile([url path]);
}

// Only files registered for the process change: disabling an installed font does nothing visible on macOS 26.7.3.
void CTFontManagerEnableFontDescriptors(CFArrayRef descriptors, bool enable)
{
    O2_SCOPED_POOL;
    NSMutableArray *paths = [NSMutableArray array];
    for (id descriptor in (NSArray *) descriptors) {
        NSDictionary *attributes = (NSDictionary *) CTFontDescriptorCopyAttributes((CTFontDescriptorRef) descriptor);
        id url = [attributes objectForKey: (NSString *) kCTFontURLAttribute];
        id name = [attributes objectForKey: (NSString *) kCTFontNameAttribute];
        if (![name isKindOfClass: [NSString class]])
            name = [attributes objectForKey: (NSString *) kCTFontPostScriptNameAttribute];
        // Without a URL or font data, a descriptor stands for every file of its PostScript name.
        if (url == nil && [name isKindOfClass: [NSString class]]
                && KTFontDescriptorGetFontData((CTFontDescriptorRef) descriptor) == NULL) {
            if (enable) {
                // A disabled file is not among the installed faces.
                NSArray *disabled = O2FontCopyDisabledFontFilesNamed(name);
                [paths addObjectsFromArray: disabled];
                [disabled release];
            } else {
                NSArray *faces = O2FontCopyInstalledFaces(nil, name, nil, nil);
                for (NSDictionary *face in faces) {
                    NSString *path = [face objectForKey: @"path"];
                    if (path != nil)
                        [paths addObject: path];
                }
                [faces release];
            }
        }
        if ([url isKindOfClass: [NSURL class]] && [url isFileURL] && [url path] != nil)
            [paths addObject: [url path]];
        [attributes release];
    }
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *path in O2FontSetFontFilesEnabled(paths, enable))
        [urls addObject: [NSURL fileURLWithPath: path]];
    postFontsChanged(enable ? kCTFontManagerAvailableFontURLsAddedKey : kCTFontManagerAvailableFontURLsRemovedKey,
                     urls);
}

// GUESS (rung 6): no public header or documentation gives the signature of CTFontManagerEnableSystemVisibleFonts, and the name
// is all that is known (Notes imports it and calls it while launching). Cocotron CoreText has no set of installed fonts that
// are hidden from a process, so every font is already visible and the request has nothing to do. It returns 0 (false, or NULL
// if the real result is a pointer or error object): a caller that releases or dereferences a result stops at NULL, not at 1,
// and Notes launches past this call with either value (tried both), so nothing needs "true".
bool CTFontManagerEnableSystemVisibleFonts(void)
{
    return false;
}

// Not documented (SPI). Darling has no fonts to download, so no request (an array of descriptor attributes) has any.
// Evidence: black-box observation on macOS 26.7.3 (tier 2): NULL for an installed font and for no requests. For a font that
// macOS can download the answer was not seen: the call waits for the network.
// Test: tests/coretext-font-book-names.m
CFArrayRef CTFontDescriptorCopyDownloadableFontAttributesForRequests(CFArrayRef requests)
{
    return NULL;
}

// Evidence: black-box observation on macOS 26.7.3 (tier 2) with 28 names, in English: the order of a dictionary, with
// numbers by value and without regard to case. GUESS: other languages use their own order. Test: tests/coretext-font-compare.m
CFComparisonResult CTFontManagerCompareFontFamilyNames(const void *family1, const void *family2, void *context)
{
    return CFStringCompare(family1, family2, kCFCompareCaseInsensitive | kCFCompareNumerically | kCFCompareLocalized);
}

typedef struct {
    NSString *family, *style;
    double width, weight, slant;
} FaceOrder;

// A descriptor that only names a font can lack family, style and traits here, unlike on macOS; those of the font fill in.
static FaceOrder orderOfFace(CTFontDescriptorRef descriptor)
{
    NSString *family = [(NSString *) CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) autorelease];
    NSString *style = [(NSString *) CTFontDescriptorCopyAttribute(descriptor, kCTFontStyleNameAttribute) autorelease];
    NSDictionary *traits = [(NSDictionary *) CTFontDescriptorCopyAttribute(descriptor, kCTFontTraitsAttribute) autorelease];
    if (descriptor != NULL && (family == nil || style == nil || traits == nil)) {
        CTFontRef font = CTFontCreateWithFontDescriptor(descriptor, 0, NULL);
        if (font != NULL) {
            if (family == nil)
                family = [(NSString *) CTFontCopyFamilyName(font) autorelease];
            if (style == nil)
                style = [(NSString *) CTFontCopyName(font, kCTFontStyleNameKey) autorelease];
            if (traits == nil)
                traits = [(NSDictionary *) CTFontCopyTraits(font) autorelease];
            CFRelease(font);
        }
    }
    return (FaceOrder){family, style, [[traits objectForKey: (NSString *) kCTFontWidthTrait] doubleValue],
                       [[traits objectForKey: (NSString *) kCTFontWeightTrait] doubleValue],
                       [[traits objectForKey: (NSString *) kCTFontSlantTrait] doubleValue]};
}

// A missing name is before all others.
static CFComparisonResult compareNames(NSString *name1, NSString *name2)
{
    if (name1 == nil || name2 == nil)
        return (name1 != nil) - (name2 != nil);
    return CTFontManagerCompareFontFamilyNames(name1, name2, NULL);
}

// Not documented (SPI). Evidence: black-box observation on macOS 26.7.3 (tier 2) with the pairs that 528 faces form within
// their families: by family name, then faces of normal width before others, light before bold, upright before slanted, and
// by style name, "Regular" first. macOS puts an expanded face before a condensed one and also the other way round; here the
// expanded one is first. A descriptor of a font that does not exist is equal to any other on macOS. GUESS: descriptors
// without a family come first, then those without a style. Test: tests/coretext-font-compare.m
CFComparisonResult CTFontManagerCompareFontDescriptors2(CTFontDescriptorRef descriptor1, CTFontDescriptorRef descriptor2, void *context)
{
    O2_SCOPED_POOL;
    FaceOrder face1 = orderOfFace(descriptor1), face2 = orderOfFace(descriptor2);
    CFComparisonResult families = compareNames(face1.family, face2.family);
    if (families != kCFCompareEqualTo)
        return families;
    double difference = (face1.width != 0) - (face2.width != 0);
    if (difference == 0)
        difference = face2.width - face1.width;
    if (difference == 0)
        difference = face1.weight - face2.weight;
    if (difference == 0)
        difference = face1.slant - face2.slant;
    if (difference == 0 && face1.style != nil && face2.style != nil)
        difference = [face2.style isEqual: @"Regular"] - [face1.style isEqual: @"Regular"];
    if (difference == 0)
        return compareNames(face1.style, face2.style);
    return difference < 0 ? kCFCompareLessThan : kCFCompareGreaterThan;
}
