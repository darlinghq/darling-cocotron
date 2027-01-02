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

#import <AppKit/DarlingMenuPresenter.h>
#import <AppKit/NSButtonCell.h>
#import <AppKit/NSComboBox.h>
#import <AppKit/NSComboBoxCell.h>
#import <AppKit/NSComboBoxWindow.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSTableView.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSLegacyIvarAccess.h>

@interface NSTextView (NSComboBoxEditing)
- (BOOL) _beginEditing;
@end

@interface NSComboTableView : NSTableView
@end

@implementation NSComboTableView
@end

#ifdef __i386__
_Static_assert(sizeof(NSComboBoxCell) == 88, "NSComboBoxCell must keep Apple's i386 instance size");
#endif

extern id _NSMenuTrackingBegin(NSMenu *menu);
extern void _NSMenuTrackingEnd(id session);

@implementation NSComboBoxCell

// Another process shows the list (see DarlingMenuPresenter.h), as a menu below the box.
- (NSUInteger) _trackItems: (NSArray *) items withPresenterAtScreenPoint: (NSPoint) point
                     width: (CGFloat) width inView: (NSView *) controlView event: (NSEvent *) event
{
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
    [menu setAutoenablesItems: NO];
    if ([self font] != nil)
        [menu setFont: [self font]];
    for (id object in items) {
        NSString *title = [object isKindOfClass: [NSAttributedString class]] ? [object string] : [object description];
        [menu addItemWithTitle: title action: NULL keyEquivalent: @""];
    }
    id session = _NSMenuTrackingBegin(menu);
    NSMenuItem *item = [DarlingGetMenuPresenter() trackMenu: menu positioningItem: nil atScreenPoint: point
            cellSize: NSMakeSize(width, 0) inView: controlView event: event skipFirstItem: NO trackingSession: session];
    _NSMenuTrackingEnd(session);
    return item != nil ? (NSUInteger) [menu indexOfItem: item] : NSNotFound;
}

// QUIRK: a new combo box cell keeps its text on one line, clipped, and scrolls it, where a text field
// wraps it. Not documented. Evidence: black-box observation of NSComboBox on macOS 10.14.4 and
// 26.7.3 (tier 2), probe mac-probes/aqua-metric-followups.m of the research notes.
// Test: appkit-combobox-search-field-cell-size.m (test_quirk_single_line_defaults)
- (instancetype) initTextCell: (NSString *) string {
    if ((self = [super initTextCell: string])) {
        [self setWraps: NO];
        [self setScrollable: YES];
        _objectValues = [NSMutableArray new];
        _numberOfVisibleItems = 5;
        _hasVerticalScroller = YES; // the documented default
        _isButtonBordered = YES;
        _buttonEnabled = YES;
        _buttonPressed = NO;
    }
    return self;
}

- (instancetype) initImageCell: (NSImage *) image {
    if ((self = [super initImageCell: image])) {
        _objectValues = [NSMutableArray new];
        _numberOfVisibleItems = 5;
        _hasVerticalScroller = YES; // the documented default
        _isButtonBordered = YES;
        _buttonEnabled = YES;
        _buttonPressed = NO;
    }
    return self;
}

