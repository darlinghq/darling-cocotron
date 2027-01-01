// Regression test for NSUserDefaultsControllerProxy thread safety,
// invalidation on controller dealloc, nil value clearing, appliesImmediately == NO,
// initialValues stability, and key removal.
//   clang -fno-objc-arc -framework AppKit -framework Foundation \
//         -o /tmp/appkit-user-defaults-controller-thread-safety \
//         tests/appkit-user-defaults-controller-thread-safety.m
// Exits non-zero on failure.

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

static int fail;

static void report(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        fail = 1;
}

static int ephemeralBad;

typedef struct {
    NSUserDefaults *defaults;
    NSUserDefaultsController *controller;
    int tid;
    int iterations;
    NSUserDefaultsController *sharedOut;
} WorkerArgs;

@interface UDKVOObserver : NSObject {
@public
    int count;
    BOOL reentrantRead;
    NSUInteger lastLength;
}
@end

@implementation UDKVOObserver
- (void) observeValueForKeyPath: (NSString *) keyPath
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    (void)change; (void)context;
    __sync_fetch_and_add(&count, 1);
    if (reentrantRead) {
        id v = [object valueForKey: keyPath];
        if ([v isKindOfClass: [NSString class]])
            lastLength = [v length];
    }
}
@end

// Defaults that hold their values in memory and post nothing, so that the test
// alone decides when the proxy hears of a change.
@interface FakeDefaults : NSUserDefaults {
@public
    NSMutableDictionary *values;
    // Where set, what dictionaryRepresentation gives instead of values.
    NSDictionary *representation;
    BOOL notifyBeforeStoring;
    // While this key is read, its value becomes next (nil removes it) and the
    // change is announced; the read still gives the earlier value.
    NSString *changeWhileReading;
    id next;
}
@end

static void changed(NSUserDefaults *defaults) {
    [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                        object: defaults];
}

@implementation FakeDefaults
- (id) init {
    if ((self = [super init]) != nil)
        values = [NSMutableDictionary new];
    return self;
}
- (void) dealloc {
    [values release];
    [representation release];
    [super dealloc];
}
- (id) objectForKey: (NSString *) key {
    id value = [[[values objectForKey: key] retain] autorelease];
    if ([key isEqual: changeWhileReading]) {
        changeWhileReading = nil;
        if (next != nil)
            [values setObject: next forKey: key];
        else
            [values removeObjectForKey: key];
        changed(self);
    }
    return value;
}
- (NSDictionary *) dictionaryRepresentation {
    return [[(representation != nil ? representation : values) copy] autorelease];
}
- (void) setObject: (id) value forKey: (NSString *) key {
    if (notifyBeforeStoring) {
        notifyBeforeStoring = NO;
        changed(self);
    }
    if (value != nil)
        [values setObject: value forKey: key];
    else
        [values removeObjectForKey: key];
}
- (void) removeObjectForKey: (NSString *) key {
    [self setObject: nil forKey: key];
}
@end

// Edits another key while the first change it hears of is being delivered.
@interface EditingObserver : NSObject {
@public
    id proxy;
    int count;
}
@end

@implementation EditingObserver
- (void) observeValueForKeyPath: (NSString *) keyPath
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    (void)keyPath; (void)object; (void)change; (void)context;
    if (count++ == 0)
        [proxy setValue: @"edit" forKey: @"Other"];
}
@end

