// Copyright (C) 2026 Darling contributors
//
// KVO notifications for NSWindow.firstResponder, NSApplication.keyWindow/mainWindow,
// and NSWindow.keyWindow/mainWindow (isKeyWindow/isMainWindow).
// Contract: AppKit documentation for NSWindow.firstResponder, makeFirstResponder:,
// isKeyWindow, isMainWindow, and NSApplication.keyWindow/mainWindow, plus KVO compliance.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; fprintf(stderr, "FAIL line %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); } } while (0)
#define KVO_OPTS (NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew)

@interface KVOView : NSView {
@public
    BOOL accepts, allowsBecome, allowsResign;
}
@end
@implementation KVOView
- (id) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame])) { accepts = allowsBecome = allowsResign = YES; }
    return self;
}
- (BOOL) acceptsFirstResponder { return accepts; }
- (BOOL) becomeFirstResponder { return allowsBecome; }
- (BOOL) resignFirstResponder { return allowsResign; }
@end

@interface KVORecord : NSObject {
@public
    id object, oldValue, newValue, currentValueInCallback;
    NSString *keyPath;
    BOOL editorSuperviewWasNil, editorDelegateWasNil;
}
@end
@implementation KVORecord
- (void) dealloc { [keyPath release]; [oldValue release]; [newValue release]; [currentValueInCallback release]; [super dealloc]; }
@end

@interface KVOTrap : NSObject {
@public
    NSMutableArray *records;
    NSWindow *reentrantWindow;
    id reentrantTriggerNewValue, reentrantTargetResponder;
    NSText *watchedEditor;
}
- (void) reset;
@end
@implementation KVOTrap
- (id) init {
    if ((self = [super init])) { records = [[NSMutableArray alloc] init]; }
    return self;
}
- (void) dealloc { [records release]; [super dealloc]; }
- (void) reset { [records removeAllObjects]; }
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object
                         change: (NSDictionary *) change context: (void *) context {
    KVORecord *rec = [[KVORecord alloc] init];
    rec->object = object;
    rec->keyPath = [keyPath copy];
    rec->oldValue = [[change objectForKey: NSKeyValueChangeOldKey] retain];
    rec->newValue = [[change objectForKey: NSKeyValueChangeNewKey] retain];
    rec->currentValueInCallback = [[object valueForKeyPath: keyPath] retain];
    if (watchedEditor != nil) {
        rec->editorSuperviewWasNil = ([watchedEditor superview] == nil);
        rec->editorDelegateWasNil = ([watchedEditor delegate] == nil);
    }
    [records addObject: rec];
    [rec release];

    if (reentrantTriggerNewValue != nil && [keyPath isEqualToString: @"firstResponder"] &&
        rec->newValue == reentrantTriggerNewValue) {
        NSWindow *win = reentrantWindow;
        id target = reentrantTargetResponder;
        reentrantTriggerNewValue = nil;
        [win makeFirstResponder: target];
    }
}
@end

static NSWindow *makeWindow(void) {
    NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 200)
                                                styleMask: NSTitledWindowMask
                                                  backing: NSBackingStoreBuffered defer: NO];
    [win setReleasedWhenClosed: NO];
    return win;
}

