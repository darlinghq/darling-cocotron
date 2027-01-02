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

#import <AppKit/NSCandidateListTouchBarItem.h>
#import <AppKit/NSSegmentedControl.h>
#import <AppKit/NSTextInputClient.h>
#import <objc/runtime.h>
#import "NSWeakOwner.h"


@implementation NSView (NSCandidateListTouchBarItem)

- (NSCandidateListTouchBarItem *) candidateListTouchBarItem {
    return nil;
}

@end

@implementation NSCandidateListTouchBarItem

NS_EXTRA_SYNTHESIZE_ASSIGN(NSCandidateListTouchBarItem, allowsCollapsing, _allowsCollapsing, BOOL, allowsCollapsing, setAllowsCollapsing:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSCandidateListTouchBarItem, allowsTextInputContextCandidates, _allowsTextInputContextCandidates, BOOL, allowsTextInputContextCandidates, setAllowsTextInputContextCandidates:)

- (BOOL) isCollapsed {
    return !NS_EXTRA(NSCandidateListTouchBarItem, self)->_expanded;
}

- (void) setCollapsed: (BOOL) collapsed {
    if (collapsed == [self isCollapsed])
        return;
    [self willChangeValueForKey: @"candidateListVisible"];
    NS_EXTRA(NSCandidateListTouchBarItem, self)->_expanded = !collapsed;
    [self didChangeValueForKey: @"candidateListVisible"];

    id<NSCandidateListTouchBarItemDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(candidateListTouchBarItem:changedCandidateListVisibility:)])
        [delegate candidateListTouchBarItem: self changedCandidateListVisibility: !collapsed];
}

- (NSView<NSTextInputClient> *) client {
    return objc_loadWeak((id *) &NS_EXTRA(NSCandidateListTouchBarItem, self)->_client);
}

- (void) setClient: (NSView<NSTextInputClient> *) value {
    storeWeakOwner((id *) &NS_EXTRA(NSCandidateListTouchBarItem, self)->_client, value);
}

- (id<NSCandidateListTouchBarItemDelegate>) delegate {
    return objc_loadWeak((id *) &NS_EXTRA(NSCandidateListTouchBarItem, self)->_delegate);
}

- (void) setDelegate: (id<NSCandidateListTouchBarItemDelegate>) value {
    storeWeakOwner((id *) &NS_EXTRA(NSCandidateListTouchBarItem, self)->_delegate, value);
}


- (NSString *) customizationLabel {
    NSString *label = NS_EXTRA(NSCandidateListTouchBarItem, self)->_customizationLabel;
    return label != nil ? label : @"";
}

- (void) setCustomizationLabel: (NSString *) label {
    NSString *copy = [label copy];
    [NS_EXTRA(NSCandidateListTouchBarItem, self)->_customizationLabel release];
    NS_EXTRA(NSCandidateListTouchBarItem, self)->_customizationLabel = copy;
}

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super initWithIdentifier: identifier]) != nil) {
        [self setAllowsCollapsing: YES];
        [self setAllowsTextInputContextCandidates: YES];
    }
    return self;
}

- (NSArray *) candidates {
    NSArray *candidates = NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidates;
    return candidates != nil ? candidates : [NSArray array];
}

- (void) setCandidates: (NSArray *) candidates forSelectedRange: (NSRange) range inString: (NSString *) string {
    NSArray *list = [candidates copy];
    NSString *text = [string copy];
    [NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidates release];
    [NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidateString release];
    NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidates = list;
    NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidateString = text;
    NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidateRange = range;
    [self _refreshCandidateControl];
}

- (void) _refreshCandidateControl {
    NSSegmentedControl *control = NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidateControl;
    if (control == nil)
        return;

    NSArray *candidates = [self candidates];
    [control setSelectedSegment: -1];
    [control setSegmentCount: [candidates count]];
    NSInteger index = 0;
    for (id candidate in candidates) {
        NSString *label = nil;

        // Text checking results are documented as shown without a formatter.
        if ([candidate isKindOfClass: [NSTextCheckingResult class]])
            label = [candidate replacementString];
        else if ([candidate isKindOfClass: [NSAttributedString class]])
            label = [candidate string];
        else if ([candidate isKindOfClass: [NSString class]])
            label = candidate;
#if __BLOCKS__
        NSAttributedString *(^formatter)(id, NSInteger) = [self attributedStringForCandidate];
        if (formatter != nil)
            label = [formatter(candidate, index) string];
#endif
        [control setLabel: label ?: @"" forSegment: index++];
    }
}

