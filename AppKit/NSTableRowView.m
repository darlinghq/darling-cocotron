/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

#import <AppKit/NSTableRowView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphics.h>
#import "NSTableViewStyleData.h"

// QUIRK: in the dark appearance the selected row of a source list that has no focus is the grey 81, while that of any other
// table is unemphasizedSelectedContentBackgroundColor (70). Evidence: window images of cell-based and view-based tables and
// outline views on macOS 10.14.4, in a program built with the 10.14 SDK (tier 2, black-box).
// Test: appkit-table-selection-colour.m (test_quirk_dark_source_list)
NSColor *_NSTableSelectionColor(NSTableViewSelectionHighlightStyle style, BOOL emphasized) {
    if (emphasized)
        return [NSColor alternateSelectedControlColor];
    if (style == NSTableViewSelectionHighlightStyleSourceList)
        return [NSColor colorWithCatalogName: @"System" colorName: @"_sourceListUnemphasizedSelectionColor"];
    return [NSColor secondarySelectedControlColor];
}

@implementation NSTableRowView

NS_EXTRA_SYNTHESIZE_ASSIGN(NSTableRowView, draggingDestinationFeedbackStyle, _draggingDestinationFeedbackStyle, NSTableViewDraggingDestinationFeedbackStyle, draggingDestinationFeedbackStyle, setDraggingDestinationFeedbackStyle:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSTableRowView, indentationForDropOperation, _indentationForDropOperation, CGFloat, indentationForDropOperation, setIndentationForDropOperation:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSTableRowView, groupRowStyle, _groupRowStyle, BOOL, isGroupRowStyle, setGroupRowStyle:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSTableRowView, floating, _floating, BOOL, isFloating, setFloating:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSTableRowView, targetForDropOperation, _targetForDropOperation, BOOL, isTargetForDropOperation, setTargetForDropOperation:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSTableRowView, previousRowSelected, _previousRowSelected, BOOL, isPreviousRowSelected, setPreviousRowSelected:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSTableRowView, nextRowSelected, _nextRowSelected, BOOL, isNextRowSelected, setNextRowSelected:)

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame])) {
        NS_EXTRA(NSTableRowView, self)->_selectionHighlightStyle = NSTableViewSelectionHighlightStyleRegular;
        NS_EXTRA(NSTableRowView, self)->_emphasized = YES;
    }
    return self;
}

- (void) dealloc {
    [NS_EXTRA(NSTableRowView, self)->_backgroundColor release];
    NS_EXTRA_FREE(NSTableRowView, self);
    [super dealloc];
}

// A row view is flipped and its cell views are not (as on macOS), so a cell
// view draws and places its content with the origin at the bottom left.
- (BOOL) isFlipped {
    return YES;
}

- (BOOL) isSelected {
    return NS_EXTRA(NSTableRowView, self)->_selected;
}

// The cell views in the row take the interior background style of the row: a dark one while the row is
// selected and emphasized, a normal one otherwise.
- (void) _syncInteriorBackgroundStyle {
    NSBackgroundStyle style = [self interiorBackgroundStyle];

    for (NSView *subview in [self subviews]) {
        if ([subview respondsToSelector: @selector(setBackgroundStyle:)])
            [(id) subview setBackgroundStyle: style];
    }
}

- (void) didAddSubview: (NSView *) subview {
    [super didAddSubview: subview];
    if ([subview respondsToSelector: @selector(setBackgroundStyle:)])
        [(id) subview setBackgroundStyle: [self interiorBackgroundStyle]];
}

- (void) _invalidateRowDisplay {
    [self setNeedsDisplay: YES];
    if ([[self superview] isKindOfClass: [NSTableView class]])
        [[self superview] setNeedsDisplayInRect: [self frame]];
}

// Written out to invalidate on a change, and atomic as the property is declared.
- (NSColor *) backgroundColor {
    NSColor *color;
    @synchronized(self) {
        color = [NS_EXTRA(NSTableRowView, self)->_backgroundColor retain];
    }
    return [color autorelease];
}