// Keyed only: NSCell raises for any other coder. The Darling keys are for settings whose keys in
// Apple's archives are not read here.
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    [coder encodeObject: _objectValues forKey: @"NSPopUpListData"];
    [coder encodeInt: (int) _numberOfVisibleItems forKey: @"NSVisibleItemCount"];
    [coder encodeBool: _usesDataSource forKey: @"NSUsesDataSource"];
    [coder encodeBool: _hasVerticalScroller forKey: @"NSHasVerticalScroller"];
    [coder encodeBool: _completes forKey: @"NSCompletes"];
    [coder encodeConditionalObject: _dataSource forKey: @"NSDataSource"];
    [coder encodeBool: _isButtonBordered forKey: @"DarlingButtonBordered"];
    [coder encodeDouble: _itemHeight forKey: @"DarlingItemHeight"];
    [coder encodeDouble: _intercellSpacing.width forKey: @"DarlingIntercellSpacingWidth"];
    [coder encodeDouble: _intercellSpacing.height forKey: @"DarlingIntercellSpacingHeight"];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        _dataSource = [keyed decodeObjectForKey: @"NSDataSource"];
        _objectValues = [[NSMutableArray alloc]
                initWithArray: [keyed decodeObjectForKey: @"NSPopUpListData"]];
        _numberOfVisibleItems = [keyed decodeIntForKey: @"NSVisibleItemCount"];
        _usesDataSource = [keyed decodeBoolForKey: @"NSUsesDataSource"];
        _hasVerticalScroller =
                [keyed decodeBoolForKey: @"NSHasVerticalScroller"];
        _completes = [keyed decodeBoolForKey: @"NSCompletes"];
        _isButtonBordered = ![keyed containsValueForKey: @"DarlingButtonBordered"] ||
                            [keyed decodeBoolForKey: @"DarlingButtonBordered"];
        _itemHeight = [keyed decodeDoubleForKey: @"DarlingItemHeight"];
        _intercellSpacing.width = [keyed decodeDoubleForKey: @"DarlingIntercellSpacingWidth"];
        _intercellSpacing.height = [keyed decodeDoubleForKey: @"DarlingIntercellSpacingHeight"];
        _buttonEnabled = YES;
        _buttonPressed = NO;
    } else {
        // Layout per class version as recorded from Mac archives (the text field cell's part
        // comes first): the visible item count and the vertical scroller, uses-data-source
        // and (from version 2) completes bytes in one group, then the pop-up list, the data
        // source (only when the cell uses one), the delegate, the button cell and the table
        // view. The delegate, button cell and table view are not kept.
        NSInteger version = [coder versionForClassName: @"NSComboBoxCell"];
        int visibleItems = 0;
        char hasVerticalScroller = 0, usesDataSource = 0, completes = 0;

        if (version >= 2) {
            [coder decodeValuesOfObjCTypes: "iccc", &visibleItems, &hasVerticalScroller, &usesDataSource, &completes];
        } else {
            [coder decodeValuesOfObjCTypes: "icc", &visibleItems, &hasVerticalScroller, &usesDataSource];
        }

        id popUpList = [coder decodeObject];
        id dataSource = usesDataSource ? [coder decodeObject] : nil;
        [coder decodeObject]; // delegate
        [coder decodeObject]; // button cell
        [coder decodeObject]; // table view

        _numberOfVisibleItems = visibleItems;
        _hasVerticalScroller = hasVerticalScroller ? YES : NO;
        _usesDataSource = usesDataSource ? YES : NO;
        _completes = completes ? YES : NO;
        _objectValues = [popUpList isKindOfClass: [NSArray class]] ? [popUpList mutableCopy] : [[NSMutableArray alloc] init];
        _dataSource = usesDataSource ? dataSource : nil;
        _isButtonBordered = YES;
        _buttonEnabled = YES;
        _buttonPressed = NO;
    }

    return self;
}

- (void) dealloc {
    [_objectValues release];
    NS_EXTRA_FREE(NSComboBoxCell, self);
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    NSComboBoxCell *copy = [super copyWithZone: zone];

    copy->_objectValues = [_objectValues mutableCopy];
    NS_EXTRA_COPY(NSComboBoxCell, copy, self);
    NS_EXTRA(NSComboBoxCell, copy)->_list = nil;

    return copy;
}

- dataSource {
    return _dataSource;
}

- (BOOL) usesDataSource {
    return _usesDataSource;
}

- (BOOL) isButtonBordered {
    return _isButtonBordered;
}

- (CGFloat) itemHeight {
    return _itemHeight;
}

- (BOOL) hasVerticalScroller {
    return _hasVerticalScroller;
}

- (NSSize) intercellSpacing {
    return _intercellSpacing;
}

- (BOOL) completes {
    return _completes;
}

- (NSInteger) numberOfVisibleItems {
    return _numberOfVisibleItems;
}

- (void) setDataSource: value {
    _dataSource = value;
    [self _updateButtonEnabled];
}

- (void) setUsesDataSource: (BOOL) value {
    _usesDataSource = value;
    [self _updateButtonEnabled];
}

- (void) setButtonBordered: (BOOL) value {
    _isButtonBordered = value;
}

- (void) setItemHeight: (CGFloat) value {
    _itemHeight = value;
}

- (void) setHasVerticalScroller: (BOOL) value {
    _hasVerticalScroller = value;
}

- (void) setIntercellSpacing: (NSSize) value {
    _intercellSpacing = value;
}

- (void) setCompletes: (BOOL) flag {
    _completes = flag;
}

- (void) setNumberOfVisibleItems: (NSInteger) value {
    _numberOfVisibleItems = value;
}

