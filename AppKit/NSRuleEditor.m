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

// Defaults: compound nesting mode, 25pt row height, editable, canRemoveAllRows YES.
- (NSRuleEditorNestingMode) nestingMode {
    NSUInteger stored = NS_EXTRA(NSRuleEditor, self)->_nestingModePlusOne;
    return stored == 0 ? NSRuleEditorNestingModeCompound : (NSRuleEditorNestingMode) (stored - 1);
}

- (void) setNestingMode: (NSRuleEditorNestingMode) mode {
    NS_EXTRA(NSRuleEditor, self)->_nestingModePlusOne = mode + 1;
}

- (CGFloat) rowHeight {
    CGFloat height = NS_EXTRA(NSRuleEditor, self)->_rowHeight;
    return height > 0 ? height : 25;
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

- (void) _layoutRowViewsAdjustingHeight: (BOOL) adjustHeight {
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
            [NSException raise: NSRangeException format: @"parent row %ld out of bounds; %lu rows", (long) parentRow, (unsigned long) [rows count]];
        parent = [rows objectAtIndex: parentRow];
    }
    [self _addRowOfType: rowType template: [self _defaultTemplateForRowType: rowType] parent: parent atIndex: rowIndex];
    [self _postRowsDidChange];
}

- (void) addRow: (id) sender {
    [self insertRowAtIndex: [self numberOfRows] withType: NSRuleEditorRowTypeSimple asSubrowOfRow: -1 animate: NO];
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
    [rowIndexes enumerateIndexesUsingBlock: ^(NSUInteger i, BOOL *stop) {
        if (i < [rows count]) {
            _NSRuleEditorModelRow *r = [rows objectAtIndex: i];
            if ([doomed indexOfObjectIdenticalTo: r] == NSNotFound)
                [doomed addObject: r];
        }
    }];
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
    if (![self canRemoveAllRows] && [doomed count] >= [rows count])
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
    [rows removeObjectsInArray: doomed];
    [NS_EXTRA(NSRuleEditor, self)->_selectedRowIndexes release];
    NS_EXTRA(NSRuleEditor, self)->_selectedRowIndexes = nil;
    [self _postRowsDidChange];
}

- (void) removeRowAtIndex: (NSInteger) rowIndex {
    if (rowIndex < 0 || rowIndex >= [self numberOfRows])
        [NSException raise: NSRangeException format: @"row %ld out of bounds; %ld rows", (long) rowIndex, (long) [self numberOfRows]];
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
