/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import "NSSpellCheckerTagData.h"
#import "NSSpellingViewController.h"
#import <AppKit/AKSpellEngines.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPanel.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSSpellChecker.h>
#import <AppKit/NSViewController.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSOrthography.h>
#import <dispatch/dispatch.h>
#import <Foundation/NSUserDefaults.h>
#import <AppKit/NSPrivateConstants.h>
#import <objc/runtime.h>
#include <math.h>
#include "darling-ustring.h"

// Values observed on macOS 26.1 (black-box probe of the public constants).
NSString *const NSSpellCheckerDidChangeAutomaticTextCompletionNotification = @"NSSpellCheckerDidChangeAutomaticTextCompletionNotification";
NSString *const NSSpellCheckerDidChangeAutomaticTextReplacementNotification =
        @"NSSpellCheckerDidChangeAutomaticTextReplacementNotification";
NSString *const NSSpellCheckerDidChangeAutomaticSpellingCorrectionNotification =
        @"NSSpellCheckerDidChangeAutomaticSpellingCorrectionNotification";
NSString *const NSSpellCheckerDidChangeAutomaticQuoteSubstitutionNotification =
        @"NSSpellCheckerDidChangeAutomaticQuoteSubstitutionNotification";
NSString *const NSSpellCheckerDidChangeAutomaticDashSubstitutionNotification =
        @"NSSpellCheckerDidChangeAutomaticDashSubstitutionNotification";

NSString *const NSTextCheckingOrthographyKey = @"NSTextCheckingOrthographyKey";
NSString *const NSTextCheckingQuotesKey = @"NSTextCheckingQuotesKey";
// Not in the macOS SDK; the name is the one macOS 26.7.3 and Mac OS X 10.14.4 give it.
NSString *const NSTextCheckingInsertionPointKey = @"InsertionPoint";
// Not in the macOS SDK either: an option asking not to capitalize the first
// word. The checker here never capitalizes it, so it has nothing to do. The
// name is the one macOS 26.7.3 gives it.
NSString *const NSTextCheckingSuppressInitialCapitalizationKey = @"SuppressInitialCapitalization";
NSString *const NSTextCheckingReplacementsKey =
        @"NSTextCheckingReplacementsKey";
NSString *const NSTextCheckingReferenceDateKey =
        @"NSTextCheckingReferenceDateKey";
NSString *const NSTextCheckingReferenceTimeZoneKey =
        @"NSTextCheckingReferenceTimeZoneKey";
NSString *const NSTextCheckingDocumentURLKey = @"NSTextCheckingDocumentURLKey";
NSString *const NSTextCheckingDocumentTitleKey =
        @"NSTextCheckingDocumentTitleKey";
NSString *const NSTextCheckingDocumentAuthorKey =
        @"NSTextCheckingDocumentAuthorKey";

// Private: marks text in an attributed string as a completion that is
// suggested inline and not yet accepted. The string was read from the
// exported constant on macOS 26.7.3 (black-box observation; 10.14.4 does not
// export it).
NSString *const NSTextCompletionAttributeName = @"NSTextCompletion";

#define SPELLCHECK_DEBUG 0

// The automatic substitution settings are the user's global preferences; a
// setting nobody has written reads as disabled.
static BOOL automaticSettingEnabled(NSString *key) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey: key];
    return value ? [value boolValue] : NO;
}

// Whether there is a letter or digit in the range. The marks that the alphanumeric set also holds, a variation
// selector for one, are neither.
static BOOL hasLetterOrDigit(NSString *string, NSRange range) {
    NSCharacterSet *alphanumeric = [NSCharacterSet alphanumericCharacterSet];
    NSCharacterSet *marks = [NSCharacterSet nonBaseCharacterSet];

    for (NSUInteger i = range.location; i < NSMaxRange(range); i++) {
        UTF32Char character = [string characterAtIndex: i];
        if (CFStringIsSurrogateHighCharacter(character) && i + 1 < NSMaxRange(range)) {
            unichar low = [string characterAtIndex: i + 1];
            if (CFStringIsSurrogateLowCharacter(low)) {
                character = CFStringGetLongCharacterForSurrogatePair(character, low);
                i++;
            }
        }
        if ([alphanumeric longCharacterIsMember: character] && ![marks longCharacterIsMember: character])
            return YES;
    }
    return NO;
}

// substringWithRange: does not check the range of a CF string in a release build. NSNotFound is past any length.
static void checkRange(NSString *string, NSRange range) {
    NSUInteger length = [string length];

    if (range.location > length || range.length > length - range.location)
        [NSException raise: NSRangeException format: @"The range is not inside the string"];
}

