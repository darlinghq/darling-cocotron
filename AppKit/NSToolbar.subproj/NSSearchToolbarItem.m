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

@interface NSToolbarItem (NSSearchToolbarItemSizing)
- (BOOL) _sizeFollowsView;
- (NSView *) _contentView;
- (NSSize) _viewSizeAllowingWidthExpansion: (BOOL) allowExpansion;
@end

@implementation NSSearchToolbarItem

static const CGFloat defaultSearchFieldWidth = 180;
static const CGFloat defaultSearchFieldHeight = 26;

static BOOL isPositiveFinite(CGFloat value) {
    return isfinite(value) && value > 0;
}

- (instancetype) initWithItemIdentifier: (NSToolbarItemIdentifier) identifier {
    if ((self = [super initWithItemIdentifier: identifier])) {
        _preferredWidthForSearchField = defaultSearchFieldWidth;
        _searchField = [[NSSearchField alloc]
                initWithFrame: NSMakeRect(0, 0, _preferredWidthForSearchField, defaultSearchFieldHeight)];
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
        NSRect frame = [_searchField frame];
        if (isPositiveFinite(frame.size.width)) {
            _preferredWidthForSearchField = frame.size.width;
            if (!isPositiveFinite(frame.size.height)) {
                frame.size.height = defaultSearchFieldHeight;
                [_searchField setFrame: frame];
            }
        } else {
            _preferredWidthForSearchField = defaultSearchFieldWidth;
            frame.size.width = _preferredWidthForSearchField;
            if (!isPositiveFinite(frame.size.height))
                frame.size.height = defaultSearchFieldHeight;
            [_searchField setFrame: frame];
            if ([self _sizeFollowsView])
                [self _applySearchFieldWidths];
        }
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
    if (_hasConfiguredSearchFieldWidth) {
        [copy setMinimumWidthForSearchFieldRepresentation: _minimumWidthForSearchFieldRepresentation];
        [copy setPreferredWidthForSearchField: _preferredWidthForSearchField];
    } else if (isPositiveFinite(_preferredWidthForSearchField)) {
        copy->_preferredWidthForSearchField = _preferredWidthForSearchField;
        copy->_minimumWidthForSearchFieldRepresentation = _minimumWidthForSearchFieldRepresentation;
        NSRect f = [[copy searchField] frame];
        f.size.width = _preferredWidthForSearchField;
        [[copy searchField] setFrame: f];
    }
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
    if (searchField == _searchField && [self view] == _searchField)
        return;
    [searchField retain];
    [_searchField release];
    _searchField = searchField;
    [super setView: _searchField];
    [[_searchField cell] _setResignsFirstResponderWithCancel: _resignsFirstResponderWithCancel];
    if (_searchField == nil)
        return;
    if (_hasConfiguredSearchFieldWidth) {
        [self _applySearchFieldWidths];
    } else {
        NSRect frame = [_searchField frame];
        if (isPositiveFinite(frame.size.width)) {
            _preferredWidthForSearchField = frame.size.width;
            if (!isPositiveFinite(frame.size.height)) {
                frame.size.height = defaultSearchFieldHeight;
                [_searchField setFrame: frame];
            }
        } else if (isPositiveFinite(_preferredWidthForSearchField)) {
            frame.size.width = _preferredWidthForSearchField;
            if (!isPositiveFinite(frame.size.height))
                frame.size.height = defaultSearchFieldHeight;
            [_searchField setFrame: frame];
            if ([self _sizeFollowsView])
                [self _applySearchFieldWidths];
        }
    }
}

// Subclasses that swap the search field through -setView: keep -searchField in sync and never
// collapse to zero width in the toolbar; non-search views or nil clear -searchField.
- (void) setView: (NSView *) view {
    if ([view isKindOfClass: [NSSearchField class]]) {
        if (view != _searchField)
            [self setSearchField: (NSSearchField *) view];
        else
            [super setView: view];
        return;
    }
    [_searchField release];
    _searchField = nil;
    [super setView: view];
}

- (void) _applySearchFieldWidths {
    if (_searchField == nil || !isPositiveFinite(_preferredWidthForSearchField))
        return;
    NSRect frame = [_searchField frame];
    frame.size.width = _preferredWidthForSearchField;
    if (!isPositiveFinite(frame.size.height))
        frame.size.height = defaultSearchFieldHeight;
    [_searchField setFrame: frame];
    CGFloat minWidth = (isPositiveFinite(_minimumWidthForSearchFieldRepresentation) &&
                        _minimumWidthForSearchFieldRepresentation < _preferredWidthForSearchField)
            ? _minimumWidthForSearchFieldRepresentation
            : _preferredWidthForSearchField;
    [self setMinSize: NSMakeSize(minWidth, frame.size.height)];
    [self setMaxSize: frame.size];
}

- (NSSize) _viewSizeAllowingWidthExpansion: (BOOL) allowExpansion {
    NSSize size = [super _viewSizeAllowingWidthExpansion: allowExpansion];
    if (_searchField != nil && [self _contentView] == _searchField) {
        if (!isPositiveFinite(size.width) && isPositiveFinite(_preferredWidthForSearchField))
            size.width = _preferredWidthForSearchField;
        if (!isPositiveFinite(size.height))
            size.height = defaultSearchFieldHeight;
    }
    return size;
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
