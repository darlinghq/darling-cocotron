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

#import <objc/runtime.h>
#import <AppKit/NSForm.h>
#import <AppKit/NSFormCell.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSWindow.h>

@interface NSFormCell (Titles)
- (CGFloat) _automaticTitleWidth;
- (CGFloat) _ownTitleWidth;
- (CGFloat) _measuredTitleWidth;
@end

static char preferredTextWidthKey;

@implementation NSForm

// QUIRK: the mode and the spacing. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-form-entries.m
// The cells of a new form have no height there; here they keep that of a matrix.
- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    [self setCellClass: [NSFormCell class]];
    [self setMode: NSTrackModeMatrix];
    [self setIntercellSpacing: NSMakeSize(1, 3)];
    return self;
}

// The title widths in a nib fit the font of the machine that made it. Where a title needs more here, all titles of that width get it,
// so that the fields still line up. (macOS keeps the archived widths; it has the font.)
- (void) _makeRoomForArchivedTitles {
    NSMutableDictionary *needed = [NSMutableDictionary dictionary];

    for (NSFormCell *cell in [self cells]) {
        if (![cell isKindOfClass: [NSFormCell class]] || [cell _ownTitleWidth] <= 0)
            continue;
        NSNumber *key = [NSNumber numberWithDouble: [cell _ownTitleWidth]];
        CGFloat width = MAX([cell _ownTitleWidth], [cell _measuredTitleWidth]);
        [needed setObject: [NSNumber numberWithDouble: MAX(width, [[needed objectForKey: key] doubleValue])] forKey: key];
    }
    for (NSFormCell *cell in [self cells]) {
        if (![cell isKindOfClass: [NSFormCell class]] || [cell _ownTitleWidth] <= 0)
            continue;
        NSNumber *width = [needed objectForKey: [NSNumber numberWithDouble: [cell _ownTitleWidth]]];
        if (width != nil) // else the cell is in the form twice, and has its room already
            [cell setTitleWidth: [width doubleValue]];
    }
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];
    [self _makeRoomForArchivedTitles];
    if ([coder allowsKeyedCoding])
        objc_setAssociatedObject(self, &preferredTextWidthKey, [NSNumber numberWithDouble: [coder decodeDoubleForKey: @"NSPreferredTextFieldWidth"]],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC); // the cells have their own
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding])
        if ([self preferredTextFieldWidth] != 0)
            [coder encodeDouble: [self preferredTextFieldWidth] forKey: @"NSPreferredTextFieldWidth"];
}

- (CGFloat) preferredTextFieldWidth {
    return [objc_getAssociatedObject(self, &preferredTextWidthKey) doubleValue];
}

- (void) setPreferredTextFieldWidth: (CGFloat) width {
    objc_setAssociatedObject(self, &preferredTextWidthKey, [NSNumber numberWithDouble: width], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (id cell in [self cells])
        if ([cell isKindOfClass: [NSFormCell class]])
            [cell setPreferredTextFieldWidth: width];
    [self invalidateIntrinsicContentSize];
}

- (NSSize) intrinsicContentSize {
    NSSize size = [super intrinsicContentSize];
    if ([self preferredTextFieldWidth] > 0) {
        for (NSCell *cell in [self cells])
            size.width = MAX(size.width, [cell cellSize].width);
    }
    return size;
}

// Of the titles without a width of their own
- (CGFloat) _widestTitle {
    CGFloat width = 0;

    for (NSFormCell *cell in [self cells])
        if ([cell isKindOfClass: [NSFormCell class]])
            width = MAX(width, [cell _automaticTitleWidth]);
    return width;
}

// QUIRK: adding or removing an entry lines up all fields again: no title keeps a width of its own, from a nib or from the program.
// Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-form-entries.m
- (void) _lineUpTitles {
    for (NSFormCell *cell in [self cells])
        if ([cell isKindOfClass: [NSFormCell class]])
            [cell setTitleWidth: -1];
}

// QUIRK: the entries are as wide as the form. Evidence and test as above.
- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    _cellSize.width = size.width;
}

- (void) resizeWithOldSuperviewSize: (NSSize) oldSize {
    [super resizeWithOldSuperviewSize: oldSize];

    _cellSize.width = [self bounds].size.width;
}

