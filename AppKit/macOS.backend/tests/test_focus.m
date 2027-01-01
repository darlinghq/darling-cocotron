/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// SPDX-License-Identifier: GPL-3.0-only

// Which window a key event is for, and how the host's keyboard focus reaches AppKit: the focus part of MacOSWindowEvents.m
// (focus.inc) and -windowNumber:location:forKeyEvent: of MacOSDisplay.m (keys.inc), cut out by run.sh and compiled against
// stand-ins for the NSWindow, the application and the display of AppKit.

#import <Foundation/Foundation.h>
#include <stdint.h>

#define kCGSTouchWindowNumber 1
typedef struct FakeEvent { int64_t window; } *CGEventRef;
static int64_t CGEventGetIntegerValueField(CGEventRef e, int field) { return e->window; }

@class MacOSWindow, FakeNSWindow;
typedef FakeNSWindow NSWindow;
static NSMutableArray *deferred; // the windows that have a deferred report
static NSMutableArray *calls;    // what AppKit was told, in order: "A+" is the activation of window A

@interface FakeApp : NSObject {
@public
    id keyWindow;
}
- (id) keyWindow;
@end
@implementation FakeApp
- (id) keyWindow { return keyWindow; }
@end
static FakeApp *NSApp;

@interface FakeNSWindow : NSObject {
@public
    NSString *name;
    NSInteger number;
    BOOL visible;
    MacOSWindow *platform;
}
- (BOOL) isVisible;
- (NSInteger) windowNumber;
- (NSPoint) mouseLocationOutsideOfEventStream;
- (id) _platformWindow;
@end

@interface MacOSWindow : NSObject {
@public
    FakeNSWindow *_delegate;
    BOOL _invalidated, _keyFocus, _focusReportPending, _focusReported;
}
- (NSInteger) windowNumber;
- (void) performDeferred: (SEL) selector;
- (void) reportFocus;
- (BOOL) applyPendingFocusGain;
- (NSWindow *) keyEventWindow;
@end

@implementation FakeNSWindow
- (BOOL) isVisible { return visible; }
- (NSInteger) windowNumber { return number; }
- (NSPoint) mouseLocationOutsideOfEventStream { return NSMakePoint(number, 0); }
- (id) _platformWindow { return platform; }
- (void) platformWindowActivated: (id) w displayIfNeeded: (BOOL) d {
    [calls addObject: [name stringByAppendingString: @"+"]];
    NSApp->keyWindow = self;
}
- (void) platformWindowDeactivated: (id) w checkForAppDeactivation: (BOOL) c {
    [calls addObject: [name stringByAppendingString: @"-"]];
    if (NSApp->keyWindow == self)
        NSApp->keyWindow = nil;
}
@end

@implementation MacOSWindow
- (NSInteger) windowNumber { return _delegate->number; }
- (void) performDeferred: (SEL) selector { [deferred addObject: self]; }
#include "focus.inc"
@end

@interface FakeDisplay : NSObject
- (BOOL) windowNumber: (NSInteger *) n location: (NSPoint *) l forKeyEvent: (CGEventRef) e;
@end
@implementation FakeDisplay
// The display of AppKit: the key window's.
- (BOOL) windowNumber: (NSInteger *) n location: (NSPoint *) l forKeyEvent: (CGEventRef) e {
    FakeNSWindow *key = NSApp->keyWindow;
    *n = key ? key->number : 0;
    *l = NSMakePoint(-1, -1);
    return YES;
}
@end

@interface MacOSDisplay : FakeDisplay {
@public
    CFMutableArrayRef _windows;
}
@end
@implementation MacOSDisplay
#include "keys.inc"
@end

static int bad;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "%s:%d: check failed: %s\n", __FILE__, __LINE__, #c); bad = 1; } } while (0)

static MacOSDisplay *display;

static MacOSWindow *makeWindow(NSString *name, NSInteger number) {
    FakeNSWindow *n = [FakeNSWindow new];
    n->name = name;
    n->number = number;
    n->visible = YES;
    MacOSWindow *w = [MacOSWindow new];
    w->_delegate = n;
    n->platform = w;
    CFArrayAppendValue(display->_windows, w);
    return w;
}

static void runDeferred(void) {
    NSArray *now = [deferred copy];
    [deferred removeAllObjects];
    for (MacOSWindow *w in now)
        [w focusReportDeferred];
}

static NSPoint lastLoc;
static NSInteger keyFor(int64_t window) {
    struct FakeEvent e = {window};
    NSInteger n = -5;
    NSPoint p = NSZeroPoint;
    CHECK([display windowNumber: &n location: &p forKeyEvent: &e]);
    lastLoc = p;
    return n;
}

