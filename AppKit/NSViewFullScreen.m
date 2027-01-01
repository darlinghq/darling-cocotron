// Copyright (C) 2026 Darling contributors
//
// -[NSView enterFullScreenMode:withOptions:]: the view is moved into a borderless window that covers the screen, and a
// plain view holds its old place until exit, so that the parent keeps the position and resizes it.
// NSWindowStyleMaskFullScreen has the window system, a tiling compositor included, put the window in full screen, and
// the view follows whatever size it gets. Wayland chooses the output itself. NSFullScreenModeSetting (a display mode)
// and NSFullScreenModeAllScreens (other screens are left as they are) are not honoured. GUESS, not checked on macOS: a
// second enter answers NO and a nil screen stands for the view's screen.
// Test: tests/appkit-view-full-screen-mode.m

#import <AppKit/NSApplication.h>
#import <AppKit/NSBox.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSLayoutGuide.h>
#import <AppKit/NSScreen.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSSplitView.h>
#import <AppKit/NSStackView.h>
#import <AppKit/NSText.h>
#import <AppKit/NSWindow.h>
#import <objc/runtime.h>

static char fullScreenKey;

// Views in full screen that set presentation options, and the options from before the first of them.
static NSUInteger optionsHolders;
static NSApplicationPresentationOptions optionsBefore;

// NSStackView.m and NSSplitView.m
@interface NSView (NSViewFullScreenArrangement)
- (NSArray *) _arrangementConstraints;
- (void) _replaceArrangedView: (NSView *) old withView: (NSView *) view;
@end

// NSSplitView.m; the public setter raises for a split view that an NSSplitViewController manages.
@interface NSSplitView (NSViewFullScreen)
- (void) _setHoldingPriority: (NSLayoutPriority) priority
                  forSubview: (NSView *) subview
            recordingLengths: (BOOL) recordLengths;
@end

@interface _NSViewFullScreenWindow : NSWindow
@end

@implementation _NSViewFullScreenWindow
// A borderless window refuses the keyboard by default.
- (BOOL) canBecomeKeyWindow {
    return YES;
}
@end

@interface NSWindow (NSViewFullScreen)
- (void) _replaceContentViewForFullScreen: (NSView *) view;
@end

@implementation NSWindow (NSViewFullScreen)
// Not -setContentView:, which would also drop the window's content view controller.
- (void) _replaceContentViewForFullScreen: (NSView *) view {
    [view retain];
    [_contentView removeFromSuperview];
    [_contentView release];
    _contentView = view;
    [_backgroundView addSubview: view];
}
@end

static BOOL isDocumentView(NSView *parent, NSView *view) {
    return [parent isKindOfClass: [NSClipView class]] && [(NSClipView *) parent documentView] == view;
}

// Puts `view` where `old` is, through the parent's own setter where it keeps a reference, with old's frame and mask. The
// view has them before it goes in, or a stack or split view would make room for its full screen size.
static void takePlace(NSView *view, NSView *old) {
    NSView *parent = [old superview];
    NSRect frame = [old frame];
    NSAutoresizingMaskOptions mask = [old autoresizingMask];

    [view setFrame: frame];
    [view setAutoresizingMask: mask];
    if ([[old window] contentView] == old) {
        [[old window] _replaceContentViewForFullScreen: view];
    } else if ([parent isKindOfClass: [NSBox class]] && [(NSBox *) parent contentView] == old) {
        [(NSBox *) parent setContentView: view];
    } else if (isDocumentView(parent, old)) {
        NSClipView *clip = (NSClipView *) parent;
        NSScrollView *scroll = (NSScrollView *) [clip superview];
        NSPoint origin = [clip bounds].origin;

        if ([scroll isKindOfClass: [NSScrollView class]] && [scroll contentView] == clip) {
            [scroll setDocumentView: view];
        } else {
            [clip setDocumentView: view];
            scroll = nil;
        }
        [clip scrollToPoint: origin];
        [scroll reflectScrolledClipView: clip];
    } else if ([parent isKindOfClass: [NSStackView class]]) {
        [parent _replaceArrangedView: old withView: view];
    } else if ([parent isKindOfClass: [NSSplitView class]]) {
        NSSplitView *split = (NSSplitView *) parent;
        NSUInteger index = [[split arrangedSubviews] indexOfObjectIdenticalTo: old];
        NSLayoutPriority holding = index != NSNotFound ? [split holdingPriorityForSubviewAtIndex: index]
                                                       : NSLayoutPriorityDefaultLow;

        [split replaceSubview: old with: view];
        if (![split arrangesAllSubviews] && index != NSNotFound)
            [split insertArrangedSubview: view atIndex: index];
        if (index != NSNotFound)
            [split _setHoldingPriority: holding forSubview: view recordingLengths: NO];
    } else {
        [parent replaceSubview: old with: view];
    }
    [view setFrame: frame];
    [view setAutoresizingMask: mask];
}

@class _NSViewFullScreenState;

