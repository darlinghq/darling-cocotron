#import <AppKit/NSRuleEditor.h>
#import <AppKit/NSPredicateEditorRowTemplate.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSStringDrawing.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSIndexSet.h>
#import <Foundation/NSNotification.h>
#include <math.h>

NSString *const NSRuleEditorRowsDidChangeNotification = @"NSRuleEditorRowsDidChangeNotification";
NSRuleEditorPredicatePartKey const NSRuleEditorPredicateLeftExpression = @"NSRuleEditorPredicateLeftExpression";
NSRuleEditorPredicatePartKey const NSRuleEditorPredicateRightExpression = @"NSRuleEditorPredicateRightExpression";
NSRuleEditorPredicatePartKey const NSRuleEditorPredicateComparisonModifier = @"NSRuleEditorPredicateComparisonModifier";
NSRuleEditorPredicatePartKey const NSRuleEditorPredicateOptions = @"NSRuleEditorPredicateOptions";
NSRuleEditorPredicatePartKey const NSRuleEditorPredicateOperatorType = @"NSRuleEditorPredicateOperatorType";
NSRuleEditorPredicatePartKey const NSRuleEditorPredicateCustomSelector = @"NSRuleEditorPredicateCustomSelector";
NSRuleEditorPredicatePartKey const NSRuleEditorPredicateCompoundType = @"NSRuleEditorPredicateCompoundType";

@interface _NSRuleEditorModelRow : NSObject {
  @public
    NSRuleEditorRowType type;
    _NSRuleEditorModelRow *parent;  // not retained: the parent keeps the order, and owns the rows through the editor
    NSPredicateEditorRowTemplate *rowTemplate;
    NSMutableArray *displayViews;
    NSButton *removeButton;
    NSButton *addButton;
}
- (void) removeViewsFromSuperview;
@end

@implementation _NSRuleEditorModelRow
- (void) removeViewsFromSuperview {
    for (NSView *v in displayViews)
        [v removeFromSuperview];
    [removeButton removeFromSuperview];
    [addButton removeFromSuperview];
}

- (void) dealloc {
    [self removeViewsFromSuperview];
    [displayViews release];
    [removeButton release];
    [addButton release];
    [rowTemplate release];
    [super dealloc];
}
@end

@interface NSRuleEditor ()
- (void) _layoutRowViewsAdjustingHeight: (BOOL) adjustHeight;
- (NSPredicateEditorRowTemplate *) _templateOfRow: (NSInteger) rowIndex;
- (BOOL) _canRemoveRowAtIndex: (NSInteger) rowIndex;
- (void) _postRowsDidChange;
- (BOOL) _row: (_NSRuleEditorModelRow *) row isUnder: (_NSRuleEditorModelRow *) ancestor;
@end

@implementation NSRuleEditor

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame])) {
        [self setAutoresizesSubviews: NO];
    }
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder])) {
        [self setAutoresizesSubviews: NO];
        if ([coder allowsKeyedCoding]) {
            if ([coder containsValueForKey: @"NSRuleEditorNestingMode"])
                [self setNestingMode: (NSRuleEditorNestingMode) [coder decodeIntegerForKey: @"NSRuleEditorNestingMode"]];
            if ([coder containsValueForKey: @"NSRuleEditorSliceHeight"])
                [self setRowHeight: (CGFloat) [coder decodeDoubleForKey: @"NSRuleEditorSliceHeight"]];
            if ([coder containsValueForKey: @"NSRuleEditorEditable"])
                [self setEditable: [coder decodeBoolForKey: @"NSRuleEditorEditable"]];
            if ([coder containsValueForKey: @"NSRuleEditorDisallowEmpty"])
                [self setCanRemoveAllRows: ![coder decodeBoolForKey: @"NSRuleEditorDisallowEmpty"]];
            if ([coder containsValueForKey: @"NSRuleEditorDelegate"])
                [self setDelegate: [coder decodeObjectForKey: @"NSRuleEditorDelegate"]];
        }
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeInteger: (NSInteger) [self nestingMode] forKey: @"NSRuleEditorNestingMode"];
        [coder encodeDouble: (double) [self rowHeight] forKey: @"NSRuleEditorSliceHeight"];
        [coder encodeBool: [self isEditable] forKey: @"NSRuleEditorEditable"];
        [coder encodeBool: ![self canRemoveAllRows] forKey: @"NSRuleEditorDisallowEmpty"];
    }
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSRuleEditor, self)) {
        [NS_EXTRA(NSRuleEditor, self)->_rows release];
        [NS_EXTRA(NSRuleEditor, self)->_selectedRowIndexes release];
    }
    NS_EXTRA_FREE(NSRuleEditor, self);
    [super dealloc];
}