#pragma mark - Data source

// With usesDataSource set, the items come from the data source, asked each time. A combo box asks its
// NSComboBoxDataSource (comboBox: ...), a cell used on its own the NSComboBoxCellDataSource
// (comboBoxCell: ...); both are documented in the NSComboBox and NSComboBoxCell references.
- (BOOL) _asksComboBox {
    return [_controlView isKindOfClass: [NSComboBox class]];
}

- (BOOL) _dataSourceAnswers: (SEL) boxSelector or: (SEL) cellSelector {
    return [_dataSource respondsToSelector: [self _asksComboBox] ? boxSelector : cellSelector];
}

- (NSInteger) _dataSourceCount {
    SEL box = @selector(numberOfItemsInComboBox:), cell = @selector(numberOfItemsInComboBoxCell:);

    if (![self _dataSourceAnswers: box or: cell])
        return 0;
    return [self _asksComboBox] ? [_dataSource numberOfItemsInComboBox: (NSComboBox *) _controlView]
                                : [_dataSource numberOfItemsInComboBoxCell: self];
}

- (id) _dataSourceObjectAtIndex: (NSInteger) index {
    SEL box = @selector(comboBox:objectValueForItemAtIndex:), cell = @selector(comboBoxCell:objectValueForItemAtIndex:);

    if (![self _dataSourceAnswers: box or: cell])
        return nil;
    return [self _asksComboBox] ? [_dataSource comboBox: (NSComboBox *) _controlView objectValueForItemAtIndex: index]
                                : [_dataSource comboBoxCell: self objectValueForItemAtIndex: index];
}

- (NSInteger) _dataSourceIndexOfItemWithStringValue: (NSString *) string {
    SEL box = @selector(comboBox:indexOfItemWithStringValue:), cell = @selector(comboBoxCell:indexOfItemWithStringValue:);

    if ([self _dataSourceAnswers: box or: cell])
        return [self _asksComboBox] ? [_dataSource comboBox: (NSComboBox *) _controlView indexOfItemWithStringValue: string]
                                    : [_dataSource comboBoxCell: self indexOfItemWithStringValue: string];
    // Without the method the data source's objects are searched for the string.
    for (NSInteger i = 0, count = [self _dataSourceCount]; i < count; i++) {
        id object = [self _dataSourceObjectAtIndex: i];

        if ([object isKindOfClass: [NSString class]] ? [object isEqualToString: string] : NO)
            return i;
    }
    return NSNotFound;
}

// The items as an array, which is what the list window shows.
- (NSArray *) _items {
    if (!_usesDataSource)
        return _objectValues;

    NSMutableArray *items = [NSMutableArray array];

    for (NSInteger i = 0, count = [self _dataSourceCount]; i < count; i++) {
        id object = [self _dataSourceObjectAtIndex: i];

        [items addObject: object != nil ? object : (id) [NSNull null]];
    }
    return items;
}

- (void) _updateButtonEnabled {
    _buttonEnabled = [self numberOfItems] > 0;
}

- (NSInteger) numberOfItems {
    return _usesDataSource ? [self _dataSourceCount] : (NSInteger) [_objectValues count];
}

- (NSArray *) objectValues {
    return _objectValues;
}

- itemObjectValueAtIndex: (NSInteger) index {
    if (_usesDataSource) {
        if (index < 0 || index >= [self _dataSourceCount])
            [NSException raise: NSRangeException
                        format: @"-[%@ itemObjectValueAtIndex:]: index %ld beyond the %ld items", [self class], (long) index,
                                (long) [self _dataSourceCount]];
        return [self _dataSourceObjectAtIndex: index];
    }
    return [_objectValues objectAtIndex: index];
}

- (NSInteger) indexOfItemWithObjectValue: (id) object {
    if (_usesDataSource) {
        NSInteger index = [object isKindOfClass: [NSString class]] ? [self _dataSourceIndexOfItemWithStringValue: object]
                                                                  : NSNotFound;

        return index;
    }
    return [_objectValues indexOfObjectIdenticalTo: object];
}

- (void) addItemWithObjectValue: (id) object {
    [_objectValues addObject: object];
    [self _updateButtonEnabled];
}

- (void) addItemsWithObjectValues: (NSArray *) objects {
    [_objectValues addObjectsFromArray: objects];
    [self _updateButtonEnabled];
}

- (void) removeAllItems {
    [_objectValues removeAllObjects];
    [self _updateButtonEnabled];
}