static void test_first_responder_transitions(void) {
    NSWindow *win = makeWindow();
    KVOView *viewA = [[KVOView alloc] initWithFrame: NSMakeRect(0, 0, 100, 40)];
    KVOView *viewB = [[KVOView alloc] initWithFrame: NSMakeRect(0, 50, 100, 40)];
    [[win contentView] addSubview: viewA];
    [[win contentView] addSubview: viewB];

    KVOTrap *trap = [[KVOTrap alloc] init];
    [win addObserver: trap forKeyPath: @"firstResponder" options: KVO_OPTS context: NULL];

    CHECK(![NSWindow automaticallyNotifiesObserversForKey: @"firstResponder"], "NSWindow must manually notify firstResponder");
    CHECK(![NSWindow automaticallyNotifiesObserversForKey: @"keyWindow"], "NSWindow must manually notify keyWindow");
    CHECK(![NSWindow automaticallyNotifiesObserversForKey: @"mainWindow"], "NSWindow must manually notify mainWindow");
    CHECK(![NSApplication automaticallyNotifiesObserversForKey: @"keyWindow"], "NSApp must manually notify keyWindow");
    CHECK(![NSApplication automaticallyNotifiesObserversForKey: @"mainWindow"], "NSApp must manually notify mainWindow");

    CHECK([win makeFirstResponder: viewA], "case 1: makeFirstResponder viewA");
    CHECK([trap->records count] == 1, "case 1: expected 1 KVO for win->viewA, got %lu", (unsigned long) [trap->records count]);
    if ([trap->records count] == 1) {
        KVORecord *r = [trap->records objectAtIndex: 0];
        CHECK(r->oldValue == win && r->newValue == viewA && r->currentValueInCallback == viewA, "case 1: win->viewA mismatch");
    }

    [trap reset];
    CHECK([win makeFirstResponder: viewB], "case 1: makeFirstResponder viewB");
    CHECK([trap->records count] == 1, "case 1: expected 1 KVO for viewA->viewB, got %lu", (unsigned long) [trap->records count]);
    if ([trap->records count] == 1) {
        KVORecord *r = [trap->records objectAtIndex: 0];
        CHECK(r->oldValue == viewA && r->newValue == viewB && r->currentValueInCallback == viewB, "case 1: viewA->viewB mismatch");
    }

    [trap reset];
    CHECK([win makeFirstResponder: viewB], "case 1: redundant viewB");
    CHECK([trap->records count] == 0, "case 1: redundant viewB emitted %lu KVOs", (unsigned long) [trap->records count]);

    CHECK([win makeFirstResponder: nil], "case 1: makeFirstResponder:nil should return YES");
    CHECK([win firstResponder] == win, "case 1: firstResponder should be window after nil");
    CHECK([trap->records count] == 1, "case 1: expected 1 KVO for viewB->win, got %lu", (unsigned long) [trap->records count]);
    if ([trap->records count] == 1) {
        KVORecord *r = [trap->records objectAtIndex: 0];
        CHECK(r->oldValue == viewB && r->newValue == win && r->currentValueInCallback == win, "case 1: viewB->win mismatch");
    }

    [trap reset];
    CHECK([win makeFirstResponder: nil], "case 1: redundant nil should return YES");
    CHECK([trap->records count] == 0, "case 1: redundant nil emitted %lu KVOs", (unsigned long) [trap->records count]);

    [win removeObserver: trap forKeyPath: @"firstResponder"];
    [win close]; [win release]; [viewA release]; [viewB release]; [trap release];
}

static void test_refused_transitions(void) {
    NSWindow *win = makeWindow();
    KVOView *viewA = [[KVOView alloc] initWithFrame: NSMakeRect(0, 0, 100, 40)];
    KVOView *viewB = [[KVOView alloc] initWithFrame: NSMakeRect(0, 50, 100, 40)];
    [[win contentView] addSubview: viewA];
    [[win contentView] addSubview: viewB];
    CHECK([win makeFirstResponder: viewA], "cases 2/3: setup viewA");

    KVOTrap *trap = [[KVOTrap alloc] init];
    [win addObserver: trap forKeyPath: @"firstResponder" options: KVO_OPTS context: NULL];

    viewA->allowsResign = NO;
    CHECK(![win makeFirstResponder: viewB], "case 2: refused resign should return NO");
    CHECK([win firstResponder] == viewA, "case 2: firstResponder should remain viewA");
    CHECK([trap->records count] == 0, "case 2: refused resign emitted %lu KVOs", (unsigned long) [trap->records count]);

    viewA->allowsResign = YES;
    viewB->allowsBecome = NO;
    [trap reset];
    CHECK(![win makeFirstResponder: viewB], "case 3: refused become should return NO");
    CHECK([win firstResponder] == win, "case 3: firstResponder should reset to win");
    CHECK([trap->records count] == 1, "case 3: expected 1 KVO on refused become, got %lu", (unsigned long) [trap->records count]);
    if ([trap->records count] == 1) {
        KVORecord *r = [trap->records objectAtIndex: 0];
        CHECK(r->oldValue == viewA && r->newValue == win && r->currentValueInCallback == win,
              "case 3: expected viewA->win, not refused viewB");
    }

    [win removeObserver: trap forKeyPath: @"firstResponder"];
    [win close]; [win release]; [viewA release]; [viewB release]; [trap release];
}

