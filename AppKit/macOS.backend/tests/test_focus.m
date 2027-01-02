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
@protocol TestDisplay
- (void) windowDestroyed: (id) window;
@end
static id<TestDisplay> gDisplay; // the display, for the stand-ins that close windows
static void closeAndFree(FakeNSWindow *old);
typedef FakeNSWindow NSWindow;
static NSMutableArray *deferred; // the windows that have a deferred report
static NSMutableArray *calls;    // what AppKit was told, in order: "A+" is the activation of window A

@interface FakeApp : NSObject {
@public
    id keyWindow, modalWindow;
}
- (id) keyWindow;
- (id) modalWindow;
- (BOOL) _isModalWindowOrItsSheet: (id) window;
@end
@implementation FakeApp
- (id) keyWindow { return keyWindow; }
- (id) modalWindow { return modalWindow; }
// As NSApplication.m: the modal window and the sheets that hang from it.
- (BOOL) _isModalWindowOrItsSheet: (id) window {
    for (id c = modalWindow; c != nil; c = [c attachedSheet])
        if (c == window)
            return YES;
    return NO;
}
@end
static FakeApp *NSApp;

@protocol TestWin
- (NSInteger) windowNumber;
@end

@interface FakeDisplay : NSObject
- (BOOL) windowNumber: (NSInteger *) n location: (NSPoint *) l forKeyEvent: (CGEventRef) e;
@end
@implementation FakeDisplay
// The display of AppKit: the key window's.
- (BOOL) windowNumber: (NSInteger *) n location: (NSPoint *) l forKeyEvent: (CGEventRef) e {
    id<TestWin> key = NSApp->keyWindow;
    *n = key ? [key windowNumber] : 0;
    *l = NSMakePoint(-1, -1);
    return YES;
}
@end

@interface MacOSDisplay : FakeDisplay {
@public
    CFMutableArrayRef _windows;
    MacOSWindow *_hostKeyWindow, *_programKeyWindow;
}
- (void) hostFocusSettled;
- (void) hostActivated: (NSWindow *) window keyBefore: (NSWindow *) before;
@end
@interface FakeNSWindow : NSObject {
@public
    NSString *name;
    NSInteger number;
    BOOL visible, worksWhenModal;
    FakeNSWindow *closesWhenActivated; // the program closes and frees this window (the old key window) in windowDidBecomeKey
    BOOL closesSelfWhenActivated;      // ... or closes and frees the window being activated
    FakeNSWindow *makesKeyWhenActivated; // the program's windowDidBecomeKey: makes this window key
    FakeNSWindow *sheet;
    MacOSWindow *platform;
}
- (BOOL) isVisible;
- (BOOL) worksWhenModal;
- (id) attachedSheet;
- (NSInteger) windowNumber;
- (NSPoint) mouseLocationOutsideOfEventStream;
- (id) _platformWindow;
@end

@interface MacOSWindow : NSObject {
@public
    FakeNSWindow *_delegate;
    MacOSDisplay *_display;
    BOOL _invalidated, _keyFocus, _focusReportPending, _focusReported;
}
- (NSInteger) windowNumber;
- (void) performDeferred: (SEL) selector;
- (void) reportFocus;
- (BOOL) applyPendingFocusGain;
- (NSWindow *) keyEventWindow;
- (BOOL) blockedByModalSession;
- (void) closeAndFreeFromTest;
@end

@implementation FakeNSWindow
- (BOOL) isVisible { return visible; }
- (BOOL) worksWhenModal { return worksWhenModal; }
- (id) attachedSheet { return sheet; }
- (NSInteger) windowNumber { return number; }
- (NSPoint) mouseLocationOutsideOfEventStream { return NSMakePoint(number, 0); }
- (id) _platformWindow { return platform; }
- (void) platformWindowActivated: (id) w displayIfNeeded: (BOOL) d {
    [calls addObject: [name stringByAppendingString: @"+"]];
    // A window with a sheet leaves the key window alone: NSWindow.m asks the sheet to become key, which does nothing in this
    // backend (its makeKey is empty).
    if (sheet == nil)
        NSApp->keyWindow = self;
    if (makesKeyWhenActivated != nil)
        NSApp->keyWindow = makesKeyWhenActivated;
    if (closesWhenActivated != nil) {
        FakeNSWindow *old = closesWhenActivated;
        closesWhenActivated = nil;
        closeAndFree(old);
    }
    if (closesSelfWhenActivated) {
        closesSelfWhenActivated = NO;
        MacOSWindow *mine = platform;
        [mine closeAndFreeFromTest]; // the MacOSWindow is gone when this returns; the NSWindow goes on
    }
}
- (void) platformWindowDeactivated: (id) w checkForAppDeactivation: (BOOL) c {
    // The window stays key, as the real -platformWindowDeactivated:checkForAppDeactivation: leaves it (NSWindow.m).
    [calls addObject: [name stringByAppendingString: @"-"]];
}
@end

