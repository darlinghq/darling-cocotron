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

#import <AppKit/NSButtonCell.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSSearchFieldCell.h>
#import <AppKit/NSSearchField.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSView.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSNotification.h>

@interface NSTextFieldCell (AquaRoundedBezel)
- (CGFloat) _aquaRoundedBezelHeight;
- (NSRect) _aquaRoundedBezelRectForFrame: (NSRect) frame inView: (NSView *) control;
- (NSRect) _textFrameForFrame: (NSRect) frame;
@end

@interface NSSearchFieldCell ()
- (NSRect) _searchTextRectForBounds: (NSRect) rect;
- (NSRect) _searchButtonRectForBounds: (NSRect) rect;
@end

@implementation NSSearchFieldCell

// The default button cell of the search or cancel button: an image cell with the named image.
static NSButtonCell *defaultButtonCell(NSString *imageName) {
    NSButtonCell *cell = [[[NSButtonCell alloc] initImageCell: [NSImage imageNamed: imageName]] autorelease];
    [cell setImageScaling: NSImageScaleProportionallyUpOrDown];
    return cell;
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];
    _maximumRecents = -1;
    // The button cells of an archive are not decoded (see below): the default ones are made directly,
    // as macOS does not send the reset messages to a decoded cell either.
    [self setSearchButtonCell: defaultButtonCell(@"NSSearchGlass")];
    [self setCancelButtonCell: defaultButtonCell(@"NSStopProgressFreestandingTemplate")];

    if (![coder allowsKeyedCoding]) {
        // The search and cancel button cells, the search menu template, the recents autosave
        // name, two bytes (sends the whole search string; maximum recents, -1 for the
        // default), a flag word (bit 27 sends the search string immediately) and three
        // unused ints. The button cells of an archive carry no images (the system draws
        // them), so the ones made above stay.
        id searchCell = nil, cancelCell = nil, menu = nil, autosaveName = nil;
        char wholeString, maximumRecents;
        int flags, unused[3];

        [coder decodeValuesOfObjCTypes: "@@@@cciiii", &searchCell, &cancelCell, &menu, &autosaveName, &wholeString,
                                        &maximumRecents, &flags, &unused[0], &unused[1], &unused[2]];
        [searchCell release];
        [cancelCell release];
        _searchMenuTemplate = [menu isKindOfClass: [NSMenu class]] ? menu : nil;
        if (_searchMenuTemplate == nil)
            [menu release];
        [self setRecentsAutosaveName: [autosaveName isKindOfClass: [NSString class]] ? autosaveName : nil];
        [autosaveName release];
        _sendsWholeSearchString = wholeString != 0;
        _sendsSearchStringImmediately = ((unsigned) flags & 0x08000000u) != 0;
        if (maximumRecents >= 0)
            _maximumRecents = maximumRecents;
    } else {
        _sendsWholeSearchString = [coder decodeBoolForKey: @"DarlingSendsWholeSearchString"];
        _sendsSearchStringImmediately = [coder decodeBoolForKey: @"DarlingSendsSearchStringImmediately"];
        if ([coder containsValueForKey: @"DarlingMaximumRecents"])
            _maximumRecents = [coder decodeIntForKey: @"DarlingMaximumRecents"];
        [self setRecentsAutosaveName: [coder decodeObjectForKey: @"DarlingRecentsAutosaveName"]];
        [self setSearchMenuTemplate: [coder decodeObjectForKey: @"DarlingSearchMenuTemplate"]];
    }
    return self;
}

// QUIRK: a new search field cell keeps its text on one line, clipped, where a text field wraps it. Not
// documented. Evidence: black-box observation of NSSearchField on macOS 10.14.4 and 26.7.3 (tier 2),
// probe mac-probes/aqua-metric-followups.m of the research notes.
// Test: appkit-combobox-search-field-cell-size.m (test_quirk_single_line_defaults)
- initTextCell: (NSString *) string {
    [super initTextCell: string];
    _maximumRecents = -1;
    [self setWraps: NO];
    [self resetSearchButtonCell];
    [self resetCancelButtonCell];
    return self;
}

- (void) dealloc {
    [_recentSearches release];
    [_autosaveName release];
    [_searchButtonCell release];
    [_cancelButtonCell release];
    [_searchMenuTemplate release];
    [super dealloc];
}

