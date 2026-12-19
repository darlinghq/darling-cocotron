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
#import "NSControllerSelectionProxy.h"
#import <AppKit/NSRaise.h>
#import <AppKit/NSTreeController.h>
#import <AppKit/NSTreeNode.h>
#import <Foundation/NSIndexPath.h>
#import <Foundation/NSKeyValueObserving.h>
#import <Foundation/NSOrderedSet.h>
#import <Foundation/NSSet.h>
#import <objc/runtime.h>
#import <Foundation/NSValue.h>
#import <Foundation/NSSortDescriptor.h>

@interface NSObjectController (private)
- (void) _selectionWillChange;
- (void) _selectionDidChange;
- (void) _contentWasSet;
@end

@interface NSTreeController (private)
- (NSArray *) _childNodesOfNode: (NSTreeNode *) node;
- (BOOL) _isLeafNode: (NSTreeNode *) node;
- (NSIndexPath *) _indexPathOfObject: (id) object below: (NSTreeNode *) node;
- (void) _childrenDidChangeOfNode: (NSTreeNode *) node;
- (void) _collectSelectionPaths: (NSMutableArray *) paths objects: (NSMutableArray *) objects;
- (void) _restoreSelectionPaths: (NSArray *) paths objects: (NSArray *) objects;
@end

// Builds its children from the controller's key paths the first time they are asked for.
@interface _NSTreeControllerNode : NSTreeNode {
    NSTreeController *_controller;
    BOOL _childNodesLoaded;
    BOOL _reloadingChildNodes;
    NSString *_observedKeyPath;
}
- (instancetype) initWithRepresentedObject: (id) object
                                controller: (NSTreeController *) controller;
- (void) _detachController;
- (void) _reloadChildNodes;
- (void) _rearrange;
@end

static char ChildrenObservationContext;

@implementation _NSTreeControllerNode

- (instancetype) initWithRepresentedObject: (id) object
                                controller: (NSTreeController *) controller
{
    if ((self = [super initWithRepresentedObject: object]))
        _controller = controller;
    return self;
}

- (void) _stopObservingChildren {
    if (_observedKeyPath != nil)
        [_representedObject removeObserver: self forKeyPath: _observedKeyPath context: &ChildrenObservationContext];
    [_observedKeyPath release];
    _observedKeyPath = nil;
}

- (void) dealloc {
    [self _stopObservingChildren];
    [super dealloc];
}

// The model can change after its children were read, and nothing else tells the controller.
- (void) _observeChildren {
    NSString *keyPath = [_controller childrenKeyPath];

    if (_observedKeyPath != nil && ![_observedKeyPath isEqualToString: keyPath])
        [self _stopObservingChildren];
    // Collections cannot be observed for a key path (Foundation raises).
    if (_representedObject != nil && keyPath != nil && _observedKeyPath == nil &&
        ![_representedObject isKindOfClass: [NSArray class]] && ![_representedObject isKindOfClass: [NSSet class]] &&
        ![_representedObject isKindOfClass: [NSOrderedSet class]]) {
        _observedKeyPath = [keyPath copy];
        [_representedObject addObserver: self
                             forKeyPath: _observedKeyPath
                                options: 0
                                context: &ChildrenObservationContext];
    }
}

- (NSArray *) childNodes {
    if (!_childNodesLoaded && _controller != nil) {
        _childNodesLoaded = YES;
        _childNodes = [[_controller _childNodesOfNode: self] mutableCopy];
        for (_NSTreeControllerNode *child in _childNodes)
            child->_parentNode = self;
        [self _observeChildren];
    }
    return [super childNodes];
}

- (void) observeValueForKeyPath: (NSString *) keyPath
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    if (context != &ChildrenObservationContext) {
        [super observeValueForKeyPath: keyPath ofObject: object change: change context: context];
        return;
    }
    // The model's own getter may post for the key while the children are being read again.
    if (!_reloadingChildNodes)
        [_controller _childrenDidChangeOfNode: self];
}