- (NSMutableArray *) _rows {
    if (NS_EXTRA(NSRuleEditor, self)->_rows == nil)
        NS_EXTRA(NSRuleEditor, self)->_rows = [NSMutableArray new];
    return NS_EXTRA(NSRuleEditor, self)->_rows;
}

- (id) delegate {
    return NS_EXTRA(NSRuleEditor, self)->_ruleEditorDelegate;
}

- (void) setDelegate: (id) delegate {
    NS_EXTRA(NSRuleEditor, self)->_ruleEditorDelegate = delegate;
}

// Defaults (macOS 10.14 and 26): compound nesting mode, 32pt row height, editable, canRemoveAllRows YES.
- (NSRuleEditorNestingMode) nestingMode {
    NSUInteger stored = NS_EXTRA(NSRuleEditor, self)->_nestingModePlusOne;
    return stored == 0 ? NSRuleEditorNestingModeCompound : (NSRuleEditorNestingMode) (stored - 1);
}

- (void) setNestingMode: (NSRuleEditorNestingMode) mode {
    NS_EXTRA(NSRuleEditor, self)->_nestingModePlusOne = mode + 1;
}

- (CGFloat) rowHeight {
    CGFloat height = NS_EXTRA(NSRuleEditor, self)->_rowHeight;
    return height > 0 ? height : 32;
}

- (void) setRowHeight: (CGFloat) height {
    NS_EXTRA(NSRuleEditor, self)->_rowHeight = height;
    [self invalidateIntrinsicContentSize];
    [self _layoutRowViewsAdjustingHeight: YES];
}

- (BOOL) isEditable {
    return !NS_EXTRA(NSRuleEditor, self)->_notEditable;
}

- (void) setEditable: (BOOL) editable {
    NS_EXTRA(NSRuleEditor, self)->_notEditable = !editable;
    [self _layoutRowViewsAdjustingHeight: NO];
}

- (BOOL) canRemoveAllRows {
    return !NS_EXTRA(NSRuleEditor, self)->_cannotRemoveAllRows;
}

- (void) setCanRemoveAllRows: (BOOL) flag {
    NS_EXTRA(NSRuleEditor, self)->_cannotRemoveAllRows = !flag;
    [self _layoutRowViewsAdjustingHeight: NO];
}

- (NSInteger) numberOfRows {
    return (NSInteger) [[self _rows] count];
}

- (BOOL) isFlipped {
    return YES;
}

- (NSSize) intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, [[self _rows] count] * [self rowHeight]);
}

- (NSArray *) _buildDisplayViewsForRowAtIndex: (NSInteger) rowIndex {
    NSPredicateEditorRowTemplate *tmpl = [self _templateOfRow: rowIndex];
    return tmpl != nil ? [tmpl templateViews] : nil;
}