static void testSearchOrder(void) {
    FakeDefaults *defaults = [FakeDefaults new];
    [defaults->values setObject: @"argument" forKey: @"Overridden"];
    [defaults->values setObject: @"global" forKey: @"Global"];
    defaults->representation = [@{ @"Overridden": @"stored" } retain];
    NSUserDefaultsController *controller =
            [[NSUserDefaultsController alloc] initWithDefaults: defaults initialValues: nil];
    id proxy = [controller values];
    [proxy valueForKey: @"Overridden"];
    [proxy valueForKey: @"Global"];
    UDKVOObserver *observer = [UDKVOObserver new];
    [proxy addObserver: observer forKeyPath: @"Overridden" options: 0 context: NULL];
    [proxy addObserver: observer forKeyPath: @"Global" options: 0 context: NULL];
    changed(defaults);
    report(observer->count == 0 &&
           [[proxy valueForKey: @"Overridden"] isEqual: @"argument"] &&
           [[proxy valueForKey: @"Global"] isEqual: @"global"],
           "an update reads values in the order of objectForKey:");
    [proxy removeObserver: observer forKeyPath: @"Overridden"];
    [proxy removeObserver: observer forKeyPath: @"Global"];
    [observer release];
    [controller release];
    [defaults release];
}

static void testEditDuringUpdate(void) {
    FakeDefaults *defaults = [FakeDefaults new];
    [defaults->values setObject: @"old" forKey: @"First"];
    [defaults->values setObject: @"old" forKey: @"Second"];
    NSUserDefaultsController *controller =
            [[NSUserDefaultsController alloc] initWithDefaults: defaults initialValues: nil];
    id proxy = [controller values];
    [proxy valueForKey: @"First"];
    [proxy valueForKey: @"Second"];
    EditingObserver *observer = [EditingObserver new];
    observer->proxy = proxy;
    [proxy addObserver: observer forKeyPath: @"First" options: 0 context: NULL];
    [proxy addObserver: observer forKeyPath: @"Second" options: 0 context: NULL];
    [defaults->values setObject: @"new" forKey: @"First"];
    [defaults->values setObject: @"new" forKey: @"Second"];
    changed(defaults);
    report([[proxy valueForKey: @"First"] isEqual: @"new"] &&
           [[proxy valueForKey: @"Second"] isEqual: @"new"],
           "an edit during an update leaves no key stale");
    [proxy removeObserver: observer forKeyPath: @"First"];
    [proxy removeObserver: observer forKeyPath: @"Second"];
    [observer release];
    [controller release];
    [defaults release];
}

static void testUpdateDuringWrite(void) {
    FakeDefaults *defaults = [FakeDefaults new];
    [defaults->values setObject: @"old" forKey: @"Written"];
    NSUserDefaultsController *controller =
            [[NSUserDefaultsController alloc] initWithDefaults: defaults initialValues: nil];
    id proxy = [controller values];
    [proxy valueForKey: @"Written"];
    UDKVOObserver *observer = [UDKVOObserver new];
    [proxy addObserver: observer forKeyPath: @"Written" options: 0 context: NULL];
    defaults->notifyBeforeStoring = YES;
    [proxy setValue: @"new" forKey: @"Written"];
    report(observer->count == 1 && [[proxy valueForKey: @"Written"] isEqual: @"new"],
           "an update during a write does not put the old value back");
    [proxy removeObserver: observer forKeyPath: @"Written"];
    [observer release];
    [controller release];
    [defaults release];
}

static void testChangeWhileReading(void) {
    FakeDefaults *defaults = [FakeDefaults new];
    [defaults->values setObject: @"B" forKey: @"Flipped"];
    NSUserDefaultsController *controller =
            [[NSUserDefaultsController alloc] initWithDefaults: defaults initialValues: nil];
    id proxy = [controller values];
    [proxy valueForKey: @"Flipped"];
    [defaults->values setObject: @"A" forKey: @"Flipped"];
    defaults->changeWhileReading = @"Flipped";
    defaults->next = @"B";
    changed(defaults);
    report([[proxy valueForKey: @"Flipped"] isEqual: @"B"],
           "a value read before a later change is not stored");

    [defaults->values setObject: @"gone" forKey: @"Removed"];
    defaults->changeWhileReading = @"Removed";
    defaults->next = nil;
    [proxy valueForKey: @"Removed"];
    report([proxy valueForKey: @"Removed"] == nil,
           "a value removed while valueForKey: read it is not cached");
    [controller release];
    [defaults release];
}