// The child nodes again from the represented object's children. A child object that was a child before keeps its node,
// and with it the node's children, so what views hold of the tree stays valid.
- (void) _reloadChildNodes {
    if (!_childNodesLoaded || _controller == nil)
        return;
    NSMutableDictionary *previous = [NSMutableDictionary dictionary];
    for (_NSTreeControllerNode *child in _childNodes) {
        NSValue *key = [NSValue valueWithNonretainedObject: child->_representedObject];
        NSMutableArray *nodes = [previous objectForKey: key];
        if (nodes == nil) {
            nodes = [NSMutableArray array];
            [previous setObject: nodes forKey: key];
        }
        [nodes addObject: child];
    }
    NSMutableArray *reloaded = [NSMutableArray array];
    NSArray *freshNodes;
    _reloadingChildNodes = YES;
    @try {
        freshNodes = [_controller _childNodesOfNode: self];
    } @finally {
        _reloadingChildNodes = NO;
    }
    for (_NSTreeControllerNode *fresh in freshNodes) {
        NSMutableArray *nodes = [previous objectForKey: [NSValue valueWithNonretainedObject: fresh->_representedObject]];
        _NSTreeControllerNode *kept = [nodes firstObject];
        if (kept != nil)
            [nodes removeObjectAtIndex: 0];
        [reloaded addObject: kept != nil ? kept : fresh];
    }
    NSArray *oldNodes = [_childNodes autorelease];
    _childNodes = [reloaded mutableCopy];
    for (_NSTreeControllerNode *child in _childNodes)
        child->_parentNode = self;
    for (_NSTreeControllerNode *old in oldNodes)
        if ([_childNodes indexOfObjectIdenticalTo: old] == NSNotFound) {
            old->_parentNode = nil;
            [old _detachController];
        }
}

// -rearrangeObjects: this node and every node below it that read its children reads them again, in place; a node
// whose represented object is still a child keeps its identity, and so what views hold of the tree stays valid.
- (void) _rearrange {
    if (!_childNodesLoaded || _controller == nil)
        return;
    [self willChangeValueForKey: @"childNodes"];
    [self _reloadChildNodes];
    [self didChangeValueForKey: @"childNodes"];
    [self _observeChildren];
    for (_NSTreeControllerNode *child in [[_childNodes copy] autorelease])
        [child _rearrange];
}

- (BOOL) isLeaf {
    return _controller ? [_controller _isLeafNode: self] : [super isLeaf];
}

// Views can keep nodes alive after their controller is gone.
- (void) _detachController {
    _controller = nil;
    [self _stopObservingChildren];
    for (_NSTreeControllerNode *child in _childNodes)
        [child _detachController];
}

@end

@implementation NSTreeController

+ (void) initialize {
    [self setKeys: [NSArray arrayWithObjects: @"content", nil]
            triggerChangeNotificationsForDependentKey: @"contentArray"];
    NSArray *selectionKeys = [NSArray
            arrayWithObjects: @"content", @"selectionIndexPaths", nil];
    [self setKeys: selectionKeys
            triggerChangeNotificationsForDependentKey: @"selectionIndexPath"];
    [self setKeys: selectionKeys
            triggerChangeNotificationsForDependentKey: @"selectedObjects"];
    [self setKeys: selectionKeys
            triggerChangeNotificationsForDependentKey: @"selectedNodes"];
}

// QUIRK: the controller posts the changes of the keys below itself and
// observing them leaves the controller's class alone
// (+automaticallyNotifiesObserversForKey: is NO); selectedNodes, childrenKeyPath,
// countKeyPath, leafKeyPath and editable stay automatic. Not documented.
// Without it Foundation logs "KVO autonotifying only supports -set<Key>: methods
// that return void" for -setSelectionIndexPaths: when something observes it.
// Difference kept on purpose: macOS also posts the selection keys once when the
// same index paths are set again; this controller posts them once per actual
// change, so that -rearrangeObjects does not post selection changes of its own.
// canInsert, canInsertChild and canAddChild have no setter here: for them the
// flag only keeps the class from being replaced.
// Evidence: black-box observation on macOS 26.1 (tier 2), probe p25 (class
// unchanged, change counts, same-value counts); the test passes unchanged on
// macOS 26.7.3 and Mac OS X 10.14.4 (x86_64).
// Test: tests/appkit-treecontroller-kvo.m
+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key {
    static NSSet *manualKeys;
    if (manualKeys == nil)
        manualKeys = [[NSSet alloc] initWithObjects: @"selectionIndexPaths", @"selectionIndexPath", @"arrangedObjects",
                                                     @"sortDescriptors", @"avoidsEmptySelection", @"preservesSelection",
                                                     @"selectsInsertedObjects", @"canInsert", @"canInsertChild",
                                                     @"canAddChild", nil];
    if ([manualKeys containsObject: key])
        return NO;
    return [super automaticallyNotifiesObserversForKey: key];
}

