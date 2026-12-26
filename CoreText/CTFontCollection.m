#import <CoreText/CTFontCollection.h>
#import <CoreText/CTFontDescriptor.h>
#import <Foundation/Foundation.h>
#import <Onyx2D/O2Font_freetype.h>
#include <math.h>

const CFStringRef kCTFontCollectionRemoveDuplicatesOption =
        CFSTR("NSCTFontCollectionRemoveDuplicatesOption");
// Accepted and without effect: every installed font is enabled.
const CFStringRef kCTFontCollectionIncludeDisabledFontsOption =
        CFSTR("NSCTFontCollectionIncludeDisabledFontsOption");

// A collection keeps the query descriptors it was made from; matching runs
// each query against the installed fonts when it is asked for.
@interface KTFontCollection : NSObject <NSCopying> {
    NSArray *_queries;
    NSDictionary *_options;
    NSArray *_exclusions;
}
- initWithQueries: (NSArray *) queries options: (NSDictionary *) options;
- (NSArray *) queries;
- (NSDictionary *) options;
- (NSArray *) exclusions;
- (void) setQueries: (NSArray *) queries;
- (void) setExclusions: (NSArray *) exclusions;
@end

@implementation KTFontCollection

- initWithQueries: (NSArray *) queries options: (NSDictionary *) options {
    self = [super init];
    if (self == nil)
        return nil;
    _queries = [queries copy];
    _options = [options copy];
    return self;
}

- (void) dealloc {
    [_queries release];
    [_options release];
    [_exclusions release];
    [super dealloc];
}

- (CFTypeID) _cfTypeID {
    return CTFontCollectionGetTypeID();
}

- copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (NSArray *) queries {
    return _queries;
}

- (NSDictionary *) options {
    return _options;
}

- (NSArray *) exclusions {
    return _exclusions;
}

- (void) setQueries: (NSArray *) queries {
    NSArray *copy = [queries copy];
    [_queries release];
    _queries = copy;
}

- (void) setExclusions: (NSArray *) exclusions {
    NSArray *copy = [exclusions copy];
    [_exclusions release];
    _exclusions = copy;
}

@end

static BOOL optionIsSet(NSDictionary *options, CFStringRef key) {
    id value = [options objectForKey: (NSString *) key];
    return [value respondsToSelector: @selector(boolValue)] && [value boolValue];
}

CFTypeID CTFontCollectionGetTypeID(void) {
    return (CFTypeID) [KTFontCollection self];
}

CTFontCollectionRef CTFontCollectionCreateFromAvailableFonts(CFDictionaryRef options)
{
    // Without query descriptors, matching lists every installed face.
    return (CTFontCollectionRef) [[KTFontCollection alloc]
            initWithQueries: nil
                    options: (NSDictionary *) options];
}

CTFontCollectionRef CTFontCollectionCreateWithFontDescriptors(CFArrayRef _Nullable queryDescriptors,
                                                              CFDictionaryRef _Nullable options)
{
    // A collection made from no descriptors is empty, not "all fonts".
    NSArray *queries = queryDescriptors ? (NSArray *) queryDescriptors : [NSArray array];
    return (CTFontCollectionRef) [[KTFontCollection alloc]
            initWithQueries: queries
                    options: (NSDictionary *) options];
}

CTFontCollectionRef CTFontCollectionCreateCopyWithFontDescriptors(CTFontCollectionRef original,
                                                                  CFArrayRef _Nullable queryDescriptors,
                                                                  CFDictionaryRef _Nullable options)
{
    if (original == NULL)
        return NULL;
    KTFontCollection *collection = (KTFontCollection *) original;
    NSMutableArray *queries = [NSMutableArray array];
    if ([collection queries] != nil)
        [queries addObjectsFromArray: [collection queries]];
    if (queryDescriptors != NULL)
        [queries addObjectsFromArray: (NSArray *) queryDescriptors];
    if (options == NULL)
        options = (CFDictionaryRef) [collection options];
    return CTFontCollectionCreateWithFontDescriptors((CFArrayRef) queries, options);
}

