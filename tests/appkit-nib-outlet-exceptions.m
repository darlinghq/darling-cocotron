// NSNibOutletConnector & NSIBObjectData exception behavior (macOS 26.1, P6):
// - An unknown outlet key is logged and skipped without raising or calling
//   -setValue:forUndefinedKey:, and later outlets still connect.
// - An exception raised inside an outlet's own setter propagates out of
//   -establishConnection and nib connection establishment.
// - Private _set<Key>: outlets (such as NSApplication's dockMenu) still connect via KVC.
// CFLAGS: -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    if (!ok) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

@interface OutletOwner : NSObject {
@public
    id _first;
    id _last;
    BOOL undefinedKeyCalled;
    BOOL setterCalled;
    BOOL privateSetterCalled;
}
@end

@implementation OutletOwner
- (void) setFirst: (id) obj { _first = obj; }
- (void) setLast: (id) obj { _last = obj; }
- (void) setExploding: (id) obj {
    setterCalled = YES;
    [NSException raise: @"ProbeSetterException" format: @"boom"];
}
- (void) _setPrivateOutlet: (id) obj {
    privateSetterCalled = YES;
}
- (void) setValue: (id) value forUndefinedKey: (NSString *) key {
    undefinedKeyCalled = YES;
    [super setValue: value forUndefinedKey: key];
}
@end

static NSNibOutletConnector *makeConnector(id src, id dst, NSString *label) {
    NSNibOutletConnector *c = [[[NSNibOutletConnector alloc] init] autorelease];
    [c setSource: src];
    [c setDestination: dst];
    [c setLabel: label];
    return c;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. Unknown outlet does not raise and does not call setValue:forUndefinedKey:
        OutletOwner *owner = [[[OutletOwner alloc] init] autorelease];
        NSObject *a = [[[NSObject alloc] init] autorelease];
        NSObject *b = [[[NSObject alloc] init] autorelease];
        BOOL threw = NO;
        @try {
            [makeConnector(owner, a, @"first") establishConnection];
            [makeConnector(owner, a, @"missingOutlet") establishConnection];
            [makeConnector(owner, b, @"last") establishConnection];
            [makeConnector(owner, a, @"") establishConnection];
        } @catch (NSException *e) {
            threw = YES;
        }
        expect(!threw, "unknown or empty outlet does not raise");
        expect(!owner->undefinedKeyCalled, "setValue:forUndefinedKey: is not called for unknown outlet");
        expect(owner->_first == a && owner->_last == b, "known outlets before and after missing connect");

        // 2. Private _set<Key>: outlet connects via KVC
        [makeConnector(owner, a, @"privateOutlet") establishConnection];
        expect(owner->privateSetterCalled, "_set<Key>: outlet connects");

        // 3. Setter's own exception propagates out of establishConnection
        NSString *caughtName = nil;
        @try {
            [makeConnector(owner, a, @"exploding") establishConnection];
        } @catch (NSException *e) {
            caughtName = [e name];
        }
        expect(owner->setterCalled, "exploding setter was invoked");
        expect([caughtName isEqualToString: @"ProbeSetterException"], "setter exception propagates");

        // 4. NSIBObjectData -establishConnections propagates outlet setter exception
        Class ibDataClass = NSClassFromString(@"NSIBObjectData");
        expect(ibDataClass != Nil, "NSIBObjectData class exists");
        if (ibDataClass != Nil) {
            id data = [[[ibDataClass alloc] init] autorelease];
            NSArray *arr = [NSArray arrayWithObjects:
                    makeConnector(owner, a, @"missingOutlet"),
                    makeConnector(owner, a, @"exploding"), nil];
            [data setValue: arr forKey: @"connections"];
            NSString *ibCaught = nil;
            @try {
                [data performSelector: @selector(establishConnections)];
            } @catch (NSException *e) {
                ibCaught = [e name];
            }
            expect([ibCaught isEqualToString: @"ProbeSetterException"],
                   "NSIBObjectData establishConnections propagates outlet setter exception");
        }
    }
    printf(failures ? "FAIL appkit-nib-outlet-exceptions\n" : "PASS appkit-nib-outlet-exceptions\n");
    return failures != 0;
}