- (void) removeItemAtIndex: (NSInteger) index {
    [_objectValues removeObjectAtIndex: index];
    [self _updateButtonEnabled];
}

- (void) removeItemWithObjectValue: value {
    [_objectValues removeObject: value];
    [self _updateButtonEnabled];
}

- (void) insertItemWithObjectValue: (id) object atIndex: (NSInteger) index {
    [_objectValues insertObject: object atIndex: index];
    [self _updateButtonEnabled];
}

// The list selection follows the content: the item equal to it is selected, until it is deselected.
// New content ends that; setting an equal value again does not.
- (void) setObjectValue: (id<NSCopying>) value {
    if ((id) value != [self objectValue] && ![(id) value isEqual: [self objectValue]])
        _listDeselected = NO;
    [super setObjectValue: value];
}

- (NSInteger) indexOfSelectedItem {
    if (_listDeselected)
        return -1;
    NSInteger index = _usesDataSource ? [self indexOfItemWithObjectValue: [self objectValue]]
                                      : (NSInteger) [_objectValues indexOfObject: [self objectValue]];
    return (index != NSNotFound) ? index : -1;
}

- objectValueOfSelectedItem {
    if (!_usesDataSource)
        return _listDeselected ? nil : [self objectValue];
    else {
        NSLog(@"*** -[%@ %s] should not be called when usesDataSource is set "
              @"to YES",
              [self class], sel_getName(_cmd));
        return NULL;
    }
}

- (void) selectItemAtIndex: (NSInteger) index {
    if (index < 0 || index >= [self numberOfItems])
        return;

    _listDeselected = NO;
    [self setObjectValue: [self itemObjectValueAtIndex: index]];
}

- (void) selectItemWithObjectValue: value {
    if (!_usesDataSource) {
        NSInteger index = [_objectValues indexOfObject: value];
        [self selectItemAtIndex: (index != NSNotFound) ? index : -1];
    } else
        NSLog(@"*** -[%@ %s] should not be called when usesDataSource is set "
              @"to YES",
              [self class], sel_getName(_cmd));
}

// Only the list selection is dropped; the text stays.
// https://developer.apple.com/documentation/appkit/nscomboboxcell/deselectitem(at:)
- (void) deselectItemAtIndex: (NSInteger) index {
    if (index >= 0 && index == [self indexOfSelectedItem])
        _listDeselected = YES;
}

// The open list scrolls now; otherwise the last request is applied when it opens.
- (void) _scrollListToItemAtIndex: (NSInteger) index toTop: (BOOL) toTop {
    NSComboBoxWindow *list = NS_EXTRA(NSComboBoxCell, self)->_list;

    if (list != nil) {
        [list scrollItemAtIndex: index toTop: toTop];
    } else {
        NS_EXTRA(NSComboBoxCell, self)->_scrollIndex = index;
        NS_EXTRA(NSComboBoxCell, self)->_scrollRequest = toTop ? 1 : 2;
    }
}

- (void) scrollItemAtIndexToTop: (NSInteger) index {
    [self _scrollListToItemAtIndex: index toTop: YES];
}

- (void) scrollItemAtIndexToVisible: (NSInteger) index {
    [self _scrollListToItemAtIndex: index toTop: NO];
}

- (void) noteNumberOfItemsChanged {
    [self _updateButtonEnabled];
    [_controlView setNeedsDisplay: YES];
}

- (void) reloadData {
    [self _updateButtonEnabled];
    [_controlView setNeedsDisplay: YES];
}

- (NSString *) completedString: (NSString *) string {
    NSInteger i, count = [_objectValues count];

    if (_usesDataSource) {
        SEL box = @selector(comboBox:completedString:), cell = @selector(comboBoxCell:completedString:);

        if (![self _dataSourceAnswers: box or: cell])
            return nil;
        return [self _asksComboBox] ? [_dataSource comboBox: (NSComboBox *) _controlView completedString: string]
                                    : [_dataSource comboBoxCell: self completedString: string];
    }

    for (i = 0; i < count; ++i) {
        NSString *stringValue;

        //        NSLog(@"checking %@",  [_objectValues objectAtIndex:i]);
        if ([[_objectValues objectAtIndex: i] isKindOfClass: [NSString class]])
            stringValue = [_objectValues objectAtIndex: i];
        else
            stringValue = [[_objectValues objectAtIndex: i] stringValue];

        if ([stringValue hasPrefix: string])
            return stringValue;
    }

    return nil;
}

