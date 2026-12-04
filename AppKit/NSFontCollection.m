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
#import <AppKit/NSFontDescriptor.h>
#import <CoreText/CTFontCollection.h>
#import <CoreText/CTFontDescriptor.h>

// The collections are built on CTFontCollection, which holds the query and exclusion descriptors
// and runs the matching against the installed fonts. This class adds the Foundation-typed API.
//
// GUESS: macOS behavior beyond what the public documentation says has not been probed; every such
// choice below carries its own GUESS comment.

// GUESS: the values of the option keys are their own names (the option names are public, their
// string values are not documented).
NSFontCollectionMatchingOptionKey const NSFontCollectionIncludeDisabledFontsOption = @"NSFontCollectionIncludeDisabledFontsOption";
NSFontCollectionMatchingOptionKey const NSFontCollectionRemoveDuplicatesOption = @"NSFontCollectionRemoveDuplicatesOption";
NSFontCollectionMatchingOptionKey const NSFontCollectionDisallowAutoActivationOption = @"NSFontCollectionDisallowAutoActivationOption";

NSString *const NSFontCollectionUser = @"com.apple.UserFonts";
NSNotificationName const NSFontCollectionDidChangeNotification = @"NSFontCollectionDidChange";
static NSString *const QueriesCodingKey = @"NSFontCollectionQueryDescriptors";
static NSString *const ExclusionsCodingKey = @"NSFontCollectionExclusionDescriptors";

// ---- helpers over the CoreText layer --------------------------------------------------------

// The matches of CTFontCollection are CoreText descriptors; callers of this API get NSFontDescriptors.
static NSArray *fontDescriptorsFromCoreText(NSArray *descriptors) {
    if (descriptors == nil)
        return nil;
    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [descriptors count]];
    for (id descriptor in descriptors) {
        NSDictionary *attributes = (NSDictionary *) CTFontDescriptorCopyAttributes((CTFontDescriptorRef) descriptor);
        [result addObject: [NSFontDescriptor fontDescriptorWithFontAttributes: attributes]];
        [attributes release];
    }
    return result;
}

// Descriptors are equal when their attributes are (NSFontDescriptor has no -isEqual:).
static BOOL sameDescriptor(id first, id second) {
    return [[first fontAttributes] isEqual: [second fontAttributes]];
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
        NSDictionary *all = [descriptor fontAttributes];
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
            [decoded addObject: [NSFontDescriptor fontDescriptorWithFontAttributes: item]];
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

// With no descriptors the collection lists every installed font, as a CTFontCollection does.
- (void) setQueryDescriptors: (NSArray *) descriptors {
    CTFontCollectionSetQueryDescriptors((CTMutableFontCollectionRef) [self _coreTextCollection], (CFArrayRef) descriptors);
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