@implementation MacOSWindow
// The program closes the window in the middle of a call, and the last reference goes: invalidate, windowDestroyed:, release.
- (void) closeAndFreeFromTest {
    _invalidated = YES;
    [gDisplay windowDestroyed: self];
    [self release];
}
- (NSInteger) windowNumber { return _delegate->number; }
- (void) performDeferred: (SEL) selector { [deferred addObject: self]; }
#include "focus.inc"
@end

@implementation MacOSDisplay
#include "keys.inc"
@end

static int bad;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "%s:%d: check failed: %s\n", __FILE__, __LINE__, #c); bad = 1; } } while (0)

static MacOSDisplay *display;

static void closeAndFree(FakeNSWindow *old) {
    MacOSWindow *p = old->platform; // the NSWindow keeps the address, as a closed window may
    [p closeAndFreeFromTest];
    [old release];
}

static MacOSWindow *makeWindow(NSString *name, NSInteger number) {
    FakeNSWindow *n = [FakeNSWindow new];
    n->name = name;
    n->number = number;
    n->visible = YES;
    MacOSWindow *w = [MacOSWindow new];
    w->_delegate = n;
    w->_display = display;
    n->platform = w;
    CFArrayAppendValue(display->_windows, w);
    return w;
}

static void runDeferred(void) {
    NSArray *now = [deferred copy];
    [deferred removeAllObjects];
    for (MacOSWindow *w in now)
        [w focusReportDeferred];
    [now release]; // the program's code can free a window in its report: nothing here may hold one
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
    NSApp->modalWindow = nil;
    display->_hostKeyWindow = display->_programKeyWindow = nil;
    CFArrayRemoveAllValues(display->_windows);
}

