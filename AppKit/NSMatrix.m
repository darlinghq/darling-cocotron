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

#import "NSControl-Private.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSCell.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSMatrix.h>
#import <AppKit/NSBrowser.h>
#import <AppKit/NSButtonCell.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSTrackingArea.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSKeyedArchiver.h>
#import <objc/runtime.h>

@interface NSControl (FieldEditor)
- (NSCell *) _cellOfFieldEditor;
- (void) _storeTextOfFieldEditor: (NSString *) text;
@end

@interface NSMatrix (Editing)
- (BOOL) _finishEditing;
- (void) _selectFirstCellIfNeeded;
- (void) _abortEditingRemovedCell;
- (void) _forgetRemovedCell: (NSCell *) cell;
- (BOOL) _takeFieldEditor;
- (BOOL) _canSelectTextOfCell: (NSCell *) cell;
- (void) _selectTextCell: (NSCell *) cell;
- (void) _editTextCell: (NSCell *) cell row: (NSInteger) row column: (NSInteger) column event: (NSEvent *) event;
@end

// The selected and the key cell, kept over a change of the cells
struct NSMatrixKeptCells {
    NSCell *selected;
    NSCell *key;
};

@interface NSObject (NSMatrixBrowserInteractions)
- (BOOL) _trackBrowserDragWithEvent: (NSEvent *) event inMatrix: (NSMatrix *) matrix;
- (BOOL) _typeSelectBrowserWithEvent: (NSEvent *) event;
@end

@implementation NSMatrix

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

// Keyed only; the keys -initWithCoder: reads, and Darling ones for the rest.
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        NSUnimplementedMethod();
        return;
    }
    [super encodeWithCoder: coder];
    NSMatrixMode mode = NS_EXTRA(NSMatrix, self)->_mode;
    // 0x00100000 says that the tab key bit is meant
    unsigned flags = 0x00100000;
    flags |= NS_EXTRA(NSMatrix, self)->_tabKeyTraversesCells ? 0x00200000 : 0;
    flags |= NS_EXTRA(NSMatrix, self)->_autosizesCells ? 0x00800000 : 0;
    flags |= NS_EXTRA(NSMatrix, self)->_drawsBackground ? 0x01000000 : 0;
    flags |= NS_EXTRA(NSMatrix, self)->_drawsCellBackground ? 0x02000000 : 0;
    flags |= NS_EXTRA(NSMatrix, self)->_selectionByRect ? 0x04000000 : 0;
    flags |= NS_EXTRA(NSMatrix, self)->_isAutoscroll ? 0x08000000 : 0;
    flags |= NS_EXTRA(NSMatrix, self)->_allowsEmptySelection ? 0x10000000 : 0;
    flags |= mode == NSListModeMatrix ? 0x20000000 : 0;
    flags |= mode == NSRadioModeMatrix ? 0x40000000 : 0;
    flags |= mode == NSHighlightModeMatrix ? 0x80000000 : 0;
    [coder encodeInt: (int) flags forKey: @"NSMatrixFlags"];
    [coder encodeInt: (int) _numberOfRows forKey: @"NSNumRows"];
    [coder encodeInt: (int) _numberOfColumns forKey: @"NSNumCols"];
    [coder encodeSize: _cellSize forKey: @"NSCellSize"];
    [coder encodeSize: _intercellSpacing forKey: @"NSIntercellSpacing"];
    [coder encodeObject: _backgroundColor forKey: @"NSBackgroundColor"];
    [coder encodeObject: NS_EXTRA(NSMatrix, self)->_cellBackgroundColor forKey: @"NSCellBackgroundColor"];
    [coder encodeObject: NSStringFromClass(_cellClass) forKey: @"NSCellClass"];
    [coder encodeObject: _protoCell forKey: @"NSProtoCell"];
    [coder encodeObject: _cells forKey: @"NSCells"];
    [coder encodeObject: [self selectedCell] forKey: @"NSSelectedCell"];
    // Observed on macOS 10.14.4 and 26.7.3: the row and column of the selected cell are archived unless they are 0,
    // and no row and column is -1.
    NSInteger row = [self selectedRow], column = [self selectedColumn];
    if (row != 0)
        [coder encodeInt: (int) row forKey: @"NSSelectedRow"];
    if (column != 0)
        [coder encodeInt: (int) column forKey: @"NSSelectedCol"];
    if ([self autorecalculatesCellSize])
        [coder encodeBool: YES forKey: @"NSAutorecalculatesCellSize"];
    [coder encodeObject: _font forKey: @"DarlingMatrixFont"];
    [coder encodeConditionalObject: NS_EXTRA(NSMatrix, self)->_target forKey: @"DarlingMatrixTarget"];
    if (NS_EXTRA(NSMatrix, self)->_action != NULL)
        [coder encodeObject: NSStringFromSelector(NS_EXTRA(NSMatrix, self)->_action) forKey: @"DarlingMatrixAction"];
    if (_doubleAction != NULL)
        [coder encodeObject: NSStringFromSelector(_doubleAction) forKey: @"DarlingMatrixDoubleAction"];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    id selectedCell;
    int flags;

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        flags = [keyed decodeIntForKey: @"NSMatrixFlags"];
        NS_EXTRA(NSMatrix, self)->_autorecalculatesCellSize = [keyed decodeBoolForKey: @"NSAutorecalculatesCellSize"];
        NSString *name;

        _numberOfRows = [keyed decodeIntForKey: @"NSNumRows"];
        _numberOfColumns = [keyed decodeIntForKey: @"NSNumCols"];
        _cellSize = [keyed decodeSizeForKey: @"NSCellSize"];
        _intercellSpacing = [keyed decodeSizeForKey: @"NSIntercellSpacing"];
        _backgroundColor =
                [[keyed decodeObjectForKey: @"NSBackgroundColor"] retain];
        NS_EXTRA(NSMatrix, self)->_cellBackgroundColor =
                [[keyed decodeObjectForKey: @"NSCellBackgroundColor"] retain];
        name = [keyed decodeObjectForKey: @"NSCellClass"];
        if ((_cellClass = NSClassFromString(name)) == Nil) {
            if (name) {
                NSLog(@"Unknown cell class '%@' in NSMatrix, using NSCell",
                      name);
            }
            _cellClass = [NSCell class];
        }
        _protoCell = [[keyed decodeObjectForKey: @"NSProtoCell"] retain];
        _cells = [[NSMutableArray alloc]
                initWithArray: [keyed decodeObjectForKey: @"NSCells"]];
        selectedCell = [keyed decodeObjectForKey: @"NSSelectedCell"];
        _font = [[keyed decodeObjectForKey: @"DarlingMatrixFont"] retain];
        NS_EXTRA(NSMatrix, self)->_target = [keyed decodeObjectForKey: @"DarlingMatrixTarget"];
        NS_EXTRA(NSMatrix, self)->_action =
                NSSelectorFromString([keyed decodeObjectForKey: @"DarlingMatrixAction"]);
        _doubleAction = NSSelectorFromString([keyed decodeObjectForKey: @"DarlingMatrixDoubleAction"]);
    } else {
        NSInteger version = [coder versionForClassName: @"NSMatrix"];

        if (version > 40) {
            // When decoding the below NSCell objects, they can actually reference this instance of the NSMatrix via the controlView.
            // NSCell will try to access the cells when the image is set.

            int selectedRow, selectedColumn;
            SEL errorAction;
            float cellWidth, cellHeight;
            float cellSpacingWidth, cellSpacingHeight;

            [coder decodeValuesOfObjCTypes:"#iiii:::ffffi@@@@@", &_cellClass, &selectedRow, &selectedColumn, &_numberOfRows, &_numberOfColumns, &NS_EXTRA(NSMatrix, self)->_action, &_doubleAction, &errorAction, &cellWidth, &cellHeight, &cellSpacingWidth, &cellSpacingHeight, &flags, &_cells, &_backgroundColor, &NS_EXTRA(NSMatrix, self)->_cellBackgroundColor, &_font, &_protoCell];

            _cellSize = CGSizeMake(cellWidth, cellHeight);
            _intercellSpacing = CGSizeMake(cellSpacingWidth, cellSpacingHeight);

            objc_storeWeak(&_delegate, [coder decodeObject]);
            NS_EXTRA(NSMatrix, self)->_target = [coder decodeObject];
            selectedCell = [coder decodeObject];
        } else {
            [NSException raise: NSInvalidArgumentException
                        format: @"-[%@ %s] is not implemented for coder %@",
                                [self class], sel_getName(_cmd), coder];
        }
    }

    NS_EXTRA(NSMatrix, self)->_tabKeyTraversesCells = (flags & 0x00200000) ? YES : NO;
    NS_EXTRA(NSMatrix, self)->_autosizesCells = (flags & 0x00800000) ? YES : NO;
    NS_EXTRA(NSMatrix, self)->_drawsBackground = (flags & 0x01000000) ? YES : NO;
    NS_EXTRA(NSMatrix, self)->_drawsCellBackground = (flags & 0x02000000) ? YES : NO;
    NS_EXTRA(NSMatrix, self)->_selectionByRect = (flags & 0x04000000) ? YES : NO;
    NS_EXTRA(NSMatrix, self)->_isAutoscroll = (flags & 0x08000000) ? YES : NO;
    NS_EXTRA(NSMatrix, self)->_allowsEmptySelection = (flags & 0x10000000) ? YES : NO;

    NS_EXTRA(NSMatrix, self)->_mode = NSTrackModeMatrix;
    if (flags & 0x20000000)
        NS_EXTRA(NSMatrix, self)->_mode = NSListModeMatrix;
    if (flags & 0x40000000)
        NS_EXTRA(NSMatrix, self)->_mode = NSRadioModeMatrix;
    if (flags & 0x80000000)
        NS_EXTRA(NSMatrix, self)->_mode = NSHighlightModeMatrix;

    if (![coder allowsKeyedCoding]) {
        if ((NS_EXTRA(NSMatrix, self)->_selectedIndex = [_cells indexOfObjectIdenticalTo: selectedCell]) != NSNotFound)
            [self selectCell: selectedCell];
        else
            NS_EXTRA(NSMatrix, self)->_selectedIndex = -1;
        return self;
    }

    // QUIRK: without the other bit the matrix has the default, which depends on the mode. Evidence: black-box observation of the options
    // and of our own archives on macOS 26.7.3 (tier 2). Test: tests/appkit-matrix-decoding.m
    if (!(flags & 0x00100000))
        NS_EXTRA(NSMatrix, self)->_tabKeyTraversesCells = [self mode] != NSRadioModeMatrix;

    // QUIRK: the cells keep their states. In radio mode the first one that is on is selected, or the first one of all if there has to be
    // a selection. In the other modes none is. Evidence and test as above. Older archives name the selected cell.
    if ([self mode] == NSRadioModeMatrix) {
        for (NSCell *cell in _cells)
            if ([cell state] != NSOffState) {
                selectedCell = cell;
                break;
            }
        if (selectedCell == nil && ![self allowsEmptySelection] && [_cells count] > 0 && ![[_cells objectAtIndex: 0] isSelectable]) {
            selectedCell = [_cells objectAtIndex: 0];
            [selectedCell setState: NSOnState];
        }
    }
    NSUInteger index = selectedCell != nil ? [_cells indexOfObjectIdenticalTo: selectedCell] : NSNotFound;
    NS_EXTRA(NSMatrix, self)->_selectedIndex = index != NSNotFound ? (NSInteger) index : -1;
    NS_EXTRA(NSMatrix, self)->_keyCellIndex = NS_EXTRA(NSMatrix, self)->_selectedIndex;
    return self;
}

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    NS_EXTRA(NSMatrix, self)->_target = nil;
    NS_EXTRA(NSMatrix, self)->_action = NULL;
    _doubleAction = NULL;
    _font = [[NSFont systemFontOfSize: 0] retain];
    _cells = [NSMutableArray new];
    _numberOfRows = 0;
    _numberOfColumns = 1;
    NS_EXTRA(NSMatrix, self)->_selectedIndex = -1;
    NS_EXTRA(NSMatrix, self)->_keyCellIndex = -1;
    _cellSize = NSMakeSize(frame.size.width, 20);
    _intercellSpacing = NSMakeSize(0, 0);
    _protoCell = nil;
    _cellClass = [NSCell class];
    NS_EXTRA(NSMatrix, self)->_mode = NSListModeMatrix;
    NS_EXTRA(NSMatrix, self)->_tabKeyTraversesCells = YES;
    // A matrix selects by rectangle unless told otherwise (isSelectionByRect is documented as YES by default).
    NS_EXTRA(NSMatrix, self)->_selectionByRect = YES;

    return self;
}