// The size the list window and the drawing are given: that of the control's frame, less room
// for the button's edge. Not the cell's content size (see -cellSize).
- (NSSize) _frameSizeForListAndDrawing {
    NSSize size = [_controlView frame].size;
    size.width -= 3.0;
    size.height -= 2.0;
    return size;
}

// QUIRK: the size of a combo box's content is the text plus 28, 26 or 23 points across at the
// regular, small and mini control sizes (rounded up to whole points), and 26, 22 or 18 points
// high at the system font sizes of those control sizes (13, 11 and 9 points), 19 when the mini
// size's text is empty. Mojave's height follows the font at other sizes, which is not modelled.
// It does not depend on the cell's frame. Not documented. Evidence: black-box observation of
// cellSize and sizeToFit of NSComboBox on macOS 10.14.4 (tier 2; macOS 26.7.3 differs: 42, 32 and
// 28 across, 24, 20 and 16 high, and Mojave's values are used), probe
// mac-probes/combobox-searchfield-cellsize.m of the research notes.
// Test: appkit-combobox-search-field-cell-size.m (test_quirk_combo_box_cell_size)
// Inherits -[NSTextFieldCell cellSize] -> -cellSizeForBounds:{{0, 0}, {40000, 40000}}.
- (NSSize) cellSizeForBounds: (NSRect) rect {
    static const CGFloat insets[3] = {28, 26, 23}, heights[3] = {26, 22, 18};
    NSControlSize controlSize = [self controlSize];
    int index = controlSize == NSSmallControlSize ? 1 : (controlSize == NSMiniControlSize ? 2 : 0);
    NSSize text = [[self attributedStringValue] size];
    CGFloat height = heights[index];

    if (index == 2 && [[self stringValue] length] == 0)
        height = 19;
    CGFloat w = rect.size.width > 0 ? MIN(rect.size.width, ceil(text.width + insets[index])) : 0;
    CGFloat h = rect.size.height > 0 ? MIN(rect.size.height, height) : 0;
    return NSMakeSize(w, h);
}

- (NSRect) buttonRectForBounds: (NSRect) rect {
    rect.origin.x = (rect.origin.x + rect.size.width) - rect.size.height;
    rect.size.width = rect.size.height;
    return rect;
}