static void test_field_editor_and_end_editing(void) {
    NSWindow *win = makeWindow();
    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 160, 22)];
    [field setEditable: YES];
    [field setStringValue: @"hello"];
    [[win contentView] addSubview: field];

    KVOTrap *trap = [[KVOTrap alloc] init];
    [win addObserver: trap forKeyPath: @"firstResponder" options: KVO_OPTS context: NULL];

    CHECK([win makeFirstResponder: field], "case 4: makeFirstResponder: field");
    NSText *editor = [field currentEditor];
    CHECK(editor != nil && [win firstResponder] == editor, "case 4a: field editor missing");
    CHECK([trap->records count] == 1, "case 4a: expected 1 KVO for field, got %lu", (unsigned long) [trap->records count]);
    if ([trap->records count] == 1) {
        KVORecord *r = [trap->records objectAtIndex: 0];
        CHECK(r->oldValue == win && r->newValue == editor && r->currentValueInCallback == editor,
              "case 4a: expected win->editor after editor settled");
    }

    [trap reset];
    trap->watchedEditor = editor;
    [win endEditingFor: nil];
    trap->watchedEditor = nil;
    CHECK([win firstResponder] == win, "case 4b: firstResponder should be win");
    CHECK([trap->records count] == 1, "case 4b: expected 1 KVO for endEditingFor:, got %lu", (unsigned long) [trap->records count]);
    if ([trap->records count] == 1) {
        KVORecord *r = [trap->records objectAtIndex: 0];
        CHECK(r->oldValue == editor && r->newValue == win && r->currentValueInCallback == win, "case 4b: old/new mismatch");
        CHECK(r->editorSuperviewWasNil && r->editorDelegateWasNil, "case 4b: editor not torn down before KVO");
    }

    // Case 4c: Leaving field editor for another view notifies editor->win->viewB (observed on macOS 10.14.4 and 26.7.3).
    KVOView *viewB = [[KVOView alloc] initWithFrame: NSMakeRect(10, 50, 80, 22)];
    [[win contentView] addSubview: viewB];
    CHECK([win makeFirstResponder: field], "case 4c: re-enter field");
    editor = [field currentEditor];
    [trap reset];
    CHECK([win makeFirstResponder: viewB], "case 4c: makeFirstResponder viewB");
    CHECK([win firstResponder] == viewB, "case 4c: firstResponder should be viewB");
    CHECK([trap->records count] == 2, "case 4c: expected 2 KVOs (editor->win->viewB), got %lu", (unsigned long) [trap->records count]);
    if ([trap->records count] == 2) {
        KVORecord *r0 = [trap->records objectAtIndex: 0], *r1 = [trap->records objectAtIndex: 1];
        CHECK(r0->oldValue == editor && r0->newValue == win && r0->currentValueInCallback == win, "case 4c: r0 mismatch");
        CHECK(r1->oldValue == win && r1->newValue == viewB && r1->currentValueInCallback == viewB, "case 4c: r1 mismatch");
    }
    [viewB release];

    [win removeObserver: trap forKeyPath: @"firstResponder"];
    [win close]; [win release]; [field release]; [trap release];
}

static void test_reentrant_observer(void) {
    NSWindow *win = makeWindow();
    KVOView *viewA = [[KVOView alloc] initWithFrame: NSMakeRect(0, 0, 80, 40)];
    KVOView *viewB = [[KVOView alloc] initWithFrame: NSMakeRect(0, 50, 80, 40)];
    KVOView *viewC = [[KVOView alloc] initWithFrame: NSMakeRect(0, 100, 80, 40)];
    [[win contentView] addSubview: viewA];
    [[win contentView] addSubview: viewB];
    [[win contentView] addSubview: viewC];
    CHECK([win makeFirstResponder: viewA], "case 5: setup viewA");

    KVOTrap *trap = [[KVOTrap alloc] init];
    trap->reentrantWindow = win;
    trap->reentrantTriggerNewValue = viewB;
    trap->reentrantTargetResponder = viewC;
    [win addObserver: trap forKeyPath: @"firstResponder" options: KVO_OPTS context: NULL];

    CHECK([win makeFirstResponder: viewB], "case 5: makeFirstResponder viewB");
    CHECK([win firstResponder] == viewC, "case 5: final firstResponder should be viewC");
    CHECK([trap->records count] == 2, "case 5: expected 2 ordered KVOs, got %lu", (unsigned long) [trap->records count]);
    if ([trap->records count] == 2) {
        KVORecord *r0 = [trap->records objectAtIndex: 0], *r1 = [trap->records objectAtIndex: 1];
        CHECK(r0->oldValue == viewA && r0->newValue == viewB && r0->currentValueInCallback == viewB, "case 5: first KVO should be A->B");
        CHECK(r1->oldValue == viewB && r1->newValue == viewC && r1->currentValueInCallback == viewC, "case 5: second KVO should be B->C");
    }

    [win removeObserver: trap forKeyPath: @"firstResponder"];
    [win close]; [win release]; [viewA release]; [viewB release]; [viewC release]; [trap release];
}

