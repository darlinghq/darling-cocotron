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

#import <AppKit/NSCollectionViewLayout.h>
#import <AppKit/NSCollectionViewLayoutAttributes.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphics.h>
#import "NSCollectionViewGridGeometry.h"
#include <string.h>

@interface NSCollectionViewGridLayoutState : NSObject {
    @public
    NSSize minimum;
    NSSize maximum;
    NSUInteger maxRows;
    NSUInteger maxColumns;
    CGFloat interitem;
    CGFloat line;
    NSEdgeInsets margins;
    NSArray *colors;
    NSCollectionGrid grid;
    NSSize prepared;
}
@end

@implementation NSCollectionViewGridLayoutState
- (void) dealloc {
    [colors release];
    [super dealloc];
}
@end

@implementation NSCollectionViewGridLayout

// Everything is 0 and there are no colors until the program sets them, as observed on macOS 10.14.4 and 26.7.3.
- (instancetype) init {
    if ((self = [super init])) {
        _gridState = [NSCollectionViewGridLayoutState new];
    }
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) && [coder allowsKeyedCoding]) {
        // The names and types of the keys were observed by archiving a layout on macOS 10.14.4 and 26.7.3.
        _gridState->minimum = [coder decodeSizeForKey: @"NSMinimumItemSize"];
        _gridState->maximum = [coder decodeSizeForKey: @"NSMaximumItemSize"];
        _gridState->maxRows = MAX(0, [coder decodeIntegerForKey: @"NSMaximumNumberOfRows"]);
        _gridState->maxColumns = MAX(0, [coder decodeIntegerForKey: @"NSMaximumNumberOfColumns"]);
        _gridState->interitem = [coder decodeDoubleForKey: @"NSMinimumInteritemSpacing"];
        _gridState->line = [coder decodeDoubleForKey: @"NSMinimumLineSpacing"];
        id margins = [coder decodeObjectForKey: @"NSMargins"];
        if ([margins isKindOfClass: [NSValue class]] && strcmp([margins objCType], @encode(NSEdgeInsets)) == 0)
            [margins getValue: &_gridState->margins];
        [self setBackgroundColors: [coder decodeObjectForKey: @"NSBackgroundColors"]];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        NSEdgeInsets margins = _gridState->margins;
        if (!NSEqualSizes(_gridState->minimum, NSZeroSize))
            [coder encodeSize: _gridState->minimum forKey: @"NSMinimumItemSize"];
        if (!NSEqualSizes(_gridState->maximum, NSZeroSize))
            [coder encodeSize: _gridState->maximum forKey: @"NSMaximumItemSize"];
        if (_gridState->maxRows != 0)
            [coder encodeInteger: _gridState->maxRows forKey: @"NSMaximumNumberOfRows"];
        if (_gridState->maxColumns != 0)
            [coder encodeInteger: _gridState->maxColumns forKey: @"NSMaximumNumberOfColumns"];
        if (_gridState->interitem != 0)
            [coder encodeDouble: _gridState->interitem forKey: @"NSMinimumInteritemSpacing"];
        if (_gridState->line != 0)
            [coder encodeDouble: _gridState->line forKey: @"NSMinimumLineSpacing"];
        if (margins.top != 0 || margins.left != 0 || margins.bottom != 0 || margins.right != 0)
            [coder encodeObject: [NSValue valueWithBytes: &margins objCType: @encode(NSEdgeInsets)] forKey: @"NSMargins"];
        if (_gridState->colors != nil)
            [coder encodeObject: _gridState->colors forKey: @"NSBackgroundColors"];
    }
}

- (void) dealloc {
    [_gridState release];
    [super dealloc];
}

#define GRID_PROPERTY(type, getter, setter, field) \
    - (type) getter { return _gridState->field; } \
    - (void) setter: (type) value { \
        _gridState->field = value; \
        [self invalidateLayout]; \
    }

GRID_PROPERTY(NSSize, minimumItemSize, setMinimumItemSize, minimum)
GRID_PROPERTY(NSSize, maximumItemSize, setMaximumItemSize, maximum)
GRID_PROPERTY(NSUInteger, maximumNumberOfRows, setMaximumNumberOfRows, maxRows)
GRID_PROPERTY(NSUInteger, maximumNumberOfColumns, setMaximumNumberOfColumns, maxColumns)
GRID_PROPERTY(CGFloat, minimumInteritemSpacing, setMinimumInteritemSpacing, interitem)
GRID_PROPERTY(CGFloat, minimumLineSpacing, setMinimumLineSpacing, line)
GRID_PROPERTY(NSEdgeInsets, margins, setMargins, margins)

#undef GRID_PROPERTY

