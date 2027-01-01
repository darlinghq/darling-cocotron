// Test context-aware KVO removal and context propagation on
// NSControllerSelectionProxy, _NSControllerArray, and NSObjectController.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface NSObjectController (TestPrivate)
- (id) _observedKeys;
@end

@interface ControllerItem : NSObject {
    NSString *_name;
}
- (id) initWithName: (NSString *) name;
- (NSString *) name;
- (void) setName: (NSString *) name;
@end

@implementation ControllerItem
- (id) initWithName: (NSString *) name {
    if ((self = [super init])) {
        _name = [name copy];
    }
    return self;
}

- (void) dealloc {
    [_name release];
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
@end

@interface ContextRecorder : NSObject {
@public
    int count;
    int ctxACount;
    int ctxBCount;
    void *lastContext;
    void *ctxA;
    void *ctxB;
}
- (void) reset;
@end

@implementation ContextRecorder
- (void) reset {
    count = 0;
    ctxACount = 0;
    ctxBCount = 0;
    lastContext = NULL;
}

- (void) observeValueForKeyPath: (NSString *) keyPath
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    count++;
    lastContext = context;
    if (ctxA != NULL && context == ctxA)
        ctxACount++;
    if (ctxB != NULL && context == ctxB)
        ctxBCount++;
}
@end

static void testSelectionNestedKeyPathContentChange(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    static int ctx1 = 1;

    ControllerItem *item1 = [[ControllerItem alloc] initWithName: @"one"];
    ControllerItem *item2 = [[ControllerItem alloc] initWithName: @"two"];
    ContextRecorder *rec = [[ContextRecorder alloc] init];

    NSArrayController *ac = [[NSArrayController alloc] initWithContent: [NSMutableArray arrayWithObject: item1]];
    CHECK([ac setSelectionIndex: 0]);

    [ac addObserver: rec forKeyPath: @"selection.name" options: NSKeyValueObservingOptionNew context: &ctx1];
    CHECK([[ac valueForKeyPath: @"selection.name"] isEqualToString: @"one"]);

    // Replacing content triggers _selectionDidChange, which asks Foundation's
    // NSKeyValueNestedProperty to call removeObserver:forKeyPath:context: on NSControllerSelectionProxy.
    BOOL raised = NO;
    @try {
        [ac setContent: [NSMutableArray arrayWithObject: item2]];
    } @catch (NSException *ex) {
        printf("Caught unexpected exception: %s: %s\n", [[ex name] UTF8String], [[ex reason] UTF8String]);
        raised = YES;
    }
    CHECK(!raised);
    CHECK(rec->count > 0);
    CHECK(rec->lastContext == &ctx1);

    [rec reset];
    [item2 setName: @"two-updated"];
    CHECK(rec->count == 1);
    CHECK(rec->lastContext == &ctx1);

    [ac removeObserver: rec forKeyPath: @"selection.name" context: &ctx1];
    [rec reset];
    [item2 setName: @"two-after-remove"];
    CHECK(rec->count == 0);

    [ac release];
    [rec release];
    [item2 release];
    [item1 release];
    [pool release];
}

static void testSelectionProxyContextPropagationAndSelectiveRemoval(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    static int ctxA = 1;
    static int ctxB = 2;

    ControllerItem *item = [[ControllerItem alloc] initWithName: @"init"];
    ContextRecorder *rec = [[ContextRecorder alloc] init];
    rec->ctxA = &ctxA;
    rec->ctxB = &ctxB;

    NSArrayController *ac = [[NSArrayController alloc] initWithContent: [NSMutableArray arrayWithObject: item]];
    CHECK([ac setSelectionIndex: 0]);
    id proxy = [[ac selection] retain];

    [proxy addObserver: rec forKeyPath: @"name" options: 0 context: &ctxA];
    [proxy addObserver: rec forKeyPath: @"name" options: 0 context: &ctxB];

    [rec reset];
    [item setName: @"step1"];
    CHECK(rec->ctxACount == 1);
    CHECK(rec->ctxBCount == 1);

    [proxy removeObserver: rec forKeyPath: @"name" context: &ctxA];
    [rec reset];
    [item setName: @"step2"];
    CHECK(rec->ctxACount == 0);
    CHECK(rec->ctxBCount == 1);

    // Removing the remaining observer after controller teardown must also work safely.
    [ac release];
    [proxy removeObserver: rec forKeyPath: @"name" context: &ctxB];
    [rec reset];
    [item setName: @"step3"];
    CHECK(rec->ctxACount == 0);
    CHECK(rec->ctxBCount == 0);

    [proxy release];
    [rec release];
    [item release];
    [pool release];
}