- initWithFrame: (NSRect) frame
                   mode: (NSMatrixMode) mode
              prototype: (NSCell *) prototype
           numberOfRows: (NSInteger) rows
        numberOfColumns: (NSInteger) columns
{
    NSInteger i;

    [self initWithFrame: frame];

    NS_EXTRA(NSMatrix, self)->_mode = mode;
    _protoCell = [prototype copy];
    _numberOfRows = rows;
    _numberOfColumns = columns;
    for (i = 0; i < rows * columns; i++)
        [_cells addObject: [[_protoCell copy] autorelease]];
    [self _selectFirstCellIfNeeded];

    return self;
}

- initWithFrame: (NSRect) frame
                   mode: (NSMatrixMode) mode
              cellClass: (Class) cls
           numberOfRows: (NSInteger) rows
        numberOfColumns: (NSInteger) columns
{
    NSInteger i;

    [self initWithFrame: frame];

    NS_EXTRA(NSMatrix, self)->_mode = mode;
    _cellClass = cls;
    _numberOfRows = rows;
    _numberOfColumns = columns;
    for (i = 0; i < rows * columns; i++)
        [_cells addObject: [[[cls alloc] init] autorelease]];
    [self _selectFirstCellIfNeeded];

    return self;
}

- (void) dealloc {
    // A weak slot has to be unregistered before the memory holding it goes.
    objc_storeWeak(&_delegate, nil);
    for (NSCell *cell in _cells)
        if ([cell controlView] == self)
            [cell setControlView: nil];
    [_font release];
    [_backgroundColor release];
    [NS_EXTRA(NSMatrix, self)->_cellBackgroundColor release];
    [_cells release];
    [_protoCell release];
    [NS_EXTRA(NSMatrix, self)->_editedCell release];
    NS_EXTRA(NSMatrix, self)->_editedCell = nil;
    [NS_EXTRA(NSMatrix, self)->_storedText release];
    [NS_EXTRA(NSMatrix, self)->_storedCellText release];
    [NS_EXTRA(NSMatrix, self)->_cellToolTips release];
    [NS_EXTRA(NSMatrix, self)->_cellToolTipTags release];
    NS_EXTRA_FREE(NSMatrix, self);
    [super dealloc];
}

// See -[NSControl canBecomeKeyView]: radio, check and push button matrices only; text cell matrices and forms stay in the loop.
- (BOOL) _tabsOnlyWithFullKeyboardAccess {
    NSUInteger i, count = [_cells count];

    if ([_cellClass isSubclassOfClass: [NSButtonCell class]] || [_protoCell isKindOfClass: [NSButtonCell class]])
        return YES;
    for (i = 0; i < count; i++)
        if ([[_cells objectAtIndex: i] isKindOfClass: [NSButtonCell class]])
            return YES;
    return NO;
}

- (BOOL) resignFirstResponder {
    [self setNeedsDisplay: YES];
    return [super resignFirstResponder];
}

- (void) setRefusesFirstResponder: (BOOL) flag {
    NS_EXTRA(NSMatrix, self)->_refusesFirstResponder = flag;
}

- (BOOL) refusesFirstResponder {
    return NS_EXTRA(NSMatrix, self)->_refusesFirstResponder;
}

- (void) resizeWithOldSuperviewSize: (NSSize) oldSize {
    [super resizeWithOldSuperviewSize: oldSize];

    if (NS_EXTRA(NSMatrix, self)->_autosizesCells) {
        NSRect frame = [self frame];

        if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewWidthSizable) {
            if (_numberOfColumns == 0)
                _cellSize.width = frame.size.width;
            else
                _cellSize.width =
                        (frame.size.width -
                         (_numberOfColumns - 1) * _intercellSpacing.width) /
                        _numberOfColumns;
        }

        if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewHeightSizable) {
            if (_numberOfRows == 0)
                _cellSize.height = frame.size.height;
            else
                _cellSize.height =
                        (frame.size.height -
                         (_numberOfRows - 1) * _intercellSpacing.height) /
                        _numberOfRows;
        }
        [self _updateCellToolTipRectsIfNeeded];
    }
}

- (void) sizeToFit {
    NSSize size;

    size.width = _cellSize.width * _numberOfColumns +
                 _intercellSpacing.width * (_numberOfColumns - 1);
    size.height = _cellSize.height * _numberOfRows +
                  _intercellSpacing.height * (_numberOfRows - 1);

    [self setFrameSize: NSMakeSize(MAX(size.width, 0), MAX(size.height, 0))];
}

- (BOOL) isFlipped {
    return YES;
}

- (void) resetCursorRects {
    NSRect visibleRect = [self visibleRect];
    NSInteger row, col;

    for (row = 0; row < _numberOfRows; row++)
        for (col = 0; col < _numberOfColumns; col++) {
            NSRect frame = [self cellFrameAtRow: row column: col];

            if (NSIntersectsRect(frame, visibleRect)) {
                NSCell *cell = [self cellAtRow: row column: col];

                [cell resetCursorRect: frame inView: self];
            }
        }
}

- (NSFont *) font {
    return _font;
}

- (void) setFont: (NSFont *) font {
    font = [font retain];
    [_font release];
    _font = font;
}

- target {
    return NS_EXTRA(NSMatrix, self)->_target;
}

- (SEL) action {
    return NS_EXTRA(NSMatrix, self)->_action;
}

// QUIRK: the delegate reads nil once it is deallocated. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-editing.m
- delegate {
    return objc_loadWeak(&_delegate);
}

- (SEL) doubleAction {
    return _doubleAction;
}

- (Class) cellClass {
    return _cellClass;
}

- prototype {
    return _protoCell;
}

- (NSArray *) cells {
    return _cells;
}

- cellWithTag: (NSInteger) tag {
    NSUInteger i, count = [_cells count];

    for (i = 0; i < count; i++) {
        NSCell *cell = [_cells objectAtIndex: i];
        if ([cell tag] == tag)
            return cell;
    }

    return nil;
}

- cellAtRow: (NSInteger) row column: (NSInteger) column {
    NSUInteger index = row * _numberOfColumns + column;

    if (index >= [_cells count])
        return nil;

    // bounds checking added for keyboard spatial movement, hopefully doesn't
    // blow up anything which relies on broken behavior
    if (row < 0 || row >= _numberOfRows)
        return nil;
    if (column < 0 || column >= _numberOfColumns)
        return nil;

    return [_cells objectAtIndex: index];
}

- (NSRect) cellFrameAtRow: (NSInteger) row column: (NSInteger) column {
    NSRect result;

    result.origin.x =
            column * _cellSize.width + column * _intercellSpacing.width;
    result.origin.y = row * _cellSize.height + row * _intercellSpacing.height;
    result.size = _cellSize;

    return result;
}

- (BOOL) getRow: (NSInteger *) row
         column: (NSInteger *) column
         ofCell: (NSCell *) cell
{
    // This method can get called during initWithCoder before we have decoded the cells,
    // so make sure we don't try to use _cells in that case
    if (_cells == nil) {
        return NO;
    }

    NSInteger index = [_cells indexOfObjectIdenticalTo: cell];

    if (index != NSNotFound) {
        *row = index / _numberOfColumns;
        *column = index % _numberOfColumns;
        return YES;
    }

    return NO;
}

- (BOOL) getRow: (NSInteger *) row
          column: (NSInteger *) column
        forPoint: (NSPoint) point
{
    NSRect cellFrame;

    *row = point.y / (_cellSize.height + _intercellSpacing.height);
    *column = point.x / (_cellSize.width + _intercellSpacing.width);

    cellFrame = [self cellFrameAtRow: *row column: *column];

    return NSMouseInRect(point, cellFrame, [self isFlipped]);
}

- (NSInteger) numberOfRows {
    return _numberOfRows;
}

- (NSInteger) numberOfColumns {
    return _numberOfColumns;
}

- (void) getNumberOfRows: (NSInteger *) rows columns: (NSInteger *) columns {
    *rows = _numberOfRows;
    *columns = _numberOfColumns;
}