static void testUnsavedEdits(void) {
    FakeDefaults *defaults = [FakeDefaults new];
    [defaults->values setObject: @"stored" forKey: @"Edited"];
    [defaults->values setObject: @"stored" forKey: @"Deleted"];
    NSUserDefaultsController *controller =
            [[NSUserDefaultsController alloc] initWithDefaults: defaults initialValues: nil];
    [controller setAppliesImmediately: NO];
    id proxy = [controller values];
    [proxy setValue: @"edit" forKey: @"Edited"];
    [proxy setValue: nil forKey: @"Deleted"];
    [defaults->values setObject: @"elsewhere" forKey: @"Edited"];
    [defaults->values setObject: @"elsewhere" forKey: @"Deleted"];
    changed(defaults);
    report([[proxy valueForKey: @"Edited"] isEqual: @"edit"] &&
           [proxy valueForKey: @"Deleted"] == nil && [controller hasUnappliedChanges],
           "unsaved edits survive a change of the defaults");
    [controller revert: nil];
    changed(defaults);
    report([[proxy valueForKey: @"Edited"] isEqual: @"elsewhere"] &&
           [[proxy valueForKey: @"Deleted"] isEqual: @"elsewhere"],
           "revert: ends the unsaved edits");
    [controller release];
    [defaults release];
}

static void *defaultsWorker(void *ctx) {
    WorkerArgs *args = (WorkerArgs *)ctx;
    args->sharedOut = [NSUserDefaultsController sharedUserDefaultsController];
    for (int i = 0; i < args->iterations; i++) {
        @autoreleasepool {
            NSString *key = [NSString stringWithFormat: @"UDProxyStressKey%d", i % 6];
            // Long non-tagged heap string so concurrent UAF crashes immediately.
            NSString *val = [NSString stringWithFormat: @"stress-heap-value-thread-%d-iter-%d-padding-0123456789abcdef",
                                                        args->tid, i];
            if ((i % 13) == 0) {
                [args->defaults removeObjectForKey: key];
            } else {
                [args->defaults setObject: val forKey: key];
            }
            [[NSNotificationCenter defaultCenter]
                    postNotificationName: NSUserDefaultsDidChangeNotification
                                  object: args->defaults];
            id readBack = [[args->controller values] valueForKey: key];
            if ([readBack isKindOfClass: [NSString class]] && [readBack length] == 0)
                __sync_or_and_fetch(&fail, 1);
            if ((i & 7) == 0)
                [[args->controller values] setValue: val forKey: key];
            else if ((i & 15) == 5)
                [[args->controller values] setValue: nil forKey: key];
        }
    }
    return NULL;
}