static NSUInteger countMatches(NSArray *records, id obj, NSString *keyPath, id oldVal, id newVal, id expectedCur) {
    NSUInteger count = 0;
    for (KVORecord *r in records) {
        BOOL oldMatch = (oldVal == r->oldValue) || (oldVal != nil && [r->oldValue isEqual: oldVal]);
        BOOL newMatch = (newVal == r->newValue) || (newVal != nil && [r->newValue isEqual: newVal]);
        BOOL curMatch = (expectedCur == r->currentValueInCallback) ||
                        (expectedCur != nil && [r->currentValueInCallback isEqual: expectedCur]);
        if (r->object == obj && [r->keyPath isEqualToString: keyPath] && oldMatch && newMatch && curMatch)
            count++;
    }
    return count;
}

static void toggleKeyMainObservers(NSArray *targets, KVOTrap *trap, BOOL add) {
    for (id t in targets) {
        for (NSString *k in @[ @"keyWindow", @"mainWindow" ]) {
            if (add) [t addObserver: trap forKeyPath: k options: KVO_OPTS context: NULL];
            else     [t removeObserver: trap forKeyPath: k];
        }
    }
}

static NSUInteger countKeyPath(NSArray *records, NSString *keyPath) {
    NSUInteger count = 0;
    for (KVORecord *r in records)
        if ([r->keyPath isEqualToString: keyPath])
            count++;
    return count;
}