- (void) _updateCellToolTipRects {
    NSMutableArray *tags = NS_EXTRA(NSMatrix, self)->_cellToolTipTags;
    if (tags != nil) {
        for (NSNumber *tag in tags)
            [self removeToolTip: [tag integerValue]];
        [tags removeAllObjects];
    }

    NSMutableDictionary *tips = NS_EXTRA(NSMatrix, self)->_cellToolTips;
    if ([tips count] == 0)
        return;

    if (tags == nil) {
        tags = [[NSMutableArray alloc] init];
        NS_EXTRA(NSMatrix, self)->_cellToolTipTags = tags;
    }

    for (NSInteger row = 0; row < _numberOfRows; row++) {
        for (NSInteger col = 0; col < _numberOfColumns; col++) {
            NSCell *cell = [self cellAtRow: row column: col];
            NSString *tip = [tips objectForKey: [NSValue valueWithPointer: cell]];
            if ([tip length] > 0) {
                NSToolTipTag tag = [self addToolTipRect: [self cellFrameAtRow: row column: col]
                                                  owner: tip
                                               userData: NULL];
                [tags addObject: [NSNumber numberWithInteger: tag]];
            }
        }
    }
}

- (void) _updateCellToolTipRectsIfNeeded {
    if ([NS_EXTRA(NSMatrix, self)->_cellToolTips count] > 0 ||
        [NS_EXTRA(NSMatrix, self)->_cellToolTipTags count] > 0)
        [self _updateCellToolTipRects];
}

- (NSString *) toolTip {
    NSMutableArray *cellTags = NS_EXTRA(NSMatrix, self)->_cellToolTipTags;
    for (NSTrackingArea *area in NS_EXTRA(NSView, self)->_trackingAreas) {
        if (![area _isToolTip])
            continue;
        if ([area _isFromTagAPI] &&
            [cellTags containsObject: [NSNumber numberWithInteger: [area _tag]]])
            continue;
        return [area owner];
    }
    return nil;
}

- (void) setToolTip: (NSString *) string {
    [super setToolTip: string];
    [self _updateCellToolTipRectsIfNeeded];
}

- (void) removeAllToolTips {
    [NS_EXTRA(NSMatrix, self)->_cellToolTipTags removeAllObjects];
    [super removeAllToolTips];
}

- (NSString *) toolTipForCell: (NSCell *) cell {
    if (cell == nil)
        return nil;
    NSString *tip = [NS_EXTRA(NSMatrix, self)->_cellToolTips objectForKey: [NSValue valueWithPointer: cell]];
    return tip != nil ? [[tip retain] autorelease] : nil;
}

- keyCell {
    if (NS_EXTRA(NSMatrix, self)->_keyCellIndex == -1)
        return nil;

    return [_cells objectAtIndex: NS_EXTRA(NSMatrix, self)->_keyCellIndex];
}

- (NSMatrixMode) mode {
    return NS_EXTRA(NSMatrix, self)->_mode;
}

- (BOOL) allowsEmptySelection {
    return NS_EXTRA(NSMatrix, self)->_allowsEmptySelection;
}

- (BOOL) tabKeyTraversesCells {
    return NS_EXTRA(NSMatrix, self)->_tabKeyTraversesCells;
}

- (BOOL) autosizesCells {
    return NS_EXTRA(NSMatrix, self)->_autosizesCells;
}

- (NSSize) cellSize {
    return _cellSize;
}

- (NSSize) intercellSpacing {
    return _intercellSpacing;
}

- (BOOL) drawsBackground {
    return NS_EXTRA(NSMatrix, self)->_drawsBackground;
}

- (NSColor *) backgroundColor {
    return _backgroundColor;
}

- (BOOL) drawsCellBackground {
    return NS_EXTRA(NSMatrix, self)->_drawsCellBackground;
}

- (NSColor *) cellBackgroundColor {
    return NS_EXTRA(NSMatrix, self)->_cellBackgroundColor;
}

- (BOOL) isAutoscroll {
    return NS_EXTRA(NSMatrix, self)->_isAutoscroll;
}

- (NSInteger) selectedRow {
    if (NS_EXTRA(NSMatrix, self)->_selectedIndex < 0 || _numberOfRows == 0 || _numberOfColumns == 0)
        return -1;

    return NS_EXTRA(NSMatrix, self)->_selectedIndex / _numberOfColumns;
}

- (NSInteger) selectedColumn {
    if (NS_EXTRA(NSMatrix, self)->_selectedIndex < 0 || _numberOfRows == 0 || _numberOfColumns == 0)
        return -1;

    return NS_EXTRA(NSMatrix, self)->_selectedIndex % _numberOfColumns;
}

- selectedCell {
    if (NS_EXTRA(NSMatrix, self)->_selectedIndex < 0)
        return nil;

    // FIX shouldn't need this check if _selectedIndex is kept in sync
    if (NS_EXTRA(NSMatrix, self)->_selectedIndex >= [_cells count])
        return nil;

    return [_cells objectAtIndex: NS_EXTRA(NSMatrix, self)->_selectedIndex];
}

- (NSArray *) selectedCells {
    NSMutableArray *result = [NSMutableArray array];
    NSCell *selected = [self selectedCell];
    NSInteger i, count = [_cells count];

    for (i = 0; i < count; i++) {
        NSCell *cell = [_cells objectAtIndex: i];

        if (cell == selected || [cell isHighlighted])
            [result addObject: cell];
    }

    return result;
}

- (void) setDelegate: delegate {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    struct {
        SEL selector;
        NSString *name;
    } notes[] = {{@selector(controlTextDidBeginEditing:),
                  NSControlTextDidBeginEditingNotification},
                 {@selector(controlTextDidChange:),
                  NSControlTextDidChangeNotification},
                 {@selector(controlTextDidEndEditing:),
                  NSControlTextDidEndEditingNotification},
                 {NULL, nil}};
    NSInteger i;

    // The raw value is only an identity here, never messaged: see -[NSTextField setDelegate:].
    id oldDelegate = _delegate;
    if (oldDelegate != nil)
        for (i = 0; notes[i].selector != NULL; i++)
            [center removeObserver: oldDelegate name: notes[i].name object: self];

    objc_storeWeak(&_delegate, delegate);

    for (i = 0; notes[i].selector != NULL; i++)
        if ([delegate respondsToSelector: notes[i].selector])
            [center addObserver: delegate
                       selector: notes[i].selector
                           name: notes[i].name
                         object: self];
}

- (void) setTarget: target {
    NS_EXTRA(NSMatrix, self)->_target = target;
}

- (void) setAction: (SEL) action {
    NS_EXTRA(NSMatrix, self)->_action = action;
}

- (void) setDoubleAction: (SEL) action {
    _doubleAction = action;
}

- (void) setCellClass: (Class) class {
    _cellClass = class;
}

- (void) setPrototype: (NSCell *) cell {
    cell = [cell retain];
    [_protoCell release];
    _protoCell = cell;
}

- (void) _deselectAllCells {
    NSUInteger i, count = [_cells count];

    NS_EXTRA(NSMatrix, self)->_selectedIndex = -1;
    NS_EXTRA(NSMatrix, self)->_keyCellIndex = -1;

    for (i = 0; i < count; i++) {
        [[_cells objectAtIndex: i] setState: NSOffState];
        if ([self mode] == NSListModeMatrix)
            [[_cells objectAtIndex: i] setHighlighted: NO];
    }
}

// QUIRK: a radio matrix that has to have a selection starts with its first cell. If that has text to edit, it is edited, and is left alone
// where that is not possible, as outside of a window. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-selection.m
- (void) _selectFirstCellIfNeeded {
    if ([self mode] != NSRadioModeMatrix || [self allowsEmptySelection] || [_cells count] == 0)
        return;

    NSCell *cell = [_cells objectAtIndex: 0];
    if ([self _canSelectTextOfCell: cell])
        [self selectCell: cell];
    else if ([cell type] != NSTextCellType || ![cell isSelectable])
        [self _selectCell: cell deselectOthers: YES];
}

// QUIRK: the selection stays with its cell when cells are inserted, removed or sorted. Without the cell nothing is selected, or the
// first cell as above.
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-selection.m
- (struct NSMatrixKeptCells) _keptCells {
    NSInteger keyIndex = NS_EXTRA(NSMatrix, self)->_keyCellIndex;
    struct NSMatrixKeptCells kept;

    kept.selected = [[[self selectedCell] retain] autorelease];
    kept.key = keyIndex >= 0 && keyIndex < [_cells count] ? [[[_cells objectAtIndex: keyIndex] retain] autorelease] : nil;
    return kept;
}

- (void) _restoreKeptCells: (struct NSMatrixKeptCells) kept {
    NSCell *selected = kept.selected;
    NSCell *key = kept.key;
    if (selected != nil) {
        NSUInteger index = [_cells indexOfObjectIdenticalTo: selected];

        if (index == NSNotFound) {
            [self _abortEditingRemovedCell];
            [self _setSelectedIndexFromCell: nil];
            [self _selectFirstCellIfNeeded];
        } else if (index != NS_EXTRA(NSMatrix, self)->_selectedIndex) {
            [self _setSelectedIndexFromCell: selected];
        }
    }
    NSUInteger index = key != nil ? [_cells indexOfObjectIdenticalTo: key] : NSNotFound;
    NS_EXTRA(NSMatrix, self)->_keyCellIndex = index != NSNotFound ? (NSInteger) index : NS_EXTRA(NSMatrix, self)->_selectedIndex;
    [self setNeedsDisplay: YES];
}

- (void) sortUsingFunction: (NSInteger (*)(id, id, void *)) compare context: (void *) context {
    struct NSMatrixKeptCells kept = [self _keptCells];

    [_cells sortUsingFunction: compare context: context];
    [self _restoreKeptCells: kept];
    [self _updateCellToolTipRectsIfNeeded];
}

- (void) sortUsingSelector: (SEL) comparator {
    struct NSMatrixKeptCells kept = [self _keptCells];

    [_cells sortUsingSelector: comparator];
    [self _restoreKeptCells: kept];
    [self _updateCellToolTipRectsIfNeeded];
}

- (void) renewRows: (NSInteger) rows columns: (NSInteger) columns {
    // The cells get new contents.
    [self abortEditing];
    [self _deselectAllCells];
    while (_numberOfRows < rows)
        [self addRow];
    while (_numberOfRows > rows)
        [self removeRow: _numberOfRows - 1];
    while (_numberOfColumns < columns)
        [self addColumn];
    while (_numberOfColumns > columns)
        [self removeColumn: _numberOfColumns - 1];

    // Given cells can be on already.
    [self _deselectAllCells];
    [self _selectFirstCellIfNeeded];
}

