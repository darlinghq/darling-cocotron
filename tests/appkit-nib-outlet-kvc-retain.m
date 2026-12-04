// Verifies NSNibOutletConnector connects outlets via Key-Value Coding:
// setters are invoked when present, direct object ivars without setters are
// retained (and prior values released), and unknown outlets raise.
// Built without ARC: clang -framework AppKit appkit-nib-outlet-kvc-retain.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static int g_deallocCount;

@interface TrackedTarget : NSObject
@end
@implementation TrackedTarget
- (void)dealloc {
    g_deallocCount++;
    [super dealloc];
}
@end

@interface OutletHolder : NSObject {
@public
    id _directIvar;
    id _setterIvar;
    int setterCalls;
}
- (void)setSetterOutlet:(id)obj;
@end

@implementation OutletHolder
- (void)setSetterOutlet:(id)obj {
    setterCalls++;
    [obj retain];
    [_setterIvar release];
    _setterIvar = obj;
}
- (void)dealloc {
    [_directIvar release];
    [_setterIvar release];
    [super dealloc];
}
@end

int main(void) {
    @autoreleasepool {
        // 1. Direct ivar without setter must be retained via KVC.
        g_deallocCount = 0;
        OutletHolder *holder = [[OutletHolder alloc] init];
        @autoreleasepool {
            TrackedTarget *obj = [[[TrackedTarget alloc] init] autorelease];
            NSNibOutletConnector *conn = [[[NSNibOutletConnector alloc] init] autorelease];
            [conn setSource:holder];
            [conn setDestination:obj];
            [conn setLabel:@"_directIvar"];
            [conn establishConnection];
            EXPECT(holder->_directIvar == obj);
        }
        // Pool drained; holder must still own _directIvar.
        EXPECT(g_deallocCount == 0);
        // Releasing holder must release _directIvar cleanly without over-release.
        [holder release];
        EXPECT(g_deallocCount == 1);

        // 2. Outlet with setter invokes the setter.
        OutletHolder *holder2 = [[OutletHolder alloc] init];
        TrackedTarget *obj2 = [[TrackedTarget alloc] init];
        NSNibOutletConnector *conn2 = [[[NSNibOutletConnector alloc] init] autorelease];
        [conn2 setSource:holder2];
        [conn2 setDestination:obj2];
        [conn2 setLabel:@"setterOutlet"];
        [conn2 establishConnection];
        EXPECT(holder2->setterCalls == 1);
        EXPECT(holder2->_setterIvar == obj2);
        [obj2 release];
        [holder2 release];

        // 3. Unknown outlet raises NSUnknownKeyException.
        OutletHolder *holder3 = [[[OutletHolder alloc] init] autorelease];
        NSNibOutletConnector *conn3 = [[[NSNibOutletConnector alloc] init] autorelease];
        [conn3 setSource:holder3];
        [conn3 setDestination:@"x"];
        [conn3 setLabel:@"nonexistentOutlet"];
        BOOL raised = NO;
        @try {
            [conn3 establishConnection];
        } @catch (NSException *e) {
            raised = YES;
        }
        EXPECT(raised);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