// The checking options that ask for a language.
static NSDictionary *languageOptions(NSString *language) {
    NSDictionary *languageMap =
            [NSDictionary dictionaryWithObject: [NSArray arrayWithObject: language]
                                        forKey: @"Latn"];
    NSOrthography *orthography =
            [NSOrthography orthographyWithDominantScript: @"Latn"
                                             languageMap: languageMap];

    return [NSDictionary dictionaryWithObject: orthography
                                       forKey: NSTextCheckingOrthographyKey];
}

@implementation NSSpellChecker

- init {
    _tagToData = [[NSMutableDictionary alloc] init];
    _learnedWords = [[NSMutableSet alloc] init];
    return self;
}

static char kSubstitutionsAccessoryVCKey;
static char kInstalledAccessoryHeightKey;
static char kBasePanelMinSizeKey;

- (void) dealloc {
    [_tagToData release];
    [_learnedWords release];
    [_language release];
    [_accessoryView release];
    [super dealloc];
}

#pragma mark -
#pragma mark Getting the Spell Checker

+ (id<AKSpellEngine>) _currentSpellEngine {
    return [AKSpellEngines() firstObject];
}

static NSSpellChecker *shared = nil;

+ (NSSpellChecker *) sharedSpellChecker {
    if (shared == nil) {
        shared = [[NSSpellChecker alloc] init];
    }

    return shared;
}

+ (BOOL) sharedSpellCheckerExists {
    return (shared != nil) ? YES : NO;
}

#pragma mark -
#pragma mark Configuring Spell Checkers Languages

- (NSString *) currentLanguage {
    return [[NSLocale currentLocale] localeIdentifier];
}

// A nil language is the one set on the checker, else the user's locale.
- (NSString *) _languageOrDefault: (NSString *) language {
    if (language != nil)
        return language;

    return _language ? _language : [self currentLanguage];
}

- (NSArray *) availableLanguages {
    static NSMutableArray *availableLanguages = nil;
    if (availableLanguages == nil) {
        availableLanguages = [[NSMutableArray alloc] init];

        for (id<AKSpellEngine> engine in AKSpellEngines()) {
            [availableLanguages addObjectsFromArray: [engine languages]];
        }

        [availableLanguages
                sortUsingSelector: @selector(caseInsensitiveCompare:)];
    }

    return availableLanguages;
}

- (NSArray *) userPreferredLanguages {
    static NSMutableArray *userPreferredLanguages = nil;
    if (userPreferredLanguages == nil) {
        userPreferredLanguages = [[NSMutableArray alloc] init];
        NSArray *availableLanguages = [self availableLanguages];
        NSArray *allPreferredLanguages = [NSLocale preferredLanguages];

        for (NSString *language in allPreferredLanguages) {
            if ([availableLanguages containsObject: language]) {
                [userPreferredLanguages addObject: language];
            }
        }
    }
    return userPreferredLanguages;
}

- (BOOL) automaticallyIdentifiesLanguages {
    return _automaticallyIdentifiesLanguages;
}

- (void) setAutomaticallyIdentifiesLanguages: (BOOL) flag {
    _automaticallyIdentifiesLanguages = flag;
}

- (NSString *) language {
    return _language;
}

- (BOOL) setLanguage: (NSString *) language {
    BOOL inPopup = [[self availableLanguages] containsObject: language];
    if ([[self userPreferredLanguages] containsObject: language]) {
        [_language autorelease];
        _language = [language copy];
    }
    return inPopup;
}

#pragma mark -
#pragma mark Managing Panels

- (NSSpellingViewController *) _spellingViewController {
    if (_spellingViewController == nil) {
        _spellingViewController = [[NSSpellingViewController alloc]
                initWithNibName: @"NSSpellingViewController"
                         bundle: [NSBundle bundleForClass:
                                                   [NSSpellingViewController
                                                           class]]];
    }
    return (NSSpellingViewController *) _spellingViewController;
}

- (NSPanel *) spellingPanel {
    if (_spellingPanel == nil) {

        NSSpellingViewController *vc = [self _spellingViewController];

        NSView *view = [vc view];
        NSRect frame = [view frame];
        _spellingPanel =
                [[NSPanel alloc] initWithContentRect: frame
                                           styleMask: NSUtilityWindowMask |
                                                      NSResizableWindowMask |
                                                      NSClosableWindowMask
                                             backing: NSBackingStoreBuffered
                                               defer: YES];

        [_spellingPanel
                setTitle: NSLocalizedStringFromTableInBundle(
                                  @"Spelling", nil,
                                  [NSBundle bundleForClass: [NSSpellChecker
                                                                    class]],
                                  @"The title of the spelling dialog")];
        [view setFrameOrigin: NSMakePoint(0, 10)];
        [[_spellingPanel contentView] addSubview: view];
        [_spellingPanel setMinSize: frame.size];
        if (_accessoryView != nil)
            [self _installAccessoryView: nil];
        [_spellingPanel center];
    }

    return _spellingPanel;
}