// A window system may give main status to a window together with key status, so key and main changes
// are driven together and the notifications are counted per key path.
static void test_key_and_main_window_kvo(void) {
    NSWindow *win1 = makeWindow(), *win2 = makeWindow();
    KVOTrap *trap = [[KVOTrap alloc] init];
    NSArray *targets = @[ NSApp, win1, win2 ];
    toggleKeyMainObservers(targets, trap, YES);

    [win1 orderFront: nil];
    [trap reset];
    [win1 becomeKeyWindow];
    [win1 becomeMainWindow];
    CHECK(countKeyPath(trap->records, @"keyWindow") == 2, "case 6: expected 2 keyWindow KVOs on win1 becoming key, got %lu", (unsigned long) countKeyPath(trap->records, @"keyWindow"));
    CHECK(countKeyPath(trap->records, @"mainWindow") == 2, "case 6: expected 2 mainWindow KVOs on win1 becoming main, got %lu", (unsigned long) countKeyPath(trap->records, @"mainWindow"));
    CHECK(countMatches(trap->records, NSApp, @"keyWindow", [NSNull null], win1, win1) == 1, "case 6: NSApp.keyWindow nil->win1 != 1");
    CHECK(countMatches(trap->records, win1, @"keyWindow", @NO, @YES, @YES) == 1, "case 6: win1.isKeyWindow NO->YES != 1");
    CHECK(countMatches(trap->records, NSApp, @"mainWindow", [NSNull null], win1, win1) == 1, "case 6: NSApp.mainWindow nil->win1 != 1");
    CHECK(countMatches(trap->records, win1, @"mainWindow", @NO, @YES, @YES) == 1, "case 6: win1.isMainWindow NO->YES != 1");

    [trap reset];
    [win1 becomeKeyWindow];
    [win1 becomeMainWindow];
    CHECK([trap->records count] == 0, "case 6: redundant becomeKey/Main emitted %lu KVOs", (unsigned long) [trap->records count]);

    [win2 orderFront: nil];
    [trap reset];
    [win2 becomeKeyWindow];
    [win2 becomeMainWindow];
    CHECK(countKeyPath(trap->records, @"keyWindow") == 3, "case 6: expected 3 keyWindow KVOs on win2 becoming key, got %lu", (unsigned long) countKeyPath(trap->records, @"keyWindow"));
    CHECK(countKeyPath(trap->records, @"mainWindow") == 3, "case 6: expected 3 mainWindow KVOs on win2 becoming main, got %lu", (unsigned long) countKeyPath(trap->records, @"mainWindow"));
    CHECK(countMatches(trap->records, NSApp, @"keyWindow", win1, win2, win2) == 1, "case 6: NSApp.keyWindow win1->win2 != 1");
    CHECK(countMatches(trap->records, win1, @"keyWindow", @YES, @NO, @NO) == 1, "case 6: win1.isKeyWindow YES->NO != 1");
    CHECK(countMatches(trap->records, win2, @"keyWindow", @NO, @YES, @YES) == 1, "case 6: win2.isKeyWindow NO->YES != 1");
    CHECK(countMatches(trap->records, NSApp, @"mainWindow", win1, win2, win2) == 1, "case 6: NSApp.mainWindow win1->win2 != 1");
    CHECK(countMatches(trap->records, win1, @"mainWindow", @YES, @NO, @NO) == 1, "case 6: win1.isMainWindow YES->NO != 1");
    CHECK(countMatches(trap->records, win2, @"mainWindow", @NO, @YES, @YES) == 1, "case 6: win2.isMainWindow NO->YES != 1");

    [trap reset];
    [win2 orderOut: nil];
    CHECK([NSApp keyWindow] == win1, "case 6: ordering out win2 should make visible win1 key");
    CHECK(countKeyPath(trap->records, @"keyWindow") == 3, "case 6: expected 3 keyWindow KVOs on win2 orderOut, got %lu", (unsigned long) countKeyPath(trap->records, @"keyWindow"));
    CHECK(countMatches(trap->records, NSApp, @"keyWindow", win2, win1, win1) == 1, "case 6: orderOut NSApp.keyWindow win2->win1 != 1");
    CHECK(countMatches(trap->records, win2, @"keyWindow", @YES, @NO, @NO) == 1, "case 6: orderOut win2.isKeyWindow YES->NO != 1");
    CHECK(countMatches(trap->records, win1, @"keyWindow", @NO, @YES, @YES) == 1, "case 6: orderOut win1.isKeyWindow NO->YES != 1");

    [trap reset];
    [win1 orderOut: nil];
    CHECK([NSApp keyWindow] == nil, "case 6: ordering out last window should clear NSApp.keyWindow");
    CHECK(countKeyPath(trap->records, @"keyWindow") == 2, "case 6: expected 2 keyWindow KVOs on win1 orderOut, got %lu", (unsigned long) countKeyPath(trap->records, @"keyWindow"));
    CHECK(countMatches(trap->records, NSApp, @"keyWindow", win1, [NSNull null], nil) == 1, "case 6: orderOut NSApp.keyWindow win1->nil != 1");
    CHECK(countMatches(trap->records, win1, @"keyWindow", @YES, @NO, @NO) == 1, "case 6: orderOut win1.isKeyWindow YES->NO != 1");

    toggleKeyMainObservers(targets, trap, NO);
    [win1 close]; [win2 close]; [win1 release]; [win2 release]; [trap release];
}

@interface NSApplication (KVORetainProbe)
- (void) _setKeyWindow: (NSWindow *) window;
- (void) _setMainWindow: (NSWindow *) window;
@end
@interface ReleaseProbeTrap : NSObject {
@public
    id expectedOld;
    int keyClears, mainClears;
}
@end
@implementation ReleaseProbeTrap
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object
                         change: (NSDictionary *) change context: (void *) context {
    BOOL ok = ([change objectForKey: NSKeyValueChangeOldKey] == expectedOld &&
               [change objectForKey: NSKeyValueChangeNewKey] == [NSNull null] &&
               [object valueForKeyPath: keyPath] == nil);
    if (ok && [keyPath isEqualToString: @"keyWindow"]) keyClears++;
    if (ok && [keyPath isEqualToString: @"mainWindow"]) mainClears++;
}
@end

