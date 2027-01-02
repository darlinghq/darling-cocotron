/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

#import <AppKit/NSTextFinder.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSSearchField.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow.h>
#import "NSFindSearch.h"

// What the find bar view tells its finder.
@interface NSTextFinder (NSTextFinderBar)
- (void) _barSearchStringDidChange: (NSString *) string;
@end

// The find bar: the layout is this class's own (the documentation only says the finder shows a bar with a search
// field, buttons to move between matches, and a replace row that can be shown and hidden).
static const CGFloat NSTextFinderBarRowHeight = 28;
static const CGFloat NSTextFinderBarMargin = 8;
static const CGFloat NSTextFinderBarButtonWidth = 88;

@interface _NSTextFinderBarView : NSView {
    NSTextFinder *_finder;
    NSSearchField *_searchField;
    NSTextField *_replaceField;
    NSButton *_previousButton;
    NSButton *_nextButton;
    NSButton *_doneButton;
    NSButton *_replaceButton;
    NSButton *_replaceAllButton;
    BOOL _replaceVisible;
}
// Not retained: the finder owns the bar.
@property(assign) NSTextFinder *finder;
@property(readonly) NSSearchField *searchField;
@property(readonly) NSTextField *replaceField;
@property(nonatomic, getter=isReplaceVisible) BOOL replaceVisible;
@end

@implementation _NSTextFinderBarView

@synthesize finder = _finder, searchField = _searchField, replaceField = _replaceField;

- (NSButton *) _buttonWithTitle: (NSString *) title action: (SEL) action {
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, NSTextFinderBarButtonWidth, 22)];

    [button setTitle: title];
    [button setBezelStyle: NSRoundedBezelStyle];
    [button setTarget: self];
    [button setAction: action];
    [self addSubview: button];
    return [button autorelease];
}

- initWithFrame: (NSRect) frame {
    frame.size.height = NSTextFinderBarRowHeight;
    self = [super initWithFrame: frame];
    _searchField = [[NSSearchField alloc] initWithFrame: NSZeroRect];
    [_searchField setDelegate: self];
    [_searchField setTarget: self];
    [_searchField setAction: @selector(next:)];
    [self addSubview: _searchField];
    _replaceField = [[NSTextField alloc] initWithFrame: NSZeroRect];
    [_replaceField setPlaceholderString: @"Replace"];
    [self addSubview: _replaceField];

    _previousButton = [self _buttonWithTitle: @"Previous" action: @selector(previous:)];
    _nextButton = [self _buttonWithTitle: @"Next" action: @selector(next:)];
    _doneButton = [self _buttonWithTitle: @"Done" action: @selector(done:)];
    _replaceButton = [self _buttonWithTitle: @"Replace" action: @selector(replace:)];
    _replaceAllButton = [self _buttonWithTitle: @"Replace All" action: @selector(replaceAll:)];
    [self setReplaceVisible: NO];
    return self;
}

- (void) dealloc {
    [_searchField setDelegate: nil];
    [_searchField release];
    [_replaceField release];
    [super dealloc];
}

- (BOOL) isFlipped {
    return YES;
}

- (BOOL) isReplaceVisible {
    return _replaceVisible;
}

- (void) _layoutControls {
    NSRect bounds = [self bounds];
    CGFloat x = NSMaxX(bounds) - NSTextFinderBarMargin;
    CGFloat inset = (NSTextFinderBarRowHeight - 22) / 2;

    // The find row: field, Previous, Next, Done from the left; the replace row below it.
    x -= NSTextFinderBarButtonWidth;
    [_doneButton setFrame: NSMakeRect(x, inset, NSTextFinderBarButtonWidth, 22)];
    x -= NSTextFinderBarButtonWidth;
    [_nextButton setFrame: NSMakeRect(x, inset, NSTextFinderBarButtonWidth, 22)];
    x -= NSTextFinderBarButtonWidth;
    [_previousButton setFrame: NSMakeRect(x, inset, NSTextFinderBarButtonWidth, 22)];
    [_searchField setFrame: NSMakeRect(NSTextFinderBarMargin, inset,
            MAX(x - 2 * NSTextFinderBarMargin, 40), 22)];

    x = NSMaxX(bounds) - NSTextFinderBarMargin - NSTextFinderBarButtonWidth;
    CGFloat y = NSTextFinderBarRowHeight + inset;
    [_replaceAllButton setFrame: NSMakeRect(x, y, NSTextFinderBarButtonWidth, 22)];
    x -= NSTextFinderBarButtonWidth;
    [_replaceButton setFrame: NSMakeRect(x, y, NSTextFinderBarButtonWidth, 22)];
    [_replaceField setFrame: NSMakeRect(NSTextFinderBarMargin, y,
            MAX(x - 2 * NSTextFinderBarMargin, 40), 22)];
}

- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    [self _layoutControls];
}

// Shows or hides the replace row; the bar is as high as its rows.
- (void) setReplaceVisible: (BOOL) visible {
    _replaceVisible = visible;
    for (NSView *view in [NSArray arrayWithObjects: _replaceField, _replaceButton, _replaceAllButton, nil])
        [view setHidden: !visible];
    NSRect frame = [self frame];
    frame.size.height = NSTextFinderBarRowHeight * (visible ? 2 : 1);
    [self setFrame: frame];
    [self _layoutControls];
}

- (void) drawRect: (NSRect) rect {
    [[NSColor windowBackgroundColor] setFill];
    NSRectFill(rect);
    [[NSColor separatorColor] setFill];
    NSRectFill(NSMakeRect(0, NSMaxY([self bounds]) - 1, [self bounds].size.width, 1));
}

- (void) previous: (id) sender {
    [_finder performAction: NSTextFinderActionPreviousMatch];
}

- (void) next: (id) sender {
    [_finder performAction: NSTextFinderActionNextMatch];
}

- (void) done: (id) sender {
    [_finder performAction: NSTextFinderActionHideFindInterface];
}

- (void) replace: (id) sender {
    [_finder performAction: NSTextFinderActionReplace];
}

- (void) replaceAll: (id) sender {
    [_finder performAction: NSTextFinderActionReplaceAll];
}

// A menu item's action reaches the bar when the search field has the focus.
- (void) performTextFinderAction: (id) sender {
    [_finder performAction: [sender tag]];
}

- (void) controlTextDidChange: (NSNotification *) note {
    if ([note object] == _searchField)
        [_finder _barSearchStringDidChange: [_searchField stringValue]];
}

@end

// GUESS: the documentation names the keys but not their values.
NSString *const NSTextFinderCaseInsensitiveKey = @"NSTextFinderCaseInsensitiveKey";
NSString *const NSTextFinderMatchingTypeKey = @"NSTextFinderMatchingTypeKey";

// A word is a run of letters and digits; the documentation does not define it more closely.
static BOOL NSTextFinderIsWordCharacter(NSString *string, NSUInteger index) {
    return [[NSCharacterSet alphanumericCharacterSet] characterIsMember: [string characterAtIndex: index]];
}

static BOOL NSTextFinderMatchFits(NSString *string, NSRange found, NSTextFinderMatchingType type) {
    BOOL startsWord = found.location == 0 || !NSTextFinderIsWordCharacter(string, found.location - 1);
    BOOL endsWord = NSMaxRange(found) == [string length] || !NSTextFinderIsWordCharacter(string, NSMaxRange(found));

    switch (type) {
    case NSTextFinderMatchingTypeStartsWith:
        return startsWord;
    case NSTextFinderMatchingTypeEndsWith:
        return endsWord;
    case NSTextFinderMatchingTypeFullWord:
        return startsWord && endsWord;
    default:
        return YES;
    }
}

// The first match inside range.
static NSRange NSTextFinderFind(NSString *string, NSString *find, NSRange range, BOOL ignoreCase,
                                NSTextFinderMatchingType type)
{
    NSStringCompareOptions options = ignoreCase ? NSCaseInsensitiveSearch : 0;

    while (range.length > 0) {
        NSRange found = [string rangeOfString: find options: options range: range];

        if (found.location == NSNotFound)
            break;
        if (NSTextFinderMatchFits(string, found, type))
            return found;
        range = NSMakeRange(found.location + 1, NSMaxRange(range) - found.location - 1);
    }
    return NSMakeRange(NSNotFound, 0);
}

@implementation NSTextFinder

NS_EXTRA_SYNTHESIZE_ASSIGN(NSTextFinder, client, _client, id<NSTextFinderClient>, client, setClient:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSTextFinder, findBarContainer, _findBarContainer, id<NSTextFinderBarContainer>, findBarContainer, setFindBarContainer:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSTextFinder, incrementalSearchingEnabled, _incrementalSearchingEnabled, BOOL, isIncrementalSearchingEnabled, setIncrementalSearchingEnabled:)

