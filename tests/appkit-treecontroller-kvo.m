// Copyright (C) 2026 Lubos Dolezel
//
// Key-value observing of NSTreeController:
//  - the controller posts the changes of its selection, arrangement and flag
//    keys itself (+automaticallyNotifiesObserversForKey: is NO), so observing
//    them leaves the controller's class alone and Foundation has no
//    -set<Key>: method to warn about (-setSelectionIndexPaths: returns BOOL);
//    selectedNodes, childrenKeyPath, countKeyPath, leafKeyPath and editable
//    stay automatic;
//  - each setter posts once when it changes the value, and the flag and sort
//    descriptor setters post nothing when the value stays the same;
//  - the selected objects of a selection change post once.
// Black-box observation: the +automaticallyNotifiesObserversForKey: values,
// the unchanged class and the change counts are from macOS 26.1 (arm64). On
// macOS, setting the same selection index paths again also posts once; this
// controller posts nothing for them (not asserted here).
#import <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Counter : NSObject {
@public
    int count;
}
@end

@implementation Counter
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    count++;
}
@end

static NSTreeController *newController(void) {
    NSMutableArray *content = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        NSMutableDictionary *parent = [NSMutableDictionary dictionaryWithObject: [NSString stringWithFormat: @"p%d", i] forKey: @"name"];
        NSMutableArray *kids = [NSMutableArray array];
        for (int j = 0; j < 2; j++)
            [kids addObject: [NSMutableDictionary dictionaryWithObjectsAndKeys: [NSString stringWithFormat: @"p%dc%d", i, j], @"name",
                                                                              [NSMutableArray array], @"children", nil]];
        [parent setObject: kids forKey: @"children"];
        [content addObject: parent];
    }
    NSTreeController *controller = [[NSTreeController alloc] initWithContent: content];
    [controller setChildrenKeyPath: @"children"];
    return controller;
}