- (NSCell *) makeCellAtRow: (NSInteger) row column: (NSInteger) column {
    NSCell *result = [[_protoCell copy] autorelease];

    if (result == nil)
        result = [[[_cellClass alloc] init] autorelease];

    return result;
}

- (void) putCell: (NSCell *) cell
           atRow: (NSInteger) row
          column: (NSInteger) column
{
    NSUInteger index = row * _numberOfColumns + column;

    if (NS_EXTRA(NSMatrix, self)->_editedCell != nil && [_cells objectAtIndex: index] == NS_EXTRA(NSMatrix, self)->_editedCell) {
        [NS_EXTRA(NSMatrix, self)->_editedCell release];
        NS_EXTRA(NSMatrix, self)->_editedCell = [cell retain];
        [cell setControlView: self];
        NS_EXTRA(NSMatrix, self)->_editedTextChanged = NO;
        [self _noteStoredText];
    }
    NSCell *previous = [[_cells objectAtIndex: index] retain];
    [_cells replaceObjectAtIndex: index withObject: cell];
    [self _forgetRemovedCell: previous];
    [previous release];
    [self _updateCellToolTipRectsIfNeeded];
    [self setNeedsDisplayInRect: [self cellFrameAtRow: row column: column]];
}

// Inserting rows and columns: an index past the last row or column appends. Given cells must be one per column
// (row) or one per row (column), else NSInternalInconsistencyException is raised and the matrix is unchanged; nil
// cells make new ones with -makeCellAtRow:column:.

- (void) addRow {
    [self insertRow: _numberOfRows withCells: nil];
}

- (void) addRowWithCells: (NSArray *) cells {
    [self insertRow: _numberOfRows withCells: cells];
}

- (void) insertRow: (NSInteger) row {
    [self insertRow: row withCells: nil];
}

- (void) insertRow: (NSInteger) row withCells: (NSArray *) cells {
    if (cells != nil && (NSInteger) [cells count] != _numberOfColumns)
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[NSMatrix insertRow:withCells:] needs one cell per column (%ld), got %lu",
                            (long) _numberOfColumns, (unsigned long) [cells count]];
    if (row < 0)
        row = 0;
    if (row > _numberOfRows)
        row = _numberOfRows;

    struct NSMatrixKeptCells kept = [self _keptCells];

    for (NSInteger column = 0; column < _numberOfColumns; column++) {
        NSCell *cell = cells ? [cells objectAtIndex: column] : [self makeCellAtRow: row column: column];
        [_cells insertObject: cell atIndex: row * _numberOfColumns + column];
    }
    _numberOfRows++;
    [self _restoreKeptCells: kept];
    [self _updateCellToolTipRectsIfNeeded];
}

// A cell does not retain its control view, and can outlive the matrix or its place in it. Drawing sets it again for a cell that is
// still elsewhere in the matrix.
- (void) _forgetRemovedCell: (NSCell *) cell {
    if ([cell controlView] == self)
        [cell setControlView: nil];
    if (NS_EXTRA(NSMatrix, self)->_cellToolTips != nil &&
        [_cells indexOfObjectIdenticalTo: cell] == NSNotFound)
        [NS_EXTRA(NSMatrix, self)->_cellToolTips removeObjectForKey: [NSValue valueWithPointer: cell]];
}

- (void) _abortEditingRemovedCell {
    if (NS_EXTRA(NSControl, self)->_currentEditor != nil && [_cells indexOfObjectIdenticalTo: [self _cellOfFieldEditor]] == NSNotFound)
        [self abortEditing];
}

- (void) removeRow: (NSInteger) row {
    struct NSMatrixKeptCells kept = [self _keptCells];

    for (NSInteger i = 0; i < _numberOfColumns; i++) {
        NSCell *cell = [[_cells objectAtIndex: row * _numberOfColumns] retain];
        [_cells removeObjectAtIndex: row * _numberOfColumns];
        [self _forgetRemovedCell: cell];
        [cell release];
    }
    _numberOfRows--;
    [self _restoreKeptCells: kept];
    [self _abortEditingRemovedCell];
    [self _updateCellToolTipRectsIfNeeded];
}

- (void) addColumn {
    [self insertColumn: _numberOfColumns withCells: nil];
}

- (void) addColumnWithCells: (NSArray *) cells {
    [self insertColumn: _numberOfColumns withCells: cells];
}

- (void) insertColumn: (NSInteger) column {
    [self insertColumn: column withCells: nil];
}

- (void) insertColumn: (NSInteger) column withCells: (NSArray *) cells {
    if (cells != nil && (NSInteger) [cells count] != _numberOfRows)
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[NSMatrix insertColumn:withCells:] needs one cell per row (%ld), got %lu",
                            (long) _numberOfRows, (unsigned long) [cells count]];
    if (column < 0)
        column = 0;
    if (column > _numberOfColumns)
        column = _numberOfColumns;

    // from the last row up, so that the indexes of the rows above stay as they were
    struct NSMatrixKeptCells kept = [self _keptCells];

    for (NSInteger row = _numberOfRows - 1; row >= 0; row--) {
        NSCell *cell = cells ? [cells objectAtIndex: row] : [self makeCellAtRow: row column: column];
        [_cells insertObject: cell atIndex: row * _numberOfColumns + column];
    }
    _numberOfColumns++;
    [self _restoreKeptCells: kept];
    [self _updateCellToolTipRectsIfNeeded];
}

- (void) removeColumn: (NSInteger) col {
    struct NSMatrixKeptCells kept = [self _keptCells];

    for (NSInteger row = _numberOfRows - 1; row >= 0; row--) {
        NSCell *cell = [[_cells objectAtIndex: row * _numberOfColumns + col] retain];
        [_cells removeObjectAtIndex: row * _numberOfColumns + col];
        [self _forgetRemovedCell: cell];
        [cell release];
    }
    _numberOfColumns--;
    [self _restoreKeptCells: kept];
    [self _abortEditingRemovedCell];
    [self _updateCellToolTipRectsIfNeeded];
}

- (void) setToolTip: (NSString *) tip forCell: (NSCell *) cell {
    if (cell == nil || [_cells indexOfObjectIdenticalTo: cell] == NSNotFound)
        return;

    NSValue *key = [NSValue valueWithPointer: cell];
    NSMutableDictionary *tips = NS_EXTRA(NSMatrix, self)->_cellToolTips;

    if (tip == nil) {
        if (tips == nil || [tips objectForKey: key] == nil)
            return;
        [tips removeObjectForKey: key];
    } else {
        if (tips == nil) {
            tips = [[NSMutableDictionary alloc] init];
            NS_EXTRA(NSMatrix, self)->_cellToolTips = tips;
        }
        NSString *copy = [tip copy];
        [tips setObject: copy forKey: key];
        [copy release];
    }
    [self _updateCellToolTipRects];
}

- (void) setKeyCell: cell {
    NS_EXTRA(NSMatrix, self)->_keyCellIndex = [_cells indexOfObjectIdenticalTo: cell];
}

- (void) setMode: (NSMatrixMode) mode {
    NS_EXTRA(NSMatrix, self)->_mode = mode;
}

- (void) setAllowsEmptySelection: (BOOL) flag {
    NS_EXTRA(NSMatrix, self)->_allowsEmptySelection = flag;
}

- (BOOL) isSelectionByRect {
    return NS_EXTRA(NSMatrix, self)->_selectionByRect;
}

- (void) setSelectionByRect: (BOOL) flag {
    NS_EXTRA(NSMatrix, self)->_selectionByRect = flag;
}

- (void) setTabKeyTraversesCells: (BOOL) flag {
    NS_EXTRA(NSMatrix, self)->_tabKeyTraversesCells = flag;
}

- (void) setAutosizesCells: (BOOL) flag {
    NS_EXTRA(NSMatrix, self)->_autosizesCells = flag;
}

- (void) setCellSize: (NSSize) size {
    _cellSize = size;
    [self _updateCellToolTipRectsIfNeeded];
}

- (void) setIntercellSpacing: (NSSize) size {
    _intercellSpacing = size;
    [self _updateCellToolTipRectsIfNeeded];
}

- (void) setDrawsBackground: (BOOL) flag {
    NS_EXTRA(NSMatrix, self)->_drawsBackground = flag;
}

- (void) setBackgroundColor: (NSColor *) color {
    color = [color retain];
    [_backgroundColor release];
    _backgroundColor = color;
    [self setNeedsDisplay: YES];
}

- (void) setDrawsCellBackground: (BOOL) flag {
    NS_EXTRA(NSMatrix, self)->_drawsCellBackground = flag;
}

- (void) setCellBackgroundColor: (NSColor *) color {
    color = [color retain];
    [NS_EXTRA(NSMatrix, self)->_cellBackgroundColor release];
    NS_EXTRA(NSMatrix, self)->_cellBackgroundColor = color;
    [self setNeedsDisplay: YES];
}

- (void) setAutoscroll: (BOOL) flag {
    NS_EXTRA(NSMatrix, self)->_isAutoscroll = flag;
}

// QUIRK: a row or column after the last one changes nothing.
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-selection.m
- (void) selectCellAtRow: (NSInteger) row column: (NSInteger) column {
    NSCell *cell;

    if (row >= 0 && column >= 0 && (row >= _numberOfRows || column >= _numberOfColumns))
        return;
    if (row < 0 || row >= _numberOfRows)
        cell = nil;
    else if (column < 0 || column >= _numberOfColumns)
        cell = nil;
    else
        cell = [_cells objectAtIndex: row * _numberOfColumns + column];

    [self selectCell: cell];
}

- (void) _setSelectedIndexFromCell: (NSCell *) select {
    [self willChangeValueForKey: @"selectedTag"];
    [self willChangeValueForKey: @"selectedIndex"];
    if (select == nil)
        NS_EXTRA(NSMatrix, self)->_selectedIndex = -1;
    else
        NS_EXTRA(NSMatrix, self)->_selectedIndex = [_cells indexOfObjectIdenticalTo: select];

    NS_EXTRA(NSMatrix, self)->_keyCellIndex = NS_EXTRA(NSMatrix, self)->_selectedIndex;
    [self didChangeValueForKey: @"selectedIndex"];
    [self didChangeValueForKey: @"selectedTag"];
}

