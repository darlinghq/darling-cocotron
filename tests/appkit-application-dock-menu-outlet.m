// NSApplication accepts the Interface Builder dockMenu outlet through KVC
// without exposing a public dockMenu property, retains the connected menu,
// updates storage before releasing the old menu, and notifies KVO observers.
// Link with the candidate AppKit, without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

static void expect(BOOL cond, const char *what) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

@interface TrackedDockMenu : NSMenu {
    int *_deallocCount;
    NSApplication *_probeApp;
    id *_seenDuringDealloc;
}
- (instancetype) initWithTitle: (NSString *) title
                  deallocCount: (int *) count
                      probeApp: (NSApplication *) app
             seenDuringDealloc: (id *) seenOut;
@end

@implementation TrackedDockMenu

- (instancetype) initWithTitle: (NSString *) title
                  deallocCount: (int *) count
                      probeApp: (NSApplication *) app
             seenDuringDealloc: (id *) seenOut
{
    self = [super initWithTitle: title];
    if (self != nil) {
        _deallocCount = count;
        _probeApp = app;
        _seenDuringDealloc = seenOut;
    }
    return self;
}

- (void) dealloc {
    if (_deallocCount != NULL) {
        (*_deallocCount)++;
    }
    if (_probeApp != nil && _seenDuringDealloc != NULL) {
        *_seenDuringDealloc = [_probeApp valueForKey: @"dockMenu"];
    }
    [super dealloc];
}

@end

@interface DockMenuObserver : NSObject {
    int _count;
    id _lastOld;
    id _lastNew;
}
- (int) count;
- (id) lastOld;
- (id) lastNew;
@end

@implementation DockMenuObserver

- (void) dealloc {
    [_lastOld release];
    [_lastNew release];
    [super dealloc];
}

- (void) observeValueForKeyPath: (NSString *) keyPath
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    (void) object;
    (void) context;
    if ([keyPath isEqualToString: @"dockMenu"]) {
        _count++;
        id oldVal = [change objectForKey: NSKeyValueChangeOldKey];
        id newVal = [change objectForKey: NSKeyValueChangeNewKey];
        [oldVal retain];
        [_lastOld release];
        _lastOld = oldVal;
        [newVal retain];
        [_lastNew release];
        _lastNew = newVal;
    }
}

- (int) count { return _count; }
- (id) lastOld { return _lastOld; }
- (id) lastNew { return _lastNew; }

@end