- (void) _layoutRowViewsAdjustingHeight: (BOOL) adjustHeight {
    NSMutableArray *rows = [self _rows];
    CGFloat rowHeight = [self rowHeight];
    CGFloat width = NSWidth([self bounds]);
    BOOL editable = [self isEditable];
    NSUInteger count = [rows count];

    for (NSUInteger i = 0; i < count; i++) {
        _NSRuleEditorModelRow *row = [rows objectAtIndex: i];
        NSUInteger depth = 0;
        for (_NSRuleEditorModelRow *p = row->parent; p != nil; p = p->parent)
            depth++;

        if (row->displayViews == nil) {
            NSArray *tViews = [self _buildDisplayViewsForRowAtIndex: (NSInteger) i];
            if ([tViews count] > 0)
                row->displayViews = [tViews mutableCopy];
        }

        CGFloat y = i * rowHeight;
        CGFloat x = 8.0 + depth * 18.0;
        CGFloat rightMargin = editable ? 60.0 : 8.0;
        CGFloat rightLimit = width > rightMargin + x + 20.0 ? width - rightMargin : x + 120.0;
        NSUInteger vCount = [row->displayViews count];

        for (NSUInteger j = 0; j < vCount; j++) {
            id item = [row->displayViews objectAtIndex: j];
            if (![item isKindOfClass: [NSView class]])
                continue;
            NSView *v = (NSView *) item;
            if ([v superview] != self)
                [self addSubview: v];
            if ([v isKindOfClass: [NSControl class]]) {
                NSControl *ctrl = (NSControl *) v;
                if ([ctrl target] == nil && [ctrl action] == NULL) {
                    [ctrl setTarget: self];
                    [ctrl setAction: @selector(_ruleEditorRowControlChanged:)];
                }
                if ([v isKindOfClass: [NSPopUpButton class]]) {
                    NSPopUpButton *popUp = (NSPopUpButton *) v;
                    NSString *selectedTitle = [popUp titleOfSelectedItem];
                    if ([selectedTitle length] > 0) {
                        NSFont *font = [popUp font] ?: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]];
                        NSDictionary *attrs = [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName];
                        CGFloat titleW = ceil([selectedTitle sizeWithAttributes: attrs].width) + 34.0;
                        CGFloat clampedW = MAX(48.0, MIN(titleW, 210.0));
                        NSSize cur = [popUp frame].size;
                        [popUp setFrameSize: NSMakeSize(clampedW, cur.height > 1.0 ? cur.height : MAX(16.0, rowHeight - 4.0))];
                    } else if (NSWidth([v frame]) <= 1.0 || NSHeight([v frame]) <= 1.0) {
                        [ctrl sizeToFit];
                    }
                } else if (NSWidth([v frame]) <= 1.0 || NSHeight([v frame]) <= 1.0) {
                    [ctrl sizeToFit];
                }
            }

            NSSize sz = [v frame].size;
            if (sz.height <= 1.0 || sz.height > rowHeight - 2.0)
                sz.height = MAX(16.0, rowHeight - 4.0);
            if (sz.width <= 1.0)
                sz.width = 90.0;

            if (j + 1 == vCount && [v isKindOfClass: [NSTextField class]] && [(NSTextField *) v isEditable]) {
                CGFloat avail = rightLimit - x;
                if (avail > 40.0)
                    sz.width = avail;
            } else if (x + sz.width > rightLimit && rightLimit - x > 24.0) {
                sz.width = rightLimit - x;
            }

            CGFloat vy = y + floor((rowHeight - sz.height) / 2.0);
            [v setFrame: NSMakeRect(x, vy, sz.width, sz.height)];
            x += sz.width + 6.0;
        }

        if (editable) {
            CGFloat btnH = MIN(18.0, rowHeight - 4.0);
            CGFloat btnW = 22.0;
            CGFloat by = y + floor((rowHeight - btnH) / 2.0);

            if (row->removeButton == nil) {
                row->removeButton = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, btnW, btnH)];
                [row->removeButton setTitle: @"-"];
                [row->removeButton setBezelStyle: NSRoundRectBezelStyle];
                [row->removeButton setFont: [NSFont systemFontOfSize: 11.0]];
                [row->removeButton setTarget: self];
                [row->removeButton setAction: @selector(_ruleEditorRemoveButtonClicked:)];
            }
            if ([row->removeButton superview] != self)
                [self addSubview: row->removeButton];
            [row->removeButton setHidden: NO];
            [row->removeButton setEnabled: [self _canRemoveRowAtIndex: (NSInteger) i]];
            [row->removeButton setFrame: NSMakeRect(MAX(x, width - 54.0), by, btnW, btnH)];

            if (row->addButton == nil) {
                row->addButton = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, btnW, btnH)];
                [row->addButton setTitle: @"+"];
                [row->addButton setBezelStyle: NSRoundRectBezelStyle];
                [row->addButton setFont: [NSFont systemFontOfSize: 11.0]];
                [row->addButton setTarget: self];
                [row->addButton setAction: @selector(_ruleEditorAddButtonClicked:)];
            }
            if ([row->addButton superview] != self)
                [self addSubview: row->addButton];
            [row->addButton setHidden: NO];
            [row->addButton setFrame: NSMakeRect(MAX(x + 26.0, width - 28.0), by, btnW, btnH)];
        } else {
            [row->removeButton setHidden: YES];
            [row->addButton setHidden: YES];
        }
    }

    if (adjustHeight) {
        [self invalidateIntrinsicContentSize];
        CGFloat neededHeight = count * rowHeight;
        if (fabs(NSHeight([self frame]) - neededHeight) > 0.5) {
            [super setFrameSize: NSMakeSize(NSWidth([self frame]), neededHeight)];
        }
    }
    [self setNeedsDisplay: YES];
}