- (BOOL) trackMouse: (NSEvent *) event
              inRect: (NSRect) cellFrame
              ofView: (NSView *) controlView
        untilMouseUp: (BOOL) flag
{
    NSComboBoxWindow *window = nil;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    NSPoint origin = [controlView bounds].origin;
    NSSize size = [self _frameSizeForListAndDrawing];
    NSPoint check = [controlView convertPoint: [event locationInWindow]
                                     fromView: nil];
    NSArray *items = [self _items];
    NSInteger current = [self indexOfSelectedItem];
    NSUInteger selectedIndex = current < 0 ? NSNotFound : (NSUInteger) current;

    if ([items count] == 0)
        return NO;

    if ([self isEditable] && !NSMouseInRect(check, [self buttonRectForBounds: cellFrame],
                                            [controlView isFlipped]))
        return NO;

    origin.y += size.height;
    origin = [controlView convertPoint: origin toView: nil];
    origin = [[controlView window] convertBaseToScreen: origin];
    size.width += 1.0;

    if (DarlingGetMenuPresenter() == nil) {
        window = [[NSComboBoxWindow alloc] initWithFrame: (NSRect){origin, size}];

        [window setObjectArray: items];
        [window setSelectedIndex: selectedIndex];
        if ([self font] != nil)
            [window setFont: [self font]];
    }

    _buttonPressed = YES;
    [nc postNotificationName: NSComboBoxWillPopUpNotification object: controlView];
    if (window != nil) {
        [window makeKeyAndOrderFront: self];
        [window layoutListWithVisibleItems: _numberOfVisibleItems scroller: _hasVerticalScroller];
        if (selectedIndex != NSNotFound)
            [window scrollItemAtIndex: selectedIndex toTop: NO];
        if (NS_EXTRA(NSComboBoxCell, self)->_scrollRequest != 0)
            [window scrollItemAtIndex: NS_EXTRA(NSComboBoxCell, self)->_scrollIndex
                                toTop: NS_EXTRA(NSComboBoxCell, self)->_scrollRequest == 1];
        NS_EXTRA(NSComboBoxCell, self)->_scrollRequest = 0;
        NS_EXTRA(NSComboBoxCell, self)->_list = window;
        @try {
            selectedIndex = [window runTrackingWithEvent: event];
        } @finally {
            NS_EXTRA(NSComboBoxCell, self)->_list = nil;
        }
    } else {
        selectedIndex = [self _trackItems: items withPresenterAtScreenPoint: origin width: size.width
                                   inView: controlView event: event];
    }
    [nc postNotificationName: NSComboBoxWillDismissNotification object: controlView];
    [window close]; // release when closed=YES
    _buttonPressed = NO;

    if (selectedIndex != NSNotFound && selectedIndex < [items count]) {
        // GUESS: choosing from the list begins editing, as with the keyboard, so that the delegate can refuse it.
        NSText *current = [controlView respondsToSelector: @selector(currentEditor)] ? [(NSControl *) controlView currentEditor] : nil;
        if ([current isKindOfClass: [NSTextView class]] && ![(NSTextView *) current _beginEditing])
            return YES;

        id object = [items objectAtIndex: selectedIndex];
        _listDeselected = NO;
        [self setObjectValue: object];
        [nc postNotificationName: NSComboBoxSelectionDidChangeNotification object: controlView];

        NSString *string = nil;
        NSAttributedString *attstr = nil;

        if (NS_EXTRA(NSCell, self)->_formatter)
            string = [NS_EXTRA(NSCell, self)->_formatter stringForObjectValue: object];

        if (!string) {
            if ([object isKindOfClass: [NSString class]])
                string = (NSString *) object;
            else if ([object isKindOfClass: [NSAttributedString class]]) {
                attstr = (NSAttributedString *) object;
                string = [attstr string];
            } else if ([object respondsToSelector: @selector(descriptionWithLocale:)])
                string = [object descriptionWithLocale: [NSLocale currentLocale]];
            else if ([object respondsToSelector: @selector(description)])
                string = [object description];
            else
                string = @"";
        }

        NSTextView *editor = nil;
        if ([controlView respondsToSelector: @selector(currentEditor)]) {
            id currentEd = [(NSControl *) controlView currentEditor];
            if ([currentEd isKindOfClass: [NSTextView class]])
                editor = (NSTextView *) currentEd;
        }

        if (editor) {
            if (attstr && [editor isRichText])
                [[editor textStorage] setAttributedString: attstr];
            else
                [editor setString: string];

            [editor setSelectedRange: NSMakeRange(0, [[editor string] length])];
            [self endEditing: editor];
        } else {
            [self setStringValue: string];
        }

        [controlView setNeedsDisplay: YES];

        if (NS_EXTRA(NSCell, self)->_sendsActionOnEndEditing || [(NSControl *) controlView action] != NULL)
            [(NSControl *) controlView
                    sendAction: [(NSControl *) controlView action]
                            to: [(NSControl *) controlView target]];
    }

    return YES;
}

- (NSRect) titleRectForBounds: (NSRect) rect {
    // Keep some room for the button
    NSRect buttonFrame = [self buttonRectForBounds: rect];
    rect.size.width = MAX(0.0, NSMinX(buttonFrame) - rect.origin.x);
    rect = [super titleRectForBounds: rect];
    rect.size.width = MAX(0.0, rect.size.width);
    rect.size.height = MAX(0.0, rect.size.height);

    return rect;
}

- (NSRect) drawingRectForBounds: (NSRect) rect {
    NSRect buttonFrame = [self buttonRectForBounds: rect];
    rect.size.width = MAX(0.0, NSMinX(buttonFrame) - rect.origin.x);
    rect = [super drawingRectForBounds: rect];
    rect.size.width = MAX(0.0, rect.size.width);
    rect.size.height = MAX(0.0, rect.size.height);

    return rect;
}

- (void) drawInteriorWithFrame: (NSRect) frame inView: (NSView *) controlView {
    frame.size = [self _frameSizeForListAndDrawing];
    [super drawInteriorWithFrame: frame inView: controlView];
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) controlView {
    frame.size = [self _frameSizeForListAndDrawing];
    [super drawWithFrame: frame inView: controlView];

    [[controlView graphicsStyle]
            drawComboBoxButtonInRect: [self buttonRectForBounds: frame]
                             enabled: _buttonEnabled
                            bordered: _isButtonBordered
                             pressed: _buttonPressed];
}

@end