- (NSArray *) backgroundColors {
    return _gridState->colors;
}

- (void) setBackgroundColors: (NSArray *) colors {
    NSArray *copy = [colors copy];
    [_gridState->colors release];
    _gridState->colors = copy;
    [[self collectionView] setNeedsDisplay: YES];
}

// The layout shows one section: https://developer.apple.com/documentation/appkit/nscollectionviewgridlayout
- (void) prepareLayout {
    NSCollectionView *view = [self collectionView];
    NSView *parent = [view superview];
    NSSize size = [parent isKindOfClass: [NSClipView class]] ? [parent bounds].size : [view bounds].size;
    NSEdgeInsets margins = _gridState->margins;
    NSCollectionGridRules rules = {
        MAX(0, _gridState->minimum.width), _gridState->maximum.width, MAX(0, _gridState->minimum.height), _gridState->maximum.height,
        MAX(0, _gridState->interitem), MAX(0, _gridState->line), margins.left, margins.top, margins.right, margins.bottom
    };
    NSInteger items = [view numberOfSections] > 0 ? [view numberOfItemsInSection: 0] : 0;

    [super prepareLayout];
    _gridState->grid = NSCollectionMakeGrid(MAX(0, items), _gridState->maxColumns, _gridState->maxRows, size.width, size.height, rules,
        [view userInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft);
    _gridState->prepared = size;
}

- (NSSize) collectionViewContentSize {
    return NSMakeSize(_gridState->grid.width, _gridState->grid.height);
}

- (BOOL) shouldInvalidateLayoutForBoundsChange: (NSRect) newBounds {
    return !NSEqualSizes(newBounds.size, _gridState->prepared);
}

- (NSCollectionViewLayoutAttributes *) layoutAttributesForItemAtIndexPath: (NSIndexPath *) path {
    if ([path length] != 2 || [path section] != 0 || [path item] < 0 || (NSUInteger) [path item] >= _gridState->grid.items)
        return nil;
    NSCollectionGridRect frame = NSCollectionGridItemRect(_gridState->grid, [path item]);
    NSCollectionViewLayoutAttributes *result = [[[self class] layoutAttributesClass] layoutAttributesForItemWithIndexPath: path];
    [result setFrame: NSMakeRect(frame.x, frame.y, frame.width, frame.height)];
    return result;
}

// The rows from first to before end may touch the vertical range.
- (void) _getRowsFrom: (size_t *) first to: (size_t *) end inRect: (NSRect) rect {
    NSCollectionGrid grid = _gridState->grid;
    *first = 0;
    *end = grid.rows;
    if (grid.rowStep > 0) {
        // Rounding moves an item by less than a point.
        *first = (size_t) fmin(grid.rows, fmax(0, floor((NSMinY(rect) - 1 - grid.top) / grid.rowStep)));
        *end = (size_t) fmin(grid.rows, fmax(0, ceil((NSMaxY(rect) + 1 - grid.top) / grid.rowStep)));
    }
}

- (NSArray *) layoutAttributesForElementsInRect: (NSRect) rect {
    NSMutableArray *result = [NSMutableArray array];
    NSCollectionGrid grid = _gridState->grid;
    size_t first, end;

    [self _getRowsFrom: &first to: &end inRect: rect];
    for (size_t item = first * grid.columns; item < grid.items && item < end * grid.columns; item++) {
        NSCollectionGridRect frame = NSCollectionGridItemRect(grid, item);
        if (NSIntersectsRect(rect, NSMakeRect(frame.x, frame.y, frame.width, frame.height)))
            [result addObject: [self layoutAttributesForItemAtIndexPath: [NSIndexPath indexPathForItem: item inSection: 0]]];
    }
    return result;
}

- (void) _drawGridBackgroundInRect: (NSRect) rect {
    NSArray *colors = _gridState->colors;
    NSUInteger colorCount = [colors count];
    if (colorCount == 0)
        return;
    [[colors firstObject] setFill];
    NSRectFillUsingOperation(rect, NSCompositeSourceOver);
    if (colorCount == 1)
        return;
    // GUESS: the rows take turns with the colors, as in a table.
    NSCollectionGrid grid = _gridState->grid;
    size_t first, end;
    [self _getRowsFrom: &first to: &end inRect: rect];
    for (size_t row = first; row < end && grid.rowStep > 0; row++) {
        if (row % colorCount == 0)
            continue;
        [[colors objectAtIndex: row % colorCount] setFill];
        NSRectFillUsingOperation(NSIntersectionRect(rect, NSMakeRect(0, grid.top + row * grid.rowStep, grid.width, grid.rowStep)),
                                 NSCompositeSourceOver);
    }
}

@end
