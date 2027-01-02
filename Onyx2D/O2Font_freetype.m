#import <Onyx2D/O2Font_freetype.h>
#import <Onyx2D/O2ScopedPool.h>
#ifdef FREETYPE_PRESENT
#import <Onyx2D/O2Encoding.h>

/* Font smoothing thickens the outlines: macOS renders smoothed text with about
 * 15% more coverage than the plain outline at every size, which scales with the
 * size like the stem width does. The factor is the added stem width per pixel of
 * font size at the default (medium, level 2) setting, fitted to coverage totals
 * measured on macOS 10.14.4; levels 1 and 3 scale it by 1/2 and 3/2. */
#define O2FONT_SMOOTHING_WIDENING 0.0125
#import <string.h>
#include <ctype.h>
#include <limits.h>
#include <sys/stat.h>
#include <stdint.h>
#include <stdlib.h>
#include <pthread.h>
#include <elfcalls.h>
#import FT_TRUETYPE_TABLES_H
#import FT_OUTLINE_H
#import FT_ADVANCES_H
#import FT_SIZES_H
#import FT_MULTIPLE_MASTERS_H
#import FT_SFNT_NAMES_H
#import FT_TRUETYPE_IDS_H
#import FT_MULTIPLE_MASTERS_H
#import FT_SFNT_NAMES_H
#import FT_TRUETYPE_IDS_H
#include <math.h>

static void glyphCacheFree(O2FreeTypeGlyphCache *cache);

// FreeType wants one thread at a time creating or destroying the faces of a library. A leaf lock:
// nothing else is taken while it is held.
static pthread_mutex_t freeTypeFaceLock = PTHREAD_MUTEX_INITIALIZER;

FT_Library O2FontSharedFreeTypeLibrary() {
    static FT_Library library = NULL;

    pthread_mutex_lock(&freeTypeFaceLock);
    if (library == NULL) {
        if (FT_Init_FreeType(&library) != 0) {
            NSLog(@"FT_Init_FreeType failed");
        }
    }
    pthread_mutex_unlock(&freeTypeFaceLock);
    return library;
}

static FT_Error newFace(const char *path, FT_Long index, FT_Face *face) {
    FT_Library library = O2FontSharedFreeTypeLibrary();
    pthread_mutex_lock(&freeTypeFaceLock);
    FT_Error error = FT_New_Face(library, path, index, face);
    pthread_mutex_unlock(&freeTypeFaceLock);
    return error;
}

static FT_Error newMemoryFace(const void *bytes, FT_Long length, FT_Long index, FT_Face *face) {
    FT_Library library = O2FontSharedFreeTypeLibrary();
    pthread_mutex_lock(&freeTypeFaceLock);
    FT_Error error = FT_New_Memory_Face(library, bytes, length, index, face);
    pthread_mutex_unlock(&freeTypeFaceLock);
    return error;
}

static void doneFace(FT_Face face) {
    pthread_mutex_lock(&freeTypeFaceLock);
    FT_Done_Face(face);
    pthread_mutex_unlock(&freeTypeFaceLock);
}

@implementation O2Font_freetype

// The fonts made for the names of installed fonts, and for the faces that cover
// text, are kept and handed to everyone who asks again: they stay the same
// while the installed fonts do. Opening the face again read its file each time,
// and the new font had none of the glyphs rendered before. A font can be shared
// (a CTFont's graphics font is), as it locks its face around each use. Guarded
// by the class lock; dropped when fonts are registered or unregistered.
static NSMutableDictionary *installedFontByName = nil;
// "file:face index" of a face that covers text, to its font
static NSMutableDictionary *installedFontByFace = nil;
// The font O2FontCreateWithCodePointCoverage found for each query, or NSNull
// when none covers it.
static NSMutableDictionary *coveringFontByQuery = nil;

// The most entries each of the three dictionaries above keeps. A program can ask for any number of names and
// texts, and each font kept holds an open face. A dictionary that is full is emptied before the next entry goes
// in: the fonts it held stay valid for whoever retained them, and are made again when asked for.
enum { O2FontKeptEntriesLimit = 256 };

// Counts the changes of the registered fonts, guarded by the class lock. A lookup reads it before it starts and
// keeps its answer only if no change has happened since.
static NSUInteger fontGeneration = 0;

// Keeps object for key in *dictionary, which the caller guards with the class lock.
static void keepFont(NSMutableDictionary **dictionary, id object, id key) {
    if (*dictionary == nil)
        *dictionary = [[NSMutableDictionary alloc] init];
    else if ([*dictionary count] >= O2FontKeptEntriesLimit)
        [*dictionary removeAllObjects];
    [*dictionary setObject: object forKey: key];
}

#ifdef DARLING

// The fonts registered with O2FontRegisterGraphicsFont, the newest last, guarded by the class lock. Each is a
// dictionary of the font and its PostScript and full names, read once at registration: name lookup runs for
// every font a program asks for by name. Only the names of CGFontCreateWithFontName are registered; the lists of
// installed faces and families (O2FontCopyInstalledFaces, CTFontManagerCopyAvailableFontFamilyNames) do not show
// them.
static NSMutableArray *registeredGraphicsFonts = nil;

static BOOL sameName(NSString *a, NSString *b) {
    return a != nil && b != nil && [a caseInsensitiveCompare: b] == NSOrderedSame;
}

// A new font for the data of the newest registered font that has the name, or NULL.
static O2FontRef copyRegisteredGraphicsFont(NSString *name) {
    if (name == nil)
        return NULL;
    O2Font_freetype *registered = nil;
    @synchronized([O2Font_freetype class]) {
        for (NSDictionary *entry in [registeredGraphicsFonts reverseObjectEnumerator]) {
            if (sameName([entry objectForKey: @"postScript"], name) ||
                sameName([entry objectForKey: @"full"], name)) {
                registered = [[entry objectForKey: @"font"] retain];
                break;
            }
        }
    }
    O2FontRef result = [registered copyOpenedFromData];
    [registered release];
    return result;
}

O2FontRegistrationResult O2FontRegisterGraphicsFont(O2FontRef font) {
    if (font == NULL)
        return O2FontRegistrationNotFound;
    if (![(id) font isKindOfClass: [O2Font_freetype class]])
        return O2FontRegistrationUnrecognized;
    O2Font_freetype *candidate = (O2Font_freetype *) font;
    O2FontRef probe = [candidate copyOpenedFromData];
    if (probe == NULL)
        return O2FontRegistrationUnrecognized;
    CFRelease(probe);

    NSString *postScript = (NSString *) O2FontCopyPostScriptName(font);
    NSString *full = (NSString *) O2FontCopyFullName(font);
    O2FontRegistrationResult result = O2FontRegistrationSucceeded;
    @synchronized([O2Font_freetype class]) {
        if (registeredGraphicsFonts == nil)
            registeredGraphicsFonts = [[NSMutableArray alloc] init];
        for (NSDictionary *entry in registeredGraphicsFonts) {
            if ([entry objectForKey: @"font"] == candidate ||
                sameName([entry objectForKey: @"postScript"], postScript)) {
                result = O2FontRegistrationAlreadyRegistered;
                break;
            }
        }
        if (result == O2FontRegistrationSucceeded) {
            NSMutableDictionary *entry = [NSMutableDictionary dictionary];
            [entry setObject: candidate forKey: @"font"];
            if (postScript != nil)
                [entry setObject: postScript forKey: @"postScript"];
            if (full != nil)
                [entry setObject: full forKey: @"full"];
            [registeredGraphicsFonts addObject: entry];
        }
    }
    [postScript release];
    [full release];
    return result;
}

O2FontRegistrationResult O2FontUnregisterGraphicsFont(O2FontRef font) {
    if (font == NULL)
        return O2FontRegistrationNotFound;
    @synchronized([O2Font_freetype class]) {
        for (NSUInteger i = 0; i < [registeredGraphicsFonts count]; i++) {
            if ([[registeredGraphicsFonts objectAtIndex: i] objectForKey: @"font"] == (id) font) {
                [registeredGraphicsFonts removeObjectAtIndex: i];
                return O2FontRegistrationSucceeded;
            }
        }
    }
    return O2FontRegistrationNotFound;
}

O2FontRef O2FontCreateWithFontName_platform(NSString *name) {
    O2_SCOPED_POOL;
    O2FontRef registered = copyRegisteredGraphicsFont(name);
    if (registered != NULL)
        return registered;
    if (name == nil)
        return [[O2Font_freetype alloc] initWithFontName: name];

    O2Font_freetype *font;
    NSUInteger generation;
    @synchronized([O2Font_freetype class]) {
        generation = fontGeneration;
        font = [[installedFontByName objectForKey: name] retain];
    }
    if (font != nil)
        return font;
    font = [[O2Font_freetype alloc] initWithFontName: name];
    if (font == nil)
        return nil;
    @synchronized([O2Font_freetype class]) {
        O2Font_freetype *made = [installedFontByName objectForKey: name];
        if (made != nil) {
            [font release];
            return [made retain];
        }
        if (generation == fontGeneration)
            keepFont(&installedFontByName, font, name);
    }
    return font;
}

O2FontRef O2FontCreateWithDataProvider_platform(O2DataProviderRef provider) {
    return [[O2Font_freetype alloc] initWithDataProvider: provider];
}

O2FontRef O2FontCreateWithDataProviderAndFaceIndex(O2DataProviderRef provider, int faceIndex) {
    return [[O2Font_freetype alloc] initWithDataProvider: provider faceIndex: faceIndex];
}

long O2FontFaceCountOfData(const void *bytes, size_t length) {
    FT_Face face = NULL;
    if (bytes == NULL || length == 0 ||
        newMemoryFace(bytes, length, -1, &face) != 0)
        return 0;
    long count = face->num_faces;
    doneFace(face);
    return count;
}

#endif

#ifdef DARLING
// FreeType and fontconfig are host libraries: they take and report host
// paths, while guest code sees the host file system under the vchroot's exit
// directory and its own root at the prefix. libsystem_kernel resolves guest
// paths to host paths; the reverse mapping follows from where the guest root
// resolves to.
extern int __darling_vchroot_expand(const char *path, char *out)
        __attribute__((weak_import));

static const char hostRootInGuest[] = "/Volumes/SystemRoot";

// __darling_vchroot_expand copies the path and its result through buffers of this size without a length check.
enum { vchrootPathSize = 4096 };

static NSString *hostPathFromGuestPath(NSString *path) {
    char host[vchrootPathSize];

    if (path == nil || __darling_vchroot_expand == NULL)
        return path;
    const char *guest = [path fileSystemRepresentation];
    if (strlen(guest) >= vchrootPathSize)
        return path;
    if (__darling_vchroot_expand(guest, host) != 0)
        return path;
    return [NSString stringWithUTF8String: host];
}

static char prefix[PATH_MAX];
static size_t prefixLength;

static void guestRootPrefixInit(void) {
    if (__darling_vchroot_expand != NULL &&
        __darling_vchroot_expand("/", prefix) == 0) {
        prefixLength = strlen(prefix);
        while (prefixLength > 0 && prefix[prefixLength - 1] == '/')
            prefix[--prefixLength] = '\0';
    }
}

static pthread_once_t guestRootPrefixOnce = PTHREAD_ONCE_INIT;

static NSString *guestPathFromHostPath(const char *path) {
    // the guest root as the host sees it, looked up once (pthread_once: the ppc slice has no libdispatch)
    pthread_once(&guestRootPrefixOnce, guestRootPrefixInit);

    if (prefixLength == 0 || path[0] != '/')
        return [NSString stringWithUTF8String: path];
    if (strncmp(path, prefix, prefixLength) == 0 &&
        (path[prefixLength] == '/' || path[prefixLength] == '\0'))
        return [NSString stringWithUTF8String:
                path[prefixLength] ? path + prefixLength : "/"];
    return [NSString stringWithFormat: @"%s%s", hostRootInGuest, path];
}

// The inverse of guestPathFromHostPath: unlike hostPathFromGuestPath it keeps directory symlinks, as fontconfig does.
static NSString *writtenHostPathFromGuestPath(NSString *path) {
    pthread_once(&guestRootPrefixOnce, guestRootPrefixInit);

    if ([path hasPrefix: [NSString stringWithFormat: @"%s/", hostRootInGuest]])
        return [path substringFromIndex: strlen(hostRootInGuest)];
    return [[NSString stringWithUTF8String: prefix] stringByAppendingString: path];
}
#else
static NSString *hostPathFromGuestPath(NSString *path) {
    return path;
}

static NSString *guestPathFromHostPath(const char *path) {
    return [NSString stringWithUTF8String: path];
}

static NSString *writtenHostPathFromGuestPath(NSString *path) {
    return path;
}
#endif

// Adds a font file, or a directory of them, at a guest path to the application
// fonts of config. Returns NO when the path does not exist or fontconfig takes nothing from it.
static BOOL addFontFile(FcConfig *config, NSString *path) {
    BOOL isDirectory = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath: path
                                              isDirectory: &isDirectory])
        return NO;
    path = hostPathFromGuestPath(path);
    if (isDirectory)
        return FcConfigAppFontAddDir(config, (const FcChar8 *) [path UTF8String]) != FcFalse;
    return FcConfigAppFontAddFile(config, (const FcChar8 *) [path UTF8String]) != FcFalse;
}

static NSString *fontFileKey(NSString *path);

static void addAppFont(FcConfig *config, NSString *name, NSMutableSet *seen) {
    if ([name length] == 0)
        return;
    NSString *path = [[NSBundle mainBundle] pathForResource: name ofType: nil];
    if (path == nil) {
        NSLog(@"Cannot find font %@ in resources", name);
        return;
    }
    NSString *key = fontFileKey(path);
    if (key != nil && [seen containsObject: key])
        return;
    if (key != nil)
        [seen addObject: key];
    addFontFile(config, path);
}

// A string or an array of strings in Info.plist, each a font file path relative to the bundle's resources.
static void addAppFontsListedUnderKey(FcConfig *config, NSString *key, NSMutableSet *seen) {
    id listed = [[NSBundle mainBundle] objectForInfoDictionaryKey: key];
    if ([listed isKindOfClass: [NSString class]]) {
        addAppFont(config, listed, seen);
    } else if ([listed isKindOfClass: [NSArray class]]) {
        for (id path in listed) {
            if ([path isKindOfClass: [NSString class]])
                addAppFont(config, path, seen);
        }
    }
}

#ifdef DARLING
// fontconfig runs on the host: it expands "~" and the XDG cache directory
// from a HOME that names the guest's home directory, which does not exist on
// the host, and the system cache directory is not writable by a user. With no
// writable cache directory it reports an error on every use and rescans the
// fonts each time. Give it a cache directory in the user's Caches folder,
// which lives inside the prefix, as an additional <cachedir> (fonts.conf(5)):
// fontconfig writes to the first one that is writable.
static void addPrefixCacheDirectory(FcConfig *config) {
    NSArray *caches = NSSearchPathForDirectoriesInDomains(
            NSCachesDirectory, NSUserDomainMask, YES);
    if ([caches count] == 0)
        return;

    NSString *guestDirectory =
            [[caches objectAtIndex: 0] stringByAppendingPathComponent: @"fontconfig"];
    NSMutableString *hostDirectory =
            [hostPathFromGuestPath(guestDirectory) mutableCopy];
    // the directory goes into XML text
    [hostDirectory replaceOccurrencesOfString: @"&" withString: @"&amp;"
                                      options: 0
                                        range: NSMakeRange(0, [hostDirectory length])];
    [hostDirectory replaceOccurrencesOfString: @"<" withString: @"&lt;"
                                      options: 0
                                        range: NSMakeRange(0, [hostDirectory length])];
    [hostDirectory replaceOccurrencesOfString: @">" withString: @"&gt;"
                                      options: 0
                                        range: NSMakeRange(0, [hostDirectory length])];

    NSString *xml = [NSString stringWithFormat:
            @"<?xml version=\"1.0\"?><fontconfig><cachedir>%@</cachedir></fontconfig>",
            hostDirectory];
    [hostDirectory release];
    FcConfigParseAndLoadFromMemory(
            config, (const FcChar8 *) [xml UTF8String], FcTrue);
}
#endif

// The font folders of the prefix in the order of their precedence, which is that of macOS: the user's, the computer's and
// the system's own. fontconfig only knows the directories of the host, whose fonts come after all of these.
enum { kFontFolderCount = 3 };
// Their host paths with a slash at the end, as fontconfig reports the files in them; NULL for one that does not exist.
static char *fontFolders[kFontFolderCount];

static NSString *fontFolderPath(int rank) {
    if (rank == 1)
        return @"/Library/Fonts";
    if (rank == 2)
        return @"/System/Library/Fonts";
    NSArray *libraries = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES);
    return [libraries count] == 0 ? nil : [[libraries objectAtIndex: 0] stringByAppendingPathComponent: @"Fonts"];
}

// The caller is the only user of the config or holds the class lock.
static void addFontFolders(FcConfig *config) {
    for (int rank = 0; rank < kFontFolderCount; rank++) {
        free(fontFolders[rank]);
        fontFolders[rank] = NULL;
        // stat() takes a guest path, fontconfig a host path.
        NSString *folder = fontFolderPath(rank);
        struct stat info;
        if (folder == nil || stat([folder fileSystemRepresentation], &info) != 0 || !S_ISDIR(info.st_mode))
            continue;
        const char *hostPath = [hostPathFromGuestPath(folder) UTF8String];
        if (hostPath != NULL && FcConfigAppFontAddDir(config, (const FcChar8 *) hostPath))
            asprintf(&fontFolders[rank], "%s/", hostPath);
        // fontconfig keeps the result with the time of the folder in seconds: after another change within this second it
        // would take the result for current for ever. Leave none of a folder that has only just changed.
        if (hostPath != NULL && time(NULL) - info.st_mtime < 2)
            FcDirCacheUnlink((const FcChar8 *) hostPath, config);
    }
}

// The folder a font file is in, or kFontFolderCount for a font of the host.
static int fontFolderRank(const char *hostFile) {
    int rank = 0;
    while (rank < kFontFolderCount &&
           (fontFolders[rank] == NULL || strncmp(hostFile, fontFolders[rank], strlen(fontFolders[rank])) != 0))
        rank++;
    return rank;
}

static BOOL isRegisteredFontFile(const char *hostFile);

typedef struct {
    const char *name; // the PostScript name, of the pattern
    int rank; // of the folder
} FolderFont;

// Returns false for a font without a name or file, and for one that a program registered: that one stays in the list.
static bool getFolderFont(FcPattern *pattern, FolderFont *font) {
    FcChar8 *file = NULL, *name = NULL;
    if (FcPatternGetString(pattern, FC_FILE, 0, &file) != FcResultMatch ||
        FcPatternGetString(pattern, FC_POSTSCRIPT_NAME, 0, &name) != FcResultMatch || isRegisteredFontFile((const char *) file))
        return false;
    font->name = (const char *) name;
    font->rank = fontFolderRank((const char *) file);
    return true;
}

static int compareFolderFontNames(const void *a, const void *b) {
    return strcmp(((const FolderFont *) a)->name, ((const FolderFont *) b)->name);
}

static int compareFolderFonts(const void *a, const void *b) {
    const int order = compareFolderFontNames(a, b);
    return order != 0 ? order : ((const FolderFont *) a)->rank - ((const FolderFont *) b)->rank;
}

