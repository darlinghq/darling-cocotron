// Copyright (C) 2026 Darling developers
//
// NSFontCollection and NSMutableFontCollection: the factory methods, query and exclusion
// descriptors, matching (with options and by family), the mutators, copying, archiving (including
// archives that do not hold what a collection writes), the locale collection and the in-process
// named collections (https://developer.apple.com/documentation/appkit/nsfontcollection).
//
// The expectations follow the documented contract. Where the documentation is silent, the lines marked "quirk"
// pin what the public API does on macOS 26.7.3 and 10.14.4 (see NSFontCollection.m); the lines marked "guess"
// pin only what the implementation does. Which fonts support which language depends on the fonts installed,
// so the locale lines compare the answers with each other and with the unfiltered list.
// Build: clang -fobjc-arc -framework AppKit -framework CoreText appkit-font-collection.m
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

static int failures;

#define EXPECT(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

// An object that archives as an NSFontCollection (-setClassName:forClass:) with whatever it is given under
// a key, to forge archives that -[NSFontCollection encodeWithCoder:] would never write.
@interface ForgedCollection : NSObject <NSSecureCoding> {
    // declared here: the i386 (fragile ABI) runtime cannot synthesize them
    NSString *_key;
    id _value;
}
@property(copy) NSString *key;
@property(strong) id value;
@end

@implementation ForgedCollection
@synthesize key = _key;
@synthesize value = _value;
+ (BOOL) supportsSecureCoding {
    return YES;
}
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: self.value forKey: self.key];
}
- (instancetype) initWithCoder: (NSCoder *) coder {
    return [super init];
}
@end

static NSString *const QueriesKey = @"NSFontCollectionQueryDescriptors";
static NSString *const ExclusionsKey = @"NSFontCollectionExclusionDescriptors";

static NSFontCollection *unarchiveForged(NSString *key, id value, NSError **error) {
    ForgedCollection *forged = [[ForgedCollection alloc] init];
    forged.key = key;
    forged.value = value;
    NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initRequiringSecureCoding: YES];
    [archiver setClassName: @"NSFontCollection" forClass: [ForgedCollection class]];
    [archiver encodeObject: forged forKey: NSKeyedArchiveRootObjectKey];
    [archiver finishEncoding];
    return [NSKeyedUnarchiver unarchivedObjectOfClass: [NSFontCollection class] fromData: [archiver encodedData] error: error];
}

static NSString *familyOf(NSFontDescriptor *descriptor) {
    return [descriptor objectForKey: NSFontFamilyAttribute];
}

static NSSet *postScriptNames(NSArray *descriptors) {
    NSMutableSet *names = [NSMutableSet set];
    for (NSFontDescriptor *descriptor in descriptors) {
        NSString *name = [descriptor objectForKey: NSFontNameAttribute];
        if (name != nil)
            [names addObject: name];
    }
    return names;
}

static NSFontDescriptor *familyQuery(NSString *family) {
    return [NSFontDescriptor fontDescriptorWithFontAttributes: @{NSFontFamilyAttribute: family}];
}

static NSUInteger countOfFamily(NSArray *descriptors, NSString *family) {
    NSUInteger count = 0;
    for (NSFontDescriptor *descriptor in descriptors)
        if ([familyOf(descriptor) isEqualToString: family])
            count++;
    return count;
}

