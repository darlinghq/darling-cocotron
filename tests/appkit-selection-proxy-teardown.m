// Test that NSControllerSelectionProxy detaches cleanly when its controller
// deallocates: tracked (object, keyPath) KVO observations are removed without
// querying -[controller selectedObjects], and a proxy retained past
// controller deallocation neither receives stale KVO nor dereferences a freed
// controller when released.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface SelectionObserver : NSObject {
@public
    int count;
}
@end

@implementation SelectionObserver
- (void) observeValueForKeyPath: (NSString *) keyPath
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    count++;
}
@end

@interface TeardownItem : NSObject {
    NSString *_name;
    NSArray *_children;
    int _childrenAccessCount;
}
- (id) initWithName: (NSString *) name children: (NSArray *) children;
- (NSString *) name;
- (void) setName: (NSString *) name;
- (NSArray *) children;
- (int) childrenAccessCount;
- (void) resetChildrenAccessCount;
@end

@implementation TeardownItem
- (id) initWithName: (NSString *) name children: (NSArray *) children {
    if ((self = [super init])) {
        _name = [name copy];
        _children = [children retain];
    }
    return self;
}

- (void) dealloc {
    [_name release];
    [_children release];
    [super dealloc];
}

- (NSString *) name {
    return _name;
}

- (void) setName: (NSString *) name {
    if (_name != name) {
        [_name release];
        _name = [name copy];
    }
}

- (NSArray *) children {
    _childrenAccessCount++;
    return _children;
}

- (int) childrenAccessCount {
    return _childrenAccessCount;
}

- (void) resetChildrenAccessCount {
    _childrenAccessCount = 0;
}
@end

static void testArrayControllerSelectionProxyTeardown(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    TeardownItem *item = [[TeardownItem alloc] initWithName: @"initial" children: nil];
    SelectionObserver *obsBefore = [[SelectionObserver alloc] init];
    SelectionObserver *obsAfter = [[SelectionObserver alloc] init];
    id proxy = nil;

    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
    NSMutableArray *content = [NSMutableArray arrayWithObject: item];
    NSArrayController *ac = [[NSArrayController alloc] initWithContent: content];
    CHECK([ac setSelectionIndex: 0]);

    proxy = [[ac selection] retain];
    [proxy addObserver: obsBefore forKeyPath: @"name" options: 0 context: NULL];
    [proxy addObserver: obsAfter forKeyPath: @"name" options: 0 context: NULL];

    CHECK([[proxy valueForKey: @"name"] isEqualToString: @"initial"]);
    CHECK([item observationInfo] != nil);

    // Removing an observer before controller teardown must work and stop notifying it.
    [proxy removeObserver: obsBefore forKeyPath: @"name"];
    [item setName: @"mid"];
    CHECK(obsBefore->count == 0);
    CHECK(obsAfter->count > 0);
    obsAfter->count = 0;

    // Release the controller while the caller still retains its selection proxy.
    [ac release];
    [inner release];

    // _detachController must unregister KVO immediately on controller dealloc,
    // not wait until the proxy itself is released.
    CHECK([item observationInfo] == nil);

    // Mutating the previously selected item must not reach a detached proxy or
    // its remaining observer, and removing that observer afterward must be safe.
    [item setName: @"updated"];
    CHECK(obsAfter->count == 0);
    [proxy removeObserver: obsAfter forKeyPath: @"name"];

    CHECK([proxy valueForKey: @"name"] == NSNoSelectionMarker);
    id countVal = [proxy valueForKey: @"@count"];
    CHECK([countVal isKindOfClass: [NSNumber class]] && [countVal intValue] == 0);
    [proxy setValue: @"ignored" forKey: @"name"];
    CHECK([[item name] isEqualToString: @"updated"]);

    [obsBefore release];
    [obsAfter release];
    [proxy release];
    [item release];
    [pool release];
}

static void testTreeControllerSelectionProxyTeardown(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    TeardownItem *child = [[TeardownItem alloc] initWithName: @"leaf" children: [NSArray array]];
    TeardownItem *rootItem = [[TeardownItem alloc] initWithName: @"root"
                                                       children: [NSArray arrayWithObject: child]];
    id proxy = nil;

    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
    NSTreeController *tc = [[NSTreeController alloc] initWithContent: [NSMutableArray arrayWithObject: rootItem]];
    [tc setChildrenKeyPath: @"children"];

    NSUInteger indexes[2] = { 0, 0 };
    NSIndexPath *path = [NSIndexPath indexPathWithIndexes: indexes length: 2];
    CHECK([tc setSelectionIndexPath: path]);

    proxy = [[tc selection] retain];
    CHECK([[proxy valueForKey: @"name"] isEqualToString: @"leaf"]);
    CHECK([child observationInfo] != nil);

    // Reset after initial lazy selection/value resolution, right before teardown.
    [rootItem resetChildrenAccessCount];
    [child resetChildrenAccessCount];

    [tc release];
    [inner release];

    // Teardown must unregister KVO immediately via tracked (object, keyPath) pairs
    // without re-triggering the lazy children getter.
    CHECK([child observationInfo] == nil);
    CHECK([rootItem childrenAccessCount] == 0);
    CHECK([child childrenAccessCount] == 0);

    [child setName: @"updated-leaf"];
    CHECK([proxy valueForKey: @"name"] == NSNoSelectionMarker);

    [proxy release];
    [rootItem release];
    [child release];
    [pool release];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    testArrayControllerSelectionProxyTeardown();
    testTreeControllerSelectionProxyTeardown();

    [pool release];

    if (failures)
        printf("FAIL: %d check(s) failed\n", failures);
    else
        printf("PASS\n");
    return failures ? 1 : 0;
}