- cellAtIndex: (NSInteger) index {
    return [self cellAtRow: index column: 0]; // nil if there is none, as on macOS
}

- (NSInteger) indexOfCellWithTag: (NSInteger) tag {
    NSArray *cells = [self cells];
    NSInteger i, count = [cells count];

    for (i = 0; i < count; i++)
        if ([[cells objectAtIndex: i] tag] == tag)
            return i;

    return -1;
}

- (NSInteger) indexOfSelectedItem {
    return [self selectedRow];
}

- (void) setBordered: (BOOL) value {
    NSArray *cells = [self cells];
    NSInteger i, count = [cells count];

    for (i = 0; i < count; i++)
        [[cells objectAtIndex: i] setBordered: value];

    [self setNeedsDisplay: YES];
}

- (void) setBezeled: (BOOL) value {
    NSArray *cells = [self cells];
    NSInteger i, count = [cells count];

    for (i = 0; i < count; i++)
        [[cells objectAtIndex: i] setBezeled: value];

    [self setNeedsDisplay: YES];
}

- (void) setEntryWidth: (CGFloat) value {
    NSSize size = [self cellSize];

    size.width = value;
    [self setCellSize: size];
}

- (void) setInterlineSpacing: (CGFloat) value {
    [self setIntercellSpacing: NSMakeSize(0, value)];
}

- (void) setTitleAlignment: (NSTextAlignment) value {
    NSArray *cells = [self cells];
    NSInteger i, count = [cells count];

    for (i = 0; i < count; i++)
        [[cells objectAtIndex: i] setTitleAlignment: value];

    [self setNeedsDisplay: YES];
}

- (void) setTitleFont: (NSFont *) value {
    NSArray *cells = [self cells];
    NSInteger i, count = [cells count];

    for (i = 0; i < count; i++)
        [[cells objectAtIndex: i] setTitleFont: value];

    [self setNeedsDisplay: YES];
}

- (void) setTitleBaseWritingDirection: (NSWritingDirection) value {
    NSArray *cells = [self cells];
    NSInteger i, count = [cells count];

    for (i = 0; i < count; i++)
        [[cells objectAtIndex: i] setTitleBaseWritingDirection: value];

    [self setNeedsDisplay: YES];
}

- (void) setTextAlignment: (NSTextAlignment) value {
    NSArray *cells = [self cells];
    NSInteger i, count = [cells count];

    for (i = 0; i < count; i++)
        [[cells objectAtIndex: i] setAlignment: value];

    [self setNeedsDisplay: YES];
}

- (void) setTextFont: (NSFont *) value {
    NSArray *cells = [self cells];
    NSInteger i, count = [cells count];

    for (i = 0; i < count; i++)
        [[cells objectAtIndex: i] setFont: value];

    [self setNeedsDisplay: YES];
}

- (void) setTextBaseWritingDirection: (NSWritingDirection) value {
    NSArray *cells = [self cells];
    NSInteger i, count = [cells count];

    for (i = 0; i < count; i++)
        [[cells objectAtIndex: i] setBaseWritingDirection: value];

    [self setNeedsDisplay: YES];
}

- (NSFormCell *) addEntry: (NSString *) title {
    [self addRow];
    [[[self cells] lastObject] setTitle: title];
    [self _lineUpTitles];

    return (NSFormCell *)[[self cells] lastObject];
}

- (NSFormCell *) insertEntry: (NSString *) title atIndex: (NSInteger) index {
    [self insertRow: index];
    [[self cellAtRow: index column: 0] setTitle: title];
    [self _lineUpTitles];

    NSFormCell *cell = [self cellAtRow: index column: 0];
    if ([self preferredTextFieldWidth] != 0)
        [cell setPreferredTextFieldWidth: [self preferredTextFieldWidth]];
    return cell;
}

- (void) removeEntryAtIndex: (NSInteger) index {
    [self removeRow: index];
    [self _lineUpTitles];
}

- (void) selectTextAtIndex: (NSInteger) index {
    [self selectTextAtRow: index column: 0];
}

- (void) drawCellAtIndex: (NSInteger) index {
    [self drawCellAtRow: index column: 0];
}

@end