static NSString *joined(void) { return [calls componentsJoinedByString: @" "]; }

static void reset(void) {
    [deferred removeAllObjects];
    [calls removeAllObjects];
    NSApp->keyWindow = nil;
    CFArrayRemoveAllValues(display->_windows);
}

int main(void) {
    deferred = [NSMutableArray new];
    calls = [NSMutableArray new];
    NSApp = [FakeApp new];
    display = [MacOSDisplay new];
    display->_windows = CFArrayCreateMutable(NULL, 0, NULL);

    // The host's focus reaches AppKit one pass later, and the last state of a burst is what it is told.
    MacOSWindow *a = makeWindow(@"A", 11), *b = makeWindow(@"B", 22);
    [a hostChangedFocus: YES];
    CHECK([calls count] == 0 && [deferred count] == 1);
    [a hostChangedFocus: NO];
    [a hostChangedFocus: YES];
    CHECK([deferred count] == 1); // one pass, not three
    runDeferred();
    CHECK([joined() isEqual: @"A+"] && NSApp->keyWindow == a->_delegate);
    runDeferred();
    [a hostChangedFocus: YES];
    runDeferred();
    CHECK([joined() isEqual: @"A+"]); // told once
    [a hostChangedFocus: NO];
    [a hostChangedFocus: YES];
    runDeferred();
    CHECK([joined() isEqual: @"A+"]); // a burst that ends where it started says nothing
    [a hostChangedFocus: NO];
    runDeferred();
    CHECK([joined() isEqual: @"A+ A-"] && NSApp->keyWindow == nil);

    // A window that is not shown is not made key (FOCUS 1 and then the program's orderOut:).
    reset();
    a = makeWindow(@"A", 11);
    a->_delegate->visible = NO;
    [a hostChangedFocus: YES];
    runDeferred();
    CHECK([calls count] == 0 && !a->_focusReported);
    a->_delegate->visible = YES;
    [a hostChangedFocus: YES];
    runDeferred();
    CHECK([joined() isEqual: @"A+"]);
    // A window that is gone is told nothing.
    a->_invalidated = YES;
    [a hostChangedFocus: NO];
    runDeferred();
    CHECK([joined() isEqual: @"A+"]);

    // FOCUS 1 and a key in one drain: the key finds the window key, before the deferred report.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    [b hostChangedFocus: YES];
    CHECK(NSApp->keyWindow == nil);
    CHECK(keyFor(22) == 22 && lastLoc.x == 22); // and the place is the window's
    CHECK([joined() isEqual: @"B+"] && NSApp->keyWindow == b->_delegate);
    runDeferred();
    CHECK([joined() isEqual: @"B+"]); // and the report that was deferred is not told again

    // A: key, FOCUS 0, B: FOCUS 1, all in one drain: A's key is A's, then B's are B's.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    [a hostChangedFocus: YES];
    runDeferred();
    [calls removeAllObjects];
    [a hostChangedFocus: NO];
    [b hostChangedFocus: YES];
    CHECK(keyFor(11) == 11 && [calls count] == 0); // the loss waits for its turn
    CHECK(keyFor(22) == 22 && [joined() isEqual: @"B+"]);
    runDeferred();
    CHECK([joined() isEqual: @"B+ A-"] && NSApp->keyWindow == b->_delegate);
    // The deferred reports ran first: a key that was A's still is, though B is key now.
    CHECK(keyFor(11) == 11);
    CHECK(keyFor(22) == 22);

    // A key window that the program chose is not the host's focus: it keeps the keys.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    NSApp->keyWindow = b->_delegate; // made key by the program: the host's focus was never reported for it
    CHECK(keyFor(11) == 22);
    [a hostChangedFocus: YES];
    CHECK(keyFor(11) == 11); // a host focus report that is on its way wins over it
    // And a window of the host's focus that is key keeps them too.
    CHECK(keyFor(22) == 22);

    // A key that names no window, or one that is gone or unknown, goes to the key window.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    NSApp->keyWindow = b->_delegate;
    b->_focusReported = YES; // the host's focus is there, so that only the window that is named decides
    CHECK(keyFor(0) == 22 && lastLoc.x == -1); // the display's own answer

    CHECK(keyFor(99) == 22);
    a->_invalidated = YES;
    CHECK(keyFor(11) == 22);
    // No key window at all: nobody gets it.
    NSApp->keyWindow = nil;
    b->_invalidated = YES;
    CHECK(keyFor(22) == 0);
    a->_invalidated = NO;
    a->_focusReported = YES;
    CHECK(keyFor(11) == 0);
    return bad;
}