// Keyed only: NSCell raises for any other coder. Recent searches and the button cells are not kept,
// as in a copy and in -initWithCoder:.
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    [coder encodeBool: _sendsWholeSearchString forKey: @"DarlingSendsWholeSearchString"];
    [coder encodeBool: _sendsSearchStringImmediately forKey: @"DarlingSendsSearchStringImmediately"];
    [coder encodeInt: _maximumRecents forKey: @"DarlingMaximumRecents"];
    [coder encodeObject: _autosaveName forKey: @"DarlingRecentsAutosaveName"];
    [coder encodeObject: _searchMenuTemplate forKey: @"DarlingSearchMenuTemplate"];
}

- (id) copyWithZone: (NSZone *) zone {
    NSSearchFieldCell *copy = [super copyWithZone: zone];
    if (copy != nil) {
        // QUIRK: a copy of a cell has no recent searches, whatever the original holds. Not documented. Evidence:
        // black-box observation on macOS 26.7.3 and 10.14.4 (tier 2): a copy of a cell that was given two searches
        // answers an empty array while the original keeps its two.
        // Test: appkit-search-field-recent-searches
        copy->_recentSearches = nil;
        copy->_autosaveName = [_autosaveName copyWithZone: zone];
        copy->_searchButtonCell = [_searchButtonCell copyWithZone: zone];
        copy->_cancelButtonCell = [_cancelButtonCell copyWithZone: zone];
        copy->_searchMenuTemplate = [_searchMenuTemplate retain];
    }
    return copy;
}

// QUIRK: recentSearches answers an empty array, never nil, for a cell or field that was never given
// searches, for a copy of one, and after -setRecentSearches: nil. Swift reads the property as a
// non-optional array of strings. Evidence: black-box observation on macOS 26.1 (tier 2), probe
// mac-probes/p33-search-recents.m, every case answers a non-nil empty array.
// Test: appkit-search-field-recent-searches.m
- (NSArray *) recentSearches {
    return _recentSearches != nil ? _recentSearches : [NSArray array];
}

- (NSString *) recentsAutosaveName {
    return _autosaveName;
}

- (NSInteger) maximumRecents {
    return _maximumRecents;
}

- (BOOL) sendsWholeSearchString {
    return _sendsWholeSearchString;
}

- (BOOL) sendsSearchStringImmediately {
    return _sendsSearchStringImmediately;
}

- (NSButtonCell *) searchButtonCell {
    return _searchButtonCell;
}

- (NSButtonCell *) cancelButtonCell {
    return _cancelButtonCell;
}

- (NSMenu *) searchMenuTemplate {
    return _searchMenuTemplate;
}

- (void) setRecentSearches: (NSArray *) searches {
    searches = [searches copy];
    [_recentSearches release];
    _recentSearches = searches;
}

- (void) setRecentsAutosaveName: (NSString *) name {
    name = [name copy];
    [_autosaveName release];
    _autosaveName = name;
}

// -1 stands for the default number.
- (void) setMaximumRecents: (NSInteger) value {
    _maximumRecents = (int) MAX(-1, MIN(value, 254));
}

- (void) setSendsWholeSearchString: (BOOL) flag {
    _sendsWholeSearchString = flag;
}

- (void) setSendsSearchStringImmediately: (BOOL) flag {
    _sendsSearchStringImmediately = flag;
}

- (void) setSearchButtonCell: (NSButtonCell *) cell {
    cell = [cell retain];
    [_searchButtonCell release];
    _searchButtonCell = cell;
}

- (void) setCancelButtonCell: (NSButtonCell *) cell {
    cell = [cell retain];
    [_cancelButtonCell release];
    _cancelButtonCell = cell;
}

- (void) setSearchMenuTemplate: (NSMenu *) menu {
    menu = [menu retain];
    [_searchMenuTemplate release];
    _searchMenuTemplate = menu;
}

// The search field the cell lays out, if any
- (NSSearchField *) _searchField {
    NSView *view = [self controlView];

    if ([view isKindOfClass: [NSSearchField class]] && [(NSSearchField *) view cell] == self)
        return (NSSearchField *) view;
    return nil;
}