- (void) setFrameSize: (NSSize) newSize {
    [super setFrameSize: newSize];
    [self _layoutRowViewsAdjustingHeight: NO];
}

- (void) layout {
    [super layout];
    [self _layoutRowViewsAdjustingHeight: NO];
}

- (void) drawRect: (NSRect) dirtyRect {
    NSRect bounds = [self bounds];
    CGFloat rowHeight = [self rowHeight];
    NSUInteger count = [[self _rows] count];

    [[NSColor colorWithCalibratedWhite: 0.94 alpha: 1.0] setFill];
    NSRectFill(dirtyRect);

    for (NSUInteger i = 0; i < count; i++) {
        NSRect rowRect = NSMakeRect(0, i * rowHeight, NSWidth(bounds), rowHeight);
        if (!NSIntersectsRect(rowRect, dirtyRect))
            continue;
        if (i % 2 == 1) {
            [[NSColor colorWithCalibratedWhite: 0.91 alpha: 1.0] setFill];
            NSRectFill(rowRect);
        }
        [[NSColor colorWithCalibratedWhite: 0.82 alpha: 1.0] setFill];
        NSRectFill(NSMakeRect(0, NSMaxY(rowRect) - 1.0, NSWidth(bounds), 1.0));
    }
}

- (void) _ruleEditorRemoveButtonClicked: (id) sender {
    NSMutableArray *rows = [self _rows];
    for (NSUInteger i = 0; i < [rows count]; i++) {
        _NSRuleEditorModelRow *row = [rows objectAtIndex: i];
        if (row->removeButton == sender) {
            // the minus button takes the row's subrows with it
            if ([self _canRemoveRowAtIndex: (NSInteger) i])
                [self removeRowsAtIndexes: [NSIndexSet indexSetWithIndex: i] includeSubrows: YES];
            return;
        }
    }
}

- (void) _ruleEditorAddButtonClicked: (id) sender {
    NSMutableArray *rows = [self _rows];
    for (NSUInteger i = 0; i < [rows count]; i++) {
        _NSRuleEditorModelRow *row = [rows objectAtIndex: i];
        if (row->addButton == sender) {
            NSInteger parentIdx = (row->type == NSRuleEditorRowTypeCompound)
                                          ? (NSInteger) i
                                          : [self parentRowForRow: (NSInteger) i];
            [self insertRowAtIndex: (NSInteger) i + 1
                          withType: NSRuleEditorRowTypeSimple
                     asSubrowOfRow: parentIdx
                           animate: NO];
            return;
        }
    }
}

- (void) _rowAtIndex: (NSInteger) rowIndex controlDidChange: (id) sender {
    if ([self action] != NULL)
        [self sendAction: [self action] to: [self target]];
    [self _postRowsDidChange];
}

