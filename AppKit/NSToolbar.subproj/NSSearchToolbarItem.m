#import <AppKit/NSSearchToolbarItem.h>
#import <AppKit/NSToolbar-Private.h>
#import <AppKit/NSSearchField.h>
#import <AppKit/NSSearchFieldCell.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSEvent.h>
#include <math.h>

@interface NSSearchFieldCell (NSSearchToolbarItem)
- (void) _setResignsFirstResponderWithCancel: (BOOL) value;
@end

@interface NSSearchToolbarItem ()
- (CGFloat) preferredWidthForSearchFieldRepresentation;
- (void) setPreferredWidthForSearchFieldRepresentation: (CGFloat) width;
- (CGFloat) minimumWidthForSearchFieldRepresentation;
- (void) setMinimumWidthForSearchFieldRepresentation: (CGFloat) width;
@end

@implementation NSSearchToolbarItem

- (instancetype) initWithItemIdentifier: (NSToolbarItemIdentifier) identifier {
    if ((self = [super initWithItemIdentifier: identifier])) {
        _preferredWidthForSearchField = 180;
        _searchField = [[NSSearchField alloc]
                initWithFrame: NSMakeRect(0, 0, _preferredWidthForSearchField, 26)];
        [self setView: _searchField];
        [self setResignsFirstResponderWithCancel: YES];
    }
    return self;
}

// A nib archives the search field as the item's view.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder])) {
        NSView *view = [self view];
        if (![view isKindOfClass: [NSSearchField class]]) {
            [self release];
            [NSException raise: NSInvalidArgumentException
                        format: @"NSSearchToolbarItem archived with a %@ view, not an NSSearchField",
                                [view class]];
        }
        _searchField = (NSSearchField *) [view retain];
        _preferredWidthForSearchField = [_searchField frame].size.width;
        [self setResignsFirstResponderWithCancel: YES];
    }
    return self;
}

- (void) dealloc {
    [_searchField release];
    [super dealloc];
}

- (id) copyWithZone: (NSZone *) zone {
    NSSearchToolbarItem *copy = [[[self class] allocWithZone: zone]
            initWithItemIdentifier: [self itemIdentifier]];
    [copy setMinimumWidthForSearchFieldRepresentation: _minimumWidthForSearchFieldRepresentation];
    [copy setPreferredWidthForSearchField: _preferredWidthForSearchField];
    [copy setResignsFirstResponderWithCancel: _resignsFirstResponderWithCancel];
    [copy setLabel: [self label]];
    [copy setPaletteLabel: [self paletteLabel]];
    [copy setToolTip: [self toolTip]];
    [[copy searchField] setStringValue: [_searchField stringValue]];
    [[copy searchField] setTarget: [_searchField target]];
    [[copy searchField] setAction: [_searchField action]];
    return copy;
}

- (NSSearchField *) searchField {
    return _searchField;
}

// The new field becomes the item's view, as the nib path above does.
- (void) setSearchField: (NSSearchField *) searchField {
    if (searchField == _searchField)
        return;
    [searchField retain];
    [_searchField release];
    _searchField = searchField;
    [self setView: _searchField];
    [[_searchField cell] _setResignsFirstResponderWithCancel: _resignsFirstResponderWithCancel];
    if (_hasConfiguredSearchFieldWidth)
        [self _applySearchFieldWidths];
}

- (void) _applySearchFieldWidths {
    if (_searchField == nil || _preferredWidthForSearchField <= 0)
        return;
    NSRect frame = [_searchField frame];
    frame.size.width = _preferredWidthForSearchField;
    [_searchField setFrame: frame];
    CGFloat minWidth = (_minimumWidthForSearchFieldRepresentation > 0 &&
                        _minimumWidthForSearchFieldRepresentation < _preferredWidthForSearchField)
            ? _minimumWidthForSearchFieldRepresentation
            : _preferredWidthForSearchField;
    [self setMinSize: NSMakeSize(minWidth, frame.size.height)];
    [self setMaxSize: frame.size];
}

- (CGFloat) preferredWidthForSearchField {
    return _preferredWidthForSearchField;
}

- (void) setPreferredWidthForSearchField: (CGFloat) width {
    if (!isfinite(width) || width <= 0)
        return;
    _preferredWidthForSearchField = width;
    _hasConfiguredSearchFieldWidth = YES;
    [self _applySearchFieldWidths];
}

// GUESS from the selector names (observed at run time): representation width accessors mirror
// preferredWidthForSearchField and clamp minSize.width to minimumWidth when positive.
- (CGFloat) preferredWidthForSearchFieldRepresentation {
    return [self preferredWidthForSearchField];
}

- (void) setPreferredWidthForSearchFieldRepresentation: (CGFloat) width {
    [self setPreferredWidthForSearchField: width];
}

- (CGFloat) minimumWidthForSearchFieldRepresentation {
    return _minimumWidthForSearchFieldRepresentation;
}

- (void) setMinimumWidthForSearchFieldRepresentation: (CGFloat) width {
    if (!isfinite(width) || width < 0)
        return;
    _minimumWidthForSearchFieldRepresentation = width;
    _hasConfiguredSearchFieldWidth = YES;
    [self _applySearchFieldWidths];
}

- (BOOL) resignsFirstResponderWithCancel {
    return _resignsFirstResponderWithCancel;
}

- (void) setResignsFirstResponderWithCancel: (BOOL) value {
    _resignsFirstResponderWithCancel = value;
    [[_searchField cell] _setResignsFirstResponderWithCancel: value];
}

- (void) beginSearchInteraction {
    [[_searchField window] makeFirstResponder: _searchField];
}

- (void) endSearchInteraction {
    NSWindow *window = [_searchField window];
    if ([window firstResponder] == _searchField)
        [window makeFirstResponder: nil];
}

@end