// A font installed in two of the folders, or in one and on the host, is one font: that of the folder that comes first.
// Removes the others, told by their PostScript names, from a list that has the files and these names. The caller holds the
// class lock.
static void removeSupersededFonts(FcFontSet *fonts) {
    // Few fonts are in the folders, and a host can have thousands: only the former are collected.
    FolderFont *inFolders = NULL;
    int count = 0;
    for (int i = 0; fonts != NULL && i < fonts->nfont; i++) {
        FolderFont font;
        if (!getFolderFont(fonts->fonts[i], &font) || font.rank == kFontFolderCount)
            continue;
        if (inFolders == NULL && (inFolders = malloc(fonts->nfont * sizeof(*inFolders))) == NULL)
            return;
        inFolders[count++] = font;
    }
    if (count == 0)
        return;
    qsort(inFolders, count, sizeof(*inFolders), compareFolderFonts);
    // the best of each name
    int names = 1;
    for (int i = 1; i < count; i++)
        if (strcmp(inFolders[i].name, inFolders[names - 1].name) != 0)
            inFolders[names++] = inFolders[i];

    // The names belong to the fonts: what goes is destroyed at the end.
    int kept = 0, removed = 0;
    FcPattern **superseded = malloc(fonts->nfont * sizeof(*superseded));
    for (int i = 0; superseded != NULL && i < fonts->nfont; i++) {
        FolderFont font;
        const FolderFont *best = getFolderFont(fonts->fonts[i], &font)
                                     ? bsearch(&font, inFolders, names, sizeof(*inFolders), compareFolderFontNames) : NULL;
        if (best != NULL && best->rank < font.rank)
            superseded[removed++] = fonts->fonts[i];
        else
            fonts->fonts[kept++] = fonts->fonts[i];
    }
    if (superseded != NULL)
        fonts->nfont = kept;
    for (int i = 0; i < removed; i++)
        FcPatternDestroy(superseded[i]);
    free(superseded);
    free(inFolders);
}

// The fonts the application's Info.plist names.
static void addBundleFonts(FcConfig *config) {
    NSMutableSet *seen = [[NSMutableSet alloc] init];
    addAppFontsListedUnderKey(config, @"ATSApplicationFontsPath", seen);
    addAppFontsListedUnderKey(config, @"UIAppFonts", seen);
    [seen release];
}

static FcConfig *createFontConfig(void) {
    FcConfig *fontConfig;
#ifdef DARLING
    fontConfig = FcInitLoadConfig();
    if (fontConfig != NULL) {
        addPrefixCacheDirectory(fontConfig);
        FcConfigBuildFonts(fontConfig);
        addFontFolders(fontConfig);
    }
#else
    fontConfig = FcInitLoadConfigAndFonts();
#endif

    if (fontConfig != NULL)
        addBundleFonts(fontConfig);

    return fontConfig;
}

static FcConfig *sharedFontConfig = NULL;

static void loadSharedFontConfig(void) {
    sharedFontConfig = createFontConfig();
}

// Fonts are made on any thread, so the configuration is loaded once.
// With pthread_once, as the PowerPC compiler has no blocks.
FcConfig *O2FontSharedFontConfig() {
    static pthread_once_t once = PTHREAD_ONCE_INIT;

    pthread_once(&once, loadSharedFontConfig);
    return sharedFontConfig;
}

// Registration can change the application fonts of the shared config, so it is read only under the class lock.
// The results hold their own references to the patterns and stay usable after the lock is dropped.
FcFontSet *O2FontListFonts(FcPattern *pattern, FcObjectSet *objects) {
    O2_SCOPED_POOL;
    @synchronized([O2Font_freetype class]) {
        FcFontSet *fonts = FcFontList(O2FontSharedFontConfig(), pattern, objects);
        removeSupersededFonts(fonts);
        return fonts;
    }
}

FcFontSet *O2FontSortFonts(FcPattern *pattern, FcBool trim, FcResult *result) {
    @synchronized([O2Font_freetype class]) {
        return FcFontSort(O2FontSharedFontConfig(), pattern, trim, NULL, result);
    }
}

FcPattern *O2FontMatchFont(FcPattern *pattern, FcResult *result) {
    @synchronized([O2Font_freetype class]) {
        return FcFontMatch(O2FontSharedFontConfig(), pattern, result);
    }
}

static NSDictionary *systemFaceForOwnName(NSString *name);
static O2Font_freetype *copyEmojiStandInFace(void);
static void addEmojiFaces(NSMutableArray *result, NSString *family, NSString *postScriptName, NSString *style,
                          NSString *fullName);

// The answer of copyEmojiStandInFace(), NSNull for none; dropped when the registered fonts change.
static id emojiStandIn = nil;
// Answers of O2FontCopyInstalledFamilyForStandardFamily, dropped when the registered fonts change.
static NSMutableDictionary *standardFamilyCache = nil;
// The font file and face index each name passed to -initWithFontName: resolved to, as an array of
// the file name and an NSNumber. Dropped when the registered fonts change.
static NSMutableDictionary *fontFileCache = nil;
// The slant and fixed-pitch flag read from each face's 'post' table.
static NSMutableDictionary *postTraitsCache = nil;
// The installed families that stand in for the fixed-pitch families macOS ships; see fixedPitchStandInFamilies().
static NSSet *fixedPitchStandIns = nil;
// The registered font files: the host path, which every spelling of a path shares, to an array of the guest
// path, an NSNumber of the scope, an NSNumber that says whether the file is disabled and the set of lower case
// PostScript names it had when disabled, as a disabled file is not among the fonts.
static NSMutableDictionary *registeredFontFiles = nil;

static BOOL isRegisteredFontFile(const char *hostFile) {
    return [registeredFontFiles count] > 0 &&
           [registeredFontFiles objectForKey: [NSString stringWithUTF8String: hostFile] ?: @""] != nil;
}

// The caller holds the class lock.
// The answers of O2FontCopyInstalledFaces() by its arguments. Making or describing one font asks for the same face
// several times, and each query goes over all installed fonts.
static NSMutableDictionary *installedFaces = nil;
enum { kInstalledFacesLimit = 256 };

static void invalidateFontCaches(void) {
    [installedFaces release];
    installedFaces = nil;
    fontGeneration++;
    [standardFamilyCache removeAllObjects];
    [fontFileCache removeAllObjects];
    [postTraitsCache removeAllObjects];
    [fixedPitchStandIns release];
    fixedPitchStandIns = nil;
    [installedFontByName removeAllObjects];
    [installedFontByFace removeAllObjects];
    [coveringFontByQuery removeAllObjects];
    [emojiStandIn release];
    emojiStandIn = nil;
}

NSUInteger O2FontRegistryGeneration(void) {
    @synchronized([O2Font_freetype class]) {
        return fontGeneration;
    }
}

// Standardizing is lexical; the host path also follows the symlinks among the directories. Foundation raises for
// very long paths, which then have no key.
static NSString *fontFileKey(NSString *path) {
    @try {
        return hostPathFromGuestPath([path stringByStandardizingPath]);
    } @catch (NSException *exception) {
        return nil;
    }
}

// fontconfig cannot remove one file: clear the application fonts and add the enabled ones again. A file that has
// since vanished is not added. The caller holds the class lock.
static void rebuildAppFonts(void) {
    FcConfig *config = O2FontSharedFontConfig();
    FcConfigAppFontClear(config);
#ifdef DARLING
    addFontFolders(config);
#endif
    addBundleFonts(config);
    for (NSArray *record in [registeredFontFiles objectEnumerator]) {
        if (![[record objectAtIndex: 2] boolValue])
            addFontFile(config, [record objectAtIndex: 0]);
    }
}

// The names of the faces that the application fonts hold of a file, given by the host path addFontFile passed on.
// The caller holds the class lock.
static void addAppFontNames(NSMutableSet *names, NSString *hostPath) {
    FcFontSet *fonts = FcConfigGetFonts(O2FontSharedFontConfig(), FcSetApplication);
    for (int i = 0; fonts != NULL && i < fonts->nfont; i++) {
        FcBool variable = FcFalse;
        FcChar8 *file = NULL, *name = NULL;
        // As in copyInstalledFaces, the variable font itself is no face.
        if (FcPatternGetBool(fonts->fonts[i], FC_VARIABLE, 0, &variable) == FcResultMatch && variable)
            continue;
        if (FcPatternGetString(fonts->fonts[i], FC_FILE, 0, &file) != FcResultMatch ||
            strcmp((const char *) file, [hostPath UTF8String]) != 0 ||
            FcPatternGetString(fonts->fonts[i], FC_POSTSCRIPT_NAME, 0, &name) != FcResultMatch)
            continue;
        NSString *string = [NSString stringWithUTF8String: (const char *) name];
        if (string != nil)
            [names addObject: [string lowercaseString]];
    }
}

O2FontRegistrationResult O2FontRegisterFontFile(NSString *path, int scope) {
    if (path == nil || ![[NSFileManager defaultManager] fileExistsAtPath: path])
        return O2FontRegistrationNotFound;
    path = [path stringByStandardizingPath];
    NSString *key = fontFileKey(path);
    if (key == nil)
        return O2FontRegistrationUnrecognized;
    @synchronized([O2Font_freetype class]) {
        if (registeredFontFiles == nil)
            registeredFontFiles = [[NSMutableDictionary alloc] init];
        NSArray *record = [registeredFontFiles objectForKey: key];
        if (record != nil && ![[record objectAtIndex: 2] boolValue])
            return O2FontRegistrationAlreadyRegistered;
        FcConfig *config = O2FontSharedFontConfig();
        if (config == NULL || !addFontFile(config, path))
            return O2FontRegistrationUnrecognized;
        [registeredFontFiles setObject: [NSMutableArray arrayWithObjects: path, [NSNumber numberWithInt: scope],
                                                        [NSNumber numberWithBool: NO], [NSMutableSet set], nil]
                                forKey: key];
        invalidateFontCaches();
    }
    return O2FontRegistrationSucceeded;
}

// GUESS (MC02 pending): a path given twice is reported as not registered the second time.
NSIndexSet *O2FontUnregisterFontFiles(NSArray *paths) {
    NSMutableIndexSet *notRegistered = [NSMutableIndexSet indexSet];
    // All keys first, before any font is forgotten.
    NSMutableArray *keys = [NSMutableArray arrayWithCapacity: [paths count]];
    for (NSString *path in paths)
        [keys addObject: fontFileKey(path) ?: (id) [NSNull null]]; // no key: never registered
    @synchronized([O2Font_freetype class]) {
        BOOL removed = NO;
        for (NSUInteger i = 0; i < [keys count]; i++) {
            NSString *key = [keys objectAtIndex: i];
            NSArray *record = [registeredFontFiles objectForKey: key];
            if (record == nil || [[record objectAtIndex: 2] boolValue]) {
                [notRegistered addIndex: i];
            } else {
                [registeredFontFiles removeObjectForKey: key];
                removed = YES;
            }
        }
        if (removed) {
            rebuildAppFonts();
            invalidateFontCaches();
        }
    }
    return notRegistered;
}

NSArray *O2FontSetFontFilesEnabled(NSArray *paths, BOOL enabled) {
    NSMutableSet *keys = [NSMutableSet setWithCapacity: [paths count]];
    for (NSString *path in paths) {
        NSString *key = fontFileKey(path);
        if (key != nil)
            [keys addObject: key];
    }
    NSMutableArray *changed = [NSMutableArray array];
    @synchronized([O2Font_freetype class]) {
        for (NSString *key in keys) {
            NSMutableArray *record = [registeredFontFiles objectForKey: key];
            // Only a real change: a file added twice is in the application fonts twice.
            if (record == nil || [[record objectAtIndex: 2] boolValue] != enabled)
                continue;
            [record replaceObjectAtIndex: 2 withObject: [NSNumber numberWithBool: !enabled]];
            if (enabled)
                addFontFile(O2FontSharedFontConfig(), [record objectAtIndex: 0]);
            else // before the rebuild drops the file
                addAppFontNames([record objectAtIndex: 3], key);
            [changed addObject: [record objectAtIndex: 0]];
        }
        if ([changed count] > 0) {
            if (!enabled)
                rebuildAppFonts();
            invalidateFontCaches();
        }
    }
    return changed;
}

NSArray *O2FontCopyDisabledFontFilesNamed(NSString *postScriptName) {
    NSMutableArray *paths = [[NSMutableArray alloc] init];
    NSString *name = [postScriptName lowercaseString];
    @synchronized([O2Font_freetype class]) {
        for (NSArray *record in [registeredFontFiles objectEnumerator]) {
            if ([[record objectAtIndex: 2] boolValue] && [[record objectAtIndex: 3] containsObject: name])
                [paths addObject: [record objectAtIndex: 0]];
        }
    }
    return paths;
}

int O2FontRegistrationScopeOfFontFile(NSString *path) {
    @synchronized([O2Font_freetype class]) {
        // Most processes register no font; the key needs the file system.
        if ([registeredFontFiles count] == 0)
            return 0;
        NSString *key = fontFileKey(path);
        NSArray *record = key == nil ? nil : [registeredFontFiles objectForKey: key];
        return record == nil || [[record objectAtIndex: 2] boolValue] ? 0 : [[record objectAtIndex: 1] intValue];
    }
}

int O2FontScopeOfFontFile(NSString *path) {
    NSString *key = fontFileKey(path);
    if (key == nil)
        return 0;
    int scope = 0;
    @synchronized([O2Font_freetype class]) {
        NSArray *record = [registeredFontFiles objectForKey: key];
        if (record != nil && ![[record objectAtIndex: 2] boolValue])
            return [[record objectAtIndex: 1] intValue];

        // fontconfig may know the file by the path as written or with its symlinks followed. Its sets are walked
        // as FcFontList ignores letter case, also when it drops duplicates, and the file system does not.
        const char *written = [writtenHostPathFromGuestPath(path) UTF8String];
        const char *resolved = [key UTF8String];
        FcConfig *config = O2FontSharedFontConfig();
        const FcSetName sets[] = { FcSetSystem, FcSetApplication };
        for (int i = 0; config != NULL && i < 2 && scope == 0; i++) {
            FcFontSet *fonts = FcConfigGetFonts(config, sets[i]);
            for (int j = 0; fonts != NULL && j < fonts->nfont; j++) {
                FcChar8 *file = NULL;
                if (FcPatternGetString(fonts->fonts[j], FC_FILE, 0, &file) == FcResultMatch &&
                    ((written != NULL && strcmp((const char *) file, written) == 0) ||
                     strcmp((const char *) file, resolved) == 0)) {
                    scope = 2; // kCTFontManagerScopeUser: an installed font
                    break;
                }
            }
        }
    }
    return scope;
}

static BOOL faceStandsInForFixedPitch(FT_Face face);

// Slant (kCTFontSlantTrait, -1 to 1, -angle/180 as observed on macOS) and fixed-pitch flag from a face's
// 'post' table; the italic angle is counter-clockwise from vertical. A face that stands in for a fixed-pitch font of macOS is
// fixed-pitch as that one is. The files are read once for each face.
static void postTableTraitsOfFace(const char *hostFile, int faceIndex, double *outSlant, BOOL *outFixedPitch) {
    NSUInteger generation;
    double slant = 0;
    BOOL fixedPitch = NO;
    if (hostFile == NULL) {
        if (outSlant != NULL)
            *outSlant = 0;
        if (outFixedPitch != NULL)
            *outFixedPitch = NO;
        return;
    }
    NSString *key = [NSString stringWithFormat: @"%s#%d", hostFile, faceIndex];
    @synchronized([O2Font_freetype class]) {
        generation = fontGeneration;
        NSArray *cached = [postTraitsCache objectForKey: key];
        if (cached != nil) {
            if (outSlant != NULL)
                *outSlant = [[cached objectAtIndex: 0] doubleValue];
            if (outFixedPitch != NULL)
                *outFixedPitch = [[cached objectAtIndex: 1] boolValue];
            return;
        }
    }

    FT_Face face = NULL;
    // Bits 16 and up of the index of a fontconfig face select a variation instance.
    if (newFace(hostFile, faceIndex & 0xFFFF, &face) == 0) {
        TT_Postscript *post = FT_Get_Sfnt_Table(face, FT_SFNT_POST);
        if (post != NULL) {
            slant = -(post->italicAngle / 65536.0) / 180.0;
            fixedPitch = (post->isFixedPitch != 0);
        }
        fixedPitch = fixedPitch || faceStandsInForFixedPitch(face);
        doneFace(face);
    }
    if (slant > 1)
        slant = 1;
    if (slant < -1)
        slant = -1;

    @synchronized([O2Font_freetype class]) {
        if (generation == fontGeneration) {
            if (postTraitsCache == nil)
                postTraitsCache = [[NSMutableDictionary alloc] init];
            NSArray *pair = [NSArray arrayWithObjects:
                             [NSNumber numberWithDouble: slant],
                             [NSNumber numberWithBool: fixedPitch],
                             nil];
            [postTraitsCache setObject: pair forKey: key];
        }
    }
    if (outSlant != NULL)
        *outSlant = slant;
    if (outFixedPitch != NULL)
        *outFixedPitch = fixedPitch;
}

// The width of a face on the scale of kCTFontWidthTrait (-1 condensed to 1 expanded), from its
// fontconfig width, which numbers the nine OS/2 width classes 50 to 200.
static double normalizedWidthOfFace(int width) {
    int widthClass = width <= 56 ? 1 : width <= 69 ? 2 : width <= 81 ? 3 : width <= 93 ? 4
            : width < 106 ? 5 : width < 119 ? 6 : width < 137 ? 7 : width < 175 ? 8 : 9;
    return (widthClass - 5) / 4.0;
}

// CTFontSymbolicTraits bits (CTFont.h) of a face, from its fontconfig slant and width, its boldness, 'post' fixed-pitch
// flag and colour glyphs.
static uint32_t symbolicTraitsOfFace(int slant, BOOL isBold, int width, BOOL isFixedPitch, BOOL hasColor) {
    uint32_t traits = 0;
    if (slant == FC_SLANT_ITALIC || slant == FC_SLANT_OBLIQUE)
        traits |= 1 << 0; // kCTFontTraitItalic
    if (isBold)
        traits |= 1 << 1; // kCTFontTraitBold
    if (width >= FC_WIDTH_SEMIEXPANDED)
        traits |= 1 << 5; // kCTFontTraitExpanded
    else if (width <= FC_WIDTH_SEMICONDENSED)
        traits |= 1 << 6; // kCTFontTraitCondensed
    if (isFixedPitch)
        traits |= 1u << 10; // kCTFontTraitMonoSpace
    if (hasColor)
        traits |= 1u << 13; // kCTFontTraitColorGlyphs
    return traits;
}

// QUIRK: the weight trait of a font file is linear between these values at the hundreds of usWeightClass, and classes
// 1 to 10 count as hundreds. Not documented. Evidence: black-box observation of copies of one face with 36 classes on
// macOS 26.7.3 and 10.14.4 (tier 2), which agree from 300 up; below, 10.14.4 is 0.1 lighter, and 26.7.3 is followed.
// Test: tests/coretext-font-weight-class.m
double O2FontWeightTraitForWeightClass(double weightClass) {
    static const double hundreds[] = {-0.9, -0.6, -0.4, -0.23, 0, 0.2, 0.3, 0.4, 0.6, 0.8, 1.0};
    if (weightClass > 0 && weightClass <= 10)
        weightClass *= 100;
    if (!(weightClass > 0))
        return hundreds[0];
    if (weightClass >= 1000)
        return hundreds[10];
    int i = (int) (weightClass / 100);
    return hundreds[i] + (hundreds[i + 1] - hundreds[i]) * (weightClass - 100 * i) / 100;
}