- (void) _ruleEditorRowControlChanged: (id) sender {
    NSMutableArray *rows = [self _rows];
    for (NSUInteger i = 0; i < [rows count]; i++) {
        _NSRuleEditorModelRow *row = [rows objectAtIndex: i];
        if ([row->displayViews indexOfObjectIdenticalTo: sender] != NSNotFound) {
            [self _rowAtIndex: (NSInteger) i controlDidChange: sender];
            return;
        }
    }
    if ([self action] != NULL)
        [self sendAction: [self action] to: [self target]];
    [self _postRowsDidChange];
}

- (void) _postRowsDidChange {
    [self _layoutRowViewsAdjustingHeight: YES];
    [[NSNotificationCenter defaultCenter] postNotificationName: NSRuleEditorRowsDidChangeNotification object: self];
}

// The template a new row of this type is made from: for a predicate editor the first matching one of its templates; a plain rule editor has none.
- (NSPredicateEditorRowTemplate *) _defaultTemplateForRowType: (NSRuleEditorRowType) type {
    return nil;
}

- (NSInteger) _indexOfRow: (_NSRuleEditorModelRow *) row {
    return row == nil ? -1 : (NSInteger) [[self _rows] indexOfObjectIdenticalTo: row];
}

- (_NSRuleEditorModelRow *) _addRowOfType: (NSRuleEditorRowType) type
                                 template: (NSPredicateEditorRowTemplate *) rowTemplate
                                   parent: (_NSRuleEditorModelRow *) parent
                                  atIndex: (NSInteger) index {
    _NSRuleEditorModelRow *row = [[_NSRuleEditorModelRow alloc] init];
    row->type = type;
    row->parent = parent;
    row->rowTemplate = [rowTemplate retain];
    NSMutableArray *rows = [self _rows];
    if (index < 0 || index > (NSInteger) [rows count])
        index = [rows count];
    [rows insertObject: row atIndex: index];
    return [row autorelease];
}

- (void) insertRowAtIndex: (NSInteger) rowIndex
                 withType: (NSRuleEditorRowType) rowType
            asSubrowOfRow: (NSInteger) parentRow
                  animate: (BOOL) shouldAnimate {
    NSMutableArray *rows = [self _rows];
    _NSRuleEditorModelRow *parent = nil;
    if (parentRow >= 0) {
        if (parentRow >= (NSInteger) [rows count])
            [NSException raise: NSRangeException format: @"There is no parent row %ld, the editor has %lu rows", (long) parentRow, (unsigned long) [rows count]];
        parent = [rows objectAtIndex: parentRow];
    }
    // A subrow stays within the rows of its parent; a top-level row goes between the subtrees of the other top-level rows, so the
    // index moves to the end of the subtree it falls into (macOS 10.14 and 26).
    NSInteger count = (NSInteger) [rows count];
    if (parent != nil) {
        NSInteger first = [self _indexOfRow: parent] + 1;
        NSInteger end = first;
        while (end < count && [self _row: [rows objectAtIndex: end] isUnder: parent])
            end++;
        rowIndex = MAX(first, MIN(rowIndex, end));
    } else {
        rowIndex = MAX(0, MIN(rowIndex, count));
        while (rowIndex < count && ((_NSRuleEditorModelRow *) [rows objectAtIndex: rowIndex])->parent != nil)
            rowIndex++;
    }
    [self _addRowOfType: rowType template: [self _defaultTemplateForRowType: rowType] parent: parent atIndex: rowIndex];
    [self _postRowsDidChange];
}

// In the compound and simple nesting modes a new row goes at the end of the first top-level compound row, which is made first when there is
// none; the single mode holds one row only. (macOS 10.14 and 26.)
- (void) addRow: (id) sender {
    NSRuleEditorNestingMode mode = [self nestingMode];
    NSMutableArray *rows = [self _rows];

    if (mode == NSRuleEditorNestingModeSingle && [rows count] > 0)
        return;
    NSInteger parentRow = -1;
    NSInteger index = (NSInteger) [rows count];
    if (mode == NSRuleEditorNestingModeCompound || mode == NSRuleEditorNestingModeSimple) {
        for (NSUInteger i = 0; i < [rows count]; i++) {
            _NSRuleEditorModelRow *row = [rows objectAtIndex: i];
            if (row->parent == nil && row->type == NSRuleEditorRowTypeCompound) {
                parentRow = (NSInteger) i;
                break;
            }
        }
        if (parentRow < 0) {
            parentRow = (NSInteger) [rows count];
            [self _addRowOfType: NSRuleEditorRowTypeCompound
                       template: [self _defaultTemplateForRowType: NSRuleEditorRowTypeCompound]
                         parent: nil
                        atIndex: parentRow];
            index = parentRow + 1;
        } else {
            _NSRuleEditorModelRow *parent = [rows objectAtIndex: parentRow];
            index = parentRow + 1;
            while (index < (NSInteger) [rows count] && [self _row: [rows objectAtIndex: index] isUnder: parent])
                index++;
        }
    }
    [self insertRowAtIndex: index withType: NSRuleEditorRowTypeSimple asSubrowOfRow: parentRow animate: NO];
}

