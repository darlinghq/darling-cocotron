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
#import <AppKit/NSObjectController.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSIndexPath, NSTreeNode;

@interface NSTreeController : NSObjectController <NSCoding, NSCopying> {
    NSString *_childrenKeyPath;
    NSString *_countKeyPath;
    NSString *_leafKeyPath;
    NSArray *_sortDescriptors;
    NSArray *_selectionIndexPaths;
    NSTreeNode *_arrangedRoot;
    BOOL _avoidsEmptySelection;
    BOOL _preservesSelection;
    BOOL _selectsInsertedObjects;
    BOOL _alwaysUsesMultipleValuesMarker;
    BOOL _mutatingTree;
    NS_LEGACY_IVAR_PAD(_NSTreeControllerReserved, 19)
}

- (NSString *) childrenKeyPath;
- (NSString *) countKeyPath;
- (NSString *) leafKeyPath;
- (NSArray *) sortDescriptors;
- (BOOL) avoidsEmptySelection;
- (BOOL) preservesSelection;
- (BOOL) selectsInsertedObjects;
- (BOOL) alwaysUsesMultipleValuesMarker;

- (void) setChildrenKeyPath: (NSString *) keyPath;
- (void) setCountKeyPath: (NSString *) keyPath;
- (void) setLeafKeyPath: (NSString *) keyPath;
- (void) setSortDescriptors: (NSArray *) descriptors;
- (void) setAvoidsEmptySelection: (BOOL) flag;
- (void) setPreservesSelection: (BOOL) flag;
- (void) setSelectsInsertedObjects: (BOOL) flag;
- (void) setAlwaysUsesMultipleValuesMarker: (BOOL) flag;

// A proxy root node: its childNodes are NSTreeNodes for the content objects.
- (id) arrangedObjects;
- (void) rearrangeObjects;

- (NSArray *) selectedObjects;
- (NSArray *) selectedNodes;
- (NSIndexPath *) selectionIndexPath;
- (NSArray *) selectionIndexPaths;
- (BOOL) setSelectionIndexPath: (NSIndexPath *) indexPath;
- (BOOL) setSelectionIndexPaths: (NSArray *) indexPaths;
- (BOOL) addSelectionIndexPaths: (NSArray *) indexPaths;
- (BOOL) removeSelectionIndexPaths: (NSArray *) indexPaths;

- (nullable NSString *) childrenKeyPathForNode: (NSTreeNode *) node;
- (nullable NSString *) countKeyPathForNode: (NSTreeNode *) node;
- (nullable NSString *) leafKeyPathForNode: (NSTreeNode *) node;
@property(readonly) BOOL canAddChild;
@property(readonly) BOOL canInsert;
@property(readonly) BOOL canInsertChild;
- (IBAction) addChild: (nullable id) sender;
- (IBAction) insert: (nullable id) sender;
- (IBAction) insertChild: (nullable id) sender;
- (void) insertObject: (id) object atArrangedObjectIndexPath: (NSIndexPath *) indexPath;
- (void) insertObjects: (NSArray *) objects atArrangedObjectIndexPaths: (NSArray<NSIndexPath *> *) indexPaths;
- (void) removeObjectAtArrangedObjectIndexPath: (NSIndexPath *) indexPath;
- (void) removeObjectsAtArrangedObjectIndexPaths: (NSArray<NSIndexPath *> *) indexPaths;
- (void) moveNode: (NSTreeNode *) node toIndexPath: (NSIndexPath *) indexPath;
- (void) moveNodes: (NSArray<NSTreeNode *> *) nodes toIndexPath: (NSIndexPath *) indexPath;

@end