- (NSPanel *) substitutionsPanel {
    return _substitutionsPanel;
}

- (void) updateSpellingPanelWithGrammarString: (NSString *) problemString
                                       detail: (NSDictionary *) detail
{
    NSUnimplementedMethod();
}

- (void) updatePanels {
    NSUnimplementedMethod();
}

- (NSView *) accessoryView {
    return _accessoryView;
}

- (void) _installAccessoryView: (NSView *) oldView {
    NSView *content = [_spellingPanel contentView];
    NSNumber *prevHeightObj = objc_getAssociatedObject(self, &kInstalledAccessoryHeightKey);
    CGFloat oldHeight = (oldView != nil && [oldView superview] == content && prevHeightObj != nil)
                                ? (CGFloat) [prevHeightObj doubleValue]
                                : 0.0;
    CGFloat newHeight = _accessoryView != nil ? NSHeight([_accessoryView frame]) : 0.0;
    if (!isfinite(oldHeight) || oldHeight <= 0.0)
        oldHeight = 0.0;
    if (!isfinite(newHeight) || newHeight <= 0.0)
        newHeight = 0.0;

    if (oldView != nil && [oldView superview] == content)
        [oldView removeFromSuperview];

    NSValue *baseMinObj = objc_getAssociatedObject(self, &kBasePanelMinSizeKey);
    if (baseMinObj == nil) {
        baseMinObj = [NSValue valueWithSize: [_spellingPanel minSize]];
        objc_setAssociatedObject(self, &kBasePanelMinSizeKey, baseMinObj,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSSize baseMin = [baseMinObj sizeValue];
    CGFloat newWidth = (_accessoryView != nil && isfinite(NSWidth([_accessoryView frame])) &&
                        NSWidth([_accessoryView frame]) > 0.0)
                               ? NSWidth([_accessoryView frame])
                               : 0.0;
    CGFloat delta = newHeight - oldHeight;

    BOOL resizes = [content autoresizesSubviews];
    [content setAutoresizesSubviews: NO];
    if (delta != 0.0 || newWidth > NSWidth([content bounds])) {
        NSRect panelFrame = [_spellingPanel frame];
        CGFloat nextHeight = panelFrame.size.height + delta;
        if (nextHeight < 0.0)
            nextHeight = 0.0;
        CGFloat appliedDelta = nextHeight - panelFrame.size.height;
        panelFrame.size.height = nextHeight;
        panelFrame.origin.y -= appliedDelta;
        if (newWidth > NSWidth([content bounds]))
            panelFrame.size.width += (newWidth - NSWidth([content bounds]));
        [_spellingPanel setFrame: panelFrame display: NO];
        if (appliedDelta != 0.0) {
            for (NSView *subview in [content subviews]) {
                if (subview != _accessoryView) {
                    NSPoint origin = [subview frame].origin;
                    [subview setFrameOrigin: NSMakePoint(origin.x, origin.y + appliedDelta)];
                }
            }
        }
    }
    [content setAutoresizesSubviews: resizes];

    [_spellingPanel setMinSize: NSMakeSize(MAX(baseMin.width, newWidth),
                                           baseMin.height + newHeight)];

    if (_accessoryView != nil) {
        NSRect f = [_accessoryView frame];
        f.origin.x = 0.0;
        f.origin.y = 0.0;
        [_accessoryView setFrame: f];
        [content addSubview: _accessoryView];
    }

    objc_setAssociatedObject(self, &kInstalledAccessoryHeightKey,
                             [NSNumber numberWithDouble: (double) newHeight],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void) setAccessoryView: (NSView *) view {
    if (_accessoryView == view)
        return;

    NSView *oldView = _accessoryView;
    _accessoryView = [view retain];

    if (_spellingPanel != nil)
        [self _installAccessoryView: oldView];

    [oldView release];
}

- (NSViewController *) substitutionsPanelAccessoryViewController {
    return objc_getAssociatedObject(self, &kSubstitutionsAccessoryVCKey);
}

- (void) setSubstitutionsPanelAccessoryViewController:
        (NSViewController *) viewController
{
    objc_setAssociatedObject(self, &kSubstitutionsAccessoryVCKey, viewController,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark -
#pragma mark Checking Strings for Spelling and Grammar

- (NSInteger) countWordsInString: (NSString *) string
                        language: (NSString *) language
{
    // The words are those of the text views, which do not depend on the
    // language.
    NSAttributedString *text = [[[NSAttributedString alloc]
            initWithString: string ? string : @""] autorelease];
    NSUInteger end = 0, length = [text length];
    NSInteger count = 0;

    while (end < length) {
        NSUInteger start = end;
        end = [text nextWordFromIndex: end forward: YES];
        // Without a further word the end is that of the text, and what is
        // before it has no letter or digit.
        if (hasLetterOrDigit(string, NSMakeRange(start, end - start)))
            count++;
    }

    return count;
}

- (NSRange) checkSpellingOfString: (NSString *) string
                       startingAt: (NSInteger) offset
{
    return [self
             checkSpellingOfString: string
                        startingAt: offset
                          language: nil
                              wrap: NO
            inSpellDocumentWithTag: 0
                         wordCount: NULL];
}

- (NSRange) checkSpellingOfString: (NSString *) string
                       startingAt: (NSInteger) offset
                         language: (NSString *) language
                             wrap: (BOOL) wrap
           inSpellDocumentWithTag: (NSInteger) tag
                        wordCount: (NSInteger *) wordCount
{
    language = [self _languageOrDefault: language];

    NSDictionary *options = language ? languageOptions(language)
                                     : [NSDictionary dictionary];

    NSArray *misspellings = [self _misspellingsInString: string
                                                  range: NSMakeRange(offset, [string length] - offset)
                                                options: options
                                 inSpellDocumentWithTag: tag
                                              wordCount: wordCount];

    return [misspellings count] ? [[misspellings objectAtIndex: 0] range] : NSMakeRange(0, 0);
}

// The engine's spelling results, without those for a learned or ignored word: such a word is acceptable to the user.
- (NSArray *) _misspellingsInString: (NSString *) string
                              range: (NSRange) range
                            options: (NSDictionary *) options
             inSpellDocumentWithTag: (NSInteger) tag
                          wordCount: (NSInteger *) wordCount
{
    NSArray *checking = [self checkString: string
                                    range: range
                                    types: (NSTextCheckingTypes)NSTextCheckingTypeSpelling
                                  options: options
                   inSpellDocumentWithTag: tag
                              orthography: NULL
                                wordCount: wordCount];
    NSArray *ignored = [self ignoredWordsInSpellDocumentWithTag: tag];
    NSMutableArray *misspellings = [NSMutableArray array];

    for (NSTextCheckingResult *result in checking) {
        NSString *word = [string substringWithRange: [result range]];

        if (![self hasLearnedWord: word] && ![ignored containsObject: word])
            [misspellings addObject: result];
    }

    return misspellings;
}

- (NSRange) checkGrammarOfString: (NSString *) string
                      startingAt: (NSInteger) start
                        language: (NSString *) language
                            wrap: (BOOL) wrap
          inSpellDocumentWithTag: (NSInteger) documentTag
                         details: (NSArray **) outDetails
{
    NSUnimplementedMethod();
    return NSMakeRange(0, 0);
}

- (NSArray *) checkString: (NSString *) string
                         range: (NSRange) range
                         types: (NSTextCheckingTypes) types
                       options: (NSDictionary *) options
        inSpellDocumentWithTag: (NSInteger) tag
                   orthography: (NSOrthography **) orthography
                     wordCount: (NSInteger *) wordCount
{
    id<AKSpellEngine> spellEngine = [[self class] _currentSpellEngine];

    /* NSSpellChecker and NSSpellServer have inconsistent API, we accept a range
     * but the server only takes an offset. */
    /* NSSpellChecker returns by ref an orthography, yet NSSpellServer accepts
     * one as argument. */
    /* I guess this isn't one to one and there is some extra work being done in
     * NSSpellChecker. */

#if SPELLCHECK_DEBUG
    NSLog(@"checkString: %@ range: %@ types: %d options: %@", string,
          NSStringFromRange(range), types, options);
#define DEBUG_CHECKSTRING 0
#endif

    NSString *substring = [string substringToIndex: NSMaxRange(range)];

    NSArray *results = [spellEngine
            checkString: substring
                 offset: range.location
                  types: types
                options: options
            orthography: [options objectForKey: NSTextCheckingOrthographyKey]
              wordCount: wordCount];

#if DEBUG_CHECKSTRING
    NSLog(@"    substring: %@", substring);
    NSLog(@"    results: %@", results);
    if (wordCount) {
        NSLog(@"    wordCount: %d", *wordCount);
    }
#endif

    return results;
}

#if defined(NS_BLOCKS) || defined(__BLOCKS__)
- (NSInteger) requestCheckingOfString: (NSString *) stringToCheck
                                range: (NSRange) range
                                types: (NSTextCheckingTypes) checkingTypes
                              options: (NSDictionary *) options
               inSpellDocumentWithTag: (NSInteger) tag
                    completionHandler:
                            (void (^)(NSInteger sequenceNumber,
                                      NSArray *results,
                                      NSOrthography *orthography,
                                      NSInteger wordCount)) completionHandler
{
    static NSInteger lastSequenceNumber = 0;
    NSInteger sequenceNumber =
            __atomic_add_fetch(&lastSequenceNumber, 1, __ATOMIC_RELAXED);
    NSString *string = [[stringToCheck copy] autorelease];
    NSDictionary *checkingOptions = [[options copy] autorelease];

    // The check runs later, on the main queue, so that the spell engine and
    // the document state are only ever used from one thread.
    dispatch_async(dispatch_get_main_queue(), ^{
        NSOrthography *orthography = nil;
        NSInteger wordCount = 0;
        NSArray *results = [self checkString: string
                                       range: range
                                       types: checkingTypes
                                     options: checkingOptions
                      inSpellDocumentWithTag: tag
                                 orthography: &orthography
                                   wordCount: &wordCount];

        if (completionHandler != nil)
            completionHandler(sequenceNumber,
                              results ? results : [NSArray array],
                              orthography, wordCount);
    });

    return sequenceNumber;
}

// The word the candidates replace: the one the selection is in or touches,
// as macOS chooses it (observed on macOS 26.7.3: in "Hello wor" with the
// insertion point at the end, the candidates replace "wor"). It is empty, at
// the selection, when there is no word there.
static NSRange candidateWordRange(NSString *string, NSRange selectedRange) {
    NSMutableCharacterSet *wordCharacters =
            [[[NSCharacterSet alphanumericCharacterSet] mutableCopy] autorelease];
    [wordCharacters addCharactersInString: DARLING_USTR("'\u2019")];

    NSUInteger length = [string length];
    NSUInteger start = MIN(selectedRange.location, length);
    NSUInteger end = MIN(MAX(start, NSMaxRange(selectedRange)), length);
    while (start > 0 &&
           [wordCharacters characterIsMember: [string characterAtIndex: start - 1]])
        start--;
    while (end < length &&
           [wordCharacters characterIsMember: [string characterAtIndex: end]])
        end++;
    return NSMakeRange(start, end - start);
}

// QUIRK: a candidate's replacement string is the word followed by a space,
// so that accepting it also ends the word. Not documented. Evidence:
// black-box observation on macOS 26.7.3 (tier 2): every candidate of
// "I like teh", "Hello wor" and "" ends with one space ("teh ", "the ", ...).
// Test: appkit-spell-checker-candidates.m, "quirk: a candidate ends with a space".
static NSString *candidateReplacement(NSString *word) {
    return [word stringByAppendingString: @" "];
}

- (NSInteger) requestCandidatesForSelectedRange: (NSRange) selectedRange
                                       inString: (NSString *) stringToCheck
                                          types: (NSTextCheckingTypes) checkingTypes
                                        options: (NSDictionary *) options
                         inSpellDocumentWithTag: (NSInteger) tag
                              completionHandler:
                                      (void (^)(NSInteger sequenceNumber,
                                                NSArray<NSTextCheckingResult *> *candidates))
                                              completionHandler
{
    static NSInteger lastSequenceNumber = 0;
    NSInteger sequenceNumber =
            __atomic_add_fetch(&lastSequenceNumber, 1, __ATOMIC_RELAXED);
    NSString *string = [[stringToCheck copy] autorelease];
    void (^handler)(NSInteger, NSArray<NSTextCheckingResult *> *) =
            [[completionHandler copy] autorelease];

    // As for requestCheckingOfString:, the spell engine is used on the main
    // queue. The candidates are the word as typed, then the engine's guesses
    // for it; macOS also offers completions, which are not added here. The
    // handler is called on
    // another queue, as on macOS 26.7.3 (observed).
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMutableArray<NSTextCheckingResult *> *candidates = [NSMutableArray array];
        NSRange wordRange = candidateWordRange(string, selectedRange);
        if (wordRange.length > 0) {
            NSString *word = [string substringWithRange: wordRange];
            NSMutableArray<NSString *> *words = [NSMutableArray arrayWithObject: word];
            for (NSString *guess in [self guessesForWordRange: wordRange
                                                     inString: string
                                                     language: [self language]
                                       inSpellDocumentWithTag: tag])
                if (![words containsObject: guess])
                    [words addObject: guess];
            for (NSString *candidate in words)
                [candidates addObject: [NSTextCheckingResult
                                              correctionCheckingResultWithRange: wordRange
                                                              replacementString: candidateReplacement(candidate)]];
        }

        if (handler != nil)
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
                handler(sequenceNumber, candidates);
            });
    });

    return sequenceNumber;
}
#endif

- (NSArray *) guessesForWord: (NSString *) word {
    if ([word length] == 0)
        return nil;
    return [self guessesForWordRange: NSMakeRange(0, [word length]) inString: word
                            language: [self language] inSpellDocumentWithTag: 0];
}

// nil when the orthography does not tell (macOS 10.14.4 and 27.3); the language is not guessed from the text.
- (NSString *) languageForWordRange: (NSRange) range inString: (NSString *) string
                         orthography: (NSOrthography *) orthography {
    return [orthography dominantLanguage];
}

static BOOL characterIsOneOf(unichar character, const unichar *characters, size_t count) {
    for (size_t i = 0; i < count; i++)
        if (characters[i] == character)
            return YES;
    return NO;
}

// Whether what follows takes the place of the space that completing a word added. Like
// -preventsAutocorrectionBeforeString:language:, it goes by the first character after the word alone.
// QUIRK: the characters. Not documented. Evidence: black-box observation on macOS 10.14.4 and 27.3 (tier 2) with every
// character up to U+00FF and in U+2000-U+206F, which also do not depend on the language or the text before.
// Test: tests/appkit-text-system-apis.m
- (BOOL) deletesAutospaceBetweenString: (NSString *) preceding andString: (NSString *) following
                               language: (NSString *) language {
    static const unichar deleting[] = {' ', '!', ')', ',', '-', '.', '/', ':', ';', '?', ']', '}',
                                       0xA0, 0x203C, 0x203D, 0x2048, 0x2049};
    if ([following length] == 0)
        return NO;
    return characterIsOneOf([following characterAtIndex: 0], deleting, sizeof(deleting) / sizeof(*deleting));
}

- (BOOL) preventsAutocorrectionBeforeString: (NSString *) string language: (NSString *) language {
    static const unichar preventing[] = {'#', '$', '%', '&', '\'', '(', '*', '+', '=', '>', '@', '[', '\\', ']', '^', '_',
                                         '|', 0x2019};
    return [string length] > 0 &&
           characterIsOneOf([string characterAtIndex: 0], preventing, sizeof(preventing) / sizeof(*preventing));
}

+ (BOOL) isAutomaticInlinePredictionEnabled {
    // The current spell engine does not provide inline predictions.
    return NO;
}

- (void) showInlinePredictionForCandidates: (NSArray *) candidates client: (id<NSTextInputClient>) client {
    // There is no inline-prediction presentation service.
}

- (NSArray *) guessesForWordRange: (NSRange) range
                         inString: (NSString *) string
                         language: (NSString *) language
           inSpellDocumentWithTag: (NSInteger) tag
{
    id<AKSpellEngine> spellEngine = [[self class] _currentSpellEngine];

    NSString *word = [string substringWithRange: range];

    return [spellEngine suggestGuessesForWord: word inLanguage: language];
}

#pragma mark -
#pragma mark Managing the Spell-Checking Process

+ (NSInteger) uniqueSpellDocumentTag {
    /* These start at 1, don't change */
    static NSInteger tag = 1;

    return tag++;
}

- (NSSpellCheckerTagData *) _dataForDocumentTag: (NSInteger) tagInt {
    NSNumber *tag = [NSNumber numberWithInteger: tagInt];
    NSSpellCheckerTagData *result = [_tagToData objectForKey: tag];

    if (result == nil) {
        result = [[[NSSpellCheckerTagData alloc] init] autorelease];
        [_tagToData setObject: result forKey: tag];
    }

    return result;
}

- (void) closeSpellDocumentWithTag: (NSInteger) tag {
    [_tagToData removeObjectForKey: [NSNumber numberWithInteger: tag]];
}

- (void) ignoreWord: (NSString *) word inSpellDocumentWithTag: (NSInteger) tag {
    [[self _dataForDocumentTag: tag] ignoreWord: word];
}

- (NSArray *) ignoredWordsInSpellDocumentWithTag: (NSInteger) tag {
    return [[self _dataForDocumentTag: tag] ignoredWords];
}

- (void) setIgnoredWords: (NSArray *) ignoredWords
        inSpellDocumentWithTag: (NSInteger) tag
{
    [[self _dataForDocumentTag: tag] setIgnoredWords: ignoredWords];
}

- (void) setWordFieldStringValue: (NSString *) string {
    [[self _spellingViewController] setWordFieldStringValue: string];
}

- (void) updateSpellingPanelWithMisspelledWord: (NSString *) word {
    NSSpellingViewController *vc = [self _spellingViewController];

    [vc updateSpellingPanelWithMisspelledWord: word];

    // From the docs: If checkSpellingOfString:startingAt: does not find a
    // misspelled word, you should call updateSpellingPanelWithMisspelledWord:
    // with the empty string. This causes the system to beep, letting the user
    // know that the spell check is complete and no misspelled words were found.

    if ([word isEqualToString: @""]) {
        NSBeep();
    }
}

- (NSArray *) completionsForPartialWordRange: (NSRange) partialWordRange
                                    inString: (NSString *) string
                                    language: (NSString *) language
                      inSpellDocumentWithTag: (NSInteger) tag
{
    // Before the engine sees it.
    checkRange(string, partialWordRange);

    language = [self _languageOrDefault: language];

    // The words and their order are the engine's; without one there are none.
    NSArray *completions = [[[self class] _currentSpellEngine]
            suggestCompletionsForPartialWordRange: partialWordRange
                                         inString: string
                                         language: language];

    return completions ? completions : [NSArray array];
}

- (BOOL) hasLearnedWord: (NSString *) word {
    return [_learnedWords containsObject: word];
}

- (void) unlearnWord: (NSString *) word {
    if (word != nil)
        [_learnedWords removeObject: word];
}

- (void) forgetWord: (NSString *) word {
    [self unlearnWord: word];
}

- (void) learnWord: (NSString *) word {
    if (word != nil)
        [_learnedWords addObject: [[word copy] autorelease]];
}

static BOOL languageMatches(NSString *tag, NSString *prefix) {
    return [tag isEqualToString: prefix] ||
           [tag hasPrefix: [prefix stringByAppendingString: @"-"]];
}

- (NSArray *) userQuotesArrayForLanguage: (NSString *) language {
    NSString *lang = [self _languageOrDefault: language];
    if (lang != nil && [lang length] > 0) {
        NSString *lower = [[lang lowercaseString]
                stringByReplacingOccurrencesOfString: @"_"
                                          withString: @"-"];
        if (languageMatches(lower, @"de-ch") || languageMatches(lower, @"fr")) {
            return [NSArray arrayWithObjects: DARLING_USTR("\u00AB"),
                                              DARLING_USTR("\u00BB"),
                                              DARLING_USTR("\u2039"),
                                              DARLING_USTR("\u203A"), nil];
        }
        if (languageMatches(lower, @"de")) {
            return [NSArray arrayWithObjects: DARLING_USTR("\u201E"),
                                              DARLING_USTR("\u201C"),
                                              DARLING_USTR("\u201A"),
                                              DARLING_USTR("\u2018"), nil];
        }
        if (languageMatches(lower, @"ru")) {
            return [NSArray arrayWithObjects: DARLING_USTR("\u00AB"),
                                              DARLING_USTR("\u00BB"),
                                              DARLING_USTR("\u201E"),
                                              DARLING_USTR("\u201C"), nil];
        }
        if (languageMatches(lower, @"ja") || languageMatches(lower, @"zh-hant")) {
            return [NSArray arrayWithObjects: DARLING_USTR("\u300C"),
                                              DARLING_USTR("\u300D"),
                                              DARLING_USTR("\u300E"),
                                              DARLING_USTR("\u300F"), nil];
        }
    }
    return [NSArray arrayWithObjects: DARLING_USTR("\u201C"),
                                      DARLING_USTR("\u201D"),
                                      DARLING_USTR("\u2018"),
                                      DARLING_USTR("\u2019"), nil];
}

- (NSDictionary *) userReplacementsDictionary {
    NSArray *items = [[NSUserDefaults standardUserDefaults]
            arrayForKey: @"NSUserDictionaryReplacementItems"];
    if (![items isKindOfClass: [NSArray class]] || [items count] == 0)
        return [NSDictionary dictionary];

    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (id item in items) {
        if (![item isKindOfClass: [NSDictionary class]])
            continue;
        id onValue = [item objectForKey: @"on"];
        if (onValue != nil &&
            ([onValue isKindOfClass: [NSNumber class]] ||
             [onValue isKindOfClass: [NSString class]]) &&
            ![onValue boolValue])
            continue;
        id key = [item objectForKey: @"replace"];
        id replacement = [item objectForKey: @"with"];
        if ([key isKindOfClass: [NSString class]] && [key length] > 0 &&
            [replacement isKindOfClass: [NSString class]])
            [result setObject: replacement forKey: key];
    }
    return [NSDictionary dictionaryWithDictionary: result];
}

#pragma mark -
#pragma mark Data Detector Interaction

- (NSMenu *) menuForResult: (NSTextCheckingResult *) checkingResult
                    string: (NSString *) checkedString
                   options: (NSDictionary *) options
                atLocation: (NSPoint) location
                    inView: (NSView *) view
{
    id<AKSpellEngine> engine = [[self class] _currentSpellEngine];

    NSMenu *result = [[NSMenu alloc] initWithTitle: @""];

    NSRange range = [checkingResult range];
    NSString *word = [checkedString substringWithRange: range];

    NSArray *guesses = [engine suggestGuessesForWord: word
                                          inLanguage: [self currentLanguage]];

    if ([guesses count] == 0) {
        NSMenuItem *item = [result
                addItemWithTitle:
                        NSLocalizedStringFromTableInBundle(
                                @"< No Suggestions >", nil,
                                [NSBundle
                                        bundleForClass: [NSSpellChecker class]],
                                @"Shown when there are no selections from "
                                @"the spell checker")
                          action: NULL
                   keyEquivalent: @""];
        [item setEnabled: NO];
    } else {
        for (NSString *guess in guesses)
            [result addItemWithTitle: guess
                              action: @selector(changeSpelling:)
                       keyEquivalent: @""];
    }

    [result addItem: [NSMenuItem separatorItem]];

    return result;
}

#pragma mark -
#pragma mark Automatic Spelling Correction

+ (BOOL) isAutomaticSpellingCorrectionEnabled {
    return automaticSettingEnabled(@"NSAutomaticSpellingCorrectionEnabled");
}

#if defined(NS_BLOCKS) || defined(__BLOCKS__)
- (void) showCorrectionIndicatorOfType: (NSCorrectionIndicatorType) type
                         primaryString: (NSString *) primaryString
                    alternativeStrings: (NSArray *) alternativeStrings
                       forStringInRect: (NSRect) rect
                                  view: (NSView *) view
                     completionHandler: (void (^)(NSString *acceptedString))
                                                completionBlock
{
    NSUnimplementedMethod();
}
#endif

- (NSString *) correctionForWordRange: (NSRange) range
                             inString: (NSString *) string
                             language: (NSString *) language
               inSpellDocumentWithTag: (NSInteger) tag
{
    checkRange(string, range);
    NSString *word = [string substringWithRange: range];

    // A learned or ignored word is acceptable to the user.
    if ([word length] == 0 || [self hasLearnedWord: word] ||
        [[self ignoredWordsInSpellDocumentWithTag: tag] containsObject: word])
        return nil;

    language = [self _languageOrDefault: language];

    // Only what the engine's text checking calls a correction of exactly this
    // word; a misspelling or a guess is not one.
    NSArray *results = [self checkString: string
                                   range: range
                                   types: (NSTextCheckingTypes) NSTextCheckingTypeCorrection
                                 options: language ? languageOptions(language) : nil
                  inSpellDocumentWithTag: tag
                             orthography: NULL
                               wordCount: NULL];

    for (NSTextCheckingResult *result in results)
        if ([result resultType] == NSTextCheckingTypeCorrection &&
            NSEqualRanges([result range], range))
            return [result replacementString];

    return nil;
}

- (void) recordResponse: (NSCorrectionResponse) response
                  toCorrection: (NSString *) correction
                       forWord: (NSString *) word
                      language: (NSString *) language
        inSpellDocumentWithTag: (NSInteger) tag
{
    NSUnimplementedMethod();
}

- (void) dismissCorrectionIndicatorForView: (NSView *) view {
    // No correction indicator is ever shown, so there is none to dismiss.
}

#pragma mark -
#pragma mark Automatic Text Replacement

+ (BOOL) isAutomaticTextReplacementEnabled {
    return automaticSettingEnabled(@"NSAutomaticTextReplacementEnabled");
}

#pragma mark -
#pragma mark Automatic Substitution Settings

+ (BOOL) isAutomaticQuoteSubstitutionEnabled {
    return automaticSettingEnabled(@"NSAutomaticQuoteSubstitutionEnabled");
}

+ (BOOL) isAutomaticDashSubstitutionEnabled {
    return automaticSettingEnabled(@"NSAutomaticDashSubstitutionEnabled");
}

+ (BOOL) isAutomaticCapitalizationEnabled {
    return automaticSettingEnabled(@"NSAutomaticCapitalizationEnabled");
}

+ (BOOL) isAutomaticPeriodSubstitutionEnabled {
    return automaticSettingEnabled(@"NSAutomaticPeriodSubstitutionEnabled");
}

+ (BOOL) isAutomaticTextCompletionEnabled {
    return automaticSettingEnabled(@"NSAutomaticTextCompletionEnabled");
}

#pragma mark -
#pragma mark Grammar Checking

// Whether text views check grammar along with spelling when the application has
// not chosen. Observed on macOS 26.7.3: YES, in a process with no preferences
// set; the preference that turns it off there is not known, so Darling's is
// always on. Test: tests/appkit-spellchecker-grammar-checking.m.
+ (BOOL) grammarCheckingEnabled {
    return YES;
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSTextCheckingSuppressAdaptationKey = @"SuppressAdaptation";