int main(void) {
  @autoreleasepool {
    deferred = [NSMutableArray new];
    calls = [NSMutableArray new];
    NSApp = [FakeApp new];
    display = [MacOSDisplay new];
    gDisplay = (id<TestDisplay>) display;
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
    CHECK([joined() isEqual: @"A+ A-"] && NSApp->keyWindow == a->_delegate); // still key, as in AppKit

    // applyPendingFocusGain says whether the host's focus is with the window as AppKit knows it.
    reset();
    a = makeWindow(@"A", 11);
    CHECK(![a applyPendingFocusGain]);
    [a hostChangedFocus: YES];
    CHECK([a applyPendingFocusGain]);
    [a hostChangedFocus: NO];
    CHECK([a applyPendingFocusGain]); // the loss is pending: the keys before it are still its own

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

    // A key window that the program chose (a report of the host's focus never made it key) keeps the keys.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    NSApp->keyWindow = b->_delegate;
    CHECK(keyFor(11) == 22 && lastLoc.x == 22); // the program's window answers, with its own place
    CHECK(keyFor(22) == 22 && lastLoc.x == 22); // the named window is the one that has it: its own place
    // ... until a report of the host's focus makes a window key: then the named window wins.
    [a hostChangedFocus: YES];
    CHECK(keyFor(11) == 11);
    CHECK(keyFor(22) == 22);
    // The mark does not outlive the window: one that is hidden, or stops being key, is not the program's choice any more.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    NSApp->keyWindow = b->_delegate;
    CHECK(keyFor(11) == 22);
    b->_delegate->visible = NO;
    CHECK(keyFor(11) == 11);
    b->_delegate->visible = YES;
    CHECK(keyFor(11) == 22); // marked again: it is key, not reported, and shown
    NSApp->keyWindow = nil;
    CHECK(keyFor(11) == 11);
    NSApp->keyWindow = b->_delegate;
    CHECK(keyFor(11) == 22);
    NSApp->keyWindow = nil;
    [display windowDestroyed: b]; // and a window that is gone
    NSApp->keyWindow = a->_delegate;
    CHECK(keyFor(11) == 11);

    // The window that the host reported stays key at its loss and is not the program's choice: the keys of a window that
    // got the focus and lost it again in one drain are that window's, with the old key window left over, or with none.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    [a hostChangedFocus: YES];
    runDeferred();
    [a hostChangedFocus: NO];
    runDeferred(); // the host's focus is in another application; A is still key
    CHECK(NSApp->keyWindow == a->_delegate);
    [b hostChangedFocus: YES];
    CHECK(keyFor(22) == 22); // the key named B
    [b hostChangedFocus: NO];
    CHECK(keyFor(22) == 22); // typed in B, whose loss is pending
    NSApp->keyWindow = nil;
    CHECK(keyFor(22) == 22); // and with no key window at all

    // A window that is hidden gets no keys: a second Return for a panel that the first one closed goes to the key window.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    [a hostChangedFocus: YES];
    runDeferred();
    b->_delegate->visible = NO;
    CHECK(keyFor(22) == 11);
    // A window that is gone, unknown or named 0: the key window.
    CHECK(keyFor(0) == 11 && lastLoc.x == -1);
    CHECK(keyFor(99) == 11);
    a->_invalidated = YES;
    CHECK(keyFor(11) == 11 && lastLoc.x == -1); // the display's own answer, which is A's number here

    // A modal session: the keys of a window it blocks go to the modal window, and a blocked window is not made key.
    reset();
    a = makeWindow(@"A", 11);
    MacOSWindow *panel = makeWindow(@"P", 33);
    [a hostChangedFocus: YES];
    runDeferred();
    NSApp->modalWindow = panel->_delegate;
    [a hostChangedFocus: NO];
    [panel hostChangedFocus: YES];
    CHECK(keyFor(11) == 33); // typed ahead in A, and the panel got the focus
    CHECK(keyFor(33) == 33);
    runDeferred();
    CHECK(NSApp->keyWindow == panel->_delegate);
    [calls removeAllObjects];
    [a hostChangedFocus: YES]; // a click on A while the panel is modal
    runDeferred();
    CHECK(![joined() containsString: @"A+"] && NSApp->keyWindow == panel->_delegate && !a->_focusReported);
    CHECK(keyFor(11) == 33);
    // A window that works when modal, and a sheet of the modal window, are not blocked.
    MacOSWindow *tools = makeWindow(@"T", 44);
    tools->_delegate->worksWhenModal = YES;
    CHECK(keyFor(44) == 44);
    MacOSWindow *msheet = makeWindow(@"S", 55);
    panel->_delegate->sheet = msheet->_delegate;
    CHECK(keyFor(33) == 55 && keyFor(11) == 55 && keyFor(55) == 55);
    panel->_delegate->sheet = nil;
    NSApp->modalWindow = nil;
    CHECK(keyFor(11) == 11);

    // A window with a sheet: the keys are the sheet's, whichever of the two the host sent them to; the report of a gain
    // in the parent is not what decides.
    reset();
    a = makeWindow(@"A", 11);
    MacOSWindow *sh = makeWindow(@"S", 66);
    a->_delegate->sheet = sh->_delegate;
    [sh hostChangedFocus: YES];
    runDeferred();
    [sh hostChangedFocus: NO];
    [a hostChangedFocus: YES];
    CHECK(keyFor(11) == 66 && keyFor(66) == 66);
    sh->_delegate->visible = NO;
    CHECK(keyFor(11) == 66); // a sheet that is not shown is no target: the key window, which is the sheet (A left it key)

    // F1: B is key, the user clicks A, which has a sheet: the report leaves B key (the sheet is to become key, and cannot
    // here), which is not the program's choice. The text goes to the sheet.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    sh = makeWindow(@"S", 66);
    [b hostChangedFocus: YES];
    runDeferred();
    a->_delegate->sheet = sh->_delegate;
    [a hostChangedFocus: YES];
    runDeferred();
    CHECK(NSApp->keyWindow == b->_delegate && a->_focusReported);
    CHECK(keyFor(11) == 66);
    sh->_delegate->visible = NO; // a sheet that is not shown is no target: the key window
    CHECK(keyFor(11) == 22);

    // F2: the user clicks A while a modal session (C) blocks it; the session ends and AppKit makes B key. The host's focus is
    // on A, and so are its keys: the gain that was left out is applied when the first key comes.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    panel = makeWindow(@"C", 33);
    [b hostChangedFocus: YES];
    runDeferred();
    NSApp->modalWindow = panel->_delegate;
    [b hostChangedFocus: NO];
    [panel hostChangedFocus: YES];
    runDeferred();
    [panel hostChangedFocus: NO];
    [a hostChangedFocus: YES];
    runDeferred();
    CHECK(!a->_focusReported);
    NSApp->modalWindow = nil;
    NSApp->keyWindow = b->_delegate; // AppKit passes the key to the frontmost window
    CHECK(keyFor(11) == 11 && NSApp->keyWindow == a->_delegate);
    CHECK(keyFor(11) == 11); // and again

    // F3: the program made B key and a modal session starts: the keys go to the modal window at once, before the host's
    // focus is there. They are not lost to B, which the session ignores.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    panel = makeWindow(@"C", 33);
    NSApp->keyWindow = b->_delegate;
    CHECK(keyFor(11) == 22);
    NSApp->modalWindow = panel->_delegate;
    CHECK(keyFor(11) == 33 && keyFor(22) == 33);

    // F5: the program made A key; B gets FOCUS 1, a key and FOCUS 0 in one drain: the key is B's.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    NSApp->keyWindow = a->_delegate;
    [b hostChangedFocus: YES];
    [b hostChangedFocus: NO];
    CHECK(keyFor(22) == 22);
    CHECK(keyFor(22) == 22 && NSApp->keyWindow == a->_delegate); // the window that is key does not change
    // The program's choice made after the host's focus arrived is still the program's.
    NSApp->keyWindow = b->_delegate;
    CHECK(keyFor(11) == 22 && lastLoc.x == 22);

    // F6: the report of A's gain runs the program's windowDidBecomeKey, which makes panel B key: B is the program's choice, and the
    // keys go to B, not to A. The same when nothing was key before.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    a->_delegate->makesKeyWhenActivated = b->_delegate;
    [a hostChangedFocus: YES];
    runDeferred();
    CHECK(NSApp->keyWindow == b->_delegate);
    CHECK(keyFor(11) == 22 && lastLoc.x == 22);
    // A window that was key before the report, and stays key, is what the host's focus found.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    NSApp->keyWindow = b->_delegate;
    [a hostChangedFocus: YES];
    runDeferred();
    CHECK(NSApp->keyWindow == a->_delegate);
    CHECK(keyFor(11) == 11);

    // F7: the program closes and frees the old key window inside the activation of A (windowDidBecomeKey), and makes panel B
    // key there: nothing of the freed window may be read, the display forgets it, and B is the program's choice.
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    MacOSWindow *old = makeWindow(@"OLD", 77);
    [old hostChangedFocus: YES];
    runDeferred();
    CHECK(NSApp->keyWindow == old->_delegate);
    a->_delegate->makesKeyWhenActivated = b->_delegate;
    a->_delegate->closesWhenActivated = old->_delegate;
    [a hostChangedFocus: YES];
    runDeferred();
    CHECK(NSApp->keyWindow == b->_delegate && display->_hostKeyWindow != old && display->_programKeyWindow != old);
    CHECK(keyFor(11) == 22 && display->_programKeyWindow == b);

    // F8: the program closes and frees A itself inside its activation, which a key read applies (nothing holds A then).
    reset();
    a = makeWindow(@"A", 11);
    b = makeWindow(@"B", 22);
    panel = makeWindow(@"P", 33);
    [b hostChangedFocus: YES];
    runDeferred();
    NSApp->modalWindow = panel->_delegate;
    [a hostChangedFocus: YES];
    runDeferred(); // blocked by the session
    CHECK(!a->_focusReported);
    NSApp->modalWindow = nil;
    NSApp->keyWindow = b->_delegate;
    a->_delegate->closesSelfWhenActivated = YES;
    MacOSWindow *gone = a;
    (void) keyFor(11);
    CHECK(display->_hostKeyWindow != gone && display->_programKeyWindow != gone);
    CHECK(keyFor(22) == 22); // and the display goes on
  }
    return bad;
}