- (id) init {
    return [self initWithContent: nil];
}

- (id) initWithContent: (id) content {
    if ((self = [super initWithContent: content])) {
        _avoidsEmptySelection = YES;
        _preservesSelection = YES;
        _selectsInsertedObjects = YES;
        _selectionIndexPaths = [[NSArray alloc] init];
        [self setContent: content];
    }
    return self;
}

- (id) initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        // Nothing follows the object controller part in NSArchiver data.
        if ((self = [super initWithCoder: coder]))
            _selectionIndexPaths = [[NSArray alloc] init];
        return self;
    }
    if ((self = [super initWithCoder: coder])) {
        _childrenKeyPath =
                [[coder decodeObjectForKey: @"NSTreeContentChildrenKey"] copy];
        _countKeyPath =
                [[coder decodeObjectForKey: @"NSTreeContentCountKey"] copy];
        _leafKeyPath = [[coder decodeObjectForKey: @"NSTreeContentLeafKey"] copy];
        _avoidsEmptySelection =
                [coder decodeBoolForKey: @"NSAvoidsEmptySelection"];
        _preservesSelection = [coder decodeBoolForKey: @"NSPreservesSelection"];
        _selectsInsertedObjects =
                [coder decodeBoolForKey: @"NSSelectsInsertedObjects"];
        _alwaysUsesMultipleValuesMarker =
                [coder decodeBoolForKey: @"NSAlwaysUsesMultipleValuesMarker"];
        _selectionIndexPaths = [[NSArray alloc] init];
        [self rearrangeObjects];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    NSUnimplementedMethod();
}

- copyWithZone: (NSZone *) zone {
    NSUnimplementedMethod();
    return [self retain];
}

- (void) dealloc {
    [_selection _detachController];
    [_selection release];
    _selection = nil;
    [_childrenKeyPath release];
    [_countKeyPath release];
    [_leafKeyPath release];
    [_sortDescriptors release];
    [_selectionIndexPaths release];
    _selectionIndexPaths = nil;
    [(_NSTreeControllerNode *) _arrangedRoot _detachController];
    [_arrangedRoot release];
    _arrangedRoot = nil;
    [super dealloc];
}

#pragma mark Key paths and flags

- (NSString *) childrenKeyPath {
    return _childrenKeyPath;
}

- (void) setChildrenKeyPath: (NSString *) keyPath {
    [_childrenKeyPath autorelease];
    _childrenKeyPath = [keyPath copy];
    [self rearrangeObjects];
}

- (NSString *) countKeyPath {
    return _countKeyPath;
}

- (void) setCountKeyPath: (NSString *) keyPath {
    [_countKeyPath autorelease];
    _countKeyPath = [keyPath copy];
    [self rearrangeObjects];
}

- (NSString *) leafKeyPath {
    return _leafKeyPath;
}

- (void) setLeafKeyPath: (NSString *) keyPath {
    [_leafKeyPath autorelease];
    _leafKeyPath = [keyPath copy];
    [self rearrangeObjects];
}

- (NSArray *) sortDescriptors {
    return _sortDescriptors;
}

- (void) setSortDescriptors: (NSArray *) descriptors {
    if (descriptors != _sortDescriptors && ![descriptors isEqual: _sortDescriptors]) {
        [self willChangeValueForKey: @"sortDescriptors"];
        [_sortDescriptors autorelease];
        _sortDescriptors = [descriptors copy];
        [self didChangeValueForKey: @"sortDescriptors"];
    }
    [self rearrangeObjects];
}