- (void) _selectCell: (NSCell *) select deselectOthers: (BOOL) deselectOthers {
    if ([self mode] == NSRadioModeMatrix) {
        if (![self allowsEmptySelection] && select == nil)
            return;
    }

    if (deselectOthers)
        [self _deselectAllCells];

    [self _setSelectedIndexFromCell: select];
    [select setState: NSOnState];
    if ([self mode] == NSListModeMatrix)
        [select setHighlighted: YES];

    [self setNeedsDisplay: YES];
}

// QUIRK: selecting a cell with text that can be edited or selected starts editing it, also when the matrix did not have the focus.
// What is being edited in the window is finished first; if its delegate refuses that, the selection stays. Evidence: black-box
// observation on macOS 26.7.3 (tier 2). Test: tests/appkit-matrix-editing.m
// A cell that cannot be edited also ends editing here; macOS goes on editing the old cell then if the new one is enabled.
- (void) selectCell: (NSCell *) select {
    // The delegate can release both in the messages about the end of editing.
    [[self retain] autorelease];
    [[select retain] autorelease];

    BOOL known = select != nil && [_cells indexOfObjectIdenticalTo: select] != NSNotFound;
    BOOL edits = [self _canSelectTextOfCell: select];
    if (select != nil && !(edits ? [self _takeFieldEditor] : [self _finishEditing]))
        return;
    if (known && [_cells indexOfObjectIdenticalTo: select] == NSNotFound)
        return; // the delegate removed it
    // QUIRK: the other cells keep their state in highlight and track mode.
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-selection.m
    [self _selectCell: select deselectOthers: [self mode] == NSListModeMatrix || [self mode] == NSRadioModeMatrix];
    if (edits && [self _canSelectTextOfCell: select])
        [self _selectTextCell: select];
}

- (BOOL) selectCellWithTag: (NSInteger) tag {
    NSCell *cell = [self cellWithTag: tag];

    if (cell == nil)
        return NO; // the selection stays
    [self selectCell: cell];
    return YES;
}

// QUIRK: selects the cells in list mode only. In highlight and track mode it turns them on, in radio mode it does nothing.
//
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-selection.m
- (void) selectAll: sender {
    if ([self mode] == NSRadioModeMatrix)
        return;
    for (NSCell *cell in _cells) {
        if ([self mode] == NSListModeMatrix)
            [self _selectCell: cell deselectOthers: NO];
        else
            [cell setState: NSOnState];
    }
    [self setNeedsDisplay: YES];
}

- (NSRect) _cellsBetween: (NSInteger) one and: (NSInteger) other {
    NSInteger row = one / _numberOfColumns, column = one % _numberOfColumns;
    NSInteger otherRow = other / _numberOfColumns, otherColumn = other % _numberOfColumns;

    return NSMakeRect(MIN(column, otherColumn), MIN(row, otherRow), ABS(column - otherColumn) + 1, ABS(row - otherRow) + 1);
}

// QUIRK: this is one step of a drag that began at the anchor and moves from one cell to another. The cells between the anchor and the new
// end get the highlight, those that the drag left get the opposite, and the rest stay as they are. By rectangle, cells that are only in
// the rectangle around both count as left. The new end becomes the selected cell. Radio mode only selects that one.
//
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-selection.m
- (void) setSelectionFrom: (NSInteger) from
                       to: (NSInteger) to
                   anchor: (NSInteger) anchor
                highlight: (BOOL) highlight
{
    NSInteger count = [_cells count];
    BOOL byRect = [self isSelectionByRect] && [self mode] != NSRadioModeMatrix;

    if (from < 0 || from >= count || to < 0 || to >= count || (byRect && (anchor < 0 || anchor >= count)))
        [NSException raise: NSRangeException
                    format: @"-[NSMatrix setSelectionFrom:to:anchor:highlight:] %ld to %ld, anchor %ld, of %ld cells", (long) from,
                            (long) to, (long) anchor, (long) count];

    if ([self mode] == NSRadioModeMatrix) {
        [self selectCell: [_cells objectAtIndex: to]];
        return;
    }

    [self _dragFrom: from to: to anchor: anchor byRect: byRect highlight: highlight onlyEnabled: NO];
}

// The step itself. A drag of the mouse leaves disabled cells alone and does not end on them.
- (void) _dragFrom: (NSInteger) from
                to: (NSInteger) to
            anchor: (NSInteger) anchor
            byRect: (BOOL) byRect
         highlight: (BOOL) highlight
       onlyEnabled: (BOOL) onlyEnabled
{
    NSInteger count = [_cells count];
    NSRect selected = byRect ? [self _cellsBetween: anchor and: to] : NSZeroRect;
    NSRect around = byRect ? NSUnionRect(selected, [self _cellsBetween: anchor and: from]) : NSZeroRect;
    for (NSInteger i = 0; i < count; i++) {
        BOOL inside, left;

        if (byRect) {
            NSPoint place = NSMakePoint(i % _numberOfColumns, i / _numberOfColumns);
            inside = NSPointInRect(place, selected);
            left = !inside && NSPointInRect(place, around);
        } else {
            BOOL before = i >= MIN(anchor, from) && i <= MAX(anchor, from);
            BOOL now = i >= MIN(anchor, to) && i <= MAX(anchor, to);
            inside = now && (!before || from == anchor);
            left = before && !now;
        }
        NSCell *cell = [_cells objectAtIndex: i];
        if ((inside || left) && (!onlyEnabled || [cell isEnabled])) {
            BOOL on = inside ? highlight : !highlight;

            [cell setState: on ? NSOnState : NSOffState];
            [cell setHighlighted: on];
            [self setNeedsDisplayInRect: [self cellFrameAtRow: i / _numberOfColumns column: i % _numberOfColumns]];
        }
    }
    NSCell *end = [_cells objectAtIndex: to];
    if (!onlyEnabled || [end isEnabled])
        [self _setSelectedIndexFromCell: end];
}

- (void) _deselectAllCellsInLockFocus {
    NSInteger row, column;

    for (row = 0; row < _numberOfRows; row++)
        for (column = 0; column < _numberOfColumns; column++) {
            NSCell *cell = [self cellAtRow: row column: column];
            NSRect cellFrame = [self cellFrameAtRow: row column: column];

            [cell setControlView: self];
            [cell setState: NSOffState];
            [cell setHighlighted: NO];
            [cell drawWithFrame: cellFrame inView: self];
        }
}

- (void) deselectAllCells {
    if ([self mode] == NSRadioModeMatrix && [self allowsEmptySelection] == NO)
        return;

    [self lockFocus];
    [self _deselectAllCellsInLockFocus];
    [self unlockFocus];
    [[self window] flushWindow];

    NS_EXTRA(NSMatrix, self)->_selectedIndex = -1;
    NS_EXTRA(NSMatrix, self)->_keyCellIndex = -1;
}

// QUIRK: other cells that are on stay on.
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-selection.m
- (void) deselectSelectedCell {
    if ([self mode] == NSRadioModeMatrix && [self allowsEmptySelection] == NO)
        return;

    NSCell *cell = [self selectedCell];
    [cell setState: NSOffState];
    if ([self mode] == NSListModeMatrix)
        [cell setHighlighted: NO];
    [self _setSelectedIndexFromCell: nil];
    [self setNeedsDisplay: YES];
}

// The intrinsic size of a matrix is that of its cells and the spacing between them, and none for a
// matrix without cells.
// QUIRK: not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2) of
// a three-row radio matrix: intrinsic size = cell width x (rows x cell height + (rows - 1) x
// spacing), and 0x0 for an empty matrix. Test: tests/appkit-matrix-intrinsic-size.m
// (test_quirk_matrix_intrinsic_size)
- (NSSize) intrinsicContentSize {
    if (_numberOfRows <= 0 || _numberOfColumns <= 0)
        return NSZeroSize;
    return NSMakeSize(_numberOfColumns * _cellSize.width + (_numberOfColumns - 1) * _intercellSpacing.width,
                      _numberOfRows * _cellSize.height + (_numberOfRows - 1) * _intercellSpacing.height);
}

- (void) sizeToCells {
    [self sizeToFit];
}

// QUIRK: in radio mode turning a cell on selects it. The selected cell stays on, unless the selection can be empty.
//
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-selection.m
- (void) setState: (NSInteger) state
            atRow: (NSInteger) row
           column: (NSInteger) column
{
    NSCell *cell = [self cellAtRow: row column: column];

    if (cell != nil) {
        NSRect frame = [self cellFrameAtRow: row column: column];

        if ([self mode] == NSRadioModeMatrix) {
            if (state != NSOffState)
                [self selectCell: cell];
            else if (cell == [self selectedCell])
                [self deselectSelectedCell];
            return;
        }
        [cell setState: state];
        [self setNeedsDisplayInRect: frame];
    }
}

- (void) highlightCell: (BOOL) highlight
                 atRow: (NSInteger) row
                column: (NSInteger) column
{
    NSCell *cell = [self cellAtRow: row column: column];

    if (cell != nil) {
        NSRect frame = [self cellFrameAtRow: row column: column];

        [self lockFocus];
        [cell highlight: highlight withFrame: frame inView: self];
        [self unlockFocus];
        [[self window] flushWindow];
    }
}

- (void) drawCellAtRow: (NSInteger) row column: (NSInteger) column {
    NSCell *cell = [self cellAtRow: row column: column];

    [self drawCell: cell];
}

- (void) scrollCellToVisibleAtRow: (NSInteger) row column: (NSInteger) column {
    NSRect frame = [self cellFrameAtRow: row column: column];
    [self scrollRectToVisible: frame];
}

// Kept and archived. The cell size changes when -sizeToCells or the program asks for it, in both states, as on macOS 10.14.4 and 26.7.3.
- (BOOL) autorecalculatesCellSize {
    return NS_EXTRA(NSMatrix, self)->_autorecalculatesCellSize;
}

- (void) setAutorecalculatesCellSize: (BOOL) flag {
    NS_EXTRA(NSMatrix, self)->_autorecalculatesCellSize = flag;
}

- (NSUInteger) mouseDownFlags {
    return NS_EXTRA(NSMatrix, self)->_lastMouseDownFlags;
}

// The documentation says that the size is then checked in resizing operations, without an effect to see on macOS 10.14.4 and 26.7.3.
- (void) setValidateSize: (BOOL) flag {
}