- (BOOL) incrementalSearchingEnabled {
    return [self isIncrementalSearchingEnabled];
}

NS_EXTRA_SYNTHESIZE_ASSIGN(NSTextFinder, incrementalSearchingShouldDimContentView, _incrementalSearchingShouldDimContentView, BOOL, incrementalSearchingShouldDimContentView, setIncrementalSearchingShouldDimContentView:)

- (void) dealloc {
    NSView *bar = NS_EXTRA(NSTextFinder, self)->_findBarView;

    [_NSFindPanelController forgetTarget: self];

    [(_NSTextFinderBarView *) bar setFinder: nil];
    [bar removeFromSuperview];
    [bar release];
    NS_EXTRA_FREE(NSTextFinder, self);
    [super dealloc];
}

NS_EXTRA_SYNTHESIZE_ASSIGN(NSTextFinder, findIndicatorNeedsUpdate, _findIndicatorNeedsUpdate, BOOL, findIndicatorNeedsUpdate, setFindIndicatorNeedsUpdate:)

- (NSArray *) incrementalMatchRanges {
    return [NSArray array];
}

+ (void) drawIncrementalMatchHighlightInRect: (NSRect) rect {
}

- (id) initWithCoder: (NSCoder *) coder {
    return [self init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
}

- (void) noteClientStringWillChange { }

- (void) cancelFindIndicator { }

// The search string and options are the ones on the find pasteboard, shared with the other finders.
- (NSPasteboard *) _findPasteboard {
    return [NSPasteboard pasteboardWithName: NSPasteboardNameFind];
}

- (NSString *) _searchString {
    return [[self _findPasteboard] stringForType: NSPasteboardTypeString];
}

- (void) _setSearchString: (NSString *) string {
    NSPasteboard *pasteboard = [self _findPasteboard];
    id options = [pasteboard propertyListForType: NSPasteboardTypeTextFinderOptions];
    NSMutableArray *types = [NSMutableArray arrayWithObject: NSPasteboardTypeString];

    if (options != nil)
        [types addObject: NSPasteboardTypeTextFinderOptions];
    [pasteboard declareTypes: types owner: nil];
    [pasteboard setString: string forType: NSPasteboardTypeString];
    if (options != nil)
        [pasteboard setPropertyList: options forType: NSPasteboardTypeTextFinderOptions];
}

- (NSString *) _clientString {
    id client = NS_EXTRA(NSTextFinder, self)->_client;

    if ([client respondsToSelector: @selector(string)])
        return [client string];
    if (![client respondsToSelector: @selector(stringLength)] ||
        ![client respondsToSelector: @selector(stringAtIndex:effectiveRange:endsWithSearchBoundary:)])
        return nil;

    NSMutableString *all = [NSMutableString string];
    NSUInteger length = [client stringLength];

    for (NSUInteger index = 0; index < length;) {
        NSRange range = NSMakeRange(0, 0);
        BOOL boundary = NO;
        NSString *chunk = [client stringAtIndex: index effectiveRange: &range endsWithSearchBoundary: &boundary];

        if ([chunk length] == 0 || range.location > index || NSMaxRange(range) <= index)
            break;
        [all appendString: [chunk substringFromIndex: index - range.location]];
        index = NSMaxRange(range);
    }
    return all;
}

- (NSRange) _firstSelectedRange {
    id client = NS_EXTRA(NSTextFinder, self)->_client;

    NSRange range = NSMakeRange(0, 0);

    if ([client respondsToSelector: @selector(firstSelectedRange)])
        range = [client firstSelectedRange];
    // a stale selection past the end of the string becomes an insertion point at the end
    NSUInteger length = [[self _clientString] length];

    if (range.location > length)
        range = NSMakeRange(length, 0);
    else if (NSMaxRange(range) > length)
        range.length = length - range.location;
    return range;
}

- (NSArray *) _selectedRanges {
    id client = NS_EXTRA(NSTextFinder, self)->_client;

    if ([client respondsToSelector: @selector(selectedRanges)])
        return [client selectedRanges];
    return [NSArray arrayWithObject: [NSValue valueWithRange: [self _firstSelectedRange]]];
}

- (void) _select: (NSArray *) ranges {
    id client = NS_EXTRA(NSTextFinder, self)->_client;

    if (![client respondsToSelector: @selector(setSelectedRanges:)] || [ranges count] == 0)
        return;
    if ([client respondsToSelector: @selector(allowsMultipleSelection)] && ![client allowsMultipleSelection])
        ranges = [ranges subarrayWithRange: NSMakeRange(0, 1)];
    [client setSelectedRanges: ranges];
    if ([client respondsToSelector: @selector(scrollRangeToVisible:)])
        [client scrollRangeToVisible: [[ranges objectAtIndex: 0] rangeValue]];
}

// The matches of the search string inside range, in order.
- (NSArray *) _matchesInRange: (NSRange) range ofString: (NSString *) string {
    NSString *find = [self _searchString];
    NSDictionary *options = [[self _findPasteboard] propertyListForType: NSPasteboardTypeTextFinderOptions];
    BOOL ignoreCase = YES;
    NSTextFinderMatchingType type = NSTextFinderMatchingTypeContains;
    NSMutableArray *matches = [NSMutableArray array];

    if ([options isKindOfClass: [NSDictionary class]]) {
        id caseKey = [options objectForKey: NSTextFinderCaseInsensitiveKey];
        id typeKey = [options objectForKey: NSTextFinderMatchingTypeKey];

        if ([caseKey isKindOfClass: [NSNumber class]])
            ignoreCase = [caseKey boolValue];
        if ([typeKey isKindOfClass: [NSNumber class]])
            type = [typeKey integerValue];
    }
    if ([find length] == 0)
        return matches;
    for (;;) {
        NSRange found = NSTextFinderFind(string, find, range, ignoreCase, type);

        if (found.location == NSNotFound)
            return matches;
        [matches addObject: [NSValue valueWithRange: found]];
        range = NSMakeRange(NSMaxRange(found), NSMaxRange(range) - NSMaxRange(found));
    }
}

// The match at or after (before, backwards) start, wrapping around the end (the start) of the string.
- (NSRange) _matchFrom: (NSUInteger) start backwards: (BOOL) backwards ofString: (NSString *) string {
    NSArray *all = [self _matchesInRange: NSMakeRange(0, [string length]) ofString: string];
    NSRange result = NSMakeRange(NSNotFound, 0);

    for (NSValue *value in all) {
        NSRange range = [value rangeValue];

        if (backwards ? NSMaxRange(range) <= start : range.location >= start)
            result = range;
        if (!backwards && result.location != NSNotFound)
            break;
    }
    if (result.location == NSNotFound && [all count] > 0)
        result = [[all objectAtIndex: backwards ? [all count] - 1 : 0] rangeValue];
    return result;
}

- (void) _findFrom: (NSUInteger) start backwards: (BOOL) backwards {
    NSString *string = [self _clientString];
    id client = NS_EXTRA(NSTextFinder, self)->_client;

    if ([client respondsToSelector: @selector(isSelectable)] && ![client isSelectable])
        return;
    NSRange found = [self _matchFrom: MIN(start, [string length]) backwards: backwards ofString: string];

    // The documentation says nothing of a sound or other sign when nothing is found; the selection stays.
    if (found.location != NSNotFound)
        [self _select: [NSArray arrayWithObject: [NSValue valueWithRange: found]]];
}

- (void) _barSearchStringDidChange: (NSString *) string {
    [self _setSearchString: string];
    if (NS_EXTRA(NSTextFinder, self)->_incrementalSearchingEnabled && [string length] > 0)
        [self _findFrom: [self _firstSelectedRange].location backwards: NO];
}

- (NSString *) _replacementString {
    return [[(_NSTextFinderBarView *) NS_EXTRA(NSTextFinder, self)->_findBarView replaceField] stringValue];
}

// Replacing needs the replace row of the bar, which holds the replacement string, and an editable client.
- (BOOL) _canReplace {
    id client = NS_EXTRA(NSTextFinder, self)->_client;

    if (![(_NSTextFinderBarView *) NS_EXTRA(NSTextFinder, self)->_findBarView isReplaceVisible])
        return NO;
    if (![client respondsToSelector: @selector(replaceCharactersInRange:withString:)])
        return NO;
    return ![client respondsToSelector: @selector(isEditable)] || [client isEditable];
}

// Replaces each of the ranges (ascending, not overlapping) with the replacement string; the number replaced.
- (NSUInteger) _replaceRanges: (NSArray *) ranges {
    id client = NS_EXTRA(NSTextFinder, self)->_client;
    NSString *replacement = [self _replacementString];
    NSMutableArray *strings = [NSMutableArray array];

    if (replacement == nil || [ranges count] == 0 || ![self _canReplace])
        return 0;
    for (NSUInteger i = 0; i < [ranges count]; i++)
        [strings addObject: replacement];
    if ([client respondsToSelector: @selector(shouldReplaceCharactersInRanges:withStrings:)] &&
        ![client shouldReplaceCharactersInRanges: ranges withStrings: strings])
        return 0;
    for (NSValue *value in [ranges reverseObjectEnumerator])
        [client replaceCharactersInRange: [value rangeValue] withString: replacement];
    if ([client respondsToSelector: @selector(didReplaceCharacters)])
        [client didReplaceCharacters];
    return [ranges count];
}

// The matches inside the selection, or the whole string.
- (NSArray *) _matchesInSelection: (BOOL) inSelection {
    NSString *string = [self _clientString];
    NSMutableArray *matches = [NSMutableArray array];

    if (!inSelection)
        return [self _matchesInRange: NSMakeRange(0, [string length]) ofString: string];
    for (NSValue *value in [self _selectedRanges]) {
        NSRange range = [value rangeValue];

        if (NSMaxRange(range) <= [string length])
            [matches addObjectsFromArray: [self _matchesInRange: range ofString: string]];
    }
    return matches;
}

- (void) _replaceSelection {
    NSRange selection = [self _firstSelectedRange];

    if (selection.length == 0 || [self _replaceRanges: [NSArray arrayWithObject: [NSValue valueWithRange: selection]]] == 0)
        return;
    [self _select: [NSArray arrayWithObject: [NSValue valueWithRange:
            NSMakeRange(selection.location + [[self _replacementString] length], 0)]]];
}

- (_NSTextFinderBarView *) _barViewCreatingIfNeeded {
    _NSTextFinderBarView *bar = (_NSTextFinderBarView *) NS_EXTRA(NSTextFinder, self)->_findBarView;
    id container = NS_EXTRA(NSTextFinder, self)->_findBarContainer;

    if (bar == nil) {
        bar = [[_NSTextFinderBarView alloc] initWithFrame: NSMakeRect(0, 0, 400, 0)];
        [bar setFinder: self];
        NS_EXTRA(NSTextFinder, self)->_findBarView = bar;
    }
    if ([container findBarView] != bar)
        [container setFindBarView: bar];
    return bar;
}

- (void) _showFindInterfaceReplacing: (BOOL) replacing {
    id container = NS_EXTRA(NSTextFinder, self)->_findBarContainer;

    // Divergence: macOS has no interface without a container; a client without one (Notes) gets the shared find panel.
    if (container == nil) {
        [_NSFindPanelController showFindPanelForTarget: self];
        return;
    }
    _NSTextFinderBarView *bar = [self _barViewCreatingIfNeeded];

    [[bar searchField] setStringValue: [self _searchString] ?: @""];
    if (replacing != [bar isReplaceVisible]) {
        [bar setReplaceVisible: replacing];
        [container findBarViewDidChangeHeight];
    }
    [container setFindBarVisible: YES];
    [[bar window] makeFirstResponder: [bar searchField]];
}

- (void) _hideFindInterface {
    id container = NS_EXTRA(NSTextFinder, self)->_findBarContainer;
    NSView *bar = NS_EXTRA(NSTextFinder, self)->_findBarView;
    NSWindow *window = [bar window];

    id client = NS_EXTRA(NSTextFinder, self)->_client;
    id responder = [window firstResponder];

    if (container == nil) {
        [_NSFindPanelController hideFindPanelForTarget: self];
        return;
    }
    if (![container isFindBarVisible])
        return;
    [container setFindBarVisible: NO];
    // The focus was in the bar, which is gone: give it back to the text.
    if ([responder isKindOfClass: [NSView class]] && [responder isDescendantOf: bar] &&
        [client respondsToSelector: @selector(contentViewAtIndex:effectiveCharacterRange:)])
        [window makeFirstResponder: [client contentViewAtIndex: 0 effectiveCharacterRange: NULL]];
}

- (void) performAction: (NSTextFinderAction) op {
    id client = NS_EXTRA(NSTextFinder, self)->_client;
    NSRange selection = [self _firstSelectedRange];

    if (client == nil || ![self validateAction: op])
        return;
    switch (op) {
    case NSTextFinderActionShowFindInterface:
        [self _showFindInterfaceReplacing: [(_NSTextFinderBarView *) NS_EXTRA(NSTextFinder, self)->_findBarView isReplaceVisible]];
        break;
    case NSTextFinderActionNextMatch:
        [self _findFrom: NSMaxRange(selection) backwards: NO];
        break;
    case NSTextFinderActionPreviousMatch:
        [self _findFrom: selection.location backwards: YES];
        break;
    case NSTextFinderActionReplaceAll:
    case NSTextFinderActionReplaceAllInSelection:
        [self _replaceRanges: [self _matchesInSelection: op == NSTextFinderActionReplaceAllInSelection]];
        break;
    case NSTextFinderActionReplace:
        [self _replaceSelection];
        break;
    case NSTextFinderActionReplaceAndFind:
        [self _replaceSelection];
        [self _findFrom: NSMaxRange([self _firstSelectedRange]) backwards: NO];
        break;
    case NSTextFinderActionSetSearchString: {
        NSString *string = [self _clientString];
        NSString *selected = NSMaxRange(selection) <= [string length] ? [string substringWithRange: selection] : @"";

        [self _setSearchString: selected];
        [[(_NSTextFinderBarView *) NS_EXTRA(NSTextFinder, self)->_findBarView searchField] setStringValue: selected];
        break;
    }
    case NSTextFinderActionSelectAll:
    case NSTextFinderActionSelectAllInSelection:
        [self _select: [self _matchesInSelection: op == NSTextFinderActionSelectAllInSelection]];
        break;
    case NSTextFinderActionHideFindInterface:
        [self _hideFindInterface];
        break;
    case NSTextFinderActionShowReplaceInterface:
        [self _showFindInterfaceReplacing: YES];
        break;
    case NSTextFinderActionHideReplaceInterface:
        if ([(_NSTextFinderBarView *) NS_EXTRA(NSTextFinder, self)->_findBarView isReplaceVisible]) {
            [(_NSTextFinderBarView *) NS_EXTRA(NSTextFinder, self)->_findBarView setReplaceVisible: NO];
            [NS_EXTRA(NSTextFinder, self)->_findBarContainer findBarViewDidChangeHeight];
        }
        break;
    }
}

- (BOOL) validateAction: (NSTextFinderAction) op {
    id client = NS_EXTRA(NSTextFinder, self)->_client;
    id container = NS_EXTRA(NSTextFinder, self)->_findBarContainer;
    _NSTextFinderBarView *bar = (_NSTextFinderBarView *) NS_EXTRA(NSTextFinder, self)->_findBarView;
    BOOL hasSearch = [[self _searchString] length] > 0;
    BOOL hasSelection = [self _firstSelectedRange].length > 0;

    if (client == nil)
        return NO;
    switch (op) {
    case NSTextFinderActionShowFindInterface:
        return YES;
    case NSTextFinderActionShowReplaceInterface:
        return container != nil;
    case NSTextFinderActionHideFindInterface:
        return container == nil || [container isFindBarVisible];
    case NSTextFinderActionHideReplaceInterface:
        return [bar isReplaceVisible];
    case NSTextFinderActionNextMatch:
    case NSTextFinderActionPreviousMatch:
    case NSTextFinderActionSelectAll:
        return hasSearch;
    case NSTextFinderActionSelectAllInSelection:
        return hasSearch && hasSelection;
    case NSTextFinderActionSetSearchString:
        return hasSelection;
    case NSTextFinderActionReplaceAll:
        return hasSearch && [self _canReplace];
    case NSTextFinderActionReplaceAllInSelection:
        return hasSearch && hasSelection && [self _canReplace];
    case NSTextFinderActionReplace:
    case NSTextFinderActionReplaceAndFind:
        return hasSelection && [self _canReplace];
    }
    return NO;
}

// The shared find panel's target protocol; the panel's action tags are the finder's.
- (NSString *) string {
    return [self _clientString] ?: @"";
}

- (NSRange) selectedRange {
    return [self _firstSelectedRange];
}

- (void) performFindPanelAction: (id) sender {
    [self performAction: [sender respondsToSelector: @selector(tag)] ? [sender tag] : NSTextFinderActionShowFindInterface];
}

@end