// The weight trait of a face of the system font: the documented kCTFontWeight* values.
static double systemWeightOfFace(int weight) {
    static const struct { int fontconfig; double normalized; } points[] = {
        { FC_WEIGHT_THIN, -0.8 },       { FC_WEIGHT_EXTRALIGHT, -0.6 },
        { FC_WEIGHT_LIGHT, -0.4 },      { FC_WEIGHT_REGULAR, 0.0 },
        { FC_WEIGHT_MEDIUM, 0.23 },     { FC_WEIGHT_SEMIBOLD, 0.3 },
        { FC_WEIGHT_BOLD, 0.4 },        { FC_WEIGHT_EXTRABOLD, 0.56 },
        { FC_WEIGHT_BLACK, 0.62 },
    };
    const int count = sizeof(points) / sizeof(points[0]);
    if (weight <= points[0].fontconfig)
        return points[0].normalized;
    for (int i = 1; i < count; i++) {
        if (weight == points[i].fontconfig) // exactly the weight that the font itself has
            return points[i].normalized;
        if (weight < points[i].fontconfig) {
            double span = points[i].fontconfig - points[i - 1].fontconfig;
            return points[i - 1].normalized +
                   (points[i].normalized - points[i - 1].normalized) *
                           (weight - points[i - 1].fontconfig) / span;
        }
    }
    return points[count - 1].normalized;
}

static bool fontconfigLanguage(const char *tag, char *out, size_t size);

// Whether the face supports every language, by the language set fontconfig keeps for it (the languages
// whose orthography the face covers). A tag without a region ("ja") is supported by any language set
// that holds that language, whatever its region. A tag with a region ("en-us", "zh-cn") is supported
// when the set holds it or holds the bare language ("en"); a set with only another region of the
// language is not enough: a face that covers only "zh-tw" does not support "zh-cn". A tag with no
// language supports nothing.
static BOOL faceSupportsLanguages(FcPattern *pattern, NSArray *languages) {
    FcLangSet *supported = NULL;
    if (FcPatternGetLangSet(pattern, FC_LANG, 0, &supported) != FcResultMatch)
        return NO;
    for (NSString *tag in languages) {
        char fcLanguage[32];
        if (![tag isKindOfClass: [NSString class]] ||
            !fontconfigLanguage([tag UTF8String], fcLanguage, sizeof(fcLanguage)))
            return NO;
        FcLangResult result = FcLangSetHasLang(supported, (const FcChar8 *) fcLanguage);
        if (result == FcLangDifferentLang)
            return NO;
        // fontconfig answers "different territory" both for a set with the bare language and for a
        // set with another region of it; only the first supports a tag with a region.
        char *dash = strchr(fcLanguage, '-');
        if (result != FcLangEqual && dash != NULL) {
            *dash = '\0';
            if (FcLangSetHasLang(supported, (const FcChar8 *) fcLanguage) != FcLangEqual)
                return NO;
        }
    }
    return YES;
}

// The system font is Inter, installed with Darling: variable fonts with a weight and an optical size axis, whose named
// instances are the faces. They are not in the fontconfig configuration, so they are in no list of fonts. When the files
// are missing, the system font is fontconfig's default sans serif face.
#define SYSTEM_FONT_DIRECTORY "/usr/share/darling/fonts/Inter/"
#define SYSTEM_FONT_FAMILY @".AppleSystemUIFont"

// The faces, described as copyInstalledFaces() describes a face, with its FreeType face index in addition.
static NSArray *systemFaces(void) {
    static NSArray *faces = nil;
    static const char *const files[] = {SYSTEM_FONT_DIRECTORY "InterVariable.ttf",
                                        SYSTEM_FONT_DIRECTORY "InterVariable-Italic.ttf"};
    // The named instances of each file, in the file's order.
    static const int weights[] = {FC_WEIGHT_THIN,     FC_WEIGHT_EXTRALIGHT, FC_WEIGHT_LIGHT,
                                  FC_WEIGHT_REGULAR,  FC_WEIGHT_MEDIUM,     FC_WEIGHT_SEMIBOLD,
                                  FC_WEIGHT_BOLD,     FC_WEIGHT_EXTRABOLD,  FC_WEIGHT_BLACK};
    @synchronized([O2Font_freetype class]) {
        if (faces != nil)
            return faces;
        NSMutableArray *found = [[NSMutableArray alloc] init];
        for (size_t f = 0; f < sizeof(files) / sizeof(files[0]); f++) {
            struct stat info;
            if (stat(files[f], &info) != 0)
                continue;
            NSString *path = [NSString stringWithUTF8String: files[f]];
            const char *hostPath = [hostPathFromGuestPath(path) fileSystemRepresentation];
            // The name the file gives itself names its default face.
            NSString *fileName = nil;
            long defaultWeight = 0;
            FT_Face whole;
            if (newFace(hostPath, 0, &whole) == 0) {
                const char *own = FT_Get_Postscript_Name(whole);
                if (own != NULL)
                    fileName = [NSString stringWithUTF8String: own];
                TT_OS2 *os2 = FT_Get_Sfnt_Table(whole, FT_SFNT_OS2);
                if (os2 != NULL)
                    defaultWeight = os2->usWeightClass;
                doneFace(whole);
            }
            for (int i = 0; i < (int) (sizeof(weights) / sizeof(weights[0])); i++) {
                FT_Long index = (FT_Long) (i + 1) << 16;
                FT_Face face;
                if (newFace(hostPath, index, &face) != 0)
                    break;
                if (face->style_name != NULL) {
                    TT_Postscript *post = FT_Get_Sfnt_Table(face, FT_SFNT_POST);
                    double slant = post != NULL ? -(post->italicAngle / 65536.0) / 180.0 : 0;
                    const char *own = FT_Get_Postscript_Name(face);
                    NSString *instanceName = own != NULL ? [NSString stringWithUTF8String: own] : nil;
                    int fcSlant = (face->style_flags & FT_STYLE_FLAG_ITALIC) ? FC_SLANT_ITALIC : FC_SLANT_ROMAN;
                    NSString *style = [NSString stringWithUTF8String: face->style_name];
                    // A name of the system font, as ".SFNS-Medium": nothing finds the face by the font's own name.
                    NSString *postScriptName = [@".SFNS-" stringByAppendingString:
                            [style stringByReplacingOccurrencesOfString: @" " withString: @""]];
                    NSMutableDictionary *described = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                            SYSTEM_FONT_FAMILY, @"family",
                            postScriptName, @"postScriptName",
                            style, @"style",
                            [NSString stringWithFormat: @"System Font %@", style], @"fullName",
                            path, @"path",
                            [NSNumber numberWithUnsignedInt:
                                    symbolicTraitsOfFace(fcSlant, weights[i] >= FC_WEIGHT_SEMIBOLD, FC_WIDTH_NORMAL, NO, NO)], @"symbolicTraits",
                            [NSNumber numberWithDouble: systemWeightOfFace(weights[i])], @"weight",
                            [NSNumber numberWithDouble: normalizedWidthOfFace(FC_WIDTH_NORMAL)], @"width",
                            [NSNumber numberWithDouble: slant], @"slant",
                            [NSNumber numberWithLong: index], @"faceIndex",
                            nil];
                    // only the instance of the default weight has the file's own name
                    if (FcWeightFromOpenType(defaultWeight) == weights[i] && fileName != nil)
                        [described setObject: fileName forKey: @"filePostScriptName"];
                    // the name the file gives this instance, as "InterVariable-Bold"
                    if (instanceName != nil)
                        [described setObject: instanceName forKey: @"instancePostScriptName"];
                    [found addObject: described];
                }
                doneFace(face);
            }
        }
        faces = found;
        return faces;
    }
}

static BOOL isSystemFontFamily(NSString *family) {
    return family != nil && ([family caseInsensitiveCompare: SYSTEM_FONT_FAMILY] == NSOrderedSame ||
                             [family caseInsensitiveCompare: @"San Francisco"] == NSOrderedSame);
}

// Adds the system font's faces that have the wanted names; a nil name matches every face.
static void addSystemFaces(NSMutableArray *result, NSString *postScriptName, NSString *style, NSString *fullName) {
    NSArray *faces = systemFaces();
    for (NSUInteger i = 0; i < [faces count]; i++) {
        NSDictionary *face = [faces objectAtIndex: i];
        if ((postScriptName == nil || [[face objectForKey: @"postScriptName"] isEqualToString: postScriptName]) &&
            (style == nil || [[face objectForKey: @"style"] isEqualToString: style]) &&
            (fullName == nil || [[face objectForKey: @"fullName"] isEqualToString: fullName]))
            [result addObject: face];
    }
}

// The faces O2FontCopyInstalledFaces lists, narrowed to those that support every one of the given
// languages (BCP 47 tags) when it is not nil.
static NSArray *copyInstalledFaces(NSString *family, NSString *postScriptName, NSString *style,
                                   NSString *fullName, NSArray *languages)
{
    const char *properties[] = { FC_FAMILY, FC_POSTSCRIPT_NAME, FC_STYLE,
                                 FC_FULLNAME, FC_FILE };
    NSString *keys[] = { @"family", @"postScriptName", @"style", @"fullName",
                         @"path" };
    NSString *values[] = { family, postScriptName, style, fullName };
    const int count = sizeof(properties) / sizeof(properties[0]);
    const int filterCount = count - 1; // all but the file, which is not a query property

    NSMutableArray *result = [[NSMutableArray alloc] init];
    if (languages == nil && isSystemFontFamily(family) && [systemFaces() count] > 0) {
        addSystemFaces(result, postScriptName, style, fullName);
        return result;
    }
    FcPattern *pattern = FcPatternCreate();
    // Not the variadic FcObjectSetBuild(): fontconfig is a native library,
    // and Darwin and Linux pass variadic arguments differently on arm64.
    FcObjectSet *objects = FcObjectSetCreate();
    if (pattern == NULL || objects == NULL)
        goto out;
    for (int i = 0; i < count; i++)
        FcObjectSetAdd(objects, properties[i]);
    FcObjectSetAdd(objects, FC_VARIABLE);
    FcObjectSetAdd(objects, FC_INDEX);
    FcObjectSetAdd(objects, FC_SLANT);
    FcObjectSetAdd(objects, FC_WEIGHT);
    FcObjectSetAdd(objects, FC_WIDTH);
    FcObjectSetAdd(objects, FC_SPACING);
    FcObjectSetAdd(objects, FC_LANG);
    FcObjectSetAdd(objects, FC_COLOR);

    for (int i = 0; i < filterCount; i++) {
        if (values[i] != nil)
            FcPatternAddString(pattern, properties[i],
                               (const FcChar8 *) [values[i] UTF8String]);
    }

    FcFontSet *fonts = O2FontListFonts(pattern, objects);
    for (int i = 0; fonts != NULL && i < fonts->nfont; i++) {
        // fontconfig lists a variable font once for each of its named
        // instances and once more as the variable font itself, which has no
        // PostScript or full name. A face is a named instance, so the variable
        // entry is left out; every face reported has a PostScript name.
        FcBool variable = FcFalse;
        if (FcPatternGetBool(fonts->fonts[i], FC_VARIABLE, 0, &variable) == FcResultMatch &&
            variable)
            continue;
        if (languages != nil && !faceSupportsLanguages(fonts->fonts[i], languages))
            continue;
        NSMutableDictionary *face = [[NSMutableDictionary alloc] init];
        for (int j = 0; j < count; j++) {
            FcChar8 *text = NULL;
            if (FcPatternGetString(fonts->fonts[i], properties[j], 0, &text) !=
                FcResultMatch)
                continue;
            NSString *value =
                    (strcmp(properties[j], FC_FILE) == 0)
                            ? guestPathFromHostPath((const char *) text)
                            : [NSString stringWithUTF8String: (const char *) text];
            if (value != nil)
                [face setObject: value forKey: keys[j]];
        }
        if (fonts != NULL) {
            int slant = FC_SLANT_ROMAN, width = FC_WIDTH_NORMAL;
            double weight = FC_WEIGHT_REGULAR;
            int spacing = FC_PROPORTIONAL;
            FcBool color = FcFalse;
            FcPatternGetBool(fonts->fonts[i], FC_COLOR, 0, &color);
            FcPatternGetInteger(fonts->fonts[i], FC_SLANT, 0, &slant);
            FcPatternGetDouble(fonts->fonts[i], FC_WEIGHT, 0, &weight);
            FcPatternGetInteger(fonts->fonts[i], FC_WIDTH, 0, &width);
            FcPatternGetInteger(fonts->fonts[i], FC_SPACING, 0, &spacing);
            double faceSlant = 0;
            BOOL isFixedPitch = NO;
            BOOL needsSlant = (slant == FC_SLANT_ITALIC || slant == FC_SLANT_OBLIQUE);
            BOOL mayBeFixedPitch = (spacing == FC_MONO || spacing == FC_CHARCELL || spacing == FC_DUAL);
            FcChar8 *file = NULL;
            int fileIndex = 0;
            if ((needsSlant || mayBeFixedPitch) &&
                FcPatternGetString(fonts->fonts[i], FC_FILE, 0, &file) == FcResultMatch) {
                FcPatternGetInteger(fonts->fonts[i], FC_INDEX, 0, &fileIndex);
                postTableTraitsOfFace((const char *) file, fileIndex, &faceSlant, &isFixedPitch);
                if (!needsSlant)
                    faceSlant = 0;
            }
            double weightClass = FcWeightToOpenTypeDouble(weight);
            // QUIRK: bold from usWeightClass 550, as CTFontCopyTraits (see CoreText's fontTraits()).
            [face setObject: [NSNumber numberWithUnsignedInt:
                                     symbolicTraitsOfFace(slant, weightClass >= 550, width, isFixedPitch, color)]
                     forKey: @"symbolicTraits"];
            [face setObject: [NSNumber numberWithDouble: O2FontWeightTraitForWeightClass(weightClass)]
                     forKey: @"weight"];
            [face setObject: [NSNumber numberWithDouble: normalizedWidthOfFace(width)]
                     forKey: @"width"];
            [face setObject: [NSNumber numberWithDouble: faceSlant] forKey: @"slant"];
        }
        [result addObject: face];
        [face release];
    }
    if (fonts != NULL)
        FcFontSetDestroy(fonts);

    // A face of the system font asked for by its name, which no installed font has.
    if ([result count] == 0 && languages == nil && family == nil && postScriptName != nil)
        addSystemFaces(result, postScriptName, style, fullName);

out:
    if (objects != NULL)
        FcObjectSetDestroy(objects);
    if (pattern != NULL)
        FcPatternDestroy(pattern);
    if (languages == nil)
        addEmojiFaces(result, family, postScriptName, style, fullName);
    return result;
}

NSArray *O2FontCopyInstalledFaces(NSString *family, NSString *postScriptName,
                                  NSString *style, NSString *fullName)
{
    O2_SCOPED_POOL;
    // Copies: the caller may change its strings later.
    NSString *names[] = { family, postScriptName, style, fullName };
    id parts[4];
    for (int i = 0; i < 4; i++)
        parts[i] = names[i] == nil ? (id) [NSNull null] : [[names[i] copy] autorelease];
    NSArray *key = [NSArray arrayWithObjects: parts count: 4];
    NSArray *faces;
    NSUInteger generation;
    @synchronized([O2Font_freetype class]) {
        generation = fontGeneration;
        faces = [[installedFaces objectForKey: key] retain];
    }
    if (faces != nil)
        return faces;
    faces = copyInstalledFaces(family, postScriptName, style, fullName, nil);
    @synchronized([O2Font_freetype class]) {
        if (generation == fontGeneration) {
            if (installedFaces == nil || [installedFaces count] >= kInstalledFacesLimit) {
                [installedFaces release];
                installedFaces = [[NSMutableDictionary alloc] init];
            }
            [installedFaces setObject: faces forKey: key];
        }
    }
    return faces;
}

NSArray *O2FontCopyInstalledFacesSupportingLanguages(NSArray *languages, NSString *family,
                                                     NSString *postScriptName, NSString *style,
                                                     NSString *fullName)
{
    O2_SCOPED_POOL;
    return copyInstalledFaces(family, postScriptName, style, fullName, languages);
}

// The families macOS ships, each with the free families that have its advance widths, if any, and the generic class that picks
// its stand-in, so that a name fontconfig has no alias for (Lucida Grande) still resolves like its siblings. The families
// with the same widths come before the generic class: fontconfig would otherwise take the user's default face of the class,
// whose widths differ, and text that fits its box on macOS would not fit.
static const struct { const char *family; const char *sameWidths; const char *generic; } standardFamilies[] = {
#define TIMES_WIDTHS "TeX Gyre Termes,Nimbus Roman,Liberation Serif,Tinos,"
#define HELVETICA_WIDTHS "TeX Gyre Heros,Nimbus Sans,Liberation Sans,Arimo,"
#define COURIER_WIDTHS "TeX Gyre Cursor,Nimbus Mono PS,Liberation Mono,Cousine,"
    { "Times", TIMES_WIDTHS, "serif" },          { "Times New Roman", "Liberation Serif,Tinos,", "serif" },
    { "Georgia", "Gelasio,", "serif" },          { "Helvetica", HELVETICA_WIDTHS, "sans-serif" },
    { "Helvetica Neue", "", "sans-serif" },      { "Arial", "Liberation Sans,Arimo,", "sans-serif" },
    { "Lucida Grande", "", "sans-serif" },       { "Geneva", "", "sans-serif" },
    { "Verdana", "", "sans-serif" },             { "San Francisco", "", "sans-serif" },
    { ".AppleSystemUIFont", "", "sans-serif" },  { ".AppleSystemUIFontSerif", "", "serif" },
    { ".AppleSystemUIFontMonospaced", "", "monospace" },
    { "Courier", COURIER_WIDTHS, "monospace" },  { "Courier New", "Liberation Mono,Cousine,", "monospace" },
    { "Menlo", "", "monospace" },                { "Monaco", "", "monospace" },
#undef TIMES_WIDTHS
#undef HELVETICA_WIDTHS
#undef COURIER_WIDTHS
};

// Apple Color Emoji and its variant for the system font: the PostScript and the family name of each.
static NSString *const emojiNames[] = {@"AppleColorEmoji", @".AppleColorEmojiUI"};
static NSString *const emojiFamilies[] = {@"Apple Color Emoji", @".Apple Color Emoji UI"};

// The PostScript name of Apple's emoji font that a font name asks for, or nil.
static NSString *emojiIdentityOfName(NSString *name) {
    // A fontconfig property suffix (such as ":bold") does not change what is asked for.
    NSRange colon = [name rangeOfString: @":"];
    NSString *base = colon.location != NSNotFound ? [name substringToIndex: colon.location] : name;
    for (int i = 0; i < 2; i++) {
        if (sameName(base, emojiNames[i]) || sameName(base, emojiFamilies[i]))
            return emojiNames[i];
    }
    return nil;
}

static NSString *emojiFamilyOfName(NSString *postScriptName) {
    return emojiFamilies[[postScriptName isEqualToString: emojiNames[1]] ? 1 : 0];
}

// The fontconfig pattern for a font name that is one of the families macOS ships: the name
// followed by the families of its widths and its generic class, as "Menlo,monospace". Nil for any other name.
static NSString *standardFamilyPattern(NSString *name, NSString **canonicalName) {
    if (name == nil)
        return nil;
    for (size_t i = 0; i < sizeof(standardFamilies) / sizeof(standardFamilies[0]); i++) {
        NSString *candidate = [NSString stringWithUTF8String: standardFamilies[i].family];
        if ([candidate caseInsensitiveCompare: name] == NSOrderedSame) {
            if (canonicalName != NULL)
                *canonicalName = candidate;
            return [NSString stringWithFormat: @"%@,%s%s", candidate, standardFamilies[i].sameWidths,
                                               standardFamilies[i].generic];
        }
    }
    return nil;
}