int main(void) {
    @autoreleasepool {
        setenv("SCDontUseServer", "1", 1);
        NSApplication *app = [NSApplication sharedApplication];

        expect(![app respondsToSelector: NSSelectorFromString(@"dockMenu")],
               "NSApplication does not expose public dockMenu selector");
        expect(![app respondsToSelector: NSSelectorFromString(@"setDockMenu:")],
               "NSApplication does not expose public setDockMenu: selector");

        BOOL threw = NO;
        id initial = nil;
        @try {
            initial = [app valueForKey: @"dockMenu"];
        } @catch (NSException *exc) {
            (void) exc;
            threw = YES;
        }
        expect(!threw, "initial valueForKey:@\"dockMenu\" does not raise");
        expect(initial == nil, "initial dockMenu is nil");

        int dealloc1 = 0;
        id seenDuringDealloc1 = (id)(uintptr_t) 1;
        TrackedDockMenu *menu1 = [[TrackedDockMenu alloc] initWithTitle: @"Dock1"
                                                           deallocCount: &dealloc1
                                                               probeApp: app
                                                      seenDuringDealloc: &seenDuringDealloc1];
        int connKvoCount = 0;
        BOOL connKvoOldIsNull = NO;
        BOOL connKvoNewMatched = NO;
        @autoreleasepool {
            DockMenuObserver *connObs = [[DockMenuObserver alloc] init];
            [app addObserver: connObs
                  forKeyPath: @"dockMenu"
                     options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew
                     context: NULL];

            NSNibOutletConnector *conn1 = [[NSNibOutletConnector alloc] init];
            [conn1 setSource: app];
            [conn1 setDestination: menu1];
            [conn1 setLabel: @"dockMenu"];
            threw = NO;
            @try {
                [conn1 establishConnection];
            } @catch (NSException *exc) {
                (void) exc;
                threw = YES;
            }
            [conn1 release];

            [app removeObserver: connObs forKeyPath: @"dockMenu"];
            connKvoCount = [connObs count];
            connKvoOldIsNull = ([connObs lastOld] == [NSNull null]);
            connKvoNewMatched = ([connObs lastNew] == menu1);
            [connObs release];
        }
        expect(!threw, "NSNibOutletConnector establishConnection for dockMenu does not raise");
        expect([app valueForKey: @"dockMenu"] == menu1, "dockMenu reads back menu1 after outlet connect");
        expect(connKvoCount == 1, "NSNibOutletConnector fires KVO once for dockMenu");
        expect(connKvoOldIsNull, "NSNibOutletConnector KVO old value is NSNull");
        expect(connKvoNewMatched, "NSNibOutletConnector KVO new value is menu1");

        [menu1 release];
        expect(dealloc1 == 0, "NSApplication retains connected dockMenu");

        // Self-assignment must not release before retain.
        [app setValue: menu1 forKey: @"dockMenu"];
        expect(dealloc1 == 0, "self-assigning dockMenu does not deallocate menu1");
        expect([app valueForKey: @"dockMenu"] == menu1, "dockMenu remains menu1 after self-assign");

        int dealloc2 = 0;
        id seenDuringDealloc2 = (id)(uintptr_t) 1;
        TrackedDockMenu *menu2 = [[TrackedDockMenu alloc] initWithTitle: @"Dock2"
                                                           deallocCount: &dealloc2
                                                               probeApp: app
                                                      seenDuringDealloc: &seenDuringDealloc2];
        @autoreleasepool {
            NSNibOutletConnector *conn2 = [[NSNibOutletConnector alloc] init];
            [conn2 setSource: app];
            [conn2 setDestination: menu2];
            [conn2 setLabel: @"dockMenu"];
            [conn2 establishConnection];
            [conn2 release];
        }
        [menu2 release];
        expect(dealloc1 == 1, "replacing dockMenu via outlet connector releases previous menu1");
        expect(seenDuringDealloc1 == menu2, "dockMenu already points to menu2 while menu1 deallocates");
        expect(dealloc2 == 0, "NSApplication retains replacement menu2");
        expect([app valueForKey: @"dockMenu"] == menu2, "dockMenu reads back menu2");

        int kvoCount = 0;
        BOOL kvoOldMatched = NO;
        BOOL kvoNewIsNull = NO;
        @autoreleasepool {
            DockMenuObserver *obs = [[DockMenuObserver alloc] init];
            [app addObserver: obs
                  forKeyPath: @"dockMenu"
                     options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew
                     context: NULL];
            [app setValue: nil forKey: @"dockMenu"];
            [app removeObserver: obs forKeyPath: @"dockMenu"];

            kvoCount = [obs count];
            kvoOldMatched = ([obs lastOld] == menu2);
            kvoNewIsNull = ([obs lastNew] == [NSNull null]);
            [obs release];
        }

        expect(dealloc2 == 1, "setting dockMenu to nil releases menu2");
        expect(seenDuringDealloc2 == nil, "dockMenu is already nil while menu2 deallocates");
        expect([app valueForKey: @"dockMenu"] == nil, "dockMenu reads back nil after clearing");
        expect(kvoCount == 1, "KVO observer fired once for dockMenu change");
        expect(kvoOldMatched, "KVO old value was menu2");
        expect(kvoNewIsNull, "KVO new value is NSNull when cleared to nil");

        BOOL unknownRejected = NO;
        @try {
            [app setValue: nil forKey: @"darling_unknown_dock_key"];
        } @catch (NSException *exc) {
            unknownRejected = [[exc name] isEqualToString: NSUndefinedKeyException];
        }
        expect(unknownRejected, "unrelated unknown key still raises NSUndefinedKeyException");
    }

    if (failures == 0) {
        puts("ALL PASSED");
        return 0;
    }
    fprintf(stderr, "FAILED: %d checks\n", failures);
    return 1;
}