static CFArrayRef createMatches(KTFontCollection *object, NSDictionary *options)
{
    NSArray *queries = [object queries];
    if (queries == nil) {
        CTFontDescriptorRef all = CTFontDescriptorCreateWithAttributes(
                (CFDictionaryRef) [NSDictionary dictionary]);
        queries = [NSArray arrayWithObject: (id) all];
        CFRelease(all);
    }

    // A face that several queries match is reported for each of them. With
    // kCTFontCollectionRemoveDuplicatesOption, faces with the same
    // PostScript name are reported once.
    BOOL removeDuplicates =
            optionIsSet(options, kCTFontCollectionRemoveDuplicatesOption);
    NSMutableArray *matches = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id query in queries) {
        CFArrayRef found = CTFontDescriptorCreateMatchingFontDescriptors(
                (CTFontDescriptorRef) query, NULL);
        if (found == NULL)
            continue;
        for (id match in (NSArray *) found) {
            id key = match;
            if (removeDuplicates) {
                CFTypeRef name = CTFontDescriptorCopyAttribute(
                        (CTFontDescriptorRef) match, kCTFontNameAttribute);
                if (name != NULL)
                    key = [(id) name autorelease];
            }
            if (removeDuplicates && [seen containsObject: key])
                continue;
            [seen addObject: key];
            [matches addObject: match];
        }
        CFRelease(found);
    }

    // Faces matched by an exclusion descriptor are left out.
    for (id exclusion in [object exclusions]) {
        CFArrayRef excluded = CTFontDescriptorCreateMatchingFontDescriptors(
                (CTFontDescriptorRef) exclusion, NULL);
        if (excluded == NULL)
            continue;
        [matches removeObjectsInArray: (NSArray *) excluded];
        CFRelease(excluded);
    }

    if ([matches count] == 0)
        return NULL;
    return (CFArrayRef) [matches copy];
}

CFArrayRef _Nullable CTFontCollectionCreateMatchingFontDescriptors(CTFontCollectionRef collection)
{
    if (collection == NULL)
        return NULL;
    KTFontCollection *object = (KTFontCollection *) collection;
    return createMatches(object, [object options]);
}

CFArrayRef _Nullable CTFontCollectionCreateMatchingFontDescriptorsWithOptions(CTFontCollectionRef collection,
                                                                             CFDictionaryRef _Nullable options)
{
    if (collection == NULL)
        return NULL;
    KTFontCollection *object = (KTFontCollection *) collection;
    // GUESS: non-NULL options replace the creation options rather than add to them.
    return createMatches(object, options != NULL ? (NSDictionary *) options : [object options]);
}

CFArrayRef CTFontCollectionCreateMatchingFontDescriptorsForFamily(CTFontCollectionRef collection,
                                                                 CFStringRef familyName,
                                                                 CFDictionaryRef options)
{
    if (collection == NULL || familyName == NULL)
        return NULL;
    // GUESS: the options are taken as in CTFontCollectionCreateMatchingFontDescriptorsWithOptions.
    CFArrayRef all = CTFontCollectionCreateMatchingFontDescriptorsWithOptions(collection, options);
    if (all == NULL)
        return NULL;

    NSMutableArray *matches = [NSMutableArray array];
    for (id match in (NSArray *) all) {
        CFTypeRef family = CTFontDescriptorCopyAttribute(
                (CTFontDescriptorRef) match, kCTFontFamilyNameAttribute);
        if (family != NULL && CFEqual(family, familyName))
            [matches addObject: match];
        if (family != NULL)
            CFRelease(family);
    }

    // The families every macOS provides (Times, Helvetica, ...) are answered
    // by the installed family that stands in for them, as the descriptor
    // queries do.
    if ([matches count] == 0) {
        NSString *installedFamily =
                O2FontCopyInstalledFamilyForStandardFamily((NSString *) familyName);
        if (installedFamily != nil) {
            for (id match in (NSArray *) all) {
                CFTypeRef family = CTFontDescriptorCopyAttribute(
                        (CTFontDescriptorRef) match, kCTFontFamilyNameAttribute);
                if (family != NULL && CFEqual(family, installedFamily))
                    [matches addObject: match];
                if (family != NULL)
                    CFRelease(family);
            }
        }
        [installedFamily release];
    }
    CFRelease(all);

    if ([matches count] == 0)
        return NULL;
    return (CFArrayRef) [matches copy];
}

CTMutableFontCollectionRef CTFontCollectionCreateMutableCopy(CTFontCollectionRef original)
{
    if (original == NULL)
        return NULL;
    KTFontCollection *source = (KTFontCollection *) original;
    KTFontCollection *copy = [[KTFontCollection alloc] initWithQueries: [source queries]
                                                               options: [source options]];
    [copy setExclusions: [source exclusions]];
    return (CTMutableFontCollectionRef) copy;
}

CFArrayRef CTFontCollectionCopyQueryDescriptors(CTFontCollectionRef collection)
{
    if (collection == NULL)
        return NULL;
    NSArray *queries = [(KTFontCollection *) collection queries];
    return queries != nil ? (CFArrayRef) [queries copy] : NULL;
}

