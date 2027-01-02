/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Every way to show a window (showWindowWithoutActivation, placeAboveWindow:, placeBelowWindow:) orders it in the host and
// then flushes what is pending. This compiles the real "Order" section of MacOSWindow.m (order.inc, cut out by run.sh)
// against small stand-ins for the host window and for the flush.

#import <Foundation/Foundation.h>
#include "MacOSGeometry.h"

enum { kCGSOrderBelow = -1, kCGSOrderOut, kCGSOrderAbove, kCGSOrderIn };

@interface CGSWindow : NSObject {
@public
    int orders;
}
- (int) orderWindow: (int) mode relativeTo: (id) other;
@end
@implementation CGSWindow
- (int) orderWindow: (int) mode relativeTo: (id) other {
    orders++;
    return 0;
}
@end

@interface MacOSWindow : NSObject {
@public
    CGSWindow *_cgsWindow;
    mab_damage _damage;
    id _context;
    int flushes, ordersAtFlush;
}
+ (id) windowWithWindowNumber: (NSInteger) number;
- (void) setFrame: (CGRect) frame;
- (void) flushThroughWindow;
@end

@implementation MacOSWindow
+ (id) windowWithWindowNumber: (NSInteger) number {
    return nil;
}
- (void) setFrame: (CGRect) frame {
}
// What a flush does to the pending damage: it takes it.
- (void) flushThroughWindow {
    flushes++;
    ordersAtFlush = _cgsWindow->orders;
    mab_damage_take(&_damage, 8, 8);
}
#include "order.inc"
@end

static int bad;
static void check(const char *name, int ok) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
    bad |= !ok;
}

int main(void) {
    const char *names[] = {"show flushes once, after the order", "above flushes once, after the order",
                           "below flushes once, after the order"};
    for (int i = 0; i < 3; i++) {
        MacOSWindow *w = [MacOSWindow new];
        w->_cgsWindow = [CGSWindow new];
        w->_context = [NSObject new]; // there is a backing
        mab_damage_reset(&w->_damage);
        mab_damage_take(&w->_damage, 8, 8);
        mab_damage_mark_full(&w->_damage); // and something the host has not got
        // Twice: the first flush takes the damage, so the second show has nothing to flush.
        for (int k = 0; k < 2; k++)
            i == 0 ? [w showWindowWithoutActivation] : i == 1 ? [w placeAboveWindow: 0] : [w placeBelowWindow: 0];
        check(names[i], w->flushes == 1 && w->ordersAtFlush == 1 && w->_cgsWindow->orders == 2);
    }
    return bad;
}
