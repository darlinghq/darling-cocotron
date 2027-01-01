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
#import <Foundation/NSKeyValueCoding.h>
#import <Foundation/NSOrderedSet.h>
#import <Foundation/NSSet.h>
#import <objc/runtime.h>
#import <Foundation/NSValue.h>
#import <Foundation/NSSortDescriptor.h>

@interface NSObjectController (private)
- (void) _selectionWillChange;
- (void) _selectionDidChange;
- (void) _contentWasSet;
- (void) _setContentWithoutKVO: (id) value;
@end

@interface NSTreeController (private)
- (NSArray *) _childNodesOfNode: (NSTreeNode *) node;
- (BOOL) _isLeafNode: (NSTreeNode *) node;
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
    NSUInteger _siblingIndex;
}
- (instancetype) initWithRepresentedObject: (id) object
                                controller: (NSTreeController *) controller;
- (void) _detachController;
- (void) _reloadChildNodes;
- (void) _rearrange;
- (void) _replaceArrangedChildren: (NSArray *) children;
- (void) _clearParent;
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
    NSString *keyPath = [_controller childrenKeyPathForNode: self];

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
        [self _replaceArrangedChildren: [_controller _childNodesOfNode: self]];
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
    for (_NSTreeControllerNode *child in [_childNodes reverseObjectEnumerator]) {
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
        _NSTreeControllerNode *kept = [[nodes lastObject] retain];
        if (kept != nil)
            [nodes removeLastObject];
        [reloaded addObject: kept != nil ? kept : fresh];
        [kept release];
    }
    [self _replaceArrangedChildren: reloaded];
    for (NSArray *removed in [previous allValues])
        for (_NSTreeControllerNode *old in removed) {
            old->_parentNode = nil;
            [old _detachController];
        }
}

- (void) _replaceArrangedChildren: (NSArray *) children {
    NSMutableArray *replacement = [children mutableCopy];
    [_childNodes release];
    _childNodes = replacement;
    _childNodesLoaded = YES;
    NSUInteger index = 0;
    for (_NSTreeControllerNode *child in _childNodes) {
        child->_parentNode = self;
        child->_siblingIndex = index++;
    }
}

- (void) _clearParent { _parentNode = nil; }

- (NSIndexPath *) indexPath {
    NSUInteger count = 0;
    for (NSTreeNode *node = self; [node parentNode] != nil; node = [node parentNode])
        count++;
    NSMutableData *data = [NSMutableData dataWithLength: count * sizeof(NSUInteger)];
    NSUInteger *indexes = [data mutableBytes];
    NSUInteger position = count;
    for (_NSTreeControllerNode *node = self; node->_parentNode != nil; node = (_NSTreeControllerNode *) node->_parentNode)
        indexes[--position] = node->_siblingIndex;
    return [NSIndexPath indexPathWithIndexes: indexes length: count];
}

// -rearrangeObjects: this node and every node below it that read its children reads them again, in place; a node
// whose represented object is still a child keeps its identity, and so what views hold of the tree stays valid.
- (void) _rearrange {
    NSMutableArray *pending = [NSMutableArray arrayWithObject: self];
    while ([pending count] != 0) {
        _NSTreeControllerNode *node = [[[pending lastObject] retain] autorelease];
        [pending removeLastObject];
        if (!node->_childNodesLoaded || node->_controller == nil)
            continue;
        [node willChangeValueForKey: @"childNodes"];
        [node _reloadChildNodes];
        [node didChangeValueForKey: @"childNodes"];
        [node _observeChildren];
        [pending addObjectsFromArray: node->_childNodes];
    }
}

- (BOOL) isLeaf {
    return _controller ? [_controller _isLeafNode: self] : [super isLeaf];
}

// Views can keep nodes alive after their controller is gone.
- (void) _detachController {
    NSMutableArray *pending = [NSMutableArray arrayWithObject: self];
    while ([pending count] != 0) {
        _NSTreeControllerNode *node = [[[pending lastObject] retain] autorelease];
        [pending removeLastObject];
        node->_controller = nil;
        [node _stopObservingChildren];
        if (node->_childNodes != nil)
            [pending addObjectsFromArray: node->_childNodes];
    }
}

@end