void CTFontCollectionSetQueryDescriptors(CTMutableFontCollectionRef collection,
                                         CFArrayRef descriptors)
{
    if (collection == NULL)
        return;
    // No descriptors means the collection lists every installed face.
    [(KTFontCollection *) collection setQueries: (NSArray *) descriptors];
}

CFArrayRef CTFontCollectionCopyExclusionDescriptors(CTFontCollectionRef collection)
{
    if (collection == NULL)
        return NULL;
    NSArray *exclusions = [(KTFontCollection *) collection exclusions];
    return exclusions != nil ? (CFArrayRef) [exclusions copy] : NULL;
}

void CTFontCollectionSetExclusionDescriptors(CTMutableFontCollectionRef collection,
                                             CFArrayRef descriptors)
{
    if (collection == NULL)
        return;
    [(KTFontCollection *) collection setExclusions: (NSArray *) descriptors];
}

struct sortCallback {
    CTFontCollectionSortDescriptorsCallback function;
    void *refCon;
};

static NSInteger compareWithSortCallback(id first, id second, void *context)
{
    struct sortCallback *callback = context;
    return (NSInteger) callback->function((CTFontDescriptorRef) first, (CTFontDescriptorRef) second, callback->refCon);
}

CFArrayRef CTFontCollectionCreateMatchingFontDescriptorsSortedWithCallback(
        CTFontCollectionRef collection, CTFontCollectionSortDescriptorsCallback sortCallback,
        void *refCon)
{
    CFArrayRef matches = CTFontCollectionCreateMatchingFontDescriptors(collection);
    if (matches == NULL || sortCallback == NULL)
        return matches;
    struct sortCallback callback = { sortCallback, refCon };
    NSArray *sorted = [(NSArray *) matches sortedArrayUsingFunction: compareWithSortCallback context: &callback];
    CFRelease(matches);
    return (CFArrayRef) [sorted copy];
}

// The order of macOS: by family; in a family the normal width, the regular weight and the upright face come first,
// and the other weights follow from light to heavy.
static NSComparisonResult compareForStandardSort(id first, id second)
{
    id faces[] = { first, second };
    NSString *families[2];
    double keys[2][4];

    for (int i = 0; i < 2; i++) {
        CTFontDescriptorRef face = (CTFontDescriptorRef) faces[i];
        NSDictionary *traits = [(NSDictionary *) CTFontDescriptorCopyAttribute(face, kCTFontTraitsAttribute) autorelease];
        double weight = [[traits objectForKey: (NSString *) kCTFontWeightTrait] doubleValue];
        families[i] = [(NSString *) CTFontDescriptorCopyAttribute(face, kCTFontFamilyNameAttribute) autorelease];
        keys[i][0] = fabs([[traits objectForKey: (NSString *) kCTFontWidthTrait] doubleValue]);
        keys[i][1] = weight != 0;
        keys[i][2] = weight;
        keys[i][3] = (CTFontDescriptorGetSymbolicTraits(face) & kCTFontTraitItalic) != 0;
    }
    NSComparisonResult order = [families[0] ? families[0] : @"" caseInsensitiveCompare: families[1] ? families[1] : @""];
    for (int i = 0; order == NSOrderedSame && i < 4; i++)
        if (keys[0][i] != keys[1][i])
            order = keys[0][i] < keys[1][i] ? NSOrderedAscending : NSOrderedDescending;
    return order;
}

CFArrayRef CTFontCollectionCopyFontAttribute(CTFontCollectionRef collection, CFStringRef attributeName,
                                             CTFontCollectionCopyOptions options)
{
    if (collection == NULL)
        return NULL;
    NSArray *matches = [(NSArray *) CTFontCollectionCreateMatchingFontDescriptors(collection) autorelease];
    BOOL unique = (options & kCTFontCollectionCopyUnique) != 0;
    // As on macOS, the size of a query is not an attribute of the fonts in the collection.
    BOOL isSize = attributeName != NULL && CFEqual(attributeName, kCTFontSizeAttribute);
    NSMutableArray *values = [[NSMutableArray alloc] init];
    NSMutableSet *seen = [NSMutableSet set];

    if (options & kCTFontCollectionCopyStandardSort)
        matches = [matches sortedArrayWithOptions: NSSortStable usingComparator: ^NSComparisonResult(id a, id b) {
            return compareForStandardSort(a, b);
        }];
    for (id match in matches) {
        id value = isSize ? nil : [(id) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) match, attributeName) autorelease];
        if (value == nil) {
            // Any option drops the missing values.
            if (options == kCTFontCollectionCopyDefaultOptions)
                [values addObject: [NSNull null]];
            continue;
        }
        if (unique && [seen containsObject: value])
            continue;
        if (unique)
            [seen addObject: value];
        [values addObject: value];
    }
    return (CFArrayRef) values;
}