static void *ephemeralWorker(void *ctx) {
    NSUserDefaults *defaults = (NSUserDefaults *)ctx;
    for (int i = 0; i < 60; i++) {
        @autoreleasepool {
            NSUserDefaultsController *c =
                    [[NSUserDefaultsController alloc] initWithDefaults: defaults initialValues: nil];
            id proxy = [[c values] retain];
            [proxy valueForKey: @"UDProxyEphemeralKey"];
            [c release];
            [[NSNotificationCenter defaultCenter]
                    postNotificationName: NSUserDefaultsDidChangeNotification
                                  object: defaults];
            if ([proxy valueForKey: @"UDProxyEphemeralKey"] != nil)
                __sync_or_and_fetch(&ephemeralBad, 1);
            [proxy release];
        }
    }
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        NSString *suite = [NSString stringWithFormat: @"org.darlinghq.udproxy-test-%d", (int)getpid()];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName: suite];
        testSearchOrder();
        testEditDuringUpdate();
        testUpdateDuringWrite();
        testChangeWhileReading();
        testUnsavedEdits();

        // Sections 1 to 5 use defaults that post nothing on their own.
        FakeDefaults *fake = [FakeDefaults new];
        NSUserDefaultsController *controller =
                [[NSUserDefaultsController alloc] initWithDefaults: fake
                                                     initialValues: @{ @"UDProxyInitKey": @"initVal" }];

        id values = [controller values];

        // 1. nil key guards.
        report([values valueForKey: nil] == nil, "valueForKey:nil returns nil");
        [values setValue: @"ignored" forKey: nil];
        report([fake->values count] == 0 && ![controller hasUnappliedChanges],
               "setValue: with a nil key changes nothing");

        // 2. initialValues fallback & stability across unrelated notifications.
        report([[values valueForKey: @"UDProxyInitKey"] isEqualToString: @"initVal"],
               "valueForKey: falls back to initialValues");
        report(![controller hasUnappliedChanges],
               "reading initialValues-backed key does not mark hasUnappliedChanges");

        UDKVOObserver *initObs = [[UDKVOObserver alloc] init];
        [values addObserver: initObs forKeyPath: @"UDProxyInitKey" options: 0 context: NULL];
        [fake setObject: @"other-val-0123456789" forKey: @"UDProxyUnrelatedKey"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                            object: fake];
        report(initObs->count == 0,
               "unrelated defaults notification does not fire KVO for initialValues-backed key");
        report([[values valueForKey: @"UDProxyInitKey"] isEqualToString: @"initVal"],
               "initialValues-backed key keeps initial value after unrelated notification");
        [values removeObserver: initObs forKeyPath: @"UDProxyInitKey"];
        [initObs release];

        // 3. setValue:forKey: and setValue:nil forKey: with appliesImmediately == YES.
        [values setValue: @"hello-world-heap-string-0123456789" forKey: @"UDProxyNilKey"];
        report([[fake objectForKey: @"UDProxyNilKey"] isEqualToString: @"hello-world-heap-string-0123456789"],
               "setValue:forKey: writes to defaults when appliesImmediately is YES");

        BOOL threw = NO;
        @try {
            [values setValue: nil forKey: @"UDProxyNilKey"];
        } @catch (NSException *ex) {
            (void)ex;
            threw = YES;
        }
        report(!threw && [fake objectForKey: @"UDProxyNilKey"] == nil && [values valueForKey: @"UDProxyNilKey"] == nil,
               "setValue:nil forKey: removes key without throwing");

        // 4. External removal from defaults updates cached proxy and fires exactly one KVO notification.
        [fake setObject: @"initial-external-heap-string-012345" forKey: @"UDProxyRemovedKey"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                            object: fake];
        report([[values valueForKey: @"UDProxyRemovedKey"] isEqualToString: @"initial-external-heap-string-012345"],
               "proxy caches value after external defaults change");

        UDKVOObserver *obs = [[UDKVOObserver alloc] init];
        [values addObserver: obs forKeyPath: @"UDProxyRemovedKey" options: 0 context: NULL];
        [fake removeObjectForKey: @"UDProxyRemovedKey"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                            object: fake];
        report(obs->count == 1, "removing key from defaults notifies KVO observer exactly once");
        report([values valueForKey: @"UDProxyRemovedKey"] == nil,
               "removing key from defaults evicts cached value from proxy");
        [values removeObserver: obs forKeyPath: @"UDProxyRemovedKey"];
        [obs release];

        // 5. appliesImmediately == NO: deferred setValue:nil, hasUnappliedChanges, save, revert.
        [controller setAppliesImmediately: NO];
        [fake setObject: @"persisted-val-0123456789" forKey: @"UDProxyDeferredKey"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                            object: fake];
        [values setValue: nil forKey: @"UDProxyDeferredKey"];
        report([values valueForKey: @"UDProxyDeferredKey"] == nil,
               "appliesImmediately=NO setValue:nil returns nil before save");
        report([[fake objectForKey: @"UDProxyDeferredKey"] isEqualToString: @"persisted-val-0123456789"],
               "appliesImmediately=NO setValue:nil does not mutate defaults before save");
        report([controller hasUnappliedChanges],
               "appliesImmediately=NO setValue:nil reports hasUnappliedChanges");
        [controller save: nil];
        report([fake objectForKey: @"UDProxyDeferredKey"] == nil && ![controller hasUnappliedChanges],
               "save: removes pending nil key from defaults and clears hasUnappliedChanges");

        [fake setObject: @"before-revert-0123456789" forKey: @"UDProxyDeferredKey"];
        [values setValue: @"unapplied-edit-0123456789" forKey: @"UDProxyDeferredKey"];
        report([controller hasUnappliedChanges], "unapplied edit sets hasUnappliedChanges");
        [controller revert: nil];
        report([[values valueForKey: @"UDProxyDeferredKey"] isEqualToString: @"before-revert-0123456789"] &&
               ![controller hasUnappliedChanges],
               "revert: restores defaults value and clears hasUnappliedChanges");
        [controller setAppliesImmediately: YES];

        [controller release];
        [fake release];
        controller = [[NSUserDefaultsController alloc] initWithDefaults: defaults initialValues: nil];
        values = [controller values];

        // 6. Concurrent multi-threaded NSUserDefaultsDidChangeNotification + KVC + re-entrant KVO stress.
        UDKVOObserver *stressObs = [[UDKVOObserver alloc] init];
        stressObs->reentrantRead = YES;
        [values addObserver: stressObs forKeyPath: @"UDProxyStressKey0" options: 0 context: NULL];

        enum { kThreads = 4 };
        pthread_t threads[kThreads];
        WorkerArgs args[kThreads];
        BOOL created[kThreads] = { NO };
        BOOL threadsOK = YES;
        for (int t = 0; t < kThreads; t++) {
            args[t].defaults = defaults;
            args[t].controller = controller;
            args[t].tid = t;
            args[t].iterations = 150;
            args[t].sharedOut = nil;
            if (pthread_create(&threads[t], NULL, defaultsWorker, &args[t]) == 0)
                created[t] = YES;
            else
                threadsOK = NO;
        }
        report(threadsOK, "created 4 concurrent defaults stress threads");
        for (int t = 0; t < kThreads; t++)
            if (created[t])
                pthread_join(threads[t], NULL);
        [values removeObserver: stressObs forKeyPath: @"UDProxyStressKey0"];
        report(stressObs->count > 0, "re-entrant KVO observer fired during stress");
        [stressObs release];

        BOOL sharedSame = (args[0].sharedOut != nil);
        for (int t = 1; t < kThreads; t++)
            if (args[t].sharedOut != args[0].sharedOut)
                sharedSame = NO;
        report(sharedSame, "sharedUserDefaultsController returns identical singleton across threads");

        // Final synchronization pass: proxy must match defaults on every stress key.
        [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                            object: defaults];
        BOOL consistent = YES;
        for (int k = 0; k < 6; k++) {
            NSString *key = [NSString stringWithFormat: @"UDProxyStressKey%d", k];
            id pv = [values valueForKey: key];
            id dv = [defaults objectForKey: key];
            if (pv != dv && !(pv != nil && [pv isEqual: dv]))
                consistent = NO;
        }
        report(consistent, "post-stress proxy values match NSUserDefaults on all keys");

        // 7. Concurrent controller dealloc while retained proxies receive notifications.
        [defaults setObject: @"ephemeral-0123456789" forKey: @"UDProxyEphemeralKey"];
        pthread_t ephThreads[2];
        BOOL ephCreated[2] = {
            pthread_create(&ephThreads[0], NULL, ephemeralWorker, defaults) == 0,
            pthread_create(&ephThreads[1], NULL, ephemeralWorker, defaults) == 0,
        };
        report(ephCreated[0] && ephCreated[1], "created concurrent controller dealloc threads");
        if (ephCreated[0])
            pthread_join(ephThreads[0], NULL);
        if (ephCreated[1])
            pthread_join(ephThreads[1], NULL);
        report(ephemeralBad == 0, "a proxy that outlives its controller gives nil");

        [controller release];
        [defaults removePersistentDomainForName: suite];
        [defaults release];
    }
    return fail;
}