- (BOOL) avoidsEmptySelection {
    return _avoidsEmptySelection;
}

- (void) setAvoidsEmptySelection: (BOOL) flag {
    if (_avoidsEmptySelection == flag)
        return;
    [self willChangeValueForKey: @"avoidsEmptySelection"];
    _avoidsEmptySelection = flag;
    [self didChangeValueForKey: @"avoidsEmptySelection"];
}

- (BOOL) preservesSelection {
    return _preservesSelection;
}

- (void) setPreservesSelection: (BOOL) flag {
    if (_preservesSelection == flag)
        return;
    [self willChangeValueForKey: @"preservesSelection"];
    _preservesSelection = flag;
    [self didChangeValueForKey: @"preservesSelection"];
}

- (BOOL) selectsInsertedObjects {
    return _selectsInsertedObjects;
}

- (void) setSelectsInsertedObjects: (BOOL) flag {
    if (_selectsInsertedObjects == flag)
        return;
    [self willChangeValueForKey: @"selectsInsertedObjects"];
    _selectsInsertedObjects = flag;
    [self didChangeValueForKey: @"selectsInsertedObjects"];
}

- (BOOL) alwaysUsesMultipleValuesMarker {
    return _alwaysUsesMultipleValuesMarker;
}

- (void) setAlwaysUsesMultipleValuesMarker: (BOOL) flag {
    _alwaysUsesMultipleValuesMarker = flag;
}

#pragma mark Content

- (BOOL) _holdsMultipleObjects {
    return YES;
}

// QUIRK: setting the same content object again posts one "content" change and arranges the tree inside it, so content
// changed in place is picked up; an array controller does the same as it always takes a new array, an object controller
// posts nothing. Not documented. Evidence: black-box observation on macOS 26.1 (tier 2), probe P34: a tree controller
// created with content and given a children key path arranged 2 objects, still 2 after an in-place add, and after
// setContent: with the same array 3 and one "content" callback.
// Test: tests/appkit-controller-content-arranged.m
- (void) setContent: (id) content {
    if (content != nil && content == _content) {
        [self willChangeValueForKey: @"content"];
        [self _contentWasSet];
        [self didChangeValueForKey: @"content"];
        return;
    }
    [super setContent: content];
}

// Arranges the tree before the "content" change is posted (see NSObjectController -_contentWasSet).
- (void) _contentWasSet {
    [self rearrangeObjects];
}

// Target of the "contentArray" binding.
- (void) _setContentArray: (id) content {
    [self setContent: content];
}

- (id) _contentArray {
    return [self content];
}

- (id) arrangedObjects {
    return [[_arrangedRoot retain] autorelease];
}

// The selected objects and their paths, to select the same objects after the tree changed.
- (void) _collectSelectionPaths: (NSMutableArray *) paths objects: (NSMutableArray *) objects {
    for (NSIndexPath *path in _selectionIndexPaths) {
        id object = [[_arrangedRoot descendantNodeAtIndexPath: path] representedObject];
        if (object != nil) {
            [paths addObject: path];
            [objects addObject: object];
        }
    }
}

- (void) _restoreSelectionPaths: (NSArray *) oldPaths objects: (NSArray *) oldObjects {
    NSMutableArray *paths = [NSMutableArray array];
    NSUInteger i;
    for (i = 0; i < [oldObjects count]; i++) {
        id object = [oldObjects objectAtIndex: i];
        NSIndexPath *path = [oldPaths objectAtIndex: i];
        if ([[_arrangedRoot descendantNodeAtIndexPath: path] representedObject] != object)
            path = [self _indexPathOfObject: object below: _arrangedRoot];
        if (path != nil)
            [paths addObject: path];
    }
    [self setSelectionIndexPaths: paths];
}