// The same for the PostScript name of a face of such a family, as "TimesNewRomanPS-BoldMT": the family's pattern with the
// style that follows the hyphen. Nil for any other name.
static NSString *standardFacePattern(NSString *name) {
    NSArray *parts = [[name uppercaseString] componentsSeparatedByString: @"-"];
    NSString *base = [parts objectAtIndex: 0], *style = [parts count] > 1 ? [parts objectAtIndex: 1] : @"";
    if ([base hasPrefix: @"."])
        return nil;
    if ([base hasSuffix: @"MT"])
        base = [base substringToIndex: [base length] - 2];
    if ([base hasSuffix: @"PS"])
        base = [base substringToIndex: [base length] - 2];
    for (size_t i = 0; i < sizeof(standardFamilies) / sizeof(standardFamilies[0]); i++) {
        NSString *family = [NSString stringWithUTF8String: standardFamilies[i].family];
        if ([[family stringByReplacingOccurrencesOfString: @" " withString: @""] caseInsensitiveCompare: base] != NSOrderedSame)
            continue;
        static const char *const styles[][2] = {
            { "BOLD", ":bold" },     { "BLACK", ":black" },    { "MEDIUM", ":medium" },
            { "LIGHT", ":light" },   { "ITALIC", ":italic" },  { "OBLIQUE", ":italic" },
        };
        NSString *pattern = standardFamilyPattern(family, NULL);
        for (size_t k = 0; k < sizeof(styles) / sizeof(styles[0]); k++) {
            if ([style rangeOfString: [NSString stringWithUTF8String: styles[k][0]]].location != NSNotFound)
                pattern = [pattern stringByAppendingFormat: @"%s", styles[k][1]];
        }
        return pattern;
    }
    return nil;
}

// The family of fontconfig's best scalable face for a pattern such as "Menlo,monospace", or nil.
static NSString *bestFamilyForPattern(NSString *patternName) {
    FcConfig *config = O2FontSharedFontConfig();
    FcPattern *pattern = FcNameParse((const FcChar8 *) [patternName UTF8String]);
    NSString *result = nil;
    if (pattern != NULL) {
        FcConfigSubstitute(config, pattern, FcMatchPattern);
        FcDefaultSubstitute(pattern);
        FcResult fcResult;
        FcFontSet *set = O2FontSortFonts(pattern, FcFalse, &fcResult);
        for (int i = 0; set != NULL && i < set->nfont && result == nil; i++) {
            FcBool scalable = FcTrue;
            FcPatternGetBool(set->fonts[i], FC_SCALABLE, 0, &scalable);
            FcChar8 *name = NULL;
            if (scalable &&
                FcPatternGetString(set->fonts[i], FC_FAMILY, 0, &name) == FcResultMatch)
                result = [NSString stringWithUTF8String: (const char *) name];
        }
        if (set != NULL)
            FcFontSetDestroy(set);
    }
    if (pattern != NULL)
        FcPatternDestroy(pattern);
    return result;
}

// The installed families that stand in for the fixed-pitch families macOS ships.
static NSSet *fixedPitchStandInFamilies(void) {
    NSUInteger generation;
    @synchronized([O2Font_freetype class]) {
        generation = fontGeneration;
        if (fixedPitchStandIns != nil)
            return [[fixedPitchStandIns retain] autorelease];
    }
    NSMutableSet *families = [NSMutableSet set];
    for (size_t i = 0; i < sizeof(standardFamilies) / sizeof(standardFamilies[0]); i++) {
        if (strcmp(standardFamilies[i].generic, "monospace") != 0)
            continue;
        NSString *family = [NSString stringWithUTF8String: standardFamilies[i].family];
        NSString *standIn = bestFamilyForPattern(standardFamilyPattern(family, NULL));
        // An installed family of the name itself is no stand-in: its own table counts.
        if (standIn != nil && [standIn caseInsensitiveCompare: family] != NSOrderedSame)
            [families addObject: [standIn lowercaseString]];
    }
    @synchronized([O2Font_freetype class]) {
        if (generation == fontGeneration && fixedPitchStandIns == nil)
            fixedPitchStandIns = [families copy];
    }
    return families;
}

// Every fixed-pitch font of macOS says so in its 'post' table, which is where macOS takes the monospace trait from. Some free
// families that stand in for them (Noto Sans Mono) leave the flag out although their characters all have one width. A
// program that asks for Menlo or for the user's fixed-pitch font must still get a font with the trait. Fonts that stand in for
// nothing are left to their tables.
static BOOL faceStandsInForFixedPitch(FT_Face face) {
    if (face->family_name == NULL)
        return NO;
    NSString *family = [[NSString stringWithUTF8String: face->family_name] lowercaseString];
    if (family == nil || ![fixedPitchStandInFamilies() containsObject: family])
        return NO;
    static const char characters[] = "iMW.0 ";
    FT_Pos width = 0;
    for (size_t i = 0; i < sizeof(characters) - 1; i++) {
        FT_UInt glyph = FT_Get_Char_Index(face, (FT_ULong) characters[i]);
        if (glyph == 0 || FT_Load_Glyph(face, glyph, FT_LOAD_NO_SCALE | FT_LOAD_NO_BITMAP) != 0)
            return NO;
        if (i == 0)
            width = face->glyph->metrics.horiAdvance;
        else if (face->glyph->metrics.horiAdvance != width)
            return NO;
    }
    return width > 0;
}

BOOL O2FontFileIsFixedPitch(O2FontRef font) {
    if (![(id) font isKindOfClass: [O2Font_freetype class]])
        return NO;
    O2Font_freetype *freeType = (O2Font_freetype *) font;
    // A font made from data is the application's own.
    if (freeType->_sourcePath == nil || freeType->_systemFaceName != nil || freeType->_emojiName != nil)
        return NO;
    BOOL fixedPitch;
    postTableTraitsOfFace([freeType->_sourcePath fileSystemRepresentation], freeType->_sourceFaceIndex, NULL, &fixedPitch);
    return fixedPitch;
}

NSString *O2FontCopyInstalledFamilyForStandardFamily(NSString *family) {
    NSString *canonical = nil;
    NSString *patternName = standardFamilyPattern(family, &canonical);
    if (patternName == nil)
        return nil;
    if (isSystemFontFamily(family) && [systemFaces() count] > 0)
        return [SYSTEM_FONT_FAMILY retain];

    // Each answer is kept until the registered fonts change; fontconfig lists are not cheap.
    id cached;
    NSUInteger generation;
    @synchronized([O2Font_freetype class]) {
        generation = fontGeneration;
        cached = [[standardFamilyCache objectForKey: canonical] retain];
    }
    if (cached != nil) {
        if (![cached isKindOfClass: [NSString class]]) {
            [cached release];
            return nil;
        }
        return cached;
    }

    // An installed family of that name is not an alias.
    NSArray *installed = O2FontCopyInstalledFaces(canonical, nil, nil, nil);
    BOOL isInstalled = [installed count] > 0;
    [installed release];
    if (isInstalled) {
        @synchronized([O2Font_freetype class]) {
            if (generation == fontGeneration) {
                if (standardFamilyCache == nil)
                    standardFamilyCache = [[NSMutableDictionary alloc] init];
                [standardFamilyCache setObject: [NSNull null] forKey: canonical];
            }
        }
        return nil;
    }

    NSString *result = bestFamilyForPattern(patternName);
    if (result == nil)
        return nil;
    @synchronized([O2Font_freetype class]) {
        if (generation == fontGeneration) {
            if (standardFamilyCache == nil)
                standardFamilyCache = [[NSMutableDictionary alloc] init];
            [standardFamilyCache setObject: result forKey: canonical];
        }
    }
    return [result retain];
}

BOOL O2FontHasFaceForName(NSString *name) {
    if (name == nil)
        return NO;
    if (O2FontIsSystemName(name) || standardFamilyPattern(name, NULL) != nil || standardFacePattern(name) != nil)
        return YES;
    if (emojiIdentityOfName(name) != nil) {
        O2Font_freetype *standIn = copyEmojiStandInFace();
        [standIn release];
        if (standIn != nil)
            return YES;
    }
    O2FontRef registered = copyRegisteredGraphicsFont(name);
    if (registered != NULL) {
        O2FontRelease(registered);
        return YES;
    }
    int faceIndex;
    return [O2Font_freetype filenameForPostScriptName: name faceIndex: &faceIndex] != nil ||
           [O2Font_freetype filenameForFullName: name faceIndex: &faceIndex] != nil ||
           systemFaceForOwnName(name) != nil;
}

// The names of the families macOS ships (Times, Helvetica, ...) that have no installed family of that
// name but an installed stand-in, as -availableMembersOfFontFamily: resolves them. A name of the system font is left
// out, as its family is not listed.
NSArray *O2FontCopyStandardFamilyNamesWithStandIn(void) {
    NSMutableArray *names = [[NSMutableArray alloc] init];
    for (size_t i = 0; i < sizeof(standardFamilies) / sizeof(standardFamilies[0]); i++) {
        if (standardFamilies[i].family[0] == '.')
            continue;
        NSString *candidate = [NSString stringWithUTF8String: standardFamilies[i].family];
        NSString *installed = O2FontCopyInstalledFamilyForStandardFamily(candidate);
        if (installed != nil && ![installed hasPrefix: @"."])
            [names addObject: candidate];
        [installed release];
    }
    return names;
}

/* fontconfig ranks bitmap faces (the X11 .pcf fonts) above outline fonts for some generic
 * families, and a bitmap face has units_per_EM == 0, so every metric derived from it divides
 * by zero. Return the first scalable face of the sorted set, or the first face if none is. */
static NSString *filenameOfFirstScalableFace(FcFontSet *set, int *faceIndex) {
    NSString *fallback = nil;
    int fallbackIndex = 0;
    for (int i = 0; i < set->nfont; i++) {
        FcChar8 *filename = NULL;
        if (FcPatternGetString(set->fonts[i], FC_FILE, 0, &filename) != FcResultMatch) {
            continue;
        }
        NSString *path = [NSString stringWithUTF8String: (char *) filename];
        if (path == nil) {
            continue;
        }
        /* The face within a font collection (.ttc) file; 0 when the pattern has none. */
        int index = 0;
        FcPatternGetInteger(set->fonts[i], FC_INDEX, 0, &index);
        FcBool scalable = FcTrue; /* left untouched when the pattern has no FC_SCALABLE */
        FcPatternGetBool(set->fonts[i], FC_SCALABLE, 0, &scalable);
        if (scalable) {
            *faceIndex = index;
            return path;
        }
        if (fallback == nil) {
            fallback = path;
            fallbackIndex = index;
        }
    }
    *faceIndex = fallbackIndex;
    return fallback;
}

// The fontconfig language (RFC 3066 style, as fontconfig's rules test it) for a BCP 47 tag:
// lowercase, without a script subtag. A Chinese script subtag stands for the region whose
// writing it is (fontconfig distinguishes Chinese by region): Hans as zh-cn, Hant as zh-tw
// unless the region is Hong Kong or Macau. Returns false if the tag has no language.
static bool fontconfigLanguage(const char *tag, char *out, size_t size) {
    char language[16] = "", script[8] = "", region[8] = "";
    size_t index = 0;
    for (int subtag = 0; tag[index] != '\0'; subtag++) {
        size_t length = strcspn(tag + index, "-_");
        char part[16];
        if (length >= sizeof(part))
            length = sizeof(part) - 1;
        for (size_t i = 0; i < length; i++)
            part[i] = (char) tolower((unsigned char) tag[index + i]);
        part[length] = '\0';
        if (subtag == 0)
            strcpy(language, part);
        else if (length == 4 && script[0] == '\0' && region[0] == '\0')
            strcpy(script, part);
        else if ((length == 2 || length == 3) && region[0] == '\0')
            strcpy(region, part);
        index += strcspn(tag + index, "-_");
        if (tag[index] != '\0')
            index++;
    }
    if (language[0] == '\0' || strlen(language) > 3)
        return false;
    if (strcmp(language, "zh") == 0) {
        if (strcmp(region, "hk") == 0 || strcmp(region, "mo") == 0)
            ; // the region says it
        else if (strcmp(script, "hant") == 0)
            strcpy(region, "tw");
        else if (strcmp(script, "hans") == 0 || region[0] == '\0')
            strcpy(region, "cn");
    }
    if (region[0] != '\0')
        snprintf(out, size, "%s-%s", language, region);
    else
        snprintf(out, size, "%s", language);
    return true;
}

// A color font can have no outline, or an empty one, for its glyphs (bitmap
// emoji, layered color glyphs): only a font with outlines is taken for text.
static BOOL O2FontFaceHasOutlines(FT_Face face, const uint32_t *codePoints,
                                  size_t count) {
    for (size_t index = 0; index < count; ++index) {
        FT_UInt glyph = FT_Get_Char_Index(face, codePoints[index]);
        if (glyph > UINT16_MAX ||
            FT_Load_Glyph(face, glyph, FT_LOAD_NO_SCALE | FT_LOAD_NO_BITMAP) != 0 ||
            face->glyph->format != FT_GLYPH_FORMAT_OUTLINE ||
            face->glyph->outline.n_contours == 0)
            return NO;
    }
    return YES;
}

// The font of a face that covers text, opened from the file sourcePath at
// sourceFaceIndex: the one made for it before, else one that takes face.
static O2Font_freetype *copyCoveringFont(FT_Face face, NSString *sourcePath,
                                         int sourceFaceIndex, NSUInteger generation) {
    NSString *key = [NSString stringWithFormat: @"%@:%d", sourcePath, sourceFaceIndex];
    O2Font_freetype *font;
    @synchronized([O2Font_freetype class]) {
        font = [[installedFontByFace objectForKey: key] retain];
    }
    if (font != nil) {
        doneFace(face);
        return font;
    }
    font = [[O2Font_freetype alloc] initWithFace: face];
    font->_sourcePath = [sourcePath copy];
    font->_sourceFaceIndex = sourceFaceIndex;
    @synchronized([O2Font_freetype class]) {
        O2Font_freetype *made = [installedFontByFace objectForKey: key];
        if (made != nil) {
            [font release];
            return [made retain];
        }
        if (generation == fontGeneration)
            keepFont(&installedFontByFace, font, key);
    }
    return font;
}

O2FontRef O2FontCreateWithCodePointCoverage(const uint32_t *codePoints,
                                           size_t count, FT_Face baseFace,
                                           const char *language, bool emoji) {
    if (codePoints == NULL || count == 0)
        return nil;

    FcPattern *pattern = FcPatternCreate();
    FcCharSet *characters = FcCharSetCreate();
    if (pattern == NULL || characters == NULL) {
        if (pattern != NULL)
            FcPatternDestroy(pattern);
        if (characters != NULL)
            FcCharSetDestroy(characters);
        return nil;
    }
    for (size_t index = 0; index < count; ++index) {
        if (codePoints[index] > 0x10FFFF ||
            (codePoints[index] >= 0xD800 && codePoints[index] <= 0xDFFF) ||
            !FcCharSetAddChar(characters, codePoints[index])) {
            FcCharSetDestroy(characters);
            FcPatternDestroy(pattern);
            return nil;
        }
    }
    FcBool added = FcPatternAddCharSet(pattern, FC_CHARSET, characters);
    FcCharSetDestroy(characters);
    if (!added) {
        FcPatternDestroy(pattern);
        return nil;
    }

    // Coverage is mandatory below; these properties rank suitable substitutes.
    // Do not add the base file/index: that would pin selection to the old face.
    if (baseFace != NULL) {
        if (baseFace->family_name != NULL)
            added = FcPatternAddString(pattern, FC_FAMILY,
                    (const FcChar8 *)baseFace->family_name);
        added = added && FcPatternAddInteger(pattern, FC_WEIGHT,
                baseFace->style_flags & FT_STYLE_FLAG_BOLD
                        ? FC_WEIGHT_BOLD : FC_WEIGHT_REGULAR);
        added = added && FcPatternAddInteger(pattern, FC_SLANT,
                baseFace->style_flags & FT_STYLE_FLAG_ITALIC
                        ? FC_SLANT_ITALIC : FC_SLANT_ROMAN);
        if (FT_IS_FIXED_WIDTH(baseFace))
            added = added && FcPatternAddInteger(pattern, FC_SPACING, FC_MONO);
    }
    char fcLanguage[32];
    BOOL hasLanguage = language != NULL &&
            fontconfigLanguage(language, fcLanguage, sizeof(fcLanguage));
    if (hasLanguage)
        added = added && FcPatternAddString(pattern, FC_LANG,
                                            (const FcChar8 *)fcLanguage);
    if (!added) {
        FcPatternDestroy(pattern);
        return nil;
    }

    // The answer to a query is kept: sorting every installed font, and opening
    // faces until one covers the text, took milliseconds for each text with a
    // character its font lacks, every time the text was laid out.
    NSMutableString *query = [NSMutableString stringWithFormat: @"%d|%s|%d|%d|%d|%s|", emoji,
            baseFace != NULL && baseFace->family_name != NULL ? baseFace->family_name : "",
            baseFace != NULL && (baseFace->style_flags & FT_STYLE_FLAG_BOLD) != 0,
            baseFace != NULL && (baseFace->style_flags & FT_STYLE_FLAG_ITALIC) != 0,
            baseFace != NULL && FT_IS_FIXED_WIDTH(baseFace),
            hasLanguage ? fcLanguage : ""];
    for (size_t index = 0; index < count; ++index)
        [query appendFormat: @"%x,", codePoints[index]];
    id found;
    NSUInteger generation;
    @synchronized([O2Font_freetype class]) {
        generation = fontGeneration;
        found = [[coveringFontByQuery objectForKey: query] retain];
    }
    if (found != nil) {
        FcPatternDestroy(pattern);
        if (found != [NSNull null])
            return found;
        [found release];
        return nil;
    }

    FcConfig *config = O2FontSharedFontConfig();
    if (config == NULL || !FcConfigSubstitute(config, pattern, FcMatchPattern)) {
        FcPatternDestroy(pattern);
        return nil;
    }
    FcDefaultSubstitute(pattern);
    // The best match can be a color bitmap font (some emoji fonts cover
    // symbols such as U+2699): for text take the first font, in fontconfig's
    // order, that has every code point as outlines, and for emoji the first
    // color font that has them.
    FcCharSet *required = NULL; // owned by the pattern
    FcPatternGetCharSet(pattern, FC_CHARSET, 0, &required);
    FcResult result;
    FcFontSet *candidates = O2FontSortFonts(pattern, FcFalse, &result);
    if (candidates == NULL) {
        FcPatternDestroy(pattern);
        return nil;
    }

    FT_Face face = NULL;
    NSString *sourcePath = nil;
    int sourceFaceIndex = 0;
    for (int candidate = 0; candidate < candidates->nfont && face == NULL; ++candidate) {
        FcPattern *font = candidates->fonts[candidate];
        FcBool outline = FcTrue, color = FcFalse;
        FcPatternGetBool(font, FC_OUTLINE, 0, &outline);
        FcPatternGetBool(font, FC_COLOR, 0, &color);
        if (emoji ? !color : !outline)
            continue;
        // FcFontSort lists every installed font, and opening a face reads its
        // file: skip the ones fontconfig knows lack a code point.
        FcCharSet *coverage = NULL;
        if (required != NULL &&
            FcPatternGetCharSet(font, FC_CHARSET, 0, &coverage) == FcResultMatch &&
            !FcCharSetIsSubset(required, coverage))
            continue;
        int faceIndex = 0;
        FcChar8 *filename = NULL;
        FcResult indexResult = FcPatternGetInteger(font, FC_INDEX, 0, &faceIndex);
        if (FcPatternGetString(font, FC_FILE, 0, &filename) != FcResultMatch ||
            (indexResult != FcResultMatch && indexResult != FcResultNoMatch) ||
            faceIndex < 0)
            continue;
        // FC_FILE is a host path and FreeType is a host library: no guest-to-host
        // path mapping applies here (that is for paths guest code supplies).
        if (newFace((const char *)filename, faceIndex, &face) != 0) {
            face = NULL;
            continue;
        }
        BOOL covers = FT_Select_Charmap(face, FT_ENCODING_UNICODE) == 0;
        for (size_t index = 0; covers && index < count; ++index)
            covers = FT_Get_Char_Index(face, codePoints[index]) != 0;
        if (covers && emoji)
            covers = face->num_fixed_sizes > 0; // layered outlines and SVG are not drawn
        else if (covers && color)
            covers = O2FontFaceHasOutlines(face, codePoints, count);
        if (covers) {
            sourceFaceIndex = faceIndex;
            sourcePath = [[NSString alloc] initWithUTF8String: (const char *)filename];
        } else {
            doneFace(face);
            face = NULL;
        }
    }
    FcFontSetDestroy(candidates);
    FcPatternDestroy(pattern);
    O2Font_freetype *font = nil;
    if (face != NULL) {
        font = copyCoveringFont(face, sourcePath, sourceFaceIndex, generation);
        [sourcePath release];
    }
    @synchronized([O2Font_freetype class]) {
        if (generation == fontGeneration)
            keepFont(&coveringFontByQuery, font != nil ? (id) font : [NSNull null], query);
    }
    return font;
}

