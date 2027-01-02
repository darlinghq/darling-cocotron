/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>
                 2009 Markus Hitter <mah@jump-ing.de>

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/DarlingWindowPresenter.h>
#if __BLOCKS__
#import <dispatch/dispatch.h>
#endif
#import <Foundation/FoundationErrors.h>
#import <Foundation/NSScriptCommand.h>
#import <AppKit/NSDraggingItem.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSOpenGLView.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSButtonCell.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSDisplay.h>
#import <AppKit/NSDraggingManager.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSEvent_mouse.h>
#import <AppKit/NSEvent_CoreGraphics.h>
#import <AppKit/NSEvent_touch.h>
#import <AppKit/NSTouchBackend.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSImageView.h>
#import <AppKit/NSMainMenuView.h>
#import "NSViewLayoutInternal.h"
#import "private-include/AppKit/NSMenuBarController.h"
#import <AppKit/NSGlobalMenu+Private.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPanel.h>
#import <AppKit/NSMenuWindow.h>
#import <AppKit/NSPopUpWindow.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSScreen.h>
#import <AppKit/NSSheetContext.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSThemeFrame.h>
#import <AppKit/NSToolTipWindow.h>
#import <AppKit/NSToolbar.h>
#import <AppKit/NSToolbar-Private.h>
#import <AppKit/NSTrackingArea.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow-Private.h>
#import <Onyx2D/O2Context.h>
#import <AppKit/NSViewController-Private.h>
#import <AppKit/NSLinkedOnOrAfter.h>
#import "NSWindowFullSizeContent.h"
#import <AppKit/NSLayoutAnchor.h>
#import <AppKit/NSLayoutGuide.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSWindowTabGroup+Private.h>
#import <AppKit/NSWindowTab.h>
#import "DarlingLayout.h"
#import "NSViewLayoutInternal.h"
#import "NSAccessibilityServer.h"
#import "NSControl-Private.h"
#import "NSWindowOutline.h"
#import "NSDelegateNotifications.h"
#import "NSDisplayLinkInternal.h"
#import "DarlingWindowPresentation.h"
#import <AppKit/NSWindowAnimationContext.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CGWindowPrivate.h>
#import <CoreGraphics/CGSWindow.h>
#import <CoreGraphics/CGSNativeConnection.h>
#import <CoreGraphics/CGWindow.h>
#import <CoreGraphics/CGDirectDisplay.h>
#include <unistd.h>
#include <math.h>
#import <objc/runtime.h>
#import <objc/objc-internal.h>
#import "NSGestureRecognizer-Private.h"
#import "NSPopover-Private.h"
#import "private-include/AppKit/NSEventTime.h"
#include <pthread.h>
#import <AppKit/NSPrivateConstants.h>

// The Window Manager of HIToolbox, for -windowRef
extern void *_HIWindowCreateForeign(CGSWindowID wid, const Rect *content);
extern void _HIWindowSetForeignContent(void *window, const Rect *content);
extern void _HIWindowDisposeForeign(void *window);

static id<DarlingWindowPresenter> windowPresenter;

void DarlingSetWindowPresenter(id<DarlingWindowPresenter> presenter) {
    windowPresenter = presenter;
}

id<DarlingWindowPresenter> DarlingGetWindowPresenter(void) {
    return windowPresenter;
}

const NSNotificationName NSWindowDidBecomeKeyNotification =
        @"NSWindowDidBecomeKeyNotification";
const NSNotificationName NSWindowDidResignKeyNotification =
        @"NSWindowDidResignKeyNotification";
const NSNotificationName NSWindowDidBecomeMainNotification =
        @"NSWindowDidBecomeMainNotification";
const NSNotificationName NSWindowDidResignMainNotification =
        @"NSWindowDidResignMainNotification";
const NSNotificationName NSWindowWillMiniaturizeNotification =
        @"NSWindowWillMiniaturizeNotification";
const NSNotificationName NSWindowDidMiniaturizeNotification =
        @"NSWindowDidMiniaturizeNotification";
const NSNotificationName NSWindowDidDeminiaturizeNotification =
        @"NSWindowDidDeminiaturizeNotification";
const NSNotificationName NSWindowDidMoveNotification =
        @"NSWindowDidMoveNotification";
const NSNotificationName NSWindowDidResizeNotification =
        @"NSWindowDidResizeNotification";
const NSNotificationName NSWindowDidUpdateNotification =
        @"NSWindowDidUpdateNotification";
const NSNotificationName NSWindowWillCloseNotification =
        @"NSWindowWillCloseNotification";
const NSNotificationName NSWindowWillMoveNotification =
        @"NSWindowWillMoveNotification";
const NSNotificationName NSWindowWillStartLiveResizeNotification =
        @"NSWindowWillStartLiveResizeNotification";
const NSNotificationName NSWindowDidEndLiveResizeNotification =
        @"NSWindowDidEndLiveResizeNotification";
const NSNotificationName NSWindowWillBeginSheetNotification =
        @"NSWindowWillBeginSheetNotification";

const NSNotificationName NSWindowWillAnimateNotification =
        @"NSWindowWillAnimateNotification";
const NSNotificationName NSWindowAnimatingNotification =
        @"NSWindowAnimatingNotification";
const NSNotificationName NSWindowDidAnimateNotification =
        @"NSWindowDidAnimateNotification";

const NSNotificationName NSWindowDidChangeBackingPropertiesNotification =
        @"NSWindowDidChangeBackingPropertiesNotification";
// Not in the macOS SDK: posted when the window's contents move into or out
// of a layer surface. Windows here are never hosted in one, so it is never
// posted. The name is the one macOS 26.7.3 gives it.
const NSNotificationName _NSWindowDidChangeContentsHostedInLayerSurfaceNotification =
        @"_NSWindowDidChangeContentsHostedInLayerSurfaceNotification";
const NSNotificationName NSWindowDidChangeScreenProfileNotification =
        @"NSWindowDidChangeScreenProfileNotification";
NSString *const NSBackingPropertyOldScaleFactorKey =
        @"NSBackingPropertyOldScaleFactorKey";
const NSNotificationName NSWindowDidChangeOcclusionStateNotification =
        @"NSWindowDidChangeOcclusionStateNotification";
const NSNotificationName NSWindowDidChangeScreenNotification =
        @"NSWindowDidChangeScreenNotification";
const NSNotificationName NSWindowDidEndSheetNotification =
        @"NSWindowDidEndSheetNotification";
const NSNotificationName NSWindowDidEnterFullScreenNotification =
        @"NSWindowDidEnterFullScreenNotification";
const NSNotificationName NSWindowDidExitFullScreenNotification =
        @"NSWindowDidExitFullScreenNotification";
const NSNotificationName NSWindowDidOrderOffScreenNotification =
        @"NSWindowDidOrderOffScreenNotification";
const NSNotificationName NSWindowDidOrderOnScreenNotification =
        @"_NSWindowDidBecomeVisible";
// Not in the macOS SDK either. The names are the ones macOS 26.7.3 and
// Mac OS X 10.14.4 give them; the first does not match its symbol.
const NSNotificationName NSWindowWillOrderOnScreenNotification = @"_NSWindowWillBecomeVisible";
const NSNotificationName NSWindowWillOrderOffScreenNotification =
        @"NSWindowWillOrderOffScreenNotification";
const NSNotificationName NSWindowWillEnterFullScreenNotification =
        @"NSWindowWillEnterFullScreenNotification";
const NSNotificationName NSWindowWillExitFullScreenNotification =
        @"NSWindowWillExitFullScreenNotification";
const NSNotificationName NSWindowDidExposeNotification =
        @"NSWindowDidExposeNotification";
const NSNotificationName NSWindowWillEnterVersionBrowserNotification =
        @"NSWindowWillEnterVersionBrowserNotification";
const NSNotificationName NSWindowDidEnterVersionBrowserNotification =
        @"NSWindowDidEnterVersionBrowserNotification";
const NSNotificationName NSWindowWillExitVersionBrowserNotification =
        @"NSWindowWillExitVersionBrowserNotification";
const NSNotificationName NSWindowDidExitVersionBrowserNotification =
        @"NSWindowDidExitVersionBrowserNotification";

@interface CGWindow (cgsWindow)
- (CGSWindow *) cgsWindow;
@end

@interface CGWindow (private)
- (void) dirtyRect: (CGRect) rect;
- (O2Context *) cgContext;
@end

@interface NSLayoutGuide (NSWindowContentLayoutGuide)
- (void) setFrame: (NSRect) frame;
@end

@interface NSView (NSToolbarTrackingSeparators)
- (void) _layoutForTrackingSeparators; // NSToolbarView
@end

@interface NSToolbar (NSToolbar_privateForWindow)
- (void) _setWindow: (NSWindow *) window;
- (NSView *) _view;
- (CGFloat) visibleHeight;
- (void) layoutFrameSizeWithWidth: (CGFloat) width;
@end

@interface NSWindow ()

- (NSRect) zoomedFrame;
- (void) _updateOcclusionState;
- (NSArray *) _willChangeViewAppearanceForVisible: (BOOL) visible;
- (void) _willOrderOnScreen: (BOOL) visible;
- (NSResponder *) _currentFirstResponder;
- (void) _setCurrentFirstResponder: (NSResponder *) responder;

- (BOOL) hasMainMenu;
- (BOOL) _menuStripPossible;
- (BOOL) _hasMenuItemsToShow;
- (void) _updateMenuViewForInvisibleTitlebar;
- (NSRect) _restoredFrameFromSavedFrame: (NSRect) saved;
- (void) _sizeLimitsChanged;
- (void) _updateMenuViewForFullScreen;
- (BOOL) _participatesInTabbing;
- (void) _titlebarVisibilityChanged;
- (void) _updateTitlebarContents;
- (void) _toolbarStyleMayHaveChanged;
- (void) textInputFirstResponderChanged;
- (BOOL) _hasEstablishedKeyViewLoop;
- (void) _establishFirstResponder;
- (void) _keepFirstResponderWhenMadeKey;
- (NSView *) _firstKeyViewInReadingOrder;
- (void) _makeFirstResponder: (NSResponder *) responder selecting: (NSSelectionDirection) direction;
- (void) _passKeyToFrontmostWindow;
- (DarlingWindowTraits) _windowTraits;
@end

@interface NSApplication (private)
- (void) _setMainWindow: (NSWindow *) window;
- (void) _setKeyWindow: (NSWindow *) window;
- (NSWindow *) _windowWithKeyStatus;
- (NSWindow *) _windowWithMainStatus;
- (void) _updateSecureEventInput;
@end

@interface _NSKeyViewPosition : NSObject {
    NSView *_view;
    NSRect _rect;
}

+ (NSArray *) sortedKeyViewPositionsWithView: (NSView *) view;

- initWithView: (NSView *) view;

- (NSView *) view;

@end

@implementation _NSKeyViewPosition

// The loop a window builds for itself visits a view, then its subviews, each level in reading order: rows from
// the top down, left to right inside a row; a view belongs to the row of the highest one remaining when
// their vertical extents overlap (views that only touch are in different rows). Black-box observation on
// macOS 26.7.3 and 10.14.4 (tier 2, mac-probes p794c): a left view whose top is up to 23 points below the top
// of a right view 24 points tall comes first, from 24 points on (the extents only touch) it comes second; a
// view of a third row whose extent overlaps only the second member of a row is not part of that row; the
// subviews of a container are visited before the views that come after the container.
// Test: appkit-window-recalculate-key-view-loop-order.m
// Orders of the key view positions; equal ones keep their order in the array before the sort (the context).
static NSComparisonResult keepOrder(id a, id b, NSArray *before) {
    NSUInteger ia = [before indexOfObjectIdenticalTo: a], ib = [before indexOfObjectIdenticalTo: b];
    return ia < ib ? NSOrderedAscending : (ia > ib ? NSOrderedDescending : NSOrderedSame);
}

static NSInteger compareTops(id a, id b, void *before) {
    CGFloat top = NSMaxY(((_NSKeyViewPosition *) a)->_rect), otherTop = NSMaxY(((_NSKeyViewPosition *) b)->_rect);

    return top > otherTop ? NSOrderedAscending : (top < otherTop ? NSOrderedDescending : keepOrder(a, b, before));
}

static NSInteger compareLefts(id a, id b, void *before) {
    CGFloat left = NSMinX(((_NSKeyViewPosition *) a)->_rect), otherLeft = NSMinX(((_NSKeyViewPosition *) b)->_rect);

    return left < otherLeft ? NSOrderedAscending : (left > otherLeft ? NSOrderedDescending : keepOrder(a, b, before));
}

// The view a control puts its field editor in while it is edited: the editor itself, or the clip view that holds it. The loop
// does not visit it, so a loop calculated while a field is being edited links the field to the next one, as it does
// otherwise. Black-box observation on macOS 10.14.4 (tier 2): a shown window that recalculates its loop automatically
// and one that is asked with -recalculateKeyViewLoop link a field to the next field while it is the first responder, with
// the editor inside it, and other subviews of a field (a plain view, a button) are visited. macOS 26.7.3 shows the same for
// the automatic loop; its text fields also hold subviews of their own that an explicit recalculation visits.
// Test: appkit-window-recalculate-key-view-loop-order.m (field editor case)
static BOOL hostsFieldEditor(NSView *view) {
    if ([view isKindOfClass: [NSClipView class]])
        view = [(NSClipView *) view documentView];
    return [view isKindOfClass: [NSText class]] && [(NSText *) view isFieldEditor];
}

+ (void) addKeyViewPositionsWithView: (NSView *) view
                             toArray: (NSMutableArray *) array
{
    NSMutableArray *remaining = [NSMutableArray array];

    [array addObject: [[[_NSKeyViewPosition alloc] initWithView: view]
                              autorelease]];

    for (NSView *child in [view subviews])
        if (!hostsFieldEditor(child))
            [remaining addObject: [[[_NSKeyViewPosition alloc] initWithView: child]
                                          autorelease]];

    // Highest first; the sort is stable for equal tops.
    [remaining sortUsingFunction: compareTops context: [NSArray arrayWithArray: remaining]];

    while ([remaining count] > 0) {
        _NSKeyViewPosition *leader = [remaining objectAtIndex: 0];
        NSMutableArray *row = [NSMutableArray array];

        for (_NSKeyViewPosition *candidate in remaining)
            if (candidate == leader ||
                (NSMinY(candidate->_rect) < NSMaxY(leader->_rect) &&
                 NSMaxY(candidate->_rect) > NSMinY(leader->_rect)))
                [row addObject: candidate];
        [remaining removeObjectsInArray: row];
        [row sortUsingFunction: compareLefts context: [NSArray arrayWithArray: row]];
        for (_NSKeyViewPosition *position in row)
            [self addKeyViewPositionsWithView: position->_view toArray: array];
    }
}

+ (NSArray *) sortedKeyViewPositionsWithView: (NSView *) view {
    NSMutableArray *result = [NSMutableArray array];

    [self addKeyViewPositionsWithView: view toArray: result];

    return result;
}

- (instancetype) initWithView: (NSView *) view {
    _view = view;
    _rect = [[_view superview] convertRect: [_view frame] toView: nil];
    return self;
}

- (NSView *) view {
    return _view;
}

@end

#if __BLOCKS__
// Modal delegate that hands the return code of a sheet to a completion handler.
@interface NSWindowSheetCompletion : NSObject {
    void (^_handler)(NSInteger returnCode);
}
@end
#endif /* __BLOCKS__ */

@interface NSView (NSWindowBackingProperties)
- (void) _backingPropertiesDidChange;
- (void) _layersInheritBackingScale;
- (void) _updateLayerContextFrames;
@end

@interface NSOpenGLContext (FullScreenUpdate)
+ (void) _updateContextsAttachedToWindow: (NSWindow *) window;
@end

@interface NSView (NativeSubWindows)
- (CGSubWindow *) _layerContextSubWindow;
@end

@interface NSOpenGLContext (NativeSubWindows)
+ (NSArray *) _contextsAttachedToWindow: (NSWindow *) window;
- (CGSubWindow *) _presentationSubwindow;
- (CGSubWindow *) _presentationSubwindowForWindow: (NSWindow *) window;
@end

#if __BLOCKS__

@interface NSView (NSWindowDisplayPass)
- (void) _displayIfNeededUntilSettled;
@end

@implementation NSWindowSheetCompletion

- initWithHandler: (void (^)(NSInteger returnCode)) handler {
    if ((self = [super init]))
        _handler = [handler copy];
    return self;
}

- (void) dealloc {
    [_handler release];
    [super dealloc];
}

- (void) sheetDidEnd: (NSWindow *) sheet
          returnCode: (NSInteger) returnCode
         contextInfo: (void *) contextInfo
{
    if (_handler != nil)
        _handler(returnCode);
    // NSSheetContext doesn't retain its delegate, so this balances the alloc
    // in -beginSheet:completionHandler:.
    [self release];
}

@end
#endif /* __BLOCKS__ */

// The dragging information handed to destinations by an in-process drag
// (see -_dragImageInProcess:...).
@interface NSWindowLocalDraggingInfo : NSObject <NSDraggingInfo> {
  @public
    NSPasteboard *_pasteboard;
    NSImage *_image;
    id _source;
    NSWindow *_destinationWindow;
    NSPoint _screenPoint;
    NSDragOperation _sourceMask;
    NSInteger _validItems; // -1 until a destination sets numberOfValidItemsForDrop
    NSDraggingFormation _formation;
    BOOL _animatesToDestination;
}
@end

@implementation NSWindowLocalDraggingInfo

- (void) dealloc {
    [_destinationWindow release];
    [super dealloc];
}

- (NSPasteboard *) draggingPasteboard {
    return _pasteboard;
}

- (NSDragOperation) draggingSourceOperationMask {
    return [NSDraggingSession _operationMask: _sourceMask narrowedForSource: _source];
}

- (NSPoint) draggingLocation {
    if (_destinationWindow == nil)
        return _screenPoint;
    return [_destinationWindow convertScreenToBase: _screenPoint];
}

- (NSImage *) draggedImage {
    return _image;
}

- (NSPoint) draggedImageLocation {
    return [self draggingLocation];
}

- (NSWindow *) draggingDestinationWindow {
    return _destinationWindow;
}

- (id) draggingSource {
    return [NSDraggingSession _sourceForDestination: _source];
}

- (NSDraggingFormation) draggingFormation {
    return _formation;
}

- (void) setDraggingFormation: (NSDraggingFormation) formation {
    _formation = formation;
}

- (BOOL) animatesToDestination {
    return _animatesToDestination;
}

- (void) setAnimatesToDestination: (BOOL) animates {
    _animatesToDestination = animates;
}

- (NSInteger) numberOfValidItemsForDrop {
    return _validItems >= 0 ? _validItems : (NSInteger) [[_pasteboard pasteboardItems] count];
}

- (void) setNumberOfValidItemsForDrop: (NSInteger) count {
    _validItems = count;
}

#if __BLOCKS__
- (void) enumerateDraggingItemsWithOptions: (NSDraggingItemEnumerationOptions) enumOpts
                                   forView: (NSView *) view
                                   classes: (NSArray<Class> *) classArray
                             searchOptions: (NSDictionary *) searchOptions
                                usingBlock: (void (^)(NSDraggingItem *, NSInteger, BOOL *)) block
{
    [NSDraggingSession _enumerateItemsOfDraggingInfo: self
                                              source: _source
                                             forView: view
                                             classes: classArray
                                       searchOptions: searchOptions
                                          usingBlock: block];
}
#endif /* __BLOCKS__ */

- (NSSpringLoadingHighlight) springLoadingHighlight {
    return NSSpringLoadingHighlightNone;
}

- (void) resetSpringLoading {
}

- (void) slideDraggedImageTo: (NSPoint) point {
}

- (NSInteger) draggingSequenceNumber {
    return 0;
}

- (NSArray *) namesOfPromisedFilesDroppedAtDestination: (NSURL *) destination {
    return nil;
}

@end

// Shows the dragged image under the pointer. It never becomes key, so the
// window system leaves it alone.
@interface NSWindowDragImageWindow : NSWindow
@end

@implementation NSWindowDragImageWindow

- (BOOL) canBecomeKeyWindow {
    return NO;
}

- (BOOL) canBecomeMainWindow {
    return NO;
}

@end

// Lets run loop sources (timers, other threads' replies) run while a drag
// holds the main thread, until none is pending or the time is up.
static void runPendingSourcesDuringDrag(NSTimeInterval budget) {
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + budget;

    while (CFAbsoluteTimeGetCurrent() < deadline) {
        SInt32 result = CFRunLoopRunInMode(
                (CFStringRef) NSEventTrackingRunLoopMode, 0, true);
        if (result != kCFRunLoopRunHandledSource)
            break;
    }
}

// A close, miniaturize or zoom button: a coloured disc, grey when disabled.
@interface NSStandardWindowButtonCell : NSButtonCell {
    NSWindowButton _kind;
}
@end

@implementation NSStandardWindowButtonCell

- (void) setKind: (NSWindowButton) kind {
    _kind = kind;
}

- (NSAccessibilitySubrole) _accessibilityDefaultSubrole {
    return _kind == NSWindowCloseButton         ? NSAccessibilityCloseButtonSubrole
           : _kind == NSWindowMiniaturizeButton ? NSAccessibilityMinimizeButtonSubrole
                                                : NSAccessibilityZoomButtonSubrole;
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view {
    NSColor *fill;
    if (![self isEnabled])
        fill = [NSColor colorWithCalibratedWhite: 0.82 alpha: 1];
    else if (_kind == NSWindowCloseButton)
        fill = [NSColor colorWithCalibratedRed: 1.0 green: 0.37 blue: 0.34 alpha: 1];
    else if (_kind == NSWindowMiniaturizeButton)
        fill = [NSColor colorWithCalibratedRed: 1.0 green: 0.74 blue: 0.18 alpha: 1];
    else
        fill = [NSColor colorWithCalibratedRed: 0.16 green: 0.78 blue: 0.25 alpha: 1];

    NSBezierPath *disc = [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(NSMidX(frame) - 6, NSMidY(frame) - 6, 12, 12)];
    [fill setFill];
    [disc fill];
    [[NSColor colorWithCalibratedWhite: 0 alpha: 0.15] setStroke];
    [disc setLineWidth: 0.5];
    [disc stroke];
    if ([self isHighlighted]) {
        [[NSColor colorWithCalibratedWhite: 0 alpha: 0.25] setFill];
        [disc fill];
    }
}

@end

@interface NSStandardWindowButton : NSButton
@end

@implementation NSStandardWindowButton

+ (Class) cellClass {
    return [NSStandardWindowButtonCell class];
}

@end

// What a platform window can be asked, once it says it can answer (-respondsToSelector:); the replies are BOOLs, and a
// call that the compiler cannot see the declaration of reads them as pointers
@protocol NSWindowPlatformWindowQueries <NSObject>
@optional
- (BOOL) isFullScreen;
- (BOOL) frameSizeIsForced;
- (BOOL) hasCompositorBoundSize;
// The size of the frame when the user's resize began.
- (NSSize) resizeStartFrameSize;
- (BOOL) takeKeyRequest;
- (BOOL) awaitsActivation;
- (BOOL) isFullyTransparent;
- (void) presentationChanged;
@end

@interface NSApplication (DarlingTerminateCheck)
- (void) _windowWasOrderedOut: (NSWindow *) window;
@end

// What a window that has rounded corners of its own (a menu window) answers.
@protocol NSWindowShapedCorners
- (CGFloat) _shapedCornerRadius;
@end

@interface _NSWindowConstraintVisualization : NSView {
    NSArray *_visualizedConstraints;
    NSArray *_items;
    uint64_t _layoutGeneration;
}
- (void) setVisualizedConstraints: (NSArray *) constraints;
- (void) updateIfLayoutChanged;
@end

@implementation _NSWindowConstraintVisualization

- (void) dealloc {
    [_visualizedConstraints release];
    [_items release];
    [super dealloc];
}

- (NSView *) hitTest: (NSPoint) point {
    return nil;
}

- (void) setVisualizedConstraints: (NSArray *) constraints {
    NSMutableArray *items = [NSMutableArray array];
    for (NSLayoutConstraint *constraint in constraints) {
        if ([constraint firstItem])
            [items addObject: [constraint firstItem]];
        if ([constraint secondItem])
            [items addObject: [constraint secondItem]];
    }
    [_items release];
    _items = [items copy];
    NSArray *copy = [constraints copy];
    [_visualizedConstraints release];
    _visualizedConstraints = copy;
    [self setNeedsDisplay: YES];
}

- (void) updateIfLayoutChanged {
    uint64_t generation = DarlingLayoutGeneration();
    if (generation != _layoutGeneration) {
        _layoutGeneration = generation;
        [self setNeedsDisplay: YES];
    }
}

- (BOOL) getVisualizationRect: (NSRect *) rect forItem: (id) item {
    NSView *view;
    if ([item isKindOfClass: [NSLayoutGuide class]]) {
        view = [item owningView];
        *rect = [item frame];
    } else if ([item isKindOfClass: [NSView class]]) {
        view = item;
        *rect = [view bounds];
    } else {
        return NO;
    }
    if (!view || [view window] != [self window])
        return NO;
    *rect = [view convertRect: *rect toView: self];
    return YES;
}

static NSPoint visualizationPoint(NSRect rect, NSLayoutAttribute attribute) {
    NSPoint point = NSMakePoint(NSMidX(rect), NSMidY(rect));
    switch (attribute) {
    case NSLayoutAttributeLeft:
    case NSLayoutAttributeLeading: point.x = NSMinX(rect); break;
    case NSLayoutAttributeRight:
    case NSLayoutAttributeTrailing: point.x = NSMaxX(rect); break;
    case NSLayoutAttributeBottom:
    case NSLayoutAttributeLastBaseline: point.y = NSMinY(rect); break;
    case NSLayoutAttributeTop:
    case NSLayoutAttributeFirstBaseline: point.y = NSMaxY(rect); break;
    default: break;
    }
    return point;
}

- (void) drawRect: (NSRect) dirtyRect {
    [[NSColor systemOrangeColor] setStroke];
    for (NSLayoutConstraint *constraint in _visualizedConstraints) {
        NSRect first, second;
        if (![self getVisualizationRect: &first forItem: [constraint firstItem]])
            continue;
        [NSBezierPath strokeRect: first];
        if ([self getVisualizationRect: &second forItem: [constraint secondItem]]) {
            [NSBezierPath strokeRect: second];
            [NSBezierPath strokeLineFromPoint: visualizationPoint(first, [constraint firstAttribute])
                                     toPoint: visualizationPoint(second, [constraint secondAttribute])];
        }
    }
}

@end

static char windowTabKey;

@interface NSWindowTab (NSWindowOwner)
- (instancetype) _initWithWindow: (NSWindow *) window;
@end

@implementation NSWindow

static NSRect constrainRectToScreen(NSRect rect, NSScreen *screen);
static NSRect constrainTopEdgeToScreen(NSRect rect, NSScreen *screen, BOOL resizable);

static id loadWeakRetained(id *location) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    id object = [objc_loadWeak(location) retain];
    [pool drain];
    return object;
}

static void updateWindowDelegateNotifications(NSWindow *window, id oldDelegate, id newDelegate) {
    if (oldDelegate == nil && newDelegate == nil)
        return;
    const NSDelegateNotification notes[] = {
            {NSWindowDidBecomeKeyNotification, @selector(windowDidBecomeKey:)},
            {NSWindowDidBecomeMainNotification,
             @selector(windowDidBecomeMain:)},
            {NSWindowDidDeminiaturizeNotification,
             @selector(windowDidDeminiaturize:)},
            {NSWindowDidMiniaturizeNotification,
             @selector(windowDidMiniaturize:)},
            {NSWindowDidMoveNotification, @selector(windowDidMove:)},
            {NSWindowDidChangeOcclusionStateNotification,
             @selector(windowDidChangeOcclusionState:)},
            {NSWindowDidResignKeyNotification, @selector(windowDidResignKey:)},
            {NSWindowDidResignMainNotification,
             @selector(windowDidResignMain:)},
            {NSWindowDidResizeNotification, @selector(windowDidResize:)},
            {NSWindowWillStartLiveResizeNotification,
             @selector(windowWillStartLiveResize:)},
            {NSWindowDidEndLiveResizeNotification,
             @selector(windowDidEndLiveResize:)},
            {NSWindowDidUpdateNotification, @selector(windowDidUpdate:)},
            {NSWindowDidChangeScreenNotification,
             @selector(windowDidChangeScreen:)},
            {NSWindowDidChangeScreenProfileNotification,
             @selector(windowDidChangeScreenProfile:)},
            {NSWindowDidExposeNotification, @selector(windowDidExpose:)},
            {NSWindowDidChangeBackingPropertiesNotification,
             @selector(windowDidChangeBackingProperties:)},
            {NSWindowWillBeginSheetNotification,
             @selector(windowWillBeginSheet:)},
            {NSWindowDidEndSheetNotification, @selector(windowDidEndSheet:)},
            {NSWindowWillEnterFullScreenNotification,
             @selector(windowWillEnterFullScreen:)},
            {NSWindowDidEnterFullScreenNotification,
             @selector(windowDidEnterFullScreen:)},
            {NSWindowWillExitFullScreenNotification,
             @selector(windowWillExitFullScreen:)},
            {NSWindowDidExitFullScreenNotification,
             @selector(windowDidExitFullScreen:)},
            {NSWindowWillEnterVersionBrowserNotification,
             @selector(windowWillEnterVersionBrowser:)},
            {NSWindowDidEnterVersionBrowserNotification,
             @selector(windowDidEnterVersionBrowser:)},
            {NSWindowWillExitVersionBrowserNotification,
             @selector(windowWillExitVersionBrowser:)},
            {NSWindowDidExitVersionBrowserNotification,
             @selector(windowDidExitVersionBrowser:)},
            {NSWindowWillCloseNotification, @selector(windowWillClose:)},
            {NSWindowWillMiniaturizeNotification,
             @selector(windowWillMiniaturize:)},
            {NSWindowWillMoveNotification, @selector(windowWillMove:)},
            {nil, NULL}};

    NSDelegateNotificationsRemove(oldDelegate, window, notes);
    NSDelegateNotificationsAdd(newDelegate, window, notes);
}

// The window system's border, none without a display (a message to nil would give a zero rectangle).
static NSRect insetForNativeBorder(NSRect rect, NSUInteger styleMask) {
    NSDisplay *display = [NSDisplay currentDisplay];
    return display != nil ? [display insetRect: rect forNativeWindowBorderWithStyle: styleMask] : rect;
}

static NSRect outsetForNativeBorder(NSRect rect, NSUInteger styleMask) {
    NSDisplay *display = [NSDisplay currentDisplay];
    return display != nil ? [display outsetRect: rect forNativeWindowBorderWithStyle: styleMask] : rect;
}

// -contentRectForFrameRect:, without sending it to a subclass.
static NSRect contentRectInFrame(NSWindow *window, NSRect frameRect) {
    NSRect result = insetForNativeBorder(frameRect, NS_EXTRA(NSWindow, window)->_styleMask);

    if ([window hasMainMenu]) {
        result.size.height -= [NSMainMenuView menuHeight];
    }

    // A full-size content view reaches under the toolbar.
    NSToolbar *toolbar = window->_toolbar;
    if ([toolbar _view] != nil && ![[toolbar _view] isHidden] && ![window _hasFullSizeContentView]) {
        result.size.height -= [[toolbar _view] frame].size.height;
    }

    return result;
}

// Observers of a view's effectiveAppearance are told when the appearance of its window changes, except where a view has an
// appearance of its own.
void propagateAppearanceChangeToView(NSView *view) {
    if (view == nil || [view appearance] != nil)
        return;
    [view viewDidChangeEffectiveAppearance];
    [view setNeedsDisplay: YES];
    for (NSView *subview in [[[view subviews] copy] autorelease])
        propagateAppearanceChangeToView(subview);
}

// Tells the window system which appearance the frame it draws should have.
- (void) _updatePlatformDarkFrame {
    NSAppearanceName name = [[self effectiveAppearance]
        bestMatchFromAppearancesWithNames: [NSArray arrayWithObjects: NSAppearanceNameAqua, NSAppearanceNameDarkAqua, nil]];
    [_platformWindow setDarkFrame: [name isEqualToString: NSAppearanceNameDarkAqua]];
}

// The frame view holds everything the window draws: the content, the toolbar and the menu strip.
- (void) _effectiveAppearanceDidChange {
    [self _updatePlatformDarkFrame];
    propagateAppearanceChangeToView(_backgroundView);
}

- (NSAppearance *) appearance {
    return NS_EXTRA(NSWindow, self)->_appearance;
}

- (void) setAppearance: (NSAppearance *) appearance {
    NSAppearance *previous = NS_EXTRA(NSWindow, self)->_appearance;
    if (appearance == previous)
        return;
    NS_EXTRA(NSWindow, self)->_appearance = [appearance retain];
    [previous release];
    [self _effectiveAppearanceDidChange];
}

NS_EXTRA_SYNTHESIZE_COPY(NSWindow, identifier, _identifier, NSUserInterfaceItemIdentifier, identifier, setIdentifier:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSWindow, restorable, _restorable, BOOL, isRestorable, setRestorable:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSWindow, restorationClass, _restorationClass, Class, restorationClass, setRestorationClass:)

// Keys of the window's own entries in its restorable state.
static NSString *const NSWindowRestorationFrameKey = @"NSWindowRestorationFrame";
static NSString *const NSWindowRestorationClassKey = @"NSWindowRestorationClass";

- (void) encodeRestorableStateWithCoder: (NSCoder *) coder {
    [super encodeRestorableStateWithCoder: coder];
    [coder encodeRect: [self frame] forKey: NSWindowRestorationFrameKey];
    Class restorationClass = NS_EXTRA(NSWindow, self)->_restorationClass;
    if (restorationClass != Nil)
        [coder encodeObject: NSStringFromClass(restorationClass) forKey: NSWindowRestorationClassKey];
    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(window:willEncodeRestorableState:)])
        [delegate window: self willEncodeRestorableState: coder];
}

// Private: Preview 26 sends it to its window from a delayed perform after launch.
// GUESS from the name: an object, then a key, for the window's saved state.
// Accepted, no effect: a window's state is held nowhere between saves; it is
// written when saving calls -encodeRestorableStateWithCoder:. A call from inside
// that method would lose its object too; nothing shows that this happens.
// Test: tests/appkit-window-restorable-state-encoding.m
- (void) _encodeObjectIntoRestorableState: (id) object forKey: (NSString *) key {
}

- (void) restoreStateWithCoder: (NSCoder *) coder {
    [super restoreStateWithCoder: coder];
    if ([coder containsValueForKey: NSWindowRestorationFrameKey]) {
        NSRect saved = [coder decodeRectForKey: NSWindowRestorationFrameKey];
        [self setFrame: [self _restoredFrameFromSavedFrame: saved] display: YES];
    }
    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(window:didDecodeRestorableState:)])
        [delegate window: self didDecodeRestorableState: coder];
}

// QUIRK: a window that is not resizable keeps its size when its state is
// restored and only moves to the saved origin. A resizable window takes the
// whole saved frame. Not documented. Evidence: black-box runs of the test
// below on Mac OS X 10.14.4 (i386) and macOS 26.7.3 (x86_64) (tier 2): 10.14.4
// keeps the saved bottom-left corner, 26.7.3 the saved top-left corner; the
// older behaviour is followed.
// Test: test_quirk_fixed_size_window_keeps_size in appkit-window-restoration.m.
- (NSRect) _restoredFrameFromSavedFrame: (NSRect) saved {
    if (NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskResizable)
        return saved;
    NSRect frame = [self frame];
    frame.origin = saved.origin;
    return frame;
}

+ (Class) _restorationClassFromState: (NSCoder *) state {
    if (![state containsValueForKey: NSWindowRestorationClassKey])
        return Nil;
    id name = [state decodeObjectOfClass: [NSString class] forKey: NSWindowRestorationClassKey];
    if (![name isKindOfClass: [NSString class]])
        return Nil;
    return NSClassFromString(name);
}

- (BOOL) _isClosedForRestoration {
    return NS_EXTRA(NSWindow, self)->_isClosed;
}

// Snapshots of windows are not kept, so there is nothing to turn off.
- (void) disableSnapshotRestoration {
}

- (void) enableSnapshotRestoration {
}

static BOOL _allowsAutomaticWindowTabbing;

+ (NSWindowDepth) defaultDepthLimit {
    return NSWindowDepthTwentyfourBitRGB;
}

static BOOL usesInWindowMenuBar;
static BOOL menuStripOnMainWindowOnly;
static BOOL menuStripIsOnlyMenu;
static pthread_once_t _usesInWindowMenuBarOnce = PTHREAD_ONCE_INIT;

static void _usesInWindowMenuBarInit(void) {
  // Whether the desktop has a global menu is looked for first (a display answers once and tells CoreGraphics),
  // unless the strips are asked for whatever the desktop has
  CGSMenuBarStyle style = _CGSMenuBarStyle();

  if (style != kCGSMenuBarStyleWindow && style != kCGSMenuBarStyleMainWindow) {
      NSDisplay *display = [NSDisplay currentDisplay];

      if (_CGSMenuBarStyle() == kCGSMenuBarStyleScreen)
          [display _showsMainMenuOutsideWindows];
      else
          [display _desktopShowsMainMenu];
  }
  usesInWindowMenuBar = _CGSMenuBarUsesWindows();
  menuStripOnMainWindowOnly = usesInWindowMenuBar && _CGSMenuStripOnMainWindowOnly();
  menuStripIsOnlyMenu = usesInWindowMenuBar && !_CGSNativeConnectionPlacesMenuBar();
}

// Where the main menu is shown is a Darling setting, DarlingMenuBarStyle (read by CoreGraphics, which
// the Menu Manager of HIToolbox asks as well, see _CGSMenuBarStyle() and _CGSMenuBarUsesWindows()):
//   "main": a strip inside the application's main window, always (see
//             +_updateMainWindowMenuStrips);
//   "window": a strip inside each window that can carry one, always;
//   "screen": outside the windows, in the desktop's global menu or in a menu
//             bar along the top of the screen, whenever the display backend
//             can show it there;
//   "auto" (the default, also for any other value): the desktop's global menu
//             when the desktop has one, and the strip in the main window
//             otherwise (as with "screen" when that has to use the strips).
// The older boolean DarlingInWindowMenuBar means "window" when it is YES, if
// DarlingMenuBarStyle is not set.
// Whichever the style, the menu bar along the top of the screen is also shown
// while the application has a main menu and no visible window carries a strip
// (see NSMenuBarController), when the backend can show one.
// The answer is fixed at first use, because the frame of every window depends on it.
+ (BOOL) _usesInWindowMenuBar {
    pthread_once(&_usesInWindowMenuBarOnce, _usesInWindowMenuBarInit);
    return usesInWindowMenuBar;
}

// Whether the strip is in the main window only, rather than in each window that can carry one.
+ (BOOL) _menuStripOnMainWindowOnly {
    pthread_once(&_usesInWindowMenuBarOnce, _usesInWindowMenuBarInit);
    return menuStripOnMainWindowOnly;
}

// Whether no menu bar window can be placed either: a window then keeps the strip even where its content covers
// the title bar, or the application would show no menu at all.
+ (BOOL) _menuStripIsOnlyMenu {
    pthread_once(&_usesInWindowMenuBarOnce, _usesInWindowMenuBarInit);
    return menuStripIsOnlyMenu;
}

// The last number given to a window that was made main and could carry the strip.
static NSUInteger menuStripMainSequence;
// A window was made main since the strips were checked.
static BOOL menuStripMainTouched;

// Whether the window could carry the strip now: it is shown, has room and a menu for it, and is no sheet and no
// modal window (a dialog), as panels are not either (+[NSPanel hasMainMenuForStyleMask:]).
- (BOOL) _canCarryMainWindowMenuStrip {
    return NS_EXTRA(NSWindow, self)->_menuView != nil && [self isVisible] && ![self isMiniaturized] &&
           ![self isSheet] && [NSApp modalWindow] != self &&
           [self _menuStripPossible] && [self _hasMenuItemsToShow];
}

// Whether the program declares the window auxiliary. Apple documents NSWindowCollectionBehaviorFullScreenAuxiliary for
// full screen only. Reading it for the strip as well is Darling's own design decision: macOS has no menu inside windows,
// so there is nothing to follow there.
- (BOOL) _isAuxiliaryWindow {
    return (NS_EXTRA(NSWindow, self)->_collectionBehavior & NSWindowCollectionBehaviorFullScreenAuxiliary) != 0;
}

// Whether the window has the strip while an auxiliary window is the key window. Using the strip then leaves that window
// key and main, as the menu bar of macOS does, so that the menu commands reach it.
- (BOOL) _menuStripLeavesKeyWithAuxiliary {
    NSWindow *key = [NSApp keyWindow];

    return [NSWindow _menuStripOnMainWindowOnly] && NS_EXTRA(NSWindow, self)->_carriesMenuStrip && key != self &&
           [key _isAuxiliaryWindow] && [key isVisible] && ![key isMiniaturized];
}

// Whether the pointer is on the window's strip.
- (BOOL) _pointerIsOnMenuStrip {
    NSView *menuView = NS_EXTRA(NSWindow, self)->_menuView;
    NSRect strip = [self convertRectToScreen: [menuView convertRect: [menuView bounds] toView: nil]];

    return NSPointInRect([NSEvent mouseLocation], strip);
}

// The click on the strip gave this window the focus of the window system, which then shows it as the active one,
// while an auxiliary window is still the key window: asks for the focus to follow the key window. A Wayland
// compositor may refuse; the keys reach the key window either way.
- (void) _returnFocusFromStrip {
    NSWindow *key = [NSApp keyWindow];

    if (NS_EXTRA(NSWindow, self)->_isActive && key != self && [key _isAuxiliaryWindow] && [key isVisible] &&
        ![key isMiniaturized])
        [[key _platformWindow] makeKey];
}

- (void) _setCarriesMenuStrip: (BOOL) carries {
    if (NS_EXTRA(NSWindow, self)->_carriesMenuStrip == carries)
        return;
    NS_EXTRA(NSWindow, self)->_carriesMenuStrip = carries;
    // The frame grows or shrinks by the strip's height at its top, so that the content keeps its size and place.
    [self _updateMenuViewForInvisibleTitlebar];
    [NS_EXTRA(NSWindow, self)->_menuView setNeedsDisplay: YES];
}

// The window was made the main window (by the program, or by the window system when the user activated it, which also
// happens to a window that is main already after a window of another framework of the process was).
- (void) _menuStripWindowMadeMain {
    if (![NSWindow _menuStripOnMainWindowOnly])
        return;
    menuStripMainTouched = YES;
    [NSWindow _updateMainWindowMenuStrips];
}

// With the strip in the main window only, puts it in the window that should carry it and takes it out of the others.
// That is the application's main window (NSApp's mainWindow: Apple's Window Programming Guide, "Key and Main Windows").
// While the main window cannot carry it (a sheet, a panel or a modal window is main, or there is none: the application
// is not active, or the main window was closed and no other has taken over yet), the window that was main most recently
// and could carry it keeps it, as long as it is shown. An auxiliary window (-_isAuxiliaryWindow) does not take it from a
// window that is not one and can carry it; it has it only while there is no such window. A window of another framework
// of the process (a Carbon window) that was made main more recently takes it from all of them
// (_CGSMenuStripGoesToOwner()). With no window to carry it, the menu bar along the top of the screen is shown
// (NSMenuBarController).
+ (void) _updateMainWindowMenuStrips {
    static char stripOwner;
    // Giving or taking the strip changes the window, which asks again (-_updateMenuViewForInvisibleTitlebar)
    static BOOL updating;

    if (![NSWindow _menuStripOnMainWindowOnly] || NSApp == nil || updating)
        return;
    updating = YES;

    NSWindow *main = [NSApp mainWindow];
    BOOL madeMain = NO;
    NSArray *windows = [NSApp windows];
    NSWindow *chosen = nil;

    if (main != nil && [main _canCarryMainWindowMenuStrip]) {
        if (NS_EXTRA(NSWindow, main)->_menuStripMainSequence != menuStripMainSequence || menuStripMainSequence == 0) {
            NS_EXTRA(NSWindow, main)->_menuStripMainSequence = ++menuStripMainSequence;
            madeMain = YES;
        }
        madeMain = madeMain || menuStripMainTouched;
    }
    menuStripMainTouched = NO;

    for (NSWindow *window in windows) {
        NSUInteger sequence = NS_EXTRA(NSWindow, window)->_menuStripMainSequence;

        if (![window _canCarryMainWindowMenuStrip])
            continue;
        if (chosen == nil) {
            if (sequence != 0)
                chosen = window;
        } else if ([window _isAuxiliaryWindow] != [chosen _isAuxiliaryWindow]) {
            if (![window _isAuxiliaryWindow])
                chosen = window;
        } else if (sequence > NS_EXTRA(NSWindow, chosen)->_menuStripMainSequence) {
            chosen = window;
        }
    }
    // Rather than an auxiliary window, a window that was never main, if one can carry it.
    if ([chosen _isAuxiliaryWindow]) {
        for (NSWindow *window in windows) {
            if (![window _isAuxiliaryWindow] && [window _canCarryMainWindowMenuStrip]) {
                chosen = window;
                break;
            }
        }
    }

    if (madeMain)
        _CGSMenuStripWindowMadeMain(&stripOwner);
    _CGSMenuStripSetHasMainWindow(&stripOwner, chosen != nil);
    if (chosen != nil && !_CGSMenuStripGoesToOwner(&stripOwner))
        chosen = nil;

    // The strip is taken out of the others first, so that no two windows carry it at once.
    for (NSWindow *window in windows)
        if (window != chosen)
            [window _setCarriesMenuStrip: NO];
    [chosen _setCarriesMenuStrip: YES];
    updating = NO;
}

// Private (not in the public documentation or headers). SwiftUI's FocusBridge sends it while it moves focus during NSHostingView layout.
// Darling posts no first-responder NSNotification, and -makeFirstResponder: already sends the firstResponder KVO change itself, so there
// is nothing left to re-announce. GUESS (not confirmed on a Mac): the name means "first responder changed".
+ (void) _postActiveFirstResponderChanged {
}

/* This method is Cococtron specific and can be override by subclasses, do not
 * change method name */
+ (BOOL) hasMainMenuForStyleMask: (NSWindowStyleMask) styleMask {
    // The main menu is shown by the desktop or by the application's menu bar
    // window unless the in-window strip is asked for.
    if (![NSWindow _usesInWindowMenuBar])
        return NO;

    // The menu bar is out of the way in full screen: the content fills the frame.
    if (styleMask & NSWindowStyleMaskFullScreen)
        return NO;

    // A full-size content view covers the whole frame, leaving no room for
    // the menu, which then has to be elsewhere.
    return (styleMask & NSTitledWindowMask) &&
           (!(styleMask & NSWindowStyleMaskFullSizeContentView) || [NSWindow _menuStripIsOnlyMenu]);
}

/* This method is Cococtron specific and can be override by subclasses, do not
 * change method name. */
// Whether the strip has a menu to show: a window that has the application's menu (or its own, set with -setMenu:) with
// no items shows nothing, so it reserves no strip for it either.
- (BOOL) _hasMenuItemsToShow {
    NSMenu *menu = NS_EXTRA(NSWindow, self)->_menuView != nil ? NS_EXTRA(NSWindow, self)->_menu : [NSApp mainMenu];

    return [menu numberOfItems] > 0;
}

// Whether the window's style leaves room for the strip, with or without a menu to put in it.
- (BOOL) _menuStripPossible {
    return [[self class] hasMainMenuForStyleMask: NS_EXTRA(NSWindow, self)->_styleMask] &&
           ([NSWindow _menuStripIsOnlyMenu] ||
            ![self _hasInvisibleTitlebarForStyleMask: NS_EXTRA(NSWindow, self)->_styleMask]);
}

// Gives the windows their strip or takes it from them when the menu bar was hidden or shown (presentation options,
// HIToolbox's calls, a captured display)
+ (void) _updateMenuStripsForMenuBarVisibility {
    static BOOL hidden;

    if (NSApp == nil || hidden == _CGSMenuBarHidden())
        return;
    hidden = !hidden;
    for (NSWindow *window in [NSApp windows])
        [window _updateMenuViewForInvisibleTitlebar];
}

- (BOOL) hasMainMenu {
    // A window that shows no title bar of its own (the application's content covers the title bar area) has
    // no room for the strip either, as with a full-size content view: the frame is the content (unless the strip
    // is the only menu, +_menuStripIsOnlyMenu). Nor is there a strip when there is no menu item to show. With the
    // strip in the main window only, the window has it while it is the one chosen for it
    // (+_updateMainWindowMenuStrips).
    return !_CGSMenuBarHidden() && [self _menuStripPossible] && [self _hasMenuItemsToShow] &&
           (![NSWindow _menuStripOnMainWindowOnly] || NS_EXTRA(NSWindow, self)->_carriesMenuStrip);
}

// The strip a window of this class and style takes out of the frame while the application's main menu has items.
// The class-level frame computations use it, as they run before there is a window to ask. With the strip in the main
// window only, a window starts without it (it is not the main window yet) and grows when it gets it.
+ (BOOL) _reservesMenuStripForStyleMask: (NSWindowStyleMask) styleMask {
    return !_CGSMenuBarHidden() && ![NSWindow _menuStripOnMainWindowOnly] && [self hasMainMenuForStyleMask: styleMask] &&
           [[NSApp mainMenu] numberOfItems] > 0;
}

+ (NSRect) frameRectForContentRect: (NSRect) contentRect
                         styleMask: (NSWindowStyleMask) styleMask
{
    NSRect result = outsetForNativeBorder(contentRect, styleMask);

    if ([self _reservesMenuStripForStyleMask: styleMask])
        result.size.height += [NSMainMenuView menuHeight];

    return result;
}

+ (NSRect) contentRectForFrameRect: (NSRect) frameRect
                         styleMask: (NSWindowStyleMask) styleMask
{
    NSRect result = insetForNativeBorder(frameRect, styleMask);

    if ([self _reservesMenuStripForStyleMask: styleMask])
        result.size.height -= [NSMainMenuView menuHeight];

    return result;
}

+ (CGFloat) minFrameWidthWithTitle: (NSString *) title
                         styleMask: (NSWindowStyleMask) styleMask
{
    NSUnimplementedMethod();
    return 0;
}

// The windows that are ordered in, as CoreGraphics lists them: front to back, each by its window number (which is the
// number of the NSWindow of this application that it is). AppKit has no list of its own, so what other applications show
// is seen as well.
static NSArray *onScreenWindowDescriptions(void) {
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID);

    return [(NSArray *) list autorelease];
}

// The window at a point of the screen (the lower left corner of the main screen is its origin, as for all of AppKit's
// points): the frontmost window below the given one that has the point, or 0 when no window has it. A window number
// that names no window starts at the frontmost window.
+ (NSInteger) windowNumberAtPoint: (NSPoint) point
        belowWindowWithWindowNumber: (NSInteger) window
{
    NSArray *descriptions = onScreenWindowDescriptions();
    CGFloat mainHeight = CGDisplayBounds(CGMainDisplayID()).size.height;
    CGPoint cgPoint = CGPointMake(point.x, mainHeight - point.y);
    NSUInteger start = 0;

    if (window > 0) {
        for (NSUInteger i = 0; i < [descriptions count]; i++) {
            NSNumber *number = [[descriptions objectAtIndex: i] objectForKey: (NSString *) kCGWindowNumber];

            if ([number integerValue] == window) {
                start = i + 1;
                break;
            }
        }
    }

    for (NSUInteger i = start; i < [descriptions count]; i++) {
        NSDictionary *description = [descriptions objectAtIndex: i];
        CGRect bounds = CGRectNull;

        if (!CGRectMakeWithDictionaryRepresentation((CFDictionaryRef) [description objectForKey: (NSString *) kCGWindowBounds],
                                                    &bounds))
            continue;
        // A press goes through a window that does not take the mouse there to what is below it.
        NSInteger number = [[description objectForKey: (NSString *) kCGWindowNumber] integerValue];
        if (CGRectContainsPoint(bounds, cgPoint) &&
            _CGSWindowTakesMouse(CGSMainConnectionID(), (CGSWindowID) number,
                                 CGPointMake(cgPoint.x - bounds.origin.x, cgPoint.y - bounds.origin.y)))
            return number;
    }
    return 0;
}

// The numbers of the windows that are ordered in, front to back: the application's own, or, for
// NSWindowNumberListAllApplications, every application's. There is a single space here, so the all-spaces option
// changes nothing.
+ (NSArray *) windowNumbersWithOptions: (NSWindowNumberListOptions) options {
    NSMutableArray *numbers = [NSMutableArray array];
    pid_t pid = getpid();

    for (NSDictionary *description in onScreenWindowDescriptions()) {
        if (!(options & NSWindowNumberListAllApplications) &&
            [[description objectForKey: (NSString *) kCGWindowOwnerPID] intValue] != pid)
            continue;
        [numbers addObject: [description objectForKey: (NSString *) kCGWindowNumber]];
    }
    return numbers;
}

// -_autosaveFrameKeyWithName: gives a saved frame one defaults key per screen
// layout: the fixed text, the name, then the screen frame as text. Remove every
// such key of this name. The screen frame text starts with "{", which keeps the
// keys of a longer name that begins with this one out of the match.
+ (void) removeFrameUsingName: (NSString *) name {
    if ([name length] == 0)
        return;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *prefix = [NSString stringWithFormat: @"NSWindow frame %@ ", name];

    for (NSString *key in [[defaults dictionaryRepresentation] allKeys]) {
        if ([key hasPrefix: prefix] &&
            [[key substringFromIndex: [prefix length]] hasPrefix: @"{"])
            [defaults removeObjectForKey: key];
    }
}

// The window manager's frame shows these buttons for a window with a title
// bar; the window's frame view shows them itself when the window shows no
// title bar (see NSThemeFrame). They let callers query and configure the
// buttons a window has either way.
+ (NSButton *) standardWindowButton: (NSWindowButton) button
                       forStyleMask: (NSWindowStyleMask) styleMask
{
    // QUIRK: a titled window has either none of the close, miniaturize and zoom
    // buttons (when its style is none of closable, miniaturizable and resizable) or all
    // three, each enabled only if the style asks for it. Not documented. Evidence:
    // black-box observation on macOS 27.0.1 (tier 2), for Titled, Titled|Closable,
    // Titled|Miniaturizable, Titled|Resizable and untitled styles.
    // Test: appkit_view_window_macos_defaults ("window buttons").
    const NSWindowStyleMask buttonStyles = NSWindowStyleMaskClosable
            | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
    NSWindowStyleMask enabling;
    switch (button) {
    case NSWindowCloseButton:
        enabling = NSWindowStyleMaskClosable;
        break;
    case NSWindowMiniaturizeButton:
        enabling = NSWindowStyleMaskMiniaturizable;
        break;
    case NSWindowZoomButton:
        enabling = NSWindowStyleMaskResizable;
        break;
    default:
        return nil;
    }
    if (!(styleMask & NSWindowStyleMaskTitled) || !(styleMask & buttonStyles))
        return nil;

    // 14 by 16 points, as on Mac OS X 10.14.4 (14 by 14 on macOS 26.7.3).
    NSButton *result = [[NSStandardWindowButton alloc] initWithFrame: NSMakeRect(0, 0, 14, 16)];
    [result setBordered: NO];
    [result setTitle: @""];
    [(NSStandardWindowButtonCell *) [result cell] setKind: button];
    [result setEnabled: (styleMask & enabling) != 0];
    return [result autorelease];
}

+ (void) menuChanged: (NSMenu *) menu {
    NSUnimplementedMethod();
}

- (void) encodeWithCoder: (NSCoder *) coder {
    NSUnimplementedMethod();
}

// This is Apple private API
+ (Class) frameViewClassForStyleMask: (NSWindowStyleMask) styleMask {
    return [NSThemeFrame class];
}

- (instancetype) init {
    return [self initWithContentRect: NSMakeRect(100, 100, 100, 100)
                           styleMask: NSTitledWindowMask
                             backing: NSBackingStoreBuffered
                               defer: NO];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    [NSException raise: NSInvalidArgumentException
                format: @"-[%@ %s] is not implemented for coder %@",
                        [self class], sel_getName(_cmd), coder];
    return self;
}

- (instancetype) initWithContentRect: (NSRect) contentRect
                           styleMask: (NSWindowStyleMask) styleMask
                             backing: (NSBackingStoreType) backing
                               defer: (BOOL) defer
{
    // Make sure NSApplication is initialized. A window that AppKit creates for its own use (the cache of an image
    // that is drawn, say) does not create the application: the program that builds an image or a cursor before
    // it makes its application object, or its application subclass, still finds NSApp unset.
    // QUIRK: only a window of the program's own creates NSApp. Not documented. Evidence: black-box observation on
    // macOS 26.7.3 (tier 2): NSApp stays nil through drawing into an image and creating a cursor from it, and is set by
    // the first NSWindow. Test: tests/appkit-image-cache-leaves-nsapp-unset.m
    if (!NSApp && !(styleMask & NSAppKitPrivateWindow)) {
        [NSApplication sharedApplication];
    }
    NS_EXTRA(NSWindow, self)->_styleMask = styleMask;
    NS_EXTRA(NSWindow, self)->_isMovable = YES;
    NS_EXTRA(NSWindow, self)->_isOpaque = YES;
    NS_EXTRA(NSWindow, self)->_alphaValue = 1.0;
    NS_EXTRA(NSWindow, self)->_sharingType = NSWindowSharingReadOnly;
    NS_EXTRA(NSWindow, self)->_backingType = backing;
    NS_EXTRA(NSWindow, self)->_isDeferred = defer;
    NS_EXTRA(NSWindow, self)->_canStoreColor = YES;
    NS_EXTRA(NSWindow, self)->_dynamicDepthLimit = YES;
    if (!defer)
        NS_EXTRA(NSWindow, self)->_depthLimit = [[NSScreen mainScreen] depth];

    // QUIRK: the initializer computes the frame with the class method
    // +frameRectForContentRect:styleMask: and installs the default content
    // view with -setContentView:, but sends neither -frameRectForContentRect:
    // nor -contentRectForFrameRect: to the instance. A subclass override of
    // those two methods therefore does not run before the subclass's own
    // initializer has. Not documented. Evidence: black-box
    // observation on macOS 27.0.1 arm64 (tier 2) of an NSWindow subclass
    // that records the overrides called during
    // -initWithContentRect:styleMask:backing:defer:, for titled and
    // borderless windows, deferred or not.
    // Test: appkit_window_init_overrides.m (window init QUIRK).
    _frame = [[self class] frameRectForContentRect: contentRect
                                         styleMask: styleMask];
    // QUIRK: a titled window of which nothing would lie in the visible frame of the main screen, one meant for another
    // screen as well, is moved onto the main screen, without -constrainFrameRect:toScreen:. Any other window is
    // where the caller asked, also outside all screens. Not documented. Evidence: black-box observation on macOS
    // 26.7.3 arm64 with two screens (tier 2) of windows that are never shown. Not followed: macOS chooses another place
    // on the main screen, and moves up a frame that starts below the visible frame, by the height of the Dock there.
    // Test: tests/appkit-window-init-frame.m (test_quirk_titled_window_moved_to_main_screen)
    if ((styleMask & NSWindowStyleMaskTitled) && !NS_EXTRA(NSWindow, self)->_isPlacedOnGivenScreen &&
        !NSIntersectsRect(_frame, [[NSScreen mainScreen] visibleFrame]))
        _frame = constrainRectToScreen(_frame, [NSScreen mainScreen]);
    NS_EXTRA(NSWindow, self)->_savedFrame = _frame;

    _level = NSNormalWindowLevel;
    // "The default maximum size of a window is {FLT_MAX, FLT_MAX}". The limits are kept as content
    // sizes (see -minSize), so that is the maximum of the content too.
    NS_EXTRA(NSWindow, self)->_contentMinSize = NSZeroSize;
    NS_EXTRA(NSWindow, self)->_contentMaxSize = NSMakeSize(FLT_MAX, FLT_MAX);
    NS_EXTRA(NSWindow, self)->_title = @"";
    NS_EXTRA(NSWindow, self)->_miniwindowTitle = @"";
    _backgroundColor = [[NSColor windowBackgroundColor] copy];
    NS_EXTRA(NSWindow, self)->_makeSureIsOnAScreen = YES;
    NS_EXTRA(NSWindow, self)->_releaseWhenClosed = YES;
    NS_EXTRA(NSWindow, self)->_viewsNeedDisplay = YES;
    // Titled windows are restorable by default, borderless ones are not.
    NS_EXTRA(NSWindow, self)->_restorable = (styleMask & NSWindowStyleMaskTitled) != 0;
    NS_EXTRA(NSWindow, self)->_bottomCornerRounded = YES;
    NS_EXTRA(NSWindow, self)->_flushNeeded = YES;
    NS_EXTRA(NSWindow, self)->_resizeIncrements = NSMakeSize(1, 1);
    NS_EXTRA(NSWindow, self)->_contentResizeIncrements = NSMakeSize(1, 1);

    NS_EXTRA(NSWindow, self)->_threadToContext = [[NSMutableDictionary alloc] init];

    NSRect backgroundFrame = {NSZeroPoint, _frame.size};
    _backgroundView = [[[[self class] frameViewClassForStyleMask: styleMask]
            alloc] initWithFrame: backgroundFrame];
    [_backgroundView setAutoresizesSubviews: YES];
    [_backgroundView
            setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [_backgroundView _setWindow: self];
    [_backgroundView setNextResponder: self];

    // See the QUIRK above: not -contentRectForFrameRect:.
    NSRect contentViewFrame = contentRectInFrame(self, backgroundFrame);
    NSView *contentView = [[NSView alloc] initWithFrame: contentViewFrame];
    [contentView setAutoresizesSubviews: YES];
    [contentView
            setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

    if ([self _menuStripPossible]) {
        NSRect menuFrame = NSMakeRect(
                contentViewFrame.origin.x, NSMaxY(contentViewFrame),
                contentViewFrame.size.width, [NSMainMenuView menuHeight]);

        // We all need to share the main menu!
        NS_EXTRA(NSWindow, self)->_menu = [[NSApp mainMenu] retain];

        NS_EXTRA(NSWindow, self)->_menuView = [[NSMainMenuView alloc] initWithFrame: menuFrame
                                                     menu: NS_EXTRA(NSWindow, self)->_menu];
        // As in the menu bar, the first menu of the strip carries the application name.
        [NS_EXTRA(NSWindow, self)->_menuView setApplicationName: [NSMenuBarController applicationName]];
        [NS_EXTRA(NSWindow, self)->_menuView setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
        [_backgroundView addSubview: NS_EXTRA(NSWindow, self)->_menuView];
        // The strip is there for a menu set later, and takes no room until there are items to show.
        if (![self hasMainMenu])
            [NS_EXTRA(NSWindow, self)->_menuView setHidden: YES];
    }

    // The layout rectangle that -setContentView: works out does not send -contentRectForFrameRect: either.
    NS_EXTRA(NSWindow, self)->_installingFirstContentView = YES;
    [self setContentView: contentView];
    NS_EXTRA(NSWindow, self)->_installingFirstContentView = NO;
    [contentView release];
    [_backgroundView setNeedsDisplay: YES];

    if (!(NS_EXTRA(NSWindow, self)->_styleMask & NSAppKitPrivateWindow)) {
        [[NSApplication sharedApplication] _addWindow: self];
    }
    return self;
}

- (instancetype) initWithContentRect: (NSRect) contentRect
                           styleMask: (NSWindowStyleMask) styleMask
                             backing: (NSBackingStoreType) backing
                               defer: (BOOL) defer
                              screen: (NSScreen *) screen
{
    // The content rectangle is relative to the origin of the screen, for no screen to that of the global space. The
    // designated initializer gets it as it is, and -setFrameOrigin: moves the window to the screen (what overrides of
    // the two are sent on macOS 26.7.3, black-box observation). The designated initializer does not move a titled window
    // onto the main screen then: it would compare a relative rectangle with that screen, as macOS does.
    NS_EXTRA(NSWindow, self)->_isPlacedOnGivenScreen = screen != nil;
    self = [self initWithContentRect: contentRect
                           styleMask: styleMask
                             backing: backing
                               defer: defer];
    if (screen != nil) {
        NSPoint origin = [self frame].origin, screenOrigin = [screen frame].origin;
        [self setFrameOrigin: NSMakePoint(origin.x + screenOrigin.x, origin.y + screenOrigin.y)];
    }
    return self;
}

+ defaultAnimationForKey: (NSString *) key {
    return nil;
}

- (instancetype) animator {
    // Property changes are applied immediately, so the window is its own
    // animator rather than a proxy that animates them.
    return self;
}

- (NSDictionary *) animations {
    return NS_EXTRA(NSWindow, self)->_animations;
}

- animationForKey: (NSString *) key {
    return [NS_EXTRA(NSWindow, self)->_animations objectForKey: key];
}

- (void) setAnimations: (NSDictionary *) dictionary {
    dictionary = [dictionary copy];
    [NS_EXTRA(NSWindow, self)->_animations release];
    NS_EXTRA(NSWindow, self)->_animations = dictionary;
}

- (NSWindow *) initWithWindowRef: (void *) carbonRef {
    NSUnimplementedMethod();
    return nil;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    // The views leave the window first: -viewWillMoveToWindow: and -viewDidMoveToWindow are application
    // code that may use any part of the window, so nothing of it is released before. The window
    // reports no content view meanwhile, as on macOS.
    NSView *contentView = _contentView;
    _contentView = nil;
    NS_EXTRA(NSWindow, self)->_isTearingDown = YES;
    // The toolbar does not retain its window; one that outlives this window (another owner
    // holds it, or toolbars with one identifier follow each other's appearance) must not
    // keep reaching the freed window.
    [_toolbar _setWindow: nil];
    [_backgroundView setNextResponder: nil];
    [_backgroundView _setWindow: nil];
    [self _dropPendingCursorRects];
    [self _unbindTitleFromContentViewController];
    for (NSUInteger i = 0; i < 3; i++)
        [NS_EXTRA(NSWindow, self)->_standardWindowButtons[i] release];
    [NS_EXTRA(NSWindow, self)->_animations release];
    [NS_EXTRA(NSWindow, self)->_tabGroup _windowWillDeallocate];
    [NS_EXTRA(NSWindow, self)->_tabGroup release];
    [NS_EXTRA(NSWindow, self)->_separatorTrackingAdapters release];
    [NS_EXTRA(NSWindow, self)->_scrollViewsUnderTitlebar release];
    NS_EXTRA(NSWindow, self)->_scrollViewsUnderTitlebar = nil;
    [NS_EXTRA(NSWindow, self)->_tabbingIdentifier release];
    [NS_EXTRA(NSWindow, self)->_sessionToplevelName release];
    [NS_EXTRA(NSWindow, self)->_subtitle release];
    [NS_EXTRA(NSWindow, self)->_childWindows release];
    [NS_EXTRA(NSWindow, self)->_representedFilename release];
    [_representedURL release];
    [NS_EXTRA(NSWindow, self)->_title release];
    [NS_EXTRA(NSWindow, self)->_miniwindowTitle release];
    [_miniwindowImage release];
    [NS_EXTRA(NSWindow, self)->_appearance release];
    id<NSWindowDelegate> delegate = loadWeakRetained((id *) &_delegate);
    objc_storeWeak((id *) &_delegate, nil);
    updateWindowDelegateNotifications(self, delegate, nil);
    [delegate release];
    objc_storeWeak((id *) &NS_EXTRA(NSWindow, self)->_windowController, nil);
    objc_storeWeak(&NS_EXTRA(NSWindow, self)->_appearanceSource, nil);
    [_toolbar release];
    _toolbar = nil;
    [_backgroundView release];
    [NS_EXTRA(NSWindow, self)->_menu release];
    [NS_EXTRA(NSWindow, self)->_menuView release];
    [contentView release];
    [NS_EXTRA(NSWindow, self)->_contentViewController release];
    [_backgroundColor release];
    [_sharedFieldEditor release];
    [NS_EXTRA(NSWindow, self)->_draggedTypes release];
    [NS_EXTRA(NSWindow, self)->_trackingAreas release];
    [NS_EXTRA(NSWindow, self)->_mouseDownViews release];
    [_autosaveFrameName release];
    if (NS_EXTRA(NSWindow, self)->_windowRef != NULL) {
        _HIWindowDisposeForeign(NS_EXTRA(NSWindow, self)->_windowRef);
        NS_EXTRA(NSWindow, self)->_windowRef = NULL;
    }
    [_platformWindow invalidate];
    [_platformWindow release];
    _platformWindow = nil;
    [self _dropThreadContexts];
    [NS_EXTRA(NSWindow, self)->_undoManager release];
    [NS_EXTRA(NSWindow, self)->_identifier release];
    [NS_EXTRA(NSWindow, self)->_colorSpace release];
    [NS_EXTRA(NSWindow, self)->_constraintVisualization release];
    [NS_EXTRA(NSWindow, self)->_titlebarAccessoryViewControllers release];
    [NS_EXTRA(NSWindow, self)->_inspectorBar release];
    // A weak slot has to be unregistered before the memory holding it goes.
    objc_storeWeak((id *) &_firstResponder, nil);
    NS_EXTRA_FREE(NSWindow, self);
    [super dealloc];
}

- (void) _updatePlatformWindowTitle {
    NSString *title;

    if ([self isMiniaturized])
        title = [self miniwindowTitle];
    else
        title = [self title];

    if (NS_EXTRA(NSWindow, self)->_isDocumentEdited)
        title = [@"* " stringByAppendingString: title];

    [_platformWindow setTitle: title];
}

/*
  There are issues when creating a Win32 handle on a non-main thread, so we
  always do it on the main thread
 */
- (void) _createPlatformWindowOnMainThread {
    if (_platformWindow != nil)
        return;
    _platformWindow = [[NSDisplay currentDisplay] newWindowWithDelegate: self];
    if (NS_EXTRA(NSWindow, self)->_dynamicDepthLimit)
        NS_EXTRA(NSWindow, self)->_depthLimit = [[NSScreen mainScreen] depth];
    if (NS_EXTRA(NSWindow, self)->_sharingType != NSWindowSharingReadOnly) // what a new CGSWindow has
        [[_platformWindow cgsWindow] setSharingType: (CGWindowSharingType) NS_EXTRA(NSWindow, self)->_sharingType];
    [self _updatePlatformTitlebarKindForStyleMask: NS_EXTRA(NSWindow, self)->_styleMask];
    [self _updatePlatformDarkFrame];
    NS_EXTRA(NSWindow, self)->_levelIsLowered = NO;
    [self _updateLevelForActivation];

    // A window recreated from saved state can have its session name before the native window
    // exists. The session request must precede the first surface commit.
    if ([NS_EXTRA(NSWindow, self)->_sessionToplevelName length] > 0 &&
        [_platformWindow respondsToSelector: @selector(setSessionToplevelName:restoring:)])
        [_platformWindow setSessionToplevelName: NS_EXTRA(NSWindow, self)->_sessionToplevelName
                                       restoring: NS_EXTRA(NSWindow, self)->_restoringSessionToplevel];

    [self _updatePlatformWindowTitle];

    [[NSDraggingManager draggingManager] registerWindow: self dragTypes: nil];
}

- (CGContextRef) cgContext {
    return (CGContextRef) [[self _platformWindow] cgContext];
}

// What the window shows of a title bar, for the window system's window to follow (see CGSToplevelTitlebarKind): none, the
// standard one, or a title bar that is there but shows nothing of its own (the application draws its header).
- (int) _titlebarKindForStyleMask: (NSUInteger) styleMask {
    if (![self _hasTitlebarForStyleMask: styleMask])
        return kCGSToplevelTitlebarNone;
    return [self _hasInvisibleTitlebarForStyleMask: styleMask] ? kCGSToplevelTitlebarHidden : kCGSToplevelTitlebarStandard;
}

- (void) _updatePlatformTitlebarKindForStyleMask: (NSUInteger) styleMask {
    [_platformWindow setTitlebarKind: [self _titlebarKindForStyleMask: styleMask]];
    [self _updateMenuViewForInvisibleTitlebar];
}

- (void) setStyleMask: (NSWindowStyleMask) mask {
    NSWindowStyleMask changed = NS_EXTRA(NSWindow, self)->_styleMask ^ mask;
    NS_EXTRA(NSWindow, self)->_styleMask = mask;
    // The buttons stay the same objects, and -performClose: asks the close button. GUESS: this also enables a button
    // that the application had disabled before.
    static const NSWindowStyleMask enabling[] = {NSWindowStyleMaskClosable, NSWindowStyleMaskMiniaturizable,
                                                 NSWindowStyleMaskResizable};
    for (NSWindowButton kind = NSWindowCloseButton; kind <= NSWindowZoomButton; kind++)
        if (changed & enabling[kind])
            [NS_EXTRA(NSWindow, self)->_standardWindowButtons[kind] setEnabled: (mask & enabling[kind]) != 0];
    // Update the fullscreen menu strip before _updatePlatformTitlebarKindForStyleMask: runs
    // _updateMenuViewForInvisibleTitlebar with the previous frame size.
    [self _updateMenuViewForFullScreen];
    [self _updatePlatformTitlebarKindForStyleMask: mask];
    [_platformWindow setStyleMask: NS_EXTRA(NSWindow, self)->_styleMask];
    // What the frame adds around the content, and so the frame size limits, depend on the style.
    [self _sizeLimitsChanged];

    if ((changed & NSWindowStyleMaskFullSizeContentView) && _toolbar != nil) {
        [_toolbar layoutFrameSizeWithWidth: NSWidth([_backgroundView bounds])];
        // The content view goes under the toolbar or beside it.
        [_backgroundView addSubview: [_toolbar _view]];
    }
    [_backgroundView resizeSubviewsWithOldSize: [_backgroundView frame].size];
    // Who draws the buttons may have changed with the mask.
    [self _updateTitlebarContents];
    [_backgroundView setNeedsDisplay: YES]; // FIXME: verify this is done
}

- (void) postNotificationName: (NSNotificationName) name {
    [[NSNotificationCenter defaultCenter] postNotificationName: name
                                                        object: self];
}

// Protects _threadToContext and _contextGeneration of every window, for a few instructions: never while a context is
// made (the window it belongs to may first have to be made on the main thread) or released.
static pthread_mutex_t threadContextsLock = PTHREAD_MUTEX_INITIALIZER;
// The windows (not retained) that threads other than the main one have drawn into. NULL until there is one.
static CFMutableSetRef windowsOfThreads;
static pthread_once_t observeThreadsOnce = PTHREAD_ONCE_INIT;

static void observeThreads(void) {
    windowsOfThreads = CFSetCreateMutable(NULL, 0, NULL);
    [[NSNotificationCenter defaultCenter] addObserver: [NSWindow class]
                                             selector: @selector(_threadWillExit:)
                                                 name: NSThreadWillExitNotification
                                               object: nil];
}

// A thread that ends takes its contexts along. The class observes this, not the windows: a window may be deallocated
// while a thread ends.
+ (void) _threadWillExit: (NSNotification *) notification {
    NSValue *key = [NSValue valueWithPointer: [notification object]];
    NSMutableArray *contexts = [[NSMutableArray alloc] init];

    pthread_mutex_lock(&threadContextsLock);
    for (NSWindow *window in (NSSet *) windowsOfThreads) {
        NSGraphicsContext *context = [NS_EXTRA(NSWindow, window)->_threadToContext objectForKey: key];
        if (context != nil)
            [contexts addObject: context];
        [NS_EXTRA(NSWindow, window)->_threadToContext removeObjectForKey: key];
    }
    pthread_mutex_unlock(&threadContextsLock);
    [contexts release];
}

- (void) _dropThreadContexts {
    pthread_mutex_lock(&threadContextsLock);
    if (windowsOfThreads != NULL)
        CFSetRemoveValue(windowsOfThreads, self);
    pthread_mutex_unlock(&threadContextsLock);
    [NS_EXTRA(NSWindow, self)->_threadToContext release];
}

- (NSGraphicsContext *) graphicsContext {
    NSValue *key = [NSValue valueWithPointer: [NSThread currentThread]];

    pthread_mutex_lock(&threadContextsLock);
    NSGraphicsContext *context = [[NS_EXTRA(NSWindow, self)->_threadToContext objectForKey: key] retain];
    NSUInteger generation = NS_EXTRA(NSWindow, self)->_contextGeneration;
    pthread_mutex_unlock(&threadContextsLock);

    if (!context) {
        BOOL onMain = [NSThread isMainThread];
        if (!onMain)
            pthread_once(&observeThreadsOnce, observeThreads);
        context = [[NSGraphicsContext graphicsContextWithWindow: self] retain];
        // If the main thread resized the window meanwhile, this one may be for the old size: it is not kept.
        pthread_mutex_lock(&threadContextsLock);
        if (generation == NS_EXTRA(NSWindow, self)->_contextGeneration)
            [NS_EXTRA(NSWindow, self)->_threadToContext setObject: context forKeyedSubscript: key];
        if (!onMain)
            CFSetAddValue(windowsOfThreads, self);
        pthread_mutex_unlock(&threadContextsLock);
    }

    return [context autorelease];
}

- (void) platformWindowDidInvalidateCGContext: (CGWindow *) window {
    NSMutableDictionary *contexts = [[NSMutableDictionary alloc] init];

    pthread_mutex_lock(&threadContextsLock);
    NSMutableDictionary *old = NS_EXTRA(NSWindow, self)->_threadToContext;
    NS_EXTRA(NSWindow, self)->_threadToContext = contexts;
    NS_EXTRA(NSWindow, self)->_contextGeneration++;
    pthread_mutex_unlock(&threadContextsLock);
    [old release];
}

- (NSDictionary *) deviceDescription {
    return [NSDictionary dictionaryWithObjectsAndKeys:
        [NSValue valueWithSize: NSMakeSize(72.0, 72.0)], NSDeviceResolution,
        [NSValue valueWithSize: [self frame].size], NSDeviceSize,
        NSDeviceRGBColorSpace, NSDeviceColorSpaceName,
        [NSNumber numberWithInt: 8], NSDeviceBitsPerSample,
        [NSNumber numberWithBool: YES], NSDeviceIsScreen, nil
    ];
}

// The content rectangle as the Window Manager counts it: global coordinates with the origin at the top left of the
// main screen
- (Rect) _carbonContentRect {
    NSRect content = [self contentRectForFrameRect: _frame];
    NSArray *screens = [NSScreen screens];
    CGFloat top = [screens count] > 0 ? NSMaxY([[screens objectAtIndex: 0] frame]) : 0;
    Rect rect = {(short) (top - NSMaxY(content)), (short) NSMinX(content),
                 (short) (top - NSMinY(content)), (short) NSMaxX(content)};
    return rect;
}

// A WindowRef is for 32-bit programs: the Window Manager is not available to 64-bit applications (Carbon 64-Bit Guide),
// and macOS 26.7.3 answers NULL to a 64-bit program here (observed with a titled window that was on screen).
- (void *) windowRef {
#ifdef __LP64__
    return NULL;
#else
    Rect content = [self _carbonContentRect];

    if (NS_EXTRA(NSWindow, self)->_windowRef == NULL) {
        id platform = [self _platformWindow];
        if (![platform respondsToSelector: @selector(cgsWindow)])
            return NULL;
        CGSWindow *window = [platform cgsWindow];
        if (window == nil)
            return NULL;
        NS_EXTRA(NSWindow, self)->_windowRef =
                _HIWindowCreateForeign(window.windowId, &content);
    } else {
        _HIWindowSetForeignContent(NS_EXTRA(NSWindow, self)->_windowRef, &content);
    }
    return NS_EXTRA(NSWindow, self)->_windowRef;
#endif
}

// Views are drawn on the main thread one after another whatever this says,
// which the documentation allows: the flag only permits concurrent drawing.
- (BOOL) allowsConcurrentViewDrawing {
    return !NS_EXTRA(NSWindow, self)->_concurrentViewDrawingDisabled;
}

- (void) setAllowsConcurrentViewDrawing: (BOOL) allows {
    NS_EXTRA(NSWindow, self)->_concurrentViewDrawingDisabled = !allows;
}

- (NSView *) contentView {
    return _contentView;
}

- (id) delegate {
    return objc_loadWeak((id *) &_delegate);
}

- (NSString *) title {
    return NS_EXTRA(NSWindow, self)->_title;
}

- (NSString *) representedFilename {
    return NS_EXTRA(NSWindow, self)->_representedFilename;
}

- (NSURL *) representedURL {
    return _representedURL;
}

- (NSWindowLevel) level {
    return _level;
}

- (NSRect) frame {
    return _frame;
}

- (NSWindowStyleMask) styleMask {
    return NS_EXTRA(NSWindow, self)->_styleMask;
}

- (NSBackingStoreType) backingType {
    return NS_EXTRA(NSWindow, self)->_backingType;
}

- (NSWindowBackingLocation) preferredBackingLocation {
    NSUnimplementedMethod();
    return 0;
}

- (void) setPreferredBackingLocation: (NSWindowBackingLocation) location {
    NSUnimplementedMethod();
}

- (NSWindowBackingLocation) backingLocation {
    NSUnimplementedMethod();
    return 0;
}

// minSize and contentMinSize (and maxSize and contentMaxSize) are two views of one limit: the
// content size is kept, and the frame size is that plus what the frame adds around the content
// (title bar, toolbar) in the current style. The last setter called wins. The _minSize and
// _maxSize ivars are unused.
- (NSSize) _frameChrome {
    return [self frameRectForContentRect: NSZeroRect].size;
}

- (NSSize) minSize {
    NSSize content = NS_EXTRA(NSWindow, self)->_contentMinSize;
    NSSize chrome = [self _frameChrome];
    return NSMakeSize(content.width + chrome.width, content.height + chrome.height);
}

- (NSSize) maxSize {
    NSSize content = NS_EXTRA(NSWindow, self)->_contentMaxSize;
    NSSize chrome = [self _frameChrome];
    return NSMakeSize(content.width + chrome.width, content.height + chrome.height);
}

- (NSSize) contentMinSize {
    return NS_EXTRA(NSWindow, self)->_contentMinSize;
}

- (NSSize) contentMaxSize {
    return NS_EXTRA(NSWindow, self)->_contentMaxSize;
}

// Stored only: Cocotron has no full screen mode that applies them.
- (NSSize) minFullScreenContentSize {
    return NS_EXTRA(NSWindow, self)->_minFullScreenContentSize;
}

- (void) setMinFullScreenContentSize: (NSSize) value {
    NS_EXTRA(NSWindow, self)->_minFullScreenContentSize = value;
}

- (NSSize) maxFullScreenContentSize {
    return NS_EXTRA(NSWindow, self)->_maxFullScreenContentSize;
}

- (void) setMaxFullScreenContentSize: (NSSize) value {
    NS_EXTRA(NSWindow, self)->_maxFullScreenContentSize = value;
}

- (BOOL) isOneShot {
    return NS_EXTRA(NSWindow, self)->_isOneShot;
}

- (BOOL) isOpaque {
    return NS_EXTRA(NSWindow, self)->_isOpaque;
}

- (BOOL) hasDynamicDepthLimit {
    return NS_EXTRA(NSWindow, self)->_dynamicDepthLimit;
}

- (BOOL) isReleasedWhenClosed {
    return NS_EXTRA(NSWindow, self)->_releaseWhenClosed;
}

- (BOOL) preventsApplicationTerminationWhenModal {
    return !NS_EXTRA(NSWindow, self)->_allowsTerminationWhenModal;
}

- (void) setPreventsApplicationTerminationWhenModal: (BOOL) prevents {
    NS_EXTRA(NSWindow, self)->_allowsTerminationWhenModal = !prevents;
}

- (BOOL) hidesOnDeactivate {
    return NS_EXTRA(NSWindow, self)->_hidesOnDeactivate;
}

- (BOOL) worksWhenModal {
    // We do work when we're running a modal session
    return (NS_EXTRA(NSWindow, self)->_sheetContext && [NS_EXTRA(NSWindow, self)->_sheetContext modalSession] != nil);
}

- (BOOL) isSheet {
    return (NS_EXTRA(NSWindow, self)->_styleMask & NSDocModalWindowMask) ? YES : NO;
}

- (BOOL) acceptsMouseMovedEvents {
    return NS_EXTRA(NSWindow, self)->_acceptsMouseMovedEvents;
}

- (BOOL) isExcludedFromWindowsMenu {
    return NS_EXTRA(NSWindow, self)->_excludedFromWindowsMenu;
}

- (BOOL) isAutodisplay {
    return NS_EXTRA(NSWindow, self)->_isAutodisplay;
}

- (BOOL) isFlushWindowDisabled {
    return NS_EXTRA(NSWindow, self)->_isFlushWindowDisabled;
}

- (NSString *) frameAutosaveName {
    return _autosaveFrameName;
}

- (BOOL) hasShadow {
    return NS_EXTRA(NSWindow, self)->_hasShadow;
}

- (BOOL) ignoresMouseEvents {
    return NS_EXTRA(NSWindow, self)->_ignoresMouseEvents;
}

- (NSSize) aspectRatio {
    return NS_EXTRA(NSWindow, self)->_aspectRatio;
}

- (NSSize) contentAspectRatio {
    return NS_EXTRA(NSWindow, self)->_contentAspectRatio;
}

- (BOOL) autorecalculatesKeyViewLoop {
    return NS_EXTRA(NSWindow, self)->_autorecalculatesKeyViewLoop;
}

- (BOOL) canHide {
    return NS_EXTRA(NSWindow, self)->_canHide;
}

- (BOOL) canStoreColor {
    return NS_EXTRA(NSWindow, self)->_canStoreColor;
}

- (BOOL) showsResizeIndicator {
    return NS_EXTRA(NSWindow, self)->_showsResizeIndicator;
}

- (BOOL) showsToolbarButton {
    return NS_EXTRA(NSWindow, self)->_showsToolbarButton;
}

- (BOOL) displaysWhenScreenProfileChanges {
    return NS_EXTRA(NSWindow, self)->_displaysWhenScreenProfileChanges;
}

- (BOOL) isMovableByWindowBackground {
    return NS_EXTRA(NSWindow, self)->_isMovableByWindowBackground;
}

- (BOOL) allowsToolTipsWhenApplicationIsInactive {
    return NS_EXTRA(NSWindow, self)->_allowsToolTipsWhenApplicationIsInactive;
}

- (NSImage *) miniwindowImage {
    return _miniwindowImage;
}

- (NSString *) miniwindowTitle {
    return NS_EXTRA(NSWindow, self)->_miniwindowTitle;
}

- (NSDockTile *) dockTile {
    NSUnimplementedMethod();
    return nil;
}

- (NSColor *) backgroundColor {
    return _backgroundColor;
}

- (CGFloat) alphaValue {
    return NS_EXTRA(NSWindow, self)->_alphaValue;
}

// A window with a dynamic depth limit has the depth of its screen once it has a device, and none
// (0) after the dynamic limit is turned off (observed on macOS 10.14.4; test:
// tests/appkit-screen-depth.m).
- (NSWindowDepth) depthLimit {
    return NS_EXTRA(NSWindow, self)->_depthLimit;
}

- (NSSize) resizeIncrements {
    return NS_EXTRA(NSWindow, self)->_resizeIncrements;
}

- (NSSize) contentResizeIncrements {
    return NS_EXTRA(NSWindow, self)->_contentResizeIncrements;
}

- (BOOL) preservesContentDuringLiveResize {
    return NO;
}

- (NSToolbar *) toolbar {
    return _toolbar;
}

- (NSView *) initialFirstResponder {
    return _initialFirstResponder;
}

- (void) setDelegate: (id<NSWindowDelegate>) delegate {
    id<NSWindowDelegate> oldDelegate = loadWeakRetained((id *) &_delegate);
    objc_storeWeak((id *) &_delegate, delegate);
    updateWindowDelegateNotifications(self, oldDelegate, delegate);
    [oldDelegate release];
}

- (void) _makeSureIsOnAScreen {
    // Without screens there is nowhere to move the window to.
    if (!NS_EXTRA(NSWindow, self)->_makeSureIsOnAScreen || ![self isVisible] || [self isMiniaturized] ||
        [[NSScreen screens] count] == 0) {
        return;
    }
    // A pop-up attached to a window belongs at its offset from that window, which is the one that is kept on a screen.
    // The frame such a window is believed to have may be off the screen where the window system does not tell its place.
    if ([self parentWindow] != nil && [self _windowPresentation] == DarlingWindowPresentationPopup)
        return;

    NSRect frame = _frame;
    BOOL changed = NO;
#if 1
    BOOL tooFarLeft = YES, tooFarRight = YES, tooFarUp = YES, tooFarDown = YES;
    CGFloat leastX = 0, maxX = 0, leastY = 0, maxY = 0;

    for (NSScreen *screen in [NSScreen screens]) {
        NSRect screenFrame = [screen frame];

        if (NSMaxX(frame) > screenFrame.origin.x + 20)
            tooFarLeft = NO;
        if (frame.origin.x < NSMaxX(screenFrame) - 20)
            tooFarRight = NO;
        if (frame.origin.y < NSMaxY(screenFrame) - 20)
            tooFarUp = NO;
        if (NSMaxY(frame) > screenFrame.origin.y + 20)
            tooFarDown = NO;

        if (screenFrame.origin.x < leastX)
            leastX = screenFrame.origin.x;
        if (screenFrame.origin.y < leastY)
            leastY = screenFrame.origin.y;
        if (NSMaxX(screenFrame) > maxX)
            maxX = NSMaxX(screenFrame);
        if (NSMaxY(screenFrame) > maxY)
            maxY = NSMaxY(screenFrame);
    }

    if (tooFarLeft) {
        frame.origin.x = (leastX + 20) - frame.size.width;
        changed = YES;
    }
    if (tooFarRight) {
        frame.origin.x = maxX - 20;
        changed = YES;
    }
    if (tooFarUp) {
        frame.origin.y = (maxY - 20) - frame.size.height;
        changed = YES;
    }
    if (tooFarDown) {
        changed = YES;
        frame.origin.y = (leastY + 20) - frame.size.height;
    }
#else
    NSRect virtual = NSZeroRect;

    for (NSScreen *screen in [NSScreen screens]) {
        NSRect screenFrame = [screen frame];
        virtual = NSUnionRect(virtual, screen);
    }
    virtual = NSInsetRect(virtual, 20, 20);

    if (NSMaxX(frame) < virtual.origin.x) {
        frame.origin.x = virtual.origin.x - frame.size.width;
        changed = YES;
    }
    if (frame.origin.x > NSMaxX(virtual)) {
        frame.origin.x = NSMaxX(virtual);
        changed = YES;
    }

    if (NSMaxY(frame) > NSMaxY(virtual)) {
        frame.origin.y = NSMaxY(virtual) - frame.size.height;
        changed = YES;
    }
    if (NSMaxY(frame) < virtual.origin.y) {
        changed = YES;
        frame.origin.y = virtual.origin.y - frame.size.height;
    }
#endif

    // A window that sits exactly at the limit (a window an application keeps hidden at the screen's corner)
    // computes its own frame back. Setting it would only restart the check (-setFrame:display: asks for
    // another one) and make the platform window reconfigure itself, which the window system reports
    // back: a loop that spins the application's main thread while it is idle.
    if (changed && !NSEqualRects(frame, _frame)) {
        [self setFrame: frame display: YES];
    }
    NS_EXTRA(NSWindow, self)->_makeSureIsOnAScreen = NO;
}

- (void) setFrame: (NSRect) frame display: (BOOL) display {
    [self setFrame: frame display: display animate: NO];
}

- (void) _animateWithContext: (NSWindowAnimationContext *) context {
    NSRect frame = [self frame];
    NSDictionary *userInfo = [NSDictionary dictionaryWithObject: context forKey: @"NSWindowAnimationContext"];

    if (NS_EXTRA(NSWindow, self)->_animationContext == nil)
        NS_EXTRA(NSWindow, self)->_animationContext = [context retain];

    if (NS_EXTRA(NSWindow, self)->_animationContext != context)
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %@]: attempt to animate frame while "
                            @"animation still in progress",
                            [self class], NSStringFromSelector(_cmd)];

    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSWindowWillAnimateNotification
                          object: self
                        userInfo: userInfo];

    [context decrement];

    if ([context stepCount] > 0) {
        frame.origin.x += [context stepRect].origin.x;
        frame.origin.y += [context stepRect].origin.y;
        frame.size.width += [context stepRect].size.width;
        frame.size.height += [context stepRect].size.height;
    } else
        frame = [context targetRect];

    [self setFrame: frame display: [context display]];

    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSWindowAnimatingNotification
                          object: self
                        userInfo: userInfo];

    if ([context stepCount] > 0) {
        [self performSelector: _cmd
                   withObject: context
                   afterDelay: [context stepInterval]];
    } else {
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSWindowDidAnimateNotification
                              object: self
                            userInfo: userInfo];

        [NS_EXTRA(NSWindow, self)->_animationContext release];
        NS_EXTRA(NSWindow, self)->_animationContext = nil;
#if 0
        if ([_backgroundView cachesImageForAnimation])
            [_backgroundView invalidateCachedImage];
#endif
    }
}

- (NSWindowAnimationContext *) _animationContext {
    return NS_EXTRA(NSWindow, self)->_animationContext;
}

- (void) setFrame: (NSRect) newFrame
          display: (BOOL) display
          animate: (BOOL) animate
{
    // A frame set on a window that is on screen goes through -constrainFrameRect:toScreen: (black-box observation on
    // macOS 26.7.3: -setFrame:display:, -setFrame:display:animate: and -setFrameOrigin: of a shown window send it, a
    // hidden window's do not; see the QUIRK there). The window system decides the frame of a window in full screen.
    if ([self isVisible] && !(NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskFullScreen)) {
        newFrame = [self constrainFrameRect: newFrame toScreen: [self _screenForFrame: newFrame]];
    }
    BOOL didSize = !NSEqualSizes(newFrame.size, _frame.size);
    BOOL didMove = !NSEqualPoints(newFrame.origin, _frame.origin);
    NSSize moved = NSMakeSize(newFrame.origin.x - _frame.origin.x, newFrame.origin.y - _frame.origin.y);

    _frame = newFrame;
    NS_EXTRA(NSWindow, self)->_clampedPlatformFrameSize = NSZeroSize;
    NS_EXTRA(NSWindow, self)->_makeSureIsOnAScreen = YES;

    [_backgroundView setFrameSize: _frame.size];
    [_platformWindow setFrame: _frame];
    if (NS_EXTRA(NSWindow, self)->_windowRef != NULL)
        [self windowRef];

    if (didSize) {
        // The views were resized before the platform window, which places the native windows of root layers
        // from its own height; place them again now that it has the new size.
        [_backgroundView _updateLayerContextFrames];
        [self resetCursorRects];
        [self _contentLayoutRectMayHaveChanged];
        // The views have the frames that their constraints give them in the new size before the change is reported, also
        // in a window that is not on screen. The pass that made the change, if any, goes on by itself.
        // Test: tests/appkit-window-set-frame-lays-out.m
        // Not while the window fits itself: what -layout invalidated would then count as fitted.
        if (!NS_EXTRA(NSWindow, self)->_inDisplayCycle && !NS_EXTRA(NSWindow, self)->_inContentSizeFit &&
            ![NSView _isLayingOut])
            [_backgroundView layoutSubtreeIfNeeded];
        [self postNotificationName: NSWindowDidResizeNotification];
    }

    if (didMove) {
        [self _moveChildWindowsBy: moved];
        [self postNotificationName: NSWindowDidMoveNotification];
    }

    // If you setFrame:display:YES before rearranging views with only setFrame:
    // calls (which do not mark the view for display) Cocoa will properly
    // redisplay the views. So, doing a hard display right here is not the right
    // thing to do, delay it.
    if (display) {
        if (!NS_EXTRA(NSWindow, self)->_isDeferred || _platformWindow != nil)
            [self _platformWindow];
        [_backgroundView setNeedsDisplay: YES];
    }

    if (animate) {
        NSWindowAnimationContext *context;
        context = [NSWindowAnimationContext
                contextToTransformWindow: self
                               startRect: [self frame]
                              targetRect: newFrame
                              resizeTime: [self animationResizeTime: newFrame]
                                 display: display];
        [self _animateWithContext: context];
    }
}

- (void) setContentSize: (NSSize) size {
    NSRect content = [self contentRectForFrameRect: [self frame]];
    content.size = size;
    NSRect frame = [self frameRectForContentRect: content];
    [self setFrame: frame display: YES];
}

- (void) setFrameOrigin: (NSPoint) point {
    NSRect frame = [self frame];
    frame.origin = point;
    [self setFrame: frame display: NO];
}

- (void) setFrameTopLeftPoint: (NSPoint) point {
    NSRect frame = [self frame];

    frame.origin.x = point.x;
    frame.origin.y = point.y - frame.size.height;

    [self setFrame: frame display: NO];
}

// The window system limits user resizing to the sizes below, which a platform window reads when
// it is told they changed.
- (void) _sizeLimitsChanged {
    id platform = _platformWindow;
    if ([platform respondsToSelector: @selector(sizeLimitsChanged)])
        [platform sizeLimitsChanged];
}

// QUIRK: the minimum and maximum of the frame and of the content are two views of one limit: setting
// either changes what the other returns and the last call wins (the documentation lists them as
// separate properties). A minimum below what the frame adds around the content is zero as a content
// size, a maximum below it goes negative, and a titled window with no minimum reports a minSize one
// title bar high. Evidence: black-box observation on macOS 26.7.3 (tier 2): after setMinSize 300x200
// contentMinSize is 300x168, a later setContentMinSize 100x100 makes minSize 100x132, and setMaxSize
// 0x0 gives contentMaxSize 0x-32.
// Test: tests/appkit-window-frame-size-limits.m (the quirk_ checks).
- (NSSize) _minFrameSize {
    NSSize content = NS_EXTRA(NSWindow, self)->_contentMinSize;
    NSSize chrome = [self _frameChrome];
    return NSMakeSize(content.width > 0 ? content.width + chrome.width : 0,
                      content.height > 0 ? content.height + chrome.height : 0);
}

- (NSSize) _maxFrameSize {
    NSSize content = NS_EXTRA(NSWindow, self)->_contentMaxSize;
    NSSize chrome = [self _frameChrome];
    return NSMakeSize(content.width > 0 && content.width < FLT_MAX ? content.width + chrome.width : FLT_MAX,
                      content.height > 0 && content.height < FLT_MAX ? content.height + chrome.height : FLT_MAX);
}

- (void) setMinSize: (NSSize) size {
    NSSize chrome = [self _frameChrome];
    NS_EXTRA(NSWindow, self)->_contentMinSize =
            NSMakeSize(MAX(0, size.width - chrome.width), MAX(0, size.height - chrome.height));
    [self _sizeLimitsChanged];
}

- (void) setMaxSize: (NSSize) size {
    NSSize chrome = [self _frameChrome];
    NS_EXTRA(NSWindow, self)->_contentMaxSize =
            NSMakeSize(size.width - chrome.width, size.height - chrome.height);
    [self _sizeLimitsChanged];
}

- (void) setContentMinSize: (NSSize) value {
    NS_EXTRA(NSWindow, self)->_contentMinSize = value;
    [self _sizeLimitsChanged];
}

- (void) setContentMaxSize: (NSSize) value {
    NS_EXTRA(NSWindow, self)->_contentMaxSize = value;
    [self _sizeLimitsChanged];
}

- (void) setContentBorderThickness: (CGFloat) thickness
                           forEdge: (NSRectEdge) edge
{
    // FIXME: should warn, but low priority cosmetic, so we dont, still needs to
    // be implemented
    //   NSUnimplementedMethod();
}

- (void) setMovable: (BOOL) movable {
    NS_EXTRA(NSWindow, self)->_isMovable = movable;
}

- (void) performWindowDragWithEvent: (NSEvent *) event {
    if (!NS_EXTRA(NSWindow, self)->_isMovable || [event type] != NSLeftMouseDown)
        return;

    // The window system moves the window itself where it can, as the window
    // server does on macOS: the window manager or compositor then keeps the
    // window under the pointer until the button is released, and the release
    // goes to it rather than to the application.
    if ([_platformWindow moveByWindowSystem])
        return;

    // Otherwise follow the pointer in screen coordinates. An event's location in the
    // window is measured against where the window really is, which lags
    // behind -setFrameOrigin: while the window system catches up, so
    // converting it with the new frame would feed that lag back in.
    NSPoint origin = [self frame].origin;
    NSPoint first = [NSEvent mouseLocation];
    for (;;) {
        NSEvent *next = [self nextEventMatchingMask: NSLeftMouseUpMask |
                                                     NSLeftMouseDraggedMask];
        if (next == nil || [next type] == NSLeftMouseUp)
            break;

        NSPoint point = [NSEvent mouseLocation];
        [self setFrameOrigin: NSMakePoint(origin.x + point.x - first.x,
                                          origin.y + point.y - first.y)];
    }
}

- (void) setBackingType: (NSBackingStoreType) value {
    NS_EXTRA(NSWindow, self)->_backingType = value;
    NSUnimplementedMethod();
}

- (void) setDynamicDepthLimit: (BOOL) value {
    if (NS_EXTRA(NSWindow, self)->_dynamicDepthLimit == value)
        return;

    NS_EXTRA(NSWindow, self)->_dynamicDepthLimit = value;
    NS_EXTRA(NSWindow, self)->_depthLimit = value ? [[NSScreen mainScreen] depth] : 0;
}

- (void) setOneShot: (BOOL) flag {
    NS_EXTRA(NSWindow, self)->_isOneShot = flag;
}

- (void) setReleasedWhenClosed: (BOOL) flag {
    NS_EXTRA(NSWindow, self)->_releaseWhenClosed = flag;
}

- (void) setHidesOnDeactivate: (BOOL) flag {
    NS_EXTRA(NSWindow, self)->_hidesOnDeactivate = flag;
}

- (void) setAcceptsMouseMovedEvents: (BOOL) flag {
    NS_EXTRA(NSWindow, self)->_acceptsMouseMovedEvents = flag;
    [_platformWindow syncDelegateProperties];
}

- (void) setExcludedFromWindowsMenu: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_excludedFromWindowsMenu = value;
}

- (void) setAutodisplay: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_isAutodisplay = value;
}

- (void) setAutorecalculatesContentBorderThickness: (BOOL) automatic
                                           forEdge: (NSRectEdge) edge
{
    // FIXME: should warn, but low priority cosmetic, so we dont, still needs to
    // be implemented
    //   NSUnimplementedMethod();
}

- (BOOL) _isApplicationWindow {
    return ![self isKindOfClass: [NSPanel class]] && [self isVisible] &&
           ![self isExcludedFromWindowsMenu];
}

- (void) setTitle: (NSString *) title {
    BOOL changed = ![title isEqualToString: NS_EXTRA(NSWindow, self)->_title];

    title = [title copy];
    [NS_EXTRA(NSWindow, self)->_title release];
    NS_EXTRA(NSWindow, self)->_title = title;

    [NS_EXTRA(NSWindow, self)->_miniwindowTitle release];
    NS_EXTRA(NSWindow, self)->_miniwindowTitle = [title copy];

    [self _updatePlatformWindowTitle];

    if ([self _isApplicationWindow])
        [NSApp changeWindowsItem: self title: title filename: NO];
    if (changed)
        NSAccessibilityPostNotification(self, NSAccessibilityTitleChangedNotification);
}

- (void) setTitleWithRepresentedFilename: (NSString *) filename {
    [self setTitle: [NSString
                            stringWithFormat:
                                    @"%@  --  %@", [filename lastPathComponent],
                                    [filename
                                            stringByDeletingLastPathComponent]]];

    if ([self _isApplicationWindow])
        [NSApp changeWindowsItem: self title: filename filename: YES];
}

+ (instancetype) windowWithContentViewController: (NSViewController *) controller {
    // Observed on macOS 26.1: the window is sized to the view's frame; preferredContentSize does not change it.
    NSSize size = [[controller view] frame].size;
    NSWindow *window = [[[self alloc]
            initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
                      styleMask: NSTitledWindowMask | NSClosableWindowMask |
                                 NSMiniaturizableWindowMask | NSResizableWindowMask
                        backing: NSBackingStoreBuffered
                          defer: YES] autorelease];
    [window setContentViewController: controller];
    // Observed on macOS 26.1: the window comes up where -center would put it.
    [window center];
    // Observed on macOS 26.7.3: the title is a binding, and a controller without one gives "Untitled".
    [window bind: NSTitleBinding
            toObject: controller
         withKeyPath: @"title"
             options: [NSDictionary dictionaryWithObject: @"Untitled" forKey: NSNullPlaceholderBindingOption]];
    return window;
}

// The binding +windowWithContentViewController: made ends with the controller; the window keeps the title.
- (void) _unbindTitleFromContentViewController {
    NSViewController *controller = NS_EXTRA(NSWindow, self)->_contentViewController;

    if (controller != nil && [[self infoForBinding: NSTitleBinding] objectForKey: NSObservedObjectKey] == controller)
        [self unbind: NSTitleBinding];
}

- (NSViewController *) contentViewController {
    return NS_EXTRA(NSWindow, self)->_contentViewController;
}

- (void) setContentViewController: (NSViewController *) controller {
    if (controller != NS_EXTRA(NSWindow, self)->_contentViewController)
        [self _unbindTitleFromContentViewController];
    [controller retain];
    [NS_EXTRA(NSWindow, self)->_contentViewController release];
    NS_EXTRA(NSWindow, self)->_contentViewController = controller;
    if (controller != nil) {
        // Observed on macOS 26.1: the content takes the size of the controller's view frame, keeping its top edge,
        // even a 0x0 frame and whatever preferredContentSize says.
        // Test: tests/appkit-window-content-view-controller-size.m
        NSView *view = [controller view];
        NSSize size = [view frame].size;
        NSRect content = [self contentRectForFrameRect: [self frame]];
        content.origin.y += content.size.height - size.height;
        content.size = size;
        [self setFrame: [self frameRectForContentRect: content] display: NO];
        [self setContentView: view];
    }
}

- (void) setContentView: (NSView *) view {
    view = [view retain];
    // Another view ends the content view controller and its title binding (macOS 26.7.3).
    NSViewController *controller = NS_EXTRA(NSWindow, self)->_contentViewController;
    if (controller != nil && (![controller isViewLoaded] || view != [controller view]))
        [self setContentViewController: nil];
    // The initializer installs the first content view with its frame set.
    if (_contentView != nil)
        [view setFrame: [_contentView frame]];

    NSView *previous = _contentView;
    [previous removeFromSuperview];
    _contentView = view;
    [previous _updateLayoutMarginsGuide];
    [previous release];

    // The window places its content view by frame, whatever the view asked for before (macOS 10.14.4 and 26.7.3 report
    // YES after -setContentView:); a view that is to be constraint based again is switched back by the program.
    // Test: tests/appkit-window-content-view-translates.m
    [_contentView setTranslatesAutoresizingMaskIntoConstraints: YES];

    [_backgroundView addSubview: _contentView];
    [_contentView _updateLayoutMarginsGuide];
    // A split view that arrives after the toolbar may not report a resize.
    [(NSView *) [_toolbar _view] _layoutForTrackingSeparators];
    [self _contentLayoutRectMayHaveChanged];
}

- (void) setInitialFirstResponder: (NSView *) view {
    _initialFirstResponder = view;
}

- (void) setMiniwindowImage: (NSImage *) image {
    image = [image retain];
    [_miniwindowImage release];
    _miniwindowImage = image;
}

- (void) setMiniwindowTitle: (NSString *) title {
    title = [title copy];
    [NS_EXTRA(NSWindow, self)->_miniwindowTitle release];
    NS_EXTRA(NSWindow, self)->_miniwindowTitle = title;

    [self _updatePlatformWindowTitle];
}

- (void) setBackgroundColor: (NSColor *) color {
    if (color == nil)
        color = [NSColor windowBackgroundColor];
    color = [color copy];
    [_backgroundColor release];
    _backgroundColor = color;
    [_backgroundView setNeedsDisplay: YES];
}

- (void) setAlphaValue: (CGFloat) value {
    NS_EXTRA(NSWindow, self)->_alphaValue = value;
    [_platformWindow setAlphaValue: value];
}

- (void) _toolbarSizeDidChangeFromOldHeight: (CGFloat) oldHeight {
    NSView *toolbarView = [_toolbar _view];
    NSAutoresizingMaskOptions mask = [[self contentView] autoresizingMask];
    NSRect frame = [self frame];

    [_toolbar
            layoutFrameSizeWithWidth: NSWidth([[self _backgroundView] bounds])];
    // The frame and a full-size content view keep their sizes.
    if ([self _hasFullSizeContentView]) {
        [_backgroundView resizeSubviewsWithOldSize: [_backgroundView bounds].size];
        [_backgroundView setNeedsDisplay: YES];
        if ([_backgroundView isKindOfClass: [NSThemeFrame class]])
            [(NSThemeFrame *) _backgroundView _updateStandardWindowButtons];
        [self _contentLayoutRectMayHaveChanged];
        return;
    }

    CGFloat newHeight = [_toolbar visibleHeight];
    CGFloat contentHeightDelta = newHeight - oldHeight;

    frame.size.height += contentHeightDelta;
    frame.origin.y -= contentHeightDelta;

    NSRect backgroundBounds = [self _backgroundView].bounds;
    NSPoint toolbarOrigin;
    toolbarOrigin.x = backgroundBounds.origin.x;
    toolbarOrigin.y = NSMaxY([[self contentView] frame]) - contentHeightDelta;
    [toolbarView setFrameOrigin: toolbarOrigin];

    [[self contentView] setAutoresizingMask: NSViewNotSizable];
    [self setFrame: frame display: NO animate: NO];

    [[self contentView] setAutoresizingMask: mask];
    [self _contentLayoutRectMayHaveChanged];
}

- (void) setToolbar: (NSToolbar *) toolbar {
    if (toolbar == _toolbar) {
        return;
    }
    toolbar = [toolbar retain];

    CGFloat oldHeight = [_toolbar visibleHeight];
    [_toolbar _setWindow: nil];
    [[_toolbar _view] removeFromSuperview];
    [_toolbar release];
    if (_toolbar != nil) {
        [[self _backgroundView] setNeedsDisplay: YES];
    }

    _toolbar = toolbar;

    if (_toolbar != nil) {
        [_toolbar _setWindow: self];
        [[self _backgroundView] addSubview: [_toolbar _view]];
        [[self _backgroundView] setNeedsDisplay: YES];
    }
    [self _toolbarSizeDidChangeFromOldHeight: oldHeight];
}

- (void) setDefaultButtonCell: (NSButtonCell *) buttonCell {
    [_defaultButtonCell autorelease];
    _defaultButtonCell = [buttonCell retain];
    [_defaultButtonCell setKeyEquivalent: @"\r"];
    [[_defaultButtonCell controlView] setNeedsDisplay: YES];
}

- (void) setWindowController: (NSWindowController *) value {
    // The responder chain is left alone: the window controller puts itself after the window (-[NSWindowController
    // setWindow:]). Observed on macOS 26.7.3 and Mac OS X 10.14.4: setWindowController: nil leaves the controller as
    // the window's next responder, and setWindowController: on a window with another next responder does not insert it.
    objc_storeWeak((id *) &NS_EXTRA(NSWindow, self)->_windowController, value);
    /*
      Cocoa does not setReleasedWhenClosed: NO when setWindowController: is
      called. The NSWindowController class does setReleasedWhenClosed: NO in
      conjunction with setWindowController:

      However, there is one application (AC), which calls setWindowController:
      standalone and does _something else_ which also does
      setReleasedWhenClosed: NO. Perhaps some byproduct of NSDocument,
      NSWindowController or NSWindow. THis hasn't been figured out yet. So, in
      the meantime we do setReleasedWhenClosed: NO since all cases which do call
      setWindowController: also want setReleasedWhenClosed: NO.
    */
    [self setReleasedWhenClosed: NO];
}

// QUIRK: NSWindow responds to -document, which is the document of the window's window controller (nil without a
// controller or a document). Not in the public NSWindow interface. Evidence: black-box observation on Mac OS X 10.14.4
// (tier 2): a new window answers nil, and a window whose controller was added to an NSDocument answers that document,
// and nil again once the controller's document is cleared. Test: tests/appkit-window-document.m
- (id) document {
    return [[self windowController] document];
}

- (void) setDocumentEdited: (BOOL) flag {
    NS_EXTRA(NSWindow, self)->_isDocumentEdited = flag;
    [self _updatePlatformWindowTitle];
}

// An aspect ratio and resize increments cancel each other; the frame and the content value of one kind can both be
// set, and the content one takes precedence (documented for the increments; GUESS for the ratios, by analogy).
// GUESS: a cancelled ratio answers {0, 0} and cancelled increments {1, 1}, the defaults (the ratios' is a GUESS too).
- (void) _cancelResizeIncrements {
    NS_EXTRA(NSWindow, self)->_resizeIncrements = NSMakeSize(1, 1);
    NS_EXTRA(NSWindow, self)->_contentResizeIncrements = NSMakeSize(1, 1);
}

- (void) _cancelAspectRatios {
    NS_EXTRA(NSWindow, self)->_aspectRatio = NSZeroSize;
    NS_EXTRA(NSWindow, self)->_contentAspectRatio = NSZeroSize;
    [self _sizeLimitsChanged]; // the window system is told the ratio with them
}

// The ratio the user's resize keeps, of the frame less `border`; NSZeroSize for none.
- (NSSize) _resizeAspectRatioWithBorder: (NSSize *) border {
    NSSize ratio = NS_EXTRA(NSWindow, self)->_contentAspectRatio;
    *border = NSZeroSize;
    if (ratio.width > 0 && ratio.height > 0) {
        *border = [self _frameChrome];
        return ratio;
    }
    ratio = NS_EXTRA(NSWindow, self)->_aspectRatio;
    return ratio.width > 0 && ratio.height > 0 ? ratio : NSZeroSize;
}

- (void) setContentAspectRatio: (NSSize) value {
    [self _cancelResizeIncrements];
    NS_EXTRA(NSWindow, self)->_contentAspectRatio = value;
    [self _sizeLimitsChanged]; // the window system is told the ratio with them
}

- (void) setHasShadow: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_hasShadow = value;
    [_platformWindow setHasShadow: value];
}

- (BOOL) _takesMouseWhereDrawn {
    return !NS_EXTRA(NSWindow, self)->_ignoresMouseEventsSet && ![self isOpaque];
}

- (void) setIgnoresMouseEvents: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_ignoresMouseEvents = value;
    NS_EXTRA(NSWindow, self)->_ignoresMouseEventsSet = YES;
    [_platformWindow syncDelegateProperties];
}

- (void) setAspectRatio: (NSSize) value {
    [self _cancelResizeIncrements];
    NS_EXTRA(NSWindow, self)->_aspectRatio = value;
    [self _sizeLimitsChanged]; // the window system is told the ratio with them
}

- (void) setAutorecalculatesKeyViewLoop: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_autorecalculatesKeyViewLoop = value;
}

- (void) setCanHide: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_canHide = value;
}

// There is no login window to show windows on, so the flag is only stored.
- (void) setCanBecomeVisibleWithoutLogin: (BOOL) flag {
    NS_EXTRA(NSWindow, self)->_canBecomeVisibleWithoutLogin = flag;
}

- (NSWindowTab *) tab {
    NSWindowTab *tab = objc_getAssociatedObject(self, &windowTabKey);
    if (tab == nil) {
        tab = [[[NSWindowTab alloc] _initWithWindow: self] autorelease];
        objc_setAssociatedObject(self, &windowTabKey, tab, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return tab;
}

- (void) addTabbedWindow: (NSWindow *) window ordered: (NSWindowOrderingMode) ordered {
    // No window has a tab bar here, so the other one stays a window of its own. GUESS: it is put on the screen behind
    // this one, which keeps being the selected one; without that it would never be seen.
    if (window != nil && window != self && ordered != NSWindowOut && [self isVisible] && ![window isVisible])
        [window orderWindow: NSWindowBelow relativeTo: [self windowNumber]];
}

- (void) mergeAllWindows: (id) sender {
    // There is no tabbed presentation into which to merge other windows.
}

- (NSArray<NSWindow *> *) tabbedWindows {
    // Windows without a tab bar have no tab group. Cocotron does not yet
    // provide native window tabbing.
    return nil;
}

- (BOOL) bottomCornerRounded {
    return NS_EXTRA(NSWindow, self)->_bottomCornerRounded;
}

// QUIRK: whether a window has a tab group. Not documented. Evidence:
// black-box observation on macOS 10.14.4 and 26.7.3 (tier 2): a window has
// one once it has a tabbing identifier set explicitly, or prefers tabs, and
// not when tabbing is disallowed; the group keeps the identifier it was made
// with. macOS 26.7.3 gives a borderless window none; 10.14.4 does, and that
// is followed here.
// Test: appkit-window-tab-group (cases named "quirk").
- (NSWindowTabGroup *) tabGroup {
    NSWindowTabGroup *group = NS_EXTRA(NSWindow, self)->_tabGroup;

    if (group == nil && [self _participatesInTabbing]) {
        group = [[NSWindowTabGroup alloc] _initWithWindow: self];
        NS_EXTRA(NSWindow, self)->_tabGroup = group;
    }
    return group;
}

- (BOOL) _participatesInTabbing {
    NSWindowTabbingMode mode = NS_EXTRA(NSWindow, self)->_tabbingMode;

    if (mode == NSWindowTabbingModeDisallowed)
        return NO;
    return NS_EXTRA(NSWindow, self)->_tabbingIdentifier != nil ||
           mode == NSWindowTabbingModePreferred;
}

- (void) setBottomCornerRounded: (BOOL) rounded {
    NS_EXTRA(NSWindow, self)->_bottomCornerRounded = rounded;
}

- (void) setLevel: (NSInteger) value {
    _level = value;
    NS_EXTRA(NSWindow, self)->_levelIsLowered = NS_EXTRA(NSWindow, self)->_normalLevelWhileInactive && ![NSApp isActive];
    [_platformWindow setLevel: NS_EXTRA(NSWindow, self)->_levelIsLowered ? NSNormalWindowLevel : _level];
}

- (void) _setNormalLevelWhileInactive {
    NS_EXTRA(NSWindow, self)->_normalLevelWhileInactive = YES;
    [self _updateLevelForActivation];
}

// The level of the window stays what it is; the window system is told the normal one for an alert of an application
// that is not active.
- (void) _updateLevelForActivation {
    BOOL lower = NS_EXTRA(NSWindow, self)->_normalLevelWhileInactive && ![NSApp isActive];

    if (lower != NS_EXTRA(NSWindow, self)->_levelIsLowered) {
        NS_EXTRA(NSWindow, self)->_levelIsLowered = lower;
        [_platformWindow setLevel: lower ? NSNormalWindowLevel : _level];
    }
}

- (void) setOpaque: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_isOpaque = value;
    [_platformWindow setOpaque: NS_EXTRA(NSWindow, self)->_isOpaque];
    [_backgroundView setNeedsDisplay: YES];
    // A drawing that the main thread is in the middle of can still have the old value, and takes this back at its end.
    // One request is enough, however many calls there are until it comes to it.
    if (![NSThread isMainThread] && !__atomic_exchange_n(&NS_EXTRA(NSWindow, self)->_redrawPending, 1, __ATOMIC_ACQ_REL))
        [self performSelectorOnMainThread: @selector(_redrawBackground) withObject: nil waitUntilDone: NO];
}

- (void) _redrawBackground {
    __atomic_store_n(&NS_EXTRA(NSWindow, self)->_redrawPending, 0, __ATOMIC_RELEASE);
    [_backgroundView setNeedsDisplay: YES];
}

- (void) setParentWindow: (NSWindow *) value {
    NS_EXTRA(NSWindow, self)->_parentWindow = value;
}

- (void) setPreservesContentDuringLiveResize: (BOOL) value {
    // _preservesContentDuringLiveResize=value;
}

// The represented filename and URL describe the same file; setting one updates
// the other. A non-file URL has no filename.
- (void) setRepresentedFilename: (NSString *) value {
    value = [value copy];
    [NS_EXTRA(NSWindow, self)->_representedFilename release];
    NS_EXTRA(NSWindow, self)->_representedFilename = value;

    [_representedURL release];
    _representedURL = [value length] > 0
            ? [[NSURL fileURLWithPath: value] retain] : nil;
}

- (void) setRepresentedURL: (NSURL *) newURL {
    newURL = [newURL copy];
    [_representedURL release];
    _representedURL = newURL;

    [NS_EXTRA(NSWindow, self)->_representedFilename release];
    NS_EXTRA(NSWindow, self)->_representedFilename = [newURL isFileURL] ? [[newURL path] copy] : nil;
}

- (void) setResizeIncrements: (NSSize) value {
    [self _cancelAspectRatios];
    NS_EXTRA(NSWindow, self)->_resizeIncrements = value;
}

- (void) setShowsResizeIndicator: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_showsResizeIndicator = value;
}

// QUIRK: setting the property has no effect, showsToolbarButton keeps answering NO (with or without a toolbar, before and after the
// window is shown). The property is deprecated and its behaviour is not documented. Evidence: black-box observation on macOS 10.14.4 and
// 26.7.3 (tier 2). Test: tests/appkit-recessed-pulldown-aqua-controls.m (section 5)
- (void) setShowsToolbarButton: (BOOL) value {
}

- (void) setContentResizeIncrements: (NSSize) value {
    [self _cancelAspectRatios];
    NS_EXTRA(NSWindow, self)->_contentResizeIncrements = value;
}

// Any other value than one of the available depths leaves the window without a limit.
- (void) setDepthLimit: (NSWindowDepth) value {
    const NSWindowDepth *depth = NSAvailableWindowDepths();

    while (*depth != 0 && *depth != value)
        depth++;
    NS_EXTRA(NSWindow, self)->_depthLimit = *depth;
}

- (void) setDisplaysWhenScreenProfileChanges: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_displaysWhenScreenProfileChanges = value;
}

- (void) setMovableByWindowBackground: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_isMovableByWindowBackground = value;
}

- (void) setAllowsToolTipsWhenApplicationIsInactive: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_allowsToolTipsWhenApplicationIsInactive = value;
}

- (BOOL) autorecalculatesContentBorderThicknessForEdge: (NSRectEdge) edge {
    NSUnimplementedMethod();
    return NO;
}

- (CGFloat) contentBorderThicknessForEdge: (NSRectEdge) edge {
    NSUnimplementedMethod();
    return 0.;
}

- (NSString *) _autosaveFrameKeyWithName: (NSString *) name {
    return [NSString stringWithFormat: @"NSWindow frame %@ %@", name,
                                       NSStringFromRect([[self screen] frame])];
}

- (BOOL) setFrameUsingName: (NSString *) name {
    return [self setFrameUsingName: name force: NO];
}

- (BOOL) setFrameUsingName: (NSString *) name force: (BOOL) force {
    NSString *key = [self _autosaveFrameKeyWithName: name];
    NSString *value = [[NSUserDefaults standardUserDefaults] objectForKey: key];

    if ([value length] == 0)
        return NO;

    [self setFrameFromString: value];
    return YES;
}

- (void) _setFrameAutosaveNameNoIO: (NSString *) name {
    name = [name copy];
    [_autosaveFrameName release];
    _autosaveFrameName = name;
}

- (BOOL) setFrameAutosaveName: (NSString *) name {
    [self _setFrameAutosaveNameNoIO: name];

    [self setFrameUsingName: _autosaveFrameName];
    [self saveFrameUsingName: _autosaveFrameName];
    return YES;
}

- (void) postAwakeFromNib {
    /*
      We do this after awakeFromNib because a saved frame is also post
      awakeFromNib. If awakeFromNib modifies the windows adornments we need to
      wait until here to actually set it.
    */
    if ([_autosaveFrameName length] > 0) {
        [self setFrameUsingName: _autosaveFrameName];
        [self saveFrameUsingName: _autosaveFrameName];
    }
}

- (void) saveFrameUsingName: (NSString *) name {
    if ([name length] > 0) {
        NSString *key = [self _autosaveFrameKeyWithName: name];
        NSString *value = [self stringWithSavedFrame];

        [[NSUserDefaults standardUserDefaults] setObject: value forKey: key];
    }
}

// The height the menu strip adds to the frame while it is shown inside the window.
// A frame saved as a string leaves it out, as there is no strip on macOS: the
// strip is added again when it appears, so counting it in a saved frame would
// make the window grow each time the frame is restored.
- (CGFloat) _menuStripHeight {
    NSView *menuView = NS_EXTRA(NSWindow, self)->_menuView;
    return (menuView != nil && ![menuView isHidden]) ? [menuView frame].size.height : 0;
}

- (void) setFrameFromString: (NSString *) value {
    NSRect rect = NSRectFromString(value);

    if (!NSIsEmptyRect(rect)) {
        rect.size.height += [self _menuStripHeight];
        [self setFrame: rect display: YES];
    }
}

- (NSString *) stringWithSavedFrame {
    NSRect frame = [self frame];
    frame.size.height -= [self _menuStripHeight];
    return NSStringFromRect(frame);
}

- (NSEventModifierFlags) resizeFlags {
    NSUnimplementedMethod();
    return 0;
}

- (CGFloat) userSpaceScaleFactor {
    return 1.0;
}

// The window does not retain its first responder. The slot is a zeroing weak reference, so a responder that is
// deallocated while it is still recorded here (a view that was released without leaving the window, or that was
// made first responder without ever being in it) cannot be messaged afterwards. An empty slot is the window itself.
// The SDK declares firstResponder weak. Black-box observation on macOS 10.14.4 and 26.7.3 (x86_64): once the first
// responder has been deallocated (a view made first responder without being in the window, or a view that refused
// to resign and was removed), -firstResponder answers the window itself; it also does after -endEditingFor: nil
// while a field editor was the first responder. Test: tests/appkit-window-first-responder-dealloc.m
// -objc_storeWeakOrNil stores nil for a responder that is already deallocating (a responder that makes itself the
// first responder, or ends editing for itself, from its own -dealloc), where objc_storeWeak would abort.
- (NSResponder *) _currentFirstResponder {
    NSResponder *responder = objc_loadWeak((id *) &_firstResponder);
    return responder != nil ? responder : self;
}

- (void) _setCurrentFirstResponder: (NSResponder *) responder {
    objc_storeWeakOrNil((id *) &_firstResponder, responder == self ? nil : responder);
    [NSApp _updateSecureEventInput];
}

+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key {
    if ([key isEqualToString: @"firstResponder"] ||
        [key isEqualToString: @"keyWindow"] ||
        [key isEqualToString: @"mainWindow"]) {
        return NO;
    }
    return [super automaticallyNotifiesObserversForKey: key];
}

- (NSResponder *) firstResponder {
    NSResponder *responder = [self _currentFirstResponder];

    if ([responder isKindOfClass: [NSDrawer class]])
        return [responder nextResponder];
    else
        return responder;
}

- (NSButton *) standardWindowButton: (NSWindowButton) value {
    if (value > NSWindowZoomButton)
        return nil;
    if (NS_EXTRA(NSWindow, self)->_standardWindowButtons[value] == nil) {
        NSButton *button = [[[self class] standardWindowButton: value
                                                 forStyleMask: NS_EXTRA(NSWindow, self)->_styleMask] retain];
        // A window's own buttons act on it (on Mac OS X 10.14.4 and macOS 26.7.3
        // their target is the window).
        [button setTarget: self];
        [button setAction: value == NSWindowCloseButton         ? @selector(_close:)
                          : value == NSWindowMiniaturizeButton ? @selector(miniaturize:)
                                                               : @selector(zoom:)];
        NS_EXTRA(NSWindow, self)->_standardWindowButtons[value] = button;
        // The button gets its place in the frame view, so that it has a superview.
        if ([_backgroundView isKindOfClass: [NSThemeFrame class]])
            [(NSThemeFrame *) _backgroundView _updateStandardWindowButtons];
    }
    return NS_EXTRA(NSWindow, self)->_standardWindowButtons[value];
}

- (NSButtonCell *) defaultButtonCell {
    return _defaultButtonCell;
}

- (NSWindow *) attachedSheet {
    return [NS_EXTRA(NSWindow, self)->_sheetContext sheet];
}

- (NSWindow *) sheetParent {
    // The sheet is recorded on the window it is attached to.
    for (NSWindow *window in [NSApp windows]) {
        if (window != self && [window attachedSheet] == self)
            return window;
    }
    return nil;
}

- (NSWindowController *) windowController {
    return objc_loadWeak((id *) &NS_EXTRA(NSWindow, self)->_windowController);
}

- (NSArray *) drawers {
    return NS_EXTRA(NSWindow, self)->_drawers;
}

- (NSInteger) windowNumber {
    // A deferred window has no window device, and so no number, until it is
    // first ordered in; asking for the number must not create the device.
    // A shown window without a display has no device either, and number 0.
    if (NS_EXTRA(NSWindow, self)->_isDeferred && _platformWindow == nil && !NS_EXTRA(NSWindow, self)->_isVisible)
        return -1;
    return [[self _platformWindow] windowNumber];
}

- (int) gState {
    NSUnimplementedMethod();
    return 0;
}

- (NSScreen *) screen {
    NSRect mostRect = NSZeroRect;
    NSScreen *mostScreen = nil;

    for (NSScreen *screen in [NSScreen screens]) {
        NSRect intersect = NSIntersectionRect([screen frame], _frame);
        if (intersect.size.width * intersect.size.height >
            mostRect.size.width * mostRect.size.height) {
            mostRect = intersect;
            mostScreen = screen;
        }
    }

    return mostScreen;
}

// A display link that calls back only while the window is visible on a screen, at that screen's refresh rate.
- (CADisplayLink *) displayLinkWithTarget: (id) target selector: (SEL) selector {
    _NSDisplayLinkTarget *proxy = [[_NSDisplayLinkTarget alloc] initWithOwner: self target: target selector: selector];
    CADisplayLink *link = [proxy displayLink];

    [proxy release];
    return link;
}

- (NSScreen *) deepestScreen {
    NSUnimplementedMethod();
    return 0;
}

// The color space the window's content is in. Without one set (or after setting
// nil) it is that of the window's screen. The platform window is told so a backend
// can describe the content to the window system.
- (NSColorSpace *) colorSpace {
    NSColorSpace *colorSpace = NS_EXTRA(NSWindow, self)->_colorSpace;
    return colorSpace != nil ? colorSpace : [[self screen] colorSpace];
}

- (void) setColorSpace: (NSColorSpace *) newColorSpace {
    if (newColorSpace == NS_EXTRA(NSWindow, self)->_colorSpace)
        return;
    NSColorSpace *old = NS_EXTRA(NSWindow, self)->_colorSpace;
    NS_EXTRA(NSWindow, self)->_colorSpace = [newColorSpace retain];
    [old release];
    if ([_platformWindow respondsToSelector: @selector(colorSpaceChanged)])
        [_platformWindow colorSpaceChanged];
}

// There is a single space, so every window is on the active one.
- (BOOL) isOnActiveSpace {
    return YES;
}

- (NSWindowAnimationBehavior) animationBehavior {
    return NS_EXTRA(NSWindow, self)->_animationBehavior;
}

- (void) setAnimationBehavior: (NSWindowAnimationBehavior) behavior {
    NS_EXTRA(NSWindow, self)->_animationBehavior = behavior;
}

- (NSWindowSharingType) sharingType {
    return NS_EXTRA(NSWindow, self)->_sharingType;
}

- (void) setSharingType: (NSWindowSharingType) type {
    NSParameterAssert(type <= NSWindowSharingReadWrite);
    NS_EXTRA(NSWindow, self)->_sharingType = type;
    [[_platformWindow cgsWindow] setSharingType: (CGWindowSharingType) type];
}

// There is no window sharing here: a request ends as if the user had turned it down, and no window has a session to hand
// on. Both are what macOS 26.7.3 and 27.3 answer where no conferencing program shares windows (observed).
// Test: tests/appkit-layout-controls-api.m
- (BOOL) hasActiveWindowSharingSession {
    return NO;
}

#if __BLOCKS__
static void finishUnavailableWindowSharing(void (^completionHandler)(NSError *)) {
    if (completionHandler == nil)
        return;
    dispatch_async(dispatch_get_main_queue(), ^{
        completionHandler([NSError errorWithDomain: NSCocoaErrorDomain code: NSUserCancelledError userInfo: nil]);
    });
}

- (void) requestSharingOfWindow: (NSWindow *) window completionHandler: (void (^)(NSError *)) completionHandler {
    finishUnavailableWindowSharing(completionHandler);
}

- (void) requestSharingOfWindowUsingPreview: (NSImage *) preview title: (NSString *) title
                          completionHandler: (void (^)(NSError *)) completionHandler {
    finishUnavailableWindowSharing(completionHandler);
}

- (void) transferWindowSharingToWindow: (NSWindow *) window completionHandler: (void (^)(NSError *)) completionHandler {
    if (completionHandler != nil)
        completionHandler([NSError errorWithDomain: NSCocoaErrorDomain code: NSWindowSharingRequestNoEligibleSession userInfo: nil]);
}
#endif

- (BOOL) isFloatingPanel {
    return NO;
}

- (BOOL) isModalPanel {
    return [NSApp modalWindow] == self;
}

// QUIRK: a window that cannot be minimized is not zoomable either. Not documented. Evidence: black-box observation on macOS
// 10.14.4, 26.7.3 and 27.3 (tier 2), all combinations of the style mask. Test: tests/appkit-layout-controls-api.m
- (BOOL) isZoomable {
    NSUInteger needed = NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
    return ([self styleMask] & needed) == needed && [[self standardWindowButton: NSWindowZoomButton] isEnabled];
}

- (void) setIsZoomed: (BOOL) zoomed {
    if ([self isZoomable] && [self isZoomed] != zoomed)
        [self zoom: nil];
}

// The index counts from one, as the "index" property of a window in AppleScript does.
- (NSInteger) orderedIndex {
    NSUInteger index = [[NSApp orderedWindows] indexOfObjectIdenticalTo: self];
    return index == NSNotFound ? NSNotFound : (NSInteger) index + 1;
}

- (void) setOrderedIndex: (NSInteger) index {
    NSMutableArray *others = [NSMutableArray array];
    for (NSWindow *window in [NSApp orderedWindows])
        if (window != self && [window isVisible])
            [others addObject: window];
    NSInteger count = [others count], windowsInFront = MIN(MAX(index - 1, 0), count);
    if (count == 0)
        [self orderFront: nil];
    else if (windowsInFront == 0)
        [self orderWindow: NSWindowAbove relativeTo: [[others objectAtIndex: 0] windowNumber]];
    else
        [self orderWindow: NSWindowBelow relativeTo: [[others objectAtIndex: windowsInFront - 1] windowNumber]];
}

- (NSDraggingSession *) beginDraggingSessionWithItems: (NSArray *) items event: (NSEvent *) event
                                               source: (id<NSDraggingSource>) source {
    return [_backgroundView beginDraggingSessionWithItems: items event: event source: source];
}

- (BOOL) isDocumentEdited {
    return NS_EXTRA(NSWindow, self)->_isDocumentEdited;
}

- (BOOL) isZoomed {
    NSRect zoomedFrame = [self zoomedFrame];
    return NSEqualRects(_frame, zoomedFrame);
}

- (BOOL) isVisible {
    return NS_EXTRA(NSWindow, self)->_isVisible;
}

// Visible while the window is ordered in, not miniaturized, and the window system does not
// report it as unseen (suspended or covered, see -[CGWindow isOccluded]).
- (NSWindowOcclusionState) occlusionState {
    if (![self isVisible] || [self isMiniaturized] || [_platformWindow isOccluded])
        return 0;
    return NSWindowOcclusionStateVisible;
}

// QUIRK: -isKeyWindow and -isMainWindow do not ask -[NSApplication keyWindow] and -mainWindow, so a subclass of
// NSApplication that overrides those to name another window does not change the answer. Not documented. Evidence:
// black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-window-key-status-overridden-application.m
- (BOOL) isKeyWindow {
    return ([NSApp _windowWithKeyStatus] == self) ? YES : NO;
}

// SPI: whether the window is drawn as the key window. WebKit's WebView asks it to decide whether its page is
// active. Windows respond to it, and a window that is not key reports NO (black-box observation, macOS 26.7.3;
// tests/appkit-responder-event-notifications.m). Darling draws no separate key appearance, so it follows
// -isKeyWindow.
- (BOOL) _hasKeyAppearance {
    return [self isKeyWindow];
}

// SPI WebKit sends to the window of a WebView. Black-box observation on macOS 26.7.3
// (tests/appkit-responder-event-notifications.m): windows respond to all of them.

// Inside a responder's -resignFirstResponder called by -makeFirstResponder:, the responder the window switches to
// (nil when it was passed nil); inside -becomeFirstResponder, the responder it switches from (the window itself
// when it was the first responder). macOS raises when either is asked at any other time; here they return nil.
- (NSResponder *) _newFirstResponderAfterResigning {
    return NS_EXTRA(NSWindow, self)->_responderAfterResigning;
}

- (NSResponder *) _oldFirstResponderBeforeBecoming {
    return NS_EXTRA(NSWindow, self)->_responderBeforeBecoming;
}

// A flag the caller keeps on the window; YES for a new window.
- (BOOL) _needsToResetDragMargins {
    return !NS_EXTRA(NSWindow, self)->_dragMarginsReset;
}

- (void) _setNeedsToResetDragMargins: (BOOL) flag {
    NS_EXTRA(NSWindow, self)->_dragMarginsReset = !flag;
}

// NO: a window made by AppKit does not wrap a Carbon window.
- (BOOL) _wrapsCarbonWindow {
    return NO;
}

// Zero for a window that is not a child window with a priority of its own.
- (NSInteger) _childWindowOrderingPriority {
    return 0;
}

// Requests about when and how the window redraws, and how its controls are drawn. They return without raising;
// Darling draws a window when its views ask for it and has no separate inactive appearance, so they have no
// effect.
- (void) _disableDelayedWindowDisplay {
}

- (void) _enableDelayedWindowDisplay {
}

- (void) _enableScreenUpdatesIfNeeded {
}

- (void) _setForceActiveControls: (BOOL) flag {
}

// SPI WKWebView sends to its window when it is resized: AppKit may keep showing a snapshot of the window until the
// returned block (void (^)(void), declared as id for compilers without blocks) is called. Darling takes no
// snapshots, so there is no block. macOS 26.7.3 returns nil too for a window that is not in a live resize, shown or
// not (tests/appkit-window-resize-snapshot-hold.m).
- (id) _holdResizeSnapshotWithReason: (NSString *) reason {
    return nil;
}

// SPI WKWebView reads after the editor state changes, to update the window's inspector bar (the text formatting bar
// some editors show) when it is visible. A new window has none: macOS 26.7.3 answers nil for it too.
- (id) inspectorBar {
    return NS_EXTRA(NSWindow, self)->_inspectorBar;
}

// Not in the public headers or documentation: Mail sends it to the window of a new message, with its own subclass of
// NSInspectorBar. The meaning is inferred from the name. The bar is only kept and answered; Darling draws none.
- (void) setInspectorBar: (id) bar {
    [bar retain];
    [NS_EXTRA(NSWindow, self)->_inspectorBar release];
    NS_EXTRA(NSWindow, self)->_inspectorBar = bar;
}

// Not in the public headers or documentation: Mail asks the window of a new message. Inferred from the name; Darling
// has no space that belongs to a full screen window, so there is none to join.
- (BOOL) _canJoinActiveFullScreenSpace {
    return NO;
}

- (BOOL) isMainWindow {
    return ([NSApp _windowWithMainStatus] == self) ? YES : NO;
}

- (BOOL) isMiniaturized {
    return [_platformWindow isMiniaturized];
}

- (BOOL) isMovable {
    return NS_EXTRA(NSWindow, self)->_isMovable;
}

- (BOOL) inLiveResize {
    return NS_EXTRA(NSWindow, self)->_isInLiveResize;
}

// QUIRK: a window whose style mask has Resizable but not Titled has a title
// bar (+frameRectForContentRect:styleMask: adds it, and the window can become
// key) only in a program built against an SDK older than 10.7; from SDK 10.7
// on it has none and cannot become key. Not documented. Evidence: black-box
// observation (tier 2) on Mac OS X 10.14.4 and macOS 26.7.3, the same probe
// recording SDK 10.6 (22 and 28 point title bar) and SDK 10.7 to 14.0 (none),
// for Resizable and Miniaturizable|Resizable.
// Test: appkit-window-hidden-title-chrome.m ("resizable", "mini-resizable"),
// built for SDK 10.6 and for a newer SDK.
- (BOOL) _hasTitlebarForStyleMask: (NSUInteger) styleMask {
    if (styleMask & NSWindowStyleMaskTitled)
        return YES;
    return (styleMask & NSWindowStyleMaskResizable) && !NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_10_7);
}

- (BOOL) canBecomeKeyWindow {
    // Sheets always accept key focus even though they have no title bar.
    if ([self isSheet])
        return YES;
    // The NSWindow implementation returns YES if the window has a title bar
    // (see the QUIRK above), or NO otherwise.
    return [self _hasTitlebarForStyleMask: NS_EXTRA(NSWindow, self)->_styleMask];
}

- (BOOL) canBecomeMainWindow {
    if ([self isSheet])
        return NO;
    // The NSWindow implementation returns YES if the window is visible and has
    // a title bar. Otherwise it returns NO
    return [self isVisible] && [self _hasTitlebarForStyleMask: NS_EXTRA(NSWindow, self)->_styleMask];
}

// What the window is to the window system, for the backends to map onto their hints (see
// DarlingWindowPresentation.h for the rule and its basis). Asked when the window is about to be
// shown, as the answers depend on the window's state then (a child window is attached by then, the
// window is visible, so -canBecomeMainWindow answers for a window that is on screen).
- (int) _windowPresentation {
    DarlingWindowTraits traits = [self _windowTraits];
    return DarlingWindowPresentationFor(&traits);
}

// Whether the window is above the windows of other applications (see DarlingWindowPresentation.h for the rule).
- (BOOL) _floatsAboveApplications {
    DarlingWindowTraits traits = [self _windowTraits];
    return DarlingWindowFloatsAboveApplications(&traits);
}

- (DarlingWindowTraits) _windowTraits {
    return (DarlingWindowTraits) {
        .leavesWindowCycle = ([self collectionBehavior] & (NSWindowCollectionBehaviorTransient |
                                                          NSWindowCollectionBehaviorStationary |
                                                          NSWindowCollectionBehaviorIgnoresCycle)) != 0,
        .hasTitlebar = [self _hasTitlebarForStyleMask: NS_EXTRA(NSWindow, self)->_styleMask],
        .canBecomeMain = [self canBecomeMainWindow],
        .canBecomeKey = [self canBecomeKeyWindow],
        .hasParent = [self parentWindow] != nil,
        .isPanel = [self isKindOfClass: [NSPanel class]],
        .isMenu = [self isKindOfClass: [NSMenuWindow class]] || [self isKindOfClass: [NSPopUpWindow class]],
        .isTooltip = [self isKindOfClass: [NSToolTipWindow class]],
        .isPopover = [self _isPopoverWindow],
        .isModal = [self isSheet] || [NSApp modalWindow] == self,
        .ignoresMouse = [self ignoresMouseEvents],
        .isNonactivatingPanel = (NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskNonactivatingPanel) != 0 &&
                                [self isKindOfClass: [NSPanel class]],
        .hidesOnDeactivate = [self hidesOnDeactivate],
        .parentFloats = [[self parentWindow] _floatsAboveApplications],
        .level = [self level],
    };
}

- (BOOL) canBecomeVisibleWithoutLogin {
    return NS_EXTRA(NSWindow, self)->_canBecomeVisibleWithoutLogin;
}

- (NSWindowCollectionBehavior) collectionBehavior {
    return NS_EXTRA(NSWindow, self)->_collectionBehavior;
}

- (void) setCollectionBehavior: (NSWindowCollectionBehavior) behavior {
    // Terminal sets this on every window it creates, and the previous
    // unimplemented marker made the setter raise, so ordinary window setup
    // aborted. The value is plain window state and is kept.
    NS_EXTRA(NSWindow, self)->_collectionBehavior = behavior;
    // The collection behavior decides whether the window is an application window (see
    // -_windowPresentation), which a window that is already on screen has to tell the window system.
    [self _updatePlatformPresentation];
    // It also decides which window carries the in-window menu (-_isAuxiliaryWindow).
    [NSWindow _updateMainWindowMenuStrips];
}

- (void) _updatePlatformPresentation {
    id<NSWindowPlatformWindowQueries> platform = [self _platformWindow];
    if ([platform respondsToSelector: @selector(presentationChanged)])
        [platform presentationChanged];
}

- (NSWindowTabbingMode) tabbingMode {
    return NS_EXTRA(NSWindow, self)->_tabbingMode;
}

- (void) setTabbingMode: (NSWindowTabbingMode)tabbingMode {
    NS_EXTRA(NSWindow, self)->_tabbingMode = tabbingMode;
}

// Until one is set, windows of the same class share an identifier.
- (NSWindowTabbingIdentifier) tabbingIdentifier {
    if (NS_EXTRA(NSWindow, self)->_tabbingIdentifier == nil)
        return NSStringFromClass([self class]);
    return NS_EXTRA(NSWindow, self)->_tabbingIdentifier;
}

- (void) setTabbingIdentifier: (NSWindowTabbingIdentifier) value {
    value = [value copy];
    [NS_EXTRA(NSWindow, self)->_tabbingIdentifier release];
    NS_EXTRA(NSWindow, self)->_tabbingIdentifier = value;
}

- (NSString *) subtitle {
    return NS_EXTRA(NSWindow, self)->_subtitle != nil ? NS_EXTRA(NSWindow, self)->_subtitle : @"";
}

- (void) setSubtitle: (NSString *) value {
    value = [value copy];
    [NS_EXTRA(NSWindow, self)->_subtitle release];
    NS_EXTRA(NSWindow, self)->_subtitle = value;
}

- (NSWindowTitleVisibility) titleVisibility {
    return NS_EXTRA(NSWindow, self)->_titleVisibility;
}

- (void) setTitleVisibility: (NSWindowTitleVisibility) value {
    NS_EXTRA(NSWindow, self)->_titleVisibility = value;
    [self _titlebarVisibilityChanged];
    // The automatic toolbar style depends on it.
    [self _toolbarStyleMayHaveChanged];
}

// A titled window shows nothing of a title bar of its own when the title bar
// is transparent and either the content view extends under it or there is
// nothing in it to show: the title is hidden and so are the close, miniaturize
// and zoom buttons. The application then draws whatever header the window
// has, so the window system must not add a title bar around it either. A
// window with a hidden title that keeps a button, and no full-size content
// view, keeps its frame: the button would otherwise have nowhere to go.
- (BOOL) _hasInvisibleTitlebarForStyleMask: (NSUInteger) styleMask {
    if (!(styleMask & NSWindowStyleMaskTitled) ||
        !NS_EXTRA(NSWindow, self)->_titlebarAppearsTransparent)
        return NO;
    if (styleMask & NSWindowStyleMaskFullSizeContentView)
        return YES;
    if (NS_EXTRA(NSWindow, self)->_titleVisibility != NSWindowTitleHidden)
        return NO;
    for (NSWindowButton b = NSWindowCloseButton; b <= NSWindowZoomButton; b++) {
        NSButton *button = NS_EXTRA(NSWindow, self)->_standardWindowButtons[b];
        // A button that was never asked for is created visible.
        if (button == nil)
            button = [self standardWindowButton: b];
        if (button != nil && ![button isHidden])
            return NO;
    }
    return YES;
}

// Whether the platform draws a title bar depends on the transparency of the
// title bar, the title's visibility and the standard buttons.
- (void) _titlebarVisibilityChanged {
    [self _updatePlatformTitlebarKindForStyleMask: NS_EXTRA(NSWindow, self)->_styleMask];
    [self _updateTitlebarContents];
}

// The standard buttons, and what makes room for them, where the frame view shows them and where it does not.
- (void) _updateTitlebarContents {
    if ([_backgroundView isKindOfClass: [NSThemeFrame class]])
        [(NSThemeFrame *) _backgroundView _updateStandardWindowButtons];
    if (_toolbar != nil && [self _hasFullSizeContentView]) {
        // It leaves room for the buttons that are shown over the content.
        [[_toolbar _view] layoutViews];
        [(NSView *) [_toolbar _view] setNeedsDisplay: YES];
    }
    [self _contentLayoutRectMayHaveChanged];
}

- (BOOL) titlebarAppearsTransparent {
    return NS_EXTRA(NSWindow, self)->_titlebarAppearsTransparent;
}

- (void) setTitlebarAppearsTransparent: (BOOL) value {
    NS_EXTRA(NSWindow, self)->_titlebarAppearsTransparent = value;
    [self _titlebarVisibilityChanged];
}

- (NSTitlebarSeparatorStyle) titlebarSeparatorStyle {
    return NS_EXTRA(NSWindow, self)->_titlebarSeparatorStyle;
}

- (void) setTitlebarSeparatorStyle: (NSTitlebarSeparatorStyle) value {
    NS_EXTRA(NSWindow, self)->_titlebarSeparatorStyle = value;
    [(NSView *) [_toolbar _view] setNeedsDisplay: YES];
}

- (NSWindowToolbarStyle) toolbarStyle {
    return NS_EXTRA(NSWindow, self)->_toolbarStyle;
}

- (void) setToolbarStyle: (NSWindowToolbarStyle) value {
    if (NS_EXTRA(NSWindow, self)->_toolbarStyle == value)
        return;
    NS_EXTRA(NSWindow, self)->_toolbarStyle = value;
    [self _toolbarStyleMayHaveChanged];
}

// The style decides the height of a toolbar over a full-size content view.
- (void) _toolbarStyleMayHaveChanged {
    if (_toolbar != nil && [self _hasFullSizeContentView])
        [self _toolbarSizeDidChangeFromOldHeight: [_toolbar visibleHeight]];
}

- (NSPoint) convertBaseToScreen: (NSPoint) point {
    NSRect frame = [self frame];

    point.x += frame.origin.x;
    point.y += frame.origin.y;

    return point;
}

- (NSPoint) convertScreenToBase: (NSPoint) point {
    NSRect frame = [self frame];

    point.x -= frame.origin.x;
    point.y -= frame.origin.y;

    return point;
}

- (NSRect) frameRectForContentRect: (NSRect) contentRect {
    // hasMainMenu is an instance method so we can't just use the class method
    //  frameRectForContentRect:styleMask:

    NSRect result = outsetForNativeBorder(contentRect, [self styleMask]);

    if ([self hasMainMenu]) {
        result.size.height += [NSMainMenuView menuHeight];
    }

    if ([_toolbar _view] != nil && ![[_toolbar _view] isHidden] && ![self _hasFullSizeContentView]) {
        result.size.height += [[_toolbar _view] frame].size.height;
    }

    return result;
}

- (NSRect) contentRectForFrameRect: (NSRect) frameRect {
    return contentRectInFrame(self, frameRect);
}

// The window style as the scripting properties of a window report it (macOS 26.7.3, black-box observation)
- (BOOL) isResizable {
    return ([self styleMask] & NSWindowStyleMaskResizable) != 0;
}

- (BOOL) isMiniaturizable {
    return ([self styleMask] & NSWindowStyleMaskMiniaturizable) != 0;
}

- (BOOL) hasCloseBox {
    return ([self styleMask] & NSWindowStyleMaskClosable) != 0;
}

- (BOOL) hasTitleBar {
    return ([self styleMask] & NSWindowStyleMaskTitled) != 0;
}

// Borderless windows are left where they are; titled ones are kept inside
// the visible frame of the screen. A window taller than the visible frame
// keeps its top edge (and with it the title bar) on the screen.
// QUIRK: for a window that is on screen only the top edge is constrained: a frame whose top is above the visible
// frame of the screen is moved down to it, and a resizable window taller than the visible frame is fitted into it;
// a frame left of, right of or below the visible frame is returned unchanged. A window that is ordered in has all
// four edges moved into the visible frame. Documented for the top edge only. Evidence: black-box observation on
// macOS 26.7.3 x86_64 (tier 2) of the frames an NSWindow subclass's -constrainFrameRect:toScreen: override gets
// from super, for a titled window that is shown and then moved, and for one ordered in.
// Test: tests/appkit-window-constrain-shown.m (shown window QUIRK).
- (NSRect) constrainFrameRect: (NSRect) rect toScreen: (NSScreen *) screen {
    if (!(NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskTitled)) {
        return rect;
    }
    if ([self isVisible]) {
        return constrainTopEdgeToScreen(rect, screen, (NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskResizable) != 0);
    }
    return constrainRectToScreen(rect, screen);
}

// The top edge part of -constrainFrameRect:toScreen: for a window that is on screen.
static NSRect constrainTopEdgeToScreen(NSRect rect, NSScreen *screen, BOOL resizable) {
    if (!screen) {
        return rect;
    }
    NSRect visRect = [screen visibleFrame];

    if (NSMaxY(rect) > NSMaxY(visRect)) {
        rect.origin.y = NSMaxY(visRect) - rect.size.height;
    }
    // Shortened from the bottom: the top edge stays where it is.
    if (resizable && rect.size.height > visRect.size.height) {
        rect.origin.y += rect.size.height - visRect.size.height;
        rect.size.height = visRect.size.height;
    }
    return rect;
}

// The screen whose -constrainFrameRect:toScreen: a frame set on a shown window gets: the one the frame covers most,
// else the window's screen.
- (NSScreen *) _screenForFrame: (NSRect) frame {
    NSScreen *best = nil;
    CGFloat bestArea = 0;
    for (NSScreen *screen in [NSScreen screens]) {
        NSRect common = NSIntersectionRect(frame, [screen frame]);
        CGFloat area = common.size.width * common.size.height;
        if (area > bestArea) {
            best = screen;
            bestArea = area;
        }
    }
    if (best == nil)
        best = [self screen];
    return best != nil ? best : [NSScreen mainScreen];
}

// Run when a window that was not on screen is ordered in: the frame may have
// been set to an off-screen position since the window was created, and the
// subclass-overridable -constrainFrameRect:toScreen: decides what to do.
// Windows that are already visible are not moved again.
- (void) _constrainFrameBeforeOrderingIn {
    NSScreen *screen = [self screen];
    if (screen == nil) {
        screen = [NSScreen mainScreen];
    }
    NSRect constrained = [self constrainFrameRect: _frame toScreen: screen];
    if (!NSEqualRects(constrained, _frame)) {
        [self setFrame: constrained display: NO];
    }
}

// -constrainFrameRect:toScreen:, without sending it to a subclass.
static NSRect constrainRectToScreen(NSRect rect, NSScreen *screen) {
    if (!screen) {
        return rect;
    }
    NSRect visRect = [screen visibleFrame];

    if (NSMaxX(rect) > NSMaxX(visRect)) {
        rect.origin.x = NSMaxX(visRect) - rect.size.width;
    }
    if (NSMinX(rect) < NSMinX(visRect)) {
        rect.origin.x = NSMinX(visRect);
    }
    if (NSMinY(rect) < NSMinY(visRect)) {
        rect.origin.y = NSMinY(visRect);
    }
    // Last, so that the top edge wins for a window taller than the screen.
    if (NSMaxY(rect) > NSMaxY(visRect)) {
        rect.origin.y = NSMaxY(visRect) - rect.size.height;
    }
    return rect;
}

- (NSWindow *) parentWindow {
    return NS_EXTRA(NSWindow, self)->_parentWindow;
}

- (NSArray *) childWindows {
    return NS_EXTRA(NSWindow, self)->_childWindows;
}

// A child window is attached once (adding it again only orders it), is
// ordered next to this window if this window is on screen, and does not
// become key (black-box observation on Mac OS X 10.14.4 and macOS 26.7.3).
// A child added to a hidden parent stays hidden when the parent is shown on
// 10.14.4 (it appears on 26.7.3); we follow 10.14.4. Added to another parent,
// it leaves the previous one as on 26.7.3 (10.14.4 keeps listing it there
// too, although its parentWindow is the new one).
- (void) addChildWindow: (NSWindow *) child
                ordered: (NSWindowOrderingMode) ordered
{
    if (child == nil || child == self)
        return;
    NSWindow *previous = [child parentWindow];
    if (previous != nil && previous != self)
        [previous _detachChildWindow: child];

    if (NS_EXTRA(NSWindow, self)->_childWindows == nil) {
        NS_EXTRA(NSWindow, self)->_childWindows = [NSMutableArray new];
    }

    if ([NS_EXTRA(NSWindow, self)->_childWindows indexOfObjectIdenticalTo: child] == NSNotFound)
        [NS_EXTRA(NSWindow, self)->_childWindows addObject: child];
    [child setParentWindow: self];
    if ([self isVisible])
        [child orderWindow: ordered == NSWindowBelow ? NSWindowBelow : NSWindowAbove
                relativeTo: [self windowNumber]];
}

- (void) _detachChildWindow: (NSWindow *) child {
    if ([child parentWindow] == self)
        [child setParentWindow: nil];
    [NS_EXTRA(NSWindow, self)->_childWindows removeObjectIdenticalTo: child];
}

// Attached child windows keep their place relative to this window: they move
// by as much as this window's origin moved, also when it was resized (as on
// Mac OS X 10.14.4 and macOS 26.7.3).
- (void) _moveChildWindowsBy: (NSSize) delta {
    if (delta.width == 0 && delta.height == 0)
        return;
    for (NSWindow *child in [[NS_EXTRA(NSWindow, self)->_childWindows copy] autorelease]) {
        NSPoint origin = [child frame].origin;
        [child setFrameOrigin: NSMakePoint(origin.x + delta.width, origin.y + delta.height)];
    }
}

- (void) removeChildWindow: (NSWindow *) child {
    [child orderOut: nil];
    [child setParentWindow: nil];
    [NS_EXTRA(NSWindow, self)->_childWindows removeObjectIdenticalTo: child];
}

- (void) _parentWindowDidClose: (NSWindow *) parent {
    [self orderOut: nil];
}

- (void) _parentWindowDidActivate: (NSWindow *) parent {
    [self orderWindow: NSWindowAbove relativeTo: [NS_EXTRA(NSWindow, self)->_parentWindow windowNumber]];
}

- (void) _parentWindowDidDeactivate: (NSWindow *) parent {
    [self orderWindow: NSWindowAbove relativeTo: [NS_EXTRA(NSWindow, self)->_parentWindow windowNumber]];
}

- (void) _parentWindowDidMiniaturize: (NSWindow *) parent {
    [self orderOut: nil];
}


- (void) _parentWindowDidExitMove: (NSWindow *) parent {
    [self orderWindow: NSWindowAbove relativeTo: [NS_EXTRA(NSWindow, self)->_parentWindow windowNumber]];
}

- (BOOL) acceptsFirstResponder {
    return YES;
}

- (void) _announceFocus {
    if (NS_EXTRA(NSWindow, self)->_focusAnnouncementsHeld == 0)
        _NSAccessibilityFirstResponderChanged(self);
}

// The first responder is the view or inside of it, and the view has left the
// window: the window takes over, and no one is asked.
- (void) _forgetFirstResponderInView: (NSView *) view {
    NSResponder *first = [self _currentFirstResponder];

    if (![first isKindOfClass: [NSView class]] || ![(NSView *) first isDescendantOf: view])
        return;

    [self willChangeValueForKey: @"firstResponder"];
    [self _setCurrentFirstResponder: self];
    [self didChangeValueForKey: @"firstResponder"];
    // Nobody may get hold of a window that is being deallocated
    if (!NS_EXTRA(NSWindow, self)->_isTearingDown) {
        [self _announceFocus];
        [self textInputFirstResponderChanged];
    }
}

- (BOOL) makeFirstResponder: (NSResponder *) responder {
    NSResponder *previous = [self _currentFirstResponder];
    NSResponder *target = responder != nil ? responder : self;

    if (previous == target) {
        return YES;
    }
    // A control that is being edited ends that and begins again (macOS 10.14.4 and 26.7.3; test: appkit-field-editor-owner.m)

    // a field editor forgets its control once it resigns, so find the control first
    NSView *previousView = [NSView _focusRingViewForResponder: previous];

    NSResponder *outerAfterResigning = NS_EXTRA(NSWindow, self)->_responderAfterResigning;
    NS_EXTRA(NSWindow, self)->_responderAfterResigning = responder;
    // A field editor leaves the focus to the window before its control hears of the end: accessibility clients only hear of the
    // responder that has it at last.
    NS_EXTRA(NSWindow, self)->_focusAnnouncementsHeld++;
    BOOL resigned = [previous resignFirstResponder];
    NS_EXTRA(NSWindow, self)->_focusAnnouncementsHeld--;
    NS_EXTRA(NSWindow, self)->_responderAfterResigning = outerAfterResigning;
    if (!resigned) {
        if ([self _currentFirstResponder] != previous)
            [self _announceFocus];
        return NO;
    }

    // Bracket -_setCurrentFirstResponder: and -becomeFirstResponder together so
    // nested calls (such as a text field handing off to its field editor) emit
    // a single balanced notification once the final responder is settled.
    BOOL notify = (NS_EXTRA(NSWindow, self)->_firstResponderChangeDepth == 0);
    if (notify) {
        [self willChangeValueForKey: @"firstResponder"];
    }
    NS_EXTRA(NSWindow, self)->_firstResponderChangeDepth++;

    [self _setCurrentFirstResponder: target];
    NSResponder *outerBeforeBecoming = NS_EXTRA(NSWindow, self)->_responderBeforeBecoming;
    NS_EXTRA(NSWindow, self)->_responderBeforeBecoming = previous;
    BOOL became = [target becomeFirstResponder];
    NS_EXTRA(NSWindow, self)->_responderBeforeBecoming = outerBeforeBecoming;
    if (!became) {
        [self _setCurrentFirstResponder: self];
    }

    NS_EXTRA(NSWindow, self)->_firstResponderChangeDepth--;
    if (notify) {
        [self didChangeValueForKey: @"firstResponder"];
        [self _announceFocus];
    }

    [self textInputFirstResponderChanged];
    // the focus rings of both views are drawn by their superviews
    [previousView _focusRingStateChanged];
    if (became) {
        [[NSView _focusRingViewForResponder: [self _currentFirstResponder]] _focusRingStateChanged];
    }
    return became;
}

// An input method of the window system follows the first responder: it only wants to compose
// text for a text input client, next to that client's caret.
- (void) textInputFirstResponderChanged {
    NSDisplay *display = [NSDisplay currentDisplay];

    if ([display respondsToSelector: @selector(textInputCandidateRectChangedInWindow:)])
        [display textInputCandidateRectChangedInWindow: self];
}

// Private (not in the public documentation or headers). An application window class sends it to itself right after it has shown an editor,
// to hand over the key presses that were held back while the editor was being made; without the method the message raised unrecognized
// selector in the middle of the application's action. cocotron holds no key events back, so there is nothing to hand over. GUESS (not
// confirmed on a Mac): it only delivers events that were buffered, and returns when there are none.
- (void) flushBufferedKeyEvents {
}

- (void) makeKeyWindow {
    if ([windowPresenter presentsWindow: self]) {
        [windowPresenter makeWindowKey: self];
        return;
    }
    BOOL nonactivating = [self _isNonactivatingPanel];

    // An application that is not active does not take the input focus by making a window key, except for a
    // panel that has the keyboard while another application stays active.
    if (nonactivating || [NSApp _mayTakeInputFocus])
        [[self _platformWindow] makeKey];
    [self _establishFirstResponderOnce];
    // Such a panel is key when this returns; the window system reports the focus later.
    if (nonactivating && [self isVisible] && ![self isKeyWindow] && [self canBecomeKeyWindow])
        [self _takeKeyStatus];
}

// The first time the window is made key, the view it starts with gets the focus.
- (void) _establishFirstResponderOnce {
    if (NS_EXTRA(NSWindow, self)->_hasBeenOnScreen) {
        return;
    }
    NS_EXTRA(NSWindow, self)->_hasBeenOnScreen = YES;

    [self _establishFirstResponder];
}

// The focus is chosen already: becoming key for the first time does not choose it again.
- (void) _keepFirstResponderWhenMadeKey {
    NS_EXTRA(NSWindow, self)->_hasBeenOnScreen = YES;
}

- (NSView *) _firstKeyViewInReadingOrder {
    for (_NSKeyViewPosition *position in [_NSKeyViewPosition sortedKeyViewPositionsWithView: _contentView])
        if ([[position view] canBecomeKeyView])
            return [position view];
    return nil;
}

// Gives the focus to the view the window starts with.
- (void) _establishFirstResponder {
    // Ref. http://www.cocoadev.com/index.pl?KeyViewLoopGuidelines
    // If there is an initial first responder there is a manual key view loop
    // and we don't calculate one
    if ([self initialFirstResponder] != nil) {
        [self makeFirstResponder: [self initialFirstResponder]];
    } else {
        // Otherwise calculate one and set the first responder. A window that
        // does not recalculate its loop automatically still gets one when it
        // has none (documented for -recalculateKeyViewLoop).
        if ([self autorecalculatesKeyViewLoop] ||
            ![self _hasEstablishedKeyViewLoop]) {
            [self recalculateKeyViewLoop];
        }
        if ([self firstResponder] == self) {
            [self makeFirstResponder: [_contentView nextValidKeyView]];
        }
    }
}

- (void) makeMainWindow {
    if ([windowPresenter presentsWindow: self])
        return;
    [self becomeMainWindow];
}

- (void) becomeKeyWindow {
    if ([windowPresenter presentsWindow: self]) {
        [windowPresenter makeWindowKey: self];
        return;
    }
    // The platform should always be told to become key when we want to become
    // key.
    [self makeKeyWindow];

    // If we don't return early we may resign ourselves.
    if ([self isKeyWindow]) {
        return;
    }
    [self _takeKeyStatus];
}

- (void) _takeKeyStatus {
    // Become key window before the previous key window resigns so that the new
    // key window is valid before NSWindowDidResignKeyNotification is sent.
    NSWindow *keyWindow = [NSApp keyWindow];
    [NSApp _setKeyWindow: self];
    [keyWindow resignKeyWindow];

    NSResponder *responder = [self _currentFirstResponder];

    if (responder != self && [responder respondsToSelector: _cmd])
        [responder performSelector: _cmd];

    [self postNotificationName: NSWindowDidBecomeKeyNotification];
    // controls draw differently in a window that is not key (see NSGraphicsStyle), so redraw them
    [[self contentView] setNeedsDisplay: YES];
}

- (void) resignKeyWindow {
    NSResponder *responder = [self _currentFirstResponder];

    if (responder != self && [responder respondsToSelector: _cmd])
        [responder performSelector: _cmd];

    [self postNotificationName: NSWindowDidResignKeyNotification];
    [[self contentView] setNeedsDisplay: YES];
}

- (void) becomeMainWindow {
    if ([windowPresenter presentsWindow: self])
        return;
    if ([self isMainWindow]) {
        // made main again, which may take the strip back from a window of another framework of the process
        [self _menuStripWindowMadeMain];
        return;
    }

    NSWindow *mainWindow = [NSApp mainWindow];
    [[self _platformWindow] makeMain];
    [NSApp _setMainWindow: self];
    [mainWindow resignMainWindow];
    [self _menuStripWindowMadeMain];

    [self postNotificationName: NSWindowDidBecomeMainNotification];
}

- (void) resignMainWindow {
    [self postNotificationName: NSWindowDidResignMainNotification];
}

- (NSTimeInterval) animationResizeTime: (NSRect) frame {
    return 0.20;
}

// With a view as the first responder, the next (previous) valid key view of that view takes the focus, and
// nothing changes when there is none; a text field's field editor is a view outside the loop, so while it is
// edited the call changes nothing (the editor's own handling of Tab moves on). With the window itself as the
// first responder the initial first responder is chosen when it accepts first responder status, and
// otherwise its next (previous) valid key view; without an initial first responder the first (last) valid
// key view of the loop is. Black-box observation on macOS 26.7.3 and 10.14.4 (tier 2, mac-probes p794b,
// p794d): selectNextKeyView: and selectPreviousKeyView: leave a field editor, and a custom view without
// next key view, as the first responder (also with an initial first responder set); with the window as
// first responder, Next gives the first valid key view of a loop that skips a button, Previous the last one,
// and a set initial first responder wins in both directions.
// Test: appkit-window-select-key-view-initial.m
- (void) selectNextKeyView: sender {
    NSResponder *responder = [self _currentFirstResponder];

    if ([responder isKindOfClass: [NSView class]]) {
        NSView *view = (NSView *) responder;

        if ([view nextValidKeyView] != nil)
            [self selectKeyViewFollowingView: view];
        return;
    }

    NSView *initial = [self initialFirstResponder];
    NSView *candidate = initial == nil ? [_contentView nextValidKeyView]
                                       : ([initial acceptsFirstResponder] ? initial : [initial nextValidKeyView]);

    if (candidate != nil)
        [self _makeFirstResponder: candidate selecting: NSSelectingNext];
}

- (void) selectPreviousKeyView: sender {
    NSResponder *responder = [self _currentFirstResponder];

    if ([responder isKindOfClass: [NSView class]]) {
        NSView *view = (NSView *) responder;

        if ([view previousValidKeyView] != nil)
            [self selectKeyViewPrecedingView: view];
        return;
    }

    NSView *initial = [self initialFirstResponder];
    NSView *candidate = initial == nil ? [_contentView previousValidKeyView]
                                       : ([initial acceptsFirstResponder] ? initial : [initial previousValidKeyView]);

    if (candidate != nil)
        [self _makeFirstResponder: candidate selecting: NSSelectingPrevious];
}

// While the new key view is made first responder, -keyViewSelectionDirection
// tells it which way the selection is moving (a view that tracks an inner
// selection can start from its first or last item).
// QUIRK: the direction is NSDirectSelection again once the method returns.
// Not documented. Evidence: black-box observation (tier 2) on macOS 26.7.3
// and 10.14.4.
// Test: tests/appkit-window-key-view-selection-direction.m
- (void) _makeFirstResponder: (NSResponder *) responder
                 selecting: (NSSelectionDirection) direction {
    NSSelectionDirection saved = NS_EXTRA(NSWindow, self)->_keyViewSelectionDirection;

    NS_EXTRA(NSWindow, self)->_keyViewSelectionDirection = direction;
    [self makeFirstResponder: responder];
    NS_EXTRA(NSWindow, self)->_keyViewSelectionDirection = saved;
}

- (void) selectKeyViewFollowingView: (NSView *) view {
    [self _makeFirstResponder: [view nextValidKeyView] selecting: NSSelectingNext];
}

- (void) selectKeyViewPrecedingView: (NSView *) view {
    [self _makeFirstResponder: [view previousValidKeyView] selecting: NSSelectingPrevious];
}

// YES when some view of the window can hand the key focus on to another one,
// that is when somebody has set up a key view loop. A manual chain whose next
// views are all hidden or refuse first responder status counts as no loop. The
// check runs once, when the window first becomes key, so views added later
// get no links from it.
- (BOOL) _hasEstablishedKeyViewLoop {
    NSMutableArray *pending = [NSMutableArray array];

    if (_contentView != nil)
        [pending addObject: _contentView];
    while ([pending count] > 0) {
        NSView *view = [pending lastObject];

        [pending removeLastObject];
        if ([view canBecomeKeyView] && [view nextValidKeyView] != nil)
            return YES;
        [pending addObjectsFromArray: [view subviews]];
    }
    return NO;
}

- (void) recalculateKeyViewLoopIfNeeded {
    // _needsKeyViewLoop = NO;
    NSArray<_NSKeyViewPosition *> *sorted =
            [_NSKeyViewPosition sortedKeyViewPositionsWithView: _contentView];
    NSUInteger count = [sorted count];

    for (NSUInteger i = 0; i < count; i++) {
        _NSKeyViewPosition *position = [sorted objectAtIndex: i];
        if (i + 1 < count) {
            [[position view] setNextKeyView: [[sorted objectAtIndex: i + 1] view]];
        } else {
            [[position view] setNextKeyView: [[sorted objectAtIndex: 0] view]];
        }
    }
}

- (void) recalculateKeyViewLoop {
    // A scheduled recalculation is this one: it is done once.
    if (NS_EXTRA(NSWindow, self)->_keyViewLoopPending)
        [self _flushKeyViewLoop];
    else
        [self recalculateKeyViewLoopIfNeeded];
}

// A view that joins the window asks for a new loop; every view of a subtree that joins asks, and a table adds the cell views of
// every scroll step this way, so the loop is built once, when the run loop is next idle or a view of the loop is asked for its
// neighbour (-[NSView nextKeyView]).
- (void) _scheduleKeyViewLoopRecalculation {
    if (NS_EXTRA(NSWindow, self)->_keyViewLoopPending)
        return;
    NS_EXTRA(NSWindow, self)->_keyViewLoopPending = YES;
    [self performSelector: @selector(_flushKeyViewLoop) withObject: nil afterDelay: 0 inModes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}

// QUIRK: private, not in any public header or documentation. A SwiftUI hosting view sends it to its window when it joins
// the window's view hierarchy (seen at run time in a guest, with a flag argument that was YES). A window that does not
// answer it makes that program abort. Black-box observation on macOS 26.7.3 (tier 2): a window answers it, and with
// either flag a key view loop that was set by hand stays as it is, on a window that recalculates its loop automatically
// or not, shown or not, also half a second of run loop time later; the call has no visible effect. So the message is
// accepted and nothing is done: rebuilding the loop on YES (the reading the name suggests) is not what macOS does.
// Test: tests/appkit-window-set-key-view-loop-needs-recalc.m
- (void) _setKeyViewLoopNeedsRecalc: (BOOL) needsRecalc {
}

// QUIRK: sent to Xcode's Welcome and other windows while they are shown. The selector names came from runtime
// observation and the meanings are inferred from the names; no vendor code was read. Darling's focus handling is the
// classic key view loop, so the window does not use a separate focus system, and key view redirection is not
// disabled (the default).
- (BOOL) _wantsFocusSystem {
    return NO;
}

- (BOOL) _keyViewRedirectionDisabled {
    return NO;
}

- (void) _flushKeyViewLoop {
    if (!NS_EXTRA(NSWindow, self)->_keyViewLoopPending)
        return;
    NS_EXTRA(NSWindow, self)->_keyViewLoopPending = NO;
    [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(_flushKeyViewLoop) object: nil];
    [self recalculateKeyViewLoopIfNeeded];
}

- (NSSelectionDirection) keyViewSelectionDirection {
    return NS_EXTRA(NSWindow, self)->_keyViewSelectionDirection;
}

- (void) disableKeyEquivalentForDefaultButtonCell {
    NS_EXTRA(NSWindow, self)->_defaultButtonCellKeyEquivalentDisabled = YES;
}

- (void) enableKeyEquivalentForDefaultButtonCell {
    NS_EXTRA(NSWindow, self)->_defaultButtonCellKeyEquivalentDisabled = NO;
}

- (NSText *) fieldEditor: (BOOL) create forObject: (id) object {
    NSTextView *newFieldEditor = nil;
    id<NSWindowDelegate> delegate = [self delegate];
    // A cell that has an editor of its own comes before the delegate (documented).
    if ([object isKindOfClass: [NSControl class]] && [[object cell] respondsToSelector: @selector(fieldEditorForView:)])
        newFieldEditor = [[(NSControl *) object cell] fieldEditorForView: object];
    if (newFieldEditor == nil && [delegate respondsToSelector: @selector(windowWillReturnFieldEditor:
                                                                    toObject:)])
        newFieldEditor = [delegate windowWillReturnFieldEditor: self
                                                       toObject: object];

    if (create && newFieldEditor == nil && _sharedFieldEditor == nil) {
        newFieldEditor = _sharedFieldEditor = [[NSTextView alloc] init];
        // The container of a field editor follows neither the width nor the height of the view (macOS 26.7.3
        // and 10.14.4, black-box, tier 2, mac-probes p783); the view sizes it to itself.
        [[_sharedFieldEditor textContainer] setWidthTracksTextView: NO];
        // Cells draw their titles without padding; keep editing aligned.
        [[_sharedFieldEditor textContainer] setLineFragmentPadding: 0];
    }

    if (newFieldEditor)
        NS_EXTRA(NSWindow, self)->_currentFieldEditor = newFieldEditor;
    else
        NS_EXTRA(NSWindow, self)->_currentFieldEditor = _sharedFieldEditor;

    if (NS_EXTRA(NSWindow, self)->_currentFieldEditor) {
        [NS_EXTRA(NSWindow, self)->_currentFieldEditor setHorizontallyResizable: NO];
        [NS_EXTRA(NSWindow, self)->_currentFieldEditor setVerticallyResizable: NO];
        [NS_EXTRA(NSWindow, self)->_currentFieldEditor setFieldEditor: YES];
        [NS_EXTRA(NSWindow, self)->_currentFieldEditor
                setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    }

    return NS_EXTRA(NSWindow, self)->_currentFieldEditor;
}

// The field editor that a control has: the first responder if it is one, since a cell or a delegate can bring an editor of its own,
// else the last one handed out.
- (NSTextView *) _fieldEditorInUse {
    NSResponder *first = [self _currentFirstResponder];

    if ([first isKindOfClass: [NSTextView class]] && [(NSTextView *) first isFieldEditor]) {
        id owner = [(NSTextView *) first delegate];
        if ([owner isKindOfClass: [NSControl class]] && [(NSControl *) owner currentEditor] == (NSText *) first)
            return (NSTextView *) first;
    }
    return NS_EXTRA(NSWindow, self)->_currentFieldEditor;
}

// Has the editor resign, whatever its delegate answers. The window is the first responder after it.
- (void) _resignFieldEditor: (NSTextView *) editor {
    if ((NSResponder *) editor != [self _currentFirstResponder])
        return;

    NSView *ringView = [[[NSView _focusRingViewForResponder: editor] retain] autorelease];
    BOOL notify = NS_EXTRA(NSWindow, self)->_firstResponderChangeDepth == 0;
    if (notify)
        [self willChangeValueForKey: @"firstResponder"];
    NS_EXTRA(NSWindow, self)->_firstResponderChangeDepth++;
    // Who hears of the end still finds the editor as the first responder (macOS 10.14.4 and 26.7.3)
    [editor resignFirstResponder];
    if ((NSResponder *) editor == [self _currentFirstResponder])
        [self _setCurrentFirstResponder: self];
    NS_EXTRA(NSWindow, self)->_firstResponderChangeDepth--;
    if (notify)
        [self didChangeValueForKey: @"firstResponder"];
    // Nobody may get hold of a window that is being deallocated
    if (notify && !NS_EXTRA(NSWindow, self)->_isTearingDown) {
        [self _announceFocus];
        [self textInputFirstResponderChanged];
    }
    [ringView _focusRingStateChanged];
}

- (BOOL) _isTearingDown {
    return NS_EXTRA(NSWindow, self)->_isTearingDown;
}

// Takes the editor out of the control it was in.
- (void) _retireFieldEditor: (NSTextView *) editor {
    [[editor retain] autorelease];
    [editor setDelegate: nil];
    [self _resignFieldEditor: editor];
    // The control may no longer find the clip view that a cell put around the editor. One in a scroll view is not the cell's.
    NSView *clipView = [[[editor superview] retain] autorelease];
    [editor removeFromSuperview];
    if ([clipView isKindOfClass: [NSClipView class]] && ![[clipView superview] isKindOfClass: [NSScrollView class]])
        [clipView removeFromSuperview];
    [editor setString: @""];
    if (NS_EXTRA(NSWindow, self)->_currentFieldEditor == editor)
        NS_EXTRA(NSWindow, self)->_currentFieldEditor = nil;
}

// Documented: the field editor gives up the focus even if it refuses to. Its control hears of the end unless the delegate refused
// it, and has no editor afterwards. It does not matter which object is passed.
// QUIRK: another control can be given the focus meanwhile; it loses the editor without hearing of it. Evidence: black-box
// observation on macOS 10.14.4 and 26.7.3 (tier 2). Test: tests/appkit-field-editor-owner.m
- (void) endEditingFor: (id) object {
    NSTextView *editor = [[[self _fieldEditorInUse] retain] autorelease];

    if (editor == nil)
        return;
    [self _resignFieldEditor: editor];
    id owner = [[[editor delegate] retain] autorelease];
    if ([owner isKindOfClass: [NSControl class]] && [(NSControl *) owner currentEditor] == editor)
        [(NSControl *) owner abortEditing];
    else if ((NSResponder *) editor != [self _currentFirstResponder])
        [self _retireFieldEditor: editor];
}

// Ends editing unless the control's delegate refuses.
- (BOOL) _finishEditing {
    NSTextView *editor = [self _fieldEditorInUse];

    if (editor != nil && (NSResponder *) editor == [self _currentFirstResponder] && ![self makeFirstResponder: self])
        return NO;
    [self endEditingFor: nil];
    return YES;
}

- (void) disableScreenUpdatesUntilFlush {
    NSUnimplementedMethod();
}

- (void) useOptimizedDrawing: (BOOL) flag {
    // Do nothing.
}

- (BOOL) viewsNeedDisplay {
    return NS_EXTRA(NSWindow, self)->_viewsNeedDisplay;
}

- (void) _scheduleDisplayAllWindowsIfNeeded {
    // Be sure we don't accumulate unneeded perform operations.
    NSRunLoop *runLoop = [NSRunLoop currentRunLoop];
    [runLoop cancelPerformSelector: @selector(_displayAllWindowsIfNeeded)
                            target: NSApp
                          argument: nil];
    [runLoop performSelector: @selector(_displayAllWindowsIfNeeded)
                      target: NSApp
                    argument: nil
                       order: 0
                       modes: [NSArray arrayWithObjects:
                           NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                           NSEventTrackingRunLoopMode, nil
                       ]];
}

// Leaves what has to be drawn to the next pass of the run loop.
- (void) _displayInNextRunLoopPassIfNeeded {
    if (![self viewsNeedDisplay])
        return;
    if (!NS_EXTRA(NSWindow, self)->_inDisplayCycle)
        NS_EXTRA(NSWindow, self)->_requestedOutsideCycle = YES;
    [self _scheduleDisplayAllWindowsIfNeeded];
}

- (void) setViewsNeedDisplay: (BOOL) viewsNeedDisplay {
    if (viewsNeedDisplay && !NS_EXTRA(NSWindow, self)->_inDisplayCycle)
        NS_EXTRA(NSWindow, self)->_requestedOutsideCycle = YES;
    if (viewsNeedDisplay == NS_EXTRA(NSWindow, self)->_viewsNeedDisplay) {
        // the desired state is already the active one; do nothing
        return;
    } else if (!viewsNeedDisplay && NS_EXTRA(NSWindow, self)->_viewsNeedDisplay) {
        // if we're told we don't need to display, set that
        // Apple's AppKit leaves the redraw queued, so lets do the same and not cancel the performer
        NS_EXTRA(NSWindow, self)->_viewsNeedDisplay = viewsNeedDisplay;
        return;
    }
    // otherwise, `viewsNeedDisplay && !_viewsNeedDisplay`, so let's set up a performer to re-draw us

    // NSApplication does a _displayAllWindowsIfNeeded before every event, but
    // there are some things which won't generate an event such as
    // performOnMainThread, so we do the callout here too. There is probably a
    // better way to do this.

    [self _scheduleDisplayAllWindowsIfNeeded];
    NS_EXTRA(NSWindow, self)->_viewsNeedDisplay = viewsNeedDisplay;
}

- (void) disableFlushWindow {
    NS_EXTRA(NSWindow, self)->_flushDisabled++;
    [_platformWindow disableFlushWindow];
}

- (void) enableFlushWindow {
    NS_EXTRA(NSWindow, self)->_flushDisabled--;
    [_platformWindow enableFlushWindow];
}

- (void) flushWindow {
    if (NS_EXTRA(NSWindow, self)->_flushDisabled > 0) {
        NS_EXTRA(NSWindow, self)->_flushNeeded = YES;
        return;
    }

    NS_EXTRA(NSWindow, self)->_flushNeeded = NO;
    BOOL doFlush = YES;

    // An OpenGL content view shows its own pixels. That leaves nothing to flush only when it covers the whole window: a
    // menu in the window (and whatever else the frame view draws around the content) is in the backing.
    if ([self isOpaque] && [_contentView isKindOfClass: [NSOpenGLView class]] &&
        [_contentView isOpaque] && NSContainsRect([_contentView frame], [_backgroundView bounds])) {
        doFlush = NO;
    }
    if (doFlush) {
        [[self _platformWindow] flushBuffer];
    }
}

- (void) flushWindowIfNeeded {
    if (NS_EXTRA(NSWindow, self)->_flushNeeded) {
        [self flushWindow];
    }
}

- (void) displayIfNeeded {
    // A display lays the window out before it draws (macOS 26.1, Mac probe X38).
    [self _layoutAndDisplayIfNeeded];
}

// Runs the window's constraint fit and view-tree layout, stopping early if either hides
// or miniaturizes the window. Returns YES if the window is still visible and not miniaturized.
- (BOOL) _layoutPhaseClearingAfterFit: (BOOL) clearAfterFit {
    [self _fitContentSizeToConstraints];
    if (![self isVisible] || [self isMiniaturized])
        return NO;
    // Absorb any setViewsNeedDisplay:YES from _fitContentSizeToConstraints's resize;
    // -layoutIfNeeded and drawing right after serve it in this cycle.
    if (clearAfterFit)
        [self setViewsNeedDisplay: NO];
    [self layoutIfNeeded];
    if (NS_EXTRA(NSWindow, self)->_platformSizeWaitsForLayout) {
        NS_EXTRA(NSWindow, self)->_platformSizeWaitsForLayout = NO;
        if ([self _hasNoContentSize] && [_platformWindow respondsToSelector: @selector(frame)])
            [self platformWindow: _platformWindow frameChanged: [_platformWindow frame] didSize: YES];
    }
    return [self isVisible] && ![self isMiniaturized];
}

- (BOOL) _hasNoContentSize {
    NSSize size = [self contentRectForFrameRect: _frame].size;

    return size.width <= 0 || size.height <= 0;
}

- (void) _displayViews {
    {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        if ([NSGraphicsContext quartzDebuggingIsEnabled]) {
            // Show all the views getting redrawn.
            [NSGraphicsContext setQuartzDebugMode: YES];
            [self disableFlushWindow];
            [_backgroundView displayIfNeeded];
            [self enableFlushWindow];
            [self flushWindowIfNeeded];
        }

        [NSGraphicsContext setQuartzDebugMode: NO];
        [self disableFlushWindow];
        [_backgroundView _displayIfNeededUntilSettled];
        [self enableFlushWindow];
        [self flushWindowIfNeeded];
        [pool drain];
    }
}

- (void) updateConstraintsIfNeeded {
    [(_backgroundView != nil ? _backgroundView : _contentView) updateConstraintsForSubtreeIfNeeded];
}

// GUESS: Leading and Top defaults; Apple documents none (not probed on macOS).
- (NSLayoutAttribute) anchorAttributeForOrientation:
        (NSLayoutConstraintOrientation) orientation
{
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        if (!NS_EXTRA(NSWindow, self)->_hasHorizontalAnchorAttribute)
            return NSLayoutAttributeLeading;
        return NS_EXTRA(NSWindow, self)->_horizontalAnchorAttribute;
    }
    if (orientation == NSLayoutConstraintOrientationVertical) {
        if (!NS_EXTRA(NSWindow, self)->_hasVerticalAnchorAttribute)
            return NSLayoutAttributeTop;
        return NS_EXTRA(NSWindow, self)->_verticalAnchorAttribute;
    }
    return NSLayoutAttributeNotAnAttribute;
}

// GUESS: cross-axis/invalid attributes are ignored rather than raising (not probed on macOS).
- (void) setAnchorAttribute: (NSLayoutAttribute) attr
             forOrientation: (NSLayoutConstraintOrientation) orientation
{
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        switch (attr) {
            case NSLayoutAttributeLeft:
            case NSLayoutAttributeRight:
            case NSLayoutAttributeLeading:
            case NSLayoutAttributeTrailing:
            case NSLayoutAttributeCenterX:
            case NSLayoutAttributeNotAnAttribute:
                NS_EXTRA(NSWindow, self)->_horizontalAnchorAttribute = attr;
                NS_EXTRA(NSWindow, self)->_hasHorizontalAnchorAttribute = YES;
                break;
            default:
                break;
        }
    } else if (orientation == NSLayoutConstraintOrientationVertical) {
        switch (attr) {
            case NSLayoutAttributeTop:
            case NSLayoutAttributeBottom:
            case NSLayoutAttributeCenterY:
            case NSLayoutAttributeNotAnAttribute:
                NS_EXTRA(NSWindow, self)->_verticalAnchorAttribute = attr;
                NS_EXTRA(NSWindow, self)->_hasVerticalAnchorAttribute = YES;
                break;
            default:
                break;
        }
    }
}

/* Resizes the window to the size its content view's constraints ask for. The window resists
   resizing at NSLayoutPriorityWindowSizeStayPut, so constraints of a higher priority (including
   required ones) win, even over the minimum and maximum content sizes. The frame edges anchored by
   -anchorAttributeForOrientation: stay fixed (leading and top by default).
   Nothing is done when no layout input changed since the last fit, nor when all that changed
   is an intrinsic size that was invalidated and is the same when read again.
   A full screen window keeps the size of the screen (macOS shows a smaller window there; with X11 it would leave full
   screen), and a window whose size the window system refused to change is not asked for the same change again. */
- (void) _fitContentSizeToConstraints {
    if (_contentView == nil || [self isMiniaturized] ||
        (NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskFullScreen))
        return;
    // Do not fight a compositor-bound (maximized/tiled/fullscreen) window size; leave the fit
    // generation untouched so leaving that state can fit constraints again.
    id<NSWindowPlatformWindowQueries> platform = (id<NSWindowPlatformWindowQueries>) _platformWindow;
    if ([platform respondsToSelector: @selector(hasCompositorBoundSize)] &&
        [platform hasCompositorBoundSize])
        return;
    if (DarlingLayoutLastGeneration(_contentView, DarlingLayoutKindWindowFit) == DarlingLayoutGeneration())
        return;

    [self updateConstraintsIfNeeded];
    if (!DarlingLayoutPassNeeded(_contentView, DarlingLayoutKindWindowFit))
        return;

    uint64_t generation = DarlingLayoutGeneration();
    NSRect content = [self contentRectForFrameRect: _frame];
    NSSize size = DarlingLayoutPreferredSize(_contentView, content.size);

    // The window gets the nearest whole points: a content view that needs at least 300.5 points
    // gets 301 and one that needs 300.25 gets 300 (macOS 26.7.3), with no further fitting. A
    // fractional size would not survive the window system's whole pixels and would ask for the
    // same fit again after every resize.
    size.width = round(size.width);
    size.height = round(size.height);

    BOOL repeated = NSEqualSizes(size, NS_EXTRA(NSWindow, self)->_fitSize) &&
                    NSEqualSizes(content.size, NS_EXTRA(NSWindow, self)->_fitFromSize);
    if ((repeated && NS_EXTRA(NSWindow, self)->_fitRefusals >= 2) || size.width < 0 || size.height < 0 || NSEqualSizes(size, content.size)) {
        DarlingLayoutSetLastGeneration(_contentView, DarlingLayoutKindWindowFit, generation);
        return;
    }

    if (!repeated)
        NS_EXTRA(NSWindow, self)->_fitRefusals = 0;
    NS_EXTRA(NSWindow, self)->_fitSize = size;
    NS_EXTRA(NSWindow, self)->_fitFromSize = content.size;
    content.size = size;
    NSRect frame = [self frameRectForContentRect: content];
    // GUESS: NSLayoutAttributeNotAnAttribute falls back to physical minX/maxY (not probed on macOS RTL).
    NSLayoutAttribute horiz = [self anchorAttributeForOrientation: NSLayoutConstraintOrientationHorizontal];
    BOOL rtl = ([self windowTitlebarLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft);
    if (horiz == NSLayoutAttributeRight ||
        (horiz == NSLayoutAttributeTrailing && !rtl) ||
        (horiz == NSLayoutAttributeLeading && rtl)) {
        frame.origin.x = NSMaxX(_frame) - NSWidth(frame);
    } else if (horiz == NSLayoutAttributeCenterX) {
        // Flooring each half makes successive resizes add up to the same origin whatever the path.
        frame.origin.x = NSMinX(_frame) + floor(NSWidth(_frame) * 0.5) - floor(NSWidth(frame) * 0.5);
    } else {
        frame.origin.x = NSMinX(_frame);
    }

    NSLayoutAttribute vert = [self anchorAttributeForOrientation: NSLayoutConstraintOrientationVertical];
    if (vert == NSLayoutAttributeBottom) {
        frame.origin.y = NSMinY(_frame);
    } else if (vert == NSLayoutAttributeCenterY) {
        frame.origin.y = NSMinY(_frame) + floor(NSHeight(_frame) * 0.5) - floor(NSHeight(frame) * 0.5);
    } else {
        frame.origin.y = NSMaxY(_frame) - NSHeight(frame);
    }
    BOOL wasInFit = NS_EXTRA(NSWindow, self)->_inContentSizeFit;
    NS_EXTRA(NSWindow, self)->_inContentSizeFit = YES;
    [self setFrame: frame display: YES];
    NS_EXTRA(NSWindow, self)->_inContentSizeFit = wasInFit;
    // The window now has the size the constraints ask for, so the frame changes that follow
    // from it do not call for another fit; they are still new input for the layout pass.
    DarlingLayoutSetLastGeneration(_contentView, DarlingLayoutKindWindowFit, DarlingLayoutGeneration());
}

// A display cycle of the window: the constraints and the layout of a window on screen are brought up to date before
// it draws, so the views it draws have their frames. Ordering a window in schedules a display cycle on the run loop,
// as on macOS 26.7.3 (does not draw or lay out synchronously inside -orderWindow:relativeTo:).
// Goes through -layoutIfNeeded so overrides and swizzles run in the cycle, as on macOS 26.1 (Mac probe X39).
// Tests: tests/appkit-collection-view-scroll-position-none.m, tests/appkit-window-layout-if-needed.m,
//        tests/appkit-window-order-deferred-display.m
- (void) _layoutAndDisplayIfNeeded {
    if ([windowPresenter presentsWindow: self]) {
        [windowPresenter displayWindowIfNeeded: self];
        return;
    }

    // Runs for a window that asked for a cycle (NSApplication calls this for every window at each wakeup); an app's own
    // setViewsNeedDisplay:NO means no cycle, layout included. The flag is cleared before the cycle so a request made during
    // it queues the next one (it was a no-op and then wiped). One chained cycle per outside request, as on macOS 26.1
    // (X37); at the cap the flag stays set, so other views' requests made in that cycle are dropped until the next outside one.
    if (![self isVisible] || [self isMiniaturized] || ![self viewsNeedDisplay] ||
        NS_EXTRA(NSWindow, self)->_inDisplayCycle)
        return;
    static const NSUInteger kMaxChainedCycles = 1;
    NSUInteger *chained = &NS_EXTRA(NSWindow, self)->_chainedDisplayCycles;
    if (NS_EXTRA(NSWindow, self)->_requestedOutsideCycle) {
        NS_EXTRA(NSWindow, self)->_requestedOutsideCycle = NO;
        *chained = 0;
    }
    BOOL limited = *chained >= kMaxChainedCycles;
    BOOL completed = NO;
    NS_EXTRA(NSWindow, self)->_inDisplayCycle = YES;
    if (!limited)
        [self setViewsNeedDisplay: NO];
    @try {
        if (![self _layoutPhaseClearingAfterFit: !limited])
            return;
        [self _displayViews];
        completed = YES;
    } @finally {
        BOOL hidden = ![self isVisible] || [self isMiniaturized];
        if (hidden) {
            // Preserve viewsNeedDisplay so orderFront:/deminiaturize drains skipped layout/draw without bumping *chained.
            if (!completed)
                [self setViewsNeedDisplay: YES];
        } else if (limited) {
            [self setViewsNeedDisplay: NO];
        } else {
            if (!completed)
                [self setViewsNeedDisplay: YES];
            *chained = [self viewsNeedDisplay] ? *chained + 1 : 0;
        }
        NS_EXTRA(NSWindow, self)->_inDisplayCycle = NO;
    }
}

- (void) visualizeConstraints: (NSArray *) constraints {
    _NSWindowConstraintVisualization *overlay = (_NSWindowConstraintVisualization *)
            NS_EXTRA(NSWindow, self)->_constraintVisualization;
    if ([constraints count] == 0) {
        [overlay removeFromSuperview];
        [overlay release];
        NS_EXTRA(NSWindow, self)->_constraintVisualization = nil;
        return;
    }
    if (overlay == nil) {
        overlay = [[_NSWindowConstraintVisualization alloc] initWithFrame: [_backgroundView bounds]];
        NS_EXTRA(NSWindow, self)->_constraintVisualization = overlay;
        [overlay setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [_backgroundView addSubview: overlay positioned: NSWindowAbove relativeTo: nil];
    }
    [overlay setVisualizedConstraints: constraints];
}

// Lays out the entire window view tree (including titlebar/toolbar views under _backgroundView,
// as observed on macOS 26.1 in Mac probe X39). Constraint updates run via _fitContentSizeToConstraints
// (or directly when _contentView is nil or the window is miniaturized) and layoutSubtreeIfNeeded only
// when layout inputs changed, keeping idle display cycles O(1).
- (void) layoutIfNeeded {
    NSView *root = _backgroundView != nil ? _backgroundView : _contentView;
    [self _fitContentSizeToConstraints];
    if ((_contentView == nil || [self isMiniaturized]) &&
        root != nil &&
        DarlingLayoutLastGeneration(root, DarlingLayoutKindLayout) != DarlingLayoutGeneration()) {
        [self updateConstraintsIfNeeded];
    }
    [root layoutSubtreeIfNeeded];
    [(_NSWindowConstraintVisualization *)NS_EXTRA(NSWindow, self)->_constraintVisualization updateIfLayoutChanged];
    // Views may have come under the title bar or left it.
    [self _updateAutomaticScrollViewInsets];
}

- (void) display {
    if ([windowPresenter presentsWindow: self]) {
        [_contentView setNeedsDisplay: YES];
        [windowPresenter displayWindowIfNeeded: self];
        return;
    }

    // FIXME: See Issue #405, display when the window is not visible causes
    // layout problems (maybe the underlying Win32 window doesn't exist and
    // we're not getting resize feedback messages?), so there is a problem. The
    // fix is to not display when we aren't visible, displayIfNeeded does this
    // already so it makes sense. The underlying problem should be fixed too
    // though.
    if (![self isVisible] || [self isMiniaturized]) {
        // If we were asked to display while hidden or miniaturized, mark it for display.
        [_backgroundView setNeedsDisplay: YES];
        return;
    }
    // Lays out first, as the cycle does (macOS 26.1, Mac probe X38: -layout runs inside -display); a call from inside a cycle
    // (e.g. a view's -layout or -drawRect: calling [window display]) leaves layout and cycle accounting to the outer cycle.
    BOOL enteredCycle = !NS_EXTRA(NSWindow, self)->_inDisplayCycle;
    BOOL completed = NO;
    if (enteredCycle) {
        NS_EXTRA(NSWindow, self)->_requestedOutsideCycle = NO;
        NS_EXTRA(NSWindow, self)->_chainedDisplayCycles = 0;
        NS_EXTRA(NSWindow, self)->_inDisplayCycle = YES;
        [self setViewsNeedDisplay: NO];
    }
    @try {
        if (enteredCycle && ![self _layoutPhaseClearingAfterFit: YES]) {
            [_backgroundView setNeedsDisplay: YES];
            return;
        }
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        if ([NSGraphicsContext quartzDebuggingIsEnabled]) {
            // Show all the views getting redrawn.
            [NSGraphicsContext setQuartzDebugMode: YES];
            [self disableFlushWindow];
            [_backgroundView display];
            [self enableFlushWindow];
            [self flushWindowIfNeeded];
        }

        [NSGraphicsContext setQuartzDebugMode: NO];
        [self disableFlushWindow];
        [_backgroundView display];
        [self enableFlushWindow];
        [self flushWindowIfNeeded];
        [pool drain];
        completed = YES;
    } @finally {
        if (enteredCycle) {
            BOOL hidden = ![self isVisible] || [self isMiniaturized];
            if (hidden) {
                if (!completed)
                    [self setViewsNeedDisplay: YES];
            } else {
                if (!completed)
                    [self setViewsNeedDisplay: YES];
                NS_EXTRA(NSWindow, self)->_chainedDisplayCycles = [self viewsNeedDisplay] ? 1 : 0;
            }
            NS_EXTRA(NSWindow, self)->_inDisplayCycle = NO;
        }
    }
}

- (void) invalidateShadow {
    // Do nothing.
}

- (void) cacheImageInRect: (NSRect) rect {
    NSUnimplementedMethod();
}

- (void) restoreCachedImage {
    NSUnimplementedMethod();
}

- (void) discardCachedImage {
    NSUnimplementedMethod();
}

- (BOOL) areCursorRectsEnabled {
    return (NS_EXTRA(NSWindow, self)->_cursorRectsDisabled <= 0) ? YES : NO;
}

- (void) disableCursorRects {
    NS_EXTRA(NSWindow, self)->_cursorRectsDisabled++;
    if (NS_EXTRA(NSWindow, self)->_cursorRectsDisabled == 1)
        [self _invalidateTrackingAreas];
}

- (void) enableCursorRects {
    NS_EXTRA(NSWindow, self)->_cursorRectsDisabled--;
    if (NS_EXTRA(NSWindow, self)->_cursorRectsDisabled == 0)
        [self _invalidateTrackingAreas];
}

- (void) discardCursorRects {
    [[self _backgroundView] discardCursorRects];
    [self _invalidateTrackingAreas];
}

// Apple docs say: "sends -resetCursorRects to every NSView object in the [...]
// hierarchy", and it means that. No [[self _backgroundView] resetCursorRects]
// and trusting in recursion through the view hierarchy.
- (void) _resetCursorRectsInView: (NSView *) view {
    for (NSView *subview in [view subviews]) {
        [self _resetCursorRectsInView: subview];
    }
    [view resetCursorRects];
}

- (void) resetCursorRects {
    [self _dropPendingCursorRects];
    [self discardCursorRects];
    [self _resetCursorRectsInView: _backgroundView];
    [self _invalidateTrackingAreas];
}

- (void) _dropPendingCursorRects {
    if (NS_EXTRA(NSWindow, self)->_cursorRectRoots == nil)
        return;
    [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(_flushCursorRects) object: nil];
    CFRelease((CFMutableSetRef) NS_EXTRA(NSWindow, self)->_cursorRectRoots);
    NS_EXTRA(NSWindow, self)->_cursorRectRoots = nil;
}

// A frame change of one view, or a view joining another, asks for new cursor rects; a split view resize asks for every
// subview, many times a turn, and Xcode's marked scrollers answered that about 470 times a second. The window collects the
// views and resets their subtrees once, when the run loop turn ends (same mechanism as the key view loop above), or when
// the tracking areas are next needed.
// Black-box, macOS 26.1 (probe X12b, non-key window): setFrameSize: and addSubview: reset nothing at once; one run loop
// turn later each affected view was reset once, however many calls came.
// Test: tests/appkit-cursor-rects-deferred.m
- (void) invalidateCursorRectsForView: (NSView *) view {
    if (view == nil)
        return;
    // The pending views are not retained: a view that is removed from the window, or released, while it waits must not
    // be kept alive until the end of the run loop turn. -_forgetPendingCursorRectsForView: takes a view out when it
    // leaves the window, and the pending set is only read for views that are still in it.
    if (NS_EXTRA(NSWindow, self)->_cursorRectRoots == nil) {
        NS_EXTRA(NSWindow, self)->_cursorRectRoots = (NSMutableSet *) CFSetCreateMutable(NULL, 0, NULL);
        [self performSelector: @selector(_flushCursorRects) withObject: nil afterDelay: 0 inModes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
    }
    CFSetAddValue((CFMutableSetRef) NS_EXTRA(NSWindow, self)->_cursorRectRoots, view);
}

// The view is leaving this window (-[NSView _setWindow:]): it no longer waits for a cursor rect reset.
- (void) _forgetPendingCursorRectsForView: (NSView *) view {
    CFMutableSetRef roots = (CFMutableSetRef) NS_EXTRA(NSWindow, self)->_cursorRectRoots;
    if (roots != NULL)
        CFSetRemoveValue(roots, view);
}

- (void) _flushCursorRects {
    CFMutableSetRef pending = (CFMutableSetRef) NS_EXTRA(NSWindow, self)->_cursorRectRoots;
    if (pending == NULL)
        return;
    NS_EXTRA(NSWindow, self)->_cursorRectRoots = nil;
    [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(_flushCursorRects) object: nil];
    // A reset may ask for more; that goes into a new set and its own turn. The resets run on retained copies of the
    // pending views, because a reset can release other views.
    NSMutableSet *roots = [[NSMutableSet alloc] init];
    CFIndex count = CFSetGetCount(pending);
    const void **values = count > 0 ? malloc(sizeof(void *) * count) : NULL;
    if (values != NULL) {
        CFSetGetValues(pending, values);
        for (CFIndex i = 0; i < count; i++)
            [roots addObject: (NSView *) values[i]];
        free(values);
    }
    CFRelease(pending);
    for (NSView *root in roots) {
        if ([root window] != self)
            continue;
        BOOL covered = NO;
        for (NSView *up = [root superview]; up != nil && !covered; up = [up superview])
            covered = [roots containsObject: up];
        if (covered)
            continue;
        [root discardCursorRects];
        [self _resetCursorRectsInView: root];
    }
    [roots release];
    [self _invalidateTrackingAreas];
}

// This shall be received in case of
// - -[NSWindows areCursorRectsEnabled] changes
// - -[NSApplication isActive] changes
// - the number or TrackingAreas has changed
// - a property of one of the TrackingAreas has changed
// - a frame of this window or one the relevant views has changed.
- (void) _invalidateTrackingAreas {
    // Rebuild it on demand.
    [NS_EXTRA(NSWindow, self)->_trackingAreas release];
    NS_EXTRA(NSWindow, self)->_trackingAreas = nil;
}

// Never send this directly, except you actually need _trackingAreas.
- (void) _resetTrackingAreas {
    [self _flushCursorRects];
    if (NS_EXTRA(NSWindow, self)->_trackingAreas != nil) {
        return;
    }
    NSInteger count;
    BOOL toolTipsAllowed =
            [NSApp isActive] || [self allowsToolTipsWhenApplicationIsInactive];

    NSMutableArray *collectedAreas = [[NSMutableArray alloc] init];
    [[self _backgroundView] _collectTrackingAreasForWindowInto: collectedAreas];
    NS_EXTRA(NSWindow, self)->_trackingAreas = collectedAreas;

    count = [NS_EXTRA(NSWindow, self)->_trackingAreas count];
    while (--count >= 0) {
        NSTrackingArea *area = [NS_EXTRA(NSWindow, self)->_trackingAreas objectAtIndex: count];

        if ((NS_EXTRA(NSWindow, self)->_cursorRectsDisabled > 0 &&
             [area options] & NSTrackingCursorUpdate) ||
            ([area _isToolTip] && !toolTipsAllowed)) {
            [NS_EXTRA(NSWindow, self)->_trackingAreas removeObjectAtIndex: count];
        }
    }

    if (!toolTipsAllowed) {
        // We have to do this here as Area handling won't even recignize
        // ToolTips now. Dismissing also lets go of the area the tool tip window keeps.
        [[NSToolTipWindow sharedToolTipWindow] _dismiss];
    }
}

// The exit of the area that raised a tool tip ends it (platformWindowSetCursorEvent:), but an area that a view
// replaced or removed is never exited: the pointer left an area the window does not have any more, and the tool
// tip would stay on screen. This is checked when the areas are rebuilt and when a
// delayed tool tip is about to show.
- (void) _dismissLostToolTip {
    NSToolTipWindow *toolTipWindow = [NSToolTipWindow _existingSharedToolTipWindow];
    NSTrackingArea *area = [toolTipWindow _trackingArea];

    if (area == nil || [toolTipWindow _trackingWindow] != self)
        return;
    [self _resetTrackingAreas];
    if ([NS_EXTRA(NSWindow, self)->_trackingAreas indexOfObjectIdenticalTo: area] == NSNotFound)
        [toolTipWindow _dismiss];
}

- (void) _toolTipAreaWasRemoved: (NSTrackingArea *) area {
    NSToolTipWindow *toolTipWindow = [NSToolTipWindow _existingSharedToolTipWindow];
    if ([toolTipWindow _trackingWindow] == self &&
        [toolTipWindow _trackingArea] == area)
        [toolTipWindow _dismiss];
}

- (BOOL) _canUseToolTipArea: (NSTrackingArea *) area atPoint: (NSPoint) point {
    if (![self isVisible] || [self _sheetContext] != nil ||
        (![NSApp isActive] && ![self allowsToolTipsWhenApplicationIsInactive]))
        return NO;

    [self _resetTrackingAreas];
    NSArray *registered = NS_EXTRA(NSWindow, self)->_trackingAreas;
    return registered != nil && [registered indexOfObjectIdenticalTo: area] != NSNotFound &&
           NSPointInRect(point, [area _rectInWindow]);
}

- (void) _updateToolTipForAreas: (NSArray *) areas atPoint: (NSPoint) point {
    NSToolTipWindow *toolTipWindow = [NSToolTipWindow _existingSharedToolTipWindow];

    // Tracking areas are collected back to front. Reconsider the containing
    // areas so leaving an inner region can restore an outer tip without an enter.
    // The array retains the areas across owner callbacks which can remove them.
    for (NSTrackingArea *area in [areas reverseObjectEnumerator]) {
        if (![self _canUseToolTipArea: area atPoint: point])
            continue;
        if ([toolTipWindow _trackingWindow] == self &&
            [toolTipWindow _trackingArea] == area)
            return;

        NSView *view = [area _view];
        id owner = [area owner];
        NSString *text;
        if ([owner respondsToSelector: @selector(view:stringForToolTip:point:userData:)]) {
            text = [owner view: view
                    stringForToolTip: [area _tag]
                               point: [view convertPoint: point fromView: nil]
                            userData: [area userInfo]];
        } else {
            text = [owner description];
        }
        if (text == nil || ![self _canUseToolTipArea: area atPoint: point])
            continue;

        toolTipWindow = [NSToolTipWindow sharedToolTipWindow];
        [toolTipWindow _dismiss];
        [toolTipWindow setToolTip: text];
        [toolTipWindow _setTrackingArea: area inWindow: self];

        NSTimeInterval delay = [[NSUserDefaults standardUserDefaults]
                integerForKey: @"NSInitialToolTipDelay"] / 1000.;
        [toolTipWindow performSelector: @selector(orderFront:)
                            withObject: nil
                            afterDelay: delay > 0. ? delay : 2.];
        return;
    }

    if ([toolTipWindow _trackingWindow] == self)
        [toolTipWindow _dismiss];
}

// A window that leaves the screen takes its tool tip with it, shown or waiting to show: no pointer event of the
// window would end it later.
- (void) _dismissToolTipOfWindow {
    NSToolTipWindow *toolTipWindow = [NSToolTipWindow _existingSharedToolTipWindow];

    if (toolTipWindow != nil && [toolTipWindow _trackingWindow] == self)
        [toolTipWindow _dismiss];
}

- (void) close {
    // A window that is already closed is not closed again, so that
    // NSWindowWillCloseNotification is posted once per close cycle and the
    // window is not released twice.
    if (NS_EXTRA(NSWindow, self)->_isClosed)
        return;
    NS_EXTRA(NSWindow, self)->_isClosed = YES;
    NSTouchCancelAll(self);
    /*
      I am not sure if orderOut comes before the notification or not. If we
      order out after the notification, Windows sends the window a bunch of
      messages from the HIDE, and we end up potentially drawing, updating a
      window when it is not supposed to be, especially if the delegate has
      already released objects that will be messaged during a draw/update.

      We either orderOut: before the notification, or have an _isClosed flag
      which causes some platformWindow messages to be ignored. Ones that would
      crash the app.
    */
    [self orderOut: nil];

    [NS_EXTRA(NSWindow, self)->_childWindows makeObjectsPerformSelector: @selector(_parentWindowDidClose:)
                                   withObject: self];
    [NS_EXTRA(NSWindow, self)->_drawers makeObjectsPerformSelector: @selector(parentWindowDidClose:)
                              withObject: self];

    [self postNotificationName: NSWindowWillCloseNotification];

    if (NS_EXTRA(NSWindow, self)->_releaseWhenClosed)
        [self autorelease];
}

- (void) center {
    NSScreen *screen = [self screen];
    if (screen == nil) {
        NSArray *screens = [NSScreen screens];
        // With no screen yet (connections denied, or a compositor that has not described its outputs), stay put.
        if ([screens count] == 0)
            return;
        screen = [screens objectAtIndex: 0];
    }

    // Observed on macOS 26.1: centred across the visible frame, and three quarters of the way up the room left
    // in it; a frame taller than the visible frame has its top at the top of it.
    // Test: tests/appkit-window-center-placement.m
    NSRect visible = [screen visibleFrame];
    NSRect frame = [self frame];
    frame.origin.x = floor(NSMinX(visible) + (visible.size.width - frame.size.width) / 2);
    if (frame.size.height <= visible.size.height)
        frame.origin.y = floor(NSMinY(visible) + (visible.size.height - frame.size.height) * 3 / 4);
    else
        frame.origin.y = NSMaxY(visible) - frame.size.height;

    [self setFrame: frame display: YES];
}

// Ordering a presented window changes its AppKit state without asking the
// display backend to map it. Focus arrives separately from the presenter.
- (void) _orderForWindowPresenter: (NSWindowOrderingMode)mode sheetParent: (NSWindow *)parent {
    BOOL visible = mode != NSWindowOut;
    [self _willOrderOnScreen: visible];
    NSArray *appearance = [self _willChangeViewAppearanceForVisible: visible];
    NS_EXTRA(NSWindow, self)->_isVisible = visible;
    if (visible)
        NS_EXTRA(NSWindow, self)->_isClosed = NO;
    [windowPresenter orderWindow: self mode: mode sheetParent: parent];
    if (visible)
        [self _displayInNextRunLoopPassIfNeeded];
    [NSViewController _didPerformAppearanceTransitions: appearance];
}

- (void) orderWindow: (NSWindowOrderingMode) place
          relativeTo: (NSInteger) relativeTo
{
    if ([windowPresenter presentsWindow: self]) {
        [self _orderForWindowPresenter: place sheetParent: [self sheetParent]];
        return;
    }
    BOOL wasVisible = NS_EXTRA(NSWindow, self)->_isVisible;
    NSArray *appearance = nil;

    // The move notifications are sent under unknown conditions around
    // orderFront: in the Apple AppKit, we do them all the time here until it's
    // figured out. I suspect it is a side effect of off-screen windows being at
    // off-screen coordinates (as opposed to just being hidden).

    [self postNotificationName: NSWindowWillMoveNotification];

    switch (place) {
    case NSWindowAbove:
        [self _willOrderOnScreen: YES];
        NS_EXTRA(NSWindow, self)->_isClosed = NO;
        if (!wasVisible && ![self isMiniaturized]) {
            [self _constrainFrameBeforeOrderingIn];
            // The standard buttons have no way to tell the window they were
            // hidden, so the frame is decided again when the window is shown.
            [self _titlebarVisibilityChanged];
        }
        [self update];
        appearance = [self _willChangeViewAppearanceForVisible: YES];
        NS_EXTRA(NSWindow, self)->_isVisible = YES;
        [[self _platformWindow] placeAboveWindow: relativeTo];
        [self _displayInNextRunLoopPassIfNeeded];
        // This is here since it would seem that doing this any earlier will not
        // work.
        if (![self isKindOfClass: [NSPanel class]] &&
            ![self isExcludedFromWindowsMenu]) {
            [NSApp changeWindowsItem: self title: NS_EXTRA(NSWindow, self)->_title filename: NO];
        }
        break;

    case NSWindowBelow:
        [self _willOrderOnScreen: YES];
        NS_EXTRA(NSWindow, self)->_isClosed = NO;
        if (!wasVisible && ![self isMiniaturized]) {
            [self _constrainFrameBeforeOrderingIn];
            // The standard buttons have no way to tell the window they were
            // hidden, so the frame is decided again when the window is shown.
            [self _titlebarVisibilityChanged];
        }
        [self update];
        appearance = [self _willChangeViewAppearanceForVisible: YES];
        NS_EXTRA(NSWindow, self)->_isVisible = YES;
        [[self _platformWindow] placeBelowWindow: relativeTo];
        [self _displayInNextRunLoopPassIfNeeded];
        // This is here since it would seem that doing this any earlier will not
        // work.
        if (![self isKindOfClass: [NSPanel class]] &&
            ![self isExcludedFromWindowsMenu]) {
            [NSApp changeWindowsItem: self title: NS_EXTRA(NSWindow, self)->_title filename: NO];
        }
        break;

    case NSWindowOut:
        // Note: _isClosed is deliberately NOT reset here because -[NSWindow close]
        // calls -[self orderOut: nil] with _isClosed = YES already set.
        // Resetting here would immediately defeat double-close protection.
        // A child window that is ordered out leaves its parent: it no longer
        // moves with it or comes back with it (black-box observation on
        // Mac OS X 10.14.4 and macOS 26.7.3).
        if (NS_EXTRA(NSWindow, self)->_parentWindow != nil) {
            [[self retain] autorelease];
            [NS_EXTRA(NSWindow, self)->_parentWindow _detachChildWindow: self];
        }
        [self _willOrderOnScreen: NO];
        appearance = [self _willChangeViewAppearanceForVisible: NO];
        NS_EXTRA(NSWindow, self)->_isVisible = NO;
        [self _dismissToolTipOfWindow];
        [[self _platformWindow] hideWindow];
        if (wasVisible)
            [NSPopover _windowWasOrderedOut: self];
        // A window that the application closes reports through its close
        // notification instead.
        if (wasVisible && !NS_EXTRA(NSWindow, self)->_isClosed)
            [NSApp _windowWasOrderedOut: self];
        if (![self isKindOfClass: [NSPanel class]]) {
            [NSApp removeWindowsItem: self];
        }
        if ([self isKeyWindow])
            [self _passKeyToFrontmostWindow];
        // A window that carried the strip gives it to the main window, or to the last main window still shown
        [NSWindow _updateMainWindowMenuStrips];
        break;
    }

    [self _updateOcclusionState];
    [NSViewController _didPerformAppearanceTransitions: appearance];
    [self postNotificationName: NSWindowDidMoveNotification];
}

// Like macOS, ordering out the key window makes the frontmost remaining
// window that can become key the key window; without one, none is key.
- (void) _passKeyToFrontmostWindow {
    // A panel that had the keyboard while another application was active leaves it to that application.
    BOOL leavesKeyboard = [self _isNonactivatingPanel] && ![NSApp isActive];
    for (NSWindow *window in [NSApp orderedWindows]) {
        if (!leavesKeyboard && window != self && [window isVisible] &&
            [window canBecomeKeyWindow]) {
            [window becomeKeyWindow];
            return;
        }
    }
    [NSApp _setKeyWindow: nil];
    [self resignKeyWindow];
}

- (void) orderFrontRegardless {
    // XXX: this should maybe do something extra?
    [self orderFront: nil];
}

- (NSPoint) mouseLocationOutsideOfEventStream {
    if ([windowPresenter presentsWindow: self])
        return [self convertScreenToBase: [windowPresenter mouseLocation]];
    return [_platformWindow mouseLocationOutsideOfEventStream];
}

- (NSEvent *) currentEvent {
    return [NSApp currentEvent];
}

- (NSEvent *) nextEventMatchingMask: (NSUInteger) mask {
    return [self nextEventMatchingMask: mask
                             untilDate: [NSDate distantFuture]
                                inMode: NSEventTrackingRunLoopMode
                               dequeue: YES];
}

- (NSEvent *) nextEventMatchingMask: (NSUInteger) mask
                          untilDate: (NSDate *) untilDate
                             inMode: (NSRunLoopMode) mode
                            dequeue: (BOOL) dequeue
{
    // This should get migrated down into event queue.
    [[self _platformWindow] captureEvents];

    return [NSApp nextEventMatchingMask: mask
                              untilDate: untilDate
                                 inMode: mode
                                dequeue: dequeue];
}

- (void) discardEventsMatchingMask: (NSUInteger) mask
                       beforeEvent: (NSEvent *) event
{
    NSUnimplementedMethod();
}

// Each mouse button remembers the view that received its mouse-down; drags and
// the mouse-up of that button go to that view whatever the other buttons do in
// between. A view that has left the window by then receives nothing more.
- (NSInteger) _otherButtonOfEvent: (NSEvent *) event {
    NSInteger button = [event buttonNumber];

    return (button < 2) ? 2 : button;
}

- (void) _setMouseDownView: (NSView *) view forButton: (NSInteger) button {
    NSNumber *key = [NSNumber numberWithInteger: button];

    if (view == nil) {
        [NS_EXTRA(NSWindow, self)->_mouseDownViews removeObjectForKey: key];
        return;
    }
    if (NS_EXTRA(NSWindow, self)->_mouseDownViews == nil) {
        NS_EXTRA(NSWindow, self)->_mouseDownViews = [[NSMutableDictionary alloc] init];
    }
    [NS_EXTRA(NSWindow, self)->_mouseDownViews setObject: view forKey: key];
}

// Makes the view the one that the rest of the press of the event's button (drags and the release) goes to. SwiftUI's
// hosting view calls it once its gesture recognizer has taken a press, so that the following events find the view.
// Only a press or a drag latches: the release of a press has already taken its view away, and a view latched by a release
// would stay latched until the next press (the signature is the one macOS 26.7.3 has, v@:@@; its event routing could not be
// observed with synthesized events there, so what a release does is Darling's choice).
- (void) _latchView: (NSView *) view forEvent: (NSEvent *) event {
    switch ([event type]) {
    case NSEventTypeLeftMouseDown:
    case NSEventTypeLeftMouseDragged:
        [self _setMouseDownView: view forButton: 0];
        break;
    case NSEventTypeRightMouseDown:
    case NSEventTypeRightMouseDragged:
        [self _setMouseDownView: view forButton: 1];
        break;
    case NSEventTypeOtherMouseDown:
    case NSEventTypeOtherMouseDragged:
        [self _setMouseDownView: view forButton: [self _otherButtonOfEvent: event]];
        break;
    default:
        break;
    }
}

- (NSView *) _mouseDownViewForButton: (NSInteger) button {
    // Keep the view alive for the caller even if the entry is removed next.
    NSView *view = [[[NS_EXTRA(NSWindow, self)->_mouseDownViews objectForKey: [NSNumber numberWithInteger: button]] retain] autorelease];

    return ([view window] == self) ? view : nil;
}

- (NSView *) _takeMouseDownViewForButton: (NSInteger) button {
    NSView *view = [self _mouseDownViewForButton: button];

    [NS_EXTRA(NSWindow, self)->_mouseDownViews removeObjectForKey: [NSNumber numberWithInteger: button]];
    return view;
}

// The recognizers of the view an event goes to and of that view's ancestors,
// innermost first. Releases and drags go to the view that received the press
// of the same button.
- (NSArray *) _gestureRecognizersForEvent: (NSEvent *) event {
    NSView *target;

    switch ([event type]) {
    case NSEventTypeLeftMouseDown:
    case NSEventTypeRightMouseDown:
    case NSEventTypeOtherMouseDown:
    case NSEventTypeMagnify:
    case NSEventTypeRotate:
        target = [_backgroundView hitTest: [event locationInWindow]];
        break;
    case NSEventTypeLeftMouseUp:
    case NSEventTypeLeftMouseDragged:
        target = [self _mouseDownViewForButton: 0];
        break;
    case NSEventTypeRightMouseUp:
    case NSEventTypeRightMouseDragged:
        target = [self _mouseDownViewForButton: 1];
        break;
    case NSEventTypeOtherMouseUp:
    case NSEventTypeOtherMouseDragged:
        target = [self _mouseDownViewForButton: [self _otherButtonOfEvent: event]];
        break;
    default:
        return nil;
    }

    NSMutableArray *recognizers = [NSMutableArray array];
    for (NSView *view = target; view != nil; view = [view superview]) {
        [recognizers addObjectsFromArray: [view gestureRecognizers]];
    }
    return recognizers;
}

// A mouse click in a window that is not key makes it key (a click does not wait for the window
// system's focus, which on its own does not always hand out the key status). A panel that becomes key
// only if needed takes it only for a click on a view that needs the panel to be key.
// The left click that finds a window not key (the click that activates it) is
// delivered only to a view that accepts first mouse; for any other view it only
// makes the window key (if it is not already), and the matching release and
// drags find no view to go to. A window that cannot become key is not activated by the click, so its
// views always get it. Only the view under the pointer is asked.
- (BOOL) _withholdsFirstMouseEvent: (NSEvent *) event fromView: (NSView *) view {
    if (view == nil || ![self canBecomeKeyWindow])
        return NO;
    // A press from the window system carries whether the window was key when it
    // arrived (the window system's activation for the same click may be applied
    // before the press is taken from the queue); other events are judged now.
    BOOL wasKey = [self isKeyWindow];
    if ([event isKindOfClass: [NSEvent_mouse class]] && [(NSEvent_mouse *) event _hasWindowKeyStateOnArrival])
        wasKey = [(NSEvent_mouse *) event _windowWasKeyOnArrival];
    if (wasKey)
        return NO;
    return ![view acceptsFirstMouse: event];
}

- (void) _makeKeyForMouseDownInView: (NSView *) view {
    if ([self isKeyWindow] || ![self canBecomeKeyWindow])
        return;
    if ([self isKindOfClass: [NSPanel class]] && [(NSPanel *) self becomesKeyOnlyIfNeeded] &&
        ![view needsPanelToBecomeKey])
        return;
    [self makeKeyWindow];
}

// Each view with a finger that changed hears of it once per phase, began
// first, as in AppKit. A finger always goes to the view it began in.
- (void) _sendTouchEvent: (NSEvent *) event {
    NSMutableArray *views = [NSMutableArray array];
    NSTouchPhase phases = 0;
    for (NSTouch *touch in [event allTouches]) {
        if ([touch phase] == NSTouchPhaseStationary)
            continue;
        phases |= [touch phase];
        if (![views containsObject: [touch _view]])
            [views addObject: [touch _view]];
    }
    if ((phases & NSTouchPhaseBegan) && ![self isKeyWindow])
        [self makeKeyAndOrderFront: nil];
    for (NSView *view in views) {
        NSTouchPhase viewPhases = 0;
        for (NSTouch *touch in [event allTouches])
            if ([touch _view] == view)
                viewPhases |= [touch phase];
        if (viewPhases & NSTouchPhaseBegan)
            [view touchesBeganWithEvent: event];
        if (viewPhases & NSTouchPhaseMoved)
            [view touchesMovedWithEvent: event];
        if (viewPhases & NSTouchPhaseEnded)
            [view touchesEndedWithEvent: event];
        if (viewPhases & NSTouchPhaseCancelled)
            [view touchesCancelledWithEvent: event];
    }
}

- (void) sendEvent: (NSEvent *) event {
    // Some events can cause our window to be destroyed
    // So make sure self lives at least through this current run loop...
    [[self retain] autorelease];

    if (NS_EXTRA(NSWindow, self)->_sheetContext != nil) {
        NSView *view = [_backgroundView hitTest: [event locationInWindow]];

        // Pretend that the event goes to the toolbar's view, no matter where it
        // really is. Could cause problems if custom views wanted to do
        // something while the palette is running; however they shouldn't be
        // doing that!
        if ([[self toolbar] customizationPaletteIsRunning] &&
            (view == [[self toolbar] _view] ||
             [[[[self toolbar] _view] subviews] containsObject: view])) {
            switch ([event type]) {
            case NSLeftMouseDown:
                [[[self toolbar] _view] mouseDown: event];
                break;
            case NSLeftMouseUp:
                [[[self toolbar] _view] mouseUp: event];
                break;
            case NSLeftMouseDragged:
                [[[self toolbar] _view] mouseDragged: event];
                break;
            default:
                break;
            }
            return;
        } else if ([event type] == NSPlatformSpecific) {
            // [self _setSheetOriginAndFront];
            [_platformWindow
                    sendEvent: [(NSEvent_CoreGraphics *)
                                               event coreGraphicsEvent]];
            return;
        }
    }

    NSArray *recognizers = [self _gestureRecognizersForEvent: event];
    for (NSGestureRecognizer *recognizer in recognizers)
        [recognizer _receiveEvent: event];

    switch ([event type]) {
    case NSLeftMouseDown:
    case NSRightMouseDown:
    case NSOtherMouseDown: {
        // The user acts on what the tool tip describes, and it would cover that.
        NSToolTipWindow *toolTipWindow = [NSToolTipWindow _existingSharedToolTipWindow];
        if (toolTipWindow != nil && [toolTipWindow _trackingWindow] == self)
            [toolTipWindow _hideUntilPointerLeaves];
        break;
    }
    default:
        break;
    }

    BOOL shouldValidateToolbarItems = YES;
    // OK let's see if anyone else wants it.
    switch ([event type]) {

    case NSLeftMouseDown: {
        NSView *view = [_backgroundView hitTest: [event locationInWindow]];

        // A press on the strip opens the menu at once and leaves an auxiliary key window key.
        BOOL forAuxiliary =
                view != nil && view == NS_EXTRA(NSWindow, self)->_menuView && [self _menuStripLeavesKeyWithAuxiliary];
        if (!forAuxiliary) {
            if ([self _withholdsFirstMouseEvent: event fromView: view]) {
                [self _makeKeyForMouseDownInView: view];
                break;
            }
            [self _makeKeyForMouseDownInView: view];
        }
        // A press with Control asks the view under the pointer for its context
        // menu; where there is one, the menu is shown and the view gets no
        // -mouseDown:.
        if (([event modifierFlags] & NSEventModifierFlagControl) != 0) {
            NSMenu *menu = [view menuForEvent: event];
            if (menu != nil) {
                [NSMenu popUpContextMenu: menu withEvent: event forView: view];
                break;
            }
        }
        if ([view acceptsFirstResponder]) {
            if ([view needsPanelToBecomeKey]) {
                [self makeFirstResponder: view];
            }
        }

        // Event goes to view, not first responder.
        [self _setMouseDownView: view forButton: 0];
        _NSControlTrackingBegin(view, event);
        [view mouseDown: event];
        _NSControlTrackingFinish();
        // The menu is closed now.
        if (forAuxiliary)
            [self _returnFocusFromStrip];
        break;
    }

    case NSLeftMouseUp:
        [[self _takeMouseDownViewForButton: 0] mouseUp: event];
        _NSControlTrackingFinish();
        break;

    case NSRightMouseDown: {
        NSView *view = [_backgroundView hitTest: [event locationInWindow]];

        [self _makeKeyForMouseDownInView: view];
        [self _setMouseDownView: view forButton: 1];
        [view rightMouseDown: event];
        break;
    }

    case NSRightMouseUp:
        [[self _takeMouseDownViewForButton: 1] rightMouseUp: event];
        break;

    case NSOtherMouseDown: {
        NSView *view = [_backgroundView hitTest: [event locationInWindow]];

        [self _makeKeyForMouseDownInView: view];
        [self _setMouseDownView: view forButton: [self _otherButtonOfEvent: event]];
        [view otherMouseDown: event];
        break;
    }

    case NSOtherMouseUp:
        [[self _takeMouseDownViewForButton: [self _otherButtonOfEvent: event]]
                otherMouseUp: event];
        break;

    case NSMouseMoved: {
        NSView *hit = [_backgroundView hitTest: [event locationInWindow]];

        if (hit == nil) {
            [self mouseMoved: event];
        } else {
            [hit mouseMoved: event];
        }
        break;
    }

    case NSLeftMouseDragged:
        [[self _mouseDownViewForButton: 0] mouseDragged: event];
        break;

    case NSRightMouseDragged:
        [[self _mouseDownViewForButton: 1] rightMouseDragged: event];
        break;

    case NSOtherMouseDragged:
        [[self _mouseDownViewForButton: [self _otherButtonOfEvent: event]]
                otherMouseDragged: event];
        break;

    case NSMouseEntered:
        [[_backgroundView hitTest: [event locationInWindow]]
                mouseEntered: event];
        break;

    case NSMouseExited:
        [[_backgroundView hitTest: [event locationInWindow]]
                mouseExited: event];
        break;

    case NSKeyDown:
        // Escape goes to a view that has it as its key equivalent before the first responder interprets it as
        // -cancelOperation: (documented there).
        if ([[event charactersIgnoringModifiers] isEqualToString: @"\x1b"] && [self performKeyEquivalent: event])
            break;
        [[self _currentFirstResponder] keyDown: event];
        break;

    case NSKeyUp:
        [[self _currentFirstResponder] keyUp: event];
        break;

    case NSFlagsChanged:
        [[self _currentFirstResponder] flagsChanged: event];
        break;

    case NSPlatformSpecific:
        [_platformWindow
                sendEvent: [(NSEvent_CoreGraphics *) event coreGraphicsEvent]];
        break;

    case NSScrollWheel:
        [[_backgroundView hitTest: [event locationInWindow]]
                scrollWheel: event];
        break;

    case NSEventTypeMagnify:
        [[_backgroundView hitTest: [event locationInWindow]]
                magnifyWithEvent: event];
        break;

    case NSEventTypeRotate:
        [[_backgroundView hitTest: [event locationInWindow]]
                rotateWithEvent: event];
        break;

    case NSEventTypeTabletPoint:
        [[_backgroundView hitTest: [event locationInWindow]] tabletPoint: event];
        break;

    case NSEventTypeTabletProximity:
        [[_backgroundView hitTest: [event locationInWindow]] tabletProximity: event];
        break;

    case NSEventTypeDirectTouch:
        [self _sendTouchEvent: event];
        break;

    case NSAppKitDefined:
        // Nothing special to do.
        break;

    case NSApplicationDefined:
        // The application's own, for example to wake up its event loop.
        shouldValidateToolbarItems = NO;
        break;

    default:
        shouldValidateToolbarItems = NO;
        NSUnimplementedMethod();
        break;
    }
    for (NSGestureRecognizer *recognizer in recognizers)
        [recognizer _resetIfFinished];

    if (shouldValidateToolbarItems && [self toolbar]) {
        [NSObject cancelPreviousPerformRequestsWithTarget: self
                                                 selector: @selector(_validateToolbarIfShown)
                                                   object: nil];
        [self performSelector: @selector(_validateToolbarIfShown)
                   withObject: nil
                   afterDelay: .5];
    }
}

// The toolbar is validated after events only while the window is shown: an event can close the window, and its
// toolbar items' targets may be gone by the time the validation would run.
// Test: tests/appkit-toolbar-closed-window-validation.m
- (void) _validateToolbarIfShown {
    if ([self isVisible])
        [[self toolbar] _validateAutovalidatingItems];
}

- (void) postEvent: (NSEvent *) event atStart: (BOOL) atStart {
    [NSApp postEvent: event atStart: atStart];
}

- (BOOL) tryToPerform: (SEL) selector with: (id) object {
    if ([super tryToPerform: selector with: object]) {
        return YES;
    }

    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: selector]) {
        [delegate performSelector: selector withObject: object];
        return YES;
    }
    return NO;
}

- (NSPoint) cascadeTopLeftFromPoint: (NSPoint) topLeftPoint {
    BOOL reposition = NO;
    NSSize screenSize = [[self screen] frame].size;
    NSRect frame = [self frame];

    if (frame.origin.x < 0.0 ||
        screenSize.width <= frame.origin.x + frame.size.width) {
        frame.origin.x = 2.0;
        reposition = YES;
    }

    if (frame.origin.y < 0.0 ||
        screenSize.height <= frame.origin.y + frame.size.height) {
        frame.origin.y = 2.0;
        reposition = YES;
    }

    if (topLeftPoint.x != 0.0 &&
        topLeftPoint.x + frame.size.width + 20.0 < screenSize.width) {
        topLeftPoint.x += 18.0;
        frame.origin.x = topLeftPoint.x;
        reposition = YES;
    } else {
        topLeftPoint.x = frame.origin.x;
    }

    if (topLeftPoint.y != 0.0 &&
        topLeftPoint.y - frame.size.height - 23.0 >= 0.0) {
        topLeftPoint.y -= 21.0;
        frame.origin.y = topLeftPoint.y - frame.size.height;
        reposition = YES;
    } else {
        topLeftPoint.y = frame.origin.y + frame.size.height;
    }

    if (reposition) {
        [self setFrame: frame display: YES];
    }

    return topLeftPoint;
}

- (NSData *) dataWithEPSInsideRect: (NSRect) rect {
    return [_backgroundView dataWithEPSInsideRect: rect];
}

- (NSData *) dataWithPDFInsideRect: (NSRect) rect {
    return [_backgroundView dataWithPDFInsideRect: rect];
}

- (void) registerForDraggedTypes: (NSArray *) types {
    NS_EXTRA(NSWindow, self)->_draggedTypes = [types copy];
}

- (void) unregisterDraggedTypes {
    [NS_EXTRA(NSWindow, self)->_draggedTypes release];
    NS_EXTRA(NSWindow, self)->_draggedTypes = nil;
}

// The registered drag destination under screenPoint in this window, if any.
- (NSView *) _inProcessDragDestinationAt: (NSPoint) screenPoint
                                   types: (NSArray *) types
{
    NSView *view = [_backgroundView
            hitTest: [self convertScreenToBase: screenPoint]];

    while (view != nil &&
           [[view registeredDraggedTypes] firstObjectCommonWithArray: types] ==
                   nil)
        view = [view superview];
    return view;
}

// The visible window under screenPoint, preferring this one.
- (NSWindow *) _inProcessDragWindowAt: (NSPoint) screenPoint
                            excluding: (NSWindow *) excluded
{
    if (NSPointInRect(screenPoint, [self frame]))
        return self;

    for (NSWindow *window in [NSApp orderedWindows]) {
        if (window != excluded && [window isVisible] &&
            NSPointInRect(screenPoint, [window frame]))
            return window;
    }
    return nil;
}

// A drag for displays without a dragging manager. It covers drags between
// this application's own windows; nothing reaches other applications. As
// with a system drag, it returns once the drag is over, and the source is
// always told how it ended.
- (void) _dragImageInProcess: (NSImage *) image
                          at: (NSPoint) imageLocation
                       event: (NSEvent *) event
                  pasteboard: (NSPasteboard *) pasteboard
                      source: (id) source
{
    NSWindowLocalDraggingInfo *info = [[NSWindowLocalDraggingInfo alloc] init];
    info->_validItems = -1;
    info->_pasteboard = pasteboard;
    info->_image = image;
    info->_source = source;
    info->_sourceMask = NSDragOperationEvery;
    if ([source respondsToSelector: @selector(draggingSourceOperationMaskForLocal:)])
        info->_sourceMask = [source draggingSourceOperationMaskForLocal: YES];

    NSPoint screenPoint;
    if ([event window] != nil)
        screenPoint = [[event window] convertBaseToScreen: [event locationInWindow]];
    else
        screenPoint = [self convertBaseToScreen: [self mouseLocationOutsideOfEventStream]];

    // The image keeps its offset from the pointer.
    NSWindowDragImageWindow *imageWindow = nil;
    NSPoint imageOffset = NSZeroPoint;
    NSSize imageSize = [image size];
    NSPoint imageOrigin = [self convertBaseToScreen: imageLocation];
    if (imageSize.width >= 1 && imageSize.height >= 1) {
        imageOffset = NSMakePoint(screenPoint.x - imageOrigin.x,
                                  screenPoint.y - imageOrigin.y);
        imageWindow = [[NSWindowDragImageWindow alloc]
                initWithContentRect: NSMakeRect(imageOrigin.x, imageOrigin.y,
                                                imageSize.width, imageSize.height)
                          styleMask: NSBorderlessWindowMask
                            backing: NSBackingStoreBuffered
                              defer: NO];
        [imageWindow setReleasedWhenClosed: NO];
        [imageWindow setIgnoresMouseEvents: YES];
        [imageWindow setLevel: NSPopUpMenuWindowLevel];
        [imageWindow setHasShadow: NO];
        NSImageView *imageView = [[NSImageView alloc]
                initWithFrame: NSMakeRect(0, 0, imageSize.width, imageSize.height)];
        [imageView setImage: image];
        [imageView setImageScaling: NSImageScaleNone];
        [imageWindow setContentView: imageView];
        [imageView release];
        [imageWindow orderFront: nil];
    }

    if ([source respondsToSelector: @selector(draggedImage:beganAt:)])
        [source draggedImage: image beganAt: imageOrigin];

    NSArray *types = [pasteboard types];
    id destination = nil;
    NSDragOperation operation = NSDragOperationNone;
    BOOL dropped = NO;
    BOOL moved = YES;

    for (;;) {
        if (moved) {
            NSWindow *window = [self _inProcessDragWindowAt: screenPoint
                                                  excluding: imageWindow];
            info->_screenPoint = screenPoint;
            if (info->_destinationWindow != window) {
                [info->_destinationWindow release];
                info->_destinationWindow = [window retain];
            }
            NSView *view = [window _inProcessDragDestinationAt: screenPoint
                                                         types: types];

            if (view != destination) {
                if ([destination respondsToSelector: @selector(draggingExited:)])
                    [destination draggingExited: info];
                [destination release];
                destination = [view retain];
                operation = NSDragOperationNone;
                if ([destination respondsToSelector: @selector(draggingEntered:)])
                    operation = [destination draggingEntered: info];
            } else if ([destination respondsToSelector: @selector(draggingUpdated:)]) {
                operation = [destination draggingUpdated: info];
            }
            [imageWindow setFrameOrigin: NSMakePoint(screenPoint.x - imageOffset.x,
                                                     screenPoint.y - imageOffset.y)];
            if ([source respondsToSelector: @selector(draggedImage:movedTo:)])
                [source draggedImage: image movedTo: screenPoint];
            runPendingSourcesDuringDrag(0.008);
        }
        if (dropped)
            break;

        // A short timeout: a button released before the loop started never
        // arrives as an event, so the button state is checked as well.
        NSEvent *next = [NSApp
                nextEventMatchingMask: NSLeftMouseUpMask | NSLeftMouseDraggedMask |
                                       NSMouseMovedMask | NSKeyDownMask
                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                               inMode: NSEventTrackingRunLoopMode
                              dequeue: YES];
        moved = NO;
        if (next == nil) {
            if (([NSEvent pressedMouseButtons] & 1) == 0)
                dropped = moved = YES;
            continue;
        }
        if ([next type] == NSKeyDown) {
            // Escape cancels the drag.
            if ([[next characters] isEqual: @"\033"])
                break;
            continue;
        }
        if ([next window] != nil)
            screenPoint = [[next window] convertBaseToScreen: [next locationInWindow]];
        else
            screenPoint = [next locationInWindow];
        moved = YES;
        if ([next type] == NSLeftMouseUp)
            dropped = YES;
    }

    [imageWindow orderOut: nil];
    [imageWindow release];

    BOOL performed = NO;
    if (dropped && destination != nil && operation != NSDragOperationNone) {
        performed = YES;
        if ([destination respondsToSelector: @selector(prepareForDragOperation:)])
            performed = [destination prepareForDragOperation: info];
        if (performed)
            performed = [destination respondsToSelector: @selector(performDragOperation:)] &&
                        [destination performDragOperation: info];
        if (performed && [destination respondsToSelector: @selector(concludeDragOperation:)])
            [destination concludeDragOperation: info];
    } else if ([destination respondsToSelector: @selector(draggingExited:)]) {
        [destination draggingExited: info];
    }
    if (!performed)
        operation = NSDragOperationNone;
    if ([destination respondsToSelector: @selector(draggingEnded:)])
        [destination draggingEnded: info];

    if ([source respondsToSelector: @selector(draggedImage:endedAt:operation:)])
        [source draggedImage: image endedAt: screenPoint operation: operation];
    [destination release];
    [info release];
}

- (void) dragImage: (NSImage *) image
                at: (NSPoint) location
            offset: (NSSize) offset
             event: (NSEvent *) event
        pasteboard: (NSPasteboard *) pasteboard
            source: (id) source
         slideBack: (BOOL) slideBack
{
    if ([NSDraggingManager draggingManager] == nil) {
        [self _dragImageInProcess: image
                               at: location
                            event: event
                       pasteboard: pasteboard
                           source: source];
        return;
    }
    [[NSDraggingManager draggingManager] dragImage: image
                                                at: location
                                            offset: offset
                                             event: event
                                        pasteboard: pasteboard
                                            source: source
                                         slideBack: slideBack];
}

- validRequestorForSendType: (NSString *) sendType
                 returnType: (NSString *) returnType
{
    NSUnimplementedMethod();
    return nil;
}

- (void) update {
    [[self toolbar] _validateAutovalidatingItems];
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSWindowDidUpdateNotification
                          object: self];
}

- (void) makeKeyAndOrderFront: (id) sender {
    if ([self isMiniaturized]) {
        [_platformWindow deminiaturize];
    }

    // Order window before making it key, per docs and behavior/

    [self orderWindow: NSWindowAbove relativeTo: 0];

    if ([self canBecomeKeyWindow]) {
        [self makeKeyWindow];
    }
    if ([self canBecomeMainWindow]) {
        [self makeMainWindow];
    }
}

- (void) setIsVisible: (BOOL) visible {
    if ([windowPresenter presentsWindow: self]) {
        [self _orderForWindowPresenter: visible ? NSWindowAbove : NSWindowOut sheetParent: [self sheetParent]];
        return;
    }
    if (NS_EXTRA(NSWindow, self)->_isVisible == visible) {
        return;
    }
    [self _willOrderOnScreen: visible];
    NSArray *appearance = [self _willChangeViewAppearanceForVisible: visible];
    NS_EXTRA(NSWindow, self)->_isVisible = visible;
    if (visible) {
        [[self _platformWindow] showWindowWithoutActivation];
    } else {
        [[self _platformWindow] hideWindow];
    }
    [self _updateOcclusionState];
    [NSViewController _didPerformAppearanceTransitions: appearance];
}

- (void) orderFront: (id) sender {
    [self orderWindow: NSWindowAbove relativeTo: 0];
}

- (void) orderBack: (id) sender {
    [self orderWindow: NSWindowBelow relativeTo: 0];
}

- (void) orderOut: (id) sender {
    [self orderWindow: NSWindowOut relativeTo: 0];
}

// QUIRK: a hidden close button counts for -performClose: and its menu item, a disabled one does not. Documented is only
// that a window without a close button beeps. Evidence: black-box observation on macOS 26.7.3 (tier 2), for windows and
// panels. Test: appkit-window-perform-close.m
- (BOOL) _hasEnabledCloseButton {
    const NSWindowStyleMask needed = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
    return ([self styleMask] & needed) == needed && [[self standardWindowButton: NSWindowCloseButton] isEnabled];
}

- (void) performClose: (id) sender {
    if (![self _hasEnabledCloseButton]) {
        NSBeep();
        return;
    }
    [self _askToCloseByUser];
}

- (id) handleCloseScriptCommand: (NSScriptCommand *) command {
    id document = [[self windowController] document];
    if ([document respondsToSelector: _cmd])
        return [document performSelector: _cmd withObject: command];
    if (document == nil && [self _allowsCloseByUser])
        [self close];
    else
        [command setScriptErrorNumber: errAEEventNotHandled];
    return nil;
}

- (id) handlePrintScriptCommand: (NSScriptCommand *) command {
    id document = [[self windowController] document];
    if ([document respondsToSelector: _cmd])
        return [document performSelector: _cmd withObject: command];
    // There is no scriptable print target for a window without a document.
    [command setScriptErrorNumber: errAEEventNotHandled];
    return nil;
}

- (id) handleSaveScriptCommand: (NSScriptCommand *) command {
    id document = [[self windowController] document];
    if ([document respondsToSelector: _cmd])
        return [document performSelector: _cmd withObject: command];
    [command setScriptErrorNumber: errAEEventNotHandled];
    return nil;
}

// QUIRK: -_close: is the action of a window's own close button, also sent by applications that draw their own close
// widget. It asks the delegate and closes like -performClose:, but does not go through -performClose: and needs no
// closable style. Evidence: black-box observation on macOS 26.7.3 (tier 2): the close button's action, and sending the
// selector to a panel with and without the closable style and to a subclass overriding -performClose:.
// Test: appkit-window-close-widget-action.m
- (void) _close: (id) sender {
    [self _askToCloseByUser];
}

- (BOOL) _allowsCloseByUser {
    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(windowShouldClose:)]) {
        if (![delegate windowShouldClose: self]) {
            return NO;
        }
    } else if ([self respondsToSelector: @selector(windowShouldClose:)]) {
        if (![(id<NSWindowDelegate>) self windowShouldClose: self]) {
            return NO;
        }
    }
    return YES;
}

- (void) _askToCloseByUser {
    if (![self _allowsCloseByUser])
        return;

    NSWindowController *wc = [self windowController];
    NSDocument *document = [wc document];
    if (document) {
        [document shouldCloseWindowController: wc
                                     delegate: self
                          shouldCloseSelector: @selector(_document:
                                                       shouldClose:contextInfo:)
                                  contextInfo: NULL];
    } else {
        // Clicking the close button on a Window generates a performClose:, in a
        // non-modal case we just close the window. If the window is a modal
        // window, we abort the session, but do not close the window. So far it
        // looks like we should not close the window too.
        if ([NSApp modalWindow] == self) {
            [NSApp abortModal];
        } else {
            [self _closeOnBehalfOfUser];
        }
    }
}

- (void) _document: (NSDocument *) document
        shouldClose: (BOOL) shouldClose
        contextInfo: (void *) context
{
    // Callback used by performClose:
    if (shouldClose) {
        [self _closeOnBehalfOfUser];
    }
}

// Closes the window as a result of the user asking for it (the close button,
// the window manager's close request, the Close menu item), as opposed to the
// application closing it by itself. NSApplication tells the two apart when it
// decides whether closing the last window should end the application.
- (void) _closeOnBehalfOfUser {
    NS_EXTRA(NSWindow, self)->_closingByUser = YES;
    [self close];
    NS_EXTRA(NSWindow, self)->_closingByUser = NO;
}

- (BOOL) _isClosingByUser {
    return NS_EXTRA(NSWindow, self)->_closingByUser;
}

- (void) performMiniaturize: (id) sender {
    [self miniaturize: sender];
}

- (void) performZoom: (id) sender {
    [self zoom: sender];
}

- (NSRect) zoomedFrame {
    NSScreen *screen = [self screen];
    NSRect zoomedFrame = [screen visibleFrame];

    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector
                   (windowWillUseStandardFrame:defaultFrame:)]) {
        zoomedFrame = [delegate windowWillUseStandardFrame: self
                                               defaultFrame: zoomedFrame];
    } else if ([self respondsToSelector: @selector
                       (windowWillUseStandardFrame:defaultFrame:)]) {
        zoomedFrame = [(id<NSWindowDelegate>) self
                windowWillUseStandardFrame: self
                              defaultFrame: zoomedFrame];
    }
    // zoomedFrame = [self constrainFrameRect: zoomedFrame toScreen: screen];

    return zoomedFrame;
}

- (void) zoom: (id) sender {
    NSRect zoomedFrame = [self zoomedFrame];
    if (NSEqualRects(_frame, zoomedFrame)) {
        zoomedFrame = NS_EXTRA(NSWindow, self)->_savedFrame;
    }

    // Make sure we obey our minimums.
    NSSize minSize = [self minSize];
    if (NSWidth(zoomedFrame) < minSize.width) {
        zoomedFrame.size.width = minSize.width;
    }
    if (NSHeight(zoomedFrame) < minSize.height) {
        zoomedFrame.size.height = minSize.height;
    }

    BOOL shouldZoom = YES;
    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(windowShouldZoom:toFrame:)]) {
        shouldZoom = [delegate windowShouldZoom: self toFrame: zoomedFrame];
    } else if ([self respondsToSelector: @selector(windowShouldZoom:
                                                            toFrame:)]) {
        shouldZoom =
                [(id<NSWindowDelegate>) self windowShouldZoom: self
                                                      toFrame: zoomedFrame];
    }

    if (shouldZoom) {
        NS_EXTRA(NSWindow, self)->_savedFrame = [self frame];
        [self setFrame: zoomedFrame display: YES];
    }
}

- (void) platformWindowShouldZoom: (CGWindow *) window {
    [self zoom: nil];
}

- (void) miniaturize: (id) sender {
    if (![self isMiniaturized]) {
        [self postNotificationName: NSWindowWillMiniaturizeNotification];
    }
    [[self _platformWindow] miniaturize];
}

- (void) deminiaturize: (id) sender {
    [[self _platformWindow] deminiaturize];
}

// Private setter that applications call to change the miniaturized state. On
// macOS 26 it behaves like -miniaturize: / -deminiaturize: (the state changes
// asynchronously and the Will/Did notifications are posted); setting the
// state a window already has does nothing.
- (void) setIsMiniaturized: (BOOL) miniaturized {
    if (miniaturized == [self isMiniaturized]) {
        return;
    }
    if (miniaturized) {
        [self miniaturize: nil];
    } else {
        [self deminiaturize: nil];
    }
}

- (void) print: (id) sender {
    [_backgroundView print: sender];
}

// Full screen is a transition the window system has to confirm: the style mask
// gains NSWindowStyleMaskFullScreen when the request is made and the Did
// notification follows the platform window's confirmation, once the window has
// its new size (a window system may confirm before it resizes). A window the system
// does not put into (or take out of) full screen reports the failure to the
// delegate and returns to its previous state.
enum {
    FullScreenIdle,
    FullScreenEntering,
    FullScreenExiting,
};

// How long the window system has to confirm a full screen change.
static const NSTimeInterval FullScreenConfirmationTimeout = 3.0;

// QUIRK: when a window enters or leaves native full screen, AppKit itself sends
// -update to the NSOpenGLContexts attached to views of that window, once the
// window has its new size, so their drawables follow the views (they are not
// resized by a plain window resize, which sends no -update). Not documented.
// Evidence (tier 2, black-box): macOS 10.14.4 x86_64 sends -update to such a
// context (seen by overriding -update) twice on entering and once on leaving
// full screen, and the drawable follows; macOS 26.7.3 x86_64 sends none and
// the drawable stays at its old size. Followed per the widest-(older)-version
// policy. A window resize alone gets no update on either.
// Test: tests/nsopenglcontext-fullscreen-update.m
// (test_quirk_fullscreen_transition_sends_update, mode "follow"; "resize" is
// the control).
//
// The update has to follow the size change of the window, which a window
// system reports before or after it confirms the full screen state: it is sent
// at each size change of the transition, and when the confirmation came first
// at the size change that follows it (or, when the window does not change
// size, once the confirmation has been handled).
- (void) _updateOpenGLContextsForFullScreenChange {
    [NSOpenGLContext _updateContextsAttachedToWindow: self];
}

// The Did notification of a confirmed change, held until the window has its new size
- (void) _postPendingFullScreenNotification {
    NSNotificationName name = NS_EXTRA(NSWindow, self)->_fullScreenNotificationPending;
    NS_EXTRA(NSWindow, self)->_fullScreenNotificationPending = nil;
    if (name != nil)
        [self postNotificationName: name];
}

- (void) _fullScreenChangeConfirmed: (NSNotificationName) didNotification {
    NS_EXTRA(NSWindow, self)->_fullScreenNotificationPending = didNotification;
    if (NS_EXTRA(NSWindow, self)->_fullScreenSized) {
        [self _updateOpenGLContextsForFullScreenChange];
        [self _postPendingFullScreenNotification];
        return;
    }
    NS_EXTRA(NSWindow, self)->_fullScreenUpdatePending = YES;
    [self performSelector: @selector(_fullScreenSettled)
               withObject: nil
               afterDelay: 0
                  inModes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}

- (void) _fullScreenSettled {
    if (!NS_EXTRA(NSWindow, self)->_fullScreenUpdatePending)
        return;
    NS_EXTRA(NSWindow, self)->_fullScreenUpdatePending = NO;
    [self _updateOpenGLContextsForFullScreenChange];
    [self _postPendingFullScreenNotification];
}

- (void) toggleFullScreen: (id) sender {
    if (NS_EXTRA(NSWindow, self)->_fullScreenTransition != FullScreenIdle)
        return;

    BOOL entering = !(NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskFullScreen);

    NS_EXTRA(NSWindow, self)->_fullScreenTransition = entering ? FullScreenEntering : FullScreenExiting;
    NS_EXTRA(NSWindow, self)->_fullScreenTransitionGeneration++;
    NS_EXTRA(NSWindow, self)->_fullScreenSized = NO;
    NS_EXTRA(NSWindow, self)->_fullScreenUpdatePending = NO;
    [self _postPendingFullScreenNotification]; // the previous change's, if its size never came
    [self postNotificationName: entering ? NSWindowWillEnterFullScreenNotification
                                         : NSWindowWillExitFullScreenNotification];

    NSWindowStyleMask mask = NS_EXTRA(NSWindow, self)->_styleMask;
    if (entering)
        mask |= NSWindowStyleMaskFullScreen;
    else
        mask &= ~NSWindowStyleMaskFullScreen;
    [self setStyleMask: mask];

    // The window system may already be in the requested state.
    if ([_platformWindow respondsToSelector: @selector(isFullScreen)] &&
        [(id<NSWindowPlatformWindowQueries>) _platformWindow isFullScreen] == entering) {
        [self platformWindow: _platformWindow didChangeFullScreen: entering];
        return;
    }

    // Without a mapped window there is nobody to confirm: fail without waiting.
    NSTimeInterval wait = [self isVisible] ? FullScreenConfirmationTimeout : 0;
    [self performSelector: @selector(_fullScreenTransitionTimedOut:)
               withObject: [NSNumber numberWithUnsignedInteger: (NS_EXTRA(NSWindow, self)->_fullScreenTransitionGeneration)]
               afterDelay: wait
                  inModes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}

- (void) _finishFullScreenTransition {
    [NSObject cancelPreviousPerformRequestsWithTarget: self
                                             selector: @selector(_fullScreenTransitionTimedOut:)
                                               object: [NSNumber numberWithUnsignedInteger: (NS_EXTRA(NSWindow, self)->_fullScreenTransitionGeneration)]];
    NS_EXTRA(NSWindow, self)->_fullScreenTransition = FullScreenIdle;
}

- (void) _fullScreenTransitionTimedOut: (NSNumber *) generation {
    if ([generation unsignedIntegerValue] != NS_EXTRA(NSWindow, self)->_fullScreenTransitionGeneration)
        return;

    NSInteger transition = NS_EXTRA(NSWindow, self)->_fullScreenTransition;
    if (transition == FullScreenIdle)
        return;
    NS_EXTRA(NSWindow, self)->_fullScreenTransition = FullScreenIdle;

    // Return to the state before the request.
    NSWindowStyleMask mask = NS_EXTRA(NSWindow, self)->_styleMask;
    if (transition == FullScreenEntering)
        mask &= ~NSWindowStyleMaskFullScreen;
    else
        mask |= NSWindowStyleMaskFullScreen;
    [self setStyleMask: mask];

    SEL failure = transition == FullScreenEntering ? @selector(windowDidFailToEnterFullScreen:)
                                                   : @selector(windowDidFailToExitFullScreen:);
    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: failure])
        [delegate performSelector: failure withObject: self];
}

// The window system reports whether the window is shown fullscreen now.
- (void) platformWindow: (CGWindow *) window didChangeFullScreen: (BOOL) fullScreen {
    NSInteger transition = NS_EXTRA(NSWindow, self)->_fullScreenTransition;

    if (transition == FullScreenEntering && fullScreen) {
        [self _finishFullScreenTransition];
        [self _fullScreenChangeConfirmed: NSWindowDidEnterFullScreenNotification];
    } else if (transition == FullScreenExiting && !fullScreen) {
        [self _finishFullScreenTransition];
        [self _fullScreenChangeConfirmed: NSWindowDidExitFullScreenNotification];
    } else if (transition == FullScreenIdle && !fullScreen &&
               (NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskFullScreen)) {
        // The window system took the window out of full screen on its own.
        [self _postPendingFullScreenNotification];
        NS_EXTRA(NSWindow, self)->_fullScreenTransition = FullScreenExiting;
        [self postNotificationName: NSWindowWillExitFullScreenNotification];
        [self setStyleMask: NS_EXTRA(NSWindow, self)->_styleMask & ~NSWindowStyleMaskFullScreen];
        NS_EXTRA(NSWindow, self)->_fullScreenTransition = FullScreenIdle;
        NS_EXTRA(NSWindow, self)->_fullScreenSized = NO;
        [self _fullScreenChangeConfirmed: NSWindowDidExitFullScreenNotification];
    } else if (transition == FullScreenIdle && fullScreen &&
               (NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskTitled) &&
               !(NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskFullScreen)) {
        // The window system put a titled window into full screen on its own (exclude
        // borderless windows promoted by backend fullscreen policies).
        [self _postPendingFullScreenNotification];
        NS_EXTRA(NSWindow, self)->_fullScreenTransition = FullScreenEntering;
        [self postNotificationName: NSWindowWillEnterFullScreenNotification];
        [self setStyleMask: NS_EXTRA(NSWindow, self)->_styleMask | NSWindowStyleMaskFullScreen];
        NS_EXTRA(NSWindow, self)->_fullScreenTransition = FullScreenIdle;
        NS_EXTRA(NSWindow, self)->_fullScreenSized = NO;
        [self _fullScreenChangeConfirmed: NSWindowDidEnterFullScreenNotification];
        NSSize clampedSize = NS_EXTRA(NSWindow, self)->_clampedPlatformFrameSize;
        if (!NSEqualSizes(clampedSize, NSZeroSize) &&
            window != nil && [window respondsToSelector: @selector(frame)]) {
            NSRect platformFrame = [window frame];
            if (NSEqualSizes(platformFrame.size, clampedSize) &&
                !NSEqualSizes(platformFrame.size, _frame.size)) {
                [self platformWindow: window
                        frameChanged: platformFrame
                             didSize: YES];
            }
        }
    }
}

// The sender's title is the application's to set (macOS leaves it as it is)
- (void) toggleToolbarShown: (id) sender {
    [_toolbar setVisible: ![_toolbar isVisible]];
}

- (void) runToolbarCustomizationPalette: (id) sender {
    [_toolbar runCustomizationPalette: sender];
}

- (void) keyDown: (NSEvent *) event {
    if ([self performKeyEquivalent: event])
        return;
    // A window that is its own first responder passes a key it does not handle along the responder chain
    // (an application can put its own responder after the window), the window controller included: a controller
    // that implements -keyDown: gets the key (observed on macOS 26.7.3 and Mac OS X 10.14.4). One that does not
    // would only pass it on, so it is skipped, and a window whose chain ends there interprets the key itself
    // (Tab moves along the key view loop) as a window without a next responder does.
    NSResponder *next = [self nextResponder];
    if (next != nil && next == (NSResponder *) [self windowController] &&
        [next methodForSelector: @selector(keyDown:)] == [NSResponder instanceMethodForSelector: @selector(keyDown:)])
        next = [next nextResponder];
    if (next != nil)
        [next keyDown: event];
    else
        [self interpretKeyEvents: [NSArray arrayWithObject: event]];
}

- (void) doCommandBySelector: (SEL) selector {
    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: selector]) {
        [delegate performSelector: selector withObject: nil];
    } else {
        [super doCommandBySelector: selector];
    }
}

// Declared on NSResponder, so a subclass handling Escape may call super. Only the window answers it, so a view in
// front of the window still passes the action up to the window, whose -doCommandBySelector: asks the delegate first.
// QUIRK: NSWindow implements -cancelOperation: (NSResponder, NSView and NSApplication do not), and the window's own
// implementation hands the action to neither its delegate nor its next responder: Escape interpreted in a view or the
// window reaches a delegate that implements the action, never the window's next responder, and a direct call or
// tryToPerform: of the action reaches neither. Black-box observation on macOS 26.7.3 and 10.14.4 (tier 2).
// Test: tests/appkit-responder-cancel-operation.m
// QUIRK: it clicks the button that has the Escape key as its key equivalent, so Escape also cancels a dialog while a text field has
// the focus. Undocumented; black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-modal-escape.m
- (void) cancelOperation: (id) sender {
    [self _clickCancelButton];
}

- (BOOL) _clickCancelButton {
    // The button can send -cancelOperation: itself.
    if (NS_EXTRA(NSWindow, self)->_cancelsWithButton)
        return YES;
    [[self retain] autorelease];
    NS_EXTRA(NSWindow, self)->_cancelsWithButton = YES;
    @try {
        return [self performKeyEquivalent: [NSEvent keyEventWithType: NSKeyDown
                                                     location: NSZeroPoint
                                                modifierFlags: 0
                                                    timestamp: [NSDate timeIntervalSinceReferenceDate]
                                                 windowNumber: [self windowNumber]
                                                      context: nil
                                                   characters: @"\e"
                                  charactersIgnoringModifiers: @"\e"
                                                    isARepeat: NO
                                                      keyCode: 53]];
    } @finally {
        NS_EXTRA(NSWindow, self)->_cancelsWithButton = NO;
    }
}

- (void) insertTab: (id) sender {
    [self selectNextKeyView: nil];
}

- (void) insertBacktab: (id) sender {
    [self selectPreviousKeyView: nil];
}

- (void) insertNewline: (id) sender {
    // A hidden default button is not reached by Return (black-box observation on macOS 10.14.4).
    // Test: tests/appkit-alert-empty-button-title.m
    if (_defaultButtonCell != nil && !NS_EXTRA(NSWindow, self)->_defaultButtonCellKeyEquivalentDisabled &&
        ![[_defaultButtonCell controlView] isHiddenOrHasHiddenAncestor])
        [(NSControl *) [_defaultButtonCell controlView] performClick: nil];
}

// YES while the window is hidden only because the application was
// deactivated; it is still open. One taken off screen since then is not.
- (BOOL) _isHiddenForDeactivation {
    return NS_EXTRA(NSWindow, self)->_hiddenForDeactivate && [self isVisible];
}

- (void) _showForActivation {
    if ([self _isHiddenForDeactivation])
        [[self _platformWindow] showWindowForAppActivation: _frame];
    NS_EXTRA(NSWindow, self)->_hiddenForDeactivate = NO;
}

- (void) _hideForDeactivation {
    if ([self hidesOnDeactivate] && [self isVisible] &&
        ![self isMiniaturized]) {
        NS_EXTRA(NSWindow, self)->_hiddenForDeactivate = YES;
        [[self _platformWindow] hideWindowForAppDeactivation: _frame];
    }
}

- (void) _forcedHideForDeactivation {
    if ([self isVisible]) {
        NS_EXTRA(NSWindow, self)->_hiddenForDeactivate = YES;
        // _hiddenKeyWindow=[self isKeyWindow];
        [[self _platformWindow] hideWindowForAppDeactivation: _frame];
    }
}

- (BOOL) performKeyEquivalent: (NSEvent *) event {
    return [_backgroundView performKeyEquivalent: event];
}

#if 0
- (void) keyDown: (NSEvent *) event {
    if (![self performKeyEquivalent: event]) {
        NSString *characters = [event charactersIgnoringModifiers];

        if ([characters isEqualToString: @" "]) {
            [[self _currentFirstResponder] tryToPerform: @selector(performClick:) with: nil];
        } else if ([characters isEqualToString: @"\t"]) {
            if ([event modifierFlags] & NSShiftKeyMask) {
                [self selectPreviousKeyView: nil];
            } else {
                [self selectNextKeyView:nil];
            }
        }
    }
}
#endif

- (void) _resizeWithOldMenuViewSize: (NSSize) oldSize {
    NSSize backSize = [_backgroundView frame].size;
    NSSize newSize = [NS_EXTRA(NSWindow, self)->_menuView frame].size;
    if ([NS_EXTRA(NSWindow, self)->_menuView isHidden]) {
        newSize.height = 0;
    }

    backSize.height += newSize.height - oldSize.height;
    [_backgroundView setAutoresizesSubviews: NO];
    [_backgroundView setFrameSize: backSize];
    [_backgroundView setAutoresizesSubviews: YES];

    NSRect frame = [self frame];
    frame.size.height += newSize.height - oldSize.height;
    // No display because setMenu: is called before awakeFromNib.
    [self setFrame: frame display: NO];
    // Do we even need this?
    [_backgroundView setNeedsDisplay: YES];
}

- (void) _hideMenuViewIfNeeded {
    if ([self hasMainMenu] && NS_EXTRA(NSWindow, self)->_menuView != nil && ![NS_EXTRA(NSWindow, self)->_menuView isHidden]) {
        [NS_EXTRA(NSWindow, self)->_menuView setHidden: YES];
        [self _resizeWithOldMenuViewSize: [NS_EXTRA(NSWindow, self)->_menuView frame].size];
    }
}

// A window in full screen has no menu strip, and the content fills the frame (the screen's frame); the strip comes
// back when the window leaves full screen. Unlike -_hideMenuViewIfNeeded this does not resize the window: the
// window system decides the frame of a full screen window.
- (void) _updateMenuViewForFullScreen {
    NSView *menuView = NS_EXTRA(NSWindow, self)->_menuView;

    if (menuView == nil)
        return;
    if (NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskFullScreen) {
        if (![menuView isHidden]) {
            [menuView setHidden: YES];
            NS_EXTRA(NSWindow, self)->_menuViewHiddenForFullScreen = YES;
        }
    } else if (NS_EXTRA(NSWindow, self)->_menuViewHiddenForFullScreen) {
        NS_EXTRA(NSWindow, self)->_menuViewHiddenForFullScreen = NO;
        if ([self hasMainMenu])
            [menuView setHidden: NO];
        else
            NS_EXTRA(NSWindow, self)->_menuViewHiddenForInvisibleTitlebar = YES;
    }
}

// The strip is taken out of a window that has no room for it (see -hasMainMenu: a style without a title bar, or,
// with the menu shown elsewhere too, no title bar of its own or a full-size content view) and put back when it has.
// The frame shrinks or grows by the strip's height, keeping its origin, so that it stays the frame of the same
// content. A window in full screen is left to -_updateMenuViewForFullScreen.
- (void) _updateMenuViewForInvisibleTitlebar {
    NSView *menuView = NS_EXTRA(NSWindow, self)->_menuView;
    NSUInteger styleMask = NS_EXTRA(NSWindow, self)->_styleMask;

    if (menuView == nil || (styleMask & NSWindowStyleMaskFullScreen))
        return;

    if (![self hasMainMenu]) {
        if (![menuView isHidden]) {
            NSSize oldSize = [menuView frame].size;

            [menuView setHidden: YES];
            NS_EXTRA(NSWindow, self)->_menuViewHiddenForInvisibleTitlebar = YES;
            [self _resizeWithOldMenuViewSize: oldSize];
        }
    } else if (NS_EXTRA(NSWindow, self)->_menuViewHiddenForInvisibleTitlebar || [menuView isHidden]) {
        NS_EXTRA(NSWindow, self)->_menuViewHiddenForInvisibleTitlebar = NO;
        [menuView setHidden: NO];
        [self _resizeWithOldMenuViewSize: NSZeroSize];
    }
    [self _contentLayoutRectMayHaveChanged];
    // With the strip in the main window only, whether the window can carry it may have changed (a menu to show, room
    // for it), and the strip goes where it belongs now
    [NSWindow _updateMainWindowMenuStrips];
}

- (void) _showMenuViewIfNeeded {
    if ([self hasMainMenu] && NS_EXTRA(NSWindow, self)->_menuView != nil && [NS_EXTRA(NSWindow, self)->_menuView isHidden]) {
        [NS_EXTRA(NSWindow, self)->_menuView setHidden: NO];
        [self _resizeWithOldMenuViewSize: NSZeroSize];
    }
}

- (void) setMenu: (NSMenu *) menu {
    [menu retain];
    [NS_EXTRA(NSWindow, self)->_menu release];
    NS_EXTRA(NSWindow, self)->_menu = menu;

    if (NS_EXTRA(NSWindow, self)->_menuView != nil) {
        [NS_EXTRA(NSWindow, self)->_menuView setMenu: menu];
        // The strip appears with the first item and goes with the last one.
        [self _updateMenuViewForInvisibleTitlebar];
    }
}

- (NSMenu *) menu {
    return NS_EXTRA(NSWindow, self)->_menu;
}

// Whether the window system has been asked to give this window the input focus (it was made key and shown) and
// has not answered yet.
- (BOOL) _awaitsPlatformActivation {
    id<NSWindowPlatformWindowQueries> platform = [self _platformWindow];

    return [platform respondsToSelector: @selector(awaitsActivation)] && [platform awaitsActivation];
}

- (BOOL) _isActive {
    return NS_EXTRA(NSWindow, self)->_isActive;
}

- (void) _clearActiveForDeactivation {
    NS_EXTRA(NSWindow, self)->_isActive = NO;
}

- (BOOL) _isPopoverWindow {
    return NO;
}

- (BOOL) _isNonactivatingPanel {
    if (!(NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskNonactivatingPanel) || ![self isKindOfClass: [NSPanel class]])
        return NO;
    if ([[NSDisplay currentDisplay] respondsToSelector: @selector(panelsTakeKeyboardWithoutActivating)])
        return YES;
    id platform = [self _platformWindow];
    return [platform respondsToSelector: @selector(takesKeyboardWithoutActivating)] && [platform takesKeyboardWithoutActivating];
}

// QUIRK: sent to Xcode's workspace window while it is shown. The selector names came from runtime observation and the
// meanings are inferred from the names; no vendor code was read. The full screen presentation options are kept as set
// (zero by default); the other three are accepted and ignored because Darling has no full height sidebars, content
// separators or titlebar accessory layout to configure.
- (NSApplicationPresentationOptions) _fullScreenPresentationOptions {
    return NS_EXTRA(NSWindow, self)->_fullScreenPresentationOptions;
}

- (void) _setFullScreenPresentationOptions: (NSApplicationPresentationOptions) options {
    NS_EXTRA(NSWindow, self)->_fullScreenPresentationOptions = options;
}

- (void) _setTabbedFullHeightSidebarsAreIndependent: (BOOL) independent {
}

// QUIRK: sent by Xcode 26.3 to its windows (previously an unrecognized selector). The semantics are inferred from the
// selector names and observed calls; no vendor code was read. The direction is stored in the slot the public
// -keyViewSelectionDirection reads, the restoration flag is only stored, and the display preference of
// -_setFrameFromString:preferActiveDisplay: is ignored because the frame string is applied as given.
// Test: tests/appkit-window-private-setters.m
- (void) _setKeyViewSelectionDirection: (NSSelectionDirection) direction {
    NS_EXTRA(NSWindow, self)->_keyViewSelectionDirection = direction;
}

- (BOOL) _isPerformingRestoration {
    return NS_EXTRA(NSWindow, self)->_isPerformingRestoration;
}

- (void) _setIsPerformingRestoration: (BOOL) performing {
    NS_EXTRA(NSWindow, self)->_isPerformingRestoration = performing;
}

- (void) _setFrameFromString: (NSString *) value preferActiveDisplay: (BOOL) preferActive {
    [self setFrameFromString: value];
}

- (void) setShowsContentSeparator: (BOOL) shows forEdge: (NSRectEdge) edge {
}

- (void) setPrefersFullWidthTitlebarWhenAccessoriesVisible: (BOOL) prefers {
}

// Private AppKit selector (not in public headers; default not verified on macOS; stored only).
// Test: tests/appkit-window-titlebar-vc-appearance.m
- (BOOL) titlebarHandlesDoubleClickWhenTransparent {
    return NS_EXTRA(NSWindow, self)->_titlebarHandlesDoubleClickWhenTransparent;
}

- (void) setTitlebarHandlesDoubleClickWhenTransparent: (BOOL) handles {
    NS_EXTRA(NSWindow, self)->_titlebarHandlesDoubleClickWhenTransparent = handles != NO;
}

// SPI. GUESS: private AppKit selectors (not in public headers; defaults not verified on macOS; stored only).
// Test: tests/appkit-window-titlebar-height-and-button-offset.m
- (CGFloat) titlebarHeight {
    return NS_EXTRA(NSWindow, self)->_titlebarHeight;
}

- (void) setTitlebarHeight: (CGFloat) height {
    NS_EXTRA(NSWindow, self)->_titlebarHeight = height;
}

- (NSPoint) standardWindowButtonGroupOffset {
    return NS_EXTRA(NSWindow, self)->_standardWindowButtonGroupOffset;
}

- (void) setStandardWindowButtonGroupOffset: (NSPoint) offset {
    NS_EXTRA(NSWindow, self)->_standardWindowButtonGroupOffset = offset;
}

// QUIRK: the three appearance queries below are private AppKit selectors that SwiftUI's NSHostingView sends while it
// infers its environment. They are not in the public headers; their answers were read from macOS 26.7.3 (black-box
// observation, evidence tier 2) over these window states: key and main; key only (a panel, a window made key
// beside the main one); main only (the owner of a sheet, a window made main with makeMainWindow while another is
// key); a sheet and its owner; a child window and its parent; unrelated windows; hidden windows. A window that is
// key counts as key, a window that is main but not key counts as main, and a window is active when it is either.
// Sheets, child windows and parents get no appearance from their relatives: only the window's own main and key
// state matters. Not observed: an inactive application. Test: tests/appkit-window-active-appearance.m
- (BOOL) _hasActiveAppearanceIgnoringKeyFocus {
    return [self isMainWindow] || [self isKeyWindow];
}

- (BOOL) hasMainAppearance {
    return [self isMainWindow] && ![self isKeyWindow];
}

- (BOOL) hasKeyAppearance {
    return [self isKeyWindow];
}

// QUIRK: private selector sent by SwiftUI's NSHostingView; no header or documentation. It answered NO in every window
// state probed on macOS 26.7.3 (key, main, panel, sheet, child window, borderless, hidden; black-box observation,
// evidence tier 2). NO also keeps the documented behavior: -acceptsFirstResponder decides.
// Test: tests/appkit-window-active-appearance.m
- (BOOL) _allowsAnyValidResponder {
    return NO;
}

// QUIRK: private selector sent by SwiftUI's NSHostingView; no header or documentation. NO in every window state probed
// on macOS 26.7.3 (black-box observation, evidence tier 2); Darling has no window sharing.
// Test: tests/appkit-window-shows-sharing-titlebar-button.m
- (BOOL) showsWindowSharingTitlebarButton {
    return NO;
}

- (void) _setVisible: (BOOL) visible {
    NSArray *appearance = [self _willChangeViewAppearanceForVisible: visible];
    NS_EXTRA(NSWindow, self)->_isVisible = visible;
    [self _updateOcclusionState];
    [NSViewController _didPerformAppearanceTransitions: appearance];
}

- (BOOL) _isShownForViewAppearance {
    return NS_EXTRA(NSWindow, self)->_isVisible && ![self isMiniaturized];
}

// The view controllers of the window's views hear -viewWillAppear or
// -viewWillDisappear before the window is shown or hidden, and the matching
// -viewDid... call after, which the caller sends with
// +[NSViewController _didPerformAppearanceTransitions:].
- (NSArray *) _willChangeViewAppearanceForVisible: (BOOL) visible {
    NSArray *appearance = [NSViewController _appearanceTransitionsUnder: _backgroundView
                                                                 window: self
                                                          windowVisible: visible
                                                          rootSuperview: nil
                                                          useRootHidden: NO
                                                             rootHidden: NO];
    [NSViewController _willPerformAppearanceTransitions: appearance];
    return appearance;
}

// Ordering a hidden window in, or a visible one out, is announced before the
// window changes, with the window as the object and no user info; ordering a
// window where it already is announces nothing (observed on macOS 26.7.3 and
// Mac OS X 10.14.4, test appkit-window-will-order-notifications.m).
- (void) _willOrderOnScreen: (BOOL) visible {
    if (NS_EXTRA(NSWindow, self)->_isVisible == visible)
        return;
    [self postNotificationName: visible ? NSWindowWillOrderOnScreenNotification
                                        : NSWindowWillOrderOffScreenNotification];
}

// Called wherever something -occlusionState depends on may have changed: posts the notification
// when the state differs from the one last reported.
- (void) _updateOcclusionState {
    NSWindowOcclusionState state = [self occlusionState];
    if (state == NS_EXTRA(NSWindow, self)->_occlusionState)
        return;
    NS_EXTRA(NSWindow, self)->_occlusionState = state;
    [self postNotificationName: NSWindowDidChangeOcclusionStateNotification];
    // The application is visible while any of its windows is.
    [NSApp _updateOcclusionState];
}

- (void) platformWindowOcclusionChanged: (CGWindow *) window {
    [self _updateOcclusionState];
}

// default NSDraggingDestination
- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>) sender {
    return NSDragOperationNone;
}

- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) sender {
    return [sender draggingSourceOperationMask];
}

- (void) draggingExited: (id<NSDraggingInfo>) sender {
    // do nothing
}

- (BOOL) prepareForDragOperation: (id<NSDraggingInfo>) sender {
    // Apple documents prepareForDragOperation: as optional; an absent implementation
    // is treated as accepting (prepared to receive data). Return YES by default.
    return YES;
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) sender {
    return NO;
}

- (void) concludeDragOperation: (id<NSDraggingInfo>) sender {
    // do nothing
}

- (NSArray *) _draggedTypes {
    return NS_EXTRA(NSWindow, self)->_draggedTypes;
}

- (void) _setSheetOrigin {
    NSWindow *sheet = [NS_EXTRA(NSWindow, self)->_sheetContext sheet];
    NSRect sheetFrame = [sheet frame];
    NSRect frame = [self frame];

    NSPoint origin;
    origin.y = frame.origin.y + (frame.size.height - sheetFrame.size.height);
    origin.x = frame.origin.x +
               floor((frame.size.width - sheetFrame.size.width) / 2);

    if ([self toolbar] != nil) {
        if (NS_EXTRA(NSWindow, self)->_menuView != nil)
            origin.y -= [NS_EXTRA(NSWindow, self)->_menuView frame].size.height;

        origin.y -= [[[self toolbar] _view] frame].size.height;

        // Depending on the final border types used on the toolbar and the
        // sheets, the sheet placement sometimes looks better with a little
        // "adjustment"....
        origin.y++;
    }

    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(window:willPositionSheet:usingRect:)]) {
        NSRect attachment = NSMakeRect(0, origin.y - NSMinY(frame) + NSHeight(sheetFrame), NSWidth(frame), 0);
        attachment = [delegate window: self willPositionSheet: sheet usingRect: attachment];
        origin.x = NSMinX(frame) + floor(NSMidX(attachment) - NSWidth(sheetFrame) / 2);
        origin.y = NSMinY(frame) + NSMaxY(attachment) - NSHeight(sheetFrame);
    }
    [sheet setFrameOrigin: origin];
}

- (void) _setSheetOriginAndFront {
    if (NS_EXTRA(NSWindow, self)->_sheetContext != nil) {
        [self _setSheetOrigin];
        [[NS_EXTRA(NSWindow, self)->_sheetContext sheet] orderFront: nil];
    }
}

- (void) _attachSheetContextOrderFrontAndAnimate:
        (NSSheetContext *) sheetContext
{
    NSWindow *sheet = [sheetContext sheet];

    [self postNotificationName: NSWindowWillBeginSheetNotification];

    if ([sheet styleMask] != NSDocModalWindowMask)
        [sheet setStyleMask: NSDocModalWindowMask];

    [NS_EXTRA(NSWindow, self)->_sheetContext autorelease];
    NS_EXTRA(NSWindow, self)->_sheetContext = [sheetContext retain];

    if ([windowPresenter presentsWindow: sheet]) {
        [sheet _orderForWindowPresenter: NSWindowAbove sheetParent: self];
        return;
    }

    [(NSThemeFrame *) [sheet _backgroundView]
            setWindowBorderType: NSWindowSheetBorderType];

    [self _setSheetOrigin];
    NSSize initialSheetSize = [sheet frame].size;

    NSArray *sheetAppearance = [sheet _willChangeViewAppearanceForVisible: YES];
    NS_EXTRA(NSWindow, sheet)->_isVisible = YES;
    [sheet _updateOcclusionState];
    [NSViewController _didPerformAppearanceTransitions: sheetAppearance];
    [sheet display];
    if (!NSEqualSizes([sheet frame].size, initialSheetSize))
        [self _setSheetOrigin];
    NSRect sheetFrame = [sheet frame];
    [[sheet _platformWindow] sheetOrderFrontFromFrame: sheetFrame
                                         aboveWindow: [self _platformWindow]];
    [sheet makeKeyWindow];
}

- (void) _setSheetContext: (NSSheetContext *) sheetContext {
    [sheetContext retain];
    [NS_EXTRA(NSWindow, self)->_sheetContext release];
    NS_EXTRA(NSWindow, self)->_sheetContext = sheetContext;
}

- (NSSheetContext *) _sheetContext {
    return NS_EXTRA(NSWindow, self)->_sheetContext;
}

- (void) _detachSheetContextAnimateAndOrderOut {
    NSWindow *sheet = [[[NS_EXTRA(NSWindow, self)->_sheetContext sheet] retain] autorelease];
    if ([windowPresenter presentsWindow: sheet]) {
        [sheet _orderForWindowPresenter: NSWindowOut sheetParent: self];
        [NS_EXTRA(NSWindow, self)->_sheetContext release];
        NS_EXTRA(NSWindow, self)->_sheetContext = nil;
        [self postNotificationName: NSWindowDidEndSheetNotification];
        return;
    }
    NSRect sheetFrame = [sheet frame];
    sheetFrame.origin.y = NSMaxY(sheetFrame);
    sheetFrame.size.height = 0;

    NSArray *sheetAppearance = [sheet _willChangeViewAppearanceForVisible: NO];
    NS_EXTRA(NSWindow, sheet)->_isVisible = NO;
    [[sheet _platformWindow] sheetOrderOutToFrame: sheetFrame];
    [sheet _updateOcclusionState];
    [NSViewController _didPerformAppearanceTransitions: sheetAppearance];
    [(NSThemeFrame *) [sheet _backgroundView] setWindowBorderType: (NSWindowBorderType)NSNoBorder];

    [NS_EXTRA(NSWindow, self)->_sheetContext release];
    NS_EXTRA(NSWindow, self)->_sheetContext = nil;

    // The window the sheet was attached to has the keyboard again. Where it held the window system's focus for the sheet,
    // no focus change tells it.
    if ([sheet isKeyWindow])
        [self makeKeyWindow];

    [self postNotificationName: NSWindowDidEndSheetNotification];
    [NSPopover _windowWasOrderedOut: sheet];
}

- (void) _flashWindow {
    if ([self _isApplicationWindow])
        [[self _platformWindow] flashWindow];
}

- (void) platformWindowActivated: (CGWindow *) window
                 displayIfNeeded: (BOOL) displayIfNeeded
{
    [NSApp _windowWillBecomeActive: self];

    [self _setSheetOriginAndFront];
    [NS_EXTRA(NSWindow, self)->_childWindows
            makeObjectsPerformSelector: @selector(_parentWindowDidActivate:)
                            withObject: self];
    [NS_EXTRA(NSWindow, self)->_drawers makeObjectsPerformSelector: @selector(parentWindowDidActivate:)
                              withObject: self];

    NS_EXTRA(NSWindow, self)->_isActive = YES;
    [NSApp _updateSecureEventInput];
    // A key window that is fully transparent (alphaValue 0) has no focus of its own on a display
    // where the focus follows the visible windows; the focus arriving in another window of the
    // application must not take the key status away from it (ordering a window in does not make
    // it key). A window the application asked to make key (-makeKeyWindow,
    // -makeKeyAndOrderFront:, a modal session) does take it.
    id<NSWindowPlatformWindowQueries> platform = [self _platformWindow];
    BOOL requested = [platform respondsToSelector: @selector(takeKeyRequest)] &&
                     [platform takeKeyRequest];
    NSWindow *currentKey = [NSApp keyWindow];
    id<NSWindowPlatformWindowQueries> currentKeyPlatform = currentKey != self ? [currentKey _platformWindow] : nil;
    BOOL keyStays = !requested &&
                    [currentKeyPlatform respondsToSelector: @selector(isFullyTransparent)] &&
                    [currentKeyPlatform isFullyTransparent];
    // The window system gives the focus to a window that is clicked, also for a click on its strip. The menu then
    // belongs to the auxiliary window that is key, which stays key and main.
    BOOL forStrip = !requested && [self _menuStripLeavesKeyWithAuxiliary] && [self _pointerIsOnMenuStrip];
    keyStays = keyStays || forStrip;
    if ([self attachedSheet] != nil) {
        [[self attachedSheet] makeKeyWindow];
    } else if ([self canBecomeKeyWindow] && !keyStays) {
        [self becomeKeyWindow];
    }
    if ([self canBecomeMainWindow] && ![self isMainWindow] && !forStrip) {
        [self becomeMainWindow];
    } else if ([self isMainWindow]) {
        [self _menuStripWindowMadeMain];
    }

    [NS_EXTRA(NSWindow, self)->_menuView setNeedsDisplay: YES];
    // -makeKeyWindow gets here before it returns, so this does not draw either.
    if (displayIfNeeded) {
        [self _displayInNextRunLoopPassIfNeeded];
    }

    [NSApp _windowDidBecomeActive: self];
    [NSApp updateWindows];
}

- (void) platformWindowDeactivated: (CGWindow *) window
           checkForAppDeactivation: (BOOL) checkForAppDeactivation
{
    [NSApp _windowWillBecomeDeactive: self];

    [NS_EXTRA(NSWindow, self)->_childWindows
            makeObjectsPerformSelector: @selector(_parentWindowDidDeactivate:)
                            withObject: self];
    [NS_EXTRA(NSWindow, self)->_drawers makeObjectsPerformSelector: @selector(parentWindowDidDeactivate:)
                              withObject: self];

    NS_EXTRA(NSWindow, self)->_isActive = NO;
    [NSApp _updateSecureEventInput];

    // The keyboard went back to another application, and this one was not active: it has no key window now.
    if ([self _isNonactivatingPanel] && [self isKeyWindow] && ![NSApp isActive]) {
        [NSApp _setKeyWindow: nil];
        [self resignKeyWindow];
    }

    [NS_EXTRA(NSWindow, self)->_menuView setNeedsDisplay: YES];
    // Also reached from -makeKeyWindow of another window, for a window that may not have been drawn yet.
    [self _displayInNextRunLoopPassIfNeeded];

    if (checkForAppDeactivation)
        [NSApp performSelector: @selector(_checkForAppActivation)];

    [NSApp _windowDidBecomeDeactive: self];
    [NSApp updateWindows];
}

- (void) platformWindowDeminiaturized: (CGWindow *) window {
    // The window is shown again, so its views appear again.
    NSArray *appearance = [self _willChangeViewAppearanceForVisible: [self isVisible]];
    [NSViewController _didPerformAppearanceTransitions: appearance];
    [self _updatePlatformWindowTitle];
    if (NS_EXTRA(NSWindow, self)->_sheetContext != nil) {
        [[NS_EXTRA(NSWindow, self)->_sheetContext sheet] orderWindow: NSWindowAbove
                                relativeTo: [self windowNumber]];
    }
    [self postNotificationName: NSWindowDidDeminiaturizeNotification];
    [self _updateOcclusionState];
    [NSApp updateWindows];
}

- (void) platformWindowMiniaturized: (CGWindow *) window {
    NS_EXTRA(NSWindow, self)->_isActive = NO;

    // A miniaturized window shows none of its views.
    NSArray *appearance = [self _willChangeViewAppearanceForVisible: NO];
    [NSViewController _didPerformAppearanceTransitions: appearance];

    [self _updatePlatformWindowTitle];
    if (NS_EXTRA(NSWindow, self)->_sheetContext != nil) {
        [[NS_EXTRA(NSWindow, self)->_sheetContext sheet] orderWindow: NSWindowOut relativeTo: 0];
    }

    [self postNotificationName: NSWindowDidMiniaturizeNotification];
    [self _updateOcclusionState];

    if ([self isKeyWindow]) {
        [self resignKeyWindow];
    }

    if ([self isMainWindow]) {
        [self resignMainWindow];
    }

    [NS_EXTRA(NSWindow, self)->_childWindows
            makeObjectsPerformSelector: @selector(_parentWindowDidMiniaturize:)
                            withObject: self];
    [NS_EXTRA(NSWindow, self)->_drawers makeObjectsPerformSelector: @selector(parentWindowDidMiniaturize:)
                              withObject: self];

    [NSApp updateWindows];
}

- (void) platformWindowExposed: (CGWindow *) window inRect: (NSRect) rect {
    NSValue *nsrect = [NSValue valueWithRect: rect];
    NSDictionary *userInfo = [NSDictionary dictionaryWithObject: nsrect forKey: @"NSExposedRect"];

    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSWindowDidExposeNotification
                          object: self
                        userInfo: userInfo];
}

- (void) platformWindow: (CGWindow *) window
           frameChanged: (NSRect) frame
                didSize: (BOOL) didSize
{
    // No window of a window system is without a size, and a window manager makes a small one larger. A window that has
    // no size yet may get it from its content in the display cycle that ordering it in has asked for; it takes the
    // window system's only if that does not happen.
    // Test: tests/appkit-window-size-from-first-layout.m
    if ([self viewsNeedDisplay] && ![self isMiniaturized] && [self _hasNoContentSize]) {
        NS_EXTRA(NSWindow, self)->_platformSizeWaitsForLayout = YES;
        frame.origin.y = NSMaxY(frame) - NSHeight(_frame);
        frame.size = _frame.size;
        didSize = NO;
    }

    // Don't allow the platform window changes to violate our window size limits
    // (if we have them). Windows (for example) likes to make the platform
    // window very small so it fits in the task bar...
    // The same limits the platform window is given (see -_minFrameSize), and the minimum wins over a
    // maximum below it, as in what is sent to the window system. Only a resize is limited: a move
    // reports the size the window has and must not change it (nothing would resize the views).
    // A size the window system forces on the window (a maximized window on Wayland) is not limited either: the
    // window and its views have it, as on macOS when the system sets the frame, and nothing is left unpainted.
    BOOL forced = [(id) window respondsToSelector: @selector(frameSizeIsForced)] &&
                  [(id<NSWindowPlatformWindowQueries>) window frameSizeIsForced];
    if (didSize && !forced && !(NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskFullScreen)) {
        NSSize originalSize = frame.size;
        NSSize maxSize = [self _maxFrameSize];
        frame.size.width = MIN(NSWidth(frame), maxSize.width);
        frame.size.height = MIN(NSHeight(frame), maxSize.height);
        NSSize minSize = [self _minFrameSize];
        frame.size.width = MAX(NSWidth(frame), minSize.width);
        frame.size.height = MAX(NSHeight(frame), minSize.height);
        NS_EXTRA(NSWindow, self)->_clampedPlatformFrameSize =
                NSEqualSizes(originalSize, frame.size) ? NSZeroSize : originalSize;
    } else if (didSize) {
        NS_EXTRA(NSWindow, self)->_clampedPlatformFrameSize = NSZeroSize;
    }

    // We don't want the miniaturized frame.
    NSSize moved = NSZeroSize;
    if (![self isMiniaturized]) {
        moved = NSMakeSize(frame.origin.x - _frame.origin.x, frame.origin.y - _frame.origin.y);
        // Once may be a late report or the end of a drag; twice in a row the window system insists.
        NSSize now = [self contentRectForFrameRect: frame].size;
        if (didSize && NSEqualSizes([self contentRectForFrameRect: _frame].size, NS_EXTRA(NSWindow, self)->_fitSize) &&
            NSEqualSizes(now, NS_EXTRA(NSWindow, self)->_fitFromSize))
            NS_EXTRA(NSWindow, self)->_fitRefusals++;
        else if (didSize || NSEqualSizes(now, NS_EXTRA(NSWindow, self)->_fitSize))
            NS_EXTRA(NSWindow, self)->_fitRefusals = 0;
        _frame = frame;
    }

    NS_EXTRA(NSWindow, self)->_makeSureIsOnAScreen = YES;

    [self _setSheetOriginAndFront];
    [self _moveChildWindowsBy: moved];
    [NS_EXTRA(NSWindow, self)->_drawers makeObjectsPerformSelector: @selector(parentWindowDidChangeFrame:)
                              withObject: self];

    // A change of size is reported as a resize alone, also when the origin moved with it, and a change of origin as a
    // move (black-box observation of the notifications on macOS 10.14.4 and 26.7.3, also when entering and leaving
    // full screen); a window that is miniaturized still reports a move.
    if (didSize) {
        // Don't redraw everything unless we really have to.
        [_backgroundView setFrameSize: _frame.size];
        [_backgroundView setNeedsDisplay: YES];
        [self resetCursorRects];
        [self saveFrameUsingName: _autosaveFrameName];
        [self _contentLayoutRectMayHaveChanged];
        [self postNotificationName: NSWindowDidResizeNotification];
        if (NS_EXTRA(NSWindow, self)->_fullScreenTransition != FullScreenIdle) {
            NS_EXTRA(NSWindow, self)->_fullScreenSized = YES;
            [self _updateOpenGLContextsForFullScreenChange];
        } else if (NS_EXTRA(NSWindow, self)->_fullScreenUpdatePending) {
            NS_EXTRA(NSWindow, self)->_fullScreenUpdatePending = NO;
            [self _updateOpenGLContextsForFullScreenChange];
            [self _postPendingFullScreenNotification];
        }
    } else {
        [self saveFrameUsingName: _autosaveFrameName];
        [self postNotificationName: NSWindowDidMoveNotification];
    }
    if (NS_EXTRA(NSWindow, self)->_windowRef != NULL)
        [self windowRef];
}

- (void) platformWindowExitMove: (CGWindow *) window {
    [self _setSheetOriginAndFront];
    [NS_EXTRA(NSWindow, self)->_childWindows
            makeObjectsPerformSelector: @selector(_parentWindowDidExitMove:)
                            withObject: self];
    [NS_EXTRA(NSWindow, self)->_drawers makeObjectsPerformSelector: @selector(parentWindowDidExitMove:)
                              withObject: self];
}

- (NSSize) platformWindow: (CGWindow *) window
        frameSizeWillChange: (NSSize) size
{
    // A window with a fixed aspect ratio keeps it while the user resizes it; a content ratio applies to the
    // content area, so the frame's border (title bar, frame) is taken out first. The width decides and the height
    // follows, unless the user changes the height alone (an edge at the top or bottom is dragged). The result
    // stays within the size limits when both can hold. The resize increments are not applied here yet.
    // Test: tests/appkit-window-aspect-ratio-user-resize.m
    NSSize border;
    NSSize ratio = [self _resizeAspectRatioWithBorder: &border];
    if (ratio.width > 0) {
        NSSize start = _frame.size;
        if ([(id) window respondsToSelector: @selector(resizeStartFrameSize)])
            start = [(id<NSWindowPlatformWindowQueries>) window resizeStartFrameSize];
        CGFloat width = size.width - border.width;
        if (size.width == start.width && size.height != start.height)
            width = (size.height - border.height) * ratio.width / ratio.height;

        NSSize minSize = [self _minFrameSize], maxSize = [self _maxFrameSize];
        CGFloat lowest = MAX(minSize.width - border.width,
                             (minSize.height - border.height) * ratio.width / ratio.height);
        CGFloat highest = MIN(maxSize.width - border.width,
                              (maxSize.height - border.height) * ratio.width / ratio.height);
        if (lowest <= highest)
            width = MIN(MAX(width, lowest), highest);

        if (width > 0)
            size = NSMakeSize(floor(width + 0.5) + border.width,
                              floor(width * ratio.height / ratio.width + 0.5) + border.height);
    }

    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(windowWillResize:toSize:)])
        size = [delegate windowWillResize: self toSize: size];

    return size;
}

- (void) platformWindowWillBeginSizing: (CGWindow *) window {
    [self postNotificationName: NSWindowWillStartLiveResizeNotification];
    NS_EXTRA(NSWindow, self)->_isInLiveResize = YES;
    [_backgroundView viewWillStartLiveResize];
}

- (void) platformWindowDidEndSizing: (CGWindow *) window {
    NS_EXTRA(NSWindow, self)->_isInLiveResize = NO;
    [_backgroundView viewDidEndLiveResize];
    [self postNotificationName: NSWindowDidEndLiveResizeNotification];
}

- (void) platformWindow: (CGWindow *) window needsDisplayInRect: (NSRect) rect {
    [self display];
}

// The window's backing scale changed (it moved to an output with another
// scale, or the output's scale changed): post the notification, then tell the
// views so they can reload scale dependent resources before they redraw.
- (void) platformWindow: (CGWindow *) window didChangeBackingScaleFrom: (CGFloat) oldScale {
    if (oldScale == [self backingScaleFactor])
        return;

    NSMutableDictionary *info = [NSMutableDictionary
            dictionaryWithObject: [NSNumber numberWithDouble: oldScale]
                          forKey: NSBackingPropertyOldScaleFactorKey];
    NSColorSpace *colorSpace = [[self screen] colorSpace];
    if (colorSpace != nil)
        [info setObject: colorSpace forKey: NSBackingPropertyOldColorSpaceKey];
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSWindowDidChangeBackingPropertiesNotification
                          object: self
                        userInfo: info];
    [_backgroundView _backingPropertiesDidChange];
    [_backgroundView _layersInheritBackingScale];
}

- (void) platformWindowStyleChanged: (CGWindow *) window {
    [self display];
}

- (void) platformWindowWillClose: (CGWindow *) window {
    [self performClose: nil];
}

- (void) platformWindowWillMove: (CGWindow *) window {
    [self postNotificationName: NSWindowWillMoveNotification];
}

- (void) platformWindowDidMove: (CGWindow *) window {
    [self postNotificationName: NSWindowDidMoveNotification];
}

- (BOOL) platformWindowIgnoreModalMessages: (CGWindow *) window {
    if ([NSApp modalWindow] == nil) {
        return NO;
    }

    if ([self worksWhenModal]) {
        return NO;
    }

    return [NSApp modalWindow] != self;
}

- (BOOL) platformWindowSetCursorEvent: (CGWindow *) window {
    return [self _updateTrackingAreasWithPointerOverWindow: YES];
}

- (void) platformWindowPointerLeft: (CGWindow *) window {
    [self _updateTrackingAreasWithPointerOverWindow: NO];
}

- (BOOL) _updateTrackingAreasWithPointerOverWindow: (BOOL) pointerOverWindow {
    NSMutableArray *exited = [NSMutableArray array];
    NSMutableArray *entered = [NSMutableArray array];
    NSMutableArray *moved = [NSMutableArray array];
    NSMutableArray *update = [NSMutableArray array];
    // Cursor-update areas the pointer was in and still is in.
    NSMutableArray *remaining = [NSMutableArray array];
    BOOL cursorAreaExited = NO;

    BOOL cursorIsSet = NO;
    NSMutableArray *toolTipAreas = nil;
    NSPoint mousePoint = [self mouseLocationOutsideOfEventStream];

    // This collects only the active ones.
    [self _resetTrackingAreas];
    [self _dismissLostToolTip];

    for (NSTrackingArea *area in NS_EXTRA(NSWindow, self)->_trackingAreas) {
        BOOL mouseWasInside = [area _mouseInside];
        BOOL mouseIsInside = pointerOverWindow &&
                             NSPointInRect(mousePoint, [area _rectInWindow]);
        id owner = [area owner];

        if ([area _isToolTip]) {
            if (mouseIsInside) {
                if (toolTipAreas == nil)
                    toolTipAreas = [NSMutableArray array];
                [toolTipAreas addObject: area];
            }
        } else {
            // Not ToolTip.
            NSTrackingAreaOptions options = [area options];

            // Options by view activation.
            if (options & NSTrackingActiveAlways) {
            } else if (options & NSTrackingActiveInActiveApp &&
                       ![NSApp isActive]) {
                mouseIsInside = NO;
            } else if (options & NSTrackingActiveInKeyWindow &&
                       (![self isKeyWindow] || [self _sheetContext] != nil)) {
                mouseIsInside = NO;
            } else if (options & NSTrackingActiveWhenFirstResponder &&
                       [area _view] != [self firstResponder]) {
                mouseIsInside = NO;
            }

            if (options & NSTrackingInVisibleRect) {
                // This does not do hit testing, it just checks if it's inside
                // the visible rect, child views will cause the test to fail if
                // they aren't tracking anything
                NSPoint check = [[area _view] convertPoint: mousePoint
                                                  fromView: nil];

                if (!NSMouseInRect(check, [[area _view] visibleRect],
                                   [[area _view] isFlipped]))
                    mouseIsInside = NO;
            }

            // FIXME:
            if (options & NSTrackingEnabledDuringMouseDrag) {
                // NSLog(@"NSTrackingEnabledDuringMouseDrag handling
                // unimplemented.");
            }

            // Send appropriate events.
            if (options & NSTrackingMouseEnteredAndExited && !mouseWasInside &&
                mouseIsInside) {
                [entered addObject: area];
            }
            if (options & (NSTrackingMouseEnteredAndExited |
                           NSTrackingCursorUpdate) &&
                mouseWasInside && !mouseIsInside) {
                [exited addObject: area];
            }
            // -acceptsMouseMovedEvents does not apply to tracking areas: it
            // only says whether the window itself gets mouse-moved events.
            // While a button is held the pointer's movement is a drag (mouseDragged: of the view that got the
            // press), not a movement that mouse-moved areas are told about.
            if (options & NSTrackingMouseMoved && mouseIsInside && [NSEvent pressedMouseButtons] == 0) {
                [moved addObject: area];
            }
            if (options & NSTrackingCursorUpdate && !mouseWasInside &&
                mouseIsInside && !(options & NSTrackingActiveAlways)) {
                cursorIsSet = YES;
                [update addObject: area];
            }
            if (options & NSTrackingCursorUpdate && mouseWasInside &&
                mouseIsInside && !(options & NSTrackingActiveAlways)) {
                [remaining addObject: area];
            }
        }
        // (not) ToolTip

        [area _setMouseInside: mouseIsInside];
    }

    // Exited events need to be sent before entered events
    // The order of the other two is not specific at this time

    for (NSTrackingArea *check in exited) {
        if ([check options] & NSTrackingCursorUpdate) {
            cursorAreaExited = YES;
        }
    }

    // The cursor goes back to the arrow when the pointer leaves a cursor-update
    // area. This happens before the owners are told about exits and entries,
    // which may set a cursor of their own, and before cursorUpdate: is sent for
    // the areas the pointer entered.
    if (cursorAreaExited) {
        [[NSCursor arrowCursor] set];

        // If the pointer is still inside another cursor-update area (it left
        // an area nested in, or overlapping, a larger one) and entered no
        // other, that area decides the cursor again. Of several the one
        // collected last, which is the frontmost, is used.
        if ([update count] == 0 && [remaining count] > 0) {
            [update addObject: [remaining lastObject]];
            cursorIsSet = YES;
        }
    }

    for (NSTrackingArea *check in exited) {
        id owner = [check owner];

        if ([owner respondsToSelector: @selector(mouseExited:)]) {
            NSEvent *event = [NSEvent
                    enterExitEventWithType: NSMouseExited
                                  location: mousePoint
                             modifierFlags: [NSEvent modifierFlags]
                                 timestamp: NSEventCurrentTime()
                              windowNumber: [self windowNumber]
                                   context: [self graphicsContext]
                               eventNumber: 0 // NSEvent currently ignores this.
                            trackingNumber: [check _tag]
                                  userData: [check userInfo]];
            [(NSEvent_mouse *) event _setTrackingArea: check];
            [owner mouseExited: event];
        }
    }

    for (NSTrackingArea *check in entered) {
        id owner = [check owner];

        if ([owner respondsToSelector: @selector(mouseEntered:)]) {
            NSEvent *event = [NSEvent
                    enterExitEventWithType: NSMouseEntered
                                  location: mousePoint
                             modifierFlags: [NSEvent modifierFlags]
                                 timestamp: NSEventCurrentTime()
                              windowNumber: [self windowNumber]
                                   context: [self graphicsContext]
                               eventNumber: 0 // NSEvent currently ignores this.
                            trackingNumber: [check _tag]
                                  userData: [check userInfo]];
            [(NSEvent_mouse *) event _setTrackingArea: check];
            [owner mouseEntered: event];
        }
    }

    for (NSTrackingArea *check in moved) {
        id owner = [check owner];

        if ([owner respondsToSelector: @selector(mouseMoved:)]) {
            NSEvent *event = [NSEvent
                    mouseEventWithType: NSMouseMoved
                              location: mousePoint
                         modifierFlags: [NSEvent modifierFlags]
                             timestamp: NSEventCurrentTime()
                          windowNumber: [self windowNumber]
                               context: [self graphicsContext]
                           eventNumber: 0 // NSEvent currently ignores this.
                            clickCount: 0
                              pressure: 0.];
            [owner mouseMoved: event];
        }
    }

    for (NSTrackingArea *check in update) {
        id owner = [check owner];

        if ([owner respondsToSelector: @selector(cursorUpdate:)]) {
            NSEvent *event = [NSEvent
                    enterExitEventWithType: NSCursorUpdate
                                  location: mousePoint
                             modifierFlags: [NSEvent modifierFlags]
                                 timestamp: NSEventCurrentTime()
                              windowNumber: [self windowNumber]
                                   context: [self graphicsContext]
                               eventNumber: 0 // NSEvent currently ignores this.
                            trackingNumber: [check _tag]
                                  userData: [check userInfo]];
            [(NSEvent_mouse *) event _setTrackingArea: check];
            [owner cursorUpdate: event];
        }
    }

    [self _updateToolTipForAreas: toolTipAreas atPoint: mousePoint];

    if (!cursorIsSet && pointerOverWindow) {
        NSPoint check = [_contentView convertPoint: mousePoint fromView: nil];

        // We set the cursor to the current cursor if it is inside the content
        // area, this will need to be changed if we're drawing out own window
        // frame.
        if (NSMouseInRect(check, [_contentView bounds],
                          [_contentView isFlipped])) {
            if ([NSCursor currentCursor] == nil) {
                [[NSCursor arrowCursor] set];
            } else {
                [[NSCursor currentCursor] set];
            }
            cursorIsSet = YES;
        }
    }

    return cursorIsSet;
}

- (NSUndoManager *) undoManager {
    id<NSWindowDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(windowWillReturnUndoManager:)])
        return [delegate windowWillReturnUndoManager: self];

    // If this window is associated with a document, return the document's undo
    // manager. Apple's documentation says this is the delegate's
    // responsibility, but that's not how it works in real life.
    if (NS_EXTRA(NSWindow, self)->_undoManager == nil) {
        NS_EXTRA(NSWindow, self)->_undoManager =
                [[[[self windowController] document] undoManager] retain];
    }

    //  If the delegate does not implement this method, the NSWindow creates an
    //  NSUndoManager for the window and all its views. -- seems like some
    //  duplication vs. NSDocument, but oh well..
    if (NS_EXTRA(NSWindow, self)->_undoManager == nil) {
        NS_EXTRA(NSWindow, self)->_undoManager = [[NSUndoManager alloc] init];
        [NS_EXTRA(NSWindow, self)->_undoManager setRunLoopModes: [NSArray arrayWithObjects:
            NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
            NSEventTrackingRunLoopMode, nil
        ]];
    }

    return NS_EXTRA(NSWindow, self)->_undoManager;
}

// The first responder, or a responder after it, gives the undo manager.
- (void) undo: (id) sender {
    [[[self firstResponder] undoManager] undo];
}

- (void) redo: (id) sender {
    [[[self firstResponder] undoManager] redo];
}

- (BOOL) validateMenuItem: (NSMenuItem *) item {
    if ([item action] == @selector(undo:))
        return [[[self firstResponder] undoManager] canUndo];
    if ([item action] == @selector(redo:))
        return [[[self firstResponder] undoManager] canRedo];
    if ([item action] == @selector(toggleToolbarShown:))
        return _toolbar != nil;
    if ([item action] == @selector(performClose:))
        return [self _hasEnabledCloseButton];

    return YES;
}

- (void) _attachDrawer: (NSDrawer *) drawer {
    if (NS_EXTRA(NSWindow, self)->_drawers == nil)
        NS_EXTRA(NSWindow, self)->_drawers = [[NSMutableArray alloc] init];

    [NS_EXTRA(NSWindow, self)->_drawers addObject: drawer];
}

- (void) _detachDrawer: (NSDrawer *) drawer {
    [NS_EXTRA(NSWindow, self)->_drawers removeObject: drawer];
}

- (NSView *) _backgroundView {
    return _backgroundView;
}

- (void) dirtyRect: (NSRect) rect {
    if ([windowPresenter presentsWindow: self]) {
        [windowPresenter window: self wasDrawnInRect: rect];
        return;
    }
    [[self _platformWindow] dirtyRect: rect];
}

// The native subwindows of the views in the tree below view, in the order the views are drawn: the lowest first.
static void collectSubWindows(NSView *view, NSWindow *window, NSArray *glContexts, NSMutableArray *subwindows) {
    // A layer-backed OpenGL view has both: its own layer is drawn behind the surface of its context.
    CGSubWindow *subwindow = [view _layerContextSubWindow];
    if (subwindow != nil)
        [subwindows addObject: subwindow];
    // Match attached contexts directly instead of calling -openGLContext on views,
    // which misses plain NSViews and lazily creates a context on an unused NSOpenGLView.
    for (NSOpenGLContext *context in glContexts) {
        if ([context view] != view)
            continue;
        CGSubWindow *glSubwindow = [context _presentationSubwindowForWindow: window];
        if (glSubwindow != nil && [subwindows indexOfObjectIdenticalTo: glSubwindow] == NSNotFound)
            [subwindows addObject: glSubwindow];
    }
    for (NSView *child in [view subviews])
        collectSubWindows(child, window, glContexts, subwindows);
}

- (void) _restackSubWindows {
    NSMutableArray *subwindows = [NSMutableArray array];
    NSView *root = [self _backgroundView] ?: [self contentView];

    if (root == nil)
        return;
    NSArray *glContexts = [NSOpenGLContext _contextsAttachedToWindow: self];
    collectSubWindows(root, self, glContexts, subwindows);
    [[self _platformWindow] orderSubWindows: subwindows];
    if ([subwindows count] != 0 && [_backgroundView isKindOfClass: [NSThemeFrame class]])
        [(NSThemeFrame *) _backgroundView _layerBackStandardWindowButtons];
}

// For buttons that are shown after the views which cover them got their native windows.
- (void) _layerBackStandardWindowButtonsIfCovered {
    NSView *root = [self _backgroundView];
    if (root == nil)
        return;
    NSMutableArray *subwindows = [NSMutableArray array];
    collectSubWindows(root, self, [NSOpenGLContext _contextsAttachedToWindow: self], subwindows);
    if ([subwindows count] != 0 && [root isKindOfClass: [NSThemeFrame class]])
        [(NSThemeFrame *) root _layerBackStandardWindowButtons];
}

- (CGSubWindow *) _createSubWindowWithFrame: (CGRect) frame {
    // A view can get a layer or an OpenGL context before the window is first
    // shown, which is when the platform window is otherwise created. The
    // subwindow needs its parent, so create the platform window now.
    return [[self _platformWindow] createSubWindowWithFrame: frame];
}

+ (BOOL) allowsAutomaticWindowTabbing {
    return _allowsAutomaticWindowTabbing;
}

+ (void) setAllowsAutomaticWindowTabbing: (BOOL) allowsAutomaticWindowTabbing {
    _allowsAutomaticWindowTabbing = allowsAutomaticWindowTabbing;
}

- (NSAppearance *) effectiveAppearance {
    if (NS_EXTRA(NSWindow, self)->_appearance != nil)
        return NS_EXTRA(NSWindow, self)->_appearance;

    id source = [self appearanceSource];
    if (source != self && source != NSApp && source != nil)
        return [source effectiveAppearance];
    return [NSApp effectiveAppearance];
}

// QUIRK: a borderless window with a shadow has an edge line, one device pixel wide, just outside its bounds, as part of
// its shadow: on macOS 10.14.4 black at about 29% opacity in the light appearance and 94 to 99% in the dark one (a
// menu window in the dark appearance 94%, a plain borderless window 99%), over a shadow that fades out beyond it.
// Over white that composites to grey 185 (light) and 19 (dark) on the screen. Without a window server shadow the line
// is what tells such a window from what is behind it. Not documented. Evidence: window images
// (CGWindowListCreateImage) and screen images of borderless windows over uniform backgrounds on 10.14.4 (tier 2,
// black-box); a borderless window without a shadow has no line, and the line does not depend on the window level. The
// window cannot draw outside itself and cannot count on a compositor for translucency, so the line is drawn over the
// outermost pixels in the opaque colour it has over white. The corners follow -_shapedCornerRadius, if the window
// has one. The window's appearance decides light or dark. The shadow of a window that is not opaque follows the
// alpha of its content (checked with a filled circle on a clear background: no rectangular edge), so such a window
// gets the line only where its outline is known, which is when it has a corner radius of its own (a menu window).
// Test: appkit-menu-border.m (test_quirk_window_shadow_edge)
// Every pixel the line touches is the opaque line colour or untouched, so drawing it again on the same backing changes
// nothing (NSDrawWindowOutline).
- (void) _drawShadowEdgeIntoContext: (O2ContextRef) context size: (CGSize) size scale: (CGFloat) scale {
    NSAppearanceName name = [[self effectiveAppearance]
        bestMatchFromAppearancesWithNames: [NSArray arrayWithObjects: NSAppearanceNameAqua, NSAppearanceNameDarkAqua, nil]];
    O2Float gray = [name isEqualToString: NSAppearanceNameDarkAqua] ? kCGSWindowEdgeGrayDark : kCGSWindowEdgeGrayLight;
    CGFloat width = size.width, height = size.height;
    CGFloat radius = [self respondsToSelector: @selector(_shapedCornerRadius)]
                             ? [(id<NSWindowShapedCorners>) self _shapedCornerRadius]
                             : 0;

    BOOL knownOutline = [self isOpaque] || [self respondsToSelector: @selector(_shapedCornerRadius)];

    if (context == nil || !knownOutline || width < 2 * radius + 2 || height < 2 * radius + 2)
        return;
    O2ContextSaveGState(context);
    O2ContextSetRGBFillColor(context, gray, gray, gray, 1.0);
    O2ContextSetShouldAntialias(context, NO);
    NSDrawWindowOutline(context, size, scale, radius, radius > 0);
    O2ContextRestoreGState(context);
}

- (NSObject<NSAppearanceCustomization> *) appearanceSource {
    NSObject<NSAppearanceCustomization> *source =
            objc_loadWeak(&NS_EXTRA(NSWindow, self)->_appearanceSource);
    return source != nil ? source : (id) NSApp;
}

- (void) setAppearanceSource: (NSObject<NSAppearanceCustomization> *) source {
    [self willChangeValueForKey: @"effectiveAppearance"];
    objc_storeWeak(&NS_EXTRA(NSWindow, self)->_appearanceSource, source);
    [self didChangeValueForKey: @"effectiveAppearance"];
    if ([self appearance] == nil)
        [self _effectiveAppearanceDidChange];
}

// Private AppKit method that applications call on a mouse down to find out
// whether the pointer is on a resize edge or corner of the window. The answer
// is -1 when the window cannot be resized there, otherwise a direction: 0
// right, 1 top right, 2 top, 3 top left, 4 left, 5 bottom left, 6 bottom, 7
// bottom right. The location is in window coordinates.
//
// The region geometry is approximate: it was observed on macOS at one pixel
// per point for a window of 300 by 200 points. An edge band is about 4 points
// wide inside the frame (titled windows also react up to 3 points outside it)
// and corners are squares of about 10 points (the observed arm lengths were
// between 6 and 11 points, depending on the window part). Resizing itself is
// done by the window manager, so these regions only drive the answer of this
// method.
- (NSInteger) _resizeDirectionForMouseLocation: (NSPoint) location {
    if (!(NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskResizable))
        return -1;

    NSSize size = [self frame].size;
    CGFloat outside = (NS_EXTRA(NSWindow, self)->_styleMask & NSWindowStyleMaskTitled) ? 3.0 : 0.0;
    const CGFloat band = 4.0, corner = 10.0;

    if (location.x < -outside || location.y < -outside ||
        location.x >= size.width + outside || location.y >= size.height + outside)
        return -1;

    BOOL left = location.x < band;
    BOOL right = location.x >= size.width - band;
    BOOL bottom = location.y < band;
    BOOL top = location.y >= size.height - band;

    if (!left && !right && !bottom && !top) {
        // Inside the frame, away from every edge, except for the corner
        // squares.
        left = location.x < corner;
        right = location.x >= size.width - corner;
        bottom = location.y < corner;
        top = location.y >= size.height - corner;
        if (!((left || right) && (bottom || top)))
            return -1;
    } else {
        // On an edge band: near a corner it is the corner.
        if (left || right) {
            bottom = bottom || location.y < corner;
            top = top || location.y >= size.height - corner;
        }
        if (top || bottom) {
            left = left || location.x < corner;
            right = right || location.x >= size.width - corner;
        }
    }

    if (top)
        return left ? 3 : right ? 1 : 2;
    if (bottom)
        return left ? 5 : right ? 7 : 6;
    return left ? 4 : 0;
}

// SPI. A view whose contents scroll under the title bar registers with its window, which asks
// it for its frame (-scrollViewFrame) and whether contents are scrolled under the title bar
// (-hasScrolledContentsUnderTitlebar) to decide whether to draw the title bar separator.
// Observed on macOS 26.7.3: registering asks the adapter for its frame at once (an object
// without -scrollViewFrame raises), keeps it in a set (nil raises), and returns YES, also for a
// repeated registration or a view in another window; unregistering an adapter that is not
// registered does nothing. Here only a toolbar over a full-size content view has a separator. Test: tests/appkit-scroll-view-separator-tracking.m.
- (BOOL) registerScrollViewSeparatorTrackingAdapter: (id<NSScrollViewSeparatorTrackingAdapter>) adapter {
    [adapter scrollViewFrame];
    if (NS_EXTRA(NSWindow, self)->_separatorTrackingAdapters == nil)
        NS_EXTRA(NSWindow, self)->_separatorTrackingAdapters = [[NSMutableSet alloc] init];
    [NS_EXTRA(NSWindow, self)->_separatorTrackingAdapters addObject: adapter];
    [self _scrolledContentUnderTitlebarMayHaveChanged];
    return YES;
}

- (void) unregisterScrollViewSeparatorTrackingAdapter: (id<NSScrollViewSeparatorTrackingAdapter>) adapter {
    if (adapter != nil)
        [NS_EXTRA(NSWindow, self)->_separatorTrackingAdapters removeObject: adapter];
    [self _scrolledContentUnderTitlebarMayHaveChanged];
}

// The part of the content area that is not under the title bar or the
// toolbar, in window coordinates. A window whose content view is not
// full-size has the content rect itself; a full-size content view extends
// under the title bar, which is then still excluded here.
- (NSRect) contentLayoutRect {
    if (NS_EXTRA(NSWindow, self)->_answersReportedContentLayoutRect)
        return NS_EXTRA(NSWindow, self)->_reportedContentLayoutRect;

    NSRect frame = [self frame];
    NSRect result = NS_EXTRA(NSWindow, self)->_installingFirstContentView ? contentRectInFrame(self, frame)
                                                                        : [self contentRectForFrameRect: frame];

    // A subclass may answer a content rectangle of its own; a window with a full-size content view covers part of it.
    result.size.height -= [self _contentCoverHeight];
    result.origin.x -= frame.origin.x;
    result.origin.y -= frame.origin.y;
    return result;
}

// The rect, in screen coordinates, with its edges moved onto whole backing
// pixels of the window.
- (NSRect) backingAlignedRect: (NSRect) rect options: (NSAlignmentOptions) options {
    CGFloat scale = [self backingScaleFactor];

    if (!(scale > 0))
        scale = 1.0;
    rect = NSMakeRect(rect.origin.x * scale, rect.origin.y * scale,
                      rect.size.width * scale, rect.size.height * scale);
    rect = _NSAlignRectToPixelGrid(rect, options);
    return NSMakeRect(rect.origin.x / scale, rect.origin.y / scale,
                      rect.size.width / scale, rect.size.height / scale);
}

// effectiveAppearance follows the window's own appearance, and the
// application's through -[NSApplication setAppearance:].
+ (NSSet *) keyPathsForValuesAffectingEffectiveAppearance {
    return [NSSet setWithObject: @"appearance"];
}

- (CGFloat) backingScaleFactor {
    // Query only an existing native window: asking for a scale must not map it.
    if ([_platformWindow respondsToSelector: @selector(backingScaleFactor)]) {
        CGFloat scale = [_platformWindow backingScaleFactor];
        if (isfinite(scale) && scale > 0) return scale;
    }
    NSScreen *screen = [self screen];
    return screen != nil ? [screen backingScaleFactor] : 1.0;
}

- (NSPoint) convertPointToScreen: (NSPoint) point {
    return [self convertBaseToScreen: point];
}

- (NSPoint) convertPointFromScreen: (NSPoint) point {
    return [self convertScreenToBase: point];
}

- (NSRect) convertRectToScreen: (NSRect) rect {
    rect.origin = [self convertBaseToScreen: rect.origin];
    return rect;
}

- (NSRect) convertRectFromScreen: (NSRect) rect {
    rect.origin = [self convertScreenToBase: rect.origin];
    return rect;
}

static inline NSRect scaleWindowRect(NSRect rect, CGFloat scale) {
    return NSMakeRect(rect.origin.x * scale, rect.origin.y * scale,
                      rect.size.width * scale, rect.size.height * scale);
}

- (NSRect) convertRectToBacking: (NSRect) rect {
    CGFloat scale = [self backingScaleFactor];
    if (scale <= 0) scale = 1.0;
    return scaleWindowRect(rect, scale);
}

- (NSRect) convertRectFromBacking: (NSRect) rect {
    CGFloat scale = [self backingScaleFactor];
    if (scale <= 0) scale = 1.0;
    return scaleWindowRect(rect, 1.0 / scale);
}

- (NSPoint) convertPointToBacking: (NSPoint) point {
    return [self convertRectToBacking: (NSRect){point, NSZeroSize}].origin;
}

- (NSPoint) convertPointFromBacking: (NSPoint) point {
    return [self convertRectFromBacking: (NSRect){point, NSZeroSize}].origin;
}

- (NSSize) convertSizeToBacking: (NSSize) size {
    return [self convertRectToBacking: (NSRect){NSZeroPoint, size}].size;
}

- (NSSize) convertSizeFromBacking: (NSSize) size {
    return [self convertRectFromBacking: (NSRect){NSZeroPoint, size}].size;
}

#if __BLOCKS__
- (void) beginSheet: (NSWindow *) sheet
        completionHandler: (void (^)(NSInteger returnCode)) handler
{
    // Sheets aren't queued: attaching would drop the current sheet's context
    // without ending it, so a second sheet is refused and its handler never runs.
    if ([self attachedSheet] != nil) {
        NSLog(@"-[NSWindow beginSheet:completionHandler:] %@ already has a sheet", self);
        return;
    }
    [NSApp beginSheet: sheet
            modalForWindow: self
             modalDelegate: [[NSWindowSheetCompletion alloc]
                                    initWithHandler: handler]
            didEndSelector: @selector(sheetDidEnd:returnCode:contextInfo:)
               contextInfo: NULL];
}
#endif /* __BLOCKS__ */

- (void) endSheet: (NSWindow *) sheet {
    [NSApp endSheet: sheet];
}

- (void) endSheet: (NSWindow *) sheet returnCode: (NSInteger) returnCode {
    [NSApp endSheet: sheet returnCode: returnCode];
}

@end

@implementation NSWindow (NSStateRestoration)

- (void) _setSessionToplevelName: (NSString *) name restoring: (BOOL) restoring {
    [name retain];
    [NS_EXTRA(NSWindow, self)->_sessionToplevelName release];
    NS_EXTRA(NSWindow, self)->_sessionToplevelName = name;
    NS_EXTRA(NSWindow, self)->_restoringSessionToplevel = restoring;
    if (_platformWindow != nil &&
        [_platformWindow respondsToSelector: @selector(setSessionToplevelName:restoring:)])
        [_platformWindow setSessionToplevelName: name restoring: restoring];
}

- (NSString *) _sessionToplevelName {
    return NS_EXTRA(NSWindow, self)->_sessionToplevelName;
}

- (BOOL) _isRestoringSessionToplevel {
    return NS_EXTRA(NSWindow, self)->_restoringSessionToplevel;
}

@end

@implementation NSWindow (Darling)

- (CGWindow *) _platformWindow {
    if (_platformWindow == nil) {
        [self performSelectorOnMainThread: @selector
                (_createPlatformWindowOnMainThread)
                               withObject: nil
                            waitUntilDone: YES
                                    modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
    }

    return _platformWindow;
}

- (CGWindow *) platformWindow {
    return [self _platformWindow];
}

@end

@implementation NSWindow (NSWindowTitlebarAccessories)

- (NSArray *) titlebarAccessoryViewControllers {
    return NS_EXTRA(NSWindow, self)->_titlebarAccessoryViewControllers
            ? [NSArray arrayWithArray: NS_EXTRA(NSWindow, self)->_titlebarAccessoryViewControllers]
            : [NSArray array];
}

- (void) _layoutTitlebarAccessories {
    if ([_backgroundView isKindOfClass: [NSThemeFrame class]])
        [(NSThemeFrame *) _backgroundView
                _layoutTitlebarAccessories: NS_EXTRA(NSWindow, self)->_titlebarAccessoryViewControllers];
}

- (void) addTitlebarAccessoryViewController:
        (NSTitlebarAccessoryViewController *) controller
{
    if (controller == nil)
        return;
    if (NS_EXTRA(NSWindow, self)->_titlebarAccessoryViewControllers == nil)
        NS_EXTRA(NSWindow, self)->_titlebarAccessoryViewControllers = [[NSMutableArray alloc] init];
    [NS_EXTRA(NSWindow, self)->_titlebarAccessoryViewControllers addObject: controller];
    [self _layoutTitlebarAccessories];
}

@end

@implementation NSWindow (NSWindowTitlebarAccessoryIndexing)

- (void) insertTitlebarAccessoryViewController:
                 (NSTitlebarAccessoryViewController *) controller
                                       atIndex: (NSInteger) index
{
    NSMutableArray *accessories =
            NS_EXTRA(NSWindow, self)->_titlebarAccessoryViewControllers;

    if (index < 0 || index > (NSInteger) [accessories count]) {
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[NSWindow insertTitlebarAccessoryViewController:atIndex:]: index %ld is out of range",
                            (long) index];
    }
    if (controller == nil || [accessories containsObject: controller])
        return;
    if (accessories == nil)
        accessories = NS_EXTRA(NSWindow, self)->_titlebarAccessoryViewControllers = [[NSMutableArray alloc] init];
    [accessories insertObject: controller atIndex: index];
    [self _layoutTitlebarAccessories];
}

- (void) removeTitlebarAccessoryViewControllerAtIndex: (NSInteger) index {
    NSMutableArray *accessories =
            NS_EXTRA(NSWindow, self)->_titlebarAccessoryViewControllers;

    if (index < 0 || index >= (NSInteger) [accessories count]) {
        [NSException raise: NSRangeException
                    format: @"-[NSWindow removeTitlebarAccessoryViewControllerAtIndex:]: index %ld is out of range",
                            (long) index];
    }
    // The view stays in its clip view, which leaves the title bar.
    NSTitlebarAccessoryViewController *controller = [accessories objectAtIndex: index];
    if ([controller isViewLoaded])
        [[[controller view] superview] removeFromSuperview];
    [accessories removeObjectAtIndex: index];
    [self _layoutTitlebarAccessories];
}

@end

@implementation NSWindow (NSWindowAdditionalAPI)

- (NSArray<NSWindow *> *) sheets {
    NSWindow *sheet = [self attachedSheet];
    return sheet != nil ? [NSArray arrayWithObject: sheet] : [NSArray array];
}

#if __BLOCKS__
- (void) beginCriticalSheet: (NSWindow *) sheetWindow
          completionHandler: (void (^)(NSModalResponse returnCode)) handler
{
    [self beginSheet: sheetWindow completionHandler: handler];
}
#endif /* __BLOCKS__ */

- (BOOL) canRepresentDisplayGamut: (NSDisplayGamut) displayGamut {
    return displayGamut == NSDisplayGamutSRGB;
}

+ (NSWindowUserTabbingPreference) userTabbingPreference {
    // The System Settings choice is stored as one of three strings; a missing
    // or unknown value means tabs in full screen only.
    NSString *mode = [[NSUserDefaults standardUserDefaults]
            stringForKey: @"AppleWindowTabbingMode"];

    if ([mode isEqualToString: @"always"])
        return NSWindowUserTabbingPreferenceAlways;
    if ([mode isEqualToString: @"manual"])
        return NSWindowUserTabbingPreferenceManual;
    return NSWindowUserTabbingPreferenceInFullScreen;
}

- (NSUserInterfaceLayoutDirection) windowTitlebarLayoutDirection {
    return [NSApp userInterfaceLayoutDirection];
}

- (NSRect) cascadingReferenceFrame {
    return [self frame];
}

- (void) selectNextTab: (id) sender {
    // No tab UI: nothing to select.
}

- (void) selectPreviousTab: (id) sender {
    // No tab UI: nothing to select.
}

- (void) moveTabToNewWindow: (id) sender {
    // A window that is the only tab of its group is already in its own window.
}

- (void) toggleTabBar: (id) sender {
    // No tab bar to show or hide.
}

- (void) toggleTabOverview: (id) sender {
    // No tab overview to show or hide.
}

#if __BLOCKS__
- (void) trackEventsMatchingMask: (NSEventMask) mask
                         timeout: (NSTimeInterval) timeout
                            mode: (NSRunLoopMode) mode
                         handler: (void (^)(NSEvent *event, BOOL *stop)) trackingHandler
{
    BOOL stop = NO;

    while (!stop) {
        NSDate *limit = timeout >= 1e9 ? [NSDate distantFuture]
                : [NSDate dateWithTimeIntervalSinceNow: timeout];
        NSEvent *event = [NSApp nextEventMatchingMask: mask
                                            untilDate: limit
                                               inMode: mode
                                              dequeue: YES];

        // A nil event reports that the timeout elapsed; tracking goes on
        // until the handler asks to stop.
        trackingHandler(event, &stop);
    }
}
#endif /* __BLOCKS__ */

@end

static char windowContentLayoutGuideKey;

@interface _NSWindowContentLayoutGuideState : NSObject {
@public
    NSLayoutGuide *_guide;
    NSArray *_constraints;
    id _weakHost;
}
@end

@implementation _NSWindowContentLayoutGuideState

- (void) dealloc {
    objc_storeWeak(&_weakHost, nil);
    [_constraints release];
    [_guide release];
    [super dealloc];
}

@end

@implementation NSWindow (NSWindowContentLayoutGuide)

- (id) contentLayoutGuide {
    _NSWindowContentLayoutGuideState *state = objc_getAssociatedObject(
            self, &windowContentLayoutGuideKey);
    if (state == nil) {
        state = [[[_NSWindowContentLayoutGuideState alloc] init] autorelease];
        state->_guide = [[NSLayoutGuide alloc] init];
        [state->_guide setIdentifier: @"NSWindowContentLayoutGuide"];
        objc_setAssociatedObject(self, &windowContentLayoutGuideKey, state,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSView *host = _contentView != nil ? _contentView : _backgroundView;
    NSView *prevHost = objc_loadWeak(&state->_weakHost);
    if (host != nil && prevHost != host) {
        if (state->_constraints != nil) {
            [NSLayoutConstraint deactivateConstraints: state->_constraints];
            [state->_constraints release];
            state->_constraints = nil;
        }
        if (prevHost != nil)
            [prevHost removeLayoutGuide: state->_guide];
        else
            [state->_guide setOwningView: nil];
        [host addLayoutGuide: state->_guide];
        objc_storeWeak(&state->_weakHost, host);
        [state->_guide setFrame: [host bounds]];
        if (DarlingLayoutCanConstrain(state->_guide, host)) {
            state->_constraints = [[NSArray arrayWithObjects:
                [[state->_guide leadingAnchor] constraintEqualToAnchor: [host leadingAnchor]],
                [[state->_guide trailingAnchor] constraintEqualToAnchor: [host trailingAnchor]],
                [[state->_guide topAnchor] constraintEqualToAnchor: [host topAnchor]],
                [[state->_guide bottomAnchor] constraintEqualToAnchor: [host bottomAnchor]],
            nil] retain];
            [NSLayoutConstraint activateConstraints: state->_constraints];
        }
    }
    [self _updateContentLayoutGuide];
    return state->_guide;
}

// The guide leaves out what the title bar and the toolbar cover of a full-size content view.
- (void) _updateContentLayoutGuide {
    _NSWindowContentLayoutGuideState *state = objc_getAssociatedObject(self, &windowContentLayoutGuideKey);
    NSView *host = _contentView != nil ? _contentView : _backgroundView;

    if (state == nil || host == nil || objc_loadWeak(&state->_weakHost) != host)
        return;

    CGFloat cover = [self _contentCoverHeight];

    if (state->_constraints != nil) {
        [[state->_constraints objectAtIndex: 2] setConstant: cover]; // the top
    } else {
        NSRect frame = [host bounds];

        frame.size.height -= cover;
        if ([host isFlipped])
            frame.origin.y += cover;
        [state->_guide setFrame: frame];
    }
}

@end

NSString * const NSBackingPropertyOldColorSpaceKey = @"NSBackingPropertyOldColorSpaceKey";

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const _NSTabBarDraggedTransparentTabFillColor = @"_NSTabBarDraggedTransparentTabFillColor";
NSString *const _NSTabBarInactiveTabHoverColor = @"_NSTabBarInactiveTabHoverColor";
NSString *const _NSTabBarInactiveTabMouseDownEndColor = @"_NSTabBarInactiveTabMouseDownEndColor";
NSString *const _NSTabBarOpaqueBorderColor = @"_NSTabBarOpaqueBorderColor";
NSString *const _NSTabBarSemitransparentBottomBorderColor = @"_NSTabBarSemitransparentBottomBorderColor";
NSString *const _NSTabBarSemitransparentDividerColor = @"_NSTabBarSemitransparentDividerColor";
NSString *const _NSTabBarTabFillColorActiveWindow = @"_NSTabBarTabFillColorActiveWindow";
NSString *const _NSTabBarTabPickerThumbnailBackgroundColor = @"_NSTabBarTabPickerThumbnailBackgroundColor";
NSString *const _NSWindowDidBecomeVisible = @"_NSWindowDidBecomeVisible";
NSString *const _NSWindowDidChangeWindowNumber = @"_NSWindowDidChangeWindowNumber";
NSString *const NSWindowDidOrderOffScreenAndFinishAnimatingNotification = @"NSWindowDidOrderOffScreenAndFinishAnimatingNotification";
NSString *const NSWindowDidOrderOnScreenAndFinishAnimatingNotification = @"NSWindowDidOrderOnScreenAndFinishAnimatingNotification";