- (void) _chooseCandidate: (NSSegmentedControl *) control {
    NSInteger index = [control selectedSegment];
    NSArray *candidates = [self candidates];
    if (index < 0 || (NSUInteger) index >= [candidates count])
        return;

    id candidate = [candidates objectAtIndex: index];
    id<NSCandidateListTouchBarItemDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(candidateListTouchBarItem:beginSelectingCandidateAtIndex:)])
        [delegate candidateListTouchBarItem: self beginSelectingCandidateAtIndex: index];

    // GUESS (not in the public documentation, not observed): a delegate that hears about the end of the selection
    // puts the text into the client, otherwise the item does.
    if (![delegate respondsToSelector: @selector(candidateListTouchBarItem:endSelectingCandidateAtIndex:)]) {
        NSRange range = NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidateRange;

        if ([candidate isKindOfClass: [NSTextCheckingResult class]]) {
            range = [(NSTextCheckingResult *) candidate range];
            candidate = [candidate replacementString];
        }
        if ([candidate isKindOfClass: [NSString class]] || [candidate isKindOfClass: [NSAttributedString class]])
            [[self client] insertText: candidate replacementRange: range];
    }

    if ([delegate respondsToSelector: @selector(candidateListTouchBarItem:endSelectingCandidateAtIndex:)])
        [delegate candidateListTouchBarItem: self endSelectingCandidateAtIndex: index];
}

- (NSView *) view {
    NSSegmentedControl *control = NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidateControl;
    if (control == nil) {
        control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 160, 24)];
        [control setTrackingMode: NSSegmentSwitchTrackingMomentary];
        [control setTarget: self];
        [control setAction: @selector(_chooseCandidate:)];
        NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidateControl = control;
        [self _refreshCandidateControl];
    }
    return control;
}

#if __BLOCKS__
- (NSAttributedString *(^)(id, NSInteger)) attributedStringForCandidate {
    return NS_EXTRA(NSCandidateListTouchBarItem, self)->_attributedStringForCandidate;
}

- (void) setAttributedStringForCandidate: (NSAttributedString *(^)(id, NSInteger)) formatter {
    id copy = [formatter copy];
    [NS_EXTRA(NSCandidateListTouchBarItem, self)->_attributedStringForCandidate release];
    NS_EXTRA(NSCandidateListTouchBarItem, self)->_attributedStringForCandidate = copy;
    [self _refreshCandidateControl];
}
#endif

// QUIRK: an item that does not allow collapsing stays as it is, also when it was collapsed by hand. Evidence: black-box
// observation on macOS 10.14.4 (tier 2). Test: appkit-controls-touchbar.
- (void) updateWithInsertionPointVisibility: (BOOL) isVisible {
    if ([self allowsCollapsing])
        [self setCollapsed: !isVisible];
}

- (BOOL) isCandidateListVisible {
    return ![self isCollapsed];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil && [coder allowsKeyedCoding]) {
        [self setCustomizationLabel: [coder decodeObjectForKey: @"NSTouchBarItemCustomizationLabel"]];
        [self setAllowsCollapsing: ![coder containsValueForKey: @"NSTouchBarItemAllowsCollapsing"] ||
                  [coder decodeBoolForKey: @"NSTouchBarItemAllowsCollapsing"]];
        [self setAllowsTextInputContextCandidates: ![coder containsValueForKey: @"NSTouchBarItemAllowsInputMethodCandidates"] ||
                  [coder decodeBoolForKey: @"NSTouchBarItemAllowsInputMethodCandidates"]];
        NS_EXTRA(NSCandidateListTouchBarItem, self)->_expanded = [coder containsValueForKey: @"NSTouchBarItemCollapsed"] &&
                ![coder decodeBoolForKey: @"NSTouchBarItemCollapsed"];
        [self setClient: [coder decodeObjectForKey: @"NSTouchBarItemClient"]];
        [self setDelegate: [coder decodeObjectForKey: @"NSTouchBarItemDelegate"]];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeObject: [self customizationLabel] forKey: @"NSTouchBarItemCustomizationLabel"];
        [coder encodeBool: [self allowsCollapsing] forKey: @"NSTouchBarItemAllowsCollapsing"];
        [coder encodeBool: [self allowsTextInputContextCandidates] forKey: @"NSTouchBarItemAllowsInputMethodCandidates"];
        [coder encodeBool: [self isCollapsed] forKey: @"NSTouchBarItemCollapsed"];
        [coder encodeConditionalObject: [self client] forKey: @"NSTouchBarItemClient"];
        [coder encodeConditionalObject: [self delegate] forKey: @"NSTouchBarItemDelegate"];
    }
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSCandidateListTouchBarItem, self)) {
        storeWeakOwner((id *) &NS_EXTRA(NSCandidateListTouchBarItem, self)->_client, nil);
        storeWeakOwner((id *) &NS_EXTRA(NSCandidateListTouchBarItem, self)->_delegate, nil);
        [NS_EXTRA(NSCandidateListTouchBarItem, self)->_customizationLabel release];
        [NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidates release];
        [NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidateString release];
        [NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidateControl setTarget: nil];
        [NS_EXTRA(NSCandidateListTouchBarItem, self)->_candidateControl release];
#if __BLOCKS__
        [NS_EXTRA(NSCandidateListTouchBarItem, self)->_attributedStringForCandidate release];
#endif
    }
    NS_EXTRA_FREE(NSCandidateListTouchBarItem, self);
    [super dealloc];
}

@end