// The colour emoji font that stands in for Apple Color Emoji, as an owned font: the one a font fallback takes for an
// emoji. nil when there is none, or when a font of Apple's name is installed, which is then used as it is.
static O2Font_freetype *copyEmojiStandInFace(void) {
    id found;
    NSUInteger generation;
    @synchronized([O2Font_freetype class]) {
        generation = fontGeneration;
        found = [[emojiStandIn retain] autorelease];
    }
    if (found == nil) {
        int faceIndex;
        const uint32_t smile = 0x1F600;
        found = [O2Font_freetype filenameForPostScriptName: emojiNames[0] faceIndex: &faceIndex] != nil
                ? nil
                : [(id) O2FontCreateWithCodePointCoverage(&smile, 1, NULL, NULL, true) autorelease];
        if (found == nil)
            found = [NSNull null];
        @synchronized([O2Font_freetype class]) {
            if (generation == fontGeneration && emojiStandIn == nil)
                emojiStandIn = [found retain];
        }
    }
    return found == (id) [NSNull null] ? nil : [found retain];
}

BOOL O2FontIsEmojiStandIn(O2FontRef font) {
    return [(id) font isKindOfClass: [O2Font_freetype class]] && ((O2Font_freetype *) font)->_emojiName != nil;
}

O2FontRef O2FontCreateEmojiStandInCovering(const uint32_t *codePoints, size_t count, BOOL ui) {
    O2Font_freetype *standIn = copyEmojiStandInFace();
    BOOL covers = standIn != nil;
    for (size_t i = 0; covers && i < count; i++) {
        @synchronized(standIn) {
            covers = FT_Get_Char_Index([standIn face], codePoints[i]) != 0;
        }
    }
    [standIn release];
    return covers ? O2FontCreateWithFontName(emojiNames[ui ? 1 : 0]) : NULL;
}

// The faces of the stand-in that the wanted names match; a nil name matches every face. A list of all faces has the
// family "Apple Color Emoji"; the UI variant, a hidden font, is listed only when asked for.
static void addEmojiFaces(NSMutableArray *result, NSString *family, NSString *postScriptName, NSString *style,
                          NSString *fullName) {
    BOOL all = family == nil && postScriptName == nil && fullName == nil;
    for (int i = 0; i < (all ? 1 : 2); i++) {
        if ((family != nil && !sameName(family, emojiFamilies[i])) ||
            // the family name finds the face as a font name too, as observed on Mac OS X 10.14.4
            (postScriptName != nil && !sameName(postScriptName, emojiNames[i]) &&
             !sameName(postScriptName, emojiFamilies[i])) ||
            (fullName != nil && !sameName(fullName, emojiFamilies[i])) ||
            (style != nil && !sameName(style, @"Regular")))
            continue;
        O2Font_freetype *standIn = copyEmojiStandInFace();
        if (standIn == nil)
            return;
        const char *file = [standIn->_sourcePath fileSystemRepresentation];
        if (file != NULL) {
            double slant;
            BOOL fixedPitch;
            postTableTraitsOfFace(file, standIn->_sourceFaceIndex, &slant, &fixedPitch);
            uint32_t traits = symbolicTraitsOfFace(FC_SLANT_ROMAN, NO, FC_WIDTH_NORMAL, fixedPitch, YES) |
                    (12u << 28); // kCTFontClassSymbolic
            [result addObject: [NSDictionary dictionaryWithObjectsAndKeys:
                    emojiFamilies[i], @"family", emojiNames[i], @"postScriptName", @"Regular", @"style",
                    emojiFamilies[i], @"fullName", guestPathFromHostPath(file), @"path",
                    [NSNumber numberWithUnsignedInt: traits], @"symbolicTraits",
                    [NSNumber numberWithDouble: 0], @"weight", [NSNumber numberWithDouble: 0], @"width",
                    [NSNumber numberWithDouble: slant], @"slant", nil]];
        }
        [standIn release];
    }
}

/* The installed face whose PostScript name is exactly name: its file and the face index in it
 * (which selects the face within a font collection file and the instance of a variable font). */
+ (NSString *) filenameForPostScriptName: (NSString *) name faceIndex: (int *) faceIndex {
    return [self filenameForFace: name property: FC_POSTSCRIPT_NAME faceIndex: faceIndex];
}

+ (NSString *) filenameForFullName: (NSString *) name faceIndex: (int *) faceIndex {
    return [self filenameForFace: name property: FC_FULLNAME faceIndex: faceIndex];
}

+ (NSString *) filenameForFace: (NSString *) name
                      property: (const char *) property
                     faceIndex: (int *) faceIndex {
    FcPattern *pattern = FcPatternCreate();
    FcObjectSet *objects = FcObjectSetCreate();
    NSString *result = nil;

    if (pattern != NULL && objects != NULL && [name length] > 0 &&
        FcPatternAddString(pattern, property, (const FcChar8 *) [name UTF8String]) &&
        FcObjectSetAdd(objects, FC_FILE) && FcObjectSetAdd(objects, FC_INDEX) &&
        FcObjectSetAdd(objects, FC_POSTSCRIPT_NAME)) {
        FcFontSet *set = O2FontListFonts(pattern, objects);
        for (int i = 0; set != NULL && i < set->nfont && result == nil; i++) {
            FcChar8 *filename = NULL;
            if (FcPatternGetString(set->fonts[i], FC_FILE, 0, &filename) != FcResultMatch)
                continue;
            int index = 0;
            FcPatternGetInteger(set->fonts[i], FC_INDEX, 0, &index);
            result = [NSString stringWithUTF8String: (const char *) filename];
            *faceIndex = index;
        }
        if (set != NULL)
            FcFontSetDestroy(set);
    }
    if (objects != NULL)
        FcObjectSetDestroy(objects);
    if (pattern != NULL)
        FcPatternDestroy(pattern);
    return result;
}

+ (NSString *) filenameForPattern: (NSString *) pattern faceIndex: (int *) faceIndex {
    FcConfig *config = O2FontSharedFontConfig();

    FcPattern *pat = FcNameParse((unsigned char *) [pattern UTF8String]);
    FcConfigSubstitute(config, pat, FcMatchPattern);
    FcDefaultSubstitute(pat);

    FcResult fcResult;
    FcFontSet *set = O2FontSortFonts(pat, FcFalse, &fcResult);
    FcPatternDestroy(pat);
    if (set == NULL) {
        return nil;
    }

    NSString *res = filenameOfFirstScalableFace(set, faceIndex);
    FcFontSetDestroy(set);
    return res;
}

- (instancetype) initWithDataProvider: (O2DataProviderRef) provider {
    return [self initWithDataProvider: provider faceIndex: 0];
}

- (instancetype) initWithDataProvider: (O2DataProviderRef) provider
                            faceIndex: (int) faceIndex {
    self = [super initWithDataProvider: provider];
    if (self == nil) {
        return nil;
    }

    // FreeType reads the font from one block of memory that must outlive the
    // face. Direct-access providers (CFData, bytes, URL) already expose such a
    // block; a file provider is sequential and has none, so read its contents.
    const void *bytes = [provider bytes];
    size_t length = [provider length];
    if (bytes == NULL) {
        CFDataRef contents = O2DataProviderCopyData(provider);
        if (contents == NULL) {
            [self release];
            return nil;
        }
        _faceData = (NSData *) contents;
        bytes = [_faceData bytes];
        length = [_faceData length];
    }

    FT_Face face;
    int error = newMemoryFace(bytes, length, faceIndex, &face);

    if (error != 0) {
        NSLog(@"FT_New_Memory_Face() = %d", error);
        [self release];
        return nil;
    }

    _sourceFaceIndex = faceIndex;
    return [self initWithFace: face];
}

// A face of the system font's family other than the regular and the bold one is named by this prefix and its
// PostScript name ('/' cannot be part of a PostScript name), so that the name gives the same font again.
static NSString *const systemFacePrefix = @".AppleSystemUIFont/";

BOOL O2FontIsSystemName(NSString *name) {
    if ([name hasPrefix: systemFacePrefix])
        return YES;
    // A fontconfig property suffix (such as ":bold") does not change what is asked for.
    NSRange colon = [name rangeOfString: @":"];
    NSString *base = colon.location != NSNotFound ? [name substringToIndex: colon.location] : name;
    // The names of the system font of earlier and later releases, as archives and nib files hold them.
    if ([base hasPrefix: @".SFNS"] || [base hasPrefix: @".LucidaGrandeUI"])
        return YES;
    return [base caseInsensitiveCompare: @"San Francisco"] == NSOrderedSame ||
           [base caseInsensitiveCompare: @".AppleSystemUIFont"] == NSOrderedSame ||
           [base caseInsensitiveCompare: @".AppleSystemUIFontMonospaced"] == NSOrderedSame ||
           [base isEqualToString: @".AppleSystemUIFontBold"];
}

// Marks the face of the system font whose digits all have one width.
NSString *const O2FontTabularDigitsSuffix = @"+tnum";

NSString *O2FontFaceNameOfName(NSString *name) {
    if (![name hasPrefix: systemFacePrefix])
        return name;
    name = [name substringFromIndex: [systemFacePrefix length]];
    return [name hasSuffix: O2FontTabularDigitsSuffix]
            ? [name substringToIndex: [name length] - [O2FontTabularDigitsSuffix length]]
            : name;
}

static BOOL nameGivesFace(NSString *name, NSString *postScriptName) {
    O2FontRef font = O2FontCreateWithFontName(name);
    NSString *face = [(NSString *) O2FontCopyFaceName(font) autorelease];
    O2FontRelease(font);
    return [face isEqualToString: postScriptName];
}

NSString *O2FontSystemNameForFace(NSString *postScriptName) {
    if (postScriptName == nil || O2FontIsSystemName(postScriptName))
        return postScriptName;
    if (nameGivesFace(@"San Francisco", postScriptName))
        return @"San Francisco";
    if (nameGivesFace(@".AppleSystemUIFontBold", postScriptName))
        return @".AppleSystemUIFontBold";
    return [systemFacePrefix stringByAppendingString: postScriptName];
}

NSString *O2FontFaceNameForSystemName(NSString *name) {
    if (!O2FontIsSystemName(name))
        return name;
    O2FontRef font = O2FontCreateWithFontName(name);
    NSString *face = [(NSString *) O2FontCopyFaceName(font) autorelease];
    O2FontRelease(font);
    return face != nil ? face : name;
}

static NSDictionary *systemFaceNamed(NSString *postScriptName) {
    NSMutableArray *found = [NSMutableArray array];
    addSystemFaces(found, postScriptName, nil, nil);
    return [found count] > 0 ? [found objectAtIndex: 0] : nil;
}

static NSDictionary *systemFaceOfStyle(NSString *style) {
    NSArray *faces = systemFaces();
    for (NSUInteger i = 0; i < [faces count]; i++) {
        NSDictionary *face = [faces objectAtIndex: i];
        NSString *own = [[face objectForKey: @"style"] stringByReplacingOccurrencesOfString: @" " withString: @""];
        if ([own caseInsensitiveCompare: style] == NSOrderedSame)
            return face;
    }
    return nil;
}

// The face of the bundled system font that a name of the system font asks for, or nil.
static NSDictionary *systemFaceForSystemName(NSString *name) {
    NSRange colon = [name rangeOfString: @":"];
    NSString *base = colon.location != NSNotFound ? [name substringToIndex: colon.location] : name;
    if ([base caseInsensitiveCompare: @".AppleSystemUIFontMonospaced"] == NSOrderedSame)
        return nil;
    if ([name hasPrefix: systemFacePrefix])
        return systemFaceNamed(O2FontFaceNameOfName(name));

    NSString *style = @"Regular";
    if ([base isEqualToString: @".AppleSystemUIFontBold"] ||
        (colon.location != NSNotFound &&
         [[name substringFromIndex: colon.location] caseInsensitiveCompare: @":bold"] == NSOrderedSame)) {
        style = @"Bold";
    } else if (systemFaceNamed(base) != nil) {
        return systemFaceNamed(base);
    } else if ([base hasPrefix: @".SFNS"] || [base hasPrefix: @".LucidaGrandeUI"]) {
        // The names of earlier releases end in the weight, as ".SFNSText-Bold" does.
        NSRange dash = [base rangeOfString: @"-" options: NSBackwardsSearch];
        if (dash.location != NSNotFound && systemFaceOfStyle([base substringFromIndex: dash.location + 1]) != nil)
            style = [base substringFromIndex: dash.location + 1];
    }
    return systemFaceOfStyle(style);
}

// The face of the bundled system font for a name that no installed font claims: the full name it is listed with
// ("System Font Bold"), or a PostScript name that its file gives itself or one of its instances. A program that read
// such a name from a font descriptor or from the file gets the same file back, whose glyph numbers it may already hold.
static NSDictionary *systemFaceForOwnName(NSString *name) {
    NSArray *faces = systemFaces();
    for (NSUInteger i = 0; i < [faces count]; i++) {
        NSDictionary *face = [faces objectAtIndex: i];
        if ([[face objectForKey: @"fullName"] isEqualToString: name] ||
            [[face objectForKey: @"filePostScriptName"] isEqualToString: name] ||
            [[face objectForKey: @"instancePostScriptName"] isEqualToString: name])
            return face;
    }
    return nil;
}

static NSString *fileOfSystemFace(NSDictionary *face, int *faceIndex) {
    *faceIndex = [[face objectForKey: @"faceIndex"] intValue];
    return hostPathFromGuestPath([face objectForKey: @"path"]);
}

// The installed face for a font name: by its PostScript name, else by its full name, else
// fontconfig's closest match.
static NSString *resolveFontFile(Class cls, NSString *name, int *faceIndex) {
    if (name == nil)
        return [cls filenameForPattern: @"" faceIndex: faceIndex];
    // The system font is the bundled one, whatever fonts the host has.
    if (O2FontIsSystemName(name)) {
        NSDictionary *face = systemFaceForSystemName(name);
        if (face != nil)
            return fileOfSystemFace(face, faceIndex);
    }
    name = O2FontFaceNameOfName(name);
    if (emojiIdentityOfName(name) != nil) {
        O2Font_freetype *standIn = copyEmojiStandInFace();
        if (standIn != nil) {
            NSString *file = [[standIn->_sourcePath retain] autorelease];
            *faceIndex = standIn->_sourceFaceIndex;
            [standIn release];
            return file;
        }
    }
    NSString *filename = [cls filenameForPostScriptName: name faceIndex: faceIndex];
    if (filename == nil)
        filename = [cls filenameForFullName: name faceIndex: faceIndex];
    if (filename == nil) {
        NSDictionary *face = systemFaceForOwnName(name);
        if (face != nil)
            return fileOfSystemFace(face, faceIndex);
    }
    if (filename == nil) {
        // The families macOS ships resolve as O2FontCopyInstalledFamilyForStandardFamily does,
        // keeping any fontconfig property suffix (such as ":bold").
        NSRange colon = [name rangeOfString: @":"];
        NSString *baseName = colon.location != NSNotFound ? [name substringToIndex: colon.location] : name;
        NSString *suffix = colon.location != NSNotFound ? [name substringFromIndex: colon.location] : @"";
        NSString *standard = standardFamilyPattern(baseName, NULL);
        if (standard == nil)
            standard = standardFacePattern(baseName);
        // QUIRK: the name ".AppleSystemUIFontBold" (exactly, case-sensitive) resolves to the bold face of the family of the
        // ".AppleSystemUIFont" table entry, and the font keeps that name. Not documented. Evidence: black-box observation
        // on macOS 26.7.3 and 10.14.4 (x86_64 and i386): the name gives a bold font named ".AppleSystemUIFontBold" that
        // measures like +boldSystemFontOfSize:, while other spellings of the case give no font (tier 2).
        // Test: tests/appkit-font-bold-system-ui-name.m
        if (standard == nil && [baseName isEqualToString: @".AppleSystemUIFontBold"])
            standard = [standardFamilyPattern(@".AppleSystemUIFont", NULL) stringByAppendingString: @":bold"];
        NSString *pattern = standard != nil ? [standard stringByAppendingString: suffix] : name;
        filename = [cls filenameForPattern: pattern faceIndex: faceIndex];
    }
    if (filename == nil)
        filename = [cls filenameForPattern: @"" faceIndex: faceIndex];
    return filename;
}

- (instancetype) initWithFontName: (NSString *) name {
    self = [super initWithFontName: name];

    // The face is found by its PostScript name, else by fontconfig's closest match for the name. A font
    // collection file holds several faces: the face that was matched is opened, not the first.
    int faceIndex = 0;
    NSString *filename = nil;
    NSArray *cached = nil;
    NSUInteger generation = 0;
    if (name != nil) {
        @synchronized([O2Font_freetype class]) {
            generation = fontGeneration;
            cached = [[fontFileCache objectForKey: name] retain];
        }
    }
    if (cached != nil) {
        filename = [[[cached objectAtIndex: 0] retain] autorelease];
        faceIndex = [[cached objectAtIndex: 1] intValue];
        [cached release];
    } else {
        filename = resolveFontFile([self class], name, &faceIndex);
        if (filename != nil && name != nil) {
            @synchronized([O2Font_freetype class]) {
                if (generation == fontGeneration) {
                    if (fontFileCache == nil)
                        fontFileCache = [[NSMutableDictionary alloc] init];
                    [fontFileCache setObject: [NSArray arrayWithObjects: filename, [NSNumber numberWithInt: faceIndex], nil] forKey: name];
                }
            }
        }
    }
    if (filename == nil) {
        NSLog(@"No font found for name %@", name);
        [self release];
        return nil;
    }

    FT_Face face;
    FT_Error error = newFace([filename fileSystemRepresentation], faceIndex, &face);

    if (error != 0) {
        NSLog(@"FT_New_Face() = %d", error);
        [self release];
        return nil;
    }

    _sourcePath = [filename copy];
    _sourceFaceIndex = faceIndex;
    self = [self initWithFace: face];
    NSString *emoji = emojiIdentityOfName(name);
    if (emoji != nil) {
        O2Font_freetype *standIn = copyEmojiStandInFace();
        if (standIn != nil)
            _emojiName = [emoji copy];
        [standIn release];
    }
    NSArray *bundled = systemFaces();
    for (NSUInteger i = 0; i < [bundled count]; i++) {
        int index = 0;
        NSString *path = fileOfSystemFace([bundled objectAtIndex: i], &index);
        if (index == faceIndex && [path isEqualToString: filename]) {
            _systemFaceName = [[[bundled objectAtIndex: i] objectForKey: @"postScriptName"] copy];
            _opticalSize = 14;
            _tabularDigits = [name hasSuffix: O2FontTabularDigitsSuffix];
            break;
        }
    }
    if (_systemFaceName != nil || O2FontIsSystemName(name))
        [self useSystemLineMetrics];
    return self;
}