// The children of one node while they are edited: the nodes in the order they are shown, and the objects of the model in the
// model's order, which is another one while the controller sorts.
@interface NSTreeControllerEdit : NSObject {
    @public
    _NSTreeControllerNode *parent;
    NSMutableArray *nodes;
    NSMutableArray *objects;
    Class collectionClass;
}
@end

@implementation NSTreeControllerEdit
- (void) dealloc {
    [parent release];
    [nodes release];
    [objects release];
    [super dealloc];
}
@end

static NSInteger compareArrangedNodes(id left, id right, void *context) {
    for (NSSortDescriptor *descriptor in (NSArray *) context) {
        NSComparisonResult result = [descriptor compareObject: [left representedObject] toObject: [right representedObject]];
        if (result != NSOrderedSame)
            return result;
    }
    return NSOrderedSame;
}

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
    NSArray *actionKeys = [NSArray arrayWithObjects: @"selectionIndexPaths", @"editable", nil];
    [self setKeys: actionKeys triggerChangeNotificationsForDependentKey: @"canAddChild"];
    [self setKeys: actionKeys triggerChangeNotificationsForDependentKey: @"canInsert"];
    [self setKeys: actionKeys triggerChangeNotificationsForDependentKey: @"canInsertChild"];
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
        _sortDescriptors = [[coder decodeObjectForKey: @"NSSortDescriptors"] copy];
        [self rearrangeObjects];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeObject: _childrenKeyPath forKey: @"NSTreeContentChildrenKey"];
        [coder encodeObject: _countKeyPath forKey: @"NSTreeContentCountKey"];
        [coder encodeObject: _leafKeyPath forKey: @"NSTreeContentLeafKey"];
        [coder encodeBool: _avoidsEmptySelection forKey: @"NSAvoidsEmptySelection"];
        [coder encodeBool: _preservesSelection forKey: @"NSPreservesSelection"];
        [coder encodeBool: _selectsInsertedObjects forKey: @"NSSelectsInsertedObjects"];
        [coder encodeBool: _alwaysUsesMultipleValuesMarker forKey: @"NSAlwaysUsesMultipleValuesMarker"];
        // The content and the selection are not archived (observed on macOS 10.14.4 and 26.7.3).
        [coder encodeObject: _sortDescriptors forKey: @"NSSortDescriptors"];
    }
}