- (BOOL) _row: (_NSRuleEditorModelRow *) row isUnder: (_NSRuleEditorModelRow *) ancestor {
    for (_NSRuleEditorModelRow *p = row->parent; p != nil; p = p->parent)
        if (p == ancestor)
            return YES;
    return NO;
}

- (BOOL) _canRemoveRowAtIndex: (NSInteger) rowIndex {
    if ([self canRemoveAllRows])
        return YES;
    NSMutableArray *rows = [self _rows];
    if (rowIndex < 0 || rowIndex >= (NSInteger) [rows count])
        return NO;
    _NSRuleEditorModelRow *target = [rows objectAtIndex: rowIndex];
    NSUInteger removed = 0;
    for (_NSRuleEditorModelRow *other in rows) {
        if (other == target || [self _row: other isUnder: target])
            removed++;
    }
    return removed < [rows count];
}

- (void) removeRowsAtIndexes: (NSIndexSet *) rowIndexes includeSubrows: (BOOL) includeSubrows {
    NSMutableArray *rows = [self _rows];
    NSMutableArray *doomed = [NSMutableArray array];
    for (NSUInteger i = [rowIndexes firstIndex]; i != NSNotFound; i = [rowIndexes indexGreaterThanIndex: i]) {
        if (i < [rows count]) {
            _NSRuleEditorModelRow *r = [rows objectAtIndex: i];
            if ([doomed indexOfObjectIdenticalTo: r] == NSNotFound)
                [doomed addObject: r];
        }
    }
    if (includeSubrows) {
        for (_NSRuleEditorModelRow *row in [[doomed copy] autorelease]) {
            for (_NSRuleEditorModelRow *other in rows) {
                if ([self _row: other isUnder: row] &&
                    [doomed indexOfObjectIdenticalTo: other] == NSNotFound)
                    [doomed addObject: other];
            }
        }
    }
    if ([doomed count] == 0)
        return;
    if (!includeSubrows) {
        for (_NSRuleEditorModelRow *row in doomed) {
            for (_NSRuleEditorModelRow *other in rows) {
                if ([self _row: other isUnder: row])
                    other->parent = row->parent;
            }
        }
    }
    for (_NSRuleEditorModelRow *row in doomed)
        [row removeViewsFromSuperview];
    NSMutableIndexSet *removedIndexes = [NSMutableIndexSet indexSet];
    for (_NSRuleEditorModelRow *row in doomed)
        [removedIndexes addIndex: [rows indexOfObjectIdenticalTo: row]];
    [rows removeObjectsInArray: doomed];

    // the selected rows that stay move up with the rows below the removed ones
    NSMutableIndexSet *selection = [NSMutableIndexSet indexSet];
    NSIndexSet *selectedRows = [self selectedRowIndexes];
    for (NSUInteger i = [selectedRows firstIndex]; i != NSNotFound; i = [selectedRows indexGreaterThanIndex: i]) {
        if (![removedIndexes containsIndex: i])
            [selection addIndex: i - [removedIndexes countOfIndexesInRange: NSMakeRange(0, i)]];
    }
    [NS_EXTRA(NSRuleEditor, self)->_selectedRowIndexes release];
    NS_EXTRA(NSRuleEditor, self)->_selectedRowIndexes = [selection count] > 0 ? [selection copy] : nil;
    [self _postRowsDidChange];
}