// The content view of the full screen window: notices that the application takes the view away.
@interface _NSViewFullScreenContainer : NSView {
@public
    _NSViewFullScreenState *_state;
}
@end

// Lives from enter to exit. It retains the view, which holds it as an associated object.
@interface _NSViewFullScreenState : NSObject {
@public
    NSView *_view;
    NSWindow *_window;
    _NSViewFullScreenContainer *_container;
    // Holds the view's old place; nil for a view that had no superview.
    NSView *_placeholder;
    NSView *_formerResponder;
    NSRect _frame;
    NSAutoresizingMaskOptions _mask;
    BOOL _translates;
    BOOL _setsOptions;
    // Each entry is a constraint and the views it relates, retained until it can be activated again.
    NSMutableArray *_constraints;
    // An exit asked for while the view is on its way in is done once it has arrived.
    BOOL _entering;
    BOOL _exitWanted;
    BOOL _finished;
}
- (void) finish;
- (void) viewMayHaveLeft;
@end

@implementation _NSViewFullScreenContainer
- (void) willRemoveSubview: (NSView *) subview {
    [super willRemoveSubview: subview];
    if (_state != nil && subview == _state->_view && !_state->_finished)
        [_state performSelector: @selector(viewMayHaveLeft)
                     withObject: nil
                     afterDelay: 0
                        inModes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}
@end

static NSView *viewOfItem(id item) {
    return [item isKindOfClass: [NSLayoutGuide class]] ? [(NSLayoutGuide *) item owningView] : item;
}

static NSView *rootOfView(NSView *view) {
    while ([view superview] != nil)
        view = [view superview];
    return view;
}

@implementation _NSViewFullScreenState

- (instancetype) initWithView: (NSView *) view screen: (NSScreen *) screen {
    if ((self = [super init]) == nil)
        return nil;
    _view = [view retain];
    _constraints = [[NSMutableArray alloc] init];
    _window = [[_NSViewFullScreenWindow alloc]
            initWithContentRect: [screen frame]
                      styleMask: NSWindowStyleMaskBorderless | NSWindowStyleMaskFullScreen
                        backing: NSBackingStoreBuffered
                          defer: YES];
    [_window setReleasedWhenClosed: NO];
    [_window setBackgroundColor: [NSColor blackColor]];
    return self;
}

- (void) dealloc {
    [_view release];
    [_window release];
    [_container release];
    [_placeholder release];
    [_formerResponder release];
    [_constraints release];
    [super dealloc];
}

// Taking a view out of its superview deactivates the constraints of its ancestors that name it or a view in it. Those
// a stack or split view made for its arrangement are left to it: it makes new ones.
- (void) rememberConstraints {
    for (NSView *ancestor = [_view superview]; ancestor != nil; ancestor = [ancestor superview]) {
        NSArray *arrangement = [ancestor respondsToSelector: @selector(_arrangementConstraints)]
                ? [ancestor _arrangementConstraints] : nil;
        for (NSLayoutConstraint *constraint in [ancestor constraints]) {
            if (arrangement != nil && [arrangement indexOfObjectIdenticalTo: constraint] != NSNotFound)
                continue;
            NSView *first = viewOfItem([constraint firstItem]);
            NSView *second = viewOfItem([constraint secondItem]);
            if ([first isDescendantOf: _view] || [second isDescendantOf: _view])
                [_constraints addObject: [NSArray arrayWithObjects: constraint, first, second, nil]];
        }
    }
}

- (void) enter {
    NSWindow *oldWindow = [_view window];
    id former = [oldWindow firstResponder];
    if ([former isKindOfClass: [NSText class]] && [former isFieldEditor])
        former = [former delegate];
    if ([former isKindOfClass: [NSView class]])
        _formerResponder = [former retain];
    NSView *responder = [_formerResponder isDescendantOf: _view] ? _formerResponder
                        : [_view acceptsFirstResponder] ? _view : nil;

    // Application code runs in here. If it raises, the view is put back and the exception goes on.
    BOOL entered = NO;
    _entering = YES;
    @try {
        _frame = [_view frame];
        _mask = [_view autoresizingMask];
        _translates = [_view translatesAutoresizingMaskIntoConstraints];
        [self rememberConstraints];

        _container = [[_NSViewFullScreenContainer alloc] initWithFrame: [[_window contentView] frame]];
        _container->_state = self;
        [_window setContentView: _container];
        [_window setAcceptsMouseMovedEvents: [oldWindow acceptsMouseMovedEvents]];
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(windowWillClose:)
                                                     name: NSWindowWillCloseNotification
                                                   object: _window];

        if ([_view superview] != nil) {
            _placeholder = [[NSView alloc] initWithFrame: _frame];
            [_placeholder setHidden: [_view isHidden]];
            takePlace(_placeholder, _view);
        }
        // Read again once it has left: a stack view gives up its hold on the setting when the view leaves it.
        _translates = [_view translatesAutoresizingMaskIntoConstraints];
        [_view setTranslatesAutoresizingMaskIntoConstraints: YES];
        [_view setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [_container addSubview: _view];
        [_view setFrame: [_container bounds]];

        if (!_exitWanted) {
            [_window makeKeyAndOrderFront: nil];
            if (responder != nil)
                [_window makeFirstResponder: responder];
        }
        entered = YES;
    } @finally {
        _entering = NO;
        if (!entered || _exitWanted)
            [self finish];
    }
}

- (void) putViewBack {
    // The application may have moved the view, or given the old place to another one.
    BOOL here = [_view superview] == _container;

    if (here && [_placeholder superview] != nil) {
        takePlace(_view, _placeholder);
        [_view setTranslatesAutoresizingMaskIntoConstraints: _translates];
        for (NSArray *entry in _constraints) {
            NSUInteger i;
            for (i = 1; i < [entry count]; i++)
                if (rootOfView([entry objectAtIndex: i]) != rootOfView(_view))
                    break;
            if (i == [entry count])
                [[entry objectAtIndex: 0] setActive: YES];
        }
        return;
    }

    [_view setAutoresizingMask: _mask];
    [_view setTranslatesAutoresizingMaskIntoConstraints: _translates];
    if (here) {
        [_view removeFromSuperview];
        [_view setFrame: _frame];
    }
    if (isDocumentView([_placeholder superview], _placeholder))
        [(NSClipView *) [_placeholder superview] setDocumentView: nil];
    else if ([[_placeholder window] contentView] != _placeholder)
        [_placeholder removeFromSuperview];
}

- (void) finish {
    if (_entering) {
        _exitWanted = YES;
        return;
    }
    if (_finished)
        return;
    _finished = YES;
    [[self retain] autorelease];
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    // Views may leave in another order than they came: only the last one restores.
    if (_setsOptions && --optionsHolders == 0)
        [NSApp setPresentationOptions: optionsBefore];
    @try {
        BOOL here = [_view superview] == _container;
        [self putViewBack];

        NSWindow *window = here ? [_view window] : nil;
        if ([_formerResponder window] == window && [window firstResponder] == window)
            [window makeFirstResponder: _formerResponder];
        if ([window isVisible])
            [window makeKeyAndOrderFront: nil];
    } @finally {
        _container->_state = nil;
        [_window orderOut: nil];
        objc_setAssociatedObject(_view, &fullScreenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

- (void) viewMayHaveLeft {
    if ([_view window] != _window)
        [self finish];
}

- (void) windowWillClose: (NSNotification *) note {
    [self finish];
}

- (void) screensChanged: (NSNotification *) note {
    NSScreen *screen = [_window screen] ?: [NSScreen mainScreen];
    if (screen != nil)
        [_window setFrame: [screen frame] display: YES];
}

@end

BOOL NSViewIsInFullScreen(NSView *view) {
    _NSViewFullScreenState *state = objc_getAssociatedObject(view, &fullScreenKey);
    return state != nil && !state->_exitWanted && [view window] == state->_window;
}

void NSViewExitFullScreen(NSView *view) {
    [(_NSViewFullScreenState *) objc_getAssociatedObject(view, &fullScreenKey) finish];
}

// For NSStackView.m, whose calls may name a view that is in full screen.
NSView *NSViewFullScreenPlaceholder(NSView *view) {
    _NSViewFullScreenState *state = objc_getAssociatedObject(view, &fullScreenKey);
    return state != nil ? state->_placeholder : nil;
}

BOOL NSViewEnterFullScreen(NSView *view, NSScreen *screen, NSDictionary *options) {
    _NSViewFullScreenState *state = objc_getAssociatedObject(view, &fullScreenKey);
    // Nor while it is on its way in or back.
    if (NSViewIsInFullScreen(view) || (state != nil && (state->_entering || state->_finished)))
        return NO;
    // One may be left from a view that was just taken out of its full screen window.
    [state finish];

    // The frame view of a window has no superview and cannot leave it.
    if ([view window] != nil && [view superview] == nil)
        return NO;
    if (screen == nil)
        screen = [[view window] screen];
    if (screen == nil)
        screen = [NSScreen mainScreen];
    if (screen == nil)
        return NO;

    // First, as an invalid combination raises.
    NSNumber *wanted = [options objectForKey: NSFullScreenModeApplicationPresentationOptions];
    if (wanted != nil) {
        NSApplicationPresentationOptions before = [NSApp presentationOptions];
        [NSApp setPresentationOptions: [wanted unsignedIntegerValue]];
        if (optionsHolders++ == 0)
            optionsBefore = before;
    }

    state = [[[_NSViewFullScreenState alloc] initWithView: view screen: screen] autorelease];
    state->_setsOptions = wanted != nil;
    NSNumber *level = [options objectForKey: NSFullScreenModeWindowLevel];
    if (level != nil)
        [state->_window setLevel: [level integerValue]];
    objc_setAssociatedObject(view, &fullScreenKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [[NSNotificationCenter defaultCenter] addObserver: state
                                             selector: @selector(screensChanged:)
                                                 name: NSApplicationDidChangeScreenParametersNotification
                                               object: nil];
    [state enter];
    return YES;
}