// QUIRK: the tree is refreshed in place: the root and the nodes of objects that are still there stay the same objects
// (with their children), so an outline view bound to the controller keeps its expansion state, and the controller
// posts arrangedObjects and, for every node that had read its children, childNodes once. Not documented.
// Evidence: black-box observation on macOS 26.1 (tier 2), probe p29 "[loaded, rearrange] after rearrangeObjects: same
// root 1, same project node 1, ... childNodes notifications 2, arrangedObjects notifications 2" (one more of each
// than before the call) and "after a second rearrangeObjects with two groups expanded: rows 4, expanded by row
// 0(Project):1 1(main.swift):0 2(Products):1 3(Tool):0". What macOS does for a node whose children were never read
// was not observed. The setters that call this (content, the key paths, the sort descriptors) refresh in place too;
// macOS was not observed for them.
// Test: tests/appkit-outline-view-navigator.m
- (void) rearrangeObjects {
    NSMutableArray *oldPaths = [NSMutableArray array];
    NSMutableArray *oldObjects = [NSMutableArray array];
    if (_preservesSelection)
        [self _collectSelectionPaths: oldPaths objects: oldObjects];

    [self _selectionWillChange];
    [self willChangeValueForKey: @"arrangedObjects"];
    if (_arrangedRoot == nil)
        _arrangedRoot = [[_NSTreeControllerNode alloc] initWithRepresentedObject: nil
                                                                      controller: self];
    else
        [(_NSTreeControllerNode *) _arrangedRoot _rearrange];
    [self didChangeValueForKey: @"arrangedObjects"];

    [self _restoreSelectionPaths: oldPaths objects: oldObjects];
    [self _selectionDidChange];
}

// The children of one item changed in the model: only that node reads them again, the other nodes stay, so views keep
// what they hold of the tree. Observers of arrangedObjects hear of it, as they do for -rearrangeObjects.
// QUIRK: the controller follows the model like this, without -rearrangeObjects. Not documented. Evidence: black-box
// observation on macOS 26.1 (tier 2), probe p29: after a child was added through the model's KVC-compliant array
// proxy, "[loaded, no rearrange] after the model change: same root 1, same project node 1, project node children
// 'main.swift', childNodes notifications 1, arrangedObjects notifications 1", and a bound view-based outline view "after
// adding two children to the model, no rearrange: rows 3, expanded 1".
// QUIRK: the selection stays at its index paths, so after a sibling was inserted above the selected node the node now at
// that path is selected, and a path that names no node any more is dropped. Not documented. Evidence: black-box
// observation on macOS 26.7.3 and 10.14.4 (tier 2): a controller with one selected child at 0-0, a sibling inserted at 0
// through the model's array proxy: selectionIndexPath still 0-0, selectedObjects the new sibling; with preservesSelection
// NO, after a removal above, the path stays as well.
// The model is expected to change on the main thread, as the views are.
// Test: tests/appkit-outline-view-navigator.m
- (void) _childrenDidChangeOfNode: (NSTreeNode *) node {
    NSArray *oldPaths = [[_selectionIndexPaths copy] autorelease];

    [self _selectionWillChange];
    [self willChangeValueForKey: @"arrangedObjects"];
    [node willChangeValueForKey: @"childNodes"];
    [(_NSTreeControllerNode *) node _reloadChildNodes];
    [node didChangeValueForKey: @"childNodes"];
    [self didChangeValueForKey: @"arrangedObjects"];

    NSMutableArray *kept = [NSMutableArray array];
    for (NSIndexPath *path in oldPaths) {
        if ([_arrangedRoot descendantNodeAtIndexPath: path] != nil)
            [kept addObject: path];
    }
    [self setSelectionIndexPaths: kept];
    [self _selectionDidChange];
}

// Depth-first search by identity; used to keep the selected objects selected.
- (NSIndexPath *) _indexPathOfObject: (id) object below: (NSTreeNode *) node {
    for (NSTreeNode *child in [node childNodes]) {
        if ([child representedObject] == object)
            return [child indexPath];
        NSIndexPath *path = [self _indexPathOfObject: object below: child];
        if (path != nil)
            return path;
    }
    return nil;
}