// Observes key, runs change and then same (when given), and checks the notification counts and the class
static void expectNotifications(NSString *key, int expectChange, int expectSame,
                                void (^change)(NSTreeController *controller), void (^same)(NSTreeController *controller)) {
    NSTreeController *controller = newController();
    Class before = object_getClass(controller);
    Counter *counter = [[Counter alloc] init];

    [controller addObserver: counter forKeyPath: key options: 0 context: NULL];
    BOOL swizzled = object_getClass(controller) != before;
    change(controller);
    int changed = counter->count;
    counter->count = 0;
    if (same)
        same(controller);
    int unchanged = counter->count;
    [controller removeObserver: counter forKeyPath: key];

    if (changed != expectChange || (same && unchanged != expectSame)) {
        printf("FAIL: %s: %d notifications for a change (expected %d), %d for the same value (expected %d)\n",
               [key UTF8String], changed, expectChange, unchanged, expectSame);
        failures++;
    }
    BOOL automatic = [[controller class] automaticallyNotifiesObserversForKey: key];
    if (swizzled != automatic) {
        printf("FAIL: %s: class changed %d, automatic notification %d\n", [key UTF8String], swizzled, automatic);
        failures++;
    }
    [counter release];
    [controller release];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        const char *manual[] = { "content", "selectionIndexPaths", "selectionIndexPath", "selectedObjects", "arrangedObjects",
                                 "sortDescriptors", "avoidsEmptySelection", "preservesSelection", "selectsInsertedObjects",
                                 "selection", "canInsert", "canInsertChild", "canAddChild", "canRemove", "objectClass" };
        for (size_t i = 0; i < sizeof(manual) / sizeof(manual[0]); i++) {
            NSString *key = [NSString stringWithUTF8String: manual[i]];
            if ([NSTreeController automaticallyNotifiesObserversForKey: key]) {
                printf("FAIL: NSTreeController notifies %s automatically\n", manual[i]);
                failures++;
            }
        }
        const char *automatic[] = { "selectedNodes", "childrenKeyPath", "countKeyPath", "leafKeyPath", "editable" };
        for (size_t i = 0; i < sizeof(automatic) / sizeof(automatic[0]); i++) {
            NSString *key = [NSString stringWithUTF8String: automatic[i]];
            if (![NSTreeController automaticallyNotifiesObserversForKey: key]) {
                printf("FAIL: NSTreeController does not notify %s automatically\n", automatic[i]);
                failures++;
            }
        }

        NSIndexPath *one = [NSIndexPath indexPathWithIndex: 1];
        expectNotifications(@"selectionIndexPaths", 1, -1,
            ^(NSTreeController *c) { CHECK([c setSelectionIndexPaths: [NSArray arrayWithObject: one]]); }, nil);
        expectNotifications(@"selectionIndexPath", 1, -1,
            ^(NSTreeController *c) { CHECK([c setSelectionIndexPath: one]); }, nil);
        expectNotifications(@"selectedObjects", 1, -1,
            ^(NSTreeController *c) { [c setSelectionIndexPaths: [NSArray arrayWithObject: one]]; }, nil);
        expectNotifications(@"arrangedObjects", 1, 0,
            ^(NSTreeController *c) { [c rearrangeObjects]; }, nil);
        NSSortDescriptor *descending = [NSSortDescriptor sortDescriptorWithKey: @"name" ascending: NO];
        expectNotifications(@"sortDescriptors", 1, 0,
            ^(NSTreeController *c) { [c setSortDescriptors: [NSArray arrayWithObject: descending]]; },
            ^(NSTreeController *c) { [c setSortDescriptors: [NSArray arrayWithArray: [c sortDescriptors]]]; });
        expectNotifications(@"avoidsEmptySelection", 1, 0,
            ^(NSTreeController *c) { [c setAvoidsEmptySelection: ![c avoidsEmptySelection]]; },
            ^(NSTreeController *c) { [c setAvoidsEmptySelection: [c avoidsEmptySelection]]; });
        expectNotifications(@"preservesSelection", 1, 0,
            ^(NSTreeController *c) { [c setPreservesSelection: ![c preservesSelection]]; },
            ^(NSTreeController *c) { [c setPreservesSelection: [c preservesSelection]]; });
        expectNotifications(@"selectsInsertedObjects", 1, 0,
            ^(NSTreeController *c) { [c setSelectsInsertedObjects: ![c selectsInsertedObjects]]; },
            ^(NSTreeController *c) { [c setSelectsInsertedObjects: [c selectsInsertedObjects]]; });
        expectNotifications(@"content", 1, -1,
            ^(NSTreeController *c) { [c setContent: [NSMutableArray array]]; }, nil);
        expectNotifications(@"childrenKeyPath", 1, 1,
            ^(NSTreeController *c) { [c setChildrenKeyPath: @"kids"]; },
            ^(NSTreeController *c) { [c setChildrenKeyPath: [c childrenKeyPath]]; });

        // Sorting rearranges the tree
        NSTreeController *controller = newController();
        [controller setSortDescriptors: [NSArray arrayWithObject: descending]];
        NSArray *top = [(NSTreeNode *) [controller arrangedObjects] childNodes];
        CHECK([top count] == 3);
        CHECK([[[[top objectAtIndex: 0] representedObject] objectForKey: @"name"] isEqual: @"p2"]);
        [controller release];

        // Releasing a controller whose selection is observed removes the selection proxy's
        // observers from the selected objects: a later change of the object reaches nobody
        controller = newController();
        [controller setSelectionIndexPaths: [NSArray arrayWithObject: [NSIndexPath indexPathWithIndex: 1]]];
        id selected = [[[controller selectedObjects] objectAtIndex: 0] retain];
        Counter *selectionObserver = [[Counter alloc] init];
        [[controller selection] addObserver: selectionObserver forKeyPath: @"name" options: 0 context: NULL];
        CHECK([selected observationInfo] != nil);
        [selected setValue: @"renamed" forKey: @"name"];
        int seen = selectionObserver->count;
        [controller release];
        [selected setValue: @"renamed again" forKey: @"name"];
        CHECK(selectionObserver->count == seen);
        [selected release];
        [selectionObserver release];
    }

    if (failures)
        printf("FAIL: %d check(s) failed\n", failures);
    else
        printf("PASS\n");
    return failures ? 1 : 0;
}