- (O2Font_freetype *) copyForPointSize: (CGFloat) size {
    if (_systemFaceName == nil || _explicitOpticalSize || size != size)
        return nil;
    // The optical size axis of the bundled font, 14 to 32.
    double opticalSize = size < 14 ? 14 : (size > 32 ? 32 : size);
    if (opticalSize == _opticalSize)
        return nil;

    // A font with no other setting than its size is kept: opening a face is not cheap.
    static NSMutableDictionary *sized = nil;
    NSNumber *opticalTag = [NSNumber numberWithUnsignedInt: FT_MAKE_TAG('o', 'p', 's', 'z')];
    BOOL keep = _variation == nil || ([_variation count] == 1 && [_variation objectForKey: opticalTag] != nil);
    NSString *key = [NSString stringWithFormat: @"%@ %d %g", _systemFaceName, _tabularDigits, opticalSize];
    @synchronized([O2Font_freetype class]) {
        if (keep && [sized objectForKey: key] != nil)
            return [[sized objectForKey: key] retain];
        O2Font_freetype *result = [self
                copyWithVariation: [NSDictionary dictionaryWithObject: [NSNumber numberWithDouble: opticalSize]
                                                               forKey: opticalTag]];
        if (result == nil)
            return nil;
        result->_opticalSize = opticalSize;
        result->_explicitOpticalSize = NO;
        if (keep) {
            if (sized == nil)
                sized = [[NSMutableDictionary alloc] init];
            [sized setObject: result forKey: key];
        }
        return result;
    }
}

// The glyphs, advances and bounding box stay those of the face; only the line metrics are the system font's.
- (void) useSystemLineMetrics {
    _systemLineMetrics = YES;
    _ascent = lround((double) O2FontSystemAscent * _unitsPerEm / O2FontSystemEm);
    _descent = -lround((double) O2FontSystemDescent * _unitsPerEm / O2FontSystemEm);
    _leading = 0;
}

- (instancetype) initWithFace: (FT_Face) face {
    _face = face;
    _platformType = O2FontPlatformTypeFreeType;
    _glyphCache = NULL;

    int i, numberOfCharMaps = face->num_charmaps;
    BOOL hasUnicode = FALSE;
    BOOL hasMacRoman = FALSE;

    for (i = 0; i < numberOfCharMaps; i++) {

        if (face->charmaps[i]->encoding == FT_ENCODING_UNICODE) {
            hasUnicode = TRUE;
        }
        if (face->charmaps[i]->encoding == FT_ENCODING_APPLE_ROMAN) {
            hasMacRoman = TRUE;
        }
    }
    if (hasUnicode) {
        _ftEncoding = FT_ENCODING_UNICODE;
    } else if (hasMacRoman) {
        _ftEncoding = FT_ENCODING_APPLE_ROMAN;
    } else if (numberOfCharMaps > 0) {
        _ftEncoding = face->charmaps[0]->encoding;
    } else {
        // No cmap at all: common in the TrueType subsets PDFs embed for
        // CIDFontType2 fonts, which address glyphs by index, not by character.
        _ftEncoding = FT_ENCODING_NONE;
    }

    if (_ftEncoding != FT_ENCODING_NONE &&
        FT_Select_Charmap(face, _ftEncoding) != 0) {
        NSLog(@"FT_Select_Charmap(%d) failed", _ftEncoding);
    }

    if (!FT_IS_SCALABLE(face) && !FT_HAS_COLOR(face)) {
        NSLog(@"FreeType font face %s is not scalable",
              face->family_name != NULL ? face->family_name : "(unknown)");
    }

    // FreeType leaves the metrics of a face without outlines at 0, but reports the glyph advances of its 'hmtx'
    // table: take the units those are in, and the other metrics, from the tables of the font.
    TT_Header *head = face->units_per_EM == 0 ? FT_Get_Sfnt_Table(face, FT_SFNT_HEAD) : NULL;
    TT_HoriHeader *hhea = head != NULL ? FT_Get_Sfnt_Table(face, FT_SFNT_HHEA) : NULL;
    BOOL fromTables = hhea != NULL && head->Units_Per_EM != 0;
    // Other bitmap-only faces have no design units; keep derived metrics finite.
    _unitsPerEm = fromTables ? head->Units_Per_EM : face->units_per_EM != 0 ? face->units_per_EM : 1000;
    _ascent = fromTables ? hhea->Ascender : face->ascender;
    _descent = fromTables ? hhea->Descender : face->descender;
    _leading = 0;
    _capHeight = 0;
    _xHeight = 0;
    // sCapHeight and sxHeight exist from OS/2 version 2 on.
    TT_OS2 *os2 = FT_Get_Sfnt_Table(face, FT_SFNT_OS2);
    if (os2 != NULL && os2->version >= 2) {
        _capHeight = os2->sCapHeight;
        _xHeight = os2->sxHeight;
    }
    // Older tables: take the height of the flat-topped letters instead.
    if (_capHeight <= 0 || _xHeight <= 0) {
        NSInteger *targets[2] = { &_capHeight, &_xHeight };
        FT_ULong letters[2] = { 'H', 'x' };
        for (int i = 0; i < 2; i++) {
            FT_UInt g = *targets[i] > 0 ? 0 : FT_Get_Char_Index(face, letters[i]);
            if (g != 0 &&
                FT_Load_Glyph(face, g, FT_LOAD_NO_SCALE | FT_LOAD_NO_HINTING) == 0)
                *targets[i] = face->glyph->metrics.horiBearingY;
        }
    }
    TT_Postscript *post = FT_Get_Sfnt_Table(face, FT_SFNT_POST);
    _italicAngle = post != NULL ? (O2Float) ((int32_t) post->italicAngle / 65536.0) : 0;
    _stemV = 0;
    FT_BBox bbox = face->bbox;
    if (fromTables)
        bbox = (FT_BBox) { head->xMin, head->yMin, head->xMax, head->yMax };
    _bbox.origin.x = bbox.xMin;
    _bbox.origin.y = bbox.yMin;
    _bbox.size.width = bbox.xMax - bbox.xMin;
    _bbox.size.height = bbox.yMax - bbox.yMin;
    _numberOfGlyphs = face->num_glyphs;
    _advances = NULL;
    _lazyAdvances = NULL;
    _asciiGlyphsReady = 0;
    _hasKerning = (FT_HAS_KERNING(face) != 0);
    return self;
}

- (void) dealloc {
    free(_lazyAdvances);
    _lazyAdvances = NULL;
    doneFace(_face);
    [_faceData release];
    [_sourcePath release];
    [_variation release];
    [_systemFaceName release];
    [_emojiName release];
    glyphCacheFree(_glyphCache);
    _glyphCache = NULL;
    [_colorGlyphs release];
    [_macRomanEncoding release];
    [_macExpertEncoding release];
    [_winAnsiEncoding release];
    [super dealloc];
}

- (FT_Face) face {
    return _face;
}

static BOOL sameObjects(id a, id b) {
    return a == b || (a != nil && b != nil && [a isEqual: b]);
}

- (BOOL) isSameFaceAs: (O2Font_freetype *) other {
    if (other == self)
        return YES;
    if (![other isKindOfClass: [O2Font_freetype class]] || (_sourcePath == nil && _faceData == nil))
        return NO;
    return _sourceFaceIndex == other->_sourceFaceIndex && _systemLineMetrics == other->_systemLineMetrics &&
           _opticalSize == other->_opticalSize && _explicitOpticalSize == other->_explicitOpticalSize &&
           _tabularDigits == other->_tabularDigits && sameObjects(_name, other->_name) &&
           sameObjects(_systemFaceName, other->_systemFaceName) && sameObjects(_variation, other->_variation) &&
           sameObjects(_sourcePath, other->_sourcePath) && sameObjects(_faceData, other->_faceData) &&
           sameObjects(_emojiName, other->_emojiName);
}

- (NSUInteger) faceHash {
    return [_name hash] + _sourceFaceIndex;
}

// The name of a variation axis: its name table entry, the English one if there
// is more than one.
static NSString *variationAxisName(FT_Face face, FT_UInt nameID) {
    FT_UInt count = FT_Get_Sfnt_Name_Count(face);
    NSString *other = nil;
    for (FT_UInt i = 0; i < count; i++) {
        FT_SfntName entry;
        if (FT_Get_Sfnt_Name(face, i, &entry) != 0 || entry.name_id != nameID)
            continue;
        NSStringEncoding encoding;
        BOOL english;
        if (entry.platform_id == TT_PLATFORM_MICROSOFT) {
            encoding = NSUTF16BigEndianStringEncoding;
            english = entry.language_id == 0x409;
        } else if (entry.platform_id == TT_PLATFORM_MACINTOSH) {
            encoding = NSMacOSRomanStringEncoding;
            english = entry.language_id == 0;
        } else {
            continue;
        }
        NSString *string = [[NSString alloc] initWithBytes: entry.string
                                                    length: entry.string_len
                                                  encoding: encoding];
        if (string != nil && english) {
            [other release];
            return [string autorelease];
        }
        if (other == nil)
            other = string;
        else
            [string release];
    }
    return [other autorelease];
}

// FreeType does not let two threads use a face at once (its glyph slot, stream and caches are shared), so
// every call on it is serialized on the font object (see O2Context_builtin_FT and KTFont_FT).
- (NSArray *) copyVariationAxes {
    O2_SCOPED_POOL;
    @synchronized(self) {
        if (!FT_HAS_MULTIPLE_MASTERS(_face))
            return nil;
        FT_MM_Var *master = NULL;
        if (FT_Get_MM_Var(_face, &master) != 0 || master == NULL)
            return nil;
        NSMutableArray *axes = [[NSMutableArray alloc] init];
        for (FT_UInt i = 0; i < master->num_axis; i++) {
            FT_Var_Axis *axis = &master->axis[i];
            NSMutableDictionary *info = [NSMutableDictionary dictionary];
            [info setObject: [NSNumber numberWithUnsignedInt: (unsigned int) axis->tag] forKey: @"tag"];
            [info setObject: [NSNumber numberWithDouble: axis->minimum / 65536.0] forKey: @"minimum"];
            [info setObject: [NSNumber numberWithDouble: axis->maximum / 65536.0] forKey: @"maximum"];
            [info setObject: [NSNumber numberWithDouble: axis->def / 65536.0] forKey: @"default"];
            NSString *name = variationAxisName(_face, axis->strid);
            if (name != nil)
                [info setObject: name forKey: @"name"];
            FT_UInt flags = 0;
            FT_Get_Var_Axis_Flags(master, i, &flags);
            [info setObject: [NSNumber numberWithBool: (flags & FT_VAR_AXIS_FLAG_HIDDEN) != 0]
                     forKey: @"hidden"];
            [axes addObject: info];
        }
        FT_Done_MM_Var(O2FontSharedFreeTypeLibrary(), master);
        if ([axes count] == 0) {
            [axes release];
            return nil;
        }
        return axes;
    }
}

- (NSDictionary *) copyVariationSettings {
    O2_SCOPED_POOL;
    NSArray *axes = [self copyVariationAxes];
    if (axes == nil)
        return nil;
    NSMutableDictionary *settings = _variation != nil ? [_variation mutableCopy] : [[NSMutableDictionary alloc] init];
    // The faces of the system font are the named instances of its file: the weight of an instance other than the
    // default one is a setting of the font, as on macOS (the bold system font has a 'wght' of 700).
    if (_systemFaceName != nil) {
        NSNumber *weightTag = [NSNumber numberWithUnsignedInt: FT_MAKE_TAG('w', 'g', 'h', 't')];
        NSUInteger index = [[axes valueForKey: @"tag"] indexOfObject: weightTag];
        FT_Fixed coordinates[16];
        if (index != NSNotFound && [settings objectForKey: weightTag] == nil && [axes count] <= 16) {
            @synchronized(self) {
                if (FT_Get_Var_Design_Coordinates(_face, (FT_UInt) [axes count], coordinates) == 0 &&
                    coordinates[index] / 65536.0 != [[[axes objectAtIndex: index] objectForKey: @"default"] doubleValue])
                    [settings setObject: [NSNumber numberWithDouble: coordinates[index] / 65536.0] forKey: weightTag];
            }
        }
    }
    [axes release];
    return settings;
}

- (O2Font_freetype *) copyWithVariation: (NSDictionary *) variation {
    O2_SCOPED_POOL;
    NSArray *axes = [self copyVariationAxes];
    if (axes == nil)
        return nil;

    // The settings so far, overridden by the new ones, for the axes the font has.
    NSMutableDictionary *settings = _variation != nil ? [_variation mutableCopy]
                                                      : [[NSMutableDictionary alloc] init];
    for (NSDictionary *axis in axes) {
        NSNumber *tag = [axis objectForKey: @"tag"];
        id value = [variation objectForKey: tag];
        if (![value isKindOfClass: [NSNumber class]])
            continue;
        double number = [value doubleValue];
        double minimum = [[axis objectForKey: @"minimum"] doubleValue];
        double maximum = [[axis objectForKey: @"maximum"] doubleValue];
        if (number != number)
            continue;
        // The setting keeps the value that was asked for (CGFontCopyVariations reports it); the face is
        // given the value inside the axis range, below.
        (void) minimum;
        (void) maximum;
        [settings setObject: [NSNumber numberWithDouble: number] forKey: tag];
    }

    FT_Face face = NULL;
    // The font data of a data provider outlives the face through the provider.
    const void *bytes = _faceData != nil ? [_faceData bytes] : [_provider bytes];
    size_t length = _faceData != nil ? [_faceData length] : [_provider length];
    if (_sourcePath == nil && bytes != NULL) {
        if (newMemoryFace(bytes, length, _sourceFaceIndex, &face) != 0)
            face = NULL;
    } else if (_sourcePath != nil) {
        if (newFace([_sourcePath fileSystemRepresentation], _sourceFaceIndex, &face) != 0)
            face = NULL;
    }
    if (face == NULL) {
        [axes release];
        [settings release];
        return nil;
    }

    FT_Fixed *coordinates = calloc([axes count], sizeof(FT_Fixed));
    // An axis with no setting keeps the value of the face, which for a named instance is not the axis default.
    @synchronized(self) {
        if (FT_Get_Var_Design_Coordinates(_face, (FT_UInt) [axes count], coordinates) != 0)
            memset(coordinates, 0, [axes count] * sizeof(FT_Fixed));
    }
    for (NSUInteger i = 0; i < [axes count]; i++) {
        NSDictionary *axis = [axes objectAtIndex: i];
        NSNumber *value = [settings objectForKey: [axis objectForKey: @"tag"]];
        if (value == nil)
            continue;
        double number = [value doubleValue];
        double minimum = [[axis objectForKey: @"minimum"] doubleValue];
        double maximum = [[axis objectForKey: @"maximum"] doubleValue];
        number = number < minimum ? minimum : (number > maximum ? maximum : number);
        coordinates[i] = (FT_Fixed) llround(number * 65536.0);
    }
    FT_Error error = FT_Set_Var_Design_Coordinates(face, (FT_UInt) [axes count], coordinates);
    free(coordinates);
    [axes release];
    if (error != 0) {
        doneFace(face);
        [settings release];
        return nil;
    }

    O2Font_freetype *result = [[O2Font_freetype alloc] initWithFace: face];
    result->_faceData = [_faceData retain];
    result->_provider = O2DataProviderRetain(_provider);
    result->_sourcePath = [_sourcePath copy];
    result->_sourceFaceIndex = _sourceFaceIndex;
    result->_variation = settings;
    result->_systemFaceName = [_systemFaceName copy];
    result->_opticalSize = _opticalSize;
    result->_tabularDigits = _tabularDigits;
    result->_explicitOpticalSize = _explicitOpticalSize ||
            [variation objectForKey: [NSNumber numberWithUnsignedInt: FT_MAKE_TAG('o', 'p', 's', 'z')]] != nil;
    if (_systemLineMetrics) {
        result->_name = [_name copy];
        [result useSystemLineMetrics];
    }
    return result;
}

- (O2FontRef) copyOpenedFromData {
    if (_sourcePath != nil || _provider == NULL)
        return NULL;
    // A file provider's bytes are kept in _faceData, so the file may change or go away after the font was made.
    O2DataProviderRef source = _provider;
    O2DataProviderRef held = NULL;
    if (_faceData != nil)
        source = held = O2DataProviderCreateWithCFData((CFDataRef) _faceData);
    O2Font_freetype *result = (O2Font_freetype *) O2FontCreateWithDataProviderAndFaceIndex(source, _sourceFaceIndex);
    O2DataProviderRelease(held);
    if (result != nil && _variation != nil) {
        O2Font_freetype *varied = [result copyWithVariation: _variation];
        [result release];
        result = varied;
    }
    return result;
}

// The name of a stand-in of the system font gives the system font again; its face's name would not.
- (NSString *) copyPostScriptName {
    NSString *face = [self copyFaceName];
    if (!_systemLineMetrics)
        return face;
    if (_tabularDigits) {
        NSString *name = [[NSString alloc] initWithFormat: @"%@%@%@", systemFacePrefix, face, O2FontTabularDigitsSuffix];
        [face release];
        return name;
    }
    NSString *system = [O2FontSystemNameForFace(face) copy];
    [face release];
    return system;
}

- (BOOL) isBundledSystemFont {
    return _systemFaceName != nil;
}

- (NSString *) copyFaceName {
    if (_emojiName != nil)
        return [_emojiName copy];
    // The bundled system font keeps the name of its face whatever its optical size.
    if (_systemFaceName != nil)
        return [_systemFaceName copy];
    @synchronized(self) {
        const char *name = FT_Get_Postscript_Name(_face);
        if (name == NULL)
            return [_name copy];
        return [[NSString alloc] initWithUTF8String: name];
    }
}

- (NSString *) copyFamilyName {
    if (_emojiName != nil)
        return [emojiFamilyOfName(_emojiName) copy];
    if (_systemFaceName != nil)
        return [SYSTEM_FONT_FAMILY copy];
    if (_face->family_name == NULL)
        return [super copyFamilyName];
    return [[NSString alloc] initWithUTF8String: _face->family_name];
}

- (NSString *) copyStyleName {
    if (_face->style_name == NULL)
        return [super copyStyleName];
    return [[NSString alloc] initWithUTF8String: _face->style_name];
}

// The full font name of the name table when the font was created with its own PostScript name
// or has no created name (made from data), else the name the font was created with.
- (NSString *) copyFullName {
    if (_emojiName != nil)
        return [emojiFamilyOfName(_emojiName) copy];
    @synchronized(self) {
        NSString *name = [super copyFullName];
        if (name != nil) {
            const char *postScript = FT_Get_Postscript_Name(_face);
            if (postScript == NULL || ![name isEqualToString: [NSString stringWithUTF8String: postScript]])
                return name;
            [name release];
        }
        NSString *tableName = [variationAxisName(_face, TT_NAME_ID_FULL_NAME) copy];
        return tableName != nil ? tableName : [super copyFullName];
    }
}

// Loads the colour bitmap of a glyph into the glyph slot, from the smallest strike for at least that many pixels per
// em, else from the largest. Returns the index of the strike, or -1 when there is no bitmap. rect gets its place in
// font units. The caller holds the font lock.
static int loadColorBitmap(O2Font_freetype *self, FT_Face face, O2Glyph glyph, O2Float pixelsPerEm,
                           FT_Int32 flags, O2Rect *rect)
{
    int strike = -1;

    if (face == NULL || !FT_HAS_COLOR(face))
        return -1;
    for (int i = 0; i < face->num_fixed_sizes; i++) {
        FT_Pos size = face->available_sizes[i].y_ppem;
        FT_Pos best = strike < 0 ? 0 : face->available_sizes[strike].y_ppem;
        if (size > 0 && (strike < 0 || (best < pixelsPerEm * 64 ? size > best : size < best && size >= pixelsPerEm * 64)))
            strike = i;
    }
    if (strike < 0 || (self->_colorSize == NULL && FT_New_Size(face, &self->_colorSize) != 0))
        return -1;

    // While a strike is selected FreeType gives its bitmap for unscaled loads too, in place of the outline: select it in
    // a size of its own. The glyph slot belongs to the face and stays.
    FT_Size size = face->size;
    FT_Activate_Size(self->_colorSize);
    FT_Error error = FT_Select_Size(face, strike);
    if (error == 0)
        error = FT_Load_Glyph(face, glyph, FT_LOAD_COLOR | flags);
    FT_Activate_Size(size);
    if (error != 0)
        return -1;

    FT_GlyphSlot slot = face->glyph;
    if (slot->format != FT_GLYPH_FORMAT_BITMAP || slot->bitmap.pixel_mode != FT_PIXEL_MODE_BGRA ||
        slot->bitmap.width == 0 || slot->bitmap.rows == 0)
        return -1;
    O2Float unit = O2FontGetUnitsPerEm(self) * 64.0 / face->available_sizes[strike].y_ppem;
    *rect = O2RectMake(slot->bitmap_left * unit, (slot->bitmap_top - (O2Float) slot->bitmap.rows) * unit,
                       slot->bitmap.width * unit, slot->bitmap.rows * unit);
    return strike;
}