// QUIRK: in a search field, the text and the search button go where the
// field's rectForSearchTextWhenCentered: and rectForSearchButtonWhenCentered:
// (with YES) put them, so that a subclass of the field can move them; the
// cancel button is the cell's own. Not documented. Evidence: black-box
// observation on macOS 10.14.4 and 26.7.3 (tier 2).
// Test: tests/appkit-searchfield-centered-rects.m
- (NSRect) searchTextRectForBounds: (NSRect) rect {
    NSSearchField *field = [self _searchField];

    if (field != nil)
        return [field rectForSearchTextWhenCentered: YES];
    return [self _searchTextRectForBounds: rect];
}

- (NSRect) searchButtonRectForBounds: (NSRect) rect {
    NSSearchField *field = [self _searchField];

    if (field != nil)
        return [field rectForSearchButtonWhenCentered: YES];
    return [self _searchButtonRectForBounds: rect];
}

// The cell's own layout of its parts
- (NSRect) _searchTextRectForBounds: (NSRect) rect {
    NSRect interior = [self isBezeled] ? [self _textFrameForFrame: rect] : rect;
    NSRect result = [super titleRectForBounds: interior];

    // between the magnifying glass and the cancel button
    result.origin.x = NSMinX(rect) + 20;
    result.size.width = NSWidth(rect) - 20 - 22;

    return result;
}

// QUIRK: the magnifying glass is 14 points wide and 4 points from the left edge of a search field, the cancel
// button a 14 point disc 4 points from the right edge. Not documented. Evidence: black-box renders on macOS
// 10.14.4 (tier 2). Test: appkit-textfield-aqua.m
- (NSRect) _searchButtonRectForBounds: (NSRect) rect {
    return NSMakeRect(NSMinX(rect) + 4, NSMinY(rect), 14, NSHeight(rect));
}

- (NSRect) cancelButtonRectForBounds: (NSRect) rect {
    return NSMakeRect(NSMaxX(rect) - 4 - 14, NSMidY(rect) - 7, 14, 14);
}

// Shared by the cancel button and Escape: clear, report the change, send the field's action (as the search field does when the
// user empties it), then resign or reselect.
- (void) _cancelSearchInView: (NSControl *) view {
    // setStringValue: ends editing, so the editor has to be read first
    NSText *editor = [view currentEditor];
    [view setStringValue: @""];
    NSDictionary *userInfo = editor != nil
            ? [NSDictionary dictionaryWithObject: editor forKey: @"NSFieldEditor"]
            : nil;
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSControlTextDidChangeNotification
                          object: view
                        userInfo: userInfo];
    // lets a search field tell its delegate that searching ended
    if ([view respondsToSelector: NSSelectorFromString(@"_searchTextDidChange")])
        [view performSelector: NSSelectorFromString(@"_searchTextDidChange")];
    if ([view action] != NULL)
        [view sendAction: [view action] to: [view target]];

    if (_resignsFirstResponderWithCancel)
        [[view window] makeFirstResponder: nil];
    else if ([view respondsToSelector: @selector(selectText:)])
        [(NSTextField *) view selectText: nil];
}

- (void) _setResignsFirstResponderWithCancel: (BOOL) value {
    _resignsFirstResponderWithCancel = value;
}

// The reset methods give the button cells their default image; a cell that is already set stays the
// cell (a subclass that customizes the cell after sending the message to super finds the one it set).
// Evidence: black-box observation of the cell of a search field cell after setSearchButtonCell: with a custom
// cell and -resetSearchButtonCell on macOS 10.14.4 and 26.7.3 (tier 2): same object, new image; -initTextCell:
// sends both messages once, -initWithCoder: none.
// Test: tests/appkit-searchfield-reset-cells.m
- (void) resetCancelButtonCell {
    if (_cancelButtonCell == nil)
        [self setCancelButtonCell: defaultButtonCell(@"NSStopProgressFreestandingTemplate")];
    else
        [_cancelButtonCell setImage: [NSImage imageNamed: @"NSStopProgressFreestandingTemplate"]];
}

- (void) resetSearchButtonCell {
    if (_searchButtonCell == nil)
        [self setSearchButtonCell: defaultButtonCell(@"NSSearchGlass")];
    else
        [_searchButtonCell setImage: [NSImage imageNamed: @"NSSearchGlass"]];
}