// Sends the action for each cell, or the selected ones, until it returns NO.
- (void) sendAction: (SEL) action to: (id) target forAllCells: (BOOL) allCells {
    if (action == NULL)
        return;
    NSArray *cells = allCells ? [[[self cells] copy] autorelease] : [self selectedCells];
    for (NSCell *cell in cells) {
        id receiver = target ?: [NSApp targetForAction: action to: nil from: cell];
        if (receiver == nil)
            return;
        IMP callback = [receiver methodForSelector: action];
        if (!((BOOL (*)(id, SEL, id)) callback)(receiver, action, cell))
            return;
    }
}

- (BOOL) sendAction {
    NSCell *cell = [self selectedCell];
    SEL action = [cell action];
    id target = [cell target];

    if (action == NULL) {
        action = [self action];
        target = [self target];
    } else if (target == nil) {
        target = [self target];
    }

    return [NSApp sendAction: action to: target from: self];
}

- (void) sendDoubleAction {
    SEL action = [self doubleAction];
    id target = [self target];

    if (action == NULL) {
        action = [[self selectedCell] action];
        target = nil;
    }

    if (action == NULL) {
        action = [self action];
        target = [self target];
    }

    [NSApp sendAction: action to: target from: self];
}

- (void) setEnabled: (BOOL) enabled {
    NSInteger count = [_cells count];

    while (--count >= 0) {
        [[_cells objectAtIndex: count] setEnabled: enabled];
    }
    [self setNeedsDisplay: YES];
}

- (BOOL) isOpaque {
    return [self drawsBackground];
}

- (void) updateCell: (NSCell *) cell {
    NSInteger row, column;

    if ([self getRow: &row column: &column ofCell: cell]) {
        NSRect frame = [self cellFrameAtRow: row column: column];

        [self setNeedsDisplayInRect: frame];
    }
    if (NS_EXTRA(NSControl, self)->_currentEditor != nil && cell == [self _cellOfFieldEditor])
        [self _showValueOfEditedCell];
}

- (void) updateCellInside: (NSCell *) cell {
    NSInteger row, column;

    if ([self getRow: &row column: &column ofCell: cell]) {
        NSRect frame = [self cellFrameAtRow: row column: column];

        [self setNeedsDisplayInRect: frame];
    }
}

- (void) drawCell: (NSCell *) cell {
    NSInteger row, column;

    if ([self getRow: &row column: &column ofCell: cell]) {
        NSRect frame = [self cellFrameAtRow: row column: column];
        [self lockFocus];
        [cell setControlView: self];
        [cell drawWithFrame: frame inView: self];
        [self unlockFocus];
        [[self window] flushWindow];
    }
}

- (void) drawRect: (NSRect) rect {
    NSInteger row, col;

    if ([self drawsBackground]) {
        [[self backgroundColor] setFill];
        NSRectFill(rect);
    }

    for (row = 0; row < _numberOfRows; row++)
        for (col = 0; col < _numberOfColumns; col++) {
            NSRect frame = [self cellFrameAtRow: row column: col];

            if (NSIntersectsRect(frame, rect)) {
                NSCell *cell = [self cellAtRow: row column: col];
                [cell setControlView: self];
                [cell drawWithFrame: frame inView: self];
            }
        }
}

- (void) _fieldEditCell: (NSCell *) cell
                    row: (NSInteger) row
                 column: (NSInteger) column
{
    [self _selectCell: cell deselectOthers: YES];

    NSText *editor = [[cell setUpFieldEditorAttributes: [[self window] fieldEditor: YES forObject: self]] retain];
    [NS_EXTRA(NSControl, self)->_currentEditor release];
    NS_EXTRA(NSControl, self)->_currentEditor = editor;
    if (NS_EXTRA(NSMatrix, self)->_editedCell != cell) {
        [NS_EXTRA(NSMatrix, self)->_editedCell release];
        NS_EXTRA(NSMatrix, self)->_editedCell = [cell retain];
    }
    NS_EXTRA(NSMatrix, self)->_storesEditedText = NO; // an exception from a formatter can have left it set
    [cell setControlView: self]; // it tells the matrix about new values
    NS_EXTRA(NSMatrix, self)->_editedTextChanged = NO;
    [self _noteStoredText];
}

- (NSCell *) _cellOfFieldEditor {
    if (NS_EXTRA(NSControl, self)->_currentEditor != nil && NS_EXTRA(NSMatrix, self)->_editedCell != nil)
        return NS_EXTRA(NSMatrix, self)->_editedCell;
    return [super _cellOfFieldEditor];
}

// Remembers that the field editor and the cell agree now.
- (void) _noteStoredText {
    BOOL outer = NS_EXTRA(NSMatrix, self)->_storesEditedText;

    NS_EXTRA(NSMatrix, self)->_storesEditedText = YES; // reading the cell must not store the text
    [NS_EXTRA(NSMatrix, self)->_storedText release];
    NS_EXTRA(NSMatrix, self)->_storedText = [[NS_EXTRA(NSControl, self)->_currentEditor string] copy];
    [NS_EXTRA(NSMatrix, self)->_storedCellText release];
    // Text that the formatter refuses is not in the cell; any value set then has to reach the editor.
    NSCell *cell = [self _cellOfFieldEditor];
    NS_EXTRA(NSMatrix, self)->_storedCellText = [cell hasValidObjectValue] ? [[cell stringValue] copy] : nil;
    NS_EXTRA(NSMatrix, self)->_storesEditedText = outer;
}

- (void) _storeTextOfFieldEditor: (NSString *) text {
    BOOL outer = NS_EXTRA(NSMatrix, self)->_storesEditedText;

    NS_EXTRA(NSMatrix, self)->_storesEditedText = YES;
    [super _storeTextOfFieldEditor: text];
    NS_EXTRA(NSMatrix, self)->_storesEditedText = outer;
    NS_EXTRA(NSMatrix, self)->_editedTextChanged = YES;
    [self _noteStoredText];
}

// Reading or drawing a cell comes here, so it stores only what the cell does not have yet: the cell keeps an object value that nobody
// edited, and a value that the program has just set. An editor that has another delegate no longer holds this matrix's text.
- (void) validateEditing {
    NSText *editor = NS_EXTRA(NSControl, self)->_currentEditor;

    if (editor == nil || NS_EXTRA(NSMatrix, self)->_storesEditedText || [editor delegate] != (id) self)
        return;
    if ([[editor string] isEqualToString: NS_EXTRA(NSMatrix, self)->_storedText] && !(NS_EXTRA(NSMatrix, self)->_editedTextChanged && [editor isRichText]))
        return;
    NS_EXTRA(NSMatrix, self)->_storesEditedText = YES;
    [super validateEditing];
    NS_EXTRA(NSMatrix, self)->_storesEditedText = NO;
    [self _noteStoredText];
}

// QUIRK: a value that the program sets on the edited cell appears in the field editor, and editing goes on with it. Evidence:
// black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-matrix-editing.m
- (void) _showValueOfEditedCell {
    NSText *editor = NS_EXTRA(NSControl, self)->_currentEditor;

    if (NS_EXTRA(NSMatrix, self)->_storesEditedText || [editor delegate] != (id) self)
        return;
    NSCell *cell = [self _cellOfFieldEditor];
    if (![cell hasValidObjectValue])
        return;

    NS_EXTRA(NSMatrix, self)->_storesEditedText = YES;
    BOOL changed = ![[cell stringValue] isEqualToString: NS_EXTRA(NSMatrix, self)->_storedCellText];
    if (changed) {
        NSString *text = [[cell formatter] editingStringForObjectValue: [cell objectValue]];
        [editor setString: text != nil ? text : [cell stringValue]];
    }
    NS_EXTRA(NSMatrix, self)->_storesEditedText = NO;
    if (changed) {
        NS_EXTRA(NSMatrix, self)->_editedTextChanged = NO;
        [self _noteStoredText];
    }
}

- (BOOL) abortEditing {
    BOOL result = [super abortEditing];

    if (NS_EXTRA(NSControl, self)->_currentEditor == nil) {
        [NS_EXTRA(NSMatrix, self)->_editedCell release];
        NS_EXTRA(NSMatrix, self)->_editedCell = nil;
    }
    return result;
}

// Ends editing the current cell, unless its delegate refuses.
- (BOOL) _finishEditing {
    NSWindow *window = [self window];

    if (NS_EXTRA(NSControl, self)->_currentEditor != nil && [window firstResponder] == NS_EXTRA(NSControl, self)->_currentEditor && ![window makeFirstResponder: window])
        return NO;
    // Still there: the editor had lost the focus without an end, as when -[NSWindow endEditingFor:] was refused, or a delegate began
    // to edit another cell when it heard of the end. What was typed is in the cell already.
    if (NS_EXTRA(NSControl, self)->_currentEditor != nil)
        [self abortEditing];
    return YES;
}

// All controls of a window share the field editor, so another one that is being edited has to finish too.
- (BOOL) _takeFieldEditor {
    NSWindow *window = [self window];

    if (![self _finishEditing])
        return NO;
    NSResponder *first = [window firstResponder];
    if ([first isKindOfClass: [NSText class]] && [(NSText *) first isFieldEditor] && ![window makeFirstResponder: window])
        return NO;

    // A delegate can have begun to edit in a third control meanwhile.
    NSText *editor = [window fieldEditor: NO forObject: self];
    id owner = [editor delegate];
    if ([owner isKindOfClass: [NSControl class]] && [(NSControl *) owner currentEditor] == editor)
        [(NSControl *) owner abortEditing];
    return YES;
}

- (BOOL) _canSelectTextOfCell: (NSCell *) cell {
    return [self window] != nil && cell != nil && [_cells indexOfObjectIdenticalTo: cell] != NSNotFound && [cell isEnabled] &&
           [cell isSelectable] && [cell type] == NSTextCellType;
}

// The next cell to edit after the index, or before it; nil if there is none
- (NSCell *) _editableCellFrom: (NSInteger) index step: (NSInteger) step {
    NSInteger count = [_cells count];

    for (index += step; index >= 0 && index < count; index += step) {
        NSCell *cell = [_cells objectAtIndex: index];
        if ([cell isEditable] && [self _canSelectTextOfCell: cell])
            return cell;
    }
    return nil;
}

// QUIRK: the text of the selected cell is selected. Without a selected cell it is that of the first enabled, editable cell; the key
// cell does not matter. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-matrix-editing.m
- (void) selectText: sender {
    NSCell *cell = [self selectedCell];

    if (cell == nil)
        cell = [self _editableCellFrom: -1 step: 1];
    if ([self _canSelectTextOfCell: cell])
        [self selectCell: cell];
}