static void test_released_key_main_window_kvo(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSWindow *win = makeWindow();
    NSUInteger rcBefore = [win retainCount];

    ReleaseProbeTrap *probe = [[ReleaseProbeTrap alloc] init];
    probe->expectedOld = win;
    [NSApp addObserver: probe forKeyPath: @"keyWindow" options: KVO_OPTS context: NULL];
    [NSApp addObserver: probe forKeyPath: @"mainWindow" options: KVO_OPTS context: NULL];

    [NSApp _setKeyWindow: win];
    [NSApp _setMainWindow: win];
    [NSApp _setKeyWindow: nil];
    [NSApp _setMainWindow: nil];
    // Assert BEFORE draining pool: autorelease or a leaked retain would inflate retainCount.
    CHECK([win retainCount] == rcBefore, "case 6b: expected retainCount %lu before pool drain, got %lu",
          (unsigned long) rcBefore, (unsigned long) [win retainCount]);
    CHECK(probe->keyClears == 1 && probe->mainClears == 1, "case 6b: expected 1 keyWindow & 1 mainWindow clear KVO (%d,%d)",
          probe->keyClears, probe->mainClears);
    CHECK([NSApp keyWindow] == nil && [NSApp mainWindow] == nil, "case 6b: NSApp key/main not cleared");

    [NSApp removeObserver: probe forKeyPath: @"keyWindow"];
    [NSApp removeObserver: probe forKeyPath: @"mainWindow"];
    [win close];
    [win release];
    [probe release];
    [pool drain];
}

static NSWindow *kvoDyingWindow = nil;
@interface KVODyingView : KVOView
@end
@implementation KVODyingView
- (void) dealloc {
    [kvoDyingWindow endEditingFor: self];
    [kvoDyingWindow makeFirstResponder: self];
    [super dealloc];
}
@end

static void test_deallocating_responder_with_kvo_observer(void) {
    NSWindow *win = makeWindow();
    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 140, 22)];
    [field setEditable: YES];
    [[win contentView] addSubview: field];
    CHECK([win makeFirstResponder: field], "case 7: setup field");
    NSText *editor = [field currentEditor];
    CHECK(editor != nil, "case 7: field editor missing");

    KVOTrap *trap = [[KVOTrap alloc] init];
    [win addObserver: trap forKeyPath: @"firstResponder" options: KVO_OPTS context: NULL];

    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
    kvoDyingWindow = win;
    KVODyingView *dying = [[KVODyingView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
    [dying release];
    kvoDyingWindow = nil;
    [inner drain];

    // endEditingFor: emits editor->win, then makeFirstResponder:self with deallocating
    // self leaves _firstResponder nil (win) and emits win->win without exposing dying.
    CHECK([win firstResponder] == win, "case 7: firstResponder should remain win after deallocating view calls");
    CHECK([trap->records count] == 2, "case 7: expected 2 KVOs (editor->win, win->win) during dealloc, got %lu",
          (unsigned long) [trap->records count]);
    BOOL sawDyingPtr = NO;
    for (KVORecord *r in trap->records) {
        CHECK(r->currentValueInCallback == win, "case 7: callback firstResponder mismatch");
        if (r->oldValue == dying || r->newValue == dying || r->currentValueInCallback == dying) sawDyingPtr = YES;
    }
    if ([trap->records count] == 2) {
        KVORecord *r0 = [trap->records objectAtIndex: 0], *r1 = [trap->records objectAtIndex: 1];
        CHECK(r0->oldValue == editor && r0->newValue == win, "case 7: r0 should be editor->win");
        CHECK(r1->oldValue == win && r1->newValue == win, "case 7: r1 should be win->win");
    }
    CHECK(!sawDyingPtr, "case 7: KVO must never expose deallocating responder");

    [win removeObserver: trap forKeyPath: @"firstResponder"];
    [win close]; [win release]; [field release]; [trap release];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    test_first_responder_transitions();
    test_refused_transitions();
    test_field_editor_and_end_editing();
    test_reentrant_observer();
    test_key_and_main_window_kvo();
    test_released_key_main_window_kvo();
    test_deallocating_responder_with_kvo_observer();
    [pool drain];
    if (failures == 0) printf("PASS\n");
    return failures ? 1 : 0;
}