// QUIRK: the size of a search field's content is the text plus 42, 41 or 40 points across at the
// regular, small and mini control sizes (21 more than a rounded text field adds), rounded up to
// whole points, and as high as a rounded bezel (22, 19 or 17 points). Not documented. Evidence:
// black-box observation of cellSize and sizeToFit of NSSearchField on macOS 10.14.4 (tier 2;
// macOS 26.7.3 differs: 24/20/16 high and other widths, and Mojave's values are used), probe
// mac-probes/combobox-searchfield-cellsize.m of the research notes.
// Test: appkit-combobox-search-field-cell-size.m (test_quirk_search_field_cell_size)
// Inherits -[NSTextFieldCell cellSize] -> -cellSizeForBounds:{{0, 0}, {40000, 40000}}.
- (NSSize) cellSizeForBounds: (NSRect) rect {
    static const CGFloat insets[3] = {42, 41, 40};
    NSControlSize controlSize = [self controlSize];
    NSSize text = [[self attributedStringValue] size];
    CGFloat width = ceil(text.width + insets[controlSize == NSSmallControlSize ? 1 : (controlSize == NSMiniControlSize ? 2 : 0)]);
    CGFloat w = rect.size.width > 0 ? MIN(rect.size.width, width) : 0;
    CGFloat h = rect.size.height > 0 ? MIN(rect.size.height, [self _aquaRoundedBezelHeight]) : 0;

    return NSMakeSize(w, h);
}

// QUIRK: macOS 26.1 black-box probe: titleRectForBounds:, searchTextRectForBounds: and drawingRectForBounds: all
// return the field's rectForSearchTextWhenCentered: rect, asked with centered YES whatever centersPlaceholder and the
// text are (probes X1, X4: windowless, unfocused 240x22 field).
// GUESS: for a frame other than the field's bounds, titleRectForBounds: and drawingRectForBounds: use the cell's own
// layout, while searchTextRectForBounds: and searchButtonRectForBounds: still return the field's rects; no probe covered it.
// Test: tests/appkit-searchfield-text-rect.m
- (NSRect) titleRectForBounds: (NSRect) rect {
    NSSearchField *field = [self _searchField];

    if (field != nil && NSEqualRects(rect, [field bounds]))
        return [field rectForSearchTextWhenCentered: YES];
    return [self _searchTextRectForBounds: rect];
}

// macOS 26.1 black-box probe: same rect as titleRectForBounds: (plain 240x22 field: {{22,3},{193,16}}).
- (NSRect) drawingRectForBounds: (NSRect) rect {
    return [self titleRectForBounds: rect];
}

- (BOOL) trackMouse: (NSEvent *) event
              inRect: (NSRect) frame
              ofView: (NSView *) view
        untilMouseUp: (BOOL) untilMouseUp
{
    NSPoint point = [view convertPoint: [event locationInWindow] fromView: nil];
    NSRect cancelRect = [self cancelButtonRectForBounds: frame];

    // The cancel button is only drawn when there is text, so only then, and only for a click on it, is it tracked.
    if ([[self attributedStringValue] length] > 0 &&
        NSMouseInRect(point, cancelRect, [view isFlipped]) &&
        [_cancelButtonCell trackMouse: event
                               inRect: cancelRect
                               ofView: view
                         untilMouseUp: YES]) {
        [self _cancelSearchInView: (NSControl *) view];
        return YES;
    }

    return [super trackMouse: event
                      inRect: frame
                      ofView: view
                untilMouseUp: untilMouseUp];
}

- (NSRect) _bezelRectForFrame: (NSRect) frame inView: (NSView *) control {
    return [self _aquaRoundedBezelRectForFrame: frame inView: control];
}

- (void) _drawSquareBezelInRect: (NSRect) frame inView: (NSView *) control {
    [[control graphicsStyle] drawRoundedTextFieldBezelInRect: [self _aquaRoundedBezelRectForFrame: frame inView: control]
                                                      radius: 4
                                                     enabled: [self isEnabled]];
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) control {
    [super drawWithFrame: frame inView: control];

    [[control graphicsStyle] drawSearchGlyphInRect: [self searchButtonRectForBounds: frame]
                                       controlSize: [self controlSize]];
    if ([[self attributedStringValue] length] > 0)
        [[control graphicsStyle] drawSearchCancelGlyphInRect: [self cancelButtonRectForBounds: frame]
                                                 controlSize: [self controlSize]];
}

@end