int main(void) {
    @autoreleasepool {
        // ---- all available descriptors
        NSFontCollection *all = [NSFontCollection fontCollectionWithAllAvailableDescriptors];
        EXPECT(all != nil && [all isMemberOfClass: [NSFontCollection class]], "all: an NSFontCollection");
        NSArray *allMatches = [all matchingDescriptors];
        EXPECT([allMatches count] > 0, "all: matching descriptors are not empty");
        EXPECT([all queryDescriptors] == nil, "all: no query descriptors");
        EXPECT([all exclusionDescriptors] == nil, "all: no exclusion descriptors");
        if ([allMatches count] == 0) {
            printf("FAIL: no fonts to test with\n");
            return 1;
        }
        BOOL allDescriptors = YES;
        for (id descriptor in allMatches)
            allDescriptors = allDescriptors && [descriptor isKindOfClass: [NSFontDescriptor class]] && familyOf(descriptor) != nil &&
                             [descriptor objectForKey: NSFontNameAttribute] != nil;
        EXPECT(allDescriptors, "all: every match is an NSFontDescriptor with a family and a PostScript name");
        NSSet *allNames = postScriptNames(allMatches);
        EXPECT([[all matchingDescriptorsWithOptions: nil] count] == [allMatches count], "all: nil options match as the property");

        NSString *family = familyOf([allMatches objectAtIndex: 0]);
        NSString *otherFamily = nil;
        for (NSFontDescriptor *descriptor in allMatches)
            if (![familyOf(descriptor) isEqualToString: family]) {
                otherFamily = familyOf(descriptor);
                break;
            }
        EXPECT(otherFamily != nil, "the installed fonts have two families (the checks below need them)");

        // ---- descriptors, family matching
        NSFontCollection *byFamily = [NSFontCollection fontCollectionWithDescriptors: @[familyQuery(family)]];
        EXPECT(byFamily != nil, "descriptors: a collection");
        EXPECT([[byFamily queryDescriptors] count] == 1, "descriptors: one query descriptor");
        NSArray *familyMatches = [byFamily matchingDescriptors];
        EXPECT([familyMatches count] > 0 && countOfFamily(familyMatches, family) == [familyMatches count],
               "descriptors: matches are the faces of the family");
        EXPECT([familyMatches count] == countOfFamily(allMatches, family), "descriptors: every face of the family");
        NSFontCollection *none = [NSFontCollection fontCollectionWithDescriptors: @[]];
        EXPECT(none != nil && [[none matchingDescriptors] count] == 0, "descriptors: no query descriptors, no fonts");

        NSArray *forFamily = [all matchingDescriptorsForFamily: family];
        EXPECT([forFamily count] == [familyMatches count], "family: all collection lists the family's faces");
        EXPECT([postScriptNames([all matchingDescriptorsForFamily: family options: nil]) isEqualToSet: postScriptNames(forFamily)], "family: nil options");
        EXPECT([[all matchingDescriptorsForFamily: @"No Such Family Installed"] count] == 0, "family: unknown family has no faces");
        if (otherFamily != nil)
            EXPECT([[byFamily matchingDescriptorsForFamily: otherFamily] count] == 0, "family: a family outside the queries has no faces");

        // ---- options
        NSArray *deduplicated = [all matchingDescriptorsWithOptions: @{NSFontCollectionRemoveDuplicatesOption: @YES}];
        EXPECT([deduplicated count] > 0 && [deduplicated count] <= [allMatches count], "options: remove duplicates");
        EXPECT([postScriptNames(deduplicated) isEqualToSet: allNames], "options: duplicates removal keeps every font name");
        NSArray *ignored = [all matchingDescriptorsWithOptions: @{NSFontCollectionIncludeDisabledFontsOption: @YES,
                                                                   NSFontCollectionDisallowAutoActivationOption: @YES}];
        EXPECT([ignored count] == [allMatches count], "options: disabled fonts and auto-activation have no effect");
        EXPECT([[all matchingDescriptorsForFamily: family options: @{NSFontCollectionRemoveDuplicatesOption: @YES}] count] > 0, "options: family with options");

        // ---- mutable collections
        NSMutableFontCollection *mutableAll = [NSMutableFontCollection fontCollectionWithAllAvailableDescriptors];
        EXPECT([mutableAll isKindOfClass: [NSMutableFontCollection class]] && [mutableAll isKindOfClass: [NSFontCollection class]],
               "mutable: an NSMutableFontCollection");
        EXPECT([[mutableAll matchingDescriptors] count] == [allMatches count], "mutable: all available descriptors");

        NSMutableFontCollection *mutableCollection = [NSMutableFontCollection fontCollectionWithDescriptors: @[familyQuery(family)]];
        EXPECT([mutableCollection isKindOfClass: [NSMutableFontCollection class]], "mutable: factory with descriptors");
        EXPECT([[mutableCollection matchingDescriptors] count] == [familyMatches count], "mutable: the family's faces");
        if (otherFamily != nil) {
            [mutableCollection addQueryForDescriptors: @[familyQuery(otherFamily)]];
            EXPECT([[mutableCollection queryDescriptors] count] == 2, "mutable: add query");
            NSArray *both = [mutableCollection matchingDescriptors];
            EXPECT(countOfFamily(both, family) == [familyMatches count] && countOfFamily(both, otherFamily) > 0 &&
                           [both count] == countOfFamily(both, family) + countOfFamily(both, otherFamily),
                   "mutable: both families after adding a query");
            [mutableCollection addQueryForDescriptors: @[familyQuery(otherFamily)]];
            EXPECT([[mutableCollection queryDescriptors] count] == 2, "mutable: adding an equal query again changes nothing");
            [mutableCollection removeQueryForDescriptors: @[familyQuery(family)]];
            EXPECT([[mutableCollection queryDescriptors] count] == 1, "mutable: remove query");
            EXPECT(countOfFamily([mutableCollection matchingDescriptors], family) == 0, "mutable: the removed family is gone");
            [mutableCollection removeQueryForDescriptors: @[familyQuery(family)]];
            EXPECT([[mutableCollection queryDescriptors] count] == 1, "mutable: removing an absent query changes nothing");
        }
        [mutableCollection setQueryDescriptors: @[familyQuery(family)]];
        EXPECT([[mutableCollection matchingDescriptors] count] == [familyMatches count], "mutable: set query descriptors");
        [mutableCollection setQueryDescriptors: nil];
        // quirk: nil query descriptors (macOS 26.7.3 and 10.14.4)
        EXPECT([[mutableCollection queryDescriptors] count] == 0 && [[mutableCollection matchingDescriptors] count] == 0,
               "mutable: quirk, nil query descriptors leave a collection that matches nothing");

        // ---- exclusion descriptors
        NSMutableFontCollection *excluding = [NSMutableFontCollection fontCollectionWithAllAvailableDescriptors];
        [excluding setExclusionDescriptors: @[familyQuery(family)]];
        EXPECT([[excluding exclusionDescriptors] count] == 1, "exclusion: stored");
        NSArray *rest = [excluding matchingDescriptors];
        EXPECT(countOfFamily(rest, family) == 0, "exclusion: the excluded family is gone");
        EXPECT([rest count] + [familyMatches count] == [allMatches count], "exclusion: nothing else is lost");
        EXPECT([[excluding matchingDescriptorsForFamily: family] count] == 0, "exclusion: family matching honors it");
        EXPECT([[excluding matchingDescriptorsWithOptions: @{NSFontCollectionRemoveDuplicatesOption: @YES}] count] > 0 &&
                       countOfFamily([excluding matchingDescriptorsWithOptions: @{NSFontCollectionRemoveDuplicatesOption: @YES}], family) == 0,
               "exclusion: options matching honors it");
        [excluding setExclusionDescriptors: nil];
        EXPECT([excluding exclusionDescriptors] == nil && [[excluding matchingDescriptors] count] == [allMatches count], "exclusion: cleared");

        // ---- copying
        NSMutableFontCollection *source = [NSMutableFontCollection fontCollectionWithDescriptors: @[familyQuery(family)]];
        NSFontCollection *snapshot = [source copy];
        EXPECT(![snapshot isKindOfClass: [NSMutableFontCollection class]], "copy: a copy of a mutable collection is immutable");
        NSMutableFontCollection *twin = [all mutableCopy];
        EXPECT([twin isKindOfClass: [NSMutableFontCollection class]], "copy: mutableCopy is mutable");
        EXPECT([[twin matchingDescriptors] count] == [allMatches count] && [twin queryDescriptors] == nil, "copy: mutableCopy of all keeps all");
        [source setQueryDescriptors: @[]];
        EXPECT([[snapshot matchingDescriptors] count] == [familyMatches count], "copy: the snapshot does not follow the source");
        [twin setExclusionDescriptors: @[familyQuery(family)]];
        EXPECT([[all matchingDescriptors] count] == [allMatches count], "copy: the original does not follow its mutable copy");
        EXPECT([all copy] == all, "copy: an immutable collection copies to itself");

        // ---- archiving
        NSMutableFontCollection *archived = [NSMutableFontCollection fontCollectionWithDescriptors: @[familyQuery(family)]];
        [archived setExclusionDescriptors: @[[NSFontDescriptor fontDescriptorWithFontAttributes: @{NSFontFaceAttribute: @"No Such Face"}]]];
        NSError *codingError = nil;
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject: archived requiringSecureCoding: YES error: &codingError];
        EXPECT(data != nil, "coding: archived (%s)", [[codingError description] UTF8String]);
        NSFontCollection *restored = [NSKeyedUnarchiver unarchivedObjectOfClasses: [NSSet setWithObjects: [NSFontCollection class], [NSMutableFontCollection class], nil]
                                                                          fromData: data
                                                                             error: &codingError];
        EXPECT(restored != nil, "coding: unarchived (%s)", [[codingError description] UTF8String]);
        EXPECT([restored isKindOfClass: [NSMutableFontCollection class]], "coding: the class is kept");
        EXPECT([[restored queryDescriptors] count] == 1 && [[restored exclusionDescriptors] count] == 1, "coding: queries and exclusions are kept");
        EXPECT([postScriptNames([restored matchingDescriptors]) isEqualToSet: postScriptNames([archived matchingDescriptors])], "coding: same fonts");
        NSData *allData = [NSKeyedArchiver archivedDataWithRootObject: all requiringSecureCoding: YES error: NULL];
        NSFontCollection *allRestored = [NSKeyedUnarchiver unarchivedObjectOfClasses: [NSSet setWithObjects: [NSFontCollection class], nil] fromData: allData error: NULL];
        EXPECT(allRestored != nil && [allRestored queryDescriptors] == nil && [[allRestored matchingDescriptors] count] == [allMatches count],
               "coding: a collection of all fonts stays one");

        // descriptor attributes that are character sets survive; the ones that cannot be archived (a font matrix) are left out
        NSFontDescriptor *rich = [NSFontDescriptor fontDescriptorWithFontAttributes: @{NSFontFamilyAttribute: family,
                                                                                         NSFontCharacterSetAttribute: [NSCharacterSet letterCharacterSet],
                                                                                         NSFontMatrixAttribute: [NSAffineTransform transform],
                                                                                         NSFontTraitsAttribute: @{NSFontWeightTrait: @0.4}}];
        NSFontCollection *richCollection = [NSFontCollection fontCollectionWithDescriptors: @[rich]];
        NSData *richData = [NSKeyedArchiver archivedDataWithRootObject: richCollection requiringSecureCoding: YES error: &codingError];
        EXPECT(richData != nil, "coding: attributes with a character set are archived (%s)", [[codingError description] UTF8String]);
        NSFontCollection *richRestored = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSFontCollection class] fromData: richData error: &codingError];
        NSDictionary *richAttributes = [[[richRestored queryDescriptors] firstObject] fontAttributes];
        EXPECT([[richAttributes objectForKey: NSFontCharacterSetAttribute] isEqual: [NSCharacterSet letterCharacterSet]] &&
                       [[richAttributes objectForKey: NSFontFamilyAttribute] isEqual: family] &&
                       [[[richAttributes objectForKey: NSFontTraitsAttribute] objectForKey: NSFontWeightTrait] isEqual: @0.4],
               "coding: character set, family and nested traits round-trip (%s)", [[codingError description] UTF8String]);
        EXPECT([richAttributes objectForKey: NSFontMatrixAttribute] == nil, "coding: an attribute that cannot be archived is left out (guess)");

        // archives that do not hold what a collection writes fail with an error: no exception, no collection of all fonts
        NSDictionary *forgeries = @{
            @"queries a string": @[QueriesKey, @"not an array"],
            @"queries a dictionary": @[QueriesKey, @{@"a": @"b"}],
            @"queries strings": @[QueriesKey, @[@"a", @"b"]],
            @"queries values of a class outside the set": @[QueriesKey, @[@{NSFontFamilyAttribute: [NSDate date]}]],
            @"queries a dictionary with a number key": @[QueriesKey, @[@{@1: @"x"}]],
            @"exclusions a number": @[ExclusionsKey, @42],
            @"exclusions strings": @[ExclusionsKey, @[@"a"]],
        };
        for (NSString *label in forgeries) {
            NSError *forgedError = nil;
            NSFontCollection *forged = nil;
            @try {
                forged = unarchiveForged(forgeries[label][0], forgeries[label][1], &forgedError);
            } @catch (NSException *exception) {
                EXPECT(NO, "forged (%s) raised %s", [label UTF8String], [[exception description] UTF8String]);
            }
            EXPECT(forged == nil && forgedError != nil, "forged (%s): no collection and an error", [label UTF8String]);
        }
        NSError *absentError = nil;
        NSFontCollection *absent = unarchiveForged(@"unrelated", @"x", &absentError);
        EXPECT(absent != nil && [absent queryDescriptors] == nil && [absent exclusionDescriptors] == nil, "forged: absent keys are a collection of all fonts (%s)",
               [[absentError description] UTF8String]);

        // ---- locale: the fonts that support the language (kCTFontLanguagesAttribute, see NSFontCollection.m)
        NSArray *tags = @[@"en_US", @"de_DE", @"ja_JP", @"ar_SA", @"zh_Hans_CN"];
        NSMutableDictionary *localeNames = [NSMutableDictionary dictionary];
        for (NSString *identifier in tags) {
            NSLocale *locale = [NSLocale localeWithLocaleIdentifier: identifier];
            NSFontCollection *collection = nil;
            @try {
                collection = [NSFontCollection fontCollectionWithLocale: locale];
            } @catch (NSException *exception) {
                EXPECT(NO, "locale %s raised %s", [identifier UTF8String], [[exception description] UTF8String]);
            }
            NSArray *matches = [collection matchingDescriptors];
            NSSet *names = postScriptNames(matches);
            localeNames[identifier] = names;
            EXPECT(collection != nil && [matches count] > 0, "locale %s: a collection with fonts", [identifier UTF8String]);
            EXPECT([names isSubsetOfSet: allNames], "locale %s: the descriptors are among the available ones", [identifier UTF8String]);
            EXPECT([[collection queryDescriptors] count] == 1, "locale %s: one query (the language)", [identifier UTF8String]);
            NSMutableFontCollection *mutableLocale = [NSMutableFontCollection fontCollectionWithLocale: locale];
            EXPECT([mutableLocale isKindOfClass: [NSMutableFontCollection class]] && [postScriptNames([mutableLocale matchingDescriptors]) isEqualToSet: names],
                   "locale %s: the mutable class answers a mutable collection of the same fonts", [identifier UTF8String]);
        }
        // not allAvailable in disguise: scripts that most fonts do not cover give strict subsets, and the languages differ
        EXPECT([localeNames[@"ja_JP"] count] < [allNames count], "locale ja_JP is a strict subset of the available fonts (%lu of %lu)",
               (unsigned long) [localeNames[@"ja_JP"] count], (unsigned long) [allNames count]);
        EXPECT([localeNames[@"ar_SA"] count] < [allNames count], "locale ar_SA is a strict subset of the available fonts");
        EXPECT(![localeNames[@"ja_JP"] isEqualToSet: localeNames[@"en_US"]], "locale ja_JP differs from en_US");
        EXPECT(![localeNames[@"ar_SA"] isEqualToSet: localeNames[@"ja_JP"]], "locale ar_SA differs from ja_JP");
        EXPECT(![localeNames[@"zh_Hans_CN"] isEqualToSet: localeNames[@"ar_SA"]], "locale zh_Hans_CN differs from ar_SA");
        // the query's language tag keeps the script and the region, also when the locale has no script code
        NSDictionary *expectedTags = @{@"en_US": @"en-US", @"zh_TW": @"zh-TW", @"zh_CN": @"zh-CN", @"pt_BR": @"pt-BR", @"ja": @"ja"};
        for (NSString *identifier in expectedTags) {
            NSFontCollection *tagged = [NSFontCollection fontCollectionWithLocale: [NSLocale localeWithLocaleIdentifier: identifier]];
            NSArray *queryLanguages = [[[tagged queryDescriptors] firstObject] objectForKey: (NSString *) kCTFontLanguagesAttribute];
            EXPECT([queryLanguages isEqualToArray: @[expectedTags[identifier]]], "locale %s: the query language is %s, not %s", [identifier UTF8String],
                   [expectedTags[identifier] UTF8String], [[queryLanguages description] UTF8String]);
        }
        NSSet *traditional = postScriptNames([[NSFontCollection fontCollectionWithLocale: [NSLocale localeWithLocaleIdentifier: @"zh_TW"]] matchingDescriptors]);
        NSSet *simplified = postScriptNames([[NSFontCollection fontCollectionWithLocale: [NSLocale localeWithLocaleIdentifier: @"zh_CN"]] matchingDescriptors]);
        if ([traditional isEqualToSet: simplified])
            printf("SKIP: zh_TW and zh_CN give the same faces here (no face covers only one of them), so their difference is not checked\n");
        else
            EXPECT([traditional count] > 0 && [simplified count] > 0, "locale zh_TW and zh_CN differ and each has faces");
        NSFontCollection *unsupported = [NSFontCollection fontCollectionWithLocale: [NSLocale localeWithLocaleIdentifier: @"zz_ZZ"]];
        EXPECT(unsupported != nil && [unsupported matchingDescriptors] == nil, "locale: a language no installed face supports gives an empty collection");
        NSLocale *noLanguage = [NSLocale localeWithLocaleIdentifier: @""];
        if ([[noLanguage objectForKey: NSLocaleLanguageCode] length] == 0)
            EXPECT([[NSFontCollection fontCollectionWithLocale: noLanguage] matchingDescriptors] == nil,
                   "locale: quirk, no language code gives a collection that matches nothing (macOS 26.7.3, 10.14.4)");

        // ---- named collections (in-process only, GUESS for everything the documentation leaves open)
        __block NSDictionary *notified = nil;
        id observer = [[NSNotificationCenter defaultCenter] addObserverForName: NSFontCollectionDidChangeNotification
                                                                        object: nil
                                                                         queue: nil
                                                                    usingBlock: ^(NSNotification *notification) {
                                                                        notified = [notification userInfo];
                                                                    }];
        EXPECT([NSFontCollection fontCollectionWithName: @"Test Collection"] == nil, "names: unknown name has no collection");
        // quirk: standard names (macOS 26.7.3 and 10.14.4 give collections for these, the last three empty or nearly so)
        EXPECT([NSFontCollection fontCollectionWithName: NSFontCollectionFavorites] != nil &&
                       [[NSFontCollection fontCollectionWithName: NSFontCollectionFavorites] matchingDescriptors] == nil &&
                       [NSFontCollection fontCollectionWithName: NSFontCollectionRecentlyUsed] != nil &&
                       [NSFontCollection fontCollectionWithName: NSFontCollectionUser] != nil,
               "names: quirk, the favorites, recents and user names resolve before anything is shown");
        EXPECT([[NSFontCollection fontCollectionWithName: NSFontCollectionAllFonts] matchingDescriptors].count == allMatches.count, "names: the all-fonts name");

        NSFontCollectionActionTypeKey shownAction = NSFontCollectionWasShown;
        NSFontCollectionUserInfoKey nameKey = NSFontCollectionNameKey;
        NSFontCollectionMatchingOptionKey optionKey = NSFontCollectionRemoveDuplicatesOption;
        EXPECT([shownAction length] > 0 && [nameKey length] > 0 && [optionKey length] > 0, "names: the typed keys are strings");
        NSArray *standardNames = @[NSFontCollectionAllFonts, NSFontCollectionUser, NSFontCollectionFavorites, NSFontCollectionRecentlyUsed];
        EXPECT([[NSFontCollection allFontCollectionNames] isEqualToArray: standardNames], "names: quirk, the four standard names before anything is shown");

        NSError *error = nil;
        EXPECT([NSFontCollection showFontCollection: byFamily withName: @"Test Collection" visibility: NSFontCollectionVisibilityProcess error: &error],
               "names: show");
        EXPECT([[notified objectForKey: NSFontCollectionActionKey] isEqual: NSFontCollectionWasShown] &&
                       [[notified objectForKey: NSFontCollectionNameKey] isEqual: @"Test Collection"] &&
                       [[notified objectForKey: NSFontCollectionVisibilityKey] unsignedIntegerValue] == NSFontCollectionVisibilityProcess,
               "names: show notification");
        EXPECT([[NSFontCollection allFontCollectionNames] isEqualToArray: [standardNames arrayByAddingObject: @"Test Collection"]],
               "names: quirk, a shown collection is listed after the standard names");
        NSFontCollection *shown = [NSFontCollection fontCollectionWithName: @"Test Collection"];
        EXPECT([[shown matchingDescriptors] count] == [familyMatches count], "names: the shown collection is found");
        EXPECT([NSFontCollection fontCollectionWithName: @"Test Collection" visibility: NSFontCollectionVisibilityUser] != nil,
               "names: quirk, lookup finds a collection shown with the process visibility whichever visibility it names");
        NSMutableFontCollection *shownMutable = [NSMutableFontCollection fontCollectionWithName: @"Test Collection"];
        EXPECT([shownMutable isKindOfClass: [NSMutableFontCollection class]], "names: mutable lookup answers a mutable collection");
        [shownMutable setQueryDescriptors: @[]];
        EXPECT([[[NSFontCollection fontCollectionWithName: @"Test Collection"] matchingDescriptors] count] == [familyMatches count],
               "names: changing a mutable lookup does not change the shown collection");

        EXPECT([NSFontCollection renameFontCollectionWithName: @"Test Collection" visibility: NSFontCollectionVisibilityProcess toName: @"Renamed" error: &error],
               "names: rename");
        EXPECT([[notified objectForKey: NSFontCollectionActionKey] isEqual: NSFontCollectionWasRenamed] &&
                       [[notified objectForKey: NSFontCollectionOldNameKey] isEqual: @"Test Collection"] &&
                       [[notified objectForKey: NSFontCollectionNameKey] isEqual: @"Renamed"],
               "names: rename notification");
        EXPECT([NSFontCollection fontCollectionWithName: @"Test Collection"] == nil && [NSFontCollection fontCollectionWithName: @"Renamed"] != nil,
               "names: renamed");
        error = nil;
        EXPECT([NSFontCollection renameFontCollectionWithName: @"Test Collection" visibility: NSFontCollectionVisibilityProcess toName: @"Other" error: &error] &&
                       error == nil && [NSFontCollection fontCollectionWithName: @"Other"] == nil,
               "names: quirk, renaming an absent collection succeeds and creates nothing");
        EXPECT([NSFontCollection showFontCollection: all withName: @"Taken" visibility: NSFontCollectionVisibilityProcess error: NULL], "names: show another");
        error = nil;
        EXPECT([NSFontCollection renameFontCollectionWithName: @"Renamed" visibility: NSFontCollectionVisibilityProcess toName: @"Taken" error: &error] && error == nil &&
                       [NSFontCollection fontCollectionWithName: @"Renamed"] == nil &&
                       [[[NSFontCollection fontCollectionWithName: @"Taken"] matchingDescriptors] count] == [familyMatches count],
               "names: quirk, renaming onto a shown name replaces it");

        EXPECT([NSFontCollection hideFontCollectionWithName: @"Taken" visibility: NSFontCollectionVisibilityProcess error: &error], "names: hide");
        EXPECT([[notified objectForKey: NSFontCollectionActionKey] isEqual: NSFontCollectionWasHidden], "names: hide notification");
        EXPECT([NSFontCollection fontCollectionWithName: @"Taken"] == nil, "names: hidden");
        error = nil;
        EXPECT([NSFontCollection hideFontCollectionWithName: @"Taken" visibility: NSFontCollectionVisibilityProcess error: &error] && error == nil,
               "names: quirk, hiding an absent collection succeeds");
        EXPECT([NSFontCollection showFontCollection: all withName: @"Taken" visibility: NSFontCollectionVisibilityProcess error: NULL], "names: show another again");
        EXPECT([NSFontCollection showFontCollection: all withName: @"Twice" visibility: NSFontCollectionVisibilityProcess | NSFontCollectionVisibilityUser error: NULL], "names: show in two scopes");
        EXPECT(([[NSFontCollection allFontCollectionNames] indexOfObject: @"Twice"] != NSNotFound && [[NSFontCollection allFontCollectionNames] count] == 6),
               "names: a name shown in two scopes is listed once");
        EXPECT([NSFontCollection hideFontCollectionWithName: @"Twice" visibility: NSFontCollectionVisibilityProcess | NSFontCollectionVisibilityUser error: NULL], "names: hide the two scopes");
        EXPECT([NSFontCollection hideFontCollectionWithName: @"Taken" visibility: NSFontCollectionVisibilityProcess error: NULL], "names: hide the other");
        EXPECT([NSFontCollectionRemoveDuplicatesOption isEqual: @"NSCTFontCollectionRemoveDuplicatesOption"] &&
                       [NSFontCollectionActionKey isEqual: @"NSFontCollectionAction"] &&
                       [NSFontCollectionOldNameKey isEqual: @"NSFontCollectionOldName"],
               "constants: quirk, the string values observed on macOS 26.7.3 and 10.14.4");
        [[NSNotificationCenter defaultCenter] removeObserver: observer];
    }

    if (failures == 0)
        printf("PASS: NSFontCollection\n");
    return failures != 0;
}
