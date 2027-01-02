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

#import <AppKit/NSTextView.h>
#import <AppKit/NSSpellChecker.h>
#import <AppKit/NSTextInputClient.h>
#import <Foundation/Foundation.h>

@class NSCandidateListTouchBarItem;

API_AVAILABLE(macos(10.15))
@protocol NSTextCheckingClient <NSTextInputClient>
- (nullable NSAttributedString *) annotatedSubstringForProposedRange: (NSRange) range
                                                       actualRange: (nullable NSRangePointer) actualRange;
- (void) setAnnotations: (NSDictionary<NSAttributedStringKey, id> *) annotations range: (NSRange) range;
- (void) addAnnotations: (NSDictionary<NSAttributedStringKey, id> *) annotations range: (NSRange) range;
- (void) removeAnnotation: (NSAttributedStringKey) annotationName range: (NSRange) range;
- (void) replaceCharactersInRange: (NSRange) range withAnnotatedString: (NSAttributedString *) annotatedString;
- (void) selectAndShowRange: (NSRange) range;
- (nullable NSView *) viewForRange: (NSRange) range firstRect: (nullable NSRectPointer) firstRect
                       actualRange: (nullable NSRangePointer) actualRange;
- (nullable NSCandidateListTouchBarItem *) candidateListTouchBarItem;
@end

#define _NS_SIDE_NSTextCheckingController 0, 1,
API_AVAILABLE(macos(10.15))
@interface NSTextCheckingController : NSObject {
    id _client;
    NS_EXTRA_IVARS_BEGIN(NSTextCheckingController)
        NSInteger _spellCheckerDocumentTag;
        BOOL _ownsSpellCheckerDocumentTag;
    NS_SIDE_IVARS_END(NSTextCheckingController)
}

- (instancetype) initWithClient: (id<NSTextCheckingClient>) client;
- (void) invalidate;
@property(nullable, readonly, weak) id<NSTextCheckingClient> client;
@property NSInteger spellCheckerDocumentTag;
@property(readonly, copy) NSArray<NSAttributedStringKey> *validAnnotations;

- (void) didChangeTextInRange: (NSRange) range;
- (void) insertedTextInRange: (NSRange) range;
- (void) didChangeSelectedRange;
- (void) considerTextCheckingForRange: (NSRange) range;
- (void) checkTextInRange: (NSRange) range types: (NSTextCheckingTypes) types
                 options: (nullable NSDictionary<NSString *, id> *) options;
- (void) checkTextInDocument: (nullable id) sender;
- (void) checkTextInSelection: (nullable id) sender;
- (void) checkSpelling: (nullable id) sender;
- (void) changeSpelling: (nullable id) sender;
- (void) ignoreSpelling: (nullable id) sender;
- (void) showGuessPanel: (nullable id) sender;
- (void) orderFrontSubstitutionsPanel: (nullable id) sender;
- (void) updateCandidates;
- (nullable NSMenu *) menuAtIndex: (NSUInteger) index clickedOnSelection: (BOOL) clickedOnSelection
                    effectiveRange: (nullable NSRangePointer) effectiveRange;

@end

@interface NSTextView (NSTextCheckingController) <NSTextCheckingClient>
@property(readonly, strong) NSTextCheckingController *textCheckingController API_AVAILABLE(macos(10.15));
@end