- (void) removeRowAtIndex: (NSInteger) rowIndex {
    if (rowIndex < 0 || rowIndex >= [self numberOfRows])
        [NSException raise: NSRangeException format: @"There is no row %ld to remove, the editor has %ld rows", (long) rowIndex, (long) [self numberOfRows]];
    [self removeRowsAtIndexes: [NSIndexSet indexSetWithIndex: rowIndex] includeSubrows: YES];
}

- (NSRuleEditorRowType) rowTypeForRow: (NSInteger) rowIndex {
    return ((_NSRuleEditorModelRow *) [[self _rows] objectAtIndex: rowIndex])->type;
}

- (NSInteger) parentRowForRow: (NSInteger) rowIndex {
    return [self _indexOfRow: ((_NSRuleEditorModelRow *) [[self _rows] objectAtIndex: rowIndex])->parent];
}

- (NSIndexSet *) subrowIndexesForRow: (NSInteger) rowIndex {
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];
    NSMutableArray *rows = [self _rows];
    _NSRuleEditorModelRow *parent = rowIndex < 0 ? nil : [rows objectAtIndex: rowIndex];
    for (NSUInteger i = 0; i < [rows count]; i++)
        if (((_NSRuleEditorModelRow *) [rows objectAtIndex: i])->parent == parent)
            [result addIndex: i];
    return result;
}

- (NSIndexSet *) selectedRowIndexes {
    NSIndexSet *selection = NS_EXTRA(NSRuleEditor, self)->_selectedRowIndexes;
    return selection ? selection : [NSIndexSet indexSet];
}

- (void) selectRowIndexes: (NSIndexSet *) indexes byExtendingSelection: (BOOL) extend {
    NSMutableIndexSet *merged = [NSMutableIndexSet indexSet];
    if (extend)
        [merged addIndexes: [self selectedRowIndexes]];
    [merged addIndexes: indexes];
    NSIndexSet *kept = [merged copy];
    [NS_EXTRA(NSRuleEditor, self)->_selectedRowIndexes release];
    NS_EXTRA(NSRuleEditor, self)->_selectedRowIndexes = kept;
}

- (void) reloadCriteria {
}

- (void) reloadPredicate {
    [self _postRowsDidChange];
}

- (NSPredicate *) predicate {
    return nil;
}

// What a subclass that builds rows from something other than the user's clicks (a predicate editor) needs of the model.
- (NSPredicateEditorRowTemplate *) _templateOfRow: (NSInteger) rowIndex {
    return ((_NSRuleEditorModelRow *) [[self _rows] objectAtIndex: rowIndex])->rowTemplate;
}

- (void) _setTemplate: (NSPredicateEditorRowTemplate *) rowTemplate forRowAtIndex: (NSInteger) rowIndex {
    _NSRuleEditorModelRow *row = [[self _rows] objectAtIndex: rowIndex];
    for (NSView *v in row->displayViews)
        [v removeFromSuperview];
    [row->displayViews autorelease];
    row->displayViews = nil;
    [row->rowTemplate autorelease];
    row->rowTemplate = [rowTemplate retain];
}

- (NSInteger) _appendRowOfType: (NSRuleEditorRowType) type template: (NSPredicateEditorRowTemplate *) rowTemplate parentRow: (NSInteger) parentRow {
    NSMutableArray *rows = [self _rows];
    _NSRuleEditorModelRow *parent = parentRow >= 0 ? [rows objectAtIndex: parentRow] : nil;
    [self _addRowOfType: type template: rowTemplate parent: parent atIndex: [rows count]];
    return (NSInteger) [rows count] - 1;
}

- (void) _removeAllRowsWithoutNotification {
    for (_NSRuleEditorModelRow *row in [self _rows])
        [row removeViewsFromSuperview];
    [[self _rows] removeAllObjects];
    [NS_EXTRA(NSRuleEditor, self)->_selectedRowIndexes release];
    NS_EXTRA(NSRuleEditor, self)->_selectedRowIndexes = nil;
}

@end