// QUIRK: returns the matrix if there is no such cell, if the matrix is not in a window, or if the delegate refuses to end editing.
// Returns nil for a cell whose text cannot be selected; editing ends then too. Evidence: black-box observation on macOS 26.7.3
// (tier 2). Test: tests/appkit-matrix-editing.m
- selectTextAtRow: (NSInteger) row column: (NSInteger) column {
    NSCell *cell = [[[self cellAtRow: row column: column] retain] autorelease];

    [[self retain] autorelease];
    if (cell == nil || [self window] == nil)
        return self;
    if (![self _canSelectTextOfCell: cell])
        return [self _finishEditing] ? nil : self;
    if (![self _takeFieldEditor])
        return self;
    if (![self _canSelectTextOfCell: cell])
        return nil;
    [self _selectTextCell: cell];
    return cell;
}

- (void) _editBrowserCellAtRow: (NSInteger) row withEvent: (NSEvent *) event select: (BOOL) select {
    NSCell *cell = [[[self cellAtRow: row column: 0] retain] autorelease];
    if (select) {
        [self selectTextAtRow: row column: 0];
    } else if ([cell isEditable] && [self _canSelectTextOfCell: cell] &&
               [self _takeFieldEditor] && [self _canSelectTextOfCell: cell]) {
        [self _editTextCell: cell row: row column: 0 event: event];
    }
}

- (BOOL) textShouldBeginEditing: (NSText *) text {
    id delegate = [self delegate];

    if ([delegate respondsToSelector: @selector(control:textShouldBeginEditing:)] &&
        ![delegate control: self textShouldBeginEditing: text]) {
        NSBeep();
        return NO;
    }
    return YES;
}

- (BOOL) textShouldEndEditing: (NSText *) text {
    id delegate = [self delegate];

    if ([delegate respondsToSelector: @selector(control:textShouldEndEditing:)] &&
        ![delegate control: self textShouldEndEditing: text]) {
        NSBeep();
        return NO;
    }
    return YES;
}

- (void) _selectTextCell: (NSCell *) cell {
    NSInteger row, column;
    NSRect cellFrame;

    [self getRow: &row column: &column ofCell: cell];
    cellFrame = [self cellFrameAtRow: row column: column];

    [self _fieldEditCell: cell row: row column: column];
    [cell selectWithFrame: cellFrame
                   inView: self
                   editor: NS_EXTRA(NSControl, self)->_currentEditor
                 delegate: self
                    start: 0
                   length: [[cell stringValue] length]];
}

- (void) _editTextCell: (NSCell *) cell
                   row: (NSInteger) row
                column: (NSInteger) column
                 event: (NSEvent *) event
{
    NSRect cellFrame = [self cellFrameAtRow: row column: column];

    [self _fieldEditCell: cell row: row column: column];
    [cell editWithFrame: cellFrame
                 inView: self
                 editor: NS_EXTRA(NSControl, self)->_currentEditor
               delegate: self
                  event: event];
}

- (NSCell *) _enabledCellAtPoint: (NSPoint) point
                             row: (NSInteger *) row
                          column: (NSInteger *) column
{
    if ([self getRow: row column: column forPoint: point]) {
        NSCell *cell = [self cellAtRow: *row column: *column];

        if ([cell isEnabled])
            return cell;
    }

    return nil;
}

