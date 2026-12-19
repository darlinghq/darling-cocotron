/* Copyright (c) 2007 Johannes Fortmann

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
#import "NSMultipleValueBinder.h"
#import <AppKit/NSCell.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSTableColumn.h>
#import <AppKit/NSTableView.h>
#import <AppKit/NSOutlineView.h>
#import <AppKit/NSTreeNode.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSKeyValueCoding.h>
#import <Foundation/NSKeyValueObserving.h>
#import <Foundation/NSString.h>

static void *NSMultipleValueBinderChangeContext;
static void *NSMultipleValueBinderWholeArrayChangeContext;

@interface _NSMultipleValueWrapperArray : NSArray {
    id object;
}
- (id) initWithObject: (id) obj;
@end

@implementation _NSMultipleValueBinder

// An outline view bound to a tree controller has NSTreeNode rows, not arranged array elements.
- (id) _objectForRow: (NSInteger) row {
    if ([_source respondsToSelector: @selector(tableView)]) {
        id table = [_source tableView];
        if ([table isKindOfClass: [NSOutlineView class]]) {
            id item = [table itemAtRow: row];
            if ([item isKindOfClass: [NSTreeNode class]])
                return [item representedObject];
        }
    }
    return [_rowValues objectAtIndex: row];
}

- (NSArray *) rowValues {
    return _rowValues;
}

- (void) setRowValues: (NSArray *) value {
    if (_rowValues != value) {
        [_rowValues release];
        _rowValues = [value retain];
    }
}

// An exception from the bound key path or from the setter is not caught here: it leaves
// -[NSTableView preparedCellAtColumn:row:] and reaches its caller. The documentation of that method does not
// mention errors.
// QUIRK: macOS 26.7.3 (black-box, tier 2) raises them out of preparedCellAtColumn:row: on every call and leaves the
// column unchanged: NSGenericException from a getter that throws (fontBold binding), and
// NSInternalInconsistencyException "Cannot create BOOL from object null of class NSNull" for NSNull in a BOOL
// binding. Observed with column bindings to a key-value-coding source, and with an NSArrayController source (calling
// preparedCellAtColumn:row: directly).
// Test: tests/appkit-table-column-binding-exceptions.m
- (void) applyToObject: (id) object inRow: (NSInteger) row keyPath: (id) path {
    [object setValue: [self transformedObject: [[self _objectForRow: row] valueForKeyPath: _valueKeyPath]]
              forKey: path];
}

- (void) applyToObject: (id) object inRow: (NSInteger) row {
    [self applyToObject: object
                  inRow: row
                keyPath: [object _replacementKeyPathForBinding: _binding]];
}

- (void) applyToCell: (id) cell inRow: (NSInteger) row {
    [self applyToObject: cell
                  inRow: row
                keyPath: [cell _replacementKeyPathForBinding: _binding]];
}

- (void) applyFromObject: (id) object
                   inRow: (NSInteger) row
                 keyPath: (id) keypath
{
    // A value transformer that cannot reverse makes the binding read-only: the column stays editable but no row
    // reports editable, no editor starts, nothing is raised and the model is unchanged. Observed on macOS 26.7.3
    // and 10.14.4 (black-box test); pinned by tests/appkit-table-column-value-transformers.m.
    if (![self allowsReverseTransformation])
        return;
    [[self _objectForRow: row] setValue: [self reverseTransformedObject: [object valueForKeyPath: keypath]]
                                   forKeyPath: _valueKeyPath];
}

- (void) applyFromObject: (id) object inRow: (NSInteger) row {
    [self applyFromObject: object
                    inRow: row
                  keyPath: [object _replacementKeyPathForBinding: _binding]];
}

- (void) applyFromCell: (id) cell inRow: (NSInteger) row {
    [self applyFromObject: cell
                    inRow: row
                  keyPath: [cell _replacementKeyPathForBinding: _binding]];
}

- (NSUInteger) count {
    return [_rowValues count];
}

- (id) objectAtIndex: (NSUInteger) row {
    return [self transformedObject: [[self _objectForRow: row] valueForKeyPath: _valueKeyPath]];
}

- (void) cacheArrayKeyPath {
    /*
     Normally, the array path is the key path minus the last component.
     In case the last component is actually a parameter to an operator,
     we have to take the last two components.
     */
    id components = [_keyPath componentsSeparatedByString: @"."];
    if ([components count] == 1) {
        _valueKeyPath = @"self";
        _arrayKeyPath = [components lastObject];
    } else {
        id secondToLast = [components objectAtIndex: [components count] - 2];

        if ([secondToLast hasPrefix: @"@"]) {
            _valueKeyPath = _keyPath;
            _arrayKeyPath = @"self";
        } else {
            _valueKeyPath = [components lastObject];
            _arrayKeyPath =
                    [_keyPath substringToIndex: [_keyPath length] -
                                                [_valueKeyPath length] - 1];
        }
    }
    [_valueKeyPath retain];
    [_arrayKeyPath retain];
}

- (BOOL) allowsEditingForRow: (NSInteger) row {
    if (![self allowsReverseTransformation]) // observed, see applyFromObject:inRow:keyPath:
        return NO;
    if ([[self _objectForRow: row] classForCoder] == [NSDictionary class])
        return NO;
    return YES;
}

- (void) dealloc {
    [_arrayKeyPath release];
    [_valueKeyPath release];
    [self setRowValues: nil];
    [_observedRowValues release];
    [super dealloc];
}