- (BOOL) hasColorBitmaps {
    return _face != NULL && FT_HAS_COLOR(_face) && _face->num_fixed_sizes > 0;
}

- (BOOL) hasColorBitmapForGlyph: (O2Glyph) glyph {
    O2Rect rect;
    @synchronized(self) {
        return loadColorBitmap(self, _face, glyph, INFINITY, FT_LOAD_BITMAP_METRICS_ONLY, &rect) >= 0;
    }
}

static void releaseColorBitmap(void *info, const void *data, size_t size) {
    free(info);
}

- (O2FreeTypeColorGlyph *) copyColorGlyph: (O2Glyph) glyph pixelsPerEm: (O2Float) pixelsPerEm {
    enum { COLOR_GLYPH_CACHE_LIMIT = 128 };
    O2Rect rect;

    @synchronized(self) {
        int strike = loadColorBitmap(self, _face, glyph, pixelsPerEm, FT_LOAD_BITMAP_METRICS_ONLY, &rect);
        if (strike < 0)
            return nil;

        // Drawing an image reads four pixels of it for each one drawn, so a picture of twice the size or more would
        // lose detail: it is halved, averaging the pixels, until it is smaller than that.
        size_t width = _face->glyph->bitmap.width, height = _face->glyph->bitmap.rows;
        O2Float tooLarge = 2 * pixelsPerEm * rect.size.height / O2FontGetUnitsPerEm(self);
        unsigned halvings = 0;
        for (size_t rows = height; rows > 1 && rows >= tooLarge; rows = (rows + 1) / 2)
            halvings++;

        NSString *key = [[NSString alloc] initWithFormat: @"%u %d %u", glyph, strike, halvings];
        O2FreeTypeColorGlyph *result = [[_colorGlyphs objectForKey: key] retain];
        uint8_t *pixels = result == nil ? malloc(width * height * 4) : NULL;
        if (pixels == NULL || loadColorBitmap(self, _face, glyph, pixelsPerEm, 0, &rect) < 0) {
            free(pixels);
            [key release];
            return result;
        }
        const FT_Bitmap *bitmap = &_face->glyph->bitmap;
        for (size_t y = 0; y < height; y++)
            memcpy(pixels + y * width * 4, bitmap->buffer + (ptrdiff_t) y * bitmap->pitch, width * 4);

        for (unsigned i = 0; i < halvings; i++) {
            size_t halfWidth = (width + 1) / 2, halfHeight = (height + 1) / 2;
            for (size_t y = 0; y < halfHeight; y++) {
                const uint8_t *row = pixels + 2 * y * width * 4;
                const uint8_t *next = 2 * y + 1 < height ? row + width * 4 : row;
                for (size_t x = 0; x < halfWidth; x++) {
                    size_t left = 2 * x * 4, right = 2 * x + 1 < width ? left + 4 : left;
                    for (int c = 0; c < 4; c++)
                        pixels[(y * halfWidth + x) * 4 + c] =
                                (row[left + c] + row[right + c] + next[left + c] + next[right + c] + 2) / 4;
                }
            }
            width = halfWidth;
            height = halfHeight;
        }

        O2ColorSpaceRef space = O2ColorSpaceCreateDeviceRGB();
        O2DataProviderRef provider =
                O2DataProviderCreateWithData(pixels, pixels, width * height * 4, releaseColorBitmap);
        result = [[O2FreeTypeColorGlyph alloc] init];
        result->rect = rect;
        result->image = O2ImageCreate(width, height, 8, 32, width * 4, space,
                                      kO2ImageAlphaPremultipliedFirst | kO2BitmapByteOrder32Little, provider, NULL,
                                      YES, kO2RenderingIntentDefault);
        O2DataProviderRelease(provider);
        O2ColorSpaceRelease(space);
        // The image finds its bytes on first use, without a lock: make that now, before threads share it.
        [result->image directBytes];
        if ([_colorGlyphs count] >= COLOR_GLYPH_CACHE_LIMIT)
            [_colorGlyphs removeAllObjects];
        if (_colorGlyphs == nil)
            _colorGlyphs = [[NSMutableDictionary alloc] init];
        [_colorGlyphs setObject: result forKey: key];
        [key release];
        return result;
    }
}

- (O2Rect) boundingRectForGlyph: (O2Glyph) glyph {
    @synchronized(self) {
        O2Rect rect;
        // Only for a font without outlines: macOS takes the bounds of an Apple colour font from its outline table.
        if (_face->units_per_EM == 0 &&
            loadColorBitmap(self, _face, glyph, INFINITY, FT_LOAD_BITMAP_METRICS_ONLY, &rect) >= 0)
            return rect;
        if (FT_Load_Glyph(_face, glyph,
                          FT_LOAD_NO_SCALE | FT_LOAD_IGNORE_TRANSFORM) != 0)
            return O2RectMake(0, 0, 0, 0);
        FT_Glyph_Metrics metrics = _face->glyph->metrics;
        return O2RectMake(metrics.horiBearingX,
                          metrics.horiBearingY - metrics.height,
                          metrics.width, metrics.height);
    }
}

typedef struct {
    O2MutablePathRef path;
    const O2AffineTransform *matrix;
    BOOL contourOpen;
} O2FontOutlineBuilder;

static int outlineMoveTo(const FT_Vector *to, void *user) {
    O2FontOutlineBuilder *builder = user;

    if (builder->contourOpen)
        O2PathCloseSubpath(builder->path);
    O2PathMoveToPoint(builder->path, builder->matrix, to->x, to->y);
    builder->contourOpen = YES;
    return 0;
}

static int outlineLineTo(const FT_Vector *to, void *user) {
    O2FontOutlineBuilder *builder = user;

    O2PathAddLineToPoint(builder->path, builder->matrix, to->x, to->y);
    return 0;
}

static int outlineConicTo(const FT_Vector *control, const FT_Vector *to, void *user) {
    O2FontOutlineBuilder *builder = user;

    O2PathAddQuadCurveToPoint(builder->path, builder->matrix, control->x, control->y, to->x, to->y);
    return 0;
}

static int outlineCubicTo(const FT_Vector *control1, const FT_Vector *control2, const FT_Vector *to,
                          void *user)
{
    O2FontOutlineBuilder *builder = user;

    O2PathAddCurveToPoint(builder->path, builder->matrix, control1->x, control1->y, control2->x,
                          control2->y, to->x, to->y);
    return 0;
}

// The face has a single glyph slot, so the load is serialized on the font object. Unscaled outlines are in font
// units, so the size of the shared face is left alone.
- (O2MutablePathRef) createOutlinePathForGlyph: (O2Glyph) glyph
                                     transform: (const O2AffineTransform *) matrix
{
    @synchronized(self) {
        if (_face == NULL || FT_Load_Glyph(_face, glyph, FT_LOAD_NO_SCALE) != 0 ||
            _face->glyph->format != FT_GLYPH_FORMAT_OUTLINE)
            return NULL;
        // QUIRK: a glyph that is only a picture (a colour emoji) has no path at all, not an empty one, though a blank
        // glyph of such a font can have one. The documentation says only that NULL means an error or no outline.
        // Evidence: black-box observation of CTFontCreatePathForGlyph on the emoji font on macOS 27 and Mac OS X
        // 10.14.4 (tier 2): NULL. Programs take it to mean that the font draws the glyph itself.
        // Test: tests/coretext-emoji-font-identity.m
        if (_face->glyph->outline.n_contours == 0 && FT_HAS_COLOR(_face)) {
            O2Rect rect;
            if (loadColorBitmap(self, _face, glyph, INFINITY, FT_LOAD_BITMAP_METRICS_ONLY, &rect) >= 0)
                return NULL;
            return O2PathCreateMutable();
        }

        O2FontOutlineBuilder builder = {O2PathCreateMutable(), matrix, NO};
        const FT_Outline_Funcs funcs = {ELFCALLS_STRIP(outlineMoveTo), ELFCALLS_STRIP(outlineLineTo),
                                        ELFCALLS_STRIP(outlineConicTo), ELFCALLS_STRIP(outlineCubicTo), 0, 0};

        if (FT_Outline_Decompose(&_face->glyph->outline, &funcs, &builder) != 0) {
            O2PathRelease(builder.path);
            return NULL;
        }
        if (builder.contourOpen)
            O2PathCloseSubpath(builder.path);
        return builder.path;
    }
}

- (CFArrayRef) copyTableTags {
    @synchronized(self) {
        FT_ULong count = 0;
        if (!_face || FT_Sfnt_Table_Info(_face, 0, NULL, &count) != 0 ||
            count > UINT_MAX || count > LONG_MAX || count > SIZE_MAX / sizeof(void *))
            return NULL;
        const void **tags = count ? malloc((size_t)count * sizeof(*tags)) : NULL;
        if (count && !tags) return NULL;
        CFIndex used = 0;
        for (FT_UInt index = 0; index < count; ++index) {
            FT_ULong tag = 0, length = 0;
            if (FT_Sfnt_Table_Info(_face, index, &tag, &length) != 0 || tag > UINT32_MAX) {
                free(tags);
                return NULL;
            }
            if (length != 0)
                tags[used++] = (const void *)(uintptr_t)tag;
        }
        CFArrayRef result = CFArrayCreate(kCFAllocatorDefault, tags, used, NULL);
        free(tags);
        return result;
    }
}

- (NSData *) copyTableForTag: (uint32_t) requestedTag {
    @synchronized(self) {
        FT_ULong count = 0, length = 0;
        if (!_face || FT_Sfnt_Table_Info(_face, 0, NULL, &count) != 0 || count > UINT_MAX)
            return nil;
        for (FT_UInt index = 0; index < count; ++index) {
            FT_ULong tag = 0, tableLength = 0;
            if (FT_Sfnt_Table_Info(_face, index, &tag, &tableLength) != 0)
                return nil;
            if (tag == requestedTag) {
                length = tableLength;
                break;
            }
        }
        if (!length || length > SIZE_MAX || length > NSUIntegerMax || length > LONG_MAX ||
            requestedTag == 0 || requestedTag == 1)
            return nil;
        void *bytes = malloc((size_t)length);
        if (!bytes) return nil;
        FT_ULong loaded = length;
        if (FT_Load_Sfnt_Table(_face, requestedTag, 0, bytes, &loaded) != 0 || loaded != length) {
            free(bytes);
            return nil;
        }
        CFDataRef result = CFDataCreateWithBytesNoCopy(kCFAllocatorDefault, bytes,
                (CFIndex)length, kCFAllocatorMalloc);
        if (!result) free(bytes);
        return (NSData *)result;
    }
}

- (NSCharacterSet *) coveredCharacterSet {
    @synchronized(self) {
        if (_coveredCharSet == nil && _face != NULL) {
            CFMutableCharacterSetRef set = CFCharacterSetCreateMutable(kCFAllocatorDefault);
            FT_UInt gindex = 0;
            FT_ULong charcode = FT_Get_First_Char(_face, &gindex);
            FT_ULong rangeStart = 0;
            FT_ULong rangeLength = 0;

            while (gindex != 0) {
                if (charcode <= 0x10FFFF) {
                    if (rangeLength > 0 && charcode == rangeStart + rangeLength) {
                        rangeLength++;
                    } else {
                        if (rangeLength > 0) {
                            CFCharacterSetAddCharactersInRange(set, CFRangeMake(rangeStart, rangeLength));
                        }
                        rangeStart = charcode;
                        rangeLength = 1;
                    }
                }
                charcode = FT_Get_Next_Char(_face, charcode, &gindex);
            }
            if (rangeLength > 0) {
                CFCharacterSetAddCharactersInRange(set, CFRangeMake(rangeStart, rangeLength));
            }
            _coveredCharSet = (NSCharacterSet *) set;
        }
    }
    return _coveredCharSet;
}

FT_Face O2FontFreeTypeFace(O2Font_freetype *self) {
    return self->_face;
}

- (BOOL) hasKerning {
    return _hasKerning;
}

- (BOOL) getASCIIGlyphs: (O2Glyph *) glyphs
          forCharacters: (const unichar *) characters
                 length: (NSUInteger) length
{
    if (length == 0)
        return YES;
    if (glyphs == NULL || characters == NULL)
        return NO;

    int ready = __atomic_load_n(&_asciiGlyphsReady, __ATOMIC_ACQUIRE);
    if (ready < 0)
        return NO;

    for (NSUInteger i = 0; i < length; i++) {
        if (characters[i] >= 128)
            return NO;
    }

    if (ready == 0) {
        @synchronized(self) {
            ready = _asciiGlyphsReady;
            if (ready == 0) {
                if (_face == NULL || _face->charmap == NULL ||
                    _face->charmap->encoding != FT_ENCODING_UNICODE) {
                    __atomic_store_n(&_asciiGlyphsReady, -1, __ATOMIC_RELEASE);
                    return NO;
                }
                for (FT_ULong c = 0; c < 128; c++) {
                    FT_UInt g = [self glyphForCodePoint: c];
                    _asciiGlyphs[c] = g <= UINT16_MAX ? (O2Glyph) g : 0;
                }
                ready = 1;
                __atomic_store_n(&_asciiGlyphsReady, 1, __ATOMIC_RELEASE);
            }
        }
        if (ready < 0)
            return NO;
    }

    for (NSUInteger i = 0; i < length; i++) {
        glyphs[i] = _asciiGlyphs[characters[i]];
    }
    return YES;
}

- (BOOL) getGlyphAdvances: (int *) advances
                forGlyphs: (const O2Glyph *) glyphs
                    count: (size_t) count
{
    if (count == 0)
        return YES;
    if (advances == NULL || glyphs == NULL)
        return NO;

    const uint32_t sentinel = 0x80000000u;
    uint32_t *table = __atomic_load_n(&_lazyAdvances, __ATOMIC_ACQUIRE);
    if (table != NULL) {
        BOOL missed = NO;
        for (size_t i = 0; i < count; i++) {
            O2Glyph glyph = glyphs[i];
            if (glyph >= _numberOfGlyphs) {
                missed = YES;
                break;
            }
            uint32_t entry = __atomic_load_n(&table[glyph], __ATOMIC_RELAXED);
            if (entry == 0) {
                missed = YES;
                break;
            }
            advances[i] = (int) (int32_t) (entry ^ sentinel);
        }
        if (!missed)
            return YES;
    }

    @synchronized(self) {
        table = _lazyAdvances;
        if (table == NULL && _numberOfGlyphs > 0) {
            size_t tableCount = (size_t) _numberOfGlyphs > 65536
                    ? 65536
                    : (size_t) _numberOfGlyphs;
            table = calloc(tableCount, sizeof(uint32_t));
            if (table != NULL)
                __atomic_store_n(&_lazyAdvances, table, __ATOMIC_RELEASE);
        }
        for (size_t i = 0; i < count; i++) {
            O2Glyph glyph = glyphs[i];
            if (glyph >= _numberOfGlyphs) {
                NSLog(@"unknown glyph %d", glyph);
                advances[i] = 0;
                continue;
            }
            if (table != NULL) {
                uint32_t entry = __atomic_load_n(&table[glyph], __ATOMIC_RELAXED);
                if (entry != 0) {
                    advances[i] = (int) (int32_t) (entry ^ sentinel);
                    continue;
                }
            }
            FT_Fixed adv = 0;
            FT_Error err = (_face != NULL)
                    ? FT_Get_Advance(_face, glyph,
                                     FT_LOAD_NO_SCALE | FT_LOAD_NO_HINTING |
                                             FT_LOAD_IGNORE_TRANSFORM,
                                     &adv)
                    : FT_Err_Invalid_Face_Handle;
            if (err == FT_Err_Out_Of_Memory) {
                memset(advances, 0, count * sizeof(*advances));
                return NO;
            }
            int32_t val = err == 0 ? (int32_t) adv : 0;
            advances[i] = (int) val;
            if (table != NULL) {
                uint32_t packed = ((uint32_t) val) ^ sentinel;
                if (packed != 0)
                    __atomic_store_n(&table[glyph], packed, __ATOMIC_RELAXED);
            }
        }
    }
    return YES;
}

- (void) fetchAdvances {
    @synchronized(self) {
        if (_advances != NULL || _numberOfGlyphs <= 0)
            return;
        NSInteger *advances = NSZoneMalloc(NULL, sizeof(NSInteger) * (size_t) _numberOfGlyphs);
        if (advances == NULL)
            return;

        // Design-unit advances: unscaled and unhinted, so that scaling them to
        // any point size gives the exact fractional advance.
        for (NSInteger glyph = 0; glyph < _numberOfGlyphs; glyph++) {
            FT_Fixed adv = 0;
            FT_Error error = (_face != NULL)
                    ? FT_Get_Advance(_face, (FT_UInt) glyph,
                                     FT_LOAD_NO_SCALE | FT_LOAD_NO_HINTING |
                                             FT_LOAD_IGNORE_TRANSFORM,
                                     &adv)
                    : FT_Err_Invalid_Face_Handle;
            // Memory can be free again on the next call: publish nothing. Any other error is the
            // glyph's own (the face reads mapped or in-memory data) and would only repeat.
            if (error == FT_Err_Out_Of_Memory) {
                NSZoneFree(NULL, advances);
                return;
            }
            advances[glyph] = error == 0 ? (NSInteger) adv : 0;
        }
        // O2FontGetGlyphAdvances reads without the lock: publish only the filled table.
        __atomic_store_n(&_advances, advances, __ATOMIC_RELEASE);
    }
}

- (int) verticalAdvanceForGlyph: (O2Glyph) glyph {
    @synchronized(self) {
        // With FT_LOAD_VERTICAL_LAYOUT the vertical advance is in advance.y; FreeType
        // synthesizes one for a font without vhea/vmtx tables.
        if (FT_Load_Glyph(_face, glyph,
                          FT_LOAD_NO_SCALE | FT_LOAD_NO_HINTING |
                                  FT_LOAD_IGNORE_TRANSFORM |
                                  FT_LOAD_VERTICAL_LAYOUT) != 0)
            return 0;
        return (int) _face->glyph->advance.y;
    }
}

- (O2Glyph) glyphWithGlyphName: (NSString *) name {
    @synchronized(self) {
        return FT_Get_Name_Index(_face, (char *) [name cString]);
    }
}

- (NSString *) copyGlyphNameForGlyph: (O2Glyph) glyph {
    @synchronized(self) {
        char initial[100];
        char *buffer = initial;
        FT_UInt capacity = sizeof(initial);
        NSString *result = nil;
        for (;;) {
            if (FT_Get_Glyph_Name(_face, glyph, buffer, capacity) != 0)
                break;
            char *end = memchr(buffer, 0, capacity);
            if (!end) break;
            if ((size_t)(end - buffer) < capacity - 1) {
                result = [[NSString alloc] initWithUTF8String:buffer];
                break;
            }
            if (capacity > UINT_MAX / 2 || capacity > SIZE_MAX / 2 ||
                capacity > PTRDIFF_MAX / 2)
                break;
            char *grown = malloc((size_t)capacity * 2);
            if (!grown) break;
            if (buffer != initial) free(buffer);
            buffer = grown;
            capacity *= 2;
        }
        if (buffer != initial) free(buffer);
        return result;
    }
}

