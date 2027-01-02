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

#import <AppKit/NSTouchBarItem.h>
#import <AppKit/NSView.h>

@class NSSegmentedControl;
@protocol NSCandidateListTouchBarItemDelegate, NSTextInputClient;

#define _NS_SIDE_NSCandidateListTouchBarItem 0, 1,
@interface NSCandidateListTouchBarItem<__covariant CandidateType> : NSTouchBarItem {
    NS_EXTRA_IVARS_BEGIN(NSCandidateListTouchBarItem)
        BOOL _allowsCollapsing;
        BOOL _allowsTextInputContextCandidates;
        BOOL _expanded;
        NSArray *_candidates;
        NSSegmentedControl *_candidateControl;
        NSString *_candidateString;
        NSRange _candidateRange;
        NSView<NSTextInputClient> *_client;
        id<NSCandidateListTouchBarItemDelegate> _delegate;
        NSString *_customizationLabel;
#if __BLOCKS__
        id _attributedStringForCandidate;
#endif
    NS_SIDE_IVARS_END(NSCandidateListTouchBarItem)
}

@property BOOL allowsCollapsing;
@property BOOL allowsTextInputContextCandidates;
@property(getter=isCollapsed) BOOL collapsed;
@property(readonly, getter=isCandidateListVisible) BOOL candidateListVisible;
@property(readonly, copy) NSArray<CandidateType> *candidates;
@property(nullable, weak) NSView<NSTextInputClient> *client;
@property(nullable, weak) id<NSCandidateListTouchBarItemDelegate> delegate;
@property(null_resettable, copy) NSString *customizationLabel;
#if __BLOCKS__
@property(nullable, copy) NSAttributedString * _Nonnull (^attributedStringForCandidate)(CandidateType candidate, NSInteger index);
#endif

- (void) setCandidates: (NSArray<CandidateType> *) candidates
      forSelectedRange: (NSRange) selectedRange
              inString: (nullable NSString *) originalString;
- (void) updateWithInsertionPointVisibility: (BOOL) isVisible;

@end

@protocol NSCandidateListTouchBarItemDelegate <NSObject>
@optional
- (void) candidateListTouchBarItem: (NSCandidateListTouchBarItem *) item beginSelectingCandidateAtIndex: (NSInteger) index;
- (void) candidateListTouchBarItem: (NSCandidateListTouchBarItem *) item
changeSelectionFromCandidateAtIndex: (NSInteger) previousIndex toIndex: (NSInteger) index;
- (void) candidateListTouchBarItem: (NSCandidateListTouchBarItem *) item endSelectingCandidateAtIndex: (NSInteger) index;
- (void) candidateListTouchBarItem: (NSCandidateListTouchBarItem *) item changedCandidateListVisibility: (BOOL) isVisible;
@end

@interface NSView (NSCandidateListTouchBarItem)
// nil here; a view that offers candidates overrides it
@property(nullable, readonly, strong) NSCandidateListTouchBarItem *candidateListTouchBarItem API_AVAILABLE(macos(10.12.2));
@end