static void testControllerArrayContextRemoval(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    static int ctxA = 1;
    static int ctxB = 2;
    static int ctxNested = 3;

    ControllerItem *item1 = [[ControllerItem alloc] initWithName: @"arr1"];
    ControllerItem *item2 = [[ControllerItem alloc] initWithName: @"arr2"];
    ContextRecorder *rec = [[ContextRecorder alloc] init];
    rec->ctxA = &ctxA;
    rec->ctxB = &ctxB;

    NSArrayController *ac = [[NSArrayController alloc] initWithContent: [NSMutableArray arrayWithObject: item1]];
    id arranged = [ac arrangedObjects];

    [arranged addObserver: rec forKeyPath: @"name" options: 0 context: &ctxA];
    [arranged addObserver: rec forKeyPath: @"name" options: 0 context: &ctxB];

    [rec reset];
    [arranged removeObserver: rec forKeyPath: @"name" context: &ctxA];
    [item1 setName: @"arr1-next"];
    CHECK(rec->ctxACount == 0);
    CHECK(rec->ctxBCount == 1);

    [arranged removeObserver: rec forKeyPath: @"name" context: &ctxB];
    [rec reset];
    [item1 setName: @"arr1-done"];
    CHECK(rec->ctxBCount == 0);

    // Also test nested KVO over arrangedObjects with content replacement.
    [ac addObserver: rec forKeyPath: @"arrangedObjects.name" options: 0 context: &ctxNested];
    [rec reset];
    [ac setContent: [NSMutableArray arrayWithObject: item2]];
    CHECK(rec->count > 0);
    CHECK(rec->lastContext == &ctxNested);

    [ac removeObserver: rec forKeyPath: @"arrangedObjects.name" context: &ctxNested];
    [rec reset];
    [item2 setName: @"arr2-after"];
    CHECK(rec->count == 0);

    [ac release];
    [rec release];
    [item2 release];
    [item1 release];
    [pool release];
}

static void testObjectControllerObservedKeysBalance(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    static int ctxA = 1;
    static int ctxB = 2;

    ControllerItem *item = [[ControllerItem alloc] initWithName: @"obj"];
    ContextRecorder *rec = [[ContextRecorder alloc] init];
    NSArrayController *ac = [[NSArrayController alloc] initWithContent: [NSMutableArray arrayWithObject: item]];

    [ac addObserver: rec forKeyPath: @"selection.name" options: 0 context: &ctxA];
    CHECK([[ac _observedKeys] countForObject: @"selection.name"] == 1);

    BOOL raisedRange = NO;
    @try {
        [ac removeObserver: rec forKeyPath: @"selection.name" context: &ctxB];
    } @catch (NSException *ex) {
        raisedRange = [[ex name] isEqualToString: NSRangeException];
    }
    CHECK(raisedRange);
    CHECK([[ac _observedKeys] countForObject: @"selection.name"] == 1);

    [ac removeObserver: rec forKeyPath: @"selection.name" context: &ctxA];
    CHECK([[ac _observedKeys] countForObject: @"selection.name"] == 0);

    [ac release];
    [rec release];
    [item release];
    [pool release];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    testSelectionNestedKeyPathContentChange();
    testSelectionProxyContextPropagationAndSelectiveRemoval();
    testControllerArrayContextRemoval();
    testObjectControllerObservedKeysBalance();

    [pool release];

    if (failures)
        printf("FAIL: %d check(s) failed\n", failures);
    else
        printf("PASS: controller proxy removeObserver:forKeyPath:context:\n");
    return failures ? 1 : 0;
}
