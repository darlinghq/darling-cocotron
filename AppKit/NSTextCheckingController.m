/*
 This file is part of Darling.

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

#import <AppKit/NSTextCheckingController.h>
#import <AppKit/NSCandidateListTouchBarItem.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSCell.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSTextStorage.h>
#import <AppKit/NSPanel.h>
#import <AppKit/NSView.h>
#import <objc/runtime.h>
#import "NSWeakOwner.h"

static char textCheckingControllerKey;

@interface NSTextView (NSTextCheckingCommands)
- (void) orderFrontSubstitutionsPanel: (id) sender;
@end

static BOOL checkingContainsRange(NSRange outer, NSRange inner) {
    return inner.location != NSNotFound && inner.location >= outer.location &&
           inner.location - outer.location <= outer.length &&
           inner.length <= outer.length - (inner.location - outer.location);
}

@implementation NSTextCheckingController

- (instancetype) initWithClient: (id<NSTextCheckingClient>) client {
    if ((self = [super init]) != nil)
        storeWeakOwner(&_client, client);
    return self;
}

- (id<NSTextCheckingClient>) client {
    return objc_loadWeak(&_client);
}

- (void) _closeOwnedDocumentTag {
    if (NS_EXTRA_ALLOCATED(NSTextCheckingController, self) &&
        NS_EXTRA(NSTextCheckingController, self)->_ownsSpellCheckerDocumentTag) {
        [[NSSpellChecker sharedSpellChecker] closeSpellDocumentWithTag:
             NS_EXTRA(NSTextCheckingController, self)->_spellCheckerDocumentTag];
        NS_EXTRA(NSTextCheckingController, self)->_ownsSpellCheckerDocumentTag = NO;
    }
}

- (void) invalidate {
    [self _closeOwnedDocumentTag];
    if (NS_EXTRA_ALLOCATED(NSTextCheckingController, self))
        NS_EXTRA(NSTextCheckingController, self)->_spellCheckerDocumentTag = 0;
    storeWeakOwner(&_client, nil);
}

- (void) dealloc {
    [self invalidate];
    NS_EXTRA_FREE(NSTextCheckingController, self);
    [super dealloc];
}

- (NSInteger) spellCheckerDocumentTag {
    NSInteger tag = NS_EXTRA(NSTextCheckingController, self)->_spellCheckerDocumentTag;
    id client = [self client];
    if (tag == 0 && client != nil) {
        if ([client isKindOfClass: [NSTextView class]]) {
            tag = [(NSTextView *) client spellCheckerDocumentTag];
        } else {
            tag = [NSSpellChecker uniqueSpellDocumentTag];
            NS_EXTRA(NSTextCheckingController, self)->_spellCheckerDocumentTag = tag;
            NS_EXTRA(NSTextCheckingController, self)->_ownsSpellCheckerDocumentTag = YES;
        }
    }
    return tag;
}

- (void) setSpellCheckerDocumentTag: (NSInteger) tag {
    if (tag == NS_EXTRA(NSTextCheckingController, self)->_spellCheckerDocumentTag)
        return;
    [self _closeOwnedDocumentTag];
    NS_EXTRA(NSTextCheckingController, self)->_spellCheckerDocumentTag = tag;
}

- (NSArray *) validAnnotations {
    // The existing layout manager handles spelling and grammar state.
    return [NSArray arrayWithObject: NSSpellingStateAttributeName];
}

- (NSString *) _readRange: (NSRange) range actualRange: (NSRangePointer) actualRange {
    id<NSTextCheckingClient> client = [self client];
    if (client == nil || range.location == NSNotFound)
        return nil;

    if ([(id) client isKindOfClass: [NSTextView class]]) {
        NSString *text = [(NSTextView *) client string];
        NSUInteger length = [text length];
        if (range.location > length)
            return nil;
        range.length = MIN(range.length, length - range.location);
        if (actualRange != NULL)
            *actualRange = range;
        return [text substringWithRange: range];
    }
    *actualRange = NSMakeRange(NSNotFound, 0);
    NSAttributedString *substring = [client annotatedSubstringForProposedRange: range actualRange: actualRange];
    NSString *text = [substring string];
    if (actualRange->location == NSNotFound)
        return nil;
    actualRange->length = [text length];
    return text;
}

- (void) checkTextInRange: (NSRange) range types: (NSTextCheckingTypes) types options: (NSDictionary *) options {
    NSRange actualRange;
    NSString *string = [self _readRange: range actualRange: &actualRange];
    if ([string length] == 0 || types == 0)
        return;

    id<NSTextCheckingClient> client = [self client];
    NSTextCheckingTypes spellingTypes = types & (NSTextCheckingTypeSpelling | NSTextCheckingTypeGrammar);
    NSTextCheckingTypes substitutionTypes = types & ~spellingTypes;
    if (substitutionTypes != 0 && [(id) client isKindOfClass: [NSTextView class]])
        [(NSTextView *) client checkTextInRange: actualRange types: substitutionTypes options: options];
    if (spellingTypes == 0)
        return;

    NSArray *results = [[NSSpellChecker sharedSpellChecker] checkString: string
                            range: NSMakeRange(0, [string length]) types: spellingTypes options: options
           inSpellDocumentWithTag: [self spellCheckerDocumentTag] orthography: NULL wordCount: NULL];
    [client removeAnnotation: NSSpellingStateAttributeName range: actualRange];
    for (NSTextCheckingResult *result in results) {
        NSRange found = [result range];
        if (!checkingContainsRange(NSMakeRange(0, [string length]), found))
            continue;

        NSInteger flag;
        switch ([result resultType]) {
            case NSTextCheckingTypeSpelling: flag = NSSpellingStateSpellingFlag; break;
            case NSTextCheckingTypeGrammar: flag = NSSpellingStateGrammarFlag; break;
            default: continue;
        }
        found.location += actualRange.location;
        NSDictionary *annotations = [NSDictionary dictionaryWithObject: [NSNumber numberWithInteger: flag]
                                                                 forKey: NSSpellingStateAttributeName];
        [client addAnnotations: annotations range: found];
    }
}

- (void) checkTextInDocument: (id) sender {
    [self checkTextInRange: NSMakeRange(0, NSUIntegerMax)
                    types: NSTextCheckingTypeSpelling | NSTextCheckingTypeGrammar options: nil];
}

- (void) checkTextInSelection: (id) sender {
    [self checkTextInRange: [[self client] selectedRange]
                    types: NSTextCheckingTypeSpelling | NSTextCheckingTypeGrammar options: nil];
}

- (void) considerTextCheckingForRange: (NSRange) range {
    id client = [self client];
    if ([client isKindOfClass: [NSTextView class]] && ![(NSTextView *) client isContinuousSpellCheckingEnabled])
        return;
    [self checkTextInRange: range types: (NSTextCheckingTypes) NSTextCheckingTypeSpelling options: nil];
}

- (void) didChangeTextInRange: (NSRange) range {
    [self considerTextCheckingForRange: range];
}

- (void) insertedTextInRange: (NSRange) range {
    [self didChangeTextInRange: range];
}

- (void) didChangeSelectedRange {
    [self updateCandidates];
}

- (void) checkSpelling: (id) sender {
    id client = [self client];
    if ([client respondsToSelector: @selector(checkSpelling:)] &&
        NS_EXTRA(NSTextCheckingController, self)->_spellCheckerDocumentTag == 0) {
        [client checkSpelling: sender];
        return;
    }

    NSRange actual;
    NSString *text = [self _readRange: NSMakeRange(0, NSUIntegerMax) actualRange: &actual];
    if ([text length] == 0)
        return;
    NSRange selection = [client selectedRange];
    NSUInteger offset = checkingContainsRange(actual, selection) ? NSMaxRange(selection) - actual.location : 0;
    NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];
    NSRange found = [checker checkSpellingOfString: text startingAt: offset language: nil wrap: YES
                            inSpellDocumentWithTag: [self spellCheckerDocumentTag] wordCount: NULL];
    if (found.length > 0 && checkingContainsRange(NSMakeRange(0, [text length]), found)) {
        [checker updateSpellingPanelWithMisspelledWord: [text substringWithRange: found]];
        found.location += actual.location;
        [client selectAndShowRange: found];
    } else {
        [checker updateSpellingPanelWithMisspelledWord: @""];
    }
}

- (void) changeSpelling: (id) sender {
    id client = [self client];
    if ([client respondsToSelector: @selector(changeSpelling:)]) {
        [client changeSpelling: sender];
    } else {
        NSString *replacement = [sender respondsToSelector: @selector(selectedCell)]
                ? [[(NSControl *) sender selectedCell] stringValue] : nil;
        if (replacement != nil) {
            NSAttributedString *text = [[[NSAttributedString alloc] initWithString: replacement] autorelease];
            [client replaceCharactersInRange: [client selectedRange] withAnnotatedString: text];
        }
    }
}

- (void) ignoreSpelling: (id) sender {
    NSString *word = [sender respondsToSelector: @selector(selectedCell)]
            ? [[(NSControl *) sender selectedCell] stringValue] : nil;
    if ([word length] != 0)
        [[NSSpellChecker sharedSpellChecker] ignoreWord: word inSpellDocumentWithTag: [self spellCheckerDocumentTag]];
}

- (void) showGuessPanel: (id) sender {
    id client = [self client];
    if ([client respondsToSelector: @selector(showGuessPanel:)])
        [client showGuessPanel: sender];
    else
        [[[NSSpellChecker sharedSpellChecker] spellingPanel] makeKeyAndOrderFront: sender];
}

- (void) orderFrontSubstitutionsPanel: (id) sender {
    id client = [self client];
    if ([client respondsToSelector: @selector(orderFrontSubstitutionsPanel:)])
        [client orderFrontSubstitutionsPanel: sender];
    else
        [[[NSSpellChecker sharedSpellChecker] substitutionsPanel] orderFront: sender];
}

- (void) updateCandidates {
    id<NSTextCheckingClient> client = [self client];
    NSCandidateListTouchBarItem *item = [client candidateListTouchBarItem];
    if (item == nil)
        return;

    NSRange range;
    NSString *text = [self _readRange: NSMakeRange(0, NSUIntegerMax) actualRange: &range];
    NSRange selected = [client selectedRange];
    if (text == nil || !checkingContainsRange(range, selected)) {
        [item setCandidates: [NSArray array] forSelectedRange: NSMakeRange(0, 0) inString: nil];
        return;
    }
    selected.location -= range.location;
    NSRange word = selected;
    if (word.length == 0) {
        NSCharacterSet *letters = [NSCharacterSet letterCharacterSet];
        while (word.location > 0 && [letters characterIsMember: [text characterAtIndex: word.location - 1]])
            word.location--;
        word.length = selected.location - word.location;
    }
    NSArray *candidates = [[NSSpellChecker sharedSpellChecker] completionsForPartialWordRange: word
                                inString: text language: nil inSpellDocumentWithTag: [self spellCheckerDocumentTag]];
    [item setCandidates: candidates ?: [NSArray array] forSelectedRange: selected inString: text];
}

// QUIRK: with nothing to offer there is an empty menu, and the effective range is the word at the index. Not documented.
// Evidence: black-box observation on macOS 26.7.3 and 27.3 (tier 2). Test: test_quirk_text_checking_menu in
// tests/appkit-controls-properties.m
- (NSMenu *) menuAtIndex: (NSUInteger) index clickedOnSelection: (BOOL) clickedOnSelection
           effectiveRange: (NSRangePointer) effectiveRange {
    if (effectiveRange != NULL)
        *effectiveRange = NSMakeRange(NSNotFound, 0);

    NSRange actual;
    NSString *string = [self _readRange: NSMakeRange(0, NSUIntegerMax) actualRange: &actual];
    if ([string length] == 0 || !checkingContainsRange(actual, NSMakeRange(index, 1)))
        return nil;

    NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];
    NSArray *results = [checker checkString: string range: NSMakeRange(0, [string length])
                                      types: (NSTextCheckingTypes) NSTextCheckingTypeSpelling options: nil
                     inSpellDocumentWithTag: [self spellCheckerDocumentTag] orthography: NULL wordCount: NULL];
    if (effectiveRange != NULL) {
        NSRange word = [[[[NSAttributedString alloc] initWithString: string] autorelease]
                doubleClickAtIndex: index - actual.location];
        *effectiveRange = NSMakeRange(word.location + actual.location, word.length);
    }
    for (NSTextCheckingResult *result in results) {
        NSRange found = [result range];
        if (NSLocationInRange(index - actual.location, found) && checkingContainsRange(NSMakeRange(0, [string length]), found)) {
            found.location += actual.location;
            NSRect rect = NSZeroRect;
            NSView *view = [[self client] viewForRange: found firstRect: &rect actualRange: NULL];
            if (effectiveRange != NULL)
                *effectiveRange = found;
            return [checker menuForResult: result string: string options: nil atLocation: rect.origin inView: view];
        }
    }
    return [[[NSMenu alloc] initWithTitle: @""] autorelease];
}

@end

@implementation NSTextView (NSTextCheckingController)

- (NSTextCheckingController *) textCheckingController {
    NSTextCheckingController *controller = objc_getAssociatedObject(self, &textCheckingControllerKey);
    if (controller == nil) {
        controller = [[[NSTextCheckingController alloc] initWithClient: (id<NSTextCheckingClient>) self] autorelease];
        objc_setAssociatedObject(self, &textCheckingControllerKey, controller, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return controller;
}

// QUIRK: the range is widened to whole paragraphs, and NSNotFound stands for the whole text. Documented is only that the
// range may be adjusted. Evidence: black-box observation on macOS 26.7.3 and 27.3 (tier 2). Test:
// test_quirk_annotated_substring in tests/appkit-controls-properties.m
- (NSAttributedString *) annotatedSubstringForProposedRange: (NSRange) range actualRange: (NSRangePointer) actualRange {
    NSString *text = [self string];
    NSUInteger length = [text length];

    if (range.location == NSNotFound)
        range = NSMakeRange(0, length);
    if (range.location > length || length == 0) {
        if (actualRange != NULL)
            *actualRange = NSMakeRange(NSNotFound, 0);
        return nil;
    }
    range.length = MIN(range.length, length - range.location);
    range = [text paragraphRangeForRange: range];
    if (actualRange != NULL)
        *actualRange = range;
    return [[self textStorage] attributedSubstringFromRange: range];
}

- (void) setAnnotations: (NSDictionary *) annotations range: (NSRange) range {
    [self setSpellingState: [[annotations objectForKey: NSSpellingStateAttributeName] integerValue] range: range];
}

- (void) addAnnotations: (NSDictionary *) annotations range: (NSRange) range {
    if ([annotations objectForKey: NSSpellingStateAttributeName] != nil)
        [self setAnnotations: annotations range: range];
}

- (void) removeAnnotation: (NSAttributedStringKey) annotationName range: (NSRange) range {
    if ([annotationName isEqualToString: NSSpellingStateAttributeName])
        [self setSpellingState: 0 range: range];
}

- (void) replaceCharactersInRange: (NSRange) range withAnnotatedString: (NSAttributedString *) string {
    [self insertText: string replacementRange: range];
}

- (void) selectAndShowRange: (NSRange) range {
    [self setSelectedRange: range];
    [self scrollRangeToVisible: range];
}

- (NSView *) viewForRange: (NSRange) range firstRect: (NSRectPointer) rect actualRange: (NSRangePointer) actualRange {
    if (rect != NULL)
        *rect = [self firstRectForCharacterRange: range actualRange: actualRange];
    else if (actualRange != NULL)
        *actualRange = range;
    return self;
}

- (NSCandidateListTouchBarItem *) candidateListTouchBarItem {
    // The text view exposes no candidate item unless a subclass supplies one.
    return nil;
}

@end
