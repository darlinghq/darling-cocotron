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
            (void)[proxy valueForKey: @"UDProxyEphemeralKey"];
            [proxy release];
        }
    }
    return NULL;
}

int main(void) {
    @autoreleasepool {
        NSString *suite = [NSString stringWithFormat: @"org.darlinghq.udproxy-test-%d", (int)getpid()];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName: suite];
        NSUserDefaultsController *controller =
                [[NSUserDefaultsController alloc] initWithDefaults: defaults
                                                     initialValues: @{ @"UDProxyInitKey": @"initVal" }];

        id values = [controller values];

        // 1. nil key guards.
        report([values valueForKey: nil] == nil, "valueForKey:nil returns nil");
        [values setValue: @"ignored" forKey: nil];
        report(YES, "setValue:forKey:nil does not crash");

        // 2. initialValues fallback & stability across unrelated notifications.
        report([[values valueForKey: @"UDProxyInitKey"] isEqualToString: @"initVal"],
               "valueForKey: falls back to initialValues");
        report(![controller hasUnappliedChanges],
               "reading initialValues-backed key does not mark hasUnappliedChanges");

        UDKVOObserver *initObs = [[UDKVOObserver alloc] init];
        [values addObserver: initObs forKeyPath: @"UDProxyInitKey" options: 0 context: NULL];
        [defaults setObject: @"other-val-0123456789" forKey: @"UDProxyUnrelatedKey"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                            object: defaults];
        report(initObs->count == 0,
               "unrelated defaults notification does not fire KVO for initialValues-backed key");
        report([[values valueForKey: @"UDProxyInitKey"] isEqualToString: @"initVal"],
               "initialValues-backed key keeps initial value after unrelated notification");
        [values removeObserver: initObs forKeyPath: @"UDProxyInitKey"];
        [initObs release];

        // 3. setValue:forKey: and setValue:nil forKey: with appliesImmediately == YES.
        [values setValue: @"hello-world-heap-string-0123456789" forKey: @"UDProxyNilKey"];
        report([[defaults objectForKey: @"UDProxyNilKey"] isEqualToString: @"hello-world-heap-string-0123456789"],
               "setValue:forKey: writes to defaults when appliesImmediately is YES");

        BOOL threw = NO;
        @try {
            [values setValue: nil forKey: @"UDProxyNilKey"];
        } @catch (NSException *ex) {
            (void)ex;
            threw = YES;
        }
        report(!threw && [defaults objectForKey: @"UDProxyNilKey"] == nil && [values valueForKey: @"UDProxyNilKey"] == nil,
               "setValue:nil forKey: removes key without throwing");

        // 4. External removal from defaults updates cached proxy and fires exactly one KVO notification.
        [defaults setObject: @"initial-external-heap-string-012345" forKey: @"UDProxyRemovedKey"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                            object: defaults];
        report([[values valueForKey: @"UDProxyRemovedKey"] isEqualToString: @"initial-external-heap-string-012345"],
               "proxy caches value after external defaults change");

        UDKVOObserver *obs = [[UDKVOObserver alloc] init];
        [values addObserver: obs forKeyPath: @"UDProxyRemovedKey" options: 0 context: NULL];
        [defaults removeObjectForKey: @"UDProxyRemovedKey"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                            object: defaults];
        report(obs->count == 1, "removing key from defaults notifies KVO observer exactly once");
        report([values valueForKey: @"UDProxyRemovedKey"] == nil,
               "removing key from defaults evicts cached value from proxy");
        [values removeObserver: obs forKeyPath: @"UDProxyRemovedKey"];
        [obs release];

        // 5. appliesImmediately == NO: deferred setValue:nil, hasUnappliedChanges, save, revert.
        [controller setAppliesImmediately: NO];
        [defaults setObject: @"persisted-val-0123456789" forKey: @"UDProxyDeferredKey"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                            object: defaults];
        [values setValue: nil forKey: @"UDProxyDeferredKey"];
        report([values valueForKey: @"UDProxyDeferredKey"] == nil,
               "appliesImmediately=NO setValue:nil returns nil before save");
        report([[defaults objectForKey: @"UDProxyDeferredKey"] isEqualToString: @"persisted-val-0123456789"],
               "appliesImmediately=NO setValue:nil does not mutate defaults before save");
        report([controller hasUnappliedChanges],
               "appliesImmediately=NO setValue:nil reports hasUnappliedChanges");
        [controller save: nil];
        report([defaults objectForKey: @"UDProxyDeferredKey"] == nil && ![controller hasUnappliedChanges],
               "save: removes pending nil key from defaults and clears hasUnappliedChanges");

        [defaults setObject: @"before-revert-0123456789" forKey: @"UDProxyDeferredKey"];
        [values setValue: @"unapplied-edit-0123456789" forKey: @"UDProxyDeferredKey"];
        report([controller hasUnappliedChanges], "unapplied edit sets hasUnappliedChanges");
        [controller revert: nil];
        report([[values valueForKey: @"UDProxyDeferredKey"] isEqualToString: @"before-revert-0123456789"] &&
               ![controller hasUnappliedChanges],
               "revert: restores defaults value and clears hasUnappliedChanges");

        // An edit not yet applied, of a key the defaults do not hold, outlives another key's change.
        [values setValue: @"pending-edit-0123456789" forKey: @"UDProxyPendingKey"];
        [defaults setObject: @"changed-0123456789" forKey: @"UDProxyUnrelatedKey"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification
                                                            object: defaults];
        report([[values valueForKey: @"UDProxyPendingKey"] isEqualToString: @"pending-edit-0123456789"] &&
               [controller hasUnappliedChanges],
               "appliesImmediately=NO keeps a pending edit across an unrelated defaults change");
        [controller revert: nil];
        [controller setAppliesImmediately: YES];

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
        report(YES, "concurrent controller dealloc with retained proxies completes safely");

        [controller release];
        [defaults removePersistentDomainForName: suite];
        [defaults release];
    }
    return fail;
}