- (void) setBackgroundColor: (NSColor *) value {
    NSColor *owned = [value copy];
    NSColor *old;
    BOOL changed;

    @synchronized(self) {
        old = NS_EXTRA(NSTableRowView, self)->_backgroundColor;
        changed = !(old == owned || [old isEqual: owned]);
        NS_EXTRA(NSTableRowView, self)->_backgroundColor = owned;
    }
    [old release];
    if (changed)
        [self _invalidateRowDisplay];
}

- (NSTableViewSelectionHighlightStyle) selectionHighlightStyle {
    return NS_EXTRA(NSTableRowView, self)->_selectionHighlightStyle;
}

- (void) setSelectionHighlightStyle: (NSTableViewSelectionHighlightStyle) value {
    if (NS_EXTRA(NSTableRowView, self)->_selectionHighlightStyle != value) {
        NS_EXTRA(NSTableRowView, self)->_selectionHighlightStyle = value;
        [self _syncInteriorBackgroundStyle];
        [self _invalidateRowDisplay];
    }
}

- (BOOL) isEmphasized {
    return NS_EXTRA(NSTableRowView, self)->_emphasized;
}

- (void) setEmphasized: (BOOL) value {
    if (NS_EXTRA(NSTableRowView, self)->_emphasized != value) {
        NS_EXTRA(NSTableRowView, self)->_emphasized = value;
        [self _syncInteriorBackgroundStyle];
        [self _invalidateRowDisplay];
    }
}

- (void) setSelected: (BOOL) selected {
    if (NS_EXTRA(NSTableRowView, self)->_selected != selected) {
        NS_EXTRA(NSTableRowView, self)->_selected = selected;
        [self _syncInteriorBackgroundStyle];
        [self _invalidateRowDisplay];
    }
}

// The cell views draw on a dark background in a selected, emphasized row.
- (NSBackgroundStyle) interiorBackgroundStyle {
    if ([self isSelected] && [self isEmphasized] &&
        [self selectionHighlightStyle] != NSTableViewSelectionHighlightStyleNone)
        return NSBackgroundStyleEmphasized;
    return NSBackgroundStyleNormal;
}

- (NSInteger) numberOfColumns {
    NSView *table = [self superview];
    return [table isKindOfClass: [NSTableView class]] ? [(NSTableView *) table numberOfColumns] : 0;
}

// The cell view of a column: the subview the table placed at that column.
- (NSView *) viewAtColumn: (NSInteger) column {
    NSView *table = [self superview];
    if (![table isKindOfClass: [NSTableView class]])
        return nil;
    NSInteger row = [(NSTableView *) table rowForView: self];
    if (row < 0 || column < 0 || column >= [(NSTableView *) table numberOfColumns])
        return nil;
    NSView *view = [(NSTableView *) table viewAtColumn: column row: row makeIfNecessary: NO];
    return [view superview] == self ? view : nil;
}

- (void) drawBackgroundInRect: (NSRect) dirtyRect {
    NSColor *color = [self backgroundColor];
    if (color != nil) {
        [color setFill];
        NSRectFillUsingOperation(dirtyRect, NSCompositingOperationSourceOver);
    }
}

// The table draws default selection behind row views (and outline disclosure
// cells) from each row view's selection/emphasis/highlight-style state; a
// subclass overriding this method draws its own selection and can invoke super
// to paint the standard selection fill first.
- (void) drawSelectionInRect: (NSRect) dirtyRect {
    if ([self methodForSelector: _cmd] ==
        [NSTableRowView instanceMethodForSelector: _cmd])
        return;
    [_NSTableSelectionColor([self selectionHighlightStyle], [self isEmphasized]) setFill];
    NSRectFill(dirtyRect);
}

- (void) drawSeparatorInRect: (NSRect) dirtyRect {
}

- (void) drawDraggingDestinationFeedbackInRect: (NSRect) dirtyRect {
}

- (void) drawRect: (NSRect) dirtyRect {
    [self drawBackgroundInRect: dirtyRect];
    if ([self isSelected] && [self selectionHighlightStyle] != NSTableViewSelectionHighlightStyleNone)
        [self drawSelectionInRect: dirtyRect];
    if ([self isTargetForDropOperation])
        [self drawDraggingDestinationFeedbackInRect: dirtyRect];
}

@end
