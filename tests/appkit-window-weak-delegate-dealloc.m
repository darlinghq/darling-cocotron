/*
 * Copyright (C) 2026 Cristian Magherusan-Stanciu
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// Regression tests for NSWindow zeroing weak _delegate and _windowController
// references and detaching _backgroundView's nextResponder before
// _setWindow:nil during -[NSWindow dealloc].
//
// Needs a window server. No ARC.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #cond);    \
            failures++;                                                        \
        }                                                                      \
    } while (0)

static int delegateDeallocCount = 0;

@interface WeakDelegateTestDelegate : NSObject <NSWindowDelegate> {
    NSUndoManager *_undoManager;
  @public
    BOOL _shouldClose;
    int _willCloseCount;
    int _didResizeCount;
}
- (instancetype) initWithUndoManager: (NSUndoManager *) undoManager;
@end

@implementation WeakDelegateTestDelegate

- (instancetype) initWithUndoManager: (NSUndoManager *) undoManager {
    self = [super init];
    if (self != nil) {
        _undoManager = [undoManager retain];
        _shouldClose = YES;
    }
    return self;
}

- (void) dealloc {
    delegateDeallocCount++;
    [_undoManager release];
    [super dealloc];
}

- (NSUndoManager *) windowWillReturnUndoManager: (NSWindow *) window {
    return _undoManager;
}

- (BOOL) windowShouldClose: (NSWindow *) sender {
    return _shouldClose;
}

- (void) windowWillClose: (NSNotification *) notification {
    _willCloseCount++;
}

- (void) windowDidResize: (NSNotification *) notification {
    _didResizeCount++;
}

@end

// Custom controller that intentionally does not clear [window setWindowController: nil]
// in -dealloc, to verify NSWindow holds a zeroing weak reference.
@interface CustomWindowController : NSObject
@end

@implementation CustomWindowController
@end

static int deallocUndoManagerReentries = 0;
static int windowDeallocCount = 0;
static int didMoveToNilWindowCount = 0;
static int willMoveToNilWindowCount = 0;
static BOOL sawWindowInChainOnMoveToNil = NO;
static NSUndoManager *undoManagerOnMoveToNil = nil;

@interface DeallocProbeWindow : NSWindow {
  @public
    BOOL _inDealloc;
}
@end

@implementation DeallocProbeWindow

- (void) dealloc {
    _inDealloc = YES;
    windowDeallocCount++;
    [super dealloc];
}

- (NSUndoManager *) undoManager {
    if (_inDealloc)
        deallocUndoManagerReentries++;
    return [super undoManager];
}

@end

@interface ResponderChainProbeView : NSView
@end

@implementation ResponderChainProbeView

static BOOL chainContainsWindow(NSResponder *start) {
    for (NSResponder *r = start; r != nil; r = [r nextResponder]) {
        if ([r isKindOfClass: [NSWindow class]])
            return YES;
    }
    return NO;
}

- (void) viewWillMoveToWindow: (NSWindow *) newWindow {
    [super viewWillMoveToWindow: newWindow];
    if (newWindow == nil && [self superview] != nil) {
        willMoveToNilWindowCount++;
        if (chainContainsWindow([self nextResponder]))
            sawWindowInChainOnMoveToNil = YES;
        [self undoManager];
    }
}

- (void) viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if ([self window] == nil && [self superview] != nil) {
        didMoveToNilWindowCount++;
        if (chainContainsWindow([self nextResponder]))
            sawWindowInChainOnMoveToNil = YES;
        undoManagerOnMoveToNil = [self undoManager];
    }
}

@end

static NSWindow *createDeferredWindow(void) {
    NSWindow *window = [[NSWindow alloc]
            initWithContentRect: NSMakeRect(0, 0, 200, 120)
                      styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                        backing: NSBackingStoreBuffered
                          defer: YES];
    [window setReleasedWhenClosed: NO];
    return window;
}

// The application looks for released windows at the start of an event pass, before
// the delayed updates of a window, which retain it, have run: one is not enough.
static void drainReleasedWindows(void) {
    for (int pass = 0; pass < 10; pass++) {
        [NSApp nextEventMatchingMask: NSEventMaskAny
                           untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                              inMode: NSDefaultRunLoopMode
                             dequeue: NO];
    }
}

static void testDelegateDeallocatesWhileAssigned(void) {
    NSWindow *window = createDeferredWindow();
    NSUndoManager *delegateUndo = [[NSUndoManager alloc] init];

    @autoreleasepool {
        WeakDelegateTestDelegate *delegate =
                [[WeakDelegateTestDelegate alloc] initWithUndoManager: delegateUndo];
        [window setDelegate: delegate];
        CHECK([window delegate] == delegate);
        CHECK([window undoManager] == delegateUndo);
        [delegate release];
    }

    // Weak reference must zero when delegate deallocates.
    CHECK([window delegate] == nil);

    // None of these paths may dereference the freed delegate.
    NSUndoManager *fallbackUndo = [window undoManager];
    CHECK(fallbackUndo != nil);
    CHECK(fallbackUndo != delegateUndo);
    [window setDelegate: nil];
    CHECK([window delegate] == nil);

    // Assigning a fresh delegate after the prior one freed must still work.
    WeakDelegateTestDelegate *secondDelegate =
            [[WeakDelegateTestDelegate alloc] initWithUndoManager: delegateUndo];
    [window setDelegate: secondDelegate];
    CHECK([window delegate] == secondDelegate);
    CHECK([window undoManager] == delegateUndo);

    [window setDelegate: nil];
    [secondDelegate release];
    @autoreleasepool {
        WeakDelegateTestDelegate *thirdDelegate =
                [[WeakDelegateTestDelegate alloc] initWithUndoManager: delegateUndo];
        [window setDelegate: thirdDelegate];
        CHECK([window delegate] == thirdDelegate);
        [thirdDelegate release];
    }
    CHECK([window delegate] == nil);

    // Replacing or setting a delegate must not autorelease it in the caller's pool.
    delegateDeallocCount = 0;
    WeakDelegateTestDelegate *unpooled1 =
            [[WeakDelegateTestDelegate alloc] initWithUndoManager: delegateUndo];
    [window setDelegate: unpooled1];
    WeakDelegateTestDelegate *unpooled2 =
            [[WeakDelegateTestDelegate alloc] initWithUndoManager: delegateUndo];
    [window setDelegate: unpooled2];
    [unpooled1 release];
    CHECK(delegateDeallocCount == 1);
    [unpooled2 release];
    CHECK(delegateDeallocCount == 2);
    CHECK([window delegate] == nil);

    [window performClose: nil];
    CHECK([window tryToPerform: @selector(windowWillClose:) with: nil] == NO);
    [window doCommandBySelector: @selector(windowWillClose:)];
    [window fieldEditor: YES forObject: nil];
    [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidResizeNotification
                                                        object: window];

    [delegateUndo release];
    [window release];
    drainReleasedWindows();
}

static void testWindowControllerDeallocatesWhileAssigned(void) {
    NSWindow *window = createDeferredWindow();

    @autoreleasepool {
        NSWindowController *wc = [[NSWindowController alloc] initWithWindow: window];
        CHECK([window windowController] == wc);
        [wc release];
    }
    CHECK([window windowController] == nil);

    @autoreleasepool {
        CustomWindowController *customWC = [[CustomWindowController alloc] init];
        [window setWindowController: (NSWindowController *) customWC];
        CHECK([window windowController] == customWC);
        [customWC release];
    }
    CHECK([window windowController] == nil);
    [window performClose: nil];

    [window release];
    drainReleasedWindows();
}

static void testWindowDeallocatesBeforeDelegateAndController(void) {
    windowDeallocCount = 0;
    NSUndoManager *delegateUndo = [[NSUndoManager alloc] init];
    WeakDelegateTestDelegate *delegate =
            [[WeakDelegateTestDelegate alloc] initWithUndoManager: delegateUndo];
    CustomWindowController *customWC = [[CustomWindowController alloc] init];

    @autoreleasepool {
        DeallocProbeWindow *window = [[DeallocProbeWindow alloc]
                initWithContentRect: NSMakeRect(0, 0, 200, 120)
                          styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                            backing: NSBackingStoreBuffered
                              defer: YES];
        [window setReleasedWhenClosed: NO];
        [window setDelegate: delegate];
        [window setWindowController: (NSWindowController *) customWC];
        CHECK([window delegate] == delegate);
        CHECK([window windowController] == customWC);
        [window release];
        drainReleasedWindows();
    }
    CHECK(windowDeallocCount == 1);

    // Window deallocation must unregister the living delegate from NSNotificationCenter
    // so broadcast notifications and future windows cannot hit it.
    [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidResizeNotification
                                                        object: nil];
    CHECK(delegate->_didResizeCount == 0);

    NSWindow *secondWindow = createDeferredWindow();
    [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidResizeNotification
                                                        object: secondWindow];
    CHECK(delegate->_didResizeCount == 0);
    [secondWindow release];
    drainReleasedWindows();

    // Releasing delegate and controller after window dealloc must not write
    // into freed window storage.
    [delegate release];
    [customWC release];
    [delegateUndo release];
}

static void testSubviewDoesNotReenterDeallocatingWindow(void) {
    deallocUndoManagerReentries = 0;
    windowDeallocCount = 0;
    didMoveToNilWindowCount = 0;
    willMoveToNilWindowCount = 0;
    sawWindowInChainOnMoveToNil = NO;
    undoManagerOnMoveToNil = nil;

    @autoreleasepool {
        DeallocProbeWindow *window = [[DeallocProbeWindow alloc]
                initWithContentRect: NSMakeRect(0, 0, 200, 120)
                          styleMask: NSWindowStyleMaskTitled
                            backing: NSBackingStoreBuffered
                              defer: YES];
        [window setReleasedWhenClosed: NO];

        ResponderChainProbeView *probe =
                [[ResponderChainProbeView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
        [[window contentView] addSubview: probe];
        CHECK([probe nextResponder] == [window contentView]);
        CHECK([[window contentView] nextResponder] != nil);
        CHECK([[[window contentView] nextResponder] nextResponder] == window);
        CHECK([probe undoManager] == [window undoManager]);
        CHECK(deallocUndoManagerReentries == 0);

        [probe release];
        [window release];
        drainReleasedWindows();
    }

    CHECK(windowDeallocCount == 1);
    CHECK(willMoveToNilWindowCount == 1);
    CHECK(didMoveToNilWindowCount == 1);
    CHECK(!sawWindowInChainOnMoveToNil);
    CHECK(undoManagerOnMoveToNil == nil);
    CHECK(deallocUndoManagerReentries == 0);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testDelegateDeallocatesWhileAssigned();
        testWindowControllerDeallocatesWhileAssigned();
        testWindowDeallocatesBeforeDelegateAndController();
        testSubviewDoesNotReenterDeallocatingWindow();
    }
    if (failures > 0) {
        printf("appkit-window-weak-delegate-dealloc: FAIL (%d failures)\n", failures);
        return 1;
    }
    printf("appkit-window-weak-delegate-dealloc: PASS\n");
    return 0;
}