// The font's layout applies no feature substitutions, so the tabular figures of the system font are taken by their
// glyph names.
- (FT_UInt) glyphForCodePoint: (FT_ULong) code {
    static const char *const tabular[] = {"zero.tf", "one.tf", "two.tf",   "three.tf", "four.tf",
                                          "five.tf", "six.tf", "seven.tf", "eight.tf", "nine.tf"};
    if (_tabularDigits && code >= '0' && code <= '9') {
        FT_UInt glyph = FT_Get_Name_Index(_face, (FT_String *) tabular[code - '0']);
        if (glyph != 0)
            return glyph;
    }
    return FT_Get_Char_Index(_face, code);
}

- (void) getGlyphs: (O2Glyph *) glyphs
        forCodePoints: (uint16_t *) codes
               length: (NSInteger) length
{
    if (length <= 0)
        return;
    if ([self getASCIIGlyphs: glyphs forCharacters: (const unichar *) codes length: (NSUInteger) length])
        return;
    @synchronized(self) {
        if (_face == NULL) {
            memset(glyphs, 0, (size_t) length * sizeof(*glyphs));
            return;
        }
        for (NSInteger i = 0; i < length; i++) {
            FT_UInt g = [self glyphForCodePoint: codes[i]];
            glyphs[i] = g <= UINT16_MAX ? (O2Glyph) g : 0;
        }
    }
}

- (O2Encoding *) unicode_createEncodingForTextEncoding:
        (O2TextEncoding) encoding
{
    unichar unicode[256];
    O2Glyph glyphs[256];

    switch (encoding) {
    case kO2EncodingFontSpecific:
    case kO2EncodingMacRoman:
        if (_macRomanEncoding == nil) {
            O2EncodingGetMacRomanUnicode(unicode);
            [self getGlyphs: glyphs forCodePoints: unicode length: 256];
            _macRomanEncoding = [[O2Encoding alloc] initWithGlyphs: glyphs
                                                           unicode: unicode];
        }
        return [_macRomanEncoding retain];

    case kO2EncodingMacExpert:
        if (_macExpertEncoding == nil) {
            O2EncodingGetMacExpertUnicode(unicode);
            [self getGlyphs: glyphs forCodePoints: unicode length: 256];
            _macExpertEncoding = [[O2Encoding alloc] initWithGlyphs: glyphs
                                                            unicode: unicode];
        }
        return [_macExpertEncoding retain];

    case kO2EncodingWinAnsi:
        if (_winAnsiEncoding == nil) {
            O2EncodingGetWinAnsiUnicode(unicode);
            [self getGlyphs: glyphs forCodePoints: unicode length: 256];
            _winAnsiEncoding = [[O2Encoding alloc] initWithGlyphs: glyphs
                                                          unicode: unicode];
        }
        return [_winAnsiEncoding retain];

    default:
        return nil;
    }
    return nil;
}

- (O2Encoding *) MacRoman_createEncodingForTextEncoding:
        (O2TextEncoding) encoding
{

    uint16_t codes[256];
    O2Glyph glyphs[256];
    unichar unicode[256];

    if (_macRomanEncoding == nil) {

        if (encoding != kO2EncodingMacRoman &&
            encoding != kO2EncodingFontSpecific) {
            NSLog(@"font encoding is MacRoman, requesting encoding %d failed",
                  encoding);
        }

        for (int i = 0; i < 256; i++) {
            codes[i] = i;
        }

        [self getGlyphs: glyphs forCodePoints: codes length: 256];

        O2EncodingGetMacExpertUnicode(unicode);

        _macRomanEncoding = [[O2Encoding alloc] initWithGlyphs: glyphs
                                                       unicode: unicode];
    }

    return [_macRomanEncoding retain];
}

- (O2Encoding *) createEncodingForTextEncoding: (O2TextEncoding) encoding {
    if (_ftEncoding == FT_ENCODING_APPLE_ROMAN) {
        return [self MacRoman_createEncodingForTextEncoding: encoding];
    }

    return [self unicode_createEncodingForTextEncoding: encoding];
}

/* Cache entries are keyed by everything that determines the rendered bitmap:
 * the glyph, the 26.6 pixel size handed to FT_Set_Char_Size, the glyph matrix,
 * the render options, the smoothing level and the subpixel offset. Glyphs are
 * loaded unhinted: macOS positions and sizes text exactly, and does not snap
 * outlines to the pixel grid. */
#define O2FONT_GLYPH_LOAD_FLAGS (FT_LOAD_NO_HINTING)

typedef struct {
    uint32_t glyph;
    uint32_t size64;
    uint32_t options;
    uint32_t smoothing;
    uint32_t subpixelIndex;
    uint32_t subpixelSteps;
    FT_Fixed xx, xy, yx, yy;
} O2FreeTypeGlyphKey;

typedef struct {
    O2FreeTypeGlyphKey key;
    uint64_t hash;
    O2FreeTypeCachedGlyph *value;
} O2FreeTypeGlyphCacheEntry;

struct O2FreeTypeGlyphCache {
    O2FreeTypeGlyphCacheEntry *entries;
    size_t capacity;
    size_t count;
};

static inline uint64_t glyphHashMix(uint64_t h, uint64_t v) {
    h ^= v;
    h ^= h >> 30;
    h *= 0xbf58476d1ce4e5b9ULL;
    h ^= h >> 27;
    h *= 0x94d049bb133111ebULL;
    h ^= h >> 31;
    return h;
}

static uint64_t glyphKeyHash(const O2FreeTypeGlyphKey *k) {
    uint64_t h = 0x9e3779b97f4a7c15ULL;
    h = glyphHashMix(h, ((uint64_t) k->glyph << 32) | k->size64);
    h = glyphHashMix(h, ((uint64_t) k->options << 32) | k->smoothing);
    h = glyphHashMix(h, ((uint64_t) k->subpixelIndex << 32) | k->subpixelSteps);
    h = glyphHashMix(h, (uint64_t) k->xx);
    h = glyphHashMix(h, (uint64_t) k->xy);
    h = glyphHashMix(h, (uint64_t) k->yx);
    h = glyphHashMix(h, (uint64_t) k->yy);
    return h;
}

static inline BOOL glyphKeysEqual(const O2FreeTypeGlyphKey *a,
                                  const O2FreeTypeGlyphKey *b)
{
    return a->glyph == b->glyph &&
           a->size64 == b->size64 &&
           a->options == b->options &&
           a->smoothing == b->smoothing &&
           a->subpixelIndex == b->subpixelIndex &&
           a->subpixelSteps == b->subpixelSteps &&
           a->xx == b->xx && a->xy == b->xy &&
           a->yx == b->yx && a->yy == b->yy;
}

static O2FreeTypeCachedGlyph *glyphCacheLookup(const O2FreeTypeGlyphCache *cache,
                                               const O2FreeTypeGlyphKey *key,
                                               uint64_t hash)
{
    if (cache == NULL || cache->capacity == 0)
        return nil;
    size_t mask = cache->capacity - 1;
    size_t idx = (size_t) hash & mask;
    for (;;) {
        const O2FreeTypeGlyphCacheEntry *e = &cache->entries[idx];
        if (e->value == nil)
            return nil;
        if (e->hash == hash && glyphKeysEqual(&e->key, key))
            return e->value;
        idx = (idx + 1) & mask;
    }
}

static void glyphCacheClear(O2FreeTypeGlyphCache *cache) {
    if (cache == NULL || cache->entries == NULL)
        return;
    for (size_t i = 0; i < cache->capacity; i++) {
        if (cache->entries[i].value != nil) {
            [cache->entries[i].value release];
            cache->entries[i].value = nil;
        }
    }
    cache->count = 0;
}

static void glyphCacheFree(O2FreeTypeGlyphCache *cache) {
    if (cache == NULL)
        return;
    glyphCacheClear(cache);
    free(cache->entries);
    free(cache);
}

static BOOL glyphCacheEnsureCapacity(O2FreeTypeGlyphCache **cachePtr) {
    O2FreeTypeGlyphCache *cache = *cachePtr;
    if (cache == NULL) {
        cache = calloc(1, sizeof(*cache));
        if (cache == NULL)
            return NO;
        *cachePtr = cache;
    }
    if (cache->capacity != 0 && (cache->count + 1) * 2 <= cache->capacity)
        return YES;

    size_t newCap = cache->capacity == 0 ? 256 : cache->capacity * 2;
    O2FreeTypeGlyphCacheEntry *newEntries = calloc(newCap, sizeof(*newEntries));
    if (newEntries == NULL)
        return NO;

    size_t mask = newCap - 1;
    for (size_t i = 0; i < cache->capacity; i++) {
        O2FreeTypeGlyphCacheEntry *old = &cache->entries[i];
        if (old->value == nil)
            continue;
        size_t idx = (size_t) old->hash & mask;
        while (newEntries[idx].value != nil)
            idx = (idx + 1) & mask;
        newEntries[idx] = *old;
    }
    free(cache->entries);
    cache->entries = newEntries;
    cache->capacity = newCap;
    return YES;
}

static BOOL glyphCacheInsert(O2FreeTypeGlyphCache **cachePtr,
                             const O2FreeTypeGlyphKey *key,
                             uint64_t hash,
                             O2FreeTypeCachedGlyph *retainedValue)
{
    if (!glyphCacheEnsureCapacity(cachePtr))
        return NO;
    O2FreeTypeGlyphCache *cache = *cachePtr;
    size_t mask = cache->capacity - 1;
    size_t idx = (size_t) hash & mask;
    for (;;) {
        O2FreeTypeGlyphCacheEntry *e = &cache->entries[idx];
        if (e->value == nil) {
            e->key = *key;
            e->hash = hash;
            e->value = retainedValue;
            cache->count++;
            return YES;
        }
        if (e->hash == hash && glyphKeysEqual(&e->key, key)) {
            [e->value release];
            e->value = retainedValue;
            return YES;
        }
        idx = (idx + 1) & mask;
    }
}

NSUInteger O2FreeTypeSubpixelSteps(BOOL quantized) {
    // A quantized position is one of four offsets, as on macOS.
    return quantized ? 4 : 16;
}

O2FreeTypeCachedGlyph *O2FontFreeTypeRasterizeGlyphLocked(
        O2Font_freetype *self, O2Glyph glyph, O2Float pointSize,
        const O2FreeTypeGlyphMatrix *matrix, unsigned options,
        unsigned smoothing, unsigned subpixelIndex, unsigned subpixelSteps,
        BOOL *outOwned)
{
    *outOwned = NO;
    if (self == nil || self->_face == NULL || !(pointSize > 0 && isfinite(pointSize)) || subpixelSteps == 0) {
        return nil;
    }

    BOOL antialiased = (options & O2FreeTypeGlyphAntialiased) != 0;
    if (!antialiased) {
        smoothing = 0;
    }

    /* The size is set here, under the font lock, so a hit or a miss never
     * depends on what size the face was left at by metric queries. */
    O2Float size64 = pointSize * 64;
    BOOL cacheable = size64 < (O2Float)(1 << 24);
    O2FreeTypeGlyphKey keyValue;
    uint64_t keyHash = 0;

    if (cacheable) {
        keyValue.glyph = glyph;
        keyValue.size64 = (uint32_t)(long) size64;
        keyValue.options = options;
        keyValue.smoothing = smoothing;
        keyValue.subpixelIndex = subpixelIndex;
        keyValue.subpixelSteps = subpixelSteps;
        keyValue.xx = matrix != NULL ? matrix->xx : 0x10000;
        keyValue.xy = matrix != NULL ? matrix->xy : 0;
        keyValue.yx = matrix != NULL ? matrix->yx : 0;
        keyValue.yy = matrix != NULL ? matrix->yy : 0x10000;
        keyHash = glyphKeyHash(&keyValue);

        O2FreeTypeCachedGlyph *hit = glyphCacheLookup(self->_glyphCache, &keyValue, keyHash);
        if (hit != nil) {
            return hit;
        }
    }

    if (FT_Set_Char_Size(self->_face, 0, (long) size64, 72.0, 72.0) != 0) {
        return nil;
    }

    FT_Matrix ftMatrix = {
        matrix != NULL ? matrix->xx : 0x10000, matrix != NULL ? matrix->xy : 0,
        matrix != NULL ? matrix->yx : 0, matrix != NULL ? matrix->yy : 0x10000
    };
    // The pen's fractional x as a 26.6 offset applied to the outline.
    FT_Vector delta = { (FT_Pos)(subpixelIndex * 64 / subpixelSteps), 0 };
    FT_Set_Transform(self->_face, &ftMatrix, &delta);

    // A one-bit glyph is hinted for one bit. Unhinted, a stroke thinner than a
    // pixel that falls between pixel centres is not drawn, such as the crossbar
    // of a small "t", which macOS draws
    FT_Int32 loadFlags = (antialiased ? O2FONT_GLYPH_LOAD_FLAGS
                                      : FT_LOAD_TARGET_MONO) |
                         (FT_IS_SCALABLE(self->_face) ? FT_LOAD_NO_BITMAP : 0);
    FT_Error error = FT_Load_Glyph(self->_face, glyph, loadFlags);
    if (error == 0 && smoothing > 0 &&
        self->_face->glyph->format == FT_GLYPH_FORMAT_OUTLINE) {
        // Widen the outline, keeping it centred on the original across.
        FT_Pos strength = (FT_Pos) lround(
                O2FONT_SMOOTHING_WIDENING * (smoothing / 2.0) * pointSize * 64);
        FT_Outline_Embolden(&self->_face->glyph->outline, strength);
        // QUIRK: smoothed glyphs grow upwards only, nothing is added below the baseline. Not documented. Evidence:
        // black-box observation of bitmap contexts on macOS 26.7.3 (tier 2): the rows of the same font at 13 and 32
        // points with and without smoothing. Test: tests/coregraphics-font-smoothing-baseline.m.
        FT_Outline_Translate(&self->_face->glyph->outline, -strength / 2, 0);
    }
    if (error == 0) {
        error = FT_Render_Glyph(self->_face->glyph,
                                antialiased ? FT_RENDER_MODE_NORMAL
                                            : FT_RENDER_MODE_MONO);
    }
    FT_Set_Transform(self->_face, NULL, NULL);
    if (error != 0) {
        return nil;
    }

    FT_GlyphSlot slot = self->_face->glyph;
    O2FreeTypeCachedGlyph *cached = [[O2FreeTypeCachedGlyph alloc]
            initWithBitmap: &slot->bitmap
                      left: slot->bitmap_left
                       top: slot->bitmap_top
                   advance: slot->advance.x];
    if (cached == nil) {
        return nil;
    }

    if (!cacheable) {
        *outOwned = YES;
        return cached;
    }

    NSUInteger bytes = (NSUInteger) cached->bitmap.rows *
                       (NSUInteger) cached->bitmap.width;

    if (bytes > O2FONT_GLYPH_CACHE_BYTES_LIMIT) {
        *outOwned = YES;
        return cached; /* too large to be worth keeping */
    }

    /* Bounded by entry count and by bytes; the whole cache is dropped
     * when either limit would be exceeded. Entries handed out earlier
     * stay valid because they are retained by their callers. */
    if (self->_glyphCache != NULL &&
        (self->_glyphCache->count >= O2FONT_GLYPH_CACHE_LIMIT ||
         self->_glyphCacheBytes + bytes > O2FONT_GLYPH_CACHE_BYTES_LIMIT)) {
        glyphCacheClear(self->_glyphCache);
        self->_glyphCacheBytes = 0;
    }

    if (!glyphCacheInsert(&self->_glyphCache, &keyValue, keyHash, cached)) {
        *outOwned = YES;
        return cached;
    }
    self->_glyphCacheBytes += bytes;
    return cached;
}

- (O2FreeTypeCachedGlyph *) rasterizeGlyph: (O2Glyph) glyph
                                  pointSize: (O2Float) pointSize
                                     matrix: (const O2FreeTypeGlyphMatrix *) matrix
                                    options: (unsigned) options
                                  smoothing: (unsigned) smoothing
                              subpixelIndex: (unsigned) subpixelIndex
                              subpixelSteps: (unsigned) subpixelSteps
{
    @synchronized(self) {
        BOOL owned = NO;
        O2FreeTypeCachedGlyph *hit = O2FontFreeTypeRasterizeGlyphLocked(
                self, glyph, pointSize, matrix, options, smoothing,
                subpixelIndex, subpixelSteps, &owned);
        if (hit == nil)
            return nil;
        return owned ? [hit autorelease] : [[hit retain] autorelease];
    }
}

@end

@implementation O2FreeTypeColorGlyph

- (void) dealloc {
    O2ImageRelease(image);
    [super dealloc];
}

@end

@implementation O2FreeTypeCachedGlyph

- (instancetype) initWithBitmap: (const FT_Bitmap *) srcBitmap
                            left: (NSInteger) left
                             top: (NSInteger) top
                         advance: (FT_Pos) advance
{
    if (srcBitmap == NULL || srcBitmap->width > (unsigned int)INT_MAX) {
        [self release];
        return nil;
    }

    bitmap.rows = srcBitmap->rows;
    bitmap.width = srcBitmap->width;
    bitmap.pitch = (int)srcBitmap->width;
    bitmap.num_grays = 256;
    bitmap.pixel_mode = FT_PIXEL_MODE_GRAY;
    bitmap.palette_mode = 0;
    bitmap.palette = NULL;
    bitmap.buffer = NULL;

    self->left = left;
    self->top = top;
    self->advance = advance;

    if (bitmap.rows > 0 && bitmap.width > 0) {
        if (srcBitmap->buffer == NULL ||
            (srcBitmap->pixel_mode != FT_PIXEL_MODE_MONO &&
             srcBitmap->pixel_mode != FT_PIXEL_MODE_GRAY)) {
            [self release];
            return nil;
        }
        size_t stride = srcBitmap->pitch < 0
                ? (size_t)(0u - (unsigned int)srcBitmap->pitch)
                : (size_t)srcBitmap->pitch;
        size_t minRowBytes = srcBitmap->pixel_mode == FT_PIXEL_MODE_MONO
                ? ((size_t)bitmap.width + 7) / 8
                : (size_t)bitmap.width;
        if (stride < minRowBytes ||
            (size_t)bitmap.rows > SIZE_MAX / (size_t)bitmap.width ||
            (size_t)(bitmap.rows - 1) > SIZE_MAX / stride) {
            [self release];
            return nil;
        }
        size_t bytes = (size_t)bitmap.rows * (size_t)bitmap.width;
        unsigned char *data = NSZoneMalloc(NULL, bytes);
        if (data == NULL) {
            [self release];
            return nil;
        }

        for (unsigned int row = 0; row < bitmap.rows; row++) {
            // The pitch is the offset to the next row for either sign, buffer being the first row.
            const unsigned char *srcRow = srcBitmap->buffer + (ptrdiff_t)row * srcBitmap->pitch;
            unsigned char *dstRow = data + (size_t)row * bitmap.width;

            if (srcBitmap->pixel_mode == FT_PIXEL_MODE_MONO) {
                // One bit per pixel, most significant bit first: aliased
                // coverage is either 0 or 255.
                for (unsigned int x = 0; x < bitmap.width; x++) {
                    dstRow[x] = (srcRow[x >> 3] & (0x80 >> (x & 7))) ? 255 : 0;
                }
            } else {
                memcpy(dstRow, srcRow, bitmap.width);
            }
        }

        bitmap.buffer = data;
    }

    return self;
}

- (void) dealloc {
    if (bitmap.buffer != NULL) {
        NSZoneFree(NULL, bitmap.buffer);
    }
    [super dealloc];
}

@end
#endif
