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

#import <AppKit/NSGridView.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSException.h>

// The documentation names the constant but not its value. Any value that cannot be a width or a
// height works, since applications read the constant by its symbol.
const CGFloat NSGridViewSizeForContent = -1;

@interface NSGridView ()
- (void) _arrangementChanged;
@end

@interface NSGridCell ()
- (void) _setRow: (NSGridRow *) row column: (NSGridColumn *) column;
- (NSInteger) _columnSpan;
- (NSInteger) _rowSpan;
- (void) _setColumnSpan: (NSInteger) columnSpan rowSpan: (NSInteger) rowSpan;
- (void) _dropContent;
@end

static NSView *EmptyContentView(void) {
    static NSView *view;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        view = [[NSView alloc] initWithFrame: NSZeroRect];
    });
    return view;
}

// A cell that was merged with others sits in every position it covers, and records its top-leading
// row and column and its spans; a cell no longer in a grid view has neither row nor column.
@implementation NSGridCell

@synthesize row = _row, column = _column, contentView = _contentView, xPlacement = _xPlacement,
            yPlacement = _yPlacement, rowAlignment = _rowAlignment,
            customPlacementConstraints = _customPlacementConstraints;

+ (NSView *) emptyContentView {
    return EmptyContentView();
}

- (instancetype) init {
    if ((self = [super init]) != nil) {
        _columnSpan = _rowSpan = 1;
        _customPlacementConstraints = [[NSArray alloc] init];
    }
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    (void) coder;
    return [self init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    (void) coder;
}

- (void) dealloc {
    [_contentView release];
    [_customPlacementConstraints release];
    [super dealloc];
}

- (void) _setRow: (NSGridRow *) row column: (NSGridColumn *) column {
    _row = row;
    _column = column;
}

- (NSInteger) _columnSpan {
    return _columnSpan;
}

- (NSInteger) _rowSpan {
    return _rowSpan;
}

- (void) _setColumnSpan: (NSInteger) columnSpan rowSpan: (NSInteger) rowSpan {
    _columnSpan = columnSpan;
    _rowSpan = rowSpan;
}

- (void) _dropContent {
    NSView *old = _contentView;

    _contentView = nil;
    if (old != EmptyContentView() && [old superview] == [_row gridView])
        [old removeFromSuperview];
    [old release];
}

// The empty content view stands for "no content": it is never made a subview.
- (void) setContentView: (NSView *) view {
    NSGridView *grid = [_row gridView];

    if (view == _contentView)
        return;
    [self _dropContent];
    _contentView = [view retain];
    if (view != nil && view != EmptyContentView() && grid != nil && [view superview] != grid)
        [grid addSubview: view];
    [grid _arrangementChanged];
}

- (void) setXPlacement: (NSGridCellPlacement) placement {
    _xPlacement = placement;
    [[_row gridView] _arrangementChanged];
}

- (void) setYPlacement: (NSGridCellPlacement) placement {
    _yPlacement = placement;
    [[_row gridView] _arrangementChanged];
}

- (void) setRowAlignment: (NSGridRowAlignment) alignment {
    _rowAlignment = alignment;
    [[_row gridView] _arrangementChanged];
}

// Stored and returned; the grid view places content views by frames and does not install them.
- (void) setCustomPlacementConstraints: (NSArray *) constraints {
    if (constraints == _customPlacementConstraints)
        return;
    [_customPlacementConstraints release];
    _customPlacementConstraints = [(constraints ? constraints : @[]) copy];
}

@end

@implementation NSGridView

- (instancetype) initWithCoder: (NSCoder *) coder {
    return [super initWithCoder: coder];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
}

- (NSMethodSignature *) methodSignatureForSelector: (SEL) aSelector {
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void) forwardInvocation: (NSInvocation *) anInvocation {
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

@implementation NSGridColumn

- (instancetype) initWithCoder: (NSCoder *) coder {
    (void) coder;
    return [super init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    (void) coder;
}

- (NSMethodSignature *) methodSignatureForSelector: (SEL) aSelector {
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void) forwardInvocation: (NSInvocation *) anInvocation {
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

@implementation NSGridRow

- (instancetype) initWithCoder: (NSCoder *) coder {
    (void) coder;
    return [super init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    (void) coder;
}

- (NSMethodSignature *) methodSignatureForSelector: (SEL) aSelector {
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void) forwardInvocation: (NSInvocation *) anInvocation {
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

