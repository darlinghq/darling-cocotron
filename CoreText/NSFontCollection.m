/*
 This file is part of Darling.

 Copyright (C) 2024 Darling developers

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <AppKit/NSFontCollection.h>
#import <CoreText/CTFontCollection.h>
#import <CoreText/CTFontDescriptor.h>
#import "KTFontDescriptor.h"
#include <dispatch/dispatch.h>
#include <pthread.h>

// The collections are built on CTFontCollection, which holds the query and exclusion descriptors
// and runs the matching against the installed fonts. This class adds the Foundation-typed API,
// the locale collection and the named-collection registry. The classes are in CoreText, as on macOS; AppKit's clients
// reach them through its re-export of ApplicationServices, which re-exports CoreText.
//
// The string values of the option keys, the notification and its user info keys and actions, and the registry
// behaviour below are what the public constants and calls give on macOS 26.7.3 and 10.14.4 (identical on both,
// tier 2 black-box observation); the documentation names the constants but not their values. Where a choice
// beyond that remains it carries a GUESS comment.
// Test: tests/appkit-font-collection.m

NSFontCollectionMatchingOptionKey const NSFontCollectionIncludeDisabledFontsOption = @"NSCTFontCollectionIncludeDisabledFontsOption";
NSFontCollectionMatchingOptionKey const NSFontCollectionRemoveDuplicatesOption = @"NSCTFontCollectionRemoveDuplicatesOption";
NSFontCollectionMatchingOptionKey const NSFontCollectionDisallowAutoActivationOption = @"NSCTFontCollectionDisallowAutoActivationOption";

// The values of the four standard names are the strings a real Mac printed for them
// (tests/coretext-font-collection-names.c, tier 2 evidence).
NSFontCollectionName const NSFontCollectionAllFonts = @"com.apple.AllFonts";
NSFontCollectionName const NSFontCollectionUser = @"com.apple.UserFonts";
NSFontCollectionName const NSFontCollectionFavorites = @"com.apple.Favorites";
NSFontCollectionName const NSFontCollectionRecentlyUsed = @"com.apple.Recents";

NSNotificationName const NSFontCollectionDidChangeNotification = @"NSFontCollectionDidChange";
NSFontCollectionUserInfoKey const NSFontCollectionActionKey = @"NSFontCollectionAction";
NSFontCollectionUserInfoKey const NSFontCollectionNameKey = @"NSFontCollectionName";
NSFontCollectionUserInfoKey const NSFontCollectionOldNameKey = @"NSFontCollectionOldName";
NSFontCollectionUserInfoKey const NSFontCollectionVisibilityKey = @"NSFontCollectionVisibility";
NSFontCollectionActionTypeKey const NSFontCollectionWasShown = @"NSFontCollectionWasShown";
NSFontCollectionActionTypeKey const NSFontCollectionWasHidden = @"NSFontCollectionWasHidden";
NSFontCollectionActionTypeKey const NSFontCollectionWasRenamed = @"NSFontCollectionWasRenamed";

static NSString *const QueriesCodingKey = @"NSFontCollectionQueryDescriptors";
static NSString *const ExclusionsCodingKey = @"NSFontCollectionExclusionDescriptors";

// ---- helpers over the CoreText layer --------------------------------------------------------

// NSFontDescriptor is AppKit's and is looked up at run time, so that this file does not link to AppKit. Only a
// class that CoreText can read back is used: a descriptor of another one would be read as having no attributes,
// and a query made of it would match every font. Without it the descriptor is a CoreText one.
static id descriptorWithAttributes(NSDictionary *attributes) {
    Class class = NSClassFromString(@"NSFontDescriptor");
    if ([class instancesRespondToSelector: @selector(_coreTextFontDescriptor)])
        return [class performSelector: @selector(fontDescriptorWithFontAttributes:) withObject: attributes];
    return [(id) CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attributes) autorelease];
}

// CoreText's own descriptors answer -fontAttributes only when AppKit is loaded.
static NSDictionary *attributesOf(id descriptor) {
    if ([descriptor isKindOfClass: [KTFontDescriptor class]])
        return [(NSDictionary *) CTFontDescriptorCopyAttributes((CTFontDescriptorRef) descriptor) autorelease];
    return [descriptor performSelector: @selector(fontAttributes)];
}

// The matches of CTFontCollection are CoreText descriptors; callers of this API get NSFontDescriptors when AppKit
// is loaded.
static NSArray *fontDescriptorsFromCoreText(NSArray *descriptors) {
    if (descriptors == nil)
        return nil;
    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [descriptors count]];
    for (id descriptor in descriptors) {
        NSDictionary *attributes = (NSDictionary *) CTFontDescriptorCopyAttributes((CTFontDescriptorRef) descriptor);
        [result addObject: descriptorWithAttributes(attributes)];
        [attributes release];
    }
    return result;
}

// Descriptors are equal when their attributes are (NSFontDescriptor has no -isEqual:).
static BOOL sameDescriptor(id first, id second) {
    return [attributesOf(first) isEqual: attributesOf(second)];
}

// A new CTFontCollection with the given queries, exclusions and CoreText options. Without queries it lists
// every installed font, which CTFontCollectionCreateWithFontDescriptors would make empty, so that
// case starts from the available fonts.
static id newCoreTextCollection(NSArray *queries, NSArray *exclusions, NSDictionary *options) {
    id collection;
    if (queries == nil)
        collection = (id) CTFontCollectionCreateFromAvailableFonts((CFDictionaryRef) options);
    else
        collection = (id) CTFontCollectionCreateWithFontDescriptors((CFArrayRef) queries, (CFDictionaryRef) options);
    if (exclusions != nil) {
        id mutable = (id) CTFontCollectionCreateMutableCopy((CTFontCollectionRef) collection);
        [collection release];
        CTFontCollectionSetExclusionDescriptors((CTMutableFontCollectionRef) mutable, (CFArrayRef) exclusions);
        collection = mutable;
    }
    return collection;
}

// ---- archiving ------------------------------------------------------------------------------

// The attribute values that are archived: property-list values, URLs and character sets, nested in
// arrays, sets and dictionaries. Other values (font matrices, cascade lists of descriptors) are left
// out of the archive when it is made, so that every archive can be decoded with this class set.
static NSSet *archivedClasses(void) {
    return [NSSet setWithObjects: [NSArray class], [NSSet class], [NSDictionary class], [NSString class],
                                  [NSNumber class], [NSURL class], [NSData class], [NSCharacterSet class], nil];
}

static BOOL isArchivedValue(id value) {
    if ([value isKindOfClass: [NSDictionary class]]) {
        for (id key in value)
            if (![key isKindOfClass: [NSString class]] || !isArchivedValue([value objectForKey: key]))
                return NO;
        return YES;
    }
    if ([value isKindOfClass: [NSArray class]] || [value isKindOfClass: [NSSet class]]) {
        for (id item in value)
            if (!isArchivedValue(item))
                return NO;
        return YES;
    }
    for (Class archived in archivedClasses())
        if ([value isKindOfClass: archived])
            return YES;
    return NO;
}

static NSArray *archivedAttributes(NSArray *descriptors) {
    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [descriptors count]];
    for (id descriptor in descriptors) {
        NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
        NSDictionary *all = attributesOf(descriptor);
        for (NSString *key in all)
            if (isArchivedValue([all objectForKey: key]))
                [attributes setObject: [all objectForKey: key] forKey: key];
        [result addObject: attributes];
    }
    return result;
}

// Decodes the descriptors archived under the key: *descriptors stays nil when the key is absent (no
// queries means all fonts, no exclusions means none). A value that is not an array of attribute
// dictionaries is not widened to that; the coder fails and NO comes back.
static BOOL decodeDescriptors(NSCoder *coder, NSString *key, NSArray **descriptors) {
    *descriptors = nil;
    if (![coder containsValueForKey: key])
        return YES;
    id value = [coder decodeObjectOfClasses: archivedClasses() forKey: key];
    NSMutableArray *decoded = [NSMutableArray array];
    BOOL valid = [value isKindOfClass: [NSArray class]];
    for (id item in valid ? value : nil) {
        valid = valid && [item isKindOfClass: [NSDictionary class]];
        for (id attribute in valid ? item : nil)
            valid = valid && [attribute isKindOfClass: [NSString class]];
        if (valid)
            [decoded addObject: descriptorWithAttributes(item)];
    }
    if (!valid) {
        if ([coder respondsToSelector: @selector(failWithError:)])
            [(id) coder failWithError: [NSError errorWithDomain: NSCocoaErrorDomain
                                                           code: NSCoderReadCorruptError
                                                       userInfo: [NSDictionary dictionaryWithObject: @"The font collection archive holds something other than font descriptor attributes."
                                                                                              forKey: NSLocalizedDescriptionKey]]];
        return NO;
    }
    *descriptors = decoded;
    return YES;
}

// ---- the named collections ------------------------------------------------------------------

static NSMutableDictionary *namedCollectionRegistry;
static pthread_once_t namedCollectionsOnce = PTHREAD_ONCE_INIT;

static void namedCollectionsInit(void) {
    namedCollectionRegistry = [[NSMutableDictionary alloc] init];
}

// In-process only: the collections shown by name, keyed by one visibility bit and then by name. A
// real Mac persists the User and Computer ones for the user and the machine; this registry does not
// outlive the process whatever the visibility.
static NSMutableDictionary *namedCollections(void) {
    pthread_once(&namedCollectionsOnce, namedCollectionsInit);
    return namedCollectionRegistry;
}

static const NSFontCollectionVisibility visibilityBits[] = {
    NSFontCollectionVisibilityProcess,
    NSFontCollectionVisibilityUser,
    NSFontCollectionVisibilityComputer,
};
#define VISIBILITY_COUNT (sizeof visibilityBits / sizeof visibilityBits[0])

static NSMutableDictionary *collectionsOfVisibility(NSFontCollectionVisibility bit, BOOL create) {
    NSMutableDictionary *registry = namedCollections();
    NSNumber *key = [NSNumber numberWithUnsignedInteger: bit];
    NSMutableDictionary *collections = [registry objectForKey: key];
    if (collections == nil && create) {
        collections = [NSMutableDictionary dictionary];
        [registry setObject: collections forKey: key];
    }
    return collections;
}

// GUESS: the error domain and codes of the registry failures are not documented beyond "NSError".
static BOOL failWithError(NSError **error, NSInteger code, NSString *reason) {
    if (error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain
                                     code: code
                                 userInfo: [NSDictionary dictionaryWithObject: reason forKey: NSLocalizedDescriptionKey]];
    return NO;
}

// GUESS: the notification has no object.
static void postChange(NSString *action, NSString *name, NSString *oldName, NSFontCollectionVisibility visibility) {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    [info setObject: action forKey: NSFontCollectionActionKey];
    [info setObject: name forKey: NSFontCollectionNameKey];
    if (oldName != nil)
        [info setObject: oldName forKey: NSFontCollectionOldNameKey];
    [info setObject: [NSNumber numberWithUnsignedInteger: visibility] forKey: NSFontCollectionVisibilityKey];
    [[NSNotificationCenter defaultCenter] postNotificationName: NSFontCollectionDidChangeNotification
                                                        object: nil
                                                      userInfo: info];
}

// The registry holds immutable collections; the mutable class hands out a mutable copy.
static NSFontCollection *collectionForReceiver(Class receiver, NSFontCollection *stored) {
    if ([receiver isSubclassOfClass: [NSMutableFontCollection class]])
        return [[stored mutableCopy] autorelease];
    return stored;
}

@interface NSFontCollection ()
- (id) _initWithCoreTextCollection: (id) collection;
- (id) _coreTextCollection;
- (id) _newCoreTextCollectionWithOptions: (NSDictionary *) options;
@end

@implementation NSFontCollection

- (id) _initWithCoreTextCollection: (id) collection {
    self = [super init];
    if (self == nil)
        return nil;
    NS_EXTRA(NSFontCollection, self)->_collection = [collection retain];
    return self;
}

- (id) _coreTextCollection {
    return NS_EXTRA(NSFontCollection, self)->_collection;
}

// The CTFontCollection to match with, owned by the caller: the one of the receiver, or, when the
// options say something CoreText acts on, one made with the same queries and exclusions. Only the
// duplicate removal has something to act on here (GUESS: it is kCTFontCollectionRemoveDuplicatesOption).
// There are no disabled fonts (every font Cocotron lists is enabled) and no auto-activation, so those
// two options are accepted and have no effect.
- (id) _newCoreTextCollectionWithOptions: (NSDictionary *) options {
    id removeDuplicates = [options objectForKey: NSFontCollectionRemoveDuplicatesOption];
    if (removeDuplicates == nil)
        return [[self _coreTextCollection] retain];
    NSDictionary *coreTextOptions = [NSDictionary dictionaryWithObject: removeDuplicates
                                                                forKey: (NSString *) kCTFontCollectionRemoveDuplicatesOption];
    return newCoreTextCollection([self queryDescriptors], [self exclusionDescriptors], coreTextOptions);
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSFontCollection, self))
        [NS_EXTRA(NSFontCollection, self)->_collection release];
    NS_EXTRA_FREE(NSFontCollection, self);
    [super dealloc];
}

+ (NSFontCollection *) fontCollectionWithDescriptors: (NSArray *) queryDescriptors {
    // A collection made from no descriptors is empty, as it is in CoreText.
    id collection = newCoreTextCollection(queryDescriptors != nil ? queryDescriptors : [NSArray array], nil, nil);
    NSFontCollection *result = [[[self alloc] _initWithCoreTextCollection: collection] autorelease];
    [collection release];
    return result;
}

+ (NSFontCollection *) fontCollectionWithAllAvailableDescriptors {
    id collection = newCoreTextCollection(nil, nil, nil);
    NSFontCollection *result = [[[self alloc] _initWithCoreTextCollection: collection] autorelease];
    [collection release];
    return result;
}

// The fonts that support the locale's language: one query for the language (with the script and
// region the locale has), which CoreText matches against the languages each installed face supports
// (kCTFontLanguagesAttribute). A locale with no language code, or with a language no installed face supports, gets
// a collection that matches nothing (observed for the empty locale on macOS 26.7.3 and 10.14.4, tier 2).
// Test: tests/appkit-font-collection.m (the locale lines), tests/coretext-font-descriptor-languages.c.
+ (NSFontCollection *) fontCollectionWithLocale: (NSLocale *) locale {
    NSString *language = [locale objectForKey: NSLocaleLanguageCode];
    if (language == nil)
        language = @"";
    NSMutableString *tag = [NSMutableString stringWithString: language];
    // One at a time: a locale without a script code (en_US, zh_TW) must keep its region.
    NSString *script = [locale objectForKey: NSLocaleScriptCode];
    NSString *region = [locale objectForKey: NSLocaleCountryCode];
    if ([script length] > 0)
        [tag appendFormat: @"-%@", script];
    if ([region length] > 0)
        [tag appendFormat: @"-%@", region];
    id query = descriptorWithAttributes([NSDictionary dictionaryWithObject: [NSArray arrayWithObject: tag]
                                                         forKey: (NSString *) kCTFontLanguagesAttribute]);
    return [self fontCollectionWithDescriptors: [NSArray arrayWithObject: query]];
}

+ (BOOL) showFontCollection: (NSFontCollection *) collection
                   withName: (NSFontCollectionName) name
                 visibility: (NSFontCollectionVisibility) visibility
                      error: (NSError **) error
{
    if (collection == nil || name == nil)
        return failWithError(error, NSFileWriteUnknownError, @"A font collection and a name are needed.");
    // GUESS: showing a collection under a name already shown replaces it.
    // The registry keeps an immutable snapshot, so later changes to a mutable collection do not leak in.
    NSFontCollection *snapshot = [[collection copy] autorelease];
    BOOL shown = NO;
    @synchronized(namedCollections()) {
        for (size_t i = 0; i < VISIBILITY_COUNT; i++) {
            if (!(visibility & visibilityBits[i]))
                continue;
            [collectionsOfVisibility(visibilityBits[i], YES) setObject: snapshot forKey: name];
            shown = YES;
        }
    }
    if (!shown)
        return failWithError(error, NSFileWriteUnknownError, @"The visibility names no scope.");
    postChange(NSFontCollectionWasShown, name, nil, visibility);
    return YES;
}

+ (BOOL) hideFontCollectionWithName: (NSFontCollectionName) name
                         visibility: (NSFontCollectionVisibility) visibility
                              error: (NSError **) error
{
    // QUIRK: hiding a name that is not shown succeeds with no error and still posts the notification.
    // Evidence: black-box observation of the public call on macOS 26.7.3 and 10.14.4 (tier 2).
    // Test: tests/appkit-font-collection.m (quirk: hide of an unknown name)
    if (name == nil)
        return failWithError(error, NSFileNoSuchFileError, @"A name is needed.");
    @synchronized(namedCollections()) {
        for (size_t i = 0; i < VISIBILITY_COUNT; i++) {
            if (visibility & visibilityBits[i])
                [collectionsOfVisibility(visibilityBits[i], NO) removeObjectForKey: name];
        }
    }
    postChange(NSFontCollectionWasHidden, name, nil, visibility);
    return YES;
}

+ (BOOL) renameFontCollectionWithName: (NSFontCollectionName) oldName
                           visibility: (NSFontCollectionVisibility) visibility
                               toName: (NSFontCollectionName) newName
                                error: (NSError **) error
{
    if (oldName == nil || newName == nil)
        return failWithError(error, NSFileNoSuchFileError, @"Two names are needed.");
    // QUIRK: renaming a name that is not shown succeeds with no error and still posts the notification, and renaming
    // onto a name that is already shown replaces that collection. Evidence: black-box observation of the public call
    // on macOS 26.7.3 and 10.14.4 (tier 2).
    // Test: tests/appkit-font-collection.m (quirk: rename of an unknown name, rename onto an existing name)
    @synchronized(namedCollections()) {
        for (size_t i = 0; i < VISIBILITY_COUNT; i++) {
            if (!(visibility & visibilityBits[i]))
                continue;
            NSMutableDictionary *collections = collectionsOfVisibility(visibilityBits[i], NO);
            NSFontCollection *collection = [[collections objectForKey: oldName] retain];
            if (collection == nil)
                continue;
            [collections removeObjectForKey: oldName];
            [collections setObject: collection forKey: newName];
            [collection release];
        }
    }
    postChange(NSFontCollectionWasRenamed, newName, oldName, visibility);
    return YES;
}

+ (NSFontCollection *) fontCollectionWithName: (NSFontCollectionName) name {
    return [self fontCollectionWithName: name
                             visibility: NSFontCollectionVisibilityProcess | NSFontCollectionVisibilityUser |
                                         NSFontCollectionVisibilityComputer];
}

+ (NSFontCollection *) fontCollectionWithName: (NSFontCollectionName) name
                                   visibility: (NSFontCollectionVisibility) visibility
{
    if (name == nil)
        return nil;
    NSFontCollection *stored = nil;
    @synchronized(namedCollections()) {
        // QUIRK: a collection shown under a name is found whichever visibility the lookup names (a collection shown
        // with the process visibility is found with the user visibility). Evidence: black-box observation of the
        // public call on macOS 26.7.3 and 10.14.4 (tier 2). Test: tests/appkit-font-collection.m (quirk: lookup).
        // GUESS: when several scopes hold the name, the narrowest wins (process, then user, then computer).
        for (size_t i = 0; i < VISIBILITY_COUNT && stored == nil; i++)
            stored = [[collectionsOfVisibility(visibilityBits[i], NO) objectForKey: name] retain];
    }
    [stored autorelease];
    if (stored != nil)
        return collectionForReceiver(self, stored);
    // The standard names always resolve: all fonts matches every font, the other three start empty (user fonts,
    // favorites, recents) because this tree has nothing to put into them. A name never shown gives nil.
    // Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; macOS lists installed user fonts in the
    // user collection, which Darling does not distinguish). Test: tests/appkit-font-collection.m (quirk: standard names).
    if ([name isEqualToString: NSFontCollectionAllFonts])
        return [self fontCollectionWithAllAvailableDescriptors];
    if ([name isEqualToString: NSFontCollectionUser] || [name isEqualToString: NSFontCollectionFavorites] ||
        [name isEqualToString: NSFontCollectionRecentlyUsed])
        return [self fontCollectionWithDescriptors: [NSArray array]];
    return nil;
}

// The four standard names first, then the names shown in any visibility sorted without regard to case.
// Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; macOS also lists its built-in collections,
// which this tree does not have). Test: tests/appkit-font-collection.m (quirk: allFontCollectionNames).
+ (NSArray *) allFontCollectionNames {
    NSMutableArray *names = [NSMutableArray arrayWithObjects: NSFontCollectionAllFonts, NSFontCollectionUser,
                                                              NSFontCollectionFavorites, NSFontCollectionRecentlyUsed, nil];
    NSMutableSet *shown = [NSMutableSet set];
    @synchronized(namedCollections()) {
        for (size_t i = 0; i < VISIBILITY_COUNT; i++)
            [shown addObjectsFromArray: [collectionsOfVisibility(visibilityBits[i], NO) allKeys]];
    }
    [shown minusSet: [NSSet setWithArray: names]];
    [names addObjectsFromArray: [[shown allObjects] sortedArrayUsingSelector: @selector(caseInsensitiveCompare:)]];
    return names;
}

- (NSArray *) queryDescriptors {
    NSArray *queries = (NSArray *) CTFontCollectionCopyQueryDescriptors((CTFontCollectionRef) [self _coreTextCollection]);
    return [queries autorelease];
}

- (NSArray *) exclusionDescriptors {
    NSArray *exclusions = (NSArray *) CTFontCollectionCopyExclusionDescriptors((CTFontCollectionRef) [self _coreTextCollection]);
    return [exclusions autorelease];
}

// With nothing matching the answer is nil, as CTFontCollectionCreateMatchingFontDescriptors has it.
- (NSArray *) matchingDescriptors {
    return [self matchingDescriptorsWithOptions: nil];
}

- (NSArray *) matchingDescriptorsWithOptions: (NSDictionary *) options {
    id collection = [self _newCoreTextCollectionWithOptions: options];
    NSArray *matches = (NSArray *) CTFontCollectionCreateMatchingFontDescriptors((CTFontCollectionRef) collection);
    [collection release];
    NSArray *result = fontDescriptorsFromCoreText(matches);
    [matches release];
    return result;
}

- (NSArray *) matchingDescriptorsForFamily: (NSString *) family {
    return [self matchingDescriptorsForFamily: family options: nil];
}

- (NSArray *) matchingDescriptorsForFamily: (NSString *) family options: (NSDictionary *) options {
    if (family == nil)
        return nil;
    id collection = [self _newCoreTextCollectionWithOptions: options];
    NSArray *matches = (NSArray *) CTFontCollectionCreateMatchingFontDescriptorsForFamily(
            (CTFontCollectionRef) collection, (CFStringRef) family, NULL);
    [collection release];
    NSArray *result = fontDescriptorsFromCoreText(matches);
    [matches release];
    return result;
}

- (id) copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (id) mutableCopyWithZone: (NSZone *) zone {
    id copy = (id) CTFontCollectionCreateMutableCopy((CTFontCollectionRef) [self _coreTextCollection]);
    NSMutableFontCollection *result = [[NSMutableFontCollection allocWithZone: zone] _initWithCoreTextCollection: copy];
    [copy release];
    return result;
}

// GUESS: the archive holds the attributes of the descriptors, so it is not the archive of a real Mac.
// A collection of all available fonts has no queries and archives none.
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException format: @"NSFontCollection only supports keyed archiving"];
    NSArray *queries = [self queryDescriptors];
    NSArray *exclusions = [self exclusionDescriptors];
    if (queries != nil)
        [coder encodeObject: archivedAttributes(queries) forKey: QueriesCodingKey];
    if (exclusions != nil)
        [coder encodeObject: archivedAttributes(exclusions) forKey: ExclusionsCodingKey];
}

+ (BOOL) supportsSecureCoding {
    return YES;
}

// An archive that does not hold what -encodeWithCoder: writes fails the coder with an error and
// gives nil; it is never read as a collection of all fonts.
- (id) initWithCoder: (NSCoder *) coder {
    NSArray *queries, *exclusions;
    if (![coder allowsKeyedCoding] || !decodeDescriptors(coder, QueriesCodingKey, &queries) ||
        !decodeDescriptors(coder, ExclusionsCodingKey, &exclusions)) {
        [self release];
        return nil;
    }
    id collection = newCoreTextCollection(queries, exclusions, nil);
    self = [self _initWithCoreTextCollection: collection];
    [collection release];
    return self;
}

@end

@implementation NSMutableFontCollection

+ (NSMutableFontCollection *) fontCollectionWithDescriptors: (NSArray *) queryDescriptors {
    return (NSMutableFontCollection *) [super fontCollectionWithDescriptors: queryDescriptors];
}

+ (NSMutableFontCollection *) fontCollectionWithAllAvailableDescriptors {
    return (NSMutableFontCollection *) [super fontCollectionWithAllAvailableDescriptors];
}

+ (NSMutableFontCollection *) fontCollectionWithLocale: (NSLocale *) locale {
    return (NSMutableFontCollection *) [super fontCollectionWithLocale: locale];
}

+ (NSMutableFontCollection *) fontCollectionWithName: (NSFontCollectionName) name {
    return (NSMutableFontCollection *) [super fontCollectionWithName: name];
}

+ (NSMutableFontCollection *) fontCollectionWithName: (NSFontCollectionName) name
                                          visibility: (NSFontCollectionVisibility) visibility
{
    return (NSMutableFontCollection *) [super fontCollectionWithName: name visibility: visibility];
}

// A copy of a mutable collection is an immutable snapshot.
- (id) copyWithZone: (NSZone *) zone {
    id copy = (id) CTFontCollectionCreateMutableCopy((CTFontCollectionRef) [self _coreTextCollection]);
    NSFontCollection *result = [[NSFontCollection allocWithZone: zone] _initWithCoreTextCollection: copy];
    [copy release];
    return result;
}

// Both accessors are written out so that the property does not get an instance variable of its own.
- (NSArray *) queryDescriptors {
    return [super queryDescriptors];
}

// QUIRK: nil query descriptors leave a collection that matches nothing (a CTFontCollection with none lists every
// installed font). Evidence: black-box observation of the public setter on macOS 26.7.3 and 10.14.4 (tier 2).
// Test: tests/appkit-font-collection.m (quirk: nil query descriptors)
- (void) setQueryDescriptors: (NSArray *) descriptors {
    CTFontCollectionSetQueryDescriptors((CTMutableFontCollectionRef) [self _coreTextCollection],
                                        (CFArrayRef) (descriptors != nil ? descriptors : [NSArray array]));
}

- (NSArray *) exclusionDescriptors {
    return [super exclusionDescriptors];
}

- (void) setExclusionDescriptors: (NSArray *) descriptors {
    CTFontCollectionSetExclusionDescriptors((CTMutableFontCollectionRef) [self _coreTextCollection], (CFArrayRef) descriptors);
}

// GUESS: adding a query to a collection that has none (all available fonts) leaves the collection
// with only the added queries.
- (void) addQueryForDescriptors: (NSArray *) descriptors {
    NSMutableArray *queries = [NSMutableArray arrayWithArray: [self queryDescriptors]];
    for (id descriptor in descriptors) {
        BOOL present = NO;
        for (id query in queries)
            if (sameDescriptor(query, descriptor)) {
                present = YES;
                break;
            }
        if (!present)
            [queries addObject: descriptor];
    }
    [self setQueryDescriptors: queries];
}

- (void) removeQueryForDescriptors: (NSArray *) descriptors {
    NSArray *queries = [self queryDescriptors];
    if (queries == nil)
        return;
    NSMutableArray *remaining = [NSMutableArray array];
    for (id query in queries) {
        BOOL removed = NO;
        for (id descriptor in descriptors)
            if (sameDescriptor(query, descriptor)) {
                removed = YES;
                break;
            }
        if (!removed)
            [remaining addObject: query];
    }
    [self setQueryDescriptors: remaining];
}

@end