- (NSArray *) _childNodesOfNode: (NSTreeNode *) node {
    NSArray *objects;

    if (node == _arrangedRoot) {
        id content = [self content];
        if (content == nil)
            objects = [NSArray array];
        else if ([content isKindOfClass: [NSArray class]])
            objects = content;
        else
            objects = [NSArray arrayWithObject: content];
    } else if (_childrenKeyPath == nil ||
               ((_leafKeyPath != nil || _countKeyPath != nil) &&
                [self _isLeafNode: node])) {
        return [NSArray array];
    } else {
        objects = [[node representedObject] valueForKeyPath: _childrenKeyPath];
    }

    if ([_sortDescriptors count] > 0)
        objects = [objects sortedArrayUsingDescriptors: _sortDescriptors];

    NSMutableArray *nodes = [NSMutableArray arrayWithCapacity: [objects count]];
    for (id object in objects) {
        _NSTreeControllerNode *child =
                [[_NSTreeControllerNode alloc] initWithRepresentedObject: object
                                                              controller: self];
        [nodes addObject: child];
        [child release];
    }
    return nodes;
}

- (BOOL) _isLeafNode: (NSTreeNode *) node {
    if (node == _arrangedRoot)
        return NO;
    id object = [node representedObject];
    if (_leafKeyPath != nil)
        return [[object valueForKeyPath: _leafKeyPath] boolValue];
    if (_countKeyPath != nil)
        return [[object valueForKeyPath: _countKeyPath] integerValue] == 0;
    return [[node childNodes] count] == 0;
}

#pragma mark Selection

- (NSArray *) selectionIndexPaths {
    return [[_selectionIndexPaths retain] autorelease];
}

- (BOOL) setSelectionIndexPaths: (NSArray *) indexPaths {
    if (indexPaths == nil)
        indexPaths = [NSArray array];
    if ([indexPaths count] == 0 && _avoidsEmptySelection &&
        [[_arrangedRoot childNodes] count] > 0)
        indexPaths = [NSArray arrayWithObject: [NSIndexPath indexPathWithIndex: 0]];

    if ([_selectionIndexPaths isEqualToArray: indexPaths])
        return NO;

    [self willChangeValueForKey: @"selectionIndexPaths"];
    [self _selectionWillChange];
    [_selectionIndexPaths release];
    _selectionIndexPaths = [indexPaths copy];
    [self _selectionDidChange];
    [self didChangeValueForKey: @"selectionIndexPaths"];
    return YES;
}

- (NSIndexPath *) selectionIndexPath {
    return [_selectionIndexPaths count] ? [_selectionIndexPaths objectAtIndex: 0]
                                        : nil;
}

- (BOOL) setSelectionIndexPath: (NSIndexPath *) indexPath {
    return [self setSelectionIndexPaths: indexPath ? [NSArray arrayWithObject: indexPath]
                                                   : nil];
}

- (BOOL) addSelectionIndexPaths: (NSArray *) indexPaths {
    NSMutableArray *paths = [[_selectionIndexPaths mutableCopy] autorelease];
    for (NSIndexPath *path in indexPaths)
        if (![paths containsObject: path])
            [paths addObject: path];
    return [self setSelectionIndexPaths: paths];
}

- (BOOL) removeSelectionIndexPaths: (NSArray *) indexPaths {
    NSMutableArray *paths = [[_selectionIndexPaths mutableCopy] autorelease];
    [paths removeObjectsInArray: indexPaths];
    return [self setSelectionIndexPaths: paths];
}

- (NSArray *) selectedNodes {
    NSMutableArray *nodes = [NSMutableArray array];
    for (NSIndexPath *path in _selectionIndexPaths) {
        NSTreeNode *node = [_arrangedRoot descendantNodeAtIndexPath: path];
        if (node != nil)
            [nodes addObject: node];
    }
    return nodes;
}

- (NSArray *) selectedObjects {
    return [[self selectedNodes] valueForKey: @"representedObject"];
}

// NSTreeController does not yet implement tree-aware add:/remove:, so do not
// let NSObjectController's add:/remove: replace or wipe the tree content.
- (void) add: (id) sender {
}

- (void) remove: (id) sender {
}

- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    SEL action = item != nil ? [item action] : NULL;
    if (action != NULL && (sel_isEqual(action, @selector(add:)) ||
                           sel_isEqual(action, @selector(remove:))))
        return NO;

    return [super validateUserInterfaceItem: item];
}

@end