- (BOOL) _mouseDownRadio: (NSEvent *) event {
    BOOL result = NO;
    NSEvent *lastMouse = event;

    do {
        NSPoint point = [self convertPoint: [lastMouse locationInWindow]
                                  fromView: nil];
        NSInteger row, column;
        NSCell *cell;

        [[self superview] autoscroll: lastMouse];
        [self lockFocus];
        if ((cell = [self _enabledCellAtPoint: point
                                          row: &row
                                       column: &column]) != nil) {
            result = YES;

            if ([self selectedCell] != cell)
                [self highlightCell: NO
                              atRow: [self selectedRow]
                             column: [self selectedColumn]];

            [self highlightCell: YES atRow: row column: column];
            [self _selectCell: cell deselectOthers: YES];
        }
        [self unlockFocus];
        [[self window] flushWindow];
        event = [[self window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                      NSLeftMouseDraggedMask |
                                                      NSPeriodicMask];
        if ([event type] != NSPeriodic)
            lastMouse = event;

    } while ([event type] != NSLeftMouseUp);

    [self highlightCell: NO
                  atRow: [self selectedRow]
                 column: [self selectedColumn]];

    return result;
}

- (BOOL) _mouseDownHighlight: (NSEvent *) event {
    BOOL result = NO;
    NSEvent *lastMouse = event;
    do {
        NSPoint point = [self convertPoint: [lastMouse locationInWindow]
                                  fromView: nil];
        NSInteger row, column;
        NSCell *cell;

        [[self superview] autoscroll: lastMouse];
        [self lockFocus];
        if ((cell = [self _enabledCellAtPoint: point
                                          row: &row
                                       column: &column]) != nil) {
            NSRect cellFrame = [self cellFrameAtRow: row column: column];
            int currentState = [cell state];
            int nextState = [cell nextState];

            result = YES;
            [cell highlight: YES withFrame: cellFrame inView: self];

            [cell setState: nextState];

            if ([cell trackMouse: lastMouse
                              inRect: cellFrame
                              ofView: self
                        untilMouseUp: NO]) {
                NS_EXTRA(NSMatrix, self)->_selectedIndex = [_cells indexOfObjectIdenticalTo: cell];
                NS_EXTRA(NSMatrix, self)->_keyCellIndex = NS_EXTRA(NSMatrix, self)->_selectedIndex;
                [cell highlight: NO withFrame: cellFrame inView: self];
                [self unlockFocus];
                break;
            } else {
                [cell setState: currentState];
                [cell highlight: NO withFrame: cellFrame inView: self];
            }
        }
        [self unlockFocus];
        [[self window] flushWindow];
        event = [[self window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                      NSLeftMouseDraggedMask |
                                                      NSPeriodicMask];
        if ([event type] != NSPeriodic)
            lastMouse = event;
    } while ([event type] != NSLeftMouseUp);

    return result;
}

// QUIRK: a click with the Shift key moves the nearer end of the area with the selected cells to the cell, by row and by column, and the
// other end is where the drag starts. In the middle, the end after it moves.
//
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-selection.m
- (NSInteger) _anchorOfShiftClickAt: (NSInteger) clicked {
    NSInteger count = [_cells count], first = -1, last = -1;
    NSInteger top = NSIntegerMax, bottom = 0, left = NSIntegerMax, right = 0;

    for (NSInteger i = 0; i < count; i++) {
        if (![[_cells objectAtIndex: i] isHighlighted])
            continue;
        if (first < 0)
            first = i;
        last = i;
        top = MIN(top, i / _numberOfColumns);
        bottom = MAX(bottom, i / _numberOfColumns);
        left = MIN(left, i % _numberOfColumns);
        right = MAX(right, i % _numberOfColumns);
    }
    if (first < 0)
        return 0;
    if (![self isSelectionByRect])
        return clicked < (first + last) / 2 ? last : first;

    NSInteger row = clicked / _numberOfColumns < (top + bottom) / 2 ? bottom : top;
    NSInteger column = clicked % _numberOfColumns < (left + right) / 2 ? right : left;
    return row * _numberOfColumns + column;
}

// QUIRK: the Command key adds cells to the selection, or takes them out if the first one is selected. Then the selected cell stays the
// same if it is still on; otherwise it is the first one that is. The Control key makes no difference.
//
// Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-matrix-selection.m
- (BOOL) _mouseDownList: (NSEvent *) event {
    NSUInteger modifiers = [event modifierFlags];
    NSEvent *lastMouse = event;
    // Code of the program that runs during the drag can replace the cells.
    NSCell *selected = [[[self selectedCell] retain] autorelease];
    NSInteger anchor = -1, previous = -1;
    BOOL highlight = YES;

    if (!(modifiers & (NSCommandKeyMask | NSShiftKeyMask)))
        [self deselectAllCells];

    do {
        NSPoint point = [self convertPoint: [lastMouse locationInWindow]
                                  fromView: nil];
        NSInteger row, column;

        [[self superview] autoscroll: lastMouse];

        // Outside the cells, this can give rows and columns that do not exist. A drag there ends at the nearest ones.
        if ([self getRow: &row column: &column forPoint: point] && _numberOfRows > 0 && _numberOfColumns > 0 &&
            (anchor >= 0 || (row >= 0 && row < _numberOfRows && column >= 0 && column < _numberOfColumns))) {
            row = MAX(0, MIN(row, _numberOfRows - 1));
            column = MAX(0, MIN(column, _numberOfColumns - 1));
            NSInteger index = row * _numberOfColumns + column;

            if (anchor < 0) {
                anchor = index;
                if (modifiers & NSCommandKeyMask) {
                    highlight = ![[_cells objectAtIndex: index] isHighlighted];
                } else if (modifiers & NSShiftKeyMask) {
                    anchor = [self _anchorOfShiftClickAt: index];
                    [self deselectAllCells];
                }
                previous = anchor;
            }
            [self _dragFrom: previous to: index anchor: anchor byRect: [self isSelectionByRect] highlight: highlight onlyEnabled: YES];
            [self displayIfNeeded];
            [[self window] flushWindow];
            previous = index;
        }

        event = [[self window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                      NSLeftMouseDraggedMask |
                                                      NSPeriodicMask];
        if ([event type] != NSPeriodic)
            lastMouse = event;
    } while ([event type] != NSLeftMouseUp);

    if (!highlight) {
        if (![selected isHighlighted] || [_cells indexOfObjectIdenticalTo: selected] == NSNotFound) {
            selected = nil;
            for (NSCell *cell in _cells)
                if ([cell isHighlighted]) {
                    selected = cell;
                    break;
                }
        }
        [self _setSelectedIndexFromCell: selected];
    }
    return YES;
}

- (BOOL) _mouseDownTrack: (NSEvent *) event {
    BOOL result = NO;
    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
    NSInteger row, column;
    NSCell *cell;

    [self lockFocus];
    if ((cell = [self _enabledCellAtPoint: point row: &row
                                   column: &column]) != nil) {
        NSRect cellFrame = [self cellFrameAtRow: row column: column];

        if ([cell trackMouse: event
                          inRect: cellFrame
                          ofView: self
                    untilMouseUp: YES]) {
            // QUIRK: the other cells keep their state, and a second click turns the cell off. Evidence: black-box observation on
            // macOS 26.7.3 (tier 2). Test: tests/appkit-matrix-selection.m
            [cell setState: [cell nextState]];
            [self _setSelectedIndexFromCell: cell];
            [self setNeedsDisplay: YES];
        }
        result = YES;
    }
    [self unlockFocus];

    return result;
}

- (void) mouseDown: (NSEvent *) event {
    NS_EXTRA(NSMatrix, self)->_lastMouseDownFlags = [event modifierFlags];
    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
    NSInteger row, column;
    BOOL sendAction = NO;

    [[self retain] autorelease];
    // The text goes to the selected cell, so editing ends before the click selects another one.
    if (![self _finishEditing])
        return;

    // In list mode a click selects cells and does not start editing one, even if it is editable.
    if ([self mode] != NSListModeMatrix && [self getRow: &row column: &column forPoint: point]) {
        NSCell *cell = [self cellAtRow: row column: column];

        if ([cell isEditable]) {
            [[cell retain] autorelease];
            if ([self _canSelectTextOfCell: cell] && [self _takeFieldEditor] && [self _canSelectTextOfCell: cell])
                [self _editTextCell: cell row: row column: column event: event];
            return;
        }
    }

    id target = [self target];
    if ([target respondsToSelector: @selector(_trackBrowserDragWithEvent:inMatrix:)] &&
        [target _trackBrowserDragWithEvent: event inMatrix: self])
        return;

    [NSEvent startPeriodicEventsAfterDelay: 0.1 withPeriod: 0.2];

    switch ([self mode]) {
    case NSRadioModeMatrix:
        sendAction = [self _mouseDownRadio: event];
        break;
    case NSHighlightModeMatrix:
        sendAction = [self _mouseDownHighlight: event];
        break;
    case NSListModeMatrix:
        sendAction = [self _mouseDownList: event];
        break;
    case NSTrackModeMatrix:
        sendAction = [self _mouseDownTrack: event];
        break;
    }

    [NSEvent stopPeriodicEvents];

    if (sendAction) {
        if ([event clickCount] == 2)
            [self sendDoubleAction];
        else
            [self sendAction];
    }

    [[self window] flushWindow];
}

// n.b. now moves to next/previous view on last/first cell, should not wrap
// (according to spec)
- (void) insertTab: sender {
    BOOL selectNextKeyView = YES;

    if ([self tabKeyTraversesCells] && [self mode] != NSRadioModeMatrix) {
        NS_EXTRA(NSMatrix, self)->_keyCellIndex++;
        if (NS_EXTRA(NSMatrix, self)->_keyCellIndex >= [_cells count])
            NS_EXTRA(NSMatrix, self)->_keyCellIndex = [_cells count] - 1;
        else
            selectNextKeyView = NO;

        [self setNeedsDisplay: YES];
    }

    if (selectNextKeyView)
        [[self window] selectNextKeyView: sender];
}

- (void) insertBacktab: sender {
    BOOL selectPreviousKeyView = YES;

    if ([self tabKeyTraversesCells] && [self mode] != NSRadioModeMatrix) {
        NS_EXTRA(NSMatrix, self)->_keyCellIndex--;
        if (NS_EXTRA(NSMatrix, self)->_keyCellIndex < 0)
            NS_EXTRA(NSMatrix, self)->_keyCellIndex = 0;
        else
            selectPreviousKeyView = NO;

        [self setNeedsDisplay: YES];
    }

    if (selectPreviousKeyView)
        [[self window] selectPreviousKeyView: sender];
}

- (void) performClick: sender {
    if ([self mode] == NSHighlightModeMatrix) {
        NSCell *cell = [self keyCell];
        if (![cell isEnabled])
            return;
        int nextState = [cell nextState];

        [self selectCell: cell];
        [cell setState: nextState];
        [self drawCell: cell];
        [self sendAction];
        return;
    }
}

- (void) keyDown: (NSEvent *) event {
    id target = [self target];
    if ([target respondsToSelector: @selector(_typeSelectBrowserWithEvent:)] && [target _typeSelectBrowserWithEvent: event])
        return;

    [self interpretKeyEvents: [NSArray arrayWithObject: event]];
}

// bounds checking is done at selectCellAtRow:column:
// revised to pass keyboard events down to cells if possible
// hmm. if we're in radio mode, movement == selection
// otherwise, movement = keyboard focus
- (void) moveUp: sender {
    NSCell *nextCell = nil;
    NSInteger row = -1, column = -1;

    if ([self mode] == NSRadioModeMatrix) {
        row = [self selectedRow];
        column = [self selectedColumn];
    } else
        [self getRow: &row column: &column ofCell: [self keyCell]];

    nextCell = [self cellAtRow: row - 1 column: column];

    if (nextCell) {
        if ([self mode] == NSRadioModeMatrix)
            [self selectCell: nextCell];

        [self setKeyCell: nextCell];
    } else if ([[self keyCell] respondsToSelector: @selector(moveUp:)])
        [[self keyCell] moveUp: sender];

    [self setNeedsDisplay: YES];
}

- (void) moveDown: sender {
    NSCell *nextCell = nil;
    NSInteger row = -1, column = -1;

    if ([self mode] == NSRadioModeMatrix) {
        row = [self selectedRow];
        column = [self selectedColumn];
    } else
        [self getRow: &row column: &column ofCell: [self keyCell]];

    nextCell = [self cellAtRow: row + 1 column: column];

    if (nextCell) {
        if ([self mode] == NSRadioModeMatrix)
            [self selectCell: nextCell];

        [self setKeyCell: nextCell];
    } else if ([[self keyCell] respondsToSelector: @selector(moveDown:)])
        [[self keyCell] moveDown: sender];

    [self setNeedsDisplay: YES];
}

- (void) moveLeft: sender {
    NSCell *nextCell = nil;
    NSInteger row = -1, column = -1;

    if ([self mode] == NSRadioModeMatrix) {
        row = [self selectedRow];
        column = [self selectedColumn];
    } else
        [self getRow: &row column: &column ofCell: [self keyCell]];

    nextCell = [self cellAtRow: row column: column - 1];

    if (nextCell) {
        if ([self mode] == NSRadioModeMatrix)
            [self selectCell: nextCell];

        [self setKeyCell: nextCell];
    } else if ([[self keyCell] respondsToSelector: @selector(moveLeft:)])
        [[self keyCell] moveLeft: sender];

    [self setNeedsDisplay: YES];
}

- (void) moveRight: sender {
    NSCell *nextCell = nil;
    NSInteger row = -1, column = -1;

    if ([self mode] == NSRadioModeMatrix) {
        row = [self selectedRow];
        column = [self selectedColumn];
    } else
        [self getRow: &row column: &column ofCell: [self keyCell]];

    nextCell = [self cellAtRow: row column: column + 1];

    if (nextCell) {
        if ([self mode] == NSRadioModeMatrix)
            [self selectCell: nextCell];

        [self setKeyCell: nextCell];
    } else if ([[self keyCell] respondsToSelector: @selector(moveRight:)])
        [[self keyCell] moveRight: sender];

    [self setNeedsDisplay: YES];
}

- (BOOL) becomeFirstResponder {
    [self selectText: nil];

    return YES;
}

- (void) textDidEndEditing: (NSNotification *) note {
    int movement = [[[note userInfo] objectForKey: @"NSTextMovement"] intValue];

    [[self retain] autorelease];

    [super textDidEndEditing: note];

    if (movement == NSReturnTextMovement ||
        [[self selectedCell] sendsActionOnEndEditing])
        [self sendAction];

    // QUIRK: Tab goes to the next editable cell, whether or not Tab traverses the cells. After the last one it goes to the next view,
    // or without one to the first cell. Backtab does the reverse. Evidence: black-box observation on macOS 26.7.3 (tier 2).
    // Test: tests/appkit-matrix-editing.m
    if (movement == NSTabTextMovement || movement == NSBacktabTextMovement) {
        BOOL forward = movement == NSTabTextMovement;
        NSInteger step = forward ? 1 : -1;
        NSCell *cell = [self _editableCellFrom: NS_EXTRA(NSMatrix, self)->_selectedIndex step: step];

        if (cell == nil) {
            NSView *next = forward ? [self nextValidKeyView] : [self previousValidKeyView];

            if (next != nil && next != self) {
                [[self window] makeFirstResponder: next];
                return;
            }
            cell = [self _editableCellFrom: forward ? -1 : (NSInteger) [_cells count] step: step];
        }
        // The handler of the end of editing or of the action may be editing another cell by now.
        [[cell retain] autorelease];
        if (cell != nil && [self _finishEditing] && [self _canSelectTextOfCell: cell])
            [self _selectTextCell: cell];
    }
}

@end

@implementation NSMatrix (Bindings)

- (NSInteger) _selectedIndex {
    return NS_EXTRA(NSMatrix, self)->_selectedIndex;
}

- (void) _setSelectedIndex: (NSInteger) index {
    if (NS_EXTRA(NSMatrix, self)->_selectedIndex != index) {
        if (index < [_cells count]) {
            NSCell *cell = [_cells objectAtIndex: index];
            [self selectCell: cell];
        }
    }
}

- (NSInteger) _selectedTag {
    return [[self selectedCell] tag];
}
- (void) _setSelectedTag: (NSInteger) selectedTag {
    [self selectCellWithTag: selectedTag];
}

// QUIRK: private selector, not in the public NSMatrix or NSBrowser headers. On macOS the view that shows a browser column answers -browser
// with the NSBrowser it belongs to (observed: NSBrowserTableView, the column view of an item based browser, on macOS 26.7.3 and Mac OS X
// 10.14.4; the matrix of a matrix based browser does not answer it there). Here the column of a browser is an NSMatrix, so the matrix
// answers it: the nearest NSBrowser up the superview chain, or nil for a matrix that is not in a browser. Applications that drive the
// columns of a browser send it to every column view. Evidence tier 2 (black-box runtime lookup of the selector on both Macs).
// Test: appkit-matrix-browser
- (NSBrowser *) browser {
    NSView *view;

    for (view = [self superview]; view != nil; view = [view superview])
        if ([view isKindOfClass: [NSBrowser class]])
            return (NSBrowser *) view;
    return nil;
}

@end