- (id) copyWithZone: (NSZone *) zone {
    NSTreeController *copy = [[[self class] allocWithZone: zone] initWithContent: nil];
    [copy setObjectClass: [self objectClass]];
    [copy setEditable: [self isEditable]];
    copy->_childrenKeyPath = [_childrenKeyPath copy];
    copy->_countKeyPath = [_countKeyPath copy];
    copy->_leafKeyPath = [_leafKeyPath copy];
    copy->_sortDescriptors = [_sortDescriptors copy];
    copy->_avoidsEmptySelection = _avoidsEmptySelection;
    copy->_preservesSelection = _preservesSelection;
    copy->_selectsInsertedObjects = _selectsInsertedObjects;
    copy->_alwaysUsesMultipleValuesMarker = _alwaysUsesMultipleValuesMarker;
    [copy setContent: [self content]];
    [copy setSelectionIndexPaths: _selectionIndexPaths];
    return copy;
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
    if (!_mutatingTree)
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
    NSMutableSet *missing = [NSMutableSet set];
    NSMutableArray *paths = [NSMutableArray arrayWithCapacity: [oldObjects count]];
    for (NSUInteger i = 0; i < [oldObjects count]; i++) {
        id object = [oldObjects objectAtIndex: i];
        NSIndexPath *old = [oldPaths objectAtIndex: i];
        if ([[_arrangedRoot descendantNodeAtIndexPath: old] representedObject] == object) {
            [paths addObject: old];
        } else {
            NSValue *key = [NSValue valueWithNonretainedObject: object];
            [missing addObject: key];
            [paths addObject: key];
        }
    }

    NSMutableDictionary *recovered = [NSMutableDictionary dictionary];
    if ([missing count] != 0 && _arrangedRoot != nil) {
        NSMutableArray *pending = [NSMutableArray arrayWithObject: _arrangedRoot];
        while ([pending count] != 0 && [missing count] != 0) {
            NSTreeNode *node = [[[pending lastObject] retain] autorelease];
            [pending removeLastObject];
            id object = [node representedObject];
            if (object != nil) {
                NSValue *key = [NSValue valueWithNonretainedObject: object];
                if ([missing containsObject: key]) {
                    [recovered setObject: [node indexPath] forKey: key];
                    [missing removeObject: key];
                }
            }
            for (NSTreeNode *child in [[node childNodes] reverseObjectEnumerator])
                [pending addObject: child];
        }
    }
    NSMutableArray *restored = [NSMutableArray arrayWithCapacity: [paths count]];
    for (id entry in paths) {
        NSIndexPath *path = [entry isKindOfClass: [NSIndexPath class]] ? entry : [recovered objectForKey: entry];
        if (path != nil)
            [restored addObject: path];
    }
    [self setSelectionIndexPaths: restored];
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
    if (_mutatingTree)
        return;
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
    } else {
        NSString *children = [self childrenKeyPathForNode: node];
        if (children == nil ||
            (([self leafKeyPathForNode: node] != nil || [self countKeyPathForNode: node] != nil) &&
             [self _isLeafNode: node]))
            return [NSArray array];
        objects = [[node representedObject] valueForKeyPath: children];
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
    NSString *leaf = [self leafKeyPathForNode: node];
    NSString *count = [self countKeyPathForNode: node];
    if (leaf != nil)
        return [[object valueForKeyPath: leaf] boolValue];
    if (count != nil)
        return [[object valueForKeyPath: count] integerValue] == 0;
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

- (NSString *) childrenKeyPathForNode: (NSTreeNode *) node { return [self childrenKeyPath]; }
- (NSString *) countKeyPathForNode: (NSTreeNode *) node { return [self countKeyPath]; }
- (NSString *) leafKeyPathForNode: (NSTreeNode *) node { return [self leafKeyPath]; }

- (BOOL) _canEditChildrenOfNode: (NSTreeNode *) node {
    if (node == nil)
        return NO;
    if (node == _arrangedRoot)
        return YES;
    NSString *leaf = [self leafKeyPathForNode: node];
    return [self childrenKeyPathForNode: node] != nil && [self countKeyPathForNode: node] == nil &&
        (leaf == nil || ![[[node representedObject] valueForKeyPath: leaf] boolValue]);
}

// The root takes any number of objects, unlike the single content object of an object controller.
- (BOOL) canAdd {
    return [self isEditable];
}

- (BOOL) canAddChild {
    return [self isEditable] && [[self selectionIndexPaths] count] == 1 &&
        [self _canEditChildrenOfNode: [[self selectedNodes] firstObject]];
}

- (BOOL) canInsert {
    return [self isEditable] && [[self selectionIndexPaths] count] <= 1 &&
        [self _canEditChildrenOfNode: [[[self selectedNodes] firstObject] parentNode] ?: _arrangedRoot];
}

- (BOOL) canInsertChild { return [self canAddChild]; }

- (NSTreeControllerEdit *) _editOfParent: (_NSTreeControllerNode *) parent inEdits: (NSMutableDictionary *) edits {
    if (![self _canEditChildrenOfNode: parent])
        [NSException raise: NSInvalidArgumentException format: @"The tree node's children cannot be changed"];
    NSValue *key = [NSValue valueWithNonretainedObject: parent];
    NSTreeControllerEdit *edit = [edits objectForKey: key];
    if (edit == nil) {
        edit = [[[NSTreeControllerEdit alloc] init] autorelease];
        edit->parent = [parent retain];
        edit->nodes = [[parent childNodes] mutableCopy];
        edit->objects = [NSMutableArray new];
        edit->collectionClass = [NSArray class];
        id model = parent == _arrangedRoot ? [self content] :
            [[parent representedObject] valueForKeyPath: [self childrenKeyPathForNode: parent]];
        if ([model isKindOfClass: [NSSet class]] || [model isKindOfClass: [NSOrderedSet class]])
            edit->collectionClass = [model isKindOfClass: [NSSet class]] ? [NSMutableSet class] : [NSMutableOrderedSet class];
        if ([model isKindOfClass: [NSArray class]] || edit->collectionClass != [NSArray class])
            for (id object in model)
                [edit->objects addObject: object];
        else if (model != nil)
            [edit->objects addObject: model];
        [edits setObject: edit forKey: key];
    }
    return edit;
}

- (void) _insertNode: (_NSTreeControllerNode *) node atIndex: (NSUInteger) index inEdit: (NSTreeControllerEdit *) edit {
    if (index > [edit->nodes count])
        [NSException raise: NSRangeException format: @"Tree insertion index %lu is beyond the %lu children",
                                                     (unsigned long) index, (unsigned long) [edit->nodes count]];
    // A sorted tree shows the object where its value puts it.
    BOOL sorted = [_sortDescriptors count] != 0;
    [edit->nodes insertObject: node atIndex: index];
    [edit->objects insertObject: [node representedObject] atIndex: sorted ? [edit->objects count] : MIN(index, [edit->objects count])];
}

- (void) _removeNode: (_NSTreeControllerNode *) node inEdit: (NSTreeControllerEdit *) edit {
    NSUInteger index = [edit->nodes indexOfObjectIdenticalTo: node];
    id object = [node representedObject];
    // The same object can be a child twice.
    NSUInteger modelIndex = index < [edit->objects count] && [edit->objects objectAtIndex: index] == object ? index :
        [edit->objects indexOfObjectIdenticalTo: object];
    if (modelIndex != NSNotFound)
        [edit->objects removeObjectAtIndex: modelIndex];
    [edit->nodes removeObjectAtIndex: index];
}

- (_NSTreeControllerNode *) _parentAtPath: (NSIndexPath *) path {
    if ([path length] == 0)
        [NSException raise: NSInvalidArgumentException format: @"The root of the arranged tree cannot be edited"];
    return (_NSTreeControllerNode *) [_arrangedRoot descendantNodeAtIndexPath: [path indexPathByRemovingLastIndex]];
}

// An array the content can be changed in. The copy of an immutable array is the array itself.
static BOOL arrayIsMutable(id array) {
    if (![array isKindOfClass: [NSMutableArray class]])
        return NO;
    id copy = [array copy];
    BOOL isMutable = copy != array;
    [copy release];
    return isMutable;
}

// Gives the model and the arranged tree the edited children. removed are the nodes that left the tree, inserted is the node to
// select afterwards; without one the selected nodes stay selected where they are now.
// QUIRK: a mutable content array is changed in place, without a change of "content"; the children of a node are set as a new
// mutable array. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2).
// Test: tests/appkit-tree-controller-editing.m
- (void) _applyTreeEdits: (NSDictionary *) edits selectingNode: (NSTreeNode *) inserted removedNodes: (NSArray *) removed {
    if ([edits count] == 0)
        return;
    if (_mutatingTree)
        [NSException raise: NSInternalInconsistencyException format: @"A tree update is already in progress"];

    NSArray *groups = [edits allValues];
    NSArray *selection = [self selectedNodes];
    BOOL finished = NO;
    _mutatingTree = YES;
    [self _selectionWillChange];
    [self willChangeValueForKey: @"arrangedObjects"];
    @try {
        for (NSTreeControllerEdit *edit in groups) {
            _NSTreeControllerNode *parent = edit->parent;
            if ([_sortDescriptors count] != 0)
                [edit->nodes sortUsingFunction: compareArrangedNodes context: _sortDescriptors];
            [parent willChangeValueForKey: @"childNodes"];
            @try {
                if (parent != _arrangedRoot) {
                    id children = edit->objects;
                    if (edit->collectionClass != [NSArray class])
                        children = [[[edit->collectionClass alloc] initWithArray: children] autorelease];
                    [[parent representedObject] setValue: children forKeyPath: [self childrenKeyPathForNode: parent]];
                } else if (arrayIsMutable([self content])) {
                    [[self content] setArray: edit->objects];
                } else {
                    [self willChangeValueForKey: @"content"];
                    [self _setContentWithoutKVO: edit->objects];
                    [self didChangeValueForKey: @"content"];
                }
                [parent _replaceArrangedChildren: edit->nodes];
            } @finally {
                [parent didChangeValueForKey: @"childNodes"];
            }
            [parent _observeChildren];
        }
        for (_NSTreeControllerNode *node in removed) {
            [node _detachController];
            [node _clearParent];
        }
        finished = YES;
    } @finally {
        _mutatingTree = NO;
        // A model that refuses a change may have taken a part of it.
        if (!finished)
            [(_NSTreeControllerNode *) _arrangedRoot _rearrange];
        [self didChangeValueForKey: @"arrangedObjects"];
        NSMutableArray *paths = [NSMutableArray array];
        for (NSTreeNode *node in (finished && inserted != nil ? [NSArray arrayWithObject: inserted] : selection)) {
            NSTreeNode *root = node;
            while ([root parentNode] != nil)
                root = [root parentNode];
            if (root == _arrangedRoot)
                [paths addObject: [node indexPath]];
        }
        [self setSelectionIndexPaths: paths];
        [self _selectionDidChange];
    }
}

- (void) insertObject: (id) object atArrangedObjectIndexPath: (NSIndexPath *) path {
    if (object == nil || path == nil)
        return;
    [self insertObjects: [NSArray arrayWithObject: object] atArrangedObjectIndexPaths: [NSArray arrayWithObject: path]];
}

// The objects go in one after the other, so each index path counts the objects inserted before it, and the last one is selected.
- (void) insertObjects: (NSArray *) objects atArrangedObjectIndexPaths: (NSArray *) paths {
    if ([objects count] != [paths count])
        [NSException raise: NSInvalidArgumentException format: @"Tree insertions require one index path per object"];
    for (NSUInteger i = 0; i < [paths count]; i++) {
        NSIndexPath *path = [paths objectAtIndex: i];
        NSMutableDictionary *edits = [NSMutableDictionary dictionary];
        NSTreeControllerEdit *edit = [self _editOfParent: [self _parentAtPath: path] inEdits: edits];
        _NSTreeControllerNode *node = [[[_NSTreeControllerNode alloc] initWithRepresentedObject: [objects objectAtIndex: i]
                                                                                    controller: self] autorelease];
        [self _insertNode: node atIndex: [path indexAtPosition: [path length] - 1] inEdit: edit];
        [self _applyTreeEdits: edits selectingNode: _selectsInsertedObjects ? node : nil removedNodes: nil];
    }
}

- (void) removeObjectAtArrangedObjectIndexPath: (NSIndexPath *) path {
    if (path != nil)
        [self removeObjectsAtArrangedObjectIndexPaths: [NSArray arrayWithObject: path]];
}

- (void) removeObjectsAtArrangedObjectIndexPaths: (NSArray *) paths {
    NSMutableDictionary *edits = [NSMutableDictionary dictionary];
    NSMutableSet *removing = [NSMutableSet set];
    NSMutableArray *removed = [NSMutableArray array];
    for (NSIndexPath *path in paths) {
        _NSTreeControllerNode *parent = [self _parentAtPath: path];
        NSUInteger index = [path indexAtPosition: [path length] - 1];
        NSArray *children = [parent childNodes];
        if (index >= [children count])
            [NSException raise: NSRangeException format: @"There is no tree node at %@", path];
        [removing addObject: [children objectAtIndex: index]];
    }
    for (NSTreeNode *node in removing) {
        _NSTreeControllerNode *parent = (_NSTreeControllerNode *) [node parentNode];
        NSTreeNode *ancestor = parent;
        while (ancestor != nil && ![removing containsObject: ancestor])
            ancestor = [ancestor parentNode];
        if (ancestor == nil) {
            [self _removeNode: (_NSTreeControllerNode *) node inEdit: [self _editOfParent: parent inEdits: edits]];
            [removed addObject: node];
        }
    }
    [self _applyTreeEdits: edits selectingNode: nil removedNodes: removed];
}

- (void) moveNode: (NSTreeNode *) node toIndexPath: (NSIndexPath *) path {
    if (node != nil)
        [self moveNodes: [NSArray arrayWithObject: node] toIndexPath: path];
}

// QUIRK: the index counts the children as they are before the move, as the child index of a drop does: the first of four children
// moved to index 2 becomes the second. Several nodes end up next to each other, in the order given. The selection stays with the selected objects. Not documented. Evidence: black-box observation on macOS 26.7.3 and
// 10.14.4 (tier 2). Test: tests/appkit-tree-controller-editing.m
- (void) moveNodes: (NSArray *) nodes toIndexPath: (NSIndexPath *) path {
    if ([nodes count] == 0 || path == nil)
        return;
    _NSTreeControllerNode *destination = [self _parentAtPath: path];
    NSMutableSet *ancestors = [NSMutableSet set];
    for (NSTreeNode *ancestor = destination; ancestor != nil; ancestor = [ancestor parentNode])
        [ancestors addObject: ancestor];
    for (NSTreeNode *node in nodes)
        if ([ancestors containsObject: node] || [node parentNode] == nil ||
            [_arrangedRoot descendantNodeAtIndexPath: [node indexPath]] != node)
            [NSException raise: NSInvalidArgumentException format: @"The node cannot be moved to %@", path];

    NSMutableDictionary *edits = [NSMutableDictionary dictionary];
    NSTreeControllerEdit *target = [self _editOfParent: destination inEdits: edits];
    NSUInteger index = [path indexAtPosition: [path length] - 1];
    for (_NSTreeControllerNode *node in nodes) {
        NSTreeControllerEdit *source = [self _editOfParent: (_NSTreeControllerNode *) [node parentNode] inEdits: edits];
        if ([source->nodes indexOfObjectIdenticalTo: node] == NSNotFound)
            source = target; // named twice
        if (source == target && [source->nodes indexOfObjectIdenticalTo: node] < index)
            index--;
        [self _removeNode: node inEdit: source];
        [self _insertNode: node atIndex: index inEdit: target];
        index++; // the next one goes after it
    }
    [self _applyTreeEdits: edits selectingNode: nil removedNodes: nil];
}

- (void) _insertNewObjectAtPath: (NSIndexPath *) path {
    id object = [[self newObject] autorelease];
    if (object != nil)
        [self insertObject: object atArrangedObjectIndexPath: path];
}

- (void) _performAdd: (id) sender {
    [self _insertNewObjectAtPath: [NSIndexPath indexPathWithIndex: [[_arrangedRoot childNodes] count]]];
}

- (void) _performAddChild: (id) sender {
    if ([self canAddChild])
        [self _insertNewObjectAtPath: [[self selectionIndexPath]
                indexPathByAddingIndex: [[[[self selectedNodes] firstObject] childNodes] count]]];
}

// The new object takes the place of the selected one, which moves down.
- (void) _performInsert: (id) sender {
    NSIndexPath *selection = [self selectionIndexPath];
    if ([selection length] == 0)
        [self _performAdd: sender];
    else if ([self canInsert])
        [self _insertNewObjectAtPath: selection];
}

- (void) _performInsertChild: (id) sender {
    if ([self canInsertChild])
        [self _insertNewObjectAtPath: [[self selectionIndexPath] indexPathByAddingIndex: 0]];
}

- (void) _performRemove: (id) sender {
    if ([self canRemove])
        [self removeObjectsAtArrangedObjectIndexPaths: [self selectionIndexPaths]];
}

// The documentation of these actions says that their result is deferred until the next pass of the run loop, as for -add:.
- (void) addChild: (id) sender {
    if ([self canAddChild])
        [self performSelector: @selector(_performAddChild:) withObject: sender afterDelay: 0.0];
}

- (void) insert: (id) sender {
    if ([self canInsert])
        [self performSelector: @selector(_performInsert:) withObject: sender afterDelay: 0.0];
}

- (void) insertChild: (id) sender {
    if ([self canInsertChild])
        [self performSelector: @selector(_performInsertChild:) withObject: sender afterDelay: 0.0];
}

- (void) remove: (id) sender {
    if ([self canRemove])
        [self performSelector: @selector(_performRemove:) withObject: sender afterDelay: 0.0];
}

- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    SEL action = item != nil ? [item action] : NULL;
    if (sel_isEqual(action, @selector(addChild:)))
        return [self canAddChild];
    if (sel_isEqual(action, @selector(insert:)))
        return [self canInsert];
    if (sel_isEqual(action, @selector(insertChild:)))
        return [self canInsertChild];
    return [super validateUserInterfaceItem: item];
}

@end