- (void) startObservingChanges {
    if (!_isObserving) {
        _isObserving = YES;
        @try {
            [_destination
                    addObserver: self
                     forKeyPath: _arrayKeyPath
                        options: 0
                        context: &NSMultipleValueBinderWholeArrayChangeContext];
            if (![_valueKeyPath hasPrefix: @"@"]) {
                // The array that was observed is kept: the array of the destination (the arranged objects of an
                // array controller) can change its contents in place, and the observers are to be removed from
                // the objects they were added to, not from those it holds when the change is reported.
                [_observedRowValues release];
                _observedRowValues = [[NSArray alloc] initWithArray: _rowValues];
                [_observedRowValues addObserver: self
                        toObjectsAtIndexes:
                                [NSIndexSet
                                        indexSetWithIndexesInRange:
                                                NSMakeRange(0,
                                                            [_observedRowValues count])]
                                forKeyPath: _valueKeyPath
                                   options: 0
                                   context: &
                                            NSMultipleValueBinderChangeContext];
            }
        } @catch (id ex) {
            NSLog(@"%@", ex);
        }
    }
}

- (void) stopObservingChanges {
    if (_isObserving) {
        _isObserving = NO;
        @try {
            [_destination removeObserver: self forKeyPath: _arrayKeyPath];
            NSArray *observed = [_observedRowValues autorelease];
            _observedRowValues = nil;
            if (observed != nil)
                [observed removeObserver: self
                        fromObjectsAtIndexes:
                                [NSIndexSet
                                        indexSetWithIndexesInRange:
                                                NSMakeRange(0,
                                                            [observed count])]
                                  forKeyPath: _valueKeyPath];
        } @catch (id ex) {
            NSLog(@"%@", ex);
        }
    }
}

- (void) syncUp {
    [self updateRowValues];
}

- (void) observeValueForKeyPath: (NSString *) kp
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    if (context == &NSMultipleValueBinderWholeArrayChangeContext) {
        [self stopObservingChanges];
        // NSLog(@"bind event from %@.%@ to %@.%@ alias %@ (%@)", [_destination
        // className], _keyPath, [_source className], _binding, _bindingPath,
        // self);

        [self updateRowValues];

        if ([_source respondsToSelector: @selector(_boundValuesChanged)])
            [_source _boundValuesChanged];

        [self startObservingChanges];
    } else if (context == &NSMultipleValueBinderChangeContext) {
        if ([_source respondsToSelector: @selector(reloadData)])
            [_source reloadData];
        if ([_source respondsToSelector: @selector(tableView)])
            [[_source tableView] reloadData];

        if ([_destination
                    respondsToSelector: @selector(_selectionMayHaveChanged)])
            [_destination performSelector: @selector(_selectionMayHaveChanged)];
    }
}

- (id) defaultBindingOptionsForBinding: (id) thisBinding {
    return [[_source dataCell] _defaultBindingOptionsForBinding: thisBinding];
}

- (void) bind {
    [self cacheArrayKeyPath];

    [self syncUp];
    [self startObservingChanges];

    if ([self createsSortDescriptor] && [_binding isEqual: @"value"]) {
        [_source setSortDescriptorPrototype: [[[NSSortDescriptor alloc]
                                                     initWithKey: _valueKeyPath
                                                       ascending: YES]
                                                     autorelease]];
    }
    if ([_source respondsToSelector: @selector
                 (_establishBindingsWithDestinationIfUnbound:)]) {
        [_source performSelector: @selector
                 (_establishBindingsWithDestinationIfUnbound:)
                      withObject: _destination
                      afterDelay: 0.0];
    }
}

- (void) unbind {
    [self stopObservingChanges];
}

- (NSString *) description {
    return [NSString
            stringWithFormat: @"%@ %@", [super description], [self rowValues]];
}

- (void) updateRowValues {
    id value = [_destination valueForKeyPath: _arrayKeyPath];
    if (![value respondsToSelector: @selector(objectAtIndex:)])
        value = [[[_NSMultipleValueWrapperArray alloc] initWithObject: value]
                autorelease];
    [self setRowValues: value];
}
@end

#pragma mark -
#pragma mark Helper classes

static void *NSTableViewContentBinderChangeContext;

@class NSTableView;

@implementation _NSTableViewContentBinder

- (void) startObservingChanges {
    if (!_isObserving) {
        _isObserving = YES;
        // FIXME: assertions are buggy, dont until they are fixed
        //	NSParameterAssert([_source isKindOfClass:[NSTableView class]]);
        [_destination addObserver: self
                       forKeyPath: _keyPath
                          options: NSKeyValueObservingOptionNew
                          context: &NSTableViewContentBinderChangeContext];
    }
}

- (void) stopObservingChanges {
    if (_isObserving) {
        _isObserving = NO;
        @try {
            [_destination removeObserver: self forKeyPath: _keyPath];
        } @catch (id ex) {
            NSLog(@"%@", ex);
        }
    }
}

- (void) syncUp {
    [_source performSelector: @selector(reloadData)
                  withObject: nil
                  afterDelay: 0.0];
    [_source reloadData];
}

- (void) observeValueForKeyPath: (NSString *) kp
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    [self stopObservingChanges];

    if (context == &NSTableViewContentBinderChangeContext) {
        [_source _boundValuesChanged];
    }

    [self startObservingChanges];
}

- (void) bind {
    [self syncUp];
    [self startObservingChanges];
}

- (void) unbind {
    [self stopObservingChanges];
}

- (NSUInteger) numberOfRows {
    // NSLog(@"_desination=%@, keypath=%@",_destination,_keyPath);
    return [[_destination valueForKeyPath: _keyPath] count];
}
@end

@implementation _NSMultipleValueWrapperArray

- initWithObject: (id) obj {
    if ((self = [super init])) {
        object = [obj retain];
    }
    return self;
}

- (void) dealloc {
    [object release];
    [super dealloc];
}

- (NSUInteger) count {
    return 1;
}

- objectAtIndex: (NSUInteger) idx {
    return object;
}

@end
