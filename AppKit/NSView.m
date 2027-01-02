/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2009-2010 Markus Hitter <mah@jump-ing.de>
                 2020 Lubos Dolezel
                 2026 Marco Rolappe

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

#import <AppKit/NSApplication.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSTextTab.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSDateFormatter.h>
#import <Foundation/NSUserDefaults.h>
#import <AppKit/NSTableView.h>
#import <AppKit/NSMatrix.h>
#import <AppKit/NSScroller.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSBrowser.h>
#import <AppKit/NSViewController-Private.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSCursorRect.h>
#import <AppKit/NSDragging.h>
#import <AppKit/NSDraggingManager.h>

#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenu+Private.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSPrintInfo.h>
#import <AppKit/NSPrintOperation.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSShadow.h>
#import <AppKit/NSText.h>
#import <AppKit/NSTrackingArea.h>
#import <AppKit/NSAnimatorProxy.h>
#import <AppKit/NSPressureConfiguration.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWritingToolsCoordinator.h>
#import <AppKit/NSScreen.h>
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSViewBackingLayer.h>
#import <AppKit/NSLinkedOnOrAfter.h>
#import <AppKit/NSWindow-Private.h>
#import <AppKit/NSDocument.h>
#import <AppKit/NSWindowController.h>
#import <CoreGraphics/CGWindowPrivate.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Onyx2D/O2Context.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CATransaction.h>
#import <AppKit/NSLayoutAnchor.h>
#import <QuartzCore/CADisplayLink.h>
#import <Foundation/NSHashTable.h>
#import <objc/message.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSLayoutGuide.h>
#import "NSLayoutConstraintInternal.h"

// Private to the print operation: whether a page of its PrintCore session is open
@interface NSPrintOperation (NSViewPrinting)
- (BOOL) _printCorePageIsOpen;
- (BOOL) _isAutopaginated;
- (CGFloat) _autopaginatedScale;
- (CGAffineTransform) _pageTransform;
- (void) _setPageTransform: (CGAffineTransform) transform;
- (BOOL) _usesPrintCore;
@end

@interface NSPrintInfo (NSViewPrinting)
- (NSRect) _printableArea;
@end
#import "NSViewLayoutInternal.h"
#import "NSDisplayLinkInternal.h"
#import <AppKit/NSTextInput.h>
#import <AppKit/NSTextInputClient.h>
#import <objc/runtime.h>
#import <AppKit/NSTouch.h>
#include <math.h>
#include <mach-o/dyld_priv.h>
#import "NSGestureRecognizer-Private.h"
#import "DarlingLayout.h"
#import "DarlingLayoutItem.h"
#import "NSGraphics-Private.h"
#import <AppKit/NSPrivateConstants.h>

@class IBMetricsTable;

NSString *const NSViewFrameDidChangeNotification =
        @"NSViewFrameDidChangeNotification";
NSString *const NSViewBoundsDidChangeNotification =
        @"NSViewBoundsDidChangeNotification";
NSString *const NSViewFocusDidChangeNotification =
        @"NSViewFocusDidChangeNotification";
// Values observed on macOS 26.1 (black-box probe of the public constants).
NSDefinitionOptionKey const NSDefinitionPresentationTypeKey = @"NSDefinitionPresentationTypeKey";
NSDefinitionPresentationType const NSDefinitionPresentationTypeDictionaryApplication = @"NSDefinitionPresentationTypeDictionaryApplication";

// Value observed on macOS; name from NSView.h.
NSNotificationName NSViewDidUpdateTrackingAreasNotification = @"NSViewDidUpdateTrackingAreasNotification";
const NSNotificationName NSViewGlobalFrameDidChangeNotification =
        @"NSViewGlobalFrameDidChangeNotification";

const NSViewFullScreenModeOptionKey NSFullScreenModeApplicationPresentationOptions =
        @"NSFullScreenModeApplicationPresentationOptions";
const NSViewFullScreenModeOptionKey NSFullScreenModeAllScreens =
        @"NSFullScreenModeAllScreens";
const NSViewFullScreenModeOptionKey NSFullScreenModeSetting =
        @"NSFullScreenModeSetting";
const NSViewFullScreenModeOptionKey NSFullScreenModeWindowLevel =
        @"NSFullScreenModeWindowLevel";

@interface CALayer (AppKitPrivate)
- (id) _copyContents; // QuartzCore/CALayer.m
@end

static CGFloat backingScaleFactor(NSView *view);

// NSViewFullScreen.m
BOOL NSViewEnterFullScreen(NSView *view, NSScreen *screen, NSDictionary *options);
BOOL NSViewIsInFullScreen(NSView *view);
void NSViewExitFullScreen(NSView *view);

@interface NSView (NSView_forward)
- (CGAffineTransform) transformFromWindow;
- (CGAffineTransform) transformToWindow;
- (CGAffineTransform) transformToLayer;
- (void) _trackingAreasChanged;
- (void) _removeAreaWithTag: (NSInteger) tag;
- (void) _addLayerToSuperlayer;
- (void) _synchronizeSublayerOrder;
- (BOOL) _hasLayerBackedSubviewAfter: (NSView *) subview;
- (void) _updateLayerVisibility;
- (void) _removeLayerFromSuperlayer;
- (void) _createLayersInTreeIfNeeded;
- (void) _removeLayerBackedViewsFromTree;
- (void) _layerBackSubviewsOverLayerBackedSiblings;
- (void) _drawRectAndSubviews: (NSRect) rect;
- (void) _didChangeHiddenStateOfSubview: (NSView *) subview;
- (void) _installSafeAreaGuide: (NSLayoutGuide *) guide;
- (BOOL) _updateSafeAreaConstants;
- (void) _updateSafeAreaConstantsBelow;
@end

static void invalidateTransform(NSView *self);

@implementation _NSDisplayLinkTarget
- (instancetype)initWithOwner:(id)owner target:(id)target selector:(SEL)selector {
    if (!(self = [super init])) return nil;
    // A link made without a target, or with a selector the target does not implement, is a link that never calls back:
    // macOS returns such a link instead of raising (observed on 26.7.3 for the view, window and screen factories;
    // test: appkit-window-display-link).
    _owner = [[NSHashTable weakObjectsHashTable] retain];
    [_owner addObject:owner];
    if ([owner isKindOfClass:[NSScreen class]])
        _screen = [owner retain];
    _target = [target retain];
    _selector = selector;
    return self;
}
- (void)frame:(CADisplayLink *)link {
    if (_screen != nil) {
        if (_target != nil && _selector != NULL && [_target respondsToSelector:_selector])
            ((void (*)(id, SEL, id))objc_msgSend)(_target, _selector, link);
        return;
    }
    id owner = [_owner anyObject];
    BOOL isView = [owner isKindOfClass:[NSView class]];
    NSWindow *window = isView ? [owner window] : owner;
    if (owner && _target != nil && _selector != NULL && [_target respondsToSelector:_selector] &&
        !(isView && [owner isHiddenOrHasHiddenAncestor]) && [window isVisible] &&
        ![window isMiniaturized] && [window screen])
        ((void (*)(id, SEL, id))objc_msgSend)(_target, _selector, link);
}
// The refresh rate of the screen the owner's window is on (the main screen
// while it has none), in Hz.
- (double)refreshRate {
    if (_screen != nil)
        return 1.0 / [_screen minimumRefreshInterval];
    // The provider runs while the link is scheduled, possibly right before the
    // caller drops its last reference to the owner. Keep the autoreleased owner
    // from outliving that release.
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    id owner = [_owner anyObject];
    NSWindow *window = [owner isKindOfClass:[NSView class]] ? [owner window] : owner;
    NSScreen *screen = [window screen];
    if (screen == nil)
        screen = [NSScreen mainScreen];
    NSTimeInterval interval = [screen minimumRefreshInterval];
    [pool drain];
    return interval > 0 ? 1.0 / interval : 0;
}
- (CADisplayLink *)displayLink {
    CADisplayLink *link = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
    // The link follows the refresh rate of the screen the window is on; the
    // proxy only holds its owner weakly and is owned by the link.
#if __BLOCKS__
    [link _setRefreshRateProvider:^double {
        return [self refreshRate];
    }];
#endif /* __BLOCKS__ */
    return link;
}
- (void)dealloc {
    [_owner release];
    [_screen release];
    [_target release];
    [super dealloc];
}
@end

// What -[NSView _observerForChangesInGeometryInWindow:] returns: while it is alive, the block runs (with the view) once at the start
// and then after the frame or bounds of the view or of one of its ancestors changed, after the view or one of its ancestors was
// added to or removed from a superview, and after the window was resized. Moving the window alone does not run it.
// The observer does not keep the view alive.
// QUIRK: the block also runs once, at once, inside the call that makes the observer, and a move of the window that does not resize it
// does not run it. Not documented (a private method). Evidence: black-box observation on macOS 26.7.3 (tier 2): the call count of
// the block after creating the observer, after a frame, bounds, ancestor frame, sibling frame, window move and window resize
// change, after removing the view from its superview and after moving it to another one. macOS 10.14.4 has no such method.
// Test: appkit-view-geometry-observer.
static NSString *const NSViewMovedInWindowNotification = @"_NSViewMovedInWindowNotification";
static int gGeometryObserverCount;

// Told to every observer, by the view that was added to or removed from a superview; cheap while there are none.
static void postViewMovedInWindow(NSView *view) {
    if (__atomic_load_n(&gGeometryObserverCount, __ATOMIC_RELAXED) > 0)
        [[NSNotificationCenter defaultCenter] postNotificationName: NSViewMovedInWindowNotification object: view];
}

#if __BLOCKS__
@interface _NSViewGeometryObserver : NSObject {
    NSHashTable *_view;
    void (^_block)(NSView *);
}
- (instancetype) initWithView: (NSView *) view block: (void (^)(NSView *)) block;
@end

@implementation _NSViewGeometryObserver
- (instancetype) initWithView: (NSView *) view block: (void (^)(NSView *)) block {
    if ((self = [super init]) == nil)
        return nil;
    _view = [[NSHashTable weakObjectsHashTable] retain];
    [_view addObject: view];
    _block = [block copy];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    for (NSString *name in [NSArray arrayWithObjects: NSViewFrameDidChangeNotification, NSViewBoundsDidChangeNotification, NSViewMovedInWindowNotification,
                             NSWindowDidResizeNotification, nil])
        [center addObserver: self selector: @selector(_changed:) name: name object: nil];
    __atomic_fetch_add(&gGeometryObserverCount, 1, __ATOMIC_RELAXED);
    // The call at the start (QUIRK above).
    _block(view);
    return self;
}
- (void) _changed: (NSNotification *) note {
    NSView *view = [_view anyObject];
    id source = [note object];

    if (view == nil)
        return;
    if ([source isKindOfClass: [NSView class]] ? ![view isDescendantOf: source] : [view window] != source)
        return;
    _block(view);
}
- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    __atomic_fetch_sub(&gGeometryObserverCount, 1, __ATOMIC_RELAXED);
    [_view release];
    [_block release];
    [super dealloc];
}
@end
#endif /* __BLOCKS__ */

NSAppearance *NSAppearanceBeginCurrentDrawing(NSAppearance *appearance);
void NSAppearanceEndCurrentDrawing(NSAppearance *previous);
static void layoutInputsChanged(NSView *self);
static void viewLayoutChanged(NSView *self);
static NSMutableArray *installedViewLayoutGuides(NSView *view, BOOL create);

@interface NSView ()
- (BOOL) _isDetachedLayoutItem: (id) item;
- (void) _setDefaultLayoutPriorities;
- (void) _removeFromSuperviewSendingMoveHooks: (BOOL) moveHooks;
- (CGFloat) _printScaleOfOperation: (NSPrintOperation *) operation;
- (void) _dragImage: (NSImage *) image atWindowLocation: (NSPoint) location offset: (NSSize) offset event: (NSEvent *) event pasteboard: (NSPasteboard *) pasteboard source: (id) source slideBack: (BOOL) slideBack;
- (NSRect) _textOverhangRect;
- (void) _invalidateTextOverhang;
@end

// The view is the delegate of the backing layer it makes. The conformance is declared here and not by the public
// header, which would have to import QuartzCore: its -frame (a CGRect) would then be what a message to an id
// resolves to in code for the 32-bit slice, where NSRect and CGRect differ.
@interface NSView (NSViewLayerDelegate) <CALayerDelegate>
@end

// Key of the corner radius set with -_setCornerRadius:
static char cornerRadiusKey;

@implementation NSView (NSViewLayerDelegate)
@end

@interface NSWritingToolsCoordinator (NSViewOwnership)
- (void) _setView: (NSView *) view;
@end

@implementation NSView

// QUIRK: a new view needs its constraints updated and needs layout, so the first layout pass over it calls
// -updateConstraints once and -layout once, with no invalidation by the caller. Apps add their constraints
// in -updateConstraints and rely on that first call. Not documented. Evidence: black-box observation on
// macOS 26.1 and 26.7.3 and Mac OS X 10.14.4 (tier 2): a view made with -initWithFrame: or decoded from a keyed
// archive reports needsUpdateConstraints and needsLayout YES right after creation, in a parent that is not in a
// window and in a window, and the first layout pass calls each override once and clears both flags; later
// passes call neither.
// Test: tests/appkit-view-first-layout-pass.m (first pass counts; passes unchanged on those macOS versions)
static void markNewViewNeedsLayout(NSView *self) {
    NS_EXTRA(NSView, self)->_needsUpdateConstraints = YES;
    NS_EXTRA(NSView, self)->_needsLayout = YES;
    // A layout engine may still know a view that was at the same address.
    viewLayoutChanged(self);
}

// A view that has an identifier and invalidated its restorable state is asked to encode it
// when the window's state is saved.
- (void) invalidateRestorableState {
    NS_EXTRA(NSView, self)->_restorableStateInvalidated = YES;
    [super invalidateRestorableState];
}

// The solver gave a subview of this view a new frame: this view's -layout runs after the solve, for the
// -layout of a host that sets that subview's frame itself to answer after it.
- (void) _solverMovedSubview {
    NS_EXTRA(NSView, self)->_needsLayout = YES;
}

- (BOOL) _hasInvalidatedRestorableState {
    return NS_EXTRA(NSView, self)->_restorableStateInvalidated;
}

NS_EXTRA_SYNTHESIZE_COPY(NSView, identifier, _identifier, NSUserInterfaceItemIdentifier, identifier, setIdentifier:)
- (BOOL) translatesAutoresizingMaskIntoConstraints {
    return NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints;
}

- (void) setTranslatesAutoresizingMaskIntoConstraints: (BOOL) flag {
    if (NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints == flag)
        return;
    NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints = flag;
    layoutInputsChanged(self);
}

- (NSAppearance *) appearance {
    return NS_EXTRA(NSView, self)->_appearance;
}

- (void) setAppearance: (NSAppearance *) appearance {
    NSAppearance *previous = NS_EXTRA(NSView, self)->_appearance;
    if (appearance == previous)
        return;
    NS_EXTRA(NSView, self)->_appearance = [appearance retain];
    [previous release];
    // Not through the helper for this view: it skips a view with an appearance of its own.
    [self viewDidChangeEffectiveAppearance];
    [self setNeedsDisplay: YES];
    for (NSView *subview in [[[self subviews] copy] autorelease])
        propagateAppearanceChangeToView(subview);
}

// Until the application sets it, the property is YES for programs linked
// against SDK 10.15 or later and NO for older ones (the NSView.h documentation
// of the NSOpenGLSurfaceResolution category). A program's SDK version is what
// dyld reports for its executable.
- (BOOL) wantsBestResolutionOpenGLSurface {
    if (NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurfaceSet)
        return NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurface;
    return dyld_get_program_sdk_version() >= DYLD_MACOSX_VERSION_10_15;
}

- (void) setWantsBestResolutionOpenGLSurface: (BOOL) value {
    NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurface = value;
    NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurfaceSet = YES;
}

- (BOOL) wantsExtendedDynamicRangeOpenGLSurface {
    return NS_EXTRA(NSView, self)->_wantsExtendedDynamicRangeOpenGLSurface;
}

- (void) setWantsExtendedDynamicRangeOpenGLSurface: (BOOL) value {
    NS_EXTRA(NSView, self)->_wantsExtendedDynamicRangeOpenGLSurface = value;
}

static void configureLayerMask(NSView *self);
static inline void configureLayerGeometry(NSView *self);

static BOOL NSViewLayersEnabled = YES;
static BOOL NSShowAllViews = NO;
typedef struct {
    NSView *view;
    BOOL skippedCopy;
} LayerFullRedrawState;

static __thread LayerFullRedrawState currentLayerFullRedraw = { nil, NO };

static inline void markAncestorsHaveDirtyDescendant(NSView *view) {
    for (NSView *p = view->_superview; p != nil && !NS_EXTRA(NSView, p)->_hasDescendantNeedsDisplay; p = p->_superview)
        NS_EXTRA(NSView, p)->_hasDescendantNeedsDisplay = YES;
}

static IMP defaultNSViewDrawRectIMP;
static IMP defaultNSViewLockFocusIMP;
static IMP defaultNSViewLockFocusInContextIMP;
static IMP defaultNSViewUnlockFocusIMP;
static IMP defaultNSViewSetUpGStateIMP;

static BOOL viewUsesDefaultNoOpDrawRect(NSView *self) {
    Class cls = object_getClass(self);
    return defaultNSViewDrawRectIMP != NULL &&
           class_getMethodImplementation(cls, @selector(drawRect:)) == defaultNSViewDrawRectIMP &&
           class_getMethodImplementation(cls, @selector(lockFocus)) == defaultNSViewLockFocusIMP &&
           class_getMethodImplementation(cls, @selector(_lockFocusInContext:)) == defaultNSViewLockFocusInContextIMP &&
           class_getMethodImplementation(cls, @selector(unlockFocus)) == defaultNSViewUnlockFocusIMP &&
           class_getMethodImplementation(cls, @selector(setUpGState)) == defaultNSViewSetUpGStateIMP;
}

+ (void) initialize {
    if (self == [NSView class]) {
        defaultNSViewDrawRectIMP =
                class_getMethodImplementation(self, @selector(drawRect:));
        defaultNSViewLockFocusIMP =
                class_getMethodImplementation(self, @selector(lockFocus));
        defaultNSViewLockFocusInContextIMP =
                class_getMethodImplementation(self, @selector(_lockFocusInContext:));
        defaultNSViewUnlockFocusIMP =
                class_getMethodImplementation(self, @selector(unlockFocus));
        defaultNSViewSetUpGStateIMP =
                class_getMethodImplementation(self, @selector(setUpGState));
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    //NSViewLayersEnabled = [defaults boolForKey: @"NSViewLayersEnabled"];
    NSShowAllViews = [defaults boolForKey: @"NSShowAllViews"];
}

+ (BOOL) requiresConstraintBasedLayout {
    return NO;
}

- (NSColor *) _borderColorForNSShowAllViews {
    return [NSColor orangeColor];
}

+ (NSView *) focusView {
    return [NSCurrentFocusStack() lastObject];
}

+ (NSMenu *) defaultMenu {
    return nil;
}

// QUIRK: a class method +clipsToBounds exists besides the instance property and answers NO.
// Not documented. Evidence: black-box observation (tier 2) on macOS 26.7.3: class_getClassMethod()
// finds it (type encoding c16@0:8, the encoding of the instance method) and it answers NO. The class
// method does not exist on macOS 10.14.4. Test: appkit-view-menuitem-private-class-methods.m
+ (BOOL) clipsToBounds {
    return NO;
}

+ (NSFocusRingType) defaultFocusRingType {
    return NSFocusRingTypeExterior;
}

typedef struct __VFlags {
#ifdef __BIG_ENDIAN__
    unsigned int rotatedFromBase : 1;
    unsigned int rotatedOrScaledFromBase : 1;
    unsigned int autosizing : 6;
    unsigned int autoresizeSubviews : 1;
    unsigned int wantsGState : 1;
    unsigned int needsDisplay : 1;
    unsigned int validGState : 1;
    unsigned int newGState : 1;
    unsigned int noVerticalAutosizing : 1;
    unsigned int frameChangeNotesSuspended : 1;
    unsigned int needsFrameChangeNote : 1;
    unsigned int focusChangeNotesSuspended : 1;
    unsigned int boundsChangeNotesSuspended : 1;
    unsigned int needsBoundsChangeNote : 1;
    unsigned int removingWithoutInvalidation : 1;
    unsigned int interfaceStyle0 : 1;
    unsigned int needsDisplayForBounds : 1;
    unsigned int specialArchiving : 1;
    unsigned int interfaceStyle1 : 1;
    unsigned int retainCount : 6;
    unsigned int retainCountOverMax : 1;
    unsigned int aboutToResize : 1;
#else
    unsigned int aboutToResize : 1;
    unsigned int retainCountOverMax : 1;
    unsigned int retainCount : 6;
    unsigned int interfaceStyle1 : 1;
    unsigned int specialArchiving : 1;
    unsigned int needsDisplayForBounds : 1;
    unsigned int interfaceStyle0 : 1;
    unsigned int removingWithoutInvalidation : 1;
    unsigned int needsBoundsChangeNote : 1;
    unsigned int boundsChangeNotesSuspended : 1;
    unsigned int focusChangeNotesSuspended : 1;
    unsigned int needsFrameChangeNote : 1;
    unsigned int frameChangeNotesSuspended : 1;
    unsigned int noVerticalAutosizing : 1;
    unsigned int newGState : 1;
    unsigned int validGState : 1;
    unsigned int needsDisplay : 1;
    unsigned int wantsGState : 1;
    unsigned int autoresizeSubviews : 1;
    unsigned int autosizing : 6;
    unsigned int rotatedOrScaledFromBase : 1;
    unsigned int rotatedFromBase : 1;
#endif
} _VFlags;

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    if (coder.allowsKeyedCoding) {
        unsigned vFlags = 0;
        vFlags |= NS_EXTRA(NSView, self)->_autoresizingMask & 0x3f;
        vFlags |= NS_EXTRA(NSView, self)->_autoresizesSubviews ? 0x100 : 0;
        vFlags |= NS_EXTRA(NSView, self)->_NSViewHiddenFlag ? 0x80000000 : 0;
        // TODO: there are almost certainly more vFlags

        [coder encodeInt: vFlags forKey: @"NSvFlags"];
        [coder encodeRect: _frame forKey: @"NSFrame"];
        [coder encodeRect: _bounds forKey: @"NSBounds"];
        // A control has a tag of its own under this key.
        if (![self isKindOfClass: [NSControl class]])
            [coder encodeInt: NS_EXTRA(NSView, self)->_tag forKey: @"NSTag"];
        // TODO: do we need to order the subviews here in back-to-front order ourselves?
        [coder encodeObject: _subviews forKey: @"NSSubviews"];
        [coder encodeConditionalObject: _window forKey: @"NSWindow"];
        [coder encodeConditionalObject: _superview forKey: @"NSSuperview"];
        [coder encodeConditionalObject: [self nextKeyView] forKey: @"NSNextKeyView"];
        [coder encodeObject: NS_EXTRA(NSView, self)->_shadow forKey: @"NSViewShadow"];
        [coder encodeObject: NS_EXTRA(NSView, self)->_compositingFilter
                     forKey: @"NSViewCompositeFilter"];
        //[coder encodeObject: _backgroundFilters
        //             forKey: @"NSViewBackgroundFilters"];
        [coder encodeObject: NS_EXTRA(NSView, self)->_animations forKey: @"NSViewAnimations"];
        [coder encodeBool: NS_EXTRA(NSView, self)->_canDrawConcurrently
                   forKey: @"NSViewCanDrawConcurrently"];
        [coder encodeBool: NS_EXTRA(NSView, self)->_wantsLayer forKey: @"NSViewIsLayerTreeHost"];
        if (NS_EXTRA(NSView, self)->_hasExplicitLayerContentsRedrawPolicy)
            [coder encodeInteger: NS_EXTRA(NSView, self)->_layerContentsRedrawPolicy
                          forKey: @"NSViewLayerContentsRedrawPolicy"];
        [coder encodeObject: NS_EXTRA(NSView, self)->_contentFilters forKey: @"NSViewContentFilters"];
        [coder encodeBool: NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurface
                   forKey: @"NSViewWantsBestResolutionOpenGLSurface"];
        [coder encodeBool: NS_EXTRA(NSView, self)->_wantsExtendedDynamicRangeOpenGLSurface
                   forKey: @"NSViewWantsExtendedDynamicRangeOpenGLSurface"];

        // Auto Layout state, under the keys nibs use: a flag for views laid out by constraints,
        // the constraints that were set up in Interface Builder (the others are rebuilt by code),
        // and the content hugging and compression resistance priorities when they are not the
        // defaults, as {horizontal, vertical} sizes.
        if (![self translatesAutoresizingMaskIntoConstraints])
            [coder encodeBool: YES forKey: @"NSDoNotTranslateAutoresizingMask"];
        NSMutableArray *archivedConstraints = nil;
        for (NSLayoutConstraint *constraint in [self constraints]) {
            if ([constraint shouldBeArchived]) {
                if (archivedConstraints == nil)
                    archivedConstraints = [NSMutableArray array];
                [archivedConstraints addObject: constraint];
            }
        }
        if (archivedConstraints != nil)
            [coder encodeObject: archivedConstraints forKey: @"NSViewConstraints"];
        // The window adds its content layout guide again by itself.
        NSMutableArray *archivedGuides = [NSMutableArray array];
        for (NSLayoutGuide *guide in [self layoutGuides]) {
            if (![[guide identifier] isEqual: @"NSWindowContentLayoutGuide"])
                [archivedGuides addObject: guide];
        }
        if ([archivedGuides count] != 0)
            [coder encodeObject: archivedGuides forKey: @"NSViewLayoutGuides"];
        NSSize hugging = NSMakeSize([self contentHuggingPriorityForOrientation: NSLayoutConstraintOrientationHorizontal],
                                    [self contentHuggingPriorityForOrientation: NSLayoutConstraintOrientationVertical]);
        if (hugging.width != [self _defaultContentHuggingPriorityForOrientation: NSLayoutConstraintOrientationHorizontal] ||
            hugging.height != [self _defaultContentHuggingPriorityForOrientation: NSLayoutConstraintOrientationVertical])
            [coder encodeObject: NSStringFromSize(hugging) forKey: @"NSHuggingPriority"];
        NSSize compression = NSMakeSize([self contentCompressionResistancePriorityForOrientation: NSLayoutConstraintOrientationHorizontal],
                                        [self contentCompressionResistancePriorityForOrientation: NSLayoutConstraintOrientationVertical]);
        if (compression.width != NSLayoutPriorityDefaultHigh || compression.height != NSLayoutPriorityDefaultHigh)
            [coder encodeObject: NSStringFromSize(compression) forKey: @"NSAntiCompressionPriority"];
    } else {
        [NSException raise: NSInvalidArchiveOperationException
                    format: @"TODO: support unkeyed encoding in NSView"];
    }
}

// The Auto Layout state of a view archive: the translation of the autoresizing mask, the content
// priorities and the constraints. It is shared with NSCustomView, which makes a view of a custom
// class from the archive of a stand-in.
- (void) _decodeAutoLayoutStateFromKeyedCoder: (NSKeyedUnarchiver *) coder {
    // Auto Layout state. The nib key is the inverse of the property, and is only there for views
    // that are laid out by constraints.
    if ([coder containsValueForKey: @"NSDoNotTranslateAutoresizingMask"])
        NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints =
                ![coder decodeBoolForKey: @"NSDoNotTranslateAutoresizingMask"];
    if ([coder containsValueForKey: @"NSHuggingPriority"]) {
        NSSize priorities = NSSizeFromString([coder decodeObjectForKey: @"NSHuggingPriority"]);

        [self setContentHuggingPriority: priorities.width forOrientation: NSLayoutConstraintOrientationHorizontal];
        [self setContentHuggingPriority: priorities.height forOrientation: NSLayoutConstraintOrientationVertical];
    }
    if ([coder containsValueForKey: @"NSAntiCompressionPriority"]) {
        NSSize priorities = NSSizeFromString([coder decodeObjectForKey: @"NSAntiCompressionPriority"]);

        [self setContentCompressionResistancePriority: priorities.width
                                       forOrientation: NSLayoutConstraintOrientationHorizontal];
        [self setContentCompressionResistancePriority: priorities.height
                                       forOrientation: NSLayoutConstraintOrientationVertical];
    }
    // The layout guides a nib archives under a view (NSViewLayoutGuides, as macOS 26.1 archives them) belong to it.
    // A guide left without an owning view still takes part in the constraints that name it, and the layout raises.
    // Test: tests/appkit-nib-view-layout-guides.m
    // macOS 26.7.3 adopts an archived guide with this identifier as the safe area guide (and raises for an unlocked one,
    // which is adopted here). The archive stores none of its constraints. Test: tests/appkit-nib-safe-area-guide.m
    for (NSLayoutGuide *guide in [coder decodeObjectForKey: @"NSViewLayoutGuides"]) {
        if (NS_EXTRA(NSView, self)->_safeAreaGuide == nil &&
            [[guide identifier] isEqual: @"NSViewSafeAreaLayoutGuide"])
            [self _installSafeAreaGuide: guide];
        else
            [self addLayoutGuide: guide];
    }

    // The items of the constraints are this view and its subviews, which are decoded by now, and the
    // views a stack view detached while it was decoded. A detached view is not in the view hierarchy,
    // and removing a view from its superview removes the constraints that refer to it
    // (NSView -removeFromSuperview, developer.apple.com), so those constraints are not installed. Any
    // item in a hierarchy of its own is treated so, not only a view a stack view detached.
    // Test: appkit-view-decode-constraint-detached-item.m
    // A view's constraints are decoded before the subviews that a subclass decodes after this (the content view
    // of a box, which the box adds when it has decoded it), so they can refer to items that are not in the
    // hierarchy yet. Those are installed once the nib has connected its objects (-_installPendingDecodedConstraints,
    // called by NSNib), if the items have joined the hierarchy by then.
    for (NSLayoutConstraint *constraint in [coder decodeObjectForKey: @"NSViewConstraints"]) {
        if ([self _isDetachedLayoutItem: [constraint firstItem]] ||
            [self _isDetachedLayoutItem: [constraint secondItem]]) {
            NSLog(@"Decoded constraint not installed (yet), an item is outside the view hierarchy: %@ (items %@ and %@)",
                  constraint, [[constraint firstItem] class], [[constraint secondItem] class]);
            if (NS_EXTRA(NSView, self)->_pendingDecodedConstraints == nil)
                NS_EXTRA(NSView, self)->_pendingDecodedConstraints = [NSMutableArray new];
            [NS_EXTRA(NSView, self)->_pendingDecodedConstraints addObject: constraint];
        } else
            [self addConstraint: constraint];
    }
}

// Installs the decoded constraints that waited for their items to join the view's hierarchy: the nib is
// decoded completely by now. A constraint whose items are still in a hierarchy of their own stays out, as any
// constraint that refers to a detached view.
- (void) _installPendingDecodedConstraints {
    NSMutableArray *pending = NS_EXTRA(NSView, self)->_pendingDecodedConstraints;

    if (pending == nil)
        return;
    for (NSLayoutConstraint *constraint in [[pending copy] autorelease]) {
        if (![self _isDetachedLayoutItem: [constraint firstItem]] &&
            ![self _isDetachedLayoutItem: [constraint secondItem]]) {
            [pending removeObject: constraint];
            [self addConstraint: constraint];
        }
    }
    if ([pending count] == 0) {
        [pending release];
        NS_EXTRA(NSView, self)->_pendingDecodedConstraints = nil;
    }
}

// The view a constraint item is, or belongs to.
static id viewOfLayoutItem(id item) {
    return [item isKindOfClass: [NSLayoutGuide class]] ? [(NSLayoutGuide *) item owningView] : item;
}

- (BOOL) _isDetachedLayoutItem: (id) item {
    NSView *view = viewOfLayoutItem(item);

    if (![view isKindOfClass: [NSView class]])
        return NO;
    NSView *top = view, *myTop = self;
    while ([top superview] != nil)
        top = [top superview];
    while ([myTop superview] != nil)
        myTop = [myTop superview];
    return top != myTop;
}

// The attributes of a view that a custom view of a nib also hands to the view of the custom class. Only the keys
// in the archive are applied, so that what -initWithFrame: of the class set up stays otherwise.
- (void) _decodeViewAttributesFromKeyedCoder: (NSKeyedUnarchiver *) keyed {
    // An archive without the key leaves the SDK-dependent default.
    if ([keyed containsValueForKey: @"NSViewWantsBestResolutionOpenGLSurface"]) {
        NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurface = [keyed
                decodeBoolForKey: @"NSViewWantsBestResolutionOpenGLSurface"];
        NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurfaceSet = YES;
    }
    if ([keyed containsValueForKey: @"NSViewWantsExtendedDynamicRangeOpenGLSurface"])
        NS_EXTRA(NSView, self)->_wantsExtendedDynamicRangeOpenGLSurface = [keyed
                decodeBoolForKey: @"NSViewWantsExtendedDynamicRangeOpenGLSurface"];

    if ([keyed containsValueForKey: @"NSNextKeyView"])
        [self setNextKeyView: [keyed decodeObjectForKey: @"NSNextKeyView"]];

    if ([keyed containsValueForKey: @"NSViewShadow"])
        [self setShadow: [keyed decodeObjectForKey: @"NSViewShadow"]];

    if ([keyed containsValueForKey: @"NSViewCompositeFilter"])
        [self setCompositingFilter: [keyed decodeObjectForKey: @"NSViewCompositeFilter"]];

    if ([keyed containsValueForKey: @"NSViewBackgroundFilters"])
        [self setBackgroundFilters: [keyed decodeObjectForKey: @"NSViewBackgroundFilters"]];

    if ([keyed containsValueForKey: @"NSViewContentFilters"]) {
        [NS_EXTRA(NSView, self)->_contentFilters release];
        NS_EXTRA(NSView, self)->_contentFilters = [[keyed decodeObjectForKey: @"NSViewContentFilters"] retain];
    }

    if ([keyed containsValueForKey: @"NSViewAnimations"])
        [self setAnimations: [keyed decodeObjectForKey: @"NSViewAnimations"]];

    NSString *identifierKey = nil;
    for (NSString *key in [NSArray arrayWithObjects: @"NSUserInterfaceItemIdentifier", @"NSReuseIdentifierKey", @"NSIdentifier", nil]) {
        if (identifierKey == nil && [keyed containsValueForKey: key])
            identifierKey = key;
    }
    if (identifierKey != nil) {
        [NS_EXTRA(NSView, self)->_identifier release];
        NS_EXTRA(NSView, self)->_identifier = [[keyed decodeObjectForKey: identifierKey] copy];
    }

    if ([keyed containsValueForKey: @"NSViewCanDrawConcurrently"])
        [self setCanDrawConcurrently: [keyed decodeBoolForKey: @"NSViewCanDrawConcurrently"]];
}

// A new view has no link to clear. Clearing it would ask the window, and an archive can hold another object in its place.
static void setDecodedNextKeyView(NSView *self, NSView *next) {
    if (next != nil)
        [self setNextKeyView: next];
}

- initWithCoder: (NSCoder *) coder {
    // Decoding the next responder (the superview) can decode the whole
    // hierarchy around this view, and the superview then creates the layer of
    // this still unfinished view from its alpha value. A nib that refers to a
    // control before its superview (as the connectors of user defined runtime
    // attributes do) reaches that state, so the alpha value must be set before
    // the superclass decodes anything.
    NS_EXTRA(NSView, self)->_alphaValue = 1.0;
    [super initWithCoder: coder];

    // The defaults; the Auto Layout state of the archive is decoded below.
    NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints = YES;
    NS_EXTRA(NSView, self)->_allowedTouchTypes = NSTouchTypeMaskDirect;
    [self _setDefaultLayoutPriorities];
    markNewViewNeedsLayout(self);

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        unsigned vFlags = [keyed decodeIntForKey: @"NSvFlags"];

        _frame = NSZeroRect;
        if ([keyed containsValueForKey: @"NSFrame"])
            _frame = [keyed decodeRectForKey: @"NSFrame"];
        else if ([keyed containsValueForKey: @"NSFrameSize"])
            _frame.size = [keyed decodeSizeForKey: @"NSFrameSize"];

        if ([keyed containsValueForKey: @"NSBounds"]) {
            _bounds = [keyed decodeRectForKey: @"NSBounds"];
        } else {
            _bounds.origin = NSMakePoint(0, 0);
            _bounds.size = _frame.size;
        }
        _window = nil;
        _superview = nil;
        _subviews = [NSMutableArray new];
        NS_EXTRA(NSView, self)->_postsNotificationOnFrameChange = YES;
        NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange = YES;
        NS_EXTRA(NSView, self)->_autoresizingMask = vFlags & 0x3F;
        if ([keyed containsValueForKey: @"NSvFlags"])
            NS_EXTRA(NSView, self)->_autoresizesSubviews = (vFlags & 0x100) ? YES : NO;
        // Despite the fact it appears _autoresizesSubviews is encoded in the
        // flags, it should always be ON
        // *** Do not turn off or base on the flags unless you have an
        // alternative for enabling it when it should be.
        NS_EXTRA(NSView, self)->_autoresizesSubviews = YES;
        NS_EXTRA(NSView, self)->_NSViewHiddenFlag = (vFlags & 0x80000000) ? YES : NO;
        NS_EXTRA(NSView, self)->_tag = 0; // IB assigns a default tag id of 0 - which is different from
                  // the default in the docs.
        if ([keyed containsValueForKey: @"NSTag"])
            NS_EXTRA(NSView, self)->_tag = [keyed decodeIntForKey: @"NSTag"];

        // Subviews come in from the nib in back to front order
        [_subviews
                addObjectsFromArray: [keyed decodeObjectForKey: @"NSSubviews"]];
        [_subviews
                makeObjectsPerformSelector: @selector(viewWillMoveToSuperview:)
                                withObject: self];
        [_subviews makeObjectsPerformSelector: @selector(_setSuperview:)
                                   withObject: self];
        [_subviews
                makeObjectsPerformSelector: @selector(viewDidMoveToSuperview)];

        _window = [keyed decodeObjectForKey: @"NSWindow"];
        _superview = [keyed decodeObjectForKey: @"NSSuperview"];
        // -_setSuperview: will not see a change, and a safe area guide may have cached transforms of a partial chain.
        invalidateTransform(self);
        [self _decodeViewAttributesFromKeyedCoder: keyed];

        [self _decodeAutoLayoutStateFromKeyedCoder: keyed];

        NS_EXTRA(NSView, self)->_needsDisplay = YES;
        markAncestorsHaveDirtyDescendant(self);
        NS_EXTRA(NSView, self)->_layerContentsRedrawPolicy = NSViewLayerContentsRedrawOnSetNeedsDisplay;
        NS_EXTRA(NSView, self)->_hasExplicitLayerContentsRedrawPolicy = NO;
        if ([keyed containsValueForKey: @"NSViewLayerContentsRedrawPolicy"])
            [self setLayerContentsRedrawPolicy: [keyed decodeIntegerForKey: @"NSViewLayerContentsRedrawPolicy"]];
        NS_EXTRA(NSView, self)->_invalidRectCount = 0;
        NS_EXTRA(NSView, self)->_invalidRects = NULL;
        NS_EXTRA(NSView, self)->_trackingAreas = [[NSMutableArray alloc] init];
        BOOL hadLayer = (_layer != nil);
        [self setWantsLayer:
                        [keyed decodeBoolForKey: @"NSViewIsLayerTreeHost"]];
        if (_layer == nil && [_superview layer] != nil) {
            [self _createLayersInTreeIfNeeded];
            [_superview _synchronizeSublayerOrder];
        } else if (hadLayer && _layer != nil) {
            configureLayerGeometry(self);
            configureLayerMask(self);
            [self _updateLayerVisibility];
            [_subviews makeObjectsPerformSelector: @selector(_createLayersInTreeIfNeeded)];
            [self _synchronizeSublayerOrder];
        } else if (_layer != nil) {
            [self _synchronizeSublayerOrder];
        }
    } else {
        NSInteger version = [coder versionForClassName: @"NSView"];

        union {
            _VFlags vf;
            uint32_t value;
        } vflags;

        vflags.value = 0;

        if (version <= 16) {
            float dummy;
            [coder decodeValuesOfObjCTypes: "f", &dummy];

            _frame = [coder decodeRect];
            _bounds = [coder decodeRect];
            _superview = [coder decodeObject];
            _window = [coder decodeObject];

            unsigned short flags1, flags2;
            id obj;

            [coder decodeValuesOfObjCTypes: "@ss@", &_subviews, &flags1,
                                            &flags2, &obj];
            [obj release];

            vflags.vf.rotatedFromBase = (flags1 & 0x400) != 0;
            vflags.vf.rotatedOrScaledFromBase = vflags.vf.validGState =
                    (flags1 & 0x200) != 0;
            vflags.vf.autosizing = (flags2 & 0xFC00) >> 10;
            vflags.vf.autoresizeSubviews = (flags2 & 0x200) != 0;
            vflags.vf.wantsGState = (flags2 & 0x10) != 0;

            if (version < 1) {
                // macOS reads the version 1 layout before refusing it.
                [NSException raise: @"NSObjectInaccessibleException"
                            format: @"-[NSView initWithCoder:]: found NSView object version %ld; cannot unarchive NSView versions less than 1.",
                                    (long) version];
            }
        } else if (version <= 40) {
            _frame = [coder decodeRect];
            _bounds = [coder decodeRect];

            _superview = [coder decodeObject];
            _window = [coder decodeObject];

            id dummy, frameMatrix;
            [coder decodeValuesOfObjCTypes: "@@@@", &_subviews, &dummy,
                                            &frameMatrix, &NS_EXTRA(NSView, self)->_draggedTypes];
            [dummy release];
            [frameMatrix release];

            // Four flag bytes (five from version 25): rotated, rotated or
            // scaled, the autoresizing mask, whether subviews autoresize.
            // The fifth byte is read and kept out of the way: no property
            // that is observable on macOS changes with it.
            uint8_t flags1 = 0, flags2 = 0, flags3 = 0, flags4 = 0, flags5 = 0;
            [coder decodeValuesOfObjCTypes: "c", &flags1];
            [coder decodeValuesOfObjCTypes: "c", &flags2];
            [coder decodeValuesOfObjCTypes: "c", &flags3];
            [coder decodeValuesOfObjCTypes: "c", &flags4];

            vflags.vf.rotatedFromBase = flags1 & 1;
            vflags.vf.rotatedOrScaledFromBase = flags2 & 1;
            vflags.vf.autosizing = flags3 & 0x3F;
            vflags.vf.autoresizeSubviews = flags4 & 1;

            if (version >= 25) {
                [coder decodeValuesOfObjCTypes: "c", &flags5];
                setDecodedNextKeyView(self, [coder decodeObject]);
                // A second object follows the next key view; macOS keeps it
                // in a place that is not visible through the public API.
                [coder decodeObject];
            }
        } else {
            int flags;
            [coder decodeValuesOfObjCTypes: "i", &flags];

            vflags.value = flags & 0xFFC00000;

            id drawMatrix, frameMatrix;

            float fx, fy, fw, fh;
            float bx, by, bw, bh;
            [coder decodeValuesOfObjCTypes: "@@@@ffffffff", &_subviews,
                                            &drawMatrix, &frameMatrix, &NS_EXTRA(NSView, self)->_draggedTypes,
                                            &fx, &fy, &fw, &fh, &bx, &by, &bw,
                                            &bh];

            // Discard for now
            [drawMatrix release];
            [frameMatrix release];

            _frame = NSMakeRect(fx, fy, fw, fh);
            _bounds = NSMakeRect(bx, by, bw, bh);

            _superview = [coder decodeObject];
            _window = [coder decodeObject];
            setDecodedNextKeyView(self, [coder decodeObject]);
            [coder decodeObject];
        }

        // Archives hold the subviews in an immutable or mutable array; the
        // view mutates its own.
        {
            NSMutableArray *subviews = [[NSMutableArray alloc] initWithArray: _subviews];

            [_subviews release];
            _subviews = subviews;
        }

        NS_EXTRA(NSView, self)->_autoresizingMask = vflags.vf.autosizing;
        NS_EXTRA(NSView, self)->_autoresizesSubviews = vflags.vf.autoresizeSubviews;
        if ([_subviews count] > 0) {
            NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay = YES;
            markAncestorsHaveDirtyDescendant(self);
        }
    }

    return self;
}

- init {
    return [self initWithFrame: NSZeroRect];
}

- initWithFrame: (NSRect) frame {
    _frame = frame;
    _bounds.origin = NSMakePoint(0, 0);
    _bounds.size = frame.size;
    _window = nil;
    NS_EXTRA(NSView, self)->_menu = nil;
    _superview = nil;
    _subviews = [NSMutableArray new];
    NS_EXTRA(NSView, self)->_postsNotificationOnFrameChange = YES;
    NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange = YES;
    NS_EXTRA(NSView, self)->_autoresizesSubviews = YES;
    NS_EXTRA(NSView, self)->_autoresizingMask = NSViewNotSizable;
    NS_EXTRA(NSView, self)->_tag = -1; // according to the docs - loading from a nib gets a default of
               // 0.
    NS_EXTRA(NSView, self)->_needsDisplay = YES;
    NS_EXTRA(NSView, self)->_layerContentsRedrawPolicy = NSViewLayerContentsRedrawOnSetNeedsDisplay;
    NS_EXTRA(NSView, self)->_hasExplicitLayerContentsRedrawPolicy = NO;
    NS_EXTRA(NSView, self)->_invalidRectCount = 0;
    NS_EXTRA(NSView, self)->_invalidRects = NULL;
    NS_EXTRA(NSView, self)->_trackingAreas = [[NSMutableArray alloc] init];

    NS_EXTRA(NSView, self)->_validTransforms = NO;
    NS_EXTRA(NSView, self)->_transformFromWindow = CGAffineTransformIdentity;
    NS_EXTRA(NSView, self)->_transformToWindow = CGAffineTransformIdentity;
    NS_EXTRA(NSView, self)->_transformToLayer = CGAffineTransformIdentity;

    // according to some Apple sample code ("Creating a Custom Metal View"),
    // it's valid for a subclass of NSView to set `wantsLayer` before invoking the superclass `initWithFrame:`.
    // thus, we might have a layer context already but with an incorrect frame.
    [NS_EXTRA(NSView, self)->_layerContext setFrame: _frame];

    NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints = YES;
    NS_EXTRA(NSView, self)->_alphaValue = 1.0;
    NS_EXTRA(NSView, self)->_allowedTouchTypes = NSTouchTypeMaskDirect;
    [self _setDefaultLayoutPriorities];
    markNewViewNeedsLayout(self);

    return self;
}

- (void) dealloc {
    [NSLayoutConstraint deactivateConstraints:[self constraints]];

    // Do this first?
    [self _unbindAllBindings];

    // Registers of the weak links must not outlive the storage
    objc_storeWeak((id *) &NS_EXTRA(NSView, self)->_nextKeyView, nil);
    objc_storeWeak((id *) &NS_EXTRA(NSView, self)->_previousKeyView, nil);

    _window = nil;
    [NS_EXTRA(NSView, self)->_menu release];

    _superview = nil;
    [_subviews makeObjectsPerformSelector: @selector(_setSuperview:)
                               withObject: nil];

    [_subviews release];
    [NS_EXTRA(NSView, self)->_draggedTypes release];
    [NS_EXTRA(NSView, self)->_trackingAreas release];
    [NS_EXTRA(NSView, self)->_contentFilters release];
    [NS_EXTRA(NSView, self)->_maskView release];
    [NS_EXTRA(NSView, self)->_constraints makeObjectsPerformSelector: @selector(_detachFromOwner:) withObject: self];
    [NS_EXTRA(NSView, self)->_constraints release];
    [NS_EXTRA(NSView, self)->_pendingDecodedConstraints release];
    [NS_EXTRA(NSView, self)->_pressureConfiguration release];
    // The application may keep the guides longer than the view.
    [NS_EXTRA(NSView, self)->_layoutMarginsGuide setOwningView: nil];
    [NS_EXTRA(NSView, self)->_layoutMarginsGuide release];
    [NS_EXTRA(NSView, self)->_marginsTopConstraint release];
    [NS_EXTRA(NSView, self)->_safeAreaGuide setOwningView: nil];
    [NS_EXTRA(NSView, self)->_safeAreaGuide release];
    [NS_EXTRA(NSView, self)->_safeAreaConstraints release];

    if (NS_EXTRA(NSView, self)->_invalidRects != NULL)
        NSZoneFree(NULL, NS_EXTRA(NSView, self)->_invalidRects);

    if (NS_EXTRA(NSView, self)->_rectsBeingRedrawn != NULL) {
        NSZoneFree(NULL, NS_EXTRA(NSView, self)->_rectsBeingRedrawn);
    }
    if ([_layer delegate] == self)
        [_layer setDelegate: nil];
    [_layer release];

    [NS_EXTRA(NSView, self)->_layerContext invalidate];
    [NS_EXTRA(NSView, self)->_layerContext release];

    [NS_EXTRA(NSView, self)->_identifier release];
    for (NSGestureRecognizer *recognizer in NS_EXTRA(NSView, self)->_gestureRecognizers)
        [recognizer _setView: nil];
    [NS_EXTRA(NSView, self)->_gestureRecognizers release];
    // The provider's own -dealloc may call the setter back on this view, so the field is cleared before the release.
    id provider = NS_EXTRA(NSView, self)->_appIntentsIntelligenceProvider;
    NS_EXTRA(NSView, self)->_appIntentsIntelligenceProvider = nil;
    [provider release];
    // The coordinator's reference to its view is weak and clears by itself.
    NSWritingToolsCoordinator *coordinator = NS_EXTRA(NSView, self)->_writingToolsCoordinator;
    NS_EXTRA(NSView, self)->_writingToolsCoordinator = nil;
    [coordinator release];

    [NS_EXTRA(NSView, self)->_appearance release];
    NS_EXTRA_FREE(NSView, self);
    [super dealloc];
}

static void noteSafeAreaGuideInSubtree(NSView *view) {
    for (; view != nil && !NS_EXTRA(NSView, view)->_hasSafeAreaGuideInSubtree; view = [view superview])
        NS_EXTRA(NSView, view)->_hasSafeAreaGuideInSubtree = YES;
}

static void invalidateTransform(NSView *self) {
    NS_EXTRA(NSView, self)->_validTransforms = NO;
    NS_EXTRA(NSView, self)->_validTrackingAreas = NO;

    for (NSView *check in self->_subviews)
        invalidateTransform(check);
}

static CGAffineTransform rotationTransformForDegrees(CGFloat degrees) {
    CGFloat s, c;
    if (degrees == 0)
        return CGAffineTransformIdentity;
    if (degrees == 90 || degrees == -270) {
        c = 0; s = 1;
    } else if (degrees == 180 || degrees == -180) {
        c = -1; s = 0;
    } else if (degrees == 270 || degrees == -90) {
        c = 0; s = -1;
    } else {
        double rad = degrees * (M_PI / 180.0);
        c = (CGFloat) cos(rad);
        s = (CGFloat) sin(rad);
    }
    return CGAffineTransformMake(c, s, -s, c, 0, 0);
}

static CGAffineTransform concatViewTransform(CGAffineTransform result,
                                             NSView *view, NSView *superview,
                                             BOOL doFrame, BOOL flip,
                                             CGFloat frameRotation)
{
    NSRect bounds = [view bounds];
    NSRect frame = [view frame];

    if (doFrame) {
        result = CGAffineTransformTranslate(result, frame.origin.x,
                                            frame.origin.y);
        if (frameRotation != 0)
            result = CGAffineTransformConcat(
                    rotationTransformForDegrees(frameRotation), result);
    }

    if (NS_EXTRA(NSView, view)->_hasBoundsTransform) {
        if (flip) {
            CGAffineTransform flipTransform =
                    CGAffineTransformMake(1, 0, 0, -1, 0, frame.size.height);
            result = CGAffineTransformConcat(flipTransform, result);
        }
        return CGAffineTransformConcat(
                NS_EXTRA(NSView, view)->_boundsToFrameTransform, result);
    }

    // Apply bounds scaling to fit in the frame
    // Empty bounds have no defined scale on that axis. Preserve translation
    // and the other axis rather than introducing 0/0 into the view hierarchy.
    CGFloat scaleX = NSWidth(bounds) == 0 ? 1 : NSWidth(frame) / NSWidth(bounds);
    CGFloat scaleY = NSHeight(bounds) == 0 ? 1 : NSHeight(frame) / NSHeight(bounds);
    CGAffineTransform scale =
            CGAffineTransformMakeScale(scaleX, scaleY);
    result = CGAffineTransformConcat(scale, result);

    if (flip) {
        CGAffineTransform flip =
                CGAffineTransformMake(1, 0, 0, -1, 0, bounds.size.height);

        result = CGAffineTransformConcat(flip, result);
    }
    result = CGAffineTransformTranslate(result, -bounds.origin.x,
                                        -bounds.origin.y);

    return result;
}

- (CGAffineTransform) createTransformToWindow {
    CGAffineTransform result;
    NSView *superview = [self superview];
    BOOL doFrame = YES;
    BOOL flip;

    if (superview == nil) {
        result = CGAffineTransformIdentity;
        flip = [self isFlipped];
    } else {
        result = [superview transformToWindow];
        flip = ([self isFlipped] != [superview isFlipped]);
    }

    result = concatViewTransform(result, self, superview, doFrame, flip,
                                 NS_EXTRA(NSView, self)->_frameRotation);

    return result;
}

- (CGAffineTransform) createTransformToLayer {
    CGAffineTransform result = CGAffineTransformIdentity;
    NSRect bounds = [self bounds];

    if (NS_EXTRA(NSView, self)->_hasBoundsTransform) {
        if ([self isFlipped]) {
            CGAffineTransform flip =
                    CGAffineTransformMake(1, 0, 0, -1, 0, _frame.size.height);
            result = CGAffineTransformConcat(flip, result);
        }
        return CGAffineTransformConcat(
                NS_EXTRA(NSView, self)->_boundsToFrameTransform, result);
    }

    if ([self isFlipped]) {
        CGAffineTransform flip =
                CGAffineTransformMake(1, 0, 0, -1, 0, bounds.size.height);

        result = CGAffineTransformConcat(flip, result);
    }
    result = CGAffineTransformTranslate(result, -bounds.origin.x,
                                        -bounds.origin.y);

    return result;
}

- (NSRect) calculateVisibleRect {
    if ([self isHiddenOrHasHiddenAncestor])
        return NSZeroRect;

    if ([self superview] == nil)
        return [self bounds];
    else {
        NSRect result = [[self superview] visibleRect];

        result = [self convertRect: result fromView: [self superview]];

        result = NSIntersectionRect(result, [self bounds]);

        return result;
    }
}

// Which layer geometry the layers of the views have: the layout of the old AppKit, where it never sets geometryFlipped and
// mirrors the position of a layer by hand in a flipped superview, or the layout of today's one, where every layer has the frame
// of its view and geometryFlipped marks a view whose flipping differs from its superview's. The program's linked SDK decides.
// QUIRK: macOS chooses the layout by the SDK the program was linked against, which the public API does not document. Evidence:
// black-box observation of the layer of a flipped and of a plain view in layer-backed trees of several shapes (tier 2): on
// macOS 10.14.4 (x86_64 and i386) a program linked against SDK 10.7 or earlier gets the old layout, one linked against SDK 10.8
// to 26.0 the new layout; on macOS 26.7.3 programs linked against SDK 10.6 to 26.0 all get the new one. The old layout is
// followed for the SDKs where Mojave has it, as the older system is the wider one. A program that records no SDK version counts
// as old.
// Tests: appkit-layer-flipped-geometry-sdk (both layouts, selected by the SDK it is linked against),
// appkit-layer-flipped-superview and appkit-layer-flipped-view-own-layer (the old layout).
static BOOL layersUseGeometryFlipped(void) {
    static BOOL decided, value;

    if (!decided) {
        value = NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_10_8);
        decided = YES;
    }
    return value;
}

// Places the layer in its superlayer. In the old layout the layer has its y axis pointing up, so in the layer of a
// flipped superview the layer is mirrored within the superview's bounds: it hangs from its top-left corner (anchor point 0, 1),
// which goes to where the view's frame origin is on screen.
// QUIRK: the old layout places sublayers in a flipped superview like this, and
// the sublayers keep their positions when their own view is flipped. The new one
// instead keeps every layer frame equal to the view frame and sets
// geometryFlipped on the layer of a view whose flipping differs from its
// superview's (see layersUseGeometryFlipped, which picks one of the two and
// has the evidence). Both put the subviews in the same places on screen. Where the flipped superview's bounds
// origin is not zero, the mirroring here also takes that origin in, as the
// superview's layer has the same bounds as the view.
// Test: tests/appkit-layer-flipped-superview.m
static void configureLayerPosition(NSView *self) {
    CALayer *layer = self->_layer;
    NSView *superview = self->_superview;

    if (layer == nil)
        return;

    if (layersUseGeometryFlipped()) {
        // The layer is where the view's frame is, in the coordinates of the superview's layer, which have the flipping of
        // the superview, and the layer is flipped back when the view's own coordinates differ from those. The root of a layer
        // tree that has a native window of its own is placed by that window, which is at the view's place.
        BOOL root = NS_EXTRA(NSView, self)->_layerContext != nil;
        BOOL superFlipped = !root && [layer superlayer] != nil && superview != nil && [superview isFlipped];

        [layer setAnchorPoint: CGPointMake(0, 0)];
        [layer setPosition: root ? CGPointMake(0, 0) : self->_frame.origin];
        [layer setGeometryFlipped: [self isFlipped] != superFlipped];
    } else if ([layer superlayer] == nil) {
        [layer setAnchorPoint: CGPointMake(0, 0)];
        [layer setPosition: CGPointMake(0, 0)];
    } else if (superview != nil && [superview isFlipped]) {
        NSRect superBounds = superview->_bounds;

        [layer setAnchorPoint: CGPointMake(0, 1)];
        [layer setPosition: CGPointMake(NSMinX(self->_frame),
                                        2 * NSMinY(superBounds) + NSHeight(superBounds) - NSMinY(self->_frame))];
    } else {
        [layer setAnchorPoint: CGPointMake(0, 0)];
        [layer setPosition: self->_frame.origin];
    }
}

// -setFrameTransform: turns the view about its frame origin, in the coordinates of its superview. The layer turns about its
// anchor point, which is the layer's position (see configureLayerPosition), so the transform is the layer's own. In the new
// layout the layer is placed in the coordinates of the superview's layer, which have the superview's flipping, so the
// transform is the view's. In the old layout layer coordinates have their y axis pointing up, so for the layer of a
// view in a flipped superview the transform is mirrored (F * M * F, F = scale(1, -1)): a quarter turn then still goes the same
// way on the screen, and a translation along y still goes down.
// QUIRK: the origin of the view stays where it is and the rest turns about it, not the center of the view. Not documented (a
// private method). Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2): a 40 x 20 view with its frame origin at (100, 100)
// in an unflipped and in a flipped superview, turned by a quarter turn, covers x 80..100 and 40 points of y starting at the
// origin (up in the unflipped superview, down in the flipped one), which is the box a turn about the frame origin gives; a
// translation of 10 in y moves it 10 up, or 10 down in the flipped superview. The layer there has anchor point (0, 0),
// position (100, 100) and, in the new layout (26.7.3, and 10.14.4 for a program linked against SDK 10.8 or later), the view's
// transform as its affine transform in the flipped superview too (the layer's own coordinates are flipped there, see
// layersUseGeometryFlipped), and the mirrored one in the old layout (10.14.4, SDK 10.7 or earlier; 10.14.4 draws the same
// boxes with a view that has no layer; there is no maskView there).
// Test: appkit-view-frame-transform, appkit-layer-flipped-geometry-sdk.
static void configureLayerFrameTransform(NSView *self) {
    CALayer *layer = self->_layer;
    CGFloat angle = NS_EXTRA(NSView, self)->_frameRotation;
    BOOL hasTransform = NS_EXTRA(NSView, self)->_hasFrameTransform;

    if (layer == nil || (angle == 0 && !hasTransform))
        return;

    CGAffineTransform m = angle != 0 ? rotationTransformForDegrees(angle) : CGAffineTransformIdentity;
    if (hasTransform)
        m = CGAffineTransformConcat(m, NS_EXTRA(NSView, self)->_frameTransform);
    if (!layersUseGeometryFlipped() && [layer superlayer] != nil && [self->_superview isFlipped]) {
        CGAffineTransform flip = CGAffineTransformMakeScale(1, -1);
        m = CGAffineTransformConcat(CGAffineTransformConcat(flip, m), flip);
    }
    [layer setAffineTransform: m];
}

// The mask view of a view with a layer is the mask of that layer. The mask view needs a layer for that.
static void configureLayerMask(NSView *self) {
    NSView *mask = NS_EXTRA(NSView, self)->_maskView;

    if (self->_layer == nil || mask == nil)
        return;
    if ([mask layer] == nil)
        [mask setWantsLayer: YES];
    [self->_layer setMask: [mask layer]];
}

// Gives the layer the shadow of the view, or none. The offset is used as it is in a flipped view too.
// Observed on macOS 26.7.3, like when this is done (tier 2). Test: tests/appkit-view-shadow.m
static void configureLayerShadow(NSView *self) {
    NSShadow *shadow = NS_EXTRA(NSView, self)->_shadow;

    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    [self->_layer setShadowOpacity: shadow != nil ? 1 : 0];
    if (shadow != nil) {
        [self->_layer setShadowRadius: [shadow shadowBlurRadius]];
        [self->_layer setShadowOffset: [shadow shadowOffset]];
        [self->_layer setShadowColor: [[shadow shadowColor] CGColor]];
    }
    [CATransaction commit];
}

static inline void configureLayerGeometry(NSView *self) {
    CALayer *layer = self->_layer;

    if (layer == nil)
        return;

    [CATransaction begin];
    [CATransaction setDisableActions: YES];

    configureLayerPosition(self);
    [layer setBounds: self->_bounds];
    configureLayerFrameTransform(self);

    // In the old layout the sublayers of a flipped view are placed from its bounds, so they
    // move when the bounds change even if the subviews' frames stay.
    if (!layersUseGeometryFlipped() && [self isFlipped])
        for (NSView *child in self->_subviews)
            configureLayerPosition(child);

    [CATransaction commit];
}

static inline void buildTransformsIfNeeded(NSView *self) {
    if (!NS_EXTRA(NSView, self)->_validTransforms) {
        NS_EXTRA(NSView, self)->_transformToWindow = [self createTransformToWindow];
        NS_EXTRA(NSView, self)->_transformFromWindow =
                CGAffineTransformInvert(NS_EXTRA(NSView, self)->_transformToWindow);
        NS_EXTRA(NSView, self)->_transformToLayer = [self createTransformToLayer];
        NSView *superview = self->_superview;
        if (superview != nil)
            buildTransformsIfNeeded(superview);
        NS_EXTRA(NSView, self)->_rotatedInChain =
                NS_EXTRA(NSView, self)->_frameRotation != 0 ||
                NS_EXTRA(NSView, self)->_boundsRotation != 0 ||
                (superview != nil && NS_EXTRA(NSView, superview)->_rotatedInChain);
        NS_EXTRA(NSView, self)->_validTransforms = YES;

        NS_EXTRA(NSView, self)->_visibleRect = [self calculateVisibleRect];
        configureLayerGeometry(self);
    }
}

static inline BOOL rotatedInChain(NSView *self) {
    if (self == nil)
        return NO;
    buildTransformsIfNeeded(self);
    return NS_EXTRA(NSView, self)->_rotatedInChain;
}

static NSRect viewRectInSuperview(NSView *view, NSView *superview) {
    if (superview != nil && rotatedInChain(view))
        return [view convertRect: [view bounds] toView: superview];
    return [view frame];
}

- (CGAffineTransform) transformFromWindow {
    buildTransformsIfNeeded(self);

    return NS_EXTRA(NSView, self)->_transformFromWindow;
}

- (CGAffineTransform) transformToWindow {
    buildTransformsIfNeeded(self);

    return NS_EXTRA(NSView, self)->_transformToWindow;
}

- (CGAffineTransform) transformToLayer {
    buildTransformsIfNeeded(self);

    return NS_EXTRA(NSView, self)->_transformToLayer;
}

- (NSRect) frame {
    return _frame;
}

- (CGFloat) frameRotation {
    return NS_EXTRA(NSView, self)->_frameRotation;
}

- (CGFloat) frameCenterRotation {
    return NS_EXTRA(NSView, self)->_frameRotation;
}

- (NSRect) bounds {
    return _bounds;
}

- (CGFloat) boundsRotation {
    return NS_EXTRA(NSView, self)->_boundsRotation;
}

- (BOOL) isRotatedFromBase {
    for (NSView *view = self; view != nil; view = view->_superview) {
        if (NS_EXTRA(NSView, view)->_frameRotation != 0 ||
            NS_EXTRA(NSView, view)->_boundsRotation != 0)
            return YES;
    }
    return NO;
}

- (BOOL) isRotatedOrScaledFromBase {
    for (NSView *view = self; view != nil; view = view->_superview) {
        if (NS_EXTRA(NSView, view)->_frameRotation != 0 ||
            NS_EXTRA(NSView, view)->_boundsRotation != 0 ||
            !NSEqualSizes(view->_frame.size, view->_bounds.size))
            return YES;
    }
    return NO;
}

- (void) translateOriginToPoint: (NSPoint) point {
    NSUnimplementedMethod();
}

- (BOOL) postsFrameChangedNotifications {
    return NS_EXTRA(NSView, self)->_postsNotificationOnFrameChange;
}

- (BOOL) postsBoundsChangedNotifications {
    return NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange;
}

- (void) scaleUnitSquareToSize: (NSSize) size {
    // Negative and infinite factors are accepted, as on macOS. A zero or NaN
    // factor cannot produce usable bounds; macOS aborts the process there, so
    // raising an exception is the conservative replacement for a crash.
    if (isnan(size.width) || isnan(size.height) ||
            size.width == 0 || size.height == 0)
        [NSException raise: NSInvalidArgumentException
                    format: @"scaleUnitSquareToSize: requires non-zero, non-NaN dimensions"];

    if (size.width == 1.0 && size.height == 1.0)
        return;

    NSRect bounds = [self bounds];
    bounds.origin.x /= size.width;
    bounds.origin.y /= size.height;
    bounds.size.width /= size.width;
    bounds.size.height /= size.height;
    if (!isfinite(bounds.origin.x) || !isfinite(bounds.origin.y) ||
            !isfinite(bounds.size.width) || !isfinite(bounds.size.height))
        [NSException raise: NSInvalidArgumentException
                    format: @"scaleUnitSquareToSize: produces non-finite bounds"];
    // A negative factor mirrors the axis; the bounds keep a positive size and
    // the origin moves to the other edge.
    if (bounds.size.width < 0) {
        bounds.origin.x += bounds.size.width;
        bounds.size.width = -bounds.size.width;
    }
    if (bounds.size.height < 0) {
        bounds.origin.y += bounds.size.height;
        bounds.size.height = -bounds.size.height;
    }
    [self setBounds: bounds];
}

- (NSWindow *) window {
    return _window;
}

- (NSView *) superview {
    return _superview;
}

- (BOOL) isDescendantOf: (NSView *) other {
    NSView *check = self;

    do {
        if (check == other)
            return YES;

        check = [check superview];
    } while (check != nil);

    return NO;
}

- (NSView *) ancestorSharedWithView: (NSView *) view {
    // The closest view that is the receiver, or an ancestor of it, and that
    // is also the other view or one of its ancestors.
    for (NSView *candidate = self; candidate != nil;
            candidate = [candidate superview]) {
        if ([view isDescendantOf: candidate])
            return candidate;
    }
    return nil;
}

- (NSScrollView *) enclosingScrollView {
    id result = [self superview];

    for (; result != nil; result = [result superview])
        if ([result isKindOfClass: [NSScrollView class]])
            return result;

    return nil;
}

- (NSRect) adjustScroll: (NSRect) toRect {
    NSUnimplementedMethod();
    return NSZeroRect;
}

- (NSArray *) subviews {
    // The storage can be taken away with -_setSubviewsIvar:.
    return _subviews ? _subviews : [NSArray array];
}

// SPI. The array that holds the subviews, not a copy. The setter only assigns:
// the caller owns the array it passes in and the one it replaces, and sets
// the original back, which lets a view hide its subviews for a while (WebKit
// does this while it draws or archives a view).
- (NSMutableArray *) _subviewsIvar {
    return _subviews;
}

- (void) _setSubviewsIvar: (NSMutableArray *) subviews {
    _subviews = subviews;
}

// SPI. A view that draws its descendants itself; they report that they are
// drawn by an ancestor. Darling's display still draws such descendants.
- (void) _setDrawsOwnDescendants: (BOOL) flag {
    NS_EXTRA(NSView, self)->_drawsOwnDescendants = flag;
}

- (BOOL) _drawsOwnDescendants {
    return NS_EXTRA(NSView, self)->_drawsOwnDescendants;
}

// SPI. What kind of interface the view is part of (WebKit's
// NSViewSemanticContext; 8 is a form). It is the view's own value, 0 unless
// set: subviews don't inherit it and it isn't archived.
- (NSInteger) _semanticContext {
    return NS_EXTRA(NSView, self)->_semanticContext;
}

- (void) _setSemanticContext: (NSInteger) context {
    NS_EXTRA(NSView, self)->_semanticContext = context;
}

// QUIRK: private selector sent by SwiftUI's NSHostingView; no header or documentation. -_semanticContext does not
// inherit; the effective value is the view's own when set (not 0), else the nearest ancestor's, else 1. Observed on macOS
// 26.7.3 (black-box, evidence tier 2): a tree of plain views answers 1 everywhere; setting 3 on the root gives 3/3/3
// down the tree and then 5 on the middle view 3/5/5. Test: tests/appkit-view-effective-semantic-context.m
- (NSInteger) _effectiveSemanticContext {
    for (NSView *view = self; view != nil; view = view->_superview) {
        NSInteger context = [view _semanticContext];
        if (context != 0)
            return context;
    }
    return 1;
}

// QUIRK: the four selectors below are sent by SwiftUI's NSHostingView while inferring its environment. They
// came from runtime exceptions and the meanings are inferred from the names only. Darling draws no glass or
// Solarium (Liquid Glass) appearance and has no vibrancy styles, so each answers the neutral value, 0 or NO.
// -_vibrantBlendingStyleForSubtree: the public SDK AppKit.tbd (lines 5181-5182) exports a Swift property of
// that name on NSGlassEffectView whose type is NSViewVibrantBlendingStyle. Nothing documents the enum values,
// so the integer 0 is returned as the none/default value.
- (NSInteger) _effectiveGlassMaterialContext {
    return 0;
}

- (NSInteger) effectiveContentStyle {
    return 0;
}

- (NSInteger) _vibrantBlendingStyleForSubtree {
    // Set by -_setVibrantBlendingStyleForSubtree: in NSView+SwiftUIHosting.m, keyed by that selector.
    NSNumber *style = objc_getAssociatedObject(self, @selector(_setVibrantBlendingStyleForSubtree:));
    return [style integerValue];
}

- (BOOL) _hasSolariumAppearance {
    return NO;
}

- (BOOL) _drawnByAncestor {
    for (NSView *view = _superview; view != nil; view = view->_superview)
        if (NS_EXTRA(NSView, view)->_drawsOwnDescendants)
            return YES;
    return NO;
}

// SPI. The last view of the part of the key view loop that starts at this view
// and stays inside it: the next key views are followed while they are
// descendants of this view, and the view itself is the answer when its next
// key view is outside it.
- (NSView *) _findLastViewInKeyViewLoop {
    NSView *last = self;
    NSMutableSet *visited = [NSMutableSet set];
    for (NSView *next = [self nextKeyView];
         next != nil && next != self && [next isDescendantOf: self] && ![visited containsObject: next];
         next = [next nextKeyView]) {
        [visited addObject: next];
        last = next;
    }
    return last;
}

- (BOOL) autoresizesSubviews {
    return NS_EXTRA(NSView, self)->_autoresizesSubviews;
}

- (NSAutoresizingMaskOptions) autoresizingMask {
    return NS_EXTRA(NSView, self)->_autoresizingMask;
}

- (NSFocusRingType) focusRingType {
    return NS_EXTRA(NSView, self)->_focusRingType;
}

- (NSInteger) tag {
    return NS_EXTRA(NSView, self)->_tag;
}

- (BOOL) isFlipped {
    if (NS_EXTRA(NSView, self)->_hasFlippedOverride)
        return NS_EXTRA(NSView, self)->_flippedOverride;
    return NO;
}

- (BOOL) isOpaque {
    return NO;
}

- (BOOL) isDrawingFindIndicator {
    // A find indicator is active only while AppKit paints its transient
    // search highlight. Cocotron has no such painting pass yet.
    return NO;
}

- (CGFloat) alphaValue {
    return NS_EXTRA(NSView, self)->_alphaValue;
}

// Applied through the backing layer; views drawn without one ignore it.
- (void) setAlphaValue: (CGFloat) alpha {
    NS_EXTRA(NSView, self)->_alphaValue = alpha;
    [_layer setOpacity: alpha];
}

- (int) gState {
    return 0;
}

- (NSRect) visibleRect {
    buildTransformsIfNeeded(self);

    return NS_EXTRA(NSView, self)->_visibleRect;
}

- (BOOL) wantsDefaultClipping {
    // Documented default: the view is clipped to its bounds before drawing.
    return YES;
}

- (NSBitmapImageRep *) bitmapImageRepForCachingDisplayInRect: (NSRect) rect {
    CGFloat scale = [_window backingScaleFactor];

    if (scale < 1)
        scale = 1;
    NSInteger width = (NSInteger) ceil(NSWidth(rect) * scale);
    NSInteger height = (NSInteger) ceil(NSHeight(rect) * scale);

    if (width <= 0 || height <= 0)
        return nil;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                     pixelsWide: width
                                                                     pixelsHigh: height
                                                                  bitsPerSample: 8
                                                                samplesPerPixel: 4
                                                                       hasAlpha: YES
                                                                       isPlanar: NO
                                                                 colorSpaceName: NSDeviceRGBColorSpace
                                                                    bytesPerRow: 0
                                                                   bitsPerPixel: 0] autorelease];
    [rep setSize: NSMakeSize(width / scale, height / scale)];
    return rep;
}

// The view that a first responder stands for in focus ring drawing: the view itself, or the control that a field
// editor is editing.
static NSView *focusRingViewForResponder(NSResponder *responder) {
    if ([responder isKindOfClass: [NSView class]]) {
        if ([responder isKindOfClass: [NSText class]] && [(NSText *) responder isFieldEditor]) {
            id delegate = [(NSText *) responder delegate];

            if ([delegate isKindOfClass: [NSView class]])
                return delegate;
        }
        return (NSView *) responder;
    }
    return nil;
}

// A view shows a focus ring while it has the keyboard focus (or its field editor does) in the key window, unless
// its focus ring type is NSFocusRingTypeNone, and only if it reports a mask for the ring.
static BOOL viewShowsFocusRing(NSView *view) {
    NSWindow *window = [view window];

    if (window == nil || [view isHidden] || ![window isKeyWindow])
        return NO;
    if (focusRingViewForResponder([window firstResponder]) != view)
        return NO;

    NSFocusRingType type = [view focusRingType];

    if (type == NSFocusRingTypeDefault)
        type = [[view class] defaultFocusRingType];
    if (type == NSFocusRingTypeNone)
        return NO;
    return [view _focusRingShape] != nil || !NSIsEmptyRect([view focusRingMaskBounds]);
}

// The text of a label can reach past its bounds, where a font stands in for its own: the superview draws that part.
static NSRect cachedTextOverhang(NSView *view) {
    if (!NS_EXTRA(NSView, view)->_textOverhangKnown) {
        NSView *superview = [view superview];
        NSRect rect = superview != nil && ![view isHidden] ? [view _textOverhangRect] : NSZeroRect;
        NS_EXTRA(NSView, view)->_textOverhang = NSIsEmptyRect(rect) ? NSZeroRect : [view convertRect: rect toView: superview];
        NS_EXTRA(NSView, view)->_textOverhangKnown = YES;
    }
    return NS_EXTRA(NSView, view)->_textOverhang;
}

static BOOL anySubviewHasTextOverhang(NSView *view) {
    for (NSView *child in [view subviews]) {
        if (!NSIsEmptyRect(cachedTextOverhang(child)))
            return YES;
    }
    return NO;
}

static BOOL anySubviewShowsFocusRing(NSView *view) {
    for (NSView *child in [view subviews]) {
        if (viewShowsFocusRing(child))
            return YES;
    }
    return NO;
}

// Takes a port in a view's coordinates to those of its subview, with the steps of concatViewTransform: frame origin,
// flip, the scale of bounds whose size differs from the frame's, bounds origin.
static void concatChildTransform(CGContextRef port, NSView *child, NSView *view) {
    NSRect frame = [child frame], bounds = [child bounds];
    CGFloat angle = NS_EXTRA(NSView, child)->_frameRotation;

    CGContextTranslateCTM(port, frame.origin.x, frame.origin.y);
    if (angle != 0)
        CGContextConcatCTM(port, rotationTransformForDegrees(angle));
    if ([child isFlipped] != [view isFlipped]) {
        CGContextTranslateCTM(port, 0, frame.size.height);
        CGContextScaleCTM(port, 1, -1);
    }
    if (NS_EXTRA(NSView, child)->_hasBoundsTransform) {
        CGContextConcatCTM(port, NS_EXTRA(NSView, child)->_boundsToFrameTransform);
        return;
    }
    CGContextScaleCTM(port, NSWidth(bounds) == 0 ? 1 : NSWidth(frame) / NSWidth(bounds),
                      NSHeight(bounds) == 0 ? 1 : NSHeight(frame) / NSHeight(bounds));
    CGContextTranslateCTM(port, -bounds.origin.x, -bounds.origin.y);
}

// Draws the focus rings of the subviews that have one, outside the shape of their mask. A ring reaches outside the
// view that owns it, so it is drawn by the superview, over the subviews, in its coordinates and clip; the port's
// clip is the rectangle being drawn, so a ring is painted again only together with the pixels under it.
static void drawSubviewFocusRings(NSView *view, CGContextRef port) {
    for (NSView *child in [view subviews]) {
        if (!viewShowsFocusRing(child))
            continue;

        NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithGraphicsPort: port flipped: [child isFlipped]];

        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: context];
        CGContextSaveGState(port);
        concatChildTransform(port, child, view);
        [context _setFocusRingPlacement: (NSInteger) NSFocusRingOnly + 1 outerOnly: YES];
        NSBezierPath *shape = [child _focusRingShape];

        if (shape != nil)
            [shape fill];
        else
            [child drawFocusRingMask];
        CGContextRestoreGState(port);
        [NSGraphicsContext restoreGraphicsState];
    }
}

// Draws what subviews have of their text outside their bounds, over the subviews and in the superview's clip. Inside
// its bounds a subview has drawn itself.
static void drawSubviewTextOverhangs(NSView *view, CGContextRef port, NSRect rect) {
    for (NSView *child in [view subviews]) {
        NSRect overhang = cachedTextOverhang(child);
        if (!NSIntersectsRect(overhang, rect))
            continue;

        NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithGraphicsPort: port flipped: [child isFlipped]];

        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: context];
        CGContextSaveGState(port);
        concatChildTransform(port, child, view);
        CGContextBeginPath(port);
        CGContextAddRect(port, [child convertRect: overhang fromView: view]);
        CGContextAddRect(port, [child bounds]);
        CGContextEOClip(port);
        NSAppearance *previousAppearance = NSAppearanceBeginCurrentDrawing([child effectiveAppearance]);
        @try {
            [child drawRect: [child bounds]];
        } @finally {
            NSAppearanceEndCurrentDrawing(previousAppearance);
        }
        CGContextRestoreGState(port);
        [NSGraphicsContext restoreGraphicsState];
    }
}

// The image that is the contents of the view's layer, with a reference for the caller: another thread may give the layer
// other contents while this one is drawn. NULL if there are none or they are something else.
static CGImageRef copyLayerImage(CALayer *layer) {
    id contents = [layer _copyContents];
    if (contents == nil || CFGetTypeID((CFTypeRef) contents) == CGImageGetTypeID())
        return (CGImageRef) contents;
    [contents release];
    return NULL;
}

// The view whose -drawRect: drawViewTreeInContext() is running, and the rect it passed, for the view's questions about
// what is being drawn
static NSView *viewDrawnIntoContext = nil;
static NSRect rectDrawnIntoContext;

// Draws the view and its visible subviews, in their own coordinates, into the
// current CGContext. The context's origin is the view's bounds origin.
static void drawViewTreeInContext(NSView *view, CGContextRef port, NSRect rect) {
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithGraphicsPort: port flipped: [view isFlipped]];

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: context];
    CGContextSaveGState(port);
    CGContextClipToRect(port, rect);
    // The layer of a view also holds what the view drew over its subviews, which is then not drawn again.
    BOOL drawnFromLayer = NO;
    NSAppearance *previousAppearance = NSAppearanceBeginCurrentDrawing([view effectiveAppearance]);
    NSView *outerView = viewDrawnIntoContext;
    NSRect outerRect = rectDrawnIntoContext;
    viewDrawnIntoContext = view;
    rectDrawnIntoContext = rect;
    [[context focusStack] addObject: view];
    @try {
        CGImageRef layerImg = (view->_layer != nil && ![view->_layer isHidden] && viewUsesDefaultNoOpDrawRect(view))
                ? copyLayerImage(view->_layer) : NULL;
        if (layerImg != NULL) {
            drawnFromLayer = YES;
            CGContextDrawImage(port, [view bounds], layerImg);
            CGImageRelease(layerImg);
        } else {
            [view drawRect: rect];
        }
    } @finally {
        [[context focusStack] removeLastObject];
        viewDrawnIntoContext = outerView;
        rectDrawnIntoContext = outerRect;
        NSAppearanceEndCurrentDrawing(previousAppearance);
    }
    CGContextRestoreGState(port);
    [NSGraphicsContext restoreGraphicsState];

    for (NSView *child in [view subviews]) {
        if ([child isHidden])
            continue;
        NSRect childRect = NSIntersectionRect([view convertRect: rect toView: child], [child bounds]);

        if (NSIsEmptyRect(childRect))
            continue;

        CGContextSaveGState(port);
        if (rotatedInChain(child))
            CGContextClipToRect(port, rect);
        concatChildTransform(port, child, view);
        drawViewTreeInContext(child, port, childRect);
        CGContextRestoreGState(port);
    }

    if (!(drawnFromLayer && NS_EXTRA(NSView, view)->_layerHasSubviewTextOverhangs) && anySubviewHasTextOverhang(view)) {
        CGContextSaveGState(port);
        CGContextClipToRect(port, rect);
        drawSubviewTextOverhangs(view, port, rect);
        CGContextRestoreGState(port);
    }

    if (!(drawnFromLayer && NS_EXTRA(NSView, view)->_layerHasSubviewFocusRings) && anySubviewShowsFocusRing(view)) {
        CGContextSaveGState(port);
        CGContextClipToRect(port, rect);
        drawSubviewFocusRings(view, port);
        CGContextRestoreGState(port);
    }
}

// Renders the view hierarchy with the view's own drawing methods. Layer
// content, and anything that draws through the window's graphics context
// instead of the current one, is not captured.
// The lower left corner of the rectangle goes to that of the bitmap, a point of the view to a point of the bitmap's
// size. The bitmap keeps what the view does not paint (macOS 26.7.3; appkit-bitmap-size-in-points.m).
- (void) cacheDisplayInRect: (NSRect) rect
           toBitmapImageRep: (NSBitmapImageRep *) imageRep
{
    NSRect visible = NSIntersectionRect(rect, [self bounds]);
    if (imageRep == nil || NSIsEmptyRect(visible))
        return;

    NSGraphicsContext *bitmapContext = [NSGraphicsContext graphicsContextWithBitmapImageRep: imageRep];
    CGContextRef port = [bitmapContext graphicsPort];

    if (port == NULL)
        return;

    // The views may not have been laid out yet, e.g. right after their window was ordered in; macOS 26.7.3 lays
    // them out before drawing into the bitmap.
    [self layoutSubtreeIfNeeded];

    CGContextSaveGState(port);
    if ([self isFlipped]) {
        CGContextTranslateCTM(port, 0, NSHeight(rect));
        CGContextScaleCTM(port, 1, -1);
    }
    CGContextTranslateCTM(port, -rect.origin.x, -rect.origin.y);
    drawViewTreeInContext(self, port, visible);
    CGContextRestoreGState(port);
}

- (BOOL) isHidden {
    return NS_EXTRA(NSView, self)->_NSViewHiddenFlag;
}

// Sends -viewDidHide or -viewDidUnhide to a view whose hidden state, its own
// or inherited, changed, and to the subviews that inherit it, superviews
// before their subviews. A subview that is hidden itself does not change.
static void sendHiddenStateChange(NSView *view, BOOL hidden) {
    if (hidden)
        [view viewDidHide];
    else
        [view viewDidUnhide];

    for (NSView *subview in [[view->_subviews copy] autorelease])
        if (!NS_EXTRA(NSView, subview)->_NSViewHiddenFlag)
            sendHiddenStateChange(subview, hidden);
}

- (BOOL) isHiddenOrHasHiddenAncestor {
    return NS_EXTRA(NSView, self)->_NSViewHiddenFlag || [_superview isHiddenOrHasHiddenAncestor];
}

- (void) setHidden: (BOOL) flag {
    flag = flag ? YES : NO;

    if (NS_EXTRA(NSView, self)->_NSViewHiddenFlag != flag) {
        BOOL wasHidden = [self isHiddenOrHasHiddenAncestor];
        NSArray *appearance = [NSViewController
                _appearanceTransitionsUnder: self
                                     window: _window
                              windowVisible: [_window _isShownForViewAppearance]
                              rootSuperview: _superview
                              useRootHidden: YES
                                 rootHidden: flag];
        [NSViewController _willPerformAppearanceTransitions: appearance];
        invalidateTransform(self);
        if ((NS_EXTRA(NSView, self)->_NSViewHiddenFlag = flag)) {
            id view = [_window firstResponder];

            if ([view isKindOfClass: [NSView class]])
                for (; view; view = [view superview]) {
                    if (self == view) {
                        [_window makeFirstResponder: [self nextValidKeyView]];
                        break;
                    }
                }
        }

        [self _updateLayerVisibility];
        // Only where the view is shows or hides something.
        [[self superview] setNeedsDisplayInRect: viewRectInSuperview(self, _superview)];

        // The view and the subviews that inherit its state are told when
        // it changes: not when a hidden ancestor keeps them hidden anyway
        // (black-box observation on macOS 26.7.3).
        BOOL hidden = [self isHiddenOrHasHiddenAncestor];
        if (hidden != wasHidden)
            sendHiddenStateChange(self, hidden);
        [_superview _didChangeHiddenStateOfSubview: self];
        [NSViewController _didPerformAppearanceTransitions: appearance];
    }
    [self _invalidateTextOverhang];
}

- (void) _didChangeHiddenStateOfSubview: (NSView *) subview {
}

- (void) viewDidHide {
    // do nothing?
}

- (void) viewDidUnhide {
    // do nothing?
}

- (BOOL) canBecomeKeyView {
    return [self acceptsFirstResponder] && ![self isHiddenOrHasHiddenAncestor];
}

// Cocoa does that for views, despite the "The default implementation returns
// NO" from the documentation
- (BOOL) needsPanelToBecomeKey {
    return [self acceptsFirstResponder];
}

- (NSView *) nextKeyView {
    [_window _flushKeyViewLoop];
    return objc_loadWeak((id *) &NS_EXTRA(NSView, self)->_nextKeyView);
}

// The first view after start in the key view chain that can become key view, or nil. A chain can enter a cycle that
// does not hold start, so the walk also stops at any view it has seen twice.
static NSView *validKeyView(NSView *start, BOOL forward) {
    NSView *result = forward ? [start nextKeyView] : [start previousKeyView];
    CFMutableSetRef visited = NULL;

    while (result != nil && ![result canBecomeKeyView]) {
        if (result == start || (visited != NULL && CFSetContainsValue(visited, result))) {
            result = nil;
            break;
        }
        if (visited == NULL)
            visited = CFSetCreateMutable(NULL, 0, NULL);
        CFSetAddValue(visited, result);

        result = forward ? [result nextKeyView] : [result previousKeyView];
    }
    if (visited != NULL)
        CFRelease(visited);

    return result;
}

- (NSView *) nextValidKeyView {
    return validKeyView(self, YES);
}

- (NSView *) previousKeyView {
    [_window _flushKeyViewLoop];
    return objc_loadWeak((id *) &NS_EXTRA(NSView, self)->_previousKeyView);
}

- (NSView *) previousValidKeyView {
    return validKeyView(self, NO);
}

- (NSMenu *) menu {
    return NS_EXTRA(NSView, self)->_menu;
}

- (NSMenu *) menuForEvent: (NSEvent *) event {
    NSMenu *result = [self menu];

    if (result == nil) {
        result = [[self class] defaultMenu];

        if (result) {
            NSArray *itemArray = [result itemArray];
            int i, count = [itemArray count];
            for (i = 0; i < count; i++) {
                NSMenuItem *item = [itemArray objectAtIndex: i];
                [item setTarget: self];
            }
        }
    }

    return result;
}

- (NSMenuItem *) enclosingMenuItem {
    for (NSView *view = self; view != nil; view = [view superview]) {
        NSMenuItem *item = _NSMenuItemOfView(view);

        if (item != nil)
            return item;
    }
    return nil;
}

- (NSString *) toolTip {
    NSUInteger i, count = [NS_EXTRA(NSView, self)->_trackingAreas count];
    NSString *toolTip = nil;

    // In case there's more than one ToolTip the behavior
    // is undocumented. Return the first one.
    for (i = 0; i < count; i++) {
        NSTrackingArea *area = [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: i];

        if ([area _isToolTip] == YES) {
            toolTip = [area owner];
            break;
        }
    }

    return toolTip;
}

- viewWithTag: (NSInteger) tag {
    int i, count = [_subviews count];

    if (NS_EXTRA(NSView, self)->_tag == tag)
        return self;

    for (i = 0; i < count; i++) {
        NSView *view = [[_subviews objectAtIndex: i] viewWithTag: tag];

        if (view != nil)
            return view;
    }

    return nil;
}

- (NSView *) hitTest: (NSPoint) point {
    if (NS_EXTRA(NSView, self)->_NSViewHiddenFlag) {
        return nil;
    }

    point = [self convertPoint: point fromView: [self superview]];

    // Only the view's own area counts, not what its ancestors leave visible, so a
    // superview that passes points on reaches subviews beyond its bounds.
    // Evidence: black-box observation of -hitTest: on macOS 10.14.4 and 26.7.3 (tier 2).
    // Test: tests/appkit-view-hittest-own-bounds.m
    if (NSMouseInRect(point, [self bounds], [self isFlipped]) == NO) {
        return nil;
    } else {
        // Subviews are ordered back to front so we need to go
        // front to back in order to hit test correctly.
        NSArray *subviews = [self subviews];
        int count = [subviews count];

        while (--count >= 0) {
            NSView *check = [subviews objectAtIndex: count];
            NSView *hit = [check hitTest: point];

            if (hit != nil) {
                return hit;
            }
        }
    }
    if (NS_EXTRA(NSView, self)->_ignoresHitTest) {
        return nil;
    }
    return self;
}

// Fall back to the identity transform when nil has no window so detached view conversions match convertSizeAcrossViews.
- (NSPoint) convertPoint: (NSPoint) point fromView: (NSView *) viewOrNil {
    NSView *fromView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform toWindow =
            (fromView != nil) ? [fromView transformToWindow] : CGAffineTransformIdentity;
    CGAffineTransform fromWindow = [self transformFromWindow];

    return CGPointApplyAffineTransform(
            CGPointApplyAffineTransform(point, toWindow), fromWindow);
}

- (NSPoint) convertPoint: (NSPoint) point toView: (NSView *) viewOrNil {
    NSView *toView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform toWindow = [self transformToWindow];
    CGAffineTransform fromWindow =
            (toView != nil) ? [toView transformFromWindow] : CGAffineTransformIdentity;

    return CGPointApplyAffineTransform(
            CGPointApplyAffineTransform(point, toWindow), fromWindow);
}

static NSSize convertSizeAcrossViews(NSView *source, NSView *target, NSSize size) {
    if (rotatedInChain(source) || rotatedInChain(target)) {
        CGAffineTransform toWindow =
                (source != nil) ? [source transformToWindow] : CGAffineTransformIdentity;
        CGAffineTransform fromWindow =
                (target != nil) ? [target transformFromWindow] : CGAffineTransformIdentity;
        CGAffineTransform m = CGAffineTransformConcat(toWindow, fromWindow);
        NSSize result = CGSizeApplyAffineTransform(size, m);
        return NSMakeSize(fabs(result.width), fabs(result.height));
    }
    // AppKit treats NSSize as a magnitude across flipped/unflipped coordinate systems;
    // cancel source's isFlipped before rotating/scaling to window and target's after.
    if (source != nil && [source isFlipped])
        size.height = -size.height;
    CGAffineTransform toWindow =
            (source != nil) ? [source transformToWindow] : CGAffineTransformIdentity;
    CGAffineTransform fromWindow =
            (target != nil) ? [target transformFromWindow] : CGAffineTransformIdentity;
    NSSize result = CGSizeApplyAffineTransform(
            CGSizeApplyAffineTransform(size, toWindow), fromWindow);

    if (target != nil && [target isFlipped])
        result.height = -result.height;
    return result;
}

- (NSSize) convertSize: (NSSize) size fromView: (NSView *) viewOrNil {
    NSView *fromView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    return convertSizeAcrossViews(fromView, self, size);
}

- (NSSize) convertSize: (NSSize) size toView: (NSView *) viewOrNil {
    NSView *toView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    return convertSizeAcrossViews(self, toView, size);
}

- (NSRect) convertRect: (NSRect) rect fromView: (NSView *) viewOrNil {
    NSView *fromView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform toWindow =
            (fromView != nil) ? [fromView transformToWindow] : CGAffineTransformIdentity;
    CGAffineTransform fromWindow = [self transformFromWindow];
    if (rotatedInChain(fromView) || rotatedInChain(self))
        return NSRectFromCGRect(CGRectApplyAffineTransform(
                NSRectToCGRect(rect),
                CGAffineTransformConcat(toWindow, fromWindow)));
    NSPoint point1 = rect.origin;
    NSPoint point2 = NSMakePoint(NSMaxX(rect), NSMaxY(rect));

    point1 = CGPointApplyAffineTransform(
            CGPointApplyAffineTransform(point1, toWindow), fromWindow);
    point2 = CGPointApplyAffineTransform(
            CGPointApplyAffineTransform(point2, toWindow), fromWindow);
    if (point2.y < point1.y) {
        CGFloat temp = point2.y;
        point2.y = point1.y;
        point1.y = temp;
    }

    return NSMakeRect(point1.x, point1.y, point2.x - point1.x,
                      point2.y - point1.y);
}

- (NSRect) convertRect: (NSRect) rect toView: (NSView *) viewOrNil {
    NSView *toView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform toWindow = [self transformToWindow];
    CGAffineTransform fromWindow =
            (toView != nil) ? [toView transformFromWindow] : CGAffineTransformIdentity;
    if (rotatedInChain(self) || rotatedInChain(toView))
        return NSRectFromCGRect(CGRectApplyAffineTransform(
                NSRectToCGRect(rect),
                CGAffineTransformConcat(toWindow, fromWindow)));
    NSPoint point1 = rect.origin;
    NSPoint point2 = NSMakePoint(NSMaxX(rect), NSMaxY(rect));

    point1 = CGPointApplyAffineTransform(
            CGPointApplyAffineTransform(point1, toWindow), fromWindow);
    point2 = CGPointApplyAffineTransform(
            CGPointApplyAffineTransform(point2, toWindow), fromWindow);
    if (point2.y < point1.y) {
        CGFloat temp = point2.y;
        point2.y = point1.y;
        point1.y = temp;
    }

    return NSMakeRect(point1.x, point1.y, point2.x - point1.x,
                      point2.y - point1.y);
}

- (NSRect) centerScanRect: (NSRect) rect {
    CGFloat minx = floor(NSMinX(rect) + 0.5);
    CGFloat miny = floor(NSMinY(rect) + 0.5);
    CGFloat maxx = floor(NSMaxX(rect) + 0.5);
    CGFloat maxy = floor(NSMaxY(rect) + 0.5);

    return NSMakeRect(minx, miny, maxx - minx, maxy - miny);
}

// inwardBit is the axis option's NSAlign...Inward bit; Outward and Nearest are 8 and 16 bits higher.
static CGFloat alignValue(CGFloat value, NSAlignmentOptions options,
                          NSAlignmentOptions inwardBit, BOOL isMinEdge)
{
    if (options & (inwardBit << 16))
        return round(value);
    if (options & inwardBit)
        return isMinEdge ? ceil(value) : floor(value);
    if (options & (inwardBit << 8))
        return isMinEdge ? floor(value) : ceil(value);
    return value;
}

static void alignAxis(CGFloat *origin, CGFloat *length, NSAlignmentOptions options,
                      NSAlignmentOptions minBit, NSAlignmentOptions maxBit,
                      NSAlignmentOptions sizeBit)
{
    const NSAlignmentOptions anyForm = 1 | (1 << 8) | (1 << 16);
    CGFloat min = alignValue(*origin, options, minBit, YES);
    CGFloat max = alignValue(*origin + *length, options, maxBit, NO);
    if (options & (sizeBit * anyForm)) {
        CGFloat size = alignValue(*length, options, sizeBit, NO);
        if ((options & (maxBit * anyForm)) && !(options & (minBit * anyForm)))
            min = max - size;
        else
            max = min + size;
    }
    *origin = min;
    *length = max - min;
}

// Aligns each edge of a rect, given in a space whose unit is one backing
// pixel, as the alignment options ask. Shared with NSWindow.
NSRect _NSAlignRectToPixelGrid(NSRect rect, NSAlignmentOptions options) {
    alignAxis(&rect.origin.x, &rect.size.width, options, NSAlignMinXInward,
              NSAlignMaxXInward, NSAlignWidthInward);
    alignAxis(&rect.origin.y, &rect.size.height, options, NSAlignMinYInward,
              NSAlignMaxYInward, NSAlignHeightInward);
    return rect;
}

// Cocotron's backing store has one pixel per point in window coordinates. Without a window
// there is no backing store, so align in view coordinates.
- (NSRect) backingAlignedRect: (NSRect) rect options: (NSAlignmentOptions) options {
    BOOL inWindow = ([self window] != nil);
    NSRect base = inWindow ? [self convertRect: rect toView: nil] : rect;
    // A flipped view's min-Y edge is the max-Y edge in window coordinates.
    BOOL swapY = inWindow && [self isFlipped];
    alignAxis(&base.origin.x, &base.size.width, options, NSAlignMinXInward,
              NSAlignMaxXInward, NSAlignWidthInward);
    alignAxis(&base.origin.y, &base.size.height, options,
              swapY ? NSAlignMaxYInward : NSAlignMinYInward,
              swapY ? NSAlignMinYInward : NSAlignMaxYInward, NSAlignHeightInward);
    return inWindow ? [self convertRect: base fromView: nil] : base;
}

// The frame of the native window that hosts a root layer, in window coordinates. A view's own frame is in
// its superview's coordinates, which are the same only for the window's content view.
// Limit: a rotated view owning a root native subwindow keeps its unrotated frame here (native subwindows
// cannot rotate and offsetting their position is left out).
static NSRect layerContextFrame(NSView *self) {
    NSRect frame = self->_frame;

    if (self->_superview != nil)
        frame = [self->_superview convertRect: frame toView: nil];

    return frame;
}

// The part of that native window that shows, in window coordinates: what the clip views above the view leave
// of it, and the window's content area. The window is cropped to the platform window by the backend, but knows
// nothing of the views, and the native window of a layer-backed view stacks above the title bar and the main menu
// strip, which belong to the window frame, so a view that reaches past the content view would cover them.
// Test: tests/appkit-layer-window-clipped-to-clip-view.m, tests/appkit-layer-window-clipped-to-content-view.m
static NSRect layerContextClipRect(NSView *self) {
    NSRect clip = NSRectFromCGRect(CGRectInfinite);
    NSView *content = [self->_window contentView];

    if (content != nil && content != self && [self isDescendantOf: content])
        clip = [content convertRect: [content bounds] toView: nil];

    for (NSView *view = self->_superview; view != nil; view = view->_superview) {
        if (![view isKindOfClass: [NSClipView class]])
            continue;
        NSRect shown = [view convertRect: [view bounds] toView: nil];
        clip = CGRectIsInfinite(NSRectToCGRect(clip)) ? shown : NSIntersectionRect(clip, shown);
    }
    return clip;
}

// How many passes are in their -layout calls, after the solve, and how many views the solver sizes are being
// given a frame by those calls (their subviews' resulting frames are no layout input either). Per thread: a view
// that is laid out off the main thread has its own phase.
static __thread int layoutPhaseDepth, layoutPhaseSizedDepth;
// Views currently inside their own -updateConstraints on this thread, innermost first. A stack
// instead of an ivar keeps NSView's ivar layout unchanged.
typedef struct UpdatingView { NSView *view; struct UpdatingView *outer; BOOL reachedNSView; } UpdatingView;
static __thread UpdatingView *updatingViews;
static BOOL isUpdatingConstraints(NSView *view) {
    for (UpdatingView *u = updatingViews; u; u = u->outer)
        if (u->view == view)
            return YES;
    return NO;
}
// View currently calling -setNeedsLayout:YES from applyFrame, which has asked for a display cycle itself if the resize is a
// layout input.
static __thread NSView *applyFrameNeedsLayoutView;
// Tracks whether displayRectIgnoringOpacity: already recorded narrow damage so -_lockFocusInContext: only marks
// visibleRect dirty for direct lockFocus callers.
static __thread BOOL lockFocusDamageTracked;
// View currently receiving -setNeedsDisplay:YES from applyFrame so custom-layer invalidation follows
// layerContentsRedrawPolicy (resize policies only on a size change; never on the superview).
// GUESS: the superview not being dirtied was not probed (P14 only tested -setFrameSize:).
static __thread NSView *applyFrameNeedsDisplayView;
static __thread BOOL applyFrameNeedsDisplaySizeChanged;

// Something that a layout engine keeps of the view changed (-_layoutChangedAt): the next pass that is made reads it again.
static void viewLayoutChanged(NSView *self) {
    uint64_t stamp = DarlingLayoutNextStamp();
    NS_EXTRA(NSView, self)->_layoutChangedAt = stamp;
    for (NSView *view = self; view != nil; view = view->_superview)
        NS_EXTRA(NSView, view)->_layoutSubtreeChangedAt = stamp;
}

// Something a layout pass reads changed (a frame, a constraint, an intrinsic size, the view tree): the
// next display cycle lays the window out again.
static void layoutInputsChanged(NSView *self) {
    viewLayoutChanged(self);
    DarlingLayoutInputsChangedInWindow(self->_window);
    [self->_window setViewsNeedDisplay: YES];
}

// A frame given in the -layout calls of a pass to a view the solver sizes (translatesAutoresizingMaskIntoConstraints = NO),
// and the frames of the subviews that follow it, are not what the next pass solves from: it solves that view from its
// constraints again, so the pass that wrote the solver's frame over the one a host's -layout then set would repeat
// at every display cycle.
// QUIRK: a frame that the host's -layout gives such a view is not undone by a later pass (macOS 26.1,
// MAC-EVIDENCE P22 mode 1: the document view is at the host's size after every pass, idle ones included; the
// test passes on macOS 26.7.3 and Mac OS X 10.14.4, x86_64).
// Not documented; tier 2. Test: tests/appkit-layout-superview-layout-after-solve.m
static BOOL frameIsGivenBySolverSizedLayout(NSView *self) {
    return layoutPhaseDepth > 0 && !NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints;
}

// The geometry of a view that is in no view tree (no window, superview or subviews) and has no guide takes part in
// no other layout; a scroll view resizes its removed scrollers, for one. Its own -layout
// still runs when it is laid out, as its needsLayout is set.
static BOOL geometryIsLayoutInput(NSView *self) {
    if (DarlingLayoutIsPlacing(self))
        return NO;
    if (layoutPhaseSizedDepth > 0)
        return NO;
    return self->_window != nil || self->_superview != nil || [self->_subviews count] != 0 ||
           [installedViewLayoutGuides(self, NO) count] != 0;
}

// Moves the native windows of the root layers in a view's subtree after the view moved or resized, since their
// frames are in window coordinates.
static void updateLayerContextFrames(NSView *self) {
    // The frame is worked out only for a view with a context: a scroll walks the whole subtree.
    CALayerContext *context = NS_EXTRA(NSView, self)->_layerContext;
    if (context != nil) {
        [context setFrame: layerContextFrame(self)];
        [context setClipRect: layerContextClipRect(self)];
    }

    for (NSView *child in self->_subviews)
        updateLayerContextFrames(child);
}

// A frame that is a layout input changed. The window fit reads the frame of a view in a window that the solver sizes, and
// whose subviews it sizes too, only through the answers of the view's intrinsic size (a label that wraps at the width layout
// gave it answers a height for it): it does not read the frame itself, nor the bounds of a parent for the frame of an
// autoresizing subview. The content view is excluded, as the target of the fit is the size of the window. A layout pass
// reads the frame only for the origin that no constraint mentions (it keeps it, and no other view depends on it) and for a
// size that no constraint decides (see keepUndeterminedOrigins: a height is decided by a constraint on the edge opposite the
// frame origin or on the centre, not by one on the origin edge), so it is made again for such a frame unless the frame only
// moved an origin it kept (DarlingLayoutPassNeeded).
// A view that answers a size that depends on the frame of another view the solver sizes, and does not invalidate its
// size when that frame changes, is not read again by the fit: the contract of -invalidateIntrinsicContentSize.
static void frameInputChanged(NSView *self) {
    BOOL readAsIntrinsicSize = self->_window != nil && self != [self->_window contentView] &&
        !NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints;
    for (NSView *subview in self->_subviews) {
        if (!readAsIntrinsicSize)
            break;
        readAsIntrinsicSize = !NS_EXTRA(NSView, subview)->_translatesAutoresizingMaskIntoConstraints;
    }
    if (readAsIntrinsicSize) {
        viewLayoutChanged(self);
        NS_EXTRA(NSView, self)->_intrinsicInvalidatedAt = DarlingLayoutFrameChanged();
        [self->_window setViewsNeedDisplay: YES];
    } else
        layoutInputsChanged(self);
}

static void ensureBoundsTransform(NSView *self) {
    if (NS_EXTRA(NSView, self)->_hasBoundsTransform)
        return;

    CGFloat sx = (self->_bounds.size.width != 0)
            ? self->_frame.size.width / self->_bounds.size.width
            : 1;
    CGFloat sy = (self->_bounds.size.height != 0)
            ? self->_frame.size.height / self->_bounds.size.height
            : 1;
    NS_EXTRA(NSView, self)->_boundsToFrameTransform = CGAffineTransformMake(
            sx, 0, 0, sy,
            -self->_bounds.origin.x * sx, -self->_bounds.origin.y * sy);
    NS_EXTRA(NSView, self)->_hasBoundsTransform = YES;
}

static void recomputeBoundsFromTransform(NSView *self) {
    CGAffineTransform m = NS_EXTRA(NSView, self)->_boundsToFrameTransform;
    CGFloat det = m.a * m.d - m.b * m.c;
    if (det != 0) {
        CGAffineTransform inv = CGAffineTransformInvert(m);
        self->_bounds = CGRectApplyAffineTransform(
                CGRectMake(0, 0, self->_frame.size.width, self->_frame.size.height),
                inv);
    }

    double deg = 0.0;
    if (m.a != 0 || m.b != 0) {
        deg = atan2((double) m.b, (double) m.a) * (180.0 / M_PI);
        double snapped = round(deg / 90.0) * 90.0;
        if (fabs(deg - snapped) < 1e-12)
            deg = snapped;
        if (deg == -180.0)
            deg = 180.0;
        if (deg == 0.0)
            deg = 0.0;
    }
    NS_EXTRA(NSView, self)->_boundsRotation = (CGFloat) deg;
}

// Stores a new frame and lays out the subviews, without posting
// NSViewFrameDidChangeNotification. Returns whether the frame changed.
static BOOL applyFrame(NSView *self, NSRect frame) {
    if (NSEqualRects(self->_frame, frame))
        return NO;

    NSSize oldSize = self->_bounds.size;
    NSSize oldFrameSize = self->_frame.size;

    BOOL givenBySizedLayout = frameIsGivenBySolverSizedLayout(self);
    if (geometryIsLayoutInput(self) && !givenBySizedLayout)
        frameInputChanged(self);

    if (NS_EXTRA(NSView, self)->_hasBoundsTransform) {
        self->_frame = frame;
        recomputeBoundsFromTransform(self);
    } else if (self->_bounds.size.width == 0 || self->_bounds.size.height == 0) {
        // No valid current bounds value - just update it to use the frame size
        self->_bounds.size = frame.size;
        self->_frame = frame;
    } else {
        // Get the bounds->frame transform
        CGAffineTransform transform = concatViewTransform(
                CGAffineTransformIdentity, self, nil, YES, NO, 0);
        // ... and invert it so we can get the new bounds size from the new
        // frame size
        transform = CGAffineTransformInvert(transform);

        self->_bounds.size =
                CGSizeApplyAffineTransform(frame.size, transform);
        self->_frame = frame;
    }

    // Subviews resized below may convert their frames to window coordinates,
    // so they must see this view's new transform, and its layer the new
    // geometry.
    invalidateTransform(self);
    configureLayerGeometry(self);

    // QUIRK: a change of the frame size marks the view as needing layout, whether the new size came
    // from the constraint solver, autoresizing or a direct call, and also outside of a window.
    // Not documented. Evidence: black-box observation on macOS 10.14.4 (tier 2): needsLayout is
    // YES after -setFrameSize: of a settled view with and without a window, and -layout of a view
    // is called after constraints change its size.
    // Test: tests/appkit-layout-repeat-passes.m (frame size change sets needsLayout)
    if (!NSEqualSizes(oldFrameSize, frame.size)) {
        NSView *prev = applyFrameNeedsLayoutView;
        applyFrameNeedsLayoutView = self;
        @try {
            [self setNeedsLayout: YES];
        } @finally {
            applyFrameNeedsLayoutView = prev;
        }
    }

    [self->_window invalidateCursorRectsForView: self]; // this also
                                                        // invalidates
                                                        // tracking areas

    if (NS_EXTRA(NSView, self)->_autoresizesSubviews) {
        if (givenBySizedLayout)
            ++layoutPhaseSizedDepth;
        @try {
            [self resizeSubviewsWithOldSize: oldSize];
        } @finally {
            if (givenBySizedLayout)
                --layoutPhaseSizedDepth;
        }
    }

    updateLayerContextFrames(self);

    invalidateTransform(self);

    // QUIRK: a frame change marks both the view and its superview as needing display; a call that
    // leaves the frame as it is marks neither. Not documented. Evidence: black-box observation on
    // Mac OS X 10.14.4 (tier 2, MAC-EVIDENCE "setFrame: marks views for display"). macOS 26.7.3
    // keeps both flags clear because every view is layer-backed there, but the window shows the
    // view redrawn at its new size on both. The software window backing needs the repaint,
    // otherwise a view that layout resizes keeps the pixels of its old size.
    // Test: tests/appkit-view-set-frame-needs-display.m
    BOOL sizeChanged = !NSEqualSizes(oldFrameSize, frame.size);
    NSView *prevDisplayView = applyFrameNeedsDisplayView;
    BOOL prevSizeChanged = applyFrameNeedsDisplaySizeChanged;
    applyFrameNeedsDisplayView = self;
    applyFrameNeedsDisplaySizeChanged = sizeChanged;
    @try {
        [self setNeedsDisplay: YES];
    } @finally {
        applyFrameNeedsDisplayView = prevDisplayView;
        applyFrameNeedsDisplaySizeChanged = prevSizeChanged;
    }
    if (self->_superview != nil) {
        NSView *prevSuperDisplayView = applyFrameNeedsDisplayView;
        BOOL prevSuperSizeChanged = applyFrameNeedsDisplaySizeChanged;
        applyFrameNeedsDisplayView = self->_superview;
        applyFrameNeedsDisplaySizeChanged = NO;
        @try {
            [self->_superview setNeedsDisplay: YES];
        } @finally {
            applyFrameNeedsDisplayView = prevSuperDisplayView;
            applyFrameNeedsDisplaySizeChanged = prevSuperSizeChanged;
        }
    }
    return YES;
}

static void postFrameChange(NSView *self) {
    if (NS_EXTRA(NSView, self)->_postsNotificationOnFrameChange && NS_EXTRA(NSView, self)->_frameChangeDepth == 0)
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSViewFrameDidChangeNotification
                              object: self];
}

- (void) setFrame: (NSRect) frame {
    // QUIRK: -setFrame: sends -setFrameOrigin: and then -setFrameSize: with
    // the new values, also when the frame does not change, so a subclass
    // overriding either sees every frame change. One
    // NSViewFrameDidChangeNotification is posted, and only when the frame
    // changed. Not documented. Evidence: black-box observation on macOS
    // 27.0.1 arm64 (tier 2) of an NSView subclass overriding both setters,
    // with the origin, the size, both or neither changed.
    // Test: appkit_view_window_macos_defaults.m (setFrame: QUIRK).
    NSRect oldFrame = _frame;

    NS_EXTRA(NSView, self)->_frameChangeDepth++;
    [self setFrameOrigin: frame.origin];
    [self setFrameSize: frame.size];
    NS_EXTRA(NSView, self)->_frameChangeDepth--;

    if (!NSEqualRects(oldFrame, _frame))
        postFrameChange(self);
}

- (void) setFrameSize: (NSSize) size {
    NSRect frame = _frame;

    frame.size = size;
    if (applyFrame(self, frame)) {
        [self _invalidateTextOverhang];
        postFrameChange(self);
    }
}

- (void) setFrameOrigin: (NSPoint) origin {
    NSRect frame = _frame;

    frame.origin = origin;
    if (applyFrame(self, frame)) {
        [self _invalidateTextOverhang];
        postFrameChange(self);
    }
}

- (void) setFrameRotation: (CGFloat) angle {
    angle = fmod(angle, 360.0);
    if (angle == 0)
        angle = 0;

    CGFloat oldAngle = NS_EXTRA(NSView, self)->_frameRotation;
    if (angle == 0 && oldAngle == 0)
        return;

    NS_EXTRA(NSView, self)->_frameRotation = angle;
    NS_EXTRA(NSView, self)->_textOverhang = NSZeroRect;
    NS_EXTRA(NSView, self)->_textOverhangKnown = NO;

    invalidateTransform(self);
    configureLayerGeometry(self);
    if (angle == 0 && oldAngle != 0 && !NS_EXTRA(NSView, self)->_hasFrameTransform && _layer != nil) {
        [CATransaction begin];
        [CATransaction setDisableActions: YES];
        [_layer setAffineTransform: CGAffineTransformIdentity];
        [CATransaction commit];
    }

    [_window invalidateCursorRectsForView: self];
    updateLayerContextFrames(self);
    postFrameChange(self);
}

- (void) setFrameCenterRotation: (CGFloat) angle {
    angle = fmod(angle, 360.0);
    if (angle == 0)
        angle = 0;

    CGFloat oldAngle = NS_EXTRA(NSView, self)->_frameRotation;
    if (angle == 0 && oldAngle == 0)
        return;

    if (angle != oldAngle) {
        CGFloat halfW = _frame.size.width * 0.5;
        CGFloat halfH = _frame.size.height * 0.5;
        CGAffineTransform oldRot = rotationTransformForDegrees(oldAngle);
        CGAffineTransform newRot = rotationTransformForDegrees(angle);
        CGPoint oldOffset = CGPointApplyAffineTransform(CGPointMake(halfW, halfH), oldRot);
        CGPoint newOffset = CGPointApplyAffineTransform(CGPointMake(halfW, halfH), newRot);
        NSPoint newOrigin = NSMakePoint(_frame.origin.x + oldOffset.x - newOffset.x,
                                        _frame.origin.y + oldOffset.y - newOffset.y);
        if (!NSEqualPoints(newOrigin, _frame.origin))
            [self setFrameOrigin: newOrigin];
    }
    [self setFrameRotation: angle];
}

static void finishBoundsTransformChange(NSView *self) {
    NSRect oldBounds = self->_bounds;
    recomputeBoundsFromTransform(self);
    NS_EXTRA(NSView, self)->_textOverhang = NSZeroRect;
    NS_EXTRA(NSView, self)->_textOverhangKnown = NO;
    if (!NSEqualSizes(oldBounds.size, self->_bounds.size) && geometryIsLayoutInput(self))
        layoutInputsChanged(self);
    invalidateTransform(self);
    configureLayerGeometry(self);
    if (NS_EXTRA(NSView, self)->_hasSafeAreaGuideInSubtree)
        [self _updateSafeAreaConstantsBelow];
    [self->_window invalidateCursorRectsForView: self];
    updateLayerContextFrames(self);
    if (NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange)
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSViewBoundsDidChangeNotification
                              object: self];
}

- (void) setBounds: (NSRect) bounds {
    // The size and the origin are set along the rotated axes: the rotation stays, and -bounds is the rectangle around the
    // result. Observed on macOS 26.7.3 and Mac OS X 10.14.4. Test: tests/appkit-view-bounds-rotation.m
    if (NS_EXTRA(NSView, self)->_hasBoundsTransform && NS_EXTRA(NSView, self)->_boundsRotation != 0) {
        CGFloat sx = (bounds.size.width != 0) ? _frame.size.width / bounds.size.width : 1;
        CGFloat sy = (bounds.size.height != 0) ? _frame.size.height / bounds.size.height : 1;
        CGAffineTransform next = CGAffineTransformConcat(
                CGAffineTransformMakeScale(sx, sy),
                rotationTransformForDegrees(NS_EXTRA(NSView, self)->_boundsRotation));
        next.tx = -bounds.origin.x * sx;
        next.ty = -bounds.origin.y * sy;
        if (!CGAffineTransformEqualToTransform(next, NS_EXTRA(NSView, self)->_boundsToFrameTransform)) {
            NS_EXTRA(NSView, self)->_boundsToFrameTransform = next;
            finishBoundsTransformChange(self);
        }
        return;
    }

    BOOL hadBoundsTransform = NS_EXTRA(NSView, self)->_hasBoundsTransform;
    if (hadBoundsTransform || !NSEqualRects(bounds, _bounds)) {
        NS_EXTRA(NSView, self)->_hasBoundsTransform = NO;
        NS_EXTRA(NSView, self)->_boundsRotation = 0;
        // The subviews' autoresizing follows the bounds size; scrolling (a new origin) changes
        // no layout result.
        if (!NSEqualSizes(bounds.size, _bounds.size) && geometryIsLayoutInput(self))
            layoutInputsChanged(self);
        _bounds = bounds;
        invalidateTransform(self);
        configureLayerGeometry(self);
        // A scroll dirties no layout unless it changes what a guide below inherits: changed constants do that.
        if (NS_EXTRA(NSView, self)->_hasSafeAreaGuideInSubtree)
            [self _updateSafeAreaConstantsBelow];
        // The native windows of the root layers below this view are placed in window coordinates, so
        // they move with its contents when it scrolls.
        // Test: tests/appkit-clipview-scroll-moves-layer-backed-document.m
        for (NSView *child in _subviews)
            updateLayerContextFrames(child);

        [_window invalidateCursorRectsForView: self]; // this also invalidates
                                                      // tracking areas

        if (NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange)
            [[NSNotificationCenter defaultCenter]
                    postNotificationName: NSViewBoundsDidChangeNotification
                                  object: self];
    }
}

- (void) setBoundsSize: (NSSize) size {
    if (NS_EXTRA(NSView, self)->_hasBoundsTransform) {
        CGFloat sx = (size.width != 0) ? _frame.size.width / size.width : 1;
        CGFloat sy = (size.height != 0) ? _frame.size.height / size.height : 1;
        CGAffineTransform m = NS_EXTRA(NSView, self)->_boundsToFrameTransform;
        CGAffineTransform next = CGAffineTransformConcat(
                CGAffineTransformMakeScale(sx, sy),
                rotationTransformForDegrees(NS_EXTRA(NSView, self)->_boundsRotation));
        next.tx = m.tx;
        next.ty = m.ty;
        NS_EXTRA(NSView, self)->_boundsToFrameTransform = next;
        finishBoundsTransformChange(self);
        return;
    }

    NSRect bounds = [self bounds];

    bounds.size = size;

    [self setBounds: bounds];
}

- (void) setBoundsOrigin: (NSPoint) origin {
    if (NS_EXTRA(NSView, self)->_hasBoundsTransform) {
        CGAffineTransform *m = &NS_EXTRA(NSView, self)->_boundsToFrameTransform;
        CGFloat sx = hypot(m->a, m->b);
        CGFloat sy = hypot(m->c, m->d);
        CGFloat newTx = -origin.x * sx;
        CGFloat newTy = -origin.y * sy;
        if (m->tx == newTx && m->ty == newTy)
            return;
        m->tx = newTx;
        m->ty = newTy;
        finishBoundsTransformChange(self);
        return;
    }

    NSRect bounds = [self bounds];

    bounds.origin = origin;

    [self setBounds: bounds];
}

- (void) setBoundsRotation: (CGFloat) angle {
    angle = fmod(angle, 360.0);
    if (angle == 0)
        angle = 0;

    ensureBoundsTransform(self);
    CGAffineTransform m = NS_EXTRA(NSView, self)->_boundsToFrameTransform;
    CGFloat sx = hypot(m.a, m.b);
    CGFloat sy = hypot(m.c, m.d);
    // Turning a transform costs a 32-bit CGFloat its last digits: an unscaled view stays one.
    if (fabs(sx - 1) < 1e-6)
        sx = 1;
    if (fabs(sy - 1) < 1e-6)
        sy = 1;
    CGAffineTransform next = CGAffineTransformConcat(
            CGAffineTransformMakeScale(sx, sy),
            rotationTransformForDegrees(angle));
    next.tx = m.tx;
    next.ty = m.ty;
    NS_EXTRA(NSView, self)->_boundsToFrameTransform = next;

    finishBoundsTransformChange(self);
}

- (void) rotateByAngle: (CGFloat) angle {
    if (angle == 0)
        return;

    CGFloat normalized = fmod(angle, 360.0);
    if (normalized == 0)
        normalized = 0;

    ensureBoundsTransform(self);
    CGAffineTransform m = NS_EXTRA(NSView, self)->_boundsToFrameTransform;
    NS_EXTRA(NSView, self)->_boundsToFrameTransform =
            CGAffineTransformConcat(rotationTransformForDegrees(normalized), m);

    finishBoundsTransformChange(self);
}

- (void) setPostsFrameChangedNotifications: (BOOL) flag {
    NS_EXTRA(NSView, self)->_postsNotificationOnFrameChange = flag;
}

- (void) setPostsBoundsChangedNotifications: (BOOL) flag {
    NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange = flag;
}

// -[NSView _setWindow:] runs for a view and then, recursively, for each subview.
// The view controller appearance transitions of the whole subtree are worked
// out once, by the outermost call, and reported around it.
static int setWindowDepth;

- (void) _setWindow: (NSWindow *) window {
    if (_window != window) {
        NSArray *appearance = nil;
        if (setWindowDepth == 0) {
            appearance = [NSViewController
                    _appearanceTransitionsUnder: self
                                         window: window
                                  windowVisible: [window _isShownForViewAppearance]
                                  rootSuperview: _superview
                                  useRootHidden: NO
                                     rootHidden: NO];
        }
        setWindowDepth++;

        BOOL windowRecalulatesKeyViewLoop =
                [window autorecalculatesKeyViewLoop];
        if (windowRecalulatesKeyViewLoop)
            [self setNextKeyView: nil];

        [NSViewController _willPerformAppearanceTransitions: appearance];
        [self viewWillMoveToWindow: window];

        [_window _forgetPendingCursorRectsForView: self];
        _window = window;
        [NS_EXTRA(NSView, self)->_viewController _updatePreferredSizeConstraints];

        if (NS_EXTRA(NSView, self)->_layerContext && _window == nil) {
            [self _removeLayerFromSuperlayer];
        } else if (NS_EXTRA(NSView, self)->_layerContext) {
            [NS_EXTRA(NSView, self)->_layerContext setClipRect: layerContextClipRect(self)];
            [NS_EXTRA(NSView, self)->_layerContext setSubwindow: [_window _createSubWindowWithFrame: layerContextFrame(self)]];
            [self _updateLayerVisibility];
            [_window _restackSubWindows];
        } else if (_layer != nil && _window != nil) {
            [self _addLayerToSuperlayer];
        }

        [_subviews makeObjectsPerformSelector: _cmd withObject: window];
        NS_EXTRA(NSView, self)->_validTrackingAreas = NO;
        // A view that joins a window resets the cursor rects of its superview's subtree (macOS, probe X12b: addSubview:
        // reset the parent, its other subviews and the new view). The subviews recurse and ask for their superview too.
        [_window invalidateCursorRectsForView: _superview ?: self]; // this also invalidates
                                                                    // tracking areas

        if (windowRecalulatesKeyViewLoop)
            [_window _scheduleKeyViewLoopRecalculation];

        [self viewDidMoveToWindow];

        setWindowDepth--;
        // Changes the views of the subtree made while it moved were credited to the window the view still had then.
        if (setWindowDepth == 0)
            DarlingLayoutInputsChangedInWindow(window);
        [NSViewController _didPerformAppearanceTransitions: appearance];
    }
}

- (void) _setSuperview: superview {
    // Before the return: a decoded view already has its superview here.
    if (NS_EXTRA(NSView, self)->_hasSafeAreaGuideInSubtree)
        noteSafeAreaGuideInSubtree(superview);
    if (_superview == superview)
        return;
    // The window the view leaves and the one it joins both change, and both superviews.
    layoutInputsChanged(self);
    if (_superview != nil)
        viewLayoutChanged(_superview);
    if ([superview window] != nil && [superview window] != _window)
        DarlingLayoutInputsChangedInWindow([superview window]);
    [[superview window] setViewsNeedDisplay: YES];
    if (_layer != nil)
        [self _removeLayerFromSuperlayer];
    _superview = superview;
    if (superview != nil)
        viewLayoutChanged(superview);
    if (superview != nil && (NS_EXTRA(NSView, self)->_needsLayout || NS_EXTRA(NSView, self)->_hasDescendantNeedsLayout)) {
        for (NSView *p = superview; p != nil && !NS_EXTRA(NSView, p)->_hasDescendantNeedsLayout; p = p->_superview)
            NS_EXTRA(NSView, p)->_hasDescendantNeedsLayout = YES;
    }
    if (superview != nil && (NS_EXTRA(NSView, self)->_needsDisplay || NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay))
        markAncestorsHaveDirtyDescendant(self);
    // The cached transforms to the window follow the superview chain. -_setWindow: places the native windows
    // of root layers from them (layerContextFrame).
    // Test: tests/appkit-layer-backed-subtree-origin.m
    invalidateTransform(self);
    [self _updateLayerVisibility];
    if (_layer != nil && _superview != nil)
        [self _addLayerToSuperlayer];

    [_window invalidateCursorRectsForView: self]; // this also invalidates
                                                  // tracking areas

    // A view's controller sits between the view and its superview in the responder chain (-[NSViewController setView:]
    // puts it there), so it is the controller that follows the superview.
    NSViewController *controller = NS_EXTRA(NSView, self)->_viewController;
    if (controller != nil && [self nextResponder] == controller)
        [controller setNextResponder: superview];
    else
        [self setNextResponder: superview];
}

// Whether the layers of a view or of a view in it have a native window of their own.
static BOOL hasNativeSubwindow(NSView *view) {
    if (view->_layer != nil)
        return [view _layerContextSubWindow] != nil;
    for (NSView *subview in view->_subviews)
        if (hasNativeSubwindow(subview))
            return YES;
    return NO;
}

- (void) _insertSubview: (NSView *) view atIndex: (NSInteger) index {
    if (view == nil)
        return;

    [view retain];

    // Adding a view announces the move to the new superview first. A view
    // that already has a superview, this one included, is taken out of it
    // with -willRemoveSubview: and then added again, so the hooks run in the
    // same order for a move between superviews and for a re-add.
    // QUIRK: adding a view that is already a subview of this view
    // (-addSubview:, -addSubview:positioned:relativeTo:, -replaceSubview:with:
    // with such a view) runs all four hooks even when the order does not
    // change. Not documented. Evidence: black-box observation (tier 2) on
    // macOS 10.14.4 (x86_64 and i386); macOS 26.7.3 runs them only for
    // -addSubview: that changes the order and not for the positioned
    // variant, and the older behaviour is followed. Reorders done by
    // -sortSubviewsUsingFunction:context: and -setSubviews: run none.
    // Test: tests/appkit-view-subview-hooks.m
    [view viewWillMoveToSuperview: self];

    NSView *oldSuperview = [view superview];
    BOOL wasHidden = [view isHiddenOrHasHiddenAncestor];
    if (oldSuperview == self) {
        [self willRemoveSubview: view];
        // the index refers to the subviews before the view was taken out
        NSUInteger oldIndex = [_subviews indexOfObjectIdenticalTo: view];
        [_subviews removeObjectIdenticalTo: view];
        if (index != NSNotFound && oldIndex < (NSUInteger) index)
            index--;
    } else {
        if (oldSuperview != nil) {
            [oldSuperview setNeedsDisplayInRect: viewRectInSuperview(view, oldSuperview)];
            [view _removeFromSuperviewSendingMoveHooks: NO];
        }

        // QUIRK: the new superview (and with it the responder chain) is in
        // place before -viewWillMoveToWindow: and -viewDidMoveToWindow: run.
        // Not documented. Evidence: black-box observation (tier 2) on macOS
        // 26.7.3 and 10.14.4. Removal clears the superview before the window
        // callbacks in the same way.
        // Test: tests/appkit-view-window-callbacks-superview.m
        [view _setSuperview: self];
        // A view moved into or out of a hidden superview is told that it was
        // hidden or shown, before the window callbacks (black-box
        // observation on macOS 26.7.3).
        BOOL hidden = [view isHiddenOrHasHiddenAncestor];
        if (hidden != wasHidden)
            sendHiddenStateChange(view, hidden);
        [view _setWindow: _window];
    }

    if (index == NSNotFound)
        [_subviews addObject: view];
    else
        [_subviews insertObject: view atIndex: index];
    viewLayoutChanged(self);
    [view release];

    invalidateTransform(view);

    [self setNeedsDisplayInRect: viewRectInSuperview(view, self)];

    [self didAddSubview: view];

    [view viewDidMoveToSuperview];
    postViewMovedInWindow(view);

    // A view added to a layer-backed view is layer-backed as well: it gets a
    // backing layer, as do its subviews, but does not itself want one, so it
    // loses it again when the view above stops being layer-backed, or when it
    // is moved into a view that is not layer-backed. This holds
    // whether the view above wants its layer or got it from its own superview
    // (black-box observation on macOS 10.14.4 and 26.7.3).
    // Test: tests/appkit-layer-backed-subviews.m
    if (_layer != nil && [view layer] == nil &&
        (NS_EXTRA(NSView, self)->_wantsLayer || [_superview layer] != nil))
        [view _createLayersInTreeIfNeeded];
    else if (_layer == nil && ![view wantsLayer] && NS_EXTRA(NSView, view)->_NSViewOwnsBackingLayer)
        [view _removeLayerBackedViewsFromTree];

    // A layer added to the superlayer goes to the end, and the layer of a view
    // that was only moved within its superview does not move at all.
    [self _synchronizeSublayerOrder];

    // The same goes for native windows; those made in -_setWindow: came before the view was in the list of subviews.
    // Test: tests/appkit-layer-backed-subview-order.m
    if (_layer == nil && _window != nil && hasNativeSubwindow(view))
        [_window _restackSubWindows];
}

// used when a nib's custom view hands its subviews to the view of the custom class
- (void) _adoptArchivedSubviews: (NSArray *) views {
    [_subviews addObjectsFromArray: views];
    viewLayoutChanged(self);
    [views makeObjectsPerformSelector: @selector(_setSuperview:) withObject: self];
}

- (void) addSubview: (NSView *) view {
    if (view == nil) // yes, this is silently ignored
        return;

    [self _insertSubview: view atIndex: NSNotFound];
}

- (void) addSubview: (NSView *) view
         positioned: (NSWindowOrderingMode) ordering
         relativeTo: (NSView *) relativeTo
{
    if (view == nil)
        return;

    NSUInteger index = [_subviews indexOfObjectIdenticalTo: relativeTo];

    if (index == NSNotFound)
        index = (ordering == NSWindowBelow) ? 0 : NSNotFound;
    else
        index = (ordering == NSWindowBelow)
                        ? index
                        : ((index + 1 == [_subviews count]) ? NSNotFound
                                                            : index + 1);

    [self _insertSubview: view atIndex: index];
}

- (void) replaceSubview: (NSView *) oldView with: (NSView *) newView {
    if (oldView == newView)
        return;

    NSUInteger index = [_subviews indexOfObjectIdenticalTo: oldView];

    // The new view is added at the position of the old one before the old
    // one is removed (this is the order of the hooks on macOS).
    [oldView retain];
    [self _insertSubview: newView atIndex: index];
    [oldView removeFromSuperview];
    [oldView release];
}

- (void) setSubviews: (NSArray *) array {
    // This method marks as needing display per doc.s

    NSArray *wanted = [[array copy] autorelease];

    // Views that are not in the new list are removed, the new ones are added
    // with the usual hooks.
    for (NSView *view in [[_subviews copy] autorelease]) {
        if ([wanted indexOfObjectIdenticalTo: view] == NSNotFound)
            [view removeFromSuperview];
    }

    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity: [wanted count]];
    for (NSView *view in wanted) {
        if ([view superview] != self)
            [self addSubview: view];
        if ([ordered indexOfObjectIdenticalTo: view] == NSNotFound)
            [ordered addObject: view];
        [view setNeedsDisplay: YES];
    }

    // Subviews that stay are only put in the order of the list, without
    // hooks (macOS runs none for a reorder done through this method).
    if (![_subviews isEqualToArray: ordered]) {
        [_subviews setArray: ordered];
        viewLayoutChanged(self);
        [self _synchronizeSublayerOrder];
        if (_layer == nil && _window != nil && hasNativeSubwindow(self))
            [_window _restackSubWindows];
    }
}

- (void) sortSubviewsUsingFunction:
                 (NSComparisonResult (*)(id, id, void *)) compareFunction
                           context: (void *) context
{
    if (compareFunction == NULL || [_subviews count] < 2)
        return;

    [_subviews sortUsingFunction: compareFunction context: context];
    viewLayoutChanged(self);
    [self _synchronizeSublayerOrder];
    if (_layer == nil && _window != nil && hasNativeSubwindow(self))
        [_window _restackSubWindows];
    [self setNeedsDisplay: YES];
}

- (void) didAddSubview: (NSView *) subview {
    // Override hook; the default implementation does nothing.
}

- (void) willRemoveSubview: (NSView *) subview {
    // Override hook; the default implementation does nothing.
}

- (void) setAutoresizesSubviews: (BOOL) flag {
    NS_EXTRA(NSView, self)->_autoresizesSubviews = flag;
}

- (void) setAutoresizingMask: (NSAutoresizingMaskOptions) mask {
    if (NS_EXTRA(NSView, self)->_autoresizingMask == mask)
        return;
    NS_EXTRA(NSView, self)->_autoresizingMask = mask;
    layoutInputsChanged(self);
}

- (void) setFocusRingType: (NSFocusRingType) value {
    NS_EXTRA(NSView, self)->_focusRingType = value;
    [self setNeedsDisplay: YES];
}

- (void) setTag: (NSInteger) tag {
    NS_EXTRA(NSView, self)->_tag = tag;
}

// The key view links are not retained, and a view can be released while other
// views still link to it: they are zeroing weak references, so the link reads
// nil once the view is gone.
- (void) _setPreviousKeyView: (NSView *) previous {
    objc_storeWeak((id *) &NS_EXTRA(NSView, self)->_previousKeyView, previous);
}

- (void) setNextKeyView: (NSView *) next {
    if (next)
        [next _setPreviousKeyView: self];
    else
        [[self nextKeyView] _setPreviousKeyView: nil];

    objc_storeWeak((id *) &NS_EXTRA(NSView, self)->_nextKeyView, next);
}

- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    // Documented default: a click that activates the window isn't passed on.
    return NO;
}

// There are no touch devices on this platform, so no touches are ever
// delivered; the flags are stored as the documented (deprecated) properties.
- (BOOL) acceptsTouchEvents {
    return NS_EXTRA(NSView, self)->_acceptsTouchEvents;
}

- (void) setAcceptsTouchEvents: (BOOL) accepts {
    NS_EXTRA(NSView, self)->_acceptsTouchEvents = accepts;
}

- (BOOL) wantsRestingTouches {
    return NS_EXTRA(NSView, self)->_wantsRestingTouches;
}

- (void) setWantsRestingTouches: (BOOL) wants {
    NS_EXTRA(NSView, self)->_wantsRestingTouches = wants;
}

- (void) setToolTip: (NSString *) string {
    [self removeAllToolTips];
    if (string != nil && ![string isEqualToString: @""])
        [self addToolTipRect: [self bounds] owner: string userData: NULL];
}

- (NSToolTipTag) addToolTipRect: (NSRect) rect
                          owner: object
                       userData: (void *) userData
{
    NSTrackingArea *area = nil;

    area = [[NSTrackingArea alloc] _initWithRect: rect
                                         options: 0
                                           owner: object
                                        userData: userData
                                  retainUserData: NO
                                       isToolTip: YES
                                        isLegacy: NO];
    [area _setFromTagAPI: YES];
    NSToolTipTag tag = [area _tag];
    [NS_EXTRA(NSView, self)->_trackingAreas addObject: area];
    [area release];

    [self _trackingAreasChanged];

    return tag;
}

// A tag that does not name an area of this view (it was removed, or was never
// issued) is ignored.
- (void) _removeAreaWithTag: (NSInteger) tag {
    NSMutableArray *areas = NS_EXTRA(NSView, self)->_trackingAreas;
    NSInteger count = [areas count];

    while (--count >= 0) {
        NSTrackingArea *area = [areas objectAtIndex: count];

        if ([area _isFromTagAPI] && [area _tag] == tag) {
            NSTrackingArea *toolTipArea = [area _isToolTip] ? [area retain] : nil;
            [areas removeObjectAtIndex: count];
            [self _trackingAreasChanged];
            if (toolTipArea != nil) {
                [[self window] _toolTipAreaWasRemoved: toolTipArea];
                [toolTipArea release];
            }
            break;
        }
    }
}

- (void) removeToolTip: (NSToolTipTag) tag {
    [self _removeAreaWithTag: tag];
}

- (void) removeAllToolTips {
    NSMutableArray *areas = NS_EXTRA(NSView, self)->_trackingAreas;
    NSMutableArray *removed = [NSMutableArray array];
    NSInteger count = [areas count];

    while (--count >= 0) {
        NSTrackingArea *area = [areas objectAtIndex: count];
        if ([area _isToolTip]) {
            [removed addObject: area];
            [areas removeObjectAtIndex: count];
        }
    }

    [self _trackingAreasChanged];
    for (NSTrackingArea *area in removed)
        [[self window] _toolTipAreaWasRemoved: area];
}

- (void) addCursorRect: (NSRect) rect cursor: (NSCursor *) cursor {
    NSCursorRect *cursorRect = [[NSCursorRect alloc] initWithCursor: cursor];
    NSTrackingArea *area = nil;

    area = [[NSTrackingArea alloc]
             _initWithRect: rect
                   options: NSTrackingCursorUpdate | NSTrackingActiveInKeyWindow
                     owner: cursorRect
                  userData: NULL
            retainUserData: NO
                 isToolTip: NO
                  isLegacy: YES];
    [NS_EXTRA(NSView, self)->_trackingAreas addObject: area];
    [area release];
    [cursorRect release];

    [self _trackingAreasChanged];
}

- (void) removeCursorRect: (NSRect) rect cursor: (NSCursor *) cursor {
    NSInteger count = [NS_EXTRA(NSView, self)->_trackingAreas count];

    while (--count >= 0) {
        NSTrackingArea *area = [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: count];
        NSObject *candidate = [area owner];

        if ([area _isLegacy] == YES &&
            [candidate isKindOfClass: [NSCursorRect class]] == YES &&
            [(NSCursorRect *) candidate cursor] == cursor) {
            [NS_EXTRA(NSView, self)->_trackingAreas removeObjectAtIndex: count];
            break;
        }
    }

    [self _trackingAreasChanged];
}

- (void) discardCursorRects {
    NSInteger count = [NS_EXTRA(NSView, self)->_trackingAreas count];

    while (--count >= 0) {
        NSTrackingArea *area = [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: count];

        if ([area _isLegacy] == YES &&
            ([area options] & NSTrackingCursorUpdate)) {
            [NS_EXTRA(NSView, self)->_trackingAreas removeObjectAtIndex: count];
        }
    }

    [[self subviews] makeObjectsPerformSelector: _cmd];

    [self _trackingAreasChanged];
}

- (void) resetCursorRects {
    // do nothing
}

- (void) _collectTrackingAreasForWindowInto: (NSMutableArray *) collector {
    if (NS_EXTRA(NSView, self)->_NSViewHiddenFlag == NO) {
        NSUInteger i, count;

        if (!NS_EXTRA(NSView, self)->_validTrackingAreas) {
            /* We don't clear the tracking areas, they are managed by the view
             * with add/remove
             */
            [self updateTrackingAreas];
            NS_EXTRA(NSView, self)->_validTrackingAreas = YES;
        }

        count = [NS_EXTRA(NSView, self)->_trackingAreas count];
        for (i = 0; i < count; i++) {
            NSTrackingArea *area = [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: i];
            NSRect rectOfInterest;

            // With this option the area covers whatever part of the view is
            // visible now, and the rect it was created with plays no part.
            if ([area options] & NSTrackingInVisibleRect)
                rectOfInterest = [self visibleRect];
            else
                rectOfInterest = NSIntersectionRect([area rect], [self bounds]);

            if (rectOfInterest.size.width > 0. &&
                rectOfInterest.size.height > 0.) {
                [area _setView: self];

                [area _setRectInWindow: [self convertRect: rectOfInterest
                                                   toView: nil]];

                [collector addObject: [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: i]];
            }
        }

        NSArray *subviews = [self subviews];
        // Collect subviews' areas _after_ collecting our own.
        count = [subviews count];
        for (i = 0; i < count; i++)
            [(NSView *) [subviews objectAtIndex: i]
                    _collectTrackingAreasForWindowInto: collector];
    }
}

// A snapshot: -updateTrackingAreas overrides commonly walk the array while
// removing each area from the view.
- (NSArray *) trackingAreas {
    return [[NS_EXTRA(NSView, self)->_trackingAreas copy] autorelease];
}

- (void) _trackingAreasChanged {
    [[self window] _invalidateTrackingAreas];
}

- (void) addTrackingArea: (NSTrackingArea *) trackingArea {
    [NS_EXTRA(NSView, self)->_trackingAreas addObject: trackingArea];
    [self _trackingAreasChanged];
}

- (void) removeTrackingArea: (NSTrackingArea *) trackingArea {
    [NS_EXTRA(NSView, self)->_trackingAreas removeObjectIdenticalTo: trackingArea];
    [self _trackingAreasChanged];
}

- (void) updateTrackingAreas {
    [self _trackingAreasChanged];
}

- (NSTrackingRectTag) addTrackingRect: (NSRect) rect
                                owner: owner
                             userData: (void *) userData
                         assumeInside: (BOOL) assumeInside
{
    NSTrackingAreaOptions options =
            NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways;
    NSTrackingArea *area = nil;

    if (assumeInside == YES)
        options |= NSTrackingAssumeInside;

    area = [[NSTrackingArea alloc] _initWithRect: rect
                                         options: options
                                           owner: owner
                                        userData: NULL
                                  retainUserData: NO
                                       isToolTip: NO
                                        isLegacy: NO];
    [area _setFromTagAPI: YES];
    NSTrackingRectTag tag = [area _tag];
    [NS_EXTRA(NSView, self)->_trackingAreas addObject: area];
    [area release];

    [self _trackingAreasChanged];

    return tag;
}

- (void) removeTrackingRect: (NSTrackingRectTag) tag {
    [self _removeAreaWithTag: tag];
}

static char inputContextKey;

// Created on first use for a view that is a text input client.
- (NSTextInputContext *) inputContext {
    if (![self conformsToProtocol: @protocol(NSTextInputClient)])
        return nil;

    NSTextInputContext *context =
            objc_getAssociatedObject(self, &inputContextKey);
    if (context == nil) {
        context = [[NSTextInputContext alloc]
                initWithClient: (id<NSTextInputClient>) self];
        objc_setAssociatedObject(self, &inputContextKey, context,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [context release];
    }
    return context;
}

- (void) registerForDraggedTypes: (NSArray *) types {
    types = [types copy];
    [NS_EXTRA(NSView, self)->_draggedTypes release];
    NS_EXTRA(NSView, self)->_draggedTypes = types;
}

- (void) unregisterDraggedTypes {
    [NS_EXTRA(NSView, self)->_draggedTypes release];
    NS_EXTRA(NSView, self)->_draggedTypes = nil;
}

- (NSArray *) registeredDraggedTypes {
    return NS_EXTRA(NSView, self)->_draggedTypes;
}

- (void) _deepResignFirstResponder {
    if ([_window firstResponder] == self)
        [_window makeFirstResponder: nil];

    [[self subviews] makeObjectsPerformSelector: _cmd];
}

- (void) removeFromSuperview {
    [[self retain] autorelease];
    [_superview setNeedsDisplayInRect: viewRectInSuperview(self, _superview)];
    [self removeFromSuperviewWithoutNeedingDisplay];
}

- (void) _removeViewWithoutDisplay: (NSView *) view {
    [_subviews removeObjectIdenticalTo: view];
    viewLayoutChanged(self);
}

- (void) removeFromSuperviewWithoutNeedingDisplay {
    [self _removeFromSuperviewSendingMoveHooks: YES];
}

// With hooks the superview change is announced to the view itself, as
// -viewWillMoveToSuperview: nil and -viewDidMoveToSuperview. Adding the view
// to another superview announces its own move and passes NO.
- (void) _removeFromSuperviewSendingMoveHooks: (BOOL) moveHooks {
    [[self retain] autorelease];
    NSView *removeFrom = [_superview retain];
    moveHooks = moveHooks && removeFrom != nil;
    NSWindow *window = [[self window] retain];

    if (moveHooks)
        [self viewWillMoveToSuperview: nil];
    [removeFrom willRemoveSubview: self];

    for (NSView *ancestor = _superview; ancestor != nil; ancestor = [ancestor superview]) {
        for (NSLayoutConstraint *constraint in [ancestor constraints]) {
            id items[4];
            NSUInteger count = [constraint _getItems: items];
            for (NSUInteger i = 0; i < count; i++) {
                NSView *view = viewOfLayoutItem(items[i]);
                if ([view isKindOfClass:[NSView class]] && [view isDescendantOf:self]) {
                    [constraint setActive:NO];
                    break;
                }
            }
        }
    }

    [self _deepResignFirstResponder];
    BOOL wasHidden = [self isHiddenOrHasHiddenAncestor];
    if (!NSIsEmptyRect(NS_EXTRA(NSView, self)->_textOverhang))
        [_superview setNeedsDisplayInRect: NS_EXTRA(NSView, self)->_textOverhang];
    NS_EXTRA(NSView, self)->_textOverhang = NSZeroRect;
    NS_EXTRA(NSView, self)->_textOverhangKnown = NO;
    [self _setSuperview: nil];
    // When the view only moves to another superview, the move itself tells
    // it whether its hidden state changed.
    if (moveHooks && wasHidden && !NS_EXTRA(NSView, self)->_NSViewHiddenFlag)
        sendHiddenStateChange(self, NO);
    [self _setWindow: nil];

    [removeFrom _removeViewWithoutDisplay: self];
    // QUIRK: removing a subview re-sorts the remaining subview layers to subview order after manual sublayer moves.
    // Not documented. Evidence (tier 2, black-box observation of the public API on macOS 10.14.4 and 26.7.3): after
    // the fourth sublayer of four layer-backed subviews is moved to index 0, removing the second subview leaves the
    // sublayers of the others in subview order.
    // Test: tests/appkit-subview-remove-resorts-sublayers.m
    [removeFrom _synchronizeSublayerOrder];
    if (moveHooks) {
        [self viewDidMoveToSuperview];
        postViewMovedInWindow(self);
    }
    [window _invalidateTrackingAreas];
    [window release];
    [removeFrom release];
}

- (void) viewWillMoveToSuperview: (NSView *) view {
    // Intentionally empty.
}

- (void) viewDidMoveToSuperview {
    // Intentionally empty.
}

- (void) viewDidChangeBackingProperties {
}

// Tells this view and, depth first, its subviews that the window's backing
// properties changed.
- (void) _backingPropertiesDidChange {
    [self viewDidChangeBackingProperties];
    for (NSView *subview in [[[self subviews] copy] autorelease])
        [subview _backingPropertiesDidChange];
}

// Asks the delegates in a layer tree whether their layers take the new scale of the window. A delegate that does not
// answer keeps the scale of its layer; that of a layer that shows an NSImage is not asked.
static void layersInheritContentsScale(CALayer *layer, CGFloat scale, NSWindow *window) {
    id delegate = [layer delegate];
    if ([delegate respondsToSelector: @selector(layer:shouldInheritContentsScale:fromWindow:)] &&
        ![[[layer _copyContents] autorelease] isKindOfClass: [NSImage class]] &&
        [delegate layer: layer shouldInheritContentsScale: scale fromWindow: window])
        [layer setContentsScale: scale];
    for (CALayer *sublayer in [[[layer sublayers] copy] autorelease])
        layersInheritContentsScale(sublayer, scale, window);
}

// Every layer of the window is in the tree of one view's layer that has no layer above it.
- (void) _layersInheritBackingScale {
    if ([self layer] != nil && [[self layer] superlayer] == nil)
        layersInheritContentsScale([self layer], [_window backingScaleFactor], _window);
    for (NSView *subview in [[[self subviews] copy] autorelease])
        [subview _layersInheritBackingScale];
}

- (void) viewDidChangeEffectiveAppearance {
}

- (NSViewController *) _viewController {
    return NS_EXTRA(NSView, self)->_viewController;
}

- (void) _setViewController: (NSViewController *) controller {
    NS_EXTRA(NSView, self)->_viewController = controller;
}

- (void) viewWillMoveToWindow: (NSWindow *) window {
    // Intentionally empty.
}

- (void) viewDidMoveToWindow {
    // Default implementation does nothing
}

- (BOOL) shouldDelayWindowOrderingForEvent: (NSEvent *) event {
    // Subclasses return YES to keep a click from bringing the window forward.
    return NO;
}

- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    int i, count = [_subviews count];

    for (i = 0; i < count; i++)
        [[_subviews objectAtIndex: i] resizeWithOldSuperviewSize: oldSize];
}

- (void) resizeWithOldSuperviewSize: (NSSize) oldSize {
    NSRect superFrame = [_superview frame];
    NSRect frame = [self frame];
    BOOL originChanged = NO, sizeChanged = NO;

    if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMinXMargin) {
        if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewWidthSizable) {
            if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxXMargin) {
                frame.origin.x += ((superFrame.size.width - oldSize.width) / 3);
                frame.size.width +=
                        ((superFrame.size.width - oldSize.width) / 3);
            } else {
                frame.origin.x += ((superFrame.size.width - oldSize.width) / 2);
                frame.size.width +=
                        ((superFrame.size.width - oldSize.width) / 2);
            }
            originChanged = YES;
            sizeChanged = YES;
        } else if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxXMargin) {
            frame.origin.x += ((superFrame.size.width - oldSize.width) / 2);
            originChanged = YES;
        } else {
            frame.origin.x += superFrame.size.width - oldSize.width;
            originChanged = YES;
        }
    } else if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewWidthSizable) {
        if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxXMargin)
            frame.size.width += ((superFrame.size.width - oldSize.width) / 2);
        else
            frame.size.width += superFrame.size.width - oldSize.width;
        sizeChanged = YES;
    } else if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxXMargin) {
        // don't move or resize
    }

    if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMinYMargin) {
        if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewHeightSizable) {
            if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxYMargin) {
                frame.origin.y +=
                        ((superFrame.size.height - oldSize.height) / 3);
                frame.size.height +=
                        ((superFrame.size.height - oldSize.height) / 3);
            } else {
                frame.origin.y +=
                        ((superFrame.size.height - oldSize.height) / 2);
                frame.size.height +=
                        ((superFrame.size.height - oldSize.height) / 2);
            }
            originChanged = YES;
            sizeChanged = YES;
        } else if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxYMargin) {
            frame.origin.y += ((superFrame.size.height - oldSize.height) / 2);
            originChanged = YES;
        } else {
            frame.origin.y += superFrame.size.height - oldSize.height;
            originChanged = YES;
        }
    } else if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewHeightSizable) {
        if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxYMargin)
            frame.size.height +=
                    ((superFrame.size.height - oldSize.height) / 2);
        else
            frame.size.height += superFrame.size.height - oldSize.height;
        sizeChanged = YES;
    }

    if (originChanged || sizeChanged)
        [self setFrame: frame];
}

- (BOOL) inLiveResize {
    return NS_EXTRA(NSView, self)->_inLiveResize;
}

- (BOOL) preservesContentDuringLiveResize {
    return NO;
}

- (NSRect) rectPreservedDuringLiveResize {
    // Nothing is preserved unless a subclass opts in.
    return NSZeroRect;
}

- (void) viewWillStartLiveResize {
    NS_EXTRA(NSView, self)->_inLiveResize = YES;
    [_subviews makeObjectsPerformSelector: _cmd];
}

- (void) viewDidEndLiveResize {
    NS_EXTRA(NSView, self)->_inLiveResize = NO;
    [_subviews makeObjectsPerformSelector: _cmd];
}

- (BOOL) enterFullScreenMode: (NSScreen *) screen
                 withOptions: (NSDictionary *) options
{
    return NSViewEnterFullScreen(self, screen, options);
}

- (BOOL) isInFullScreenMode {
    return NSViewIsInFullScreen(self);
}

- (void) exitFullScreenModeWithOptions: (NSDictionary *) options {
    NSViewExitFullScreen(self);
}

- (NSClipView *) _enclosingClipView {
    id result = [self superview];

    for (; result != nil; result = [result superview])
        if ([result isKindOfClass: [NSClipView class]])
            return result;

    return nil;
}

- (void) scrollPoint: (NSPoint) point {
    // A clip view scrolls itself: its subclasses (a draggable timeline, for one) send this to self.
    NSClipView *clipView = [self isKindOfClass: [NSClipView class]] ? (NSClipView *) self : [self _enclosingClipView];

    if (clipView != nil) {
        NSPoint origin = clipView == self ? point : [self convertPoint: point toView: clipView];

        [clipView scrollToPoint: origin];
    }
}

- (BOOL) scrollRectToVisible: (NSRect) rect {
    NSClipView *clipView = [self _enclosingClipView];
    NSView *documentView = [clipView documentView];
    // Current the document view visible rect in document view space
    NSRect vRect = [clipView documentVisibleRect];
    // Convert what we want in the document view space
    rect = [documentView convertRect: rect fromView: self];

    // Do the minimal amount of scrolling to show the rect

    // Missing amount on the four directions
    CGFloat missingLeft = NSMinX(vRect) - NSMinX(rect);
    CGFloat missingRight = NSMaxX(rect) - NSMaxX(vRect);

    CGFloat missingTop = NSMinY(vRect) - NSMinY(rect);
    CGFloat missingBottom = NSMaxY(rect) - NSMaxY(vRect);

    CGFloat dx = 0.;
    CGFloat dy = 0.;

    if (missingLeft * missingRight < 0) {
        // We need to scroll in one direction - no need to scroll if we're
        // missing bits both ways or if everything is visible

        // Let's do the minimal amount of scrolling
        if (fabs(missingLeft) < fabs(missingRight)) {
            dx = -missingLeft;
        } else {
            dx = missingRight;
        }
    }

    if (missingTop * missingBottom < 0) {
        // We need to scroll in one direction - no need to scroll if we're
        // missing bits both ways or if everything is visible

        // Let's do the minimal amount of scrolling
        if (fabs(missingTop) < fabs(missingBottom)) {
            dy = -missingTop;
        } else {
            dy = missingBottom;
        }
    }
    if (dx != 0 || dy != 0) {
        NSPoint pt = vRect.origin;
        pt.x += dx;
        pt.y += dy;
        pt = [documentView convertPoint: pt toView: clipView];
        [clipView scrollToPoint: pt];
        return YES;
    }
    return NO;
}

- (void) scrollClipView: (NSClipView *) clipView toPoint: (NSPoint) newOrigin {
    NSUnimplementedMethod();
}

- (BOOL) mouse: (NSPoint) point inRect: (NSRect) rect {
    return NSMouseInRect(point, rect, [self isFlipped]);
}

- (void) reflectScrolledClipView: (NSClipView *) view {
    NSUnimplementedMethod();
}

- (void) allocateGState {
    // unimplemented
}

- (void) releaseGState {
    // unimplemented
}

- (void) setUpGState {
    // do nothing
}

- (void) renewGState {
    // do nothing
}

- (BOOL) wantsLayer {
    return NS_EXTRA(NSView, self)->_wantsLayer;
}

- (CALayer *) layer {
    return _layer;
}

- (BOOL) wantsUpdateLayer {
    return NO;
}

- (void) updateLayer {
}

- (void) prepareForReuse {
    [self setAlphaValue: 1.0];
    [self setHidden: NO];
}

- (NSEdgeInsets) alignmentRectInsets {
    return NSEdgeInsetsMake(0, 0, 0, 0);
}

// The insets are measured in the view's own coordinates, so which of top and
// bottom touches the frame's origin depends on whether the view is flipped.
- (CGFloat) firstBaselineOffsetFromTop {
    return 0;
}

- (CGFloat) lastBaselineOffsetFromBottom {
    return 0;
}

- (CGFloat) baselineOffsetFromBottom {
    return [self lastBaselineOffsetFromBottom];
}

// A view that adds constraints in -updateConstraints measures zero until that phase has run, so run it first.
// Also runs inside -layout callbacks (macOS 26.1, P12b). Skipped for a view in -updateConstraints or an ancestor
// of one. macOS recurses without limit both when a view re-flags and measures itself and when it measures an
// ancestor (P12c, X45); this guard stops that. Darling-only, so no test asserts it.
- (NSSize) fittingSize {
    BOOL updating = NO;
    for (UpdatingView *u = updatingViews; u && !updating; u = u->outer)
        for (NSView *v = u->view; v && !updating; v = v->_superview)
            updating = (v == self);
    if (!updating)
        [self updateConstraintsForSubtreeIfNeeded];
    return DarlingLayoutFittingSize(self);
}

// The inset at the low-y edge follows the superview's flippedness, not the view's own (macOS 26.1 black-box
// probe P10); a view without a superview, never added or removed again, maps as in an unflipped one (P12).
static CGFloat alignmentOriginInset(NSView *view, NSEdgeInsets insets) {
    return [[view superview] isFlipped] ? insets.top : insets.bottom;
}

- (NSRect) frameForAlignmentRect: (NSRect) alignmentRect {
    NSEdgeInsets insets = [self alignmentRectInsets];
    CGFloat originInset = alignmentOriginInset(self, insets);
    return NSMakeRect(alignmentRect.origin.x - insets.left, alignmentRect.origin.y - originInset,
                      alignmentRect.size.width + insets.left + insets.right,
                      alignmentRect.size.height + insets.top + insets.bottom);
}

- (NSRect) alignmentRectForFrame: (NSRect) frame {
    NSEdgeInsets insets = [self alignmentRectInsets];
    CGFloat originInset = alignmentOriginInset(self, insets);
    return NSMakeRect(frame.origin.x + insets.left, frame.origin.y + originInset,
                      frame.size.width - insets.left - insets.right,
                      frame.size.height - insets.top - insets.bottom);
}

- (BOOL) canDrawSubviewsIntoLayer {
    return NS_EXTRA(NSView, self)->_canDrawSubviewsIntoLayer;
}

- (void) setCanDrawSubviewsIntoLayer: (BOOL) value {
    NS_EXTRA(NSView, self)->_canDrawSubviewsIntoLayer = value;
}

- (NSTouchTypeMask) allowedTouchTypes {
    return NS_EXTRA(NSView, self)->_allowedTouchTypes;
}

- (void) setAllowedTouchTypes: (NSTouchTypeMask) value {
    NS_EXTRA(NSView, self)->_allowedTouchTypes = value;
}

- (CALayer *) makeBackingLayer {
    return [NSViewBackingLayer layer];
}

- (void) _removeLayerFromSuperlayer {
    [_layer removeFromSuperlayer];
    [NS_EXTRA(NSView, self)->_layerContext invalidate];
    [NS_EXTRA(NSView, self)->_layerContext release];
    NS_EXTRA(NSView, self)->_layerContext = nil;
}

// Native root-layer windows must follow the view tree as well as CALayer.
// The native windows of root layers are placed from the top of the platform window, so they must follow a
// window resize even when no view frame changed.
- (void) _updateLayerContextFrames {
    updateLayerContextFrames(self);
}

- (void) _updateLayerVisibility {
    BOOL hidden = [self isHiddenOrHasHiddenAncestor];
    [_layer setHidden: hidden];
    [NS_EXTRA(NSView, self)->_layerContext setHidden: hidden];
    for (NSView *child in _subviews)
        [child _updateLayerVisibility];
}

- (CGSubWindow *) _layerContextSubWindow {
    return [NS_EXTRA(NSView, self)->_layerContext subwindow];
}

- (void) _createLayerContextIfNeeded {
    if (NS_EXTRA(NSView, self)->_layerContext == nil && [_superview layer] == nil && _window != nil) {
        NS_EXTRA(NSView, self)->_layerContext = [[CALayerContext alloc] initWithFrame: layerContextFrame(self)];
        [NS_EXTRA(NSView, self)->_layerContext setLayer: _layer];
        if (_window) {
            [NS_EXTRA(NSView, self)->_layerContext setClipRect: layerContextClipRect(self)];
            [NS_EXTRA(NSView, self)->_layerContext setSubwindow: [_window _createSubWindowWithFrame: layerContextFrame(self)]];
            [self _updateLayerVisibility];
            [_window _restackSubWindows];
        }
    }
}

- (void) _addLayerToSuperlayer {
    if (_layer == nil) {
        return;
    }
    CALayer *superlayer = [_superview layer];
    if (superlayer != nil) {
        if ([_layer superlayer] != superlayer || NS_EXTRA(NSView, self)->_layerContext != nil) {
            [self _removeLayerFromSuperlayer];
            [superlayer addSublayer: _layer];
            // where the layer goes depends on the superview it now has
            configureLayerGeometry(self);
            // A view that gets its layer after a later sibling did is not the last one in the subviews
            if ([_superview _hasLayerBackedSubviewAfter: self])
                [_superview _synchronizeSublayerOrder];
        }
    } else {
        [self _createLayerContextIfNeeded];
        configureLayerGeometry(self);
    }
}

- (BOOL) _hasLayerBackedSubviewAfter: (NSView *) subview {
    if (_layer == nil)
        return NO;
    BOOL sawLater = NO;
    for (NSView *last in [_subviews reverseObjectEnumerator]) {
        if (last == subview)
            return sawLater;
        CALayer *sublayer = [last layer];
        if (sublayer != nil && [sublayer superlayer] == _layer)
            sawLater = YES;
    }
    return NO;
}

// The sublayers that belong to the subviews are kept in the order of the
// subviews, so that the view that is last in -subviews is drawn on top. Other
// sublayers of the view's layer (added by the application) stay below them, in
// the order they have.
// QUIRK: the other sublayers come first, whatever place the application gave them and whether a subview was added,
// moved or removed. Not documented. Evidence (tier 2, black-box observation of the public API on macOS 10.14.4
// and 26.7.3): an application layer inserted at any index below four layer-backed subviews ends at index 0 after a
// subview is removed or another one added.
// Test: tests/appkit-subview-remove-resorts-sublayers.m
- (void) _synchronizeSublayerOrder {
    if (_layer == nil)
        return;

    NSMutableArray *wanted = [NSMutableArray arrayWithCapacity: [_subviews count]];
    for (NSView *subview in _subviews) {
        CALayer *sublayer = [subview layer];
        if (sublayer != nil && [sublayer superlayer] == _layer)
            [wanted addObject: sublayer];
    }

    // Usually there are no other sublayers, and the order is right already.
    NSArray *current = [_layer sublayers];
    if ([wanted isEqualToArray: current])
        return;

    // A set of pointers: a search in the array for each sublayer would make adding many subviews one by one cubic.
    CFMutableSetRef wantedSet = CFSetCreateMutable(NULL, 0, NULL);
    for (CALayer *sublayer in wanted)
        CFSetAddValue(wantedSet, sublayer);
    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity: [current count]];
    for (CALayer *sublayer in current) {
        if (!CFSetContainsValue(wantedSet, sublayer))
            [ordered addObject: sublayer];
    }
    CFRelease(wantedSet);
    [ordered addObjectsFromArray: wanted];

    if (![ordered isEqualToArray: current])
        [_layer setSublayers: ordered];
}

/*
  When turning off layering, we only turn off layers below us which did not want
  a layer Layers which did want a layer are not touched, nor are their children.
 */
static inline void clearOwnedBackingLayerDelegate(NSView *self) {
    if (NS_EXTRA(NSView, self)->_NSViewOwnsBackingLayer) {
        NS_EXTRA(NSView, self)->_NSViewOwnsBackingLayer = NO;
        if ([self->_layer delegate] == self)
            [self->_layer setDelegate: nil];
    }
}

// What a view drew in the window's backing store stays there when the view gets a layer, and the layer is blended over
// it: whatever the view draws translucent would show twice. The views behind it draw that area again, and as they are
// their own content now, the view and its subviews are drawn into their layers. The same goes the other way round.
// A view with a layer-backed superview has nothing in the backing store.
// During a display pass the request waits for the end of the pass: the area may be larger than what the pass draws,
// and the views on the way there drop their requests when they are done.
// Test: tests/appkit-translucent-view-drawn-once.m
static NSView *viewBeingPrinted;

// A display pass draws the rectangles it is for (`rects`, in the coordinates of `root`, the view it starts at) and nothing
// else: a view that drew more than what the views behind it draw again would be drawn over its own old pixels.
typedef struct {
    NSView *root;
    NSRect *rects;
    NSInteger count;
} DisplayPass;

static __thread DisplayPass displayPass;
// The view whose invalid rectangles the next pass is for, not all of the rectangle it is given.
static __thread NSView *displaysInvalidRectsOf;
// The subview the running pass continues with, to tell it from a display that a view asks for while it draws.
static __thread NSView *displayPassContinuesIn;

typedef struct RepaintRequest {
    struct RepaintRequest *next;
    NSView *view;
} RepaintRequest;

static __thread RepaintRequest *repaintRequests;

static void repaintBackingStoreBehind(NSView *view) {
    NSView *superview = view->_superview;

    if (view->_window == nil || superview == nil || superview->_layer != nil)
        return;
    if (displayPass.root == nil || viewBeingPrinted != nil) {
        [superview setNeedsDisplayInRect: viewRectInSuperview(view, superview)];
        return;
    }
    RepaintRequest *request = malloc(sizeof(*request));
    if (request == NULL)
        return;
    request->view = [view retain];
    request->next = repaintRequests;
    repaintRequests = request;
}

static void performRepaintRequests(void) {
    while (repaintRequests != NULL) {
        RepaintRequest *request = repaintRequests;
        NSView *view = request->view, *superview = view->_superview;

        repaintRequests = request->next;
        free(request);
        if (view->_window != nil && superview != nil && superview->_layer == nil)
            [superview displayRect: viewRectInSuperview(view, superview)];
        [view release];
    }
}

- (void) _removeLayerBackedViewsFromTree {
    if (NS_EXTRA(NSView, self)->_wantsLayer) {
        [_layer removeFromSuperlayer];
        [self _createLayerContextIfNeeded];
    } else {
        [self _removeLayerFromSuperlayer];

        if (NS_EXTRA(NSView, self)->_NSViewOwnsBackingLayer) {
            clearOwnedBackingLayerDelegate(self);
            NS_EXTRA(NSView, self)->_clipsToBounds = [self clipsToBounds];
            [_layer release];
            _layer = nil;
            repaintBackingStoreBehind(self);
        }

        [_subviews makeObjectsPerformSelector: _cmd];
    }
}

- (void) _createLayersInTreeIfNeeded {
    if (!NSViewLayersEnabled)
        return;

    BOOL createdBackingLayer = NO;
    if (_layer == nil) {
        _layer = [[self makeBackingLayer] retain];
        createdBackingLayer = (_layer != nil);
        NS_EXTRA(NSView, self)->_NSViewOwnsBackingLayer = createdBackingLayer;
        // As for -setLayer:, a policy set before an overridden -makeBackingLayer supplies a custom layer is dropped (macOS 26.7.3).
        if (createdBackingLayer && ![_layer isKindOfClass: [NSViewBackingLayer class]])
            NS_EXTRA(NSView, self)->_hasExplicitLayerContentsRedrawPolicy = NO;
        [_layer setOpacity: NS_EXTRA(NSView, self)->_alphaValue];
        [_layer setMasksToBounds: NS_EXTRA(NSView, self)->_clipsToBounds];
        CGFloat cornerRadius = [objc_getAssociatedObject(self, &cornerRadiusKey) doubleValue];
        if (cornerRadius > 0) {
            [_layer setCornerRadius: cornerRadius];
            [_layer setMasksToBounds: YES];
        }
        configureLayerGeometry(self);
        configureLayerMask(self);
        if (NS_EXTRA(NSView, self)->_shadow != nil)
            configureLayerShadow(self);
    }

    [self _addLayerToSuperlayer];
    [self _updateLayerVisibility];

    if (createdBackingLayer) {
        // Per https://developer.apple.com/documentation/appkit/nsview/makebackinglayer() , the view is the delegate of its backing layer.
        [_layer setDelegate: self];
        // A new layer starts clean; a custom one displays only when invalidated.
        [self _setCustomLayerNeedsDisplayInRect: NSZeroRect whole: YES];
        repaintBackingStoreBehind(self);
    }

    [_subviews makeObjectsPerformSelector: _cmd];
}

// The root layer of a view has a native window of its own, which covers what the views without a layer
// draw in the window's backing store. A view that overlaps a layer-backed sibling ordered below it is
// therefore layer-backed too, so that it shows above that sibling, as it does on macOS, where the views of
// a window are composited in one layer tree: a label over a view that only sets its layer's background
// color, for one. The view stays layer-backed without wanting a layer. Its subviews have to follow, as
// the ones left without a layer would draw into the backing store again, under the sibling's window.
// A view is changed once; later displays only look at the views still without a layer, and at nothing
// when no subview has one.
// Test: tests/appkit-layer-backed-sibling-overlap.m
- (void) _layerBackSubviewsOverLayerBackedSiblings {
    if (_layer != nil || _window == nil || !NSViewLayersEnabled)
        return;

    NSRect *layerFrames = NULL;
    NSUInteger layerCount = 0;
    for (NSView *view in _subviews) {
        if ([view isHidden])
            continue;
        if (view->_layer == nil) {
            for (NSUInteger below = 0; below < layerCount; ++below) {
                if (NSIntersectsRect(layerFrames[below], view->_frame)) {
                    [view _createLayersInTreeIfNeeded];
                    [view setNeedsDisplay: YES];
                    break;
                }
            }
        }
        if (view->_layer != nil) {
            if (layerFrames == NULL)
                layerFrames = malloc(sizeof(NSRect) * [_subviews count]);
            layerFrames[layerCount++] = view->_frame;
        }
    }
    free(layerFrames);
}

- (void) setWantsLayer: (BOOL) value {
    if (!value) {
        if (NS_EXTRA(NSView, self)->_wantsLayer) {
            NS_EXTRA(NSView, self)->_wantsLayer = NO;
            if ([_superview layer] == nil)
                [self _removeLayerBackedViewsFromTree];
        }
    } else {
        if (!NS_EXTRA(NSView, self)->_wantsLayer) {
            NS_EXTRA(NSView, self)->_wantsLayer = YES;
            [self _createLayersInTreeIfNeeded];
        }
    }
}

- (void) setLayer: (CALayer *) value {
    if (!NSViewLayersEnabled)
        return;

    if (value != _layer) {
        [_subviews makeObjectsPerformSelector: @selector
                   (_removeLayerFromSuperlayer)];

        // Observed on macOS 26.7.3: installing a custom layer drops a layerContentsRedrawPolicy set earlier, so the view reads
        // Never again; a policy set after -setLayer: stays. Test: tests/appkit-view-custom-layer-redisplay.m
        if (value != nil && ![value isKindOfClass: [NSViewBackingLayer class]])
            NS_EXTRA(NSView, self)->_hasExplicitLayerContentsRedrawPolicy = NO;

        // The next layer clips as this one did, whatever it was set to before.
        NS_EXTRA(NSView, self)->_clipsToBounds = [self clipsToBounds];
        [value setMasksToBounds: NS_EXTRA(NSView, self)->_clipsToBounds];

        value = [value retain];

        if (_layer == nil) {
            if (value != nil) {
                _layer = value;
                [self _addLayerToSuperlayer];
                repaintBackingStoreBehind(self);
            }
        } else if (value == nil) {
            [self _removeLayerFromSuperlayer];
            clearOwnedBackingLayerDelegate(self);
            [_layer release];
            _layer = nil;
            repaintBackingStoreBehind(self);
        } else {
            [[_superview layer] replaceSublayer: _layer with: value];
            clearOwnedBackingLayerDelegate(self);
            [_layer release];
            _layer = value;

            // The new layout puts a layer set in place of another one where the view is at once; the old one leaves it
            // unplaced until the view is next placed (observed on 10.14.4 with SDK 10.7 and SDK 10.14).
            if (layersUseGeometryFlipped())
                configureLayerGeometry(self);

            // The CALayerContext is created on the wantsLayer path
            // (-_addLayerToSuperlayer), so replacing the layer here left the new
            // layer without one. A CAMetalLayer with no context cannot vend
            // drawables: -[CAMetalLayer recreateDrawables] returns early without
            // _context, so -nextDrawable times out to nil and the layer never
            // renders anything. Re-point an existing context at the new layer, or
            // create one if this is the first.
            if (NS_EXTRA(NSView, self)->_layerContext != nil)
                [NS_EXTRA(NSView, self)->_layerContext setLayer: _layer];
            else
                [self _createLayerContextIfNeeded];
        }
        configureLayerFrameTransform(self);
        configureLayerMask(self);

        [_subviews
                makeObjectsPerformSelector: @selector(_addLayerToSuperlayer)];
        [self _updateLayerVisibility];
    }
}

- (NSViewLayerContentsPlacement) layerContentsPlacement {
    return NS_EXTRA(NSView, self)->_layerContentsPlacement;
}

- (void) setLayerContentsPlacement: (NSViewLayerContentsPlacement) value {
    NS_EXTRA(NSView, self)->_layerContentsPlacement = value;
}

// Default policy observed on macOS 26.1 (probes P13, P14, X59; SDK NSView.h): a plain view and a wantsUpdateLayer view
// start with OnSetNeedsDisplay; a view whose class overrides -drawRect: starts with DuringViewResize; a view with a
// custom layer (-makeBackingLayer, or -setLayer: in either order) reads Never, drawRect: or not (P13), with or
// without wantsUpdateLayer (X59).
// GUESS: a plain view given a custom layer by -setLayer: reads Never at the default policy (P13 probed that only
// for drawRect: views).
- (NSViewLayerContentsRedrawPolicy) layerContentsRedrawPolicy {
    if (NS_EXTRA(NSView, self)->_hasExplicitLayerContentsRedrawPolicy)
        return NS_EXTRA(NSView, self)->_layerContentsRedrawPolicy;
    if (_layer != nil && ![_layer isKindOfClass: [NSViewBackingLayer class]])
        return NSViewLayerContentsRedrawNever;
    // GUESS: stock cocotron controls override -drawRect: too, so they report DuringViewResize here; their default
    // on macOS is unprobed, and only the custom-layer path reads this getter.
    if (![self wantsUpdateLayer] && defaultNSViewDrawRectIMP != NULL &&
        class_getMethodImplementation(object_getClass(self), @selector(drawRect:)) != defaultNSViewDrawRectIMP)
        return NSViewLayerContentsRedrawDuringViewResize;
    return NSViewLayerContentsRedrawOnSetNeedsDisplay;
}

- (void) setLayerContentsRedrawPolicy: (NSViewLayerContentsRedrawPolicy) value {
    NS_EXTRA(NSView, self)->_layerContentsRedrawPolicy = value;
    NS_EXTRA(NSView, self)->_hasExplicitLayerContentsRedrawPolicy = YES;
}

- (NSArray *) backgroundFilters {
    NSUnimplementedMethod();
    return nil;
}

- (void) setBackgroundFilters: (NSArray *) filters {
    // FIXME: implement but dont warn
    //   NSUnimplementedMethod();
}

- (NSArray *) contentFilters {
    return NS_EXTRA(NSView, self)->_contentFilters;
}

- (void) setContentFilters: (NSArray *) filters {
    filters = [filters copy];
    [NS_EXTRA(NSView, self)->_contentFilters release];
    NS_EXTRA(NSView, self)->_contentFilters = filters;
}

- (CIFilter *) compositingFilter {
    return NS_EXTRA(NSView, self)->_compositingFilter;
}

- (void) setCompositingFilter: (CIFilter *) filter {
    filter = [filter copy];
    [NS_EXTRA(NSView, self)->_compositingFilter release];
    NS_EXTRA(NSView, self)->_compositingFilter = filter;
}

- (NSShadow *) shadow {
    return NS_EXTRA(NSView, self)->_shadow;
}

- (void) setShadow: (NSShadow *) shadow {
    // A shadow that was set on the layer itself stays when the view had none.
    BOOL changes = shadow != nil || NS_EXTRA(NSView, self)->_shadow != nil;
    shadow = [shadow copy];
    [NS_EXTRA(NSView, self)->_shadow release];
    NS_EXTRA(NSView, self)->_shadow = shadow;
    if (changes)
        configureLayerShadow(self);
}

- (BOOL) needsDisplay {
    return NS_EXTRA(NSView, self)->_needsDisplay;
}

/*
   If _needsDisplay is YES and there are no _invalidRects, invalid rect is
   bounds If _needsDisplay is YES and there are _invalidRects, invalid rect is
   union You can't just keep a running invalid rect because setting YES then
   changing the bounds should redraw the new bounds, but changing the bounds
   should not alter the invalidated rects.
 */

static NSRect unionOfInvalidRects(NSView *self) {
    NSRect result;

    if (NS_EXTRA(NSView, self)->_invalidRectCount == 0)
        result = [self visibleRect];
    else {
        int i;

        result = NS_EXTRA(NSView, self)->_invalidRects[0];

        for (i = 1; i < NS_EXTRA(NSView, self)->_invalidRectCount; i++)
            result = NSUnionRect(result, NS_EXTRA(NSView, self)->_invalidRects[i]);
    }

    return result;
}

static void removeRectFromInvalidInVisibleRect(NSView *self, NSRect rect,
                                               NSRect visibleRect)
{
    int count = NS_EXTRA(NSView, self)->_invalidRectCount;

    while (--count >= 0) {
        NS_EXTRA(NSView, self)->_invalidRects[count] =
                NSIntersectionRect(NS_EXTRA(NSView, self)->_invalidRects[count], visibleRect);

        if (NSContainsRect(rect, NS_EXTRA(NSView, self)->_invalidRects[count])) {
            int i;

            NS_EXTRA(NSView, self)->_invalidRectCount--;
            for (i = count; i < NS_EXTRA(NSView, self)->_invalidRectCount; i++)
                NS_EXTRA(NSView, self)->_invalidRects[i] = NS_EXTRA(NSView, self)->_invalidRects[i + 1];
        }
    }
    if (NS_EXTRA(NSView, self)->_invalidRectCount == 0) {
        if (NS_EXTRA(NSView, self)->_invalidRects != NULL) {
            NSZoneFree(NULL, NS_EXTRA(NSView, self)->_invalidRects);
            NS_EXTRA(NSView, self)->_invalidRects = NULL;
            // We killed the last invalidRect - we're clean now
            NS_EXTRA(NSView, self)->_needsDisplay = NO;
        } else if (NSContainsRect(rect, visibleRect)) {
            // We had no invalidRect, which means the full visibleRect was dirty
            // We're now clean
            NS_EXTRA(NSView, self)->_needsDisplay = NO;
        }
    }
}

- (BOOL) _hasOnlyPartialInvalidRects {
    return NS_EXTRA(NSView, self)->_needsDisplay &&
           NS_EXTRA(NSView, self)->_invalidRectCount > 0;
}

- (void) _clipInvalidRectsToRect: (NSRect) clipRect {
    int count = NS_EXTRA(NSView, self)->_invalidRectCount;
    NSRect *rects = NS_EXTRA(NSView, self)->_invalidRects;
    int out = 0;

    for (int i = 0; i < count; i++) {
        NSRect r = NSIntersectionRect(rects[i], clipRect);
        if (!NSIsEmptyRect(r))
            rects[out++] = r;
    }
    NS_EXTRA(NSView, self)->_invalidRectCount = out;
    if (out == 0) {
        if (rects != NULL) {
            NSZoneFree(NULL, rects);
            NS_EXTRA(NSView, self)->_invalidRects = NULL;
        }
        NS_EXTRA(NSView, self)->_needsDisplay = NO;
    }
}

static void clearRectsBeingRedrawn(NSView *self) {
    if (NS_EXTRA(NSView, self)->_rectsBeingRedrawn) {
        NSZoneFree(NULL, NS_EXTRA(NSView, self)->_rectsBeingRedrawn);
        NS_EXTRA(NSView, self)->_rectsBeingRedrawn = NULL;
        NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount = 0;
    }
}

static void clearInvalidRects(NSView *self) {
    if (NS_EXTRA(NSView, self)->_invalidRects != NULL)
        NSZoneFree(NULL, NS_EXTRA(NSView, self)->_invalidRects);
    NS_EXTRA(NSView, self)->_invalidRects = NULL;
    NS_EXTRA(NSView, self)->_invalidRectCount = 0;
    clearRectsBeingRedrawn(self);
}

static void clearNeedsDisplay(NSView *self) {
    if ([NSGraphicsContext inQuartzDebugMode]) {
        return;
    }
    clearInvalidRects(self);
    NS_EXTRA(NSView, self)->_needsDisplay = NO;
}

- (CADisplayLink *)displayLinkWithTarget:(id)target selector:(SEL)selector {
    _NSDisplayLinkTarget *proxy = [[_NSDisplayLinkTarget alloc]
        initWithOwner:self target:target selector:selector];
    CADisplayLink *link = [proxy displayLink];
    [proxy release];
    return link;
}

// The view that draws what `view` invalidates. A view with a layer draws into that layer, so it is its own
// root and nothing behind it needs redrawing. A view without a layer draws into the window's backing
// store, so it escalates to the nearest opaque ancestor, or the top of the hierarchy, to have what is
// behind it repainted.
// Test: tests/appkit-layer-draw-cost.m
static BOOL canBeOpaqueDisplayRoot(NSView *view) {
    return !rotatedInChain(view) && [view isOpaque];
}

static NSView *displayRootView(NSView *view) {
    // A view without a superview has nothing behind it: it is its own root, and it is not asked whether it is
    // opaque. Subclasses mark themselves for display (-setFocusRingType: and the like) in -initWithFrame:
    // before the state their -isOpaque reads exists.
    if (view->_layer != nil || view->_superview == nil)
        return view;
    NSView *opaque = nil;
    if (!rotatedInChain(view)) {
        opaque = [view opaqueAncestor];
    } else {
        for (NSView *v = view->_superview; v != nil; v = v->_superview) {
            if (canBeOpaqueDisplayRoot(v)) {
                opaque = v;
                break;
            }
        }
    }
    if (opaque != nil)
        return opaque;
    NSView *root = view;
    while ([root superview] != nil)
        root = [root superview];
    return root;
}

// Any custom layer (not AppKit's NSViewBackingLayer), whether installed via -makeBackingLayer or -setLayer:
// (SwiftUI's CGDrawingView and RenderBox views use -setLayer: plus an explicit layerContentsRedrawPolicy),
// is invalidated according to layerContentsRedrawPolicy (observed on macOS 26.1, probes P13 and P14):
// Never leaves the layer untouched; OnSetNeedsDisplay dirties on -setNeedsDisplay: / -setNeedsDisplayInRect:
// only; DuringViewResize / BeforeViewResize also dirty on a frame size change.
// GUESS: X59 saw no first display of a fresh -makeBackingLayer layer under the default Never policy, but its window was
// never ordered front, so a visible window may display it once; this code never does.
- (void) _setCustomLayerNeedsDisplayInRect: (NSRect) rect whole: (BOOL) whole {
    if (_layer == nil || [_layer isKindOfClass: [NSViewBackingLayer class]])
        return;
    NSViewLayerContentsRedrawPolicy policy = [self layerContentsRedrawPolicy];
    if (policy == NSViewLayerContentsRedrawNever)
        return;
    if (self == applyFrameNeedsDisplayView &&
        (!applyFrameNeedsDisplaySizeChanged || policy == NSViewLayerContentsRedrawOnSetNeedsDisplay))
        return;
    if (whole)
        [_layer setNeedsDisplay];
    else
        [_layer setNeedsDisplayInRect: [self convertRectToLayer: rect]];
}

- (NSRect) _textOverhangRect {
    return NSZeroRect;
}

// Where text reached past the bounds and where it does now is drawn again by the superview.
- (void) _invalidateTextOverhang {
    NSRect old = NS_EXTRA(NSView, self)->_textOverhang;
    NS_EXTRA(NSView, self)->_textOverhang = NSZeroRect;
    NS_EXTRA(NSView, self)->_textOverhangKnown = NO;
    if (_superview == nil)
        return;
    NSRect now = cachedTextOverhang(self);
    if (!NSIsEmptyRect(old))
        [_superview setNeedsDisplayInRect: old];
    if (!NSIsEmptyRect(now) && !NSEqualRects(now, old))
        [_superview setNeedsDisplayInRect: now];
}

- (void) setNeedsDisplay: (BOOL) flag {
    NS_EXTRA(NSView, self)->_needsDisplay = flag;

    // We removed them for YES to indicate entire view, and NO for obvious
    // reasons
    clearInvalidRects(self);

    if (NS_EXTRA(NSView, self)->_needsDisplay) {
        markAncestorsHaveDirtyDescendant(self);
        // What is behind a view that does not fill its bounds is part of what has to be redrawn, as for
        // -setNeedsDisplayInRect:. Without it an opaque ancestor that already has a smaller area
        // invalid clips the redraw to that area, and the new content is drawn over the old.
        NSView *target = displayRootView(self);
        if (target != self)
            [target setNeedsDisplayInRect: [self convertRect: [self visibleRect] toView: target]];
        [[self window] setViewsNeedDisplay: YES];
        [self _setCustomLayerNeedsDisplayInRect: NSZeroRect whole: YES];
        [self _invalidateTextOverhang];
    }
}

- (void) setNeedsDisplayInRect: (NSRect) rect {
    NSRect layerRect = rect;

    // We only add rects if its not the entire view
    if (!NS_EXTRA(NSView, self)->_needsDisplay || NS_EXTRA(NSView, self)->_invalidRects != NULL) {
        NSRect visibleRect = [self visibleRect];
        rect = NSIntersectionRect(visibleRect, rect);
        if (NSContainsRect(rect, visibleRect)) {
            clearInvalidRects(self); // Everything is dirty
        } else {
            // All of our clipping done by the context is rounded - so we need
            // to do the same here else we might get some artifact on clipping
            // borders
            rect = [self convertRect: rect toView: nil];
            rect = NSIntegralRect(rect);
            rect = [self convertRect: rect fromView: nil];
            NS_EXTRA(NSView, self)->_invalidRectCount++;
            NS_EXTRA(NSView, self)->_invalidRects = NSZoneRealloc(NULL, NS_EXTRA(NSView, self)->_invalidRects,
                                          sizeof(NSRect) * NS_EXTRA(NSView, self)->_invalidRectCount);
            NS_EXTRA(NSView, self)->_invalidRects[NS_EXTRA(NSView, self)->_invalidRectCount - 1] = rect;
        }
        clearRectsBeingRedrawn(self);
        [self _invalidateTextOverhang];

        // We also needs to be sure all of our superviews will properly redraw
        // this area, even if they are smart about what to redraw (using
        // needsDisplayInRect:)
        NSView *target = displayRootView(self);
        if (target != self) {
            NSRect dirtyRect = [self convertRect: rect toView: target];
            [target setNeedsDisplayInRect: dirtyRect];
        }
    }

    NS_EXTRA(NSView, self)->_needsDisplay = YES;
    markAncestorsHaveDirtyDescendant(self);
    [[self window] setViewsNeedDisplay: YES];
    [self _setCustomLayerNeedsDisplayInRect: layerRect whole: NO];
}

// The ring is drawn by the superview, around the mask, so the area to redraw is the rectangle in the superview
// widened by the reach of the ring. The ring of bounds scaled up reaches as much farther.
- (void) setKeyboardFocusRingNeedsDisplayInRect: (NSRect) rect {
    NSView *superview = [self superview];

    if (superview == nil)
        return;
    [superview setNeedsDisplayInRect: NSUnionRect(NSInsetRect([self convertRect: rect toView: superview], -4, -4),
                                                 [self convertRect: NSInsetRect(rect, -4, -4) toView: superview])];
}

- (NSBezierPath *) _focusRingShape {
    return nil;
}

// A change of the keyboard focus to or from this view (or its field editor): redraw its ring, which is gone from
// the mask bounds once the view has lost the focus.
- (void) _focusRingStateChanged {
    NSRect mask = [self focusRingMaskBounds];

    [self setKeyboardFocusRingNeedsDisplayInRect: NSIsEmptyRect(mask) ? [self bounds] : mask];
}

+ (NSView *) _focusRingViewForResponder: (NSResponder *) responder {
    return focusRingViewForResponder(responder);
}

// No mask by default; subclasses that draw one also report its bounds.
- (NSRect) focusRingMaskBounds {
    return NSZeroRect;
}

- (void) drawFocusRingMask {
}

- (void) translateRectsNeedingDisplayInRect: (NSRect) rect by: (NSSize) delta {
    NSUnimplementedMethod();
}


// The view a printing operation prints, and what is drawn of the view being drawn for it (in its own coordinates).
static NSView *viewBeingPrinted = nil;
static NSRect printedRect;

static BOOL isBeingPrinted(NSView *view) {
    return viewBeingPrinted != nil && [view isDescendantOf: viewBeingPrinted];
}

- (BOOL) canDraw {
    return (viewBeingPrinted != nil &&
            [self isDescendantOf: viewBeingPrinted]) ||
           (_window != nil && ![self isHiddenOrHasHiddenAncestor]);
}

// Cocotron always draws views serially on the main thread, so this is only a
// hint that is stored (and archived) for callers that read it back.
- (BOOL) canDrawConcurrently {
    return NS_EXTRA(NSView, self)->_canDrawConcurrently;
}

// Sends -viewWillDraw to the views of the subtree that need display themselves, and passes through the ones that
// do not on the way to a descendant that does.
// QUIRK: a view that needs no display is not sent -viewWillDraw because a descendant does. Not documented.
// Evidence: black-box observation on macOS 26.1 (tier 2): a top view whose -viewWillDraw changes the frame of its
// subview is sent it once at the first display and the call counts stop growing, while the subview is laid out
// and drawn once more. The same program shows the top view sent it once also when the window grows, which this
// does not reproduce (the grown view needs display here, whatever macOS keys that on is not known).
// Test: tests/appkit-display-cycle-settles.m
- (void) _viewWillDrawDirty {
    if ([self needsDisplay]) {
        [self viewWillDraw];
        return;
    }
    if (!NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
        return;
    NSArray *children = [[_subviews copy] autorelease];
    for (NSView *child in children)
        if ([child superview] == self)
            [child _viewWillDrawDirty];
}

- (void) viewWillDraw {
    if (!NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
        return;
    NSArray *children = [[_subviews copy] autorelease];
    for (NSView *child in children)
        if ([child superview] == self)
            [child _viewWillDrawDirty];
}

- (void) setCanDrawConcurrently: (BOOL) canDraw {
    NS_EXTRA(NSView, self)->_canDrawConcurrently = canDraw;
}

static void clipWindowContextForRotatedView(NSView *self, CGContextRef port) {
    for (NSView *anc = self->_superview; anc != nil; anc = anc->_superview) {
        CGContextSetCTM(port, [anc transformToWindow]);
        CGContextClipToRect(port, [anc visibleRect]);
        if (!rotatedInChain(anc))
            break;
    }
    if (displayPass.root != nil && displayPass.count > 0) {
        CGContextSetCTM(port, [displayPass.root transformToWindow]);
        CGContextClipToRects(port, displayPass.rects, displayPass.count);
    }
}

- (void) _lockFocusInContext: (NSGraphicsContext *) context {
    NSGraphicsContext *windowContext = [_window graphicsContext];
    BOOL ownsLayerBitmap = NO;

    if (context == nil) {
        if (viewBeingPrinted != nil) {
            context = [[NSPrintOperation currentOperation] context];
        } else if (_layer != nil) {
            CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
            // The bitmap has the window's pixel density, so that text drawn into a layer is
            // rasterized at the output's resolution instead of being scaled up afterwards.
            CGFloat scale = backingScaleFactor(self);
            CGFloat width = ceil(_frame.size.width * scale);
            CGFloat height = ceil(_frame.size.height * scale);
            ownsLayerBitmap = YES;
            // There may be no bitmap: the view is empty, or too large for one, or its size is no number. The focus is
            // locked all the same, on a context without a port, so that -unlockFocus has its counterpart; what is drawn
            // there goes nowhere. A length above INT_MAX, which no bitmap has, is not converted to an integer.
            // Test: tests/appkit-layer-view-without-bitmap.m
            CGContextRef graphicsPort = NULL;
            if (width >= 1 && height >= 1 && width < INT_MAX && height < INT_MAX)
                graphicsPort = CGBitmapContextCreate(
                        NULL, (size_t) width, (size_t) height, 8, 0, colorSpace,
                        kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
            // The layer keeps what the view drew before: drawing (a redisplay
            // of a dirty rect, or a lockFocus of the view) only changes the
            // part it draws, as in a window's backing store. Skip the copy when
            // displayRectIgnoringOpacity: is about to clear the whole bitmap.
            if (graphicsPort != NULL && currentLayerFullRedraw.view == self) {
                currentLayerFullRedraw.skippedCopy = YES;
            } else {
                CGImageRef image = graphicsPort != NULL ? copyLayerImage(_layer) : NULL;
                if (image != NULL) {
                    size_t pixelsWide = CGBitmapContextGetWidth(graphicsPort);
                    size_t pixelsHigh = CGBitmapContextGetHeight(graphicsPort);
                    if (CGImageGetWidth(image) == pixelsWide &&
                        CGImageGetHeight(image) == pixelsHigh) {
                        // Destination is freshly zeroed, so Copy uses row memcpy instead of alpha blending.
                        CGContextSaveGState(graphicsPort);
                        CGContextSetBlendMode(graphicsPort, kCGBlendModeCopy);
                        CGContextDrawImage(graphicsPort,
                                           CGRectMake(0, 0, pixelsWide, pixelsHigh),
                                           image);
                        CGContextRestoreGState(graphicsPort);
                    }
                    CGImageRelease(image);
                }
            }
            context = [NSGraphicsContext
                    graphicsContextWithGraphicsPort: graphicsPort
                                            flipped: NO];
            CGColorSpaceRelease(colorSpace);
            CGContextRelease(graphicsPort); // we'll re-fetch it below
        } else {
            context = windowContext;
        }
    }
    CGContextRef graphicsPort = [context graphicsPort];

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: context];

    [[context focusStack] addObject: self];

    CGContextSaveGState(graphicsPort);
    CGContextResetClip(graphicsPort);

    if (context == windowContext) {
        if (rotatedInChain(self))
            clipWindowContextForRotatedView(self, graphicsPort);
        CGContextSetCTM(graphicsPort, [self transformToWindow]);
        CGContextClipToRect(graphicsPort, [self visibleRect]);
        if (!lockFocusDamageTracked) {
            NSRect windowDirty = [self convertRect: [self visibleRect] toView: nil];
            if (!NSIsEmptyRect(windowDirty))
                [_window dirtyRect: windowDirty];
        }
    } else {
        CGAffineTransform transform;
        if (viewBeingPrinted != nil) {
            transform = self == viewBeingPrinted
                    ? CGAffineTransformIdentity
                    : CGAffineTransformConcat([self transformToWindow], [viewBeingPrinted transformFromWindow]);
            transform = CGAffineTransformConcat(transform, [[NSPrintOperation currentOperation] _pageTransform]);
        } else {
            transform = [self transformToLayer];
        }
        if (ownsLayerBitmap) {
            CGFloat scale = backingScaleFactor(self);
            transform = CGAffineTransformConcat(transform, CGAffineTransformMakeScale(scale, scale));
        }
        CGContextSetCTM(graphicsPort, transform);
    }

    [self setUpGState];
}

- (void) lockFocus {
    [self _lockFocusInContext: nil];
}

- (BOOL) lockFocusIfCanDraw {
    if ([self canDraw]) {
        [self lockFocus];
        return YES;
    }
    return NO;
}

- (BOOL) lockFocusIfCanDrawInContext: (NSGraphicsContext *) context {
    if (context != nil) {
        [self _lockFocusInContext: context];
        return YES;
    }
    return NO;
}

// Whether the bitmap the view drew becomes the contents of its layer. It does for the backing layer AppKit made itself
// (the layer-backed view of the documentation). The contents of any other layer are the client's: the layer of a
// layer-hosting view (-setLayer:), a layer made by an overridden -makeBackingLayer, and the layer of a view whose
// -wantsUpdateLayer is YES, which sets them in -updateLayer. A view displayed again leaves them as they are, so a layer
// that draws itself (-drawInContext:, -display) or that the client filled keeps what it has.
// QUIRK: AppKit does not make the bitmap the contents of a layer from an overridden -makeBackingLayer either, which is
// not documented. Evidence: black-box probe on macOS 10.14.4 and 26.7.3 (tier 2), the same on both.
// Test: tests/appkit-layer-contents-ownership.m (the custom backing layer case)
// Whether the view is displayed by its -displayLayer:. A layer-backed view is its layer's delegate, and a view class
// that implements the CALayerDelegate method -displayLayer: (NSView itself does not) displays its layer there instead
// of in -drawRect:. For the backing layer AppKit made, -updateLayer still comes first when -wantsUpdateLayer is YES;
// a layer from an overridden -makeBackingLayer goes to -displayLayer: either way.
// Test: tests/appkit-view-display-layer.m (macOS 27.3 arm64 shows the same calls)
- (BOOL) _displaysThroughDisplayLayer {
    if (_layer == nil || ![self respondsToSelector: @selector(displayLayer:)])
        return NO;
    if ([_layer isKindOfClass: [NSViewBackingLayer class]])
        return ![self wantsUpdateLayer];
    return YES;
}

- (BOOL) _viewDrawingBecomesLayerContents {
    return _layer != nil && [_layer isKindOfClass: [NSViewBackingLayer class]] && ![self wantsUpdateLayer];
}

// QUIRK: a view without a -drawRect: of its own leaves contents on its default backing layer that someone else set:
// they survive its redisplay, a resize and -lockFocus drawing. Not documented. Evidence: black-box probe on macOS
// 15.8.3 (tier 2). Test: tests/appkit-layer-contents-ownership.m (the plain view cases)
- (BOOL) _keepsClientLayerContents {
    return [self _viewDrawingBecomesLayerContents] && viewUsesDefaultNoOpDrawRect(self) && [_layer contents] != nil &&
           ![(NSViewBackingLayer *) _layer _showsViewDrawing];
}

- (void) unlockFocus {
    NSGraphicsContext *graphicsContext = [NSGraphicsContext currentContext];
    CGContextRef context = [graphicsContext graphicsPort];

    if (viewBeingPrinted == nil && [self _viewDrawingBecomesLayerContents] && ![self _keepsClientLayerContents]) {
        CGImageRef image = CGBitmapContextCreateImage(context);
        [_layer setContentsScale: backingScaleFactor(self)];
        [(NSViewBackingLayer *) _layer _setViewDrawing: (id) image];
        CGImageRelease(image);
    }

    CGContextRestoreGState(context);

    [[graphicsContext focusStack] removeLastObject];
    [NSGraphicsContext restoreGraphicsState];
}

- (BOOL) needsToDrawRect: (NSRect) rect {
    BOOL needsToDrawRect = NO;

    if (isBeingPrinted(self) || self == viewDrawnIntoContext ||
        NSIntersectsRect(rect, NS_EXTRA(NSView, self)->_visibleRect)) {
        const NSRect *rects;
        NSInteger count;
        [self getRectsBeingDrawn: &rects count: &count];
        if (count) {
            for (int i = 0; i < count && needsToDrawRect == NO; i++) {
                needsToDrawRect = NSIntersectsRect(rect, rects[i]);
            }
        }
    }
    return needsToDrawRect;
}

// The view whose rectangles being drawn are also those of `view`, as displayRootView(), but no higher than where the
// running pass started.
static NSView *drawnRectsRoot(NSView *view) {
    for (NSView *v = view; v != nil && displayPass.root != nil; v = v->_superview)
        if (v == displayPass.root)
            return v;
        else if (v->_layer != nil || canBeOpaqueDisplayRoot(v))
            break;
    return displayRootView(view);
}

- (void) getRectsBeingDrawn: (const NSRect **) rects
                      count: (NSInteger *) count
{
    if (isBeingPrinted(self)) {
        *rects = &printedRect;
        *count = 1;
        return;
    }
    if (self == viewDrawnIntoContext) {
        *rects = &rectDrawnIntoContext;
        *count = 1;
        return;
    }
    if (self == displayPass.root) {
        *rects = displayPass.rects;
        *count = displayPass.count;
        return;
    }

    // This method returns all the rects being drawn concerning the view
    // That's all of the dirty rects from the view, but also all the ones
    // from the superview that might have caused the redraw.
    // Since invalidating a rect also invalidates the display root view,
    // check it rather than only opaque ancestors.
    *rects = NS_EXTRA(NSView, self)->_rectsBeingRedrawn;
    *count = NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount;

    if (NS_EXTRA(NSView, self)->_rectsBeingRedrawn == NULL) {
        NSView *opaqueAncestor = drawnRectsRoot(self);
        if (opaqueAncestor != self) {
            // Ask our display root what to draw.
            const NSRect *ancestorRects = NULL;
            NSInteger ancestorRectsCount = 0;
            [opaqueAncestor getRectsBeingDrawn: &ancestorRects
                                         count: &ancestorRectsCount];
            NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount = ancestorRects ? ancestorRectsCount : 0;
            if (NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount) {
                NS_EXTRA(NSView, self)->_rectsBeingRedrawn = NSZoneCalloc(NULL, NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount,
                                                  sizeof(NSRect));
                int rectsCount = 0;
                for (int i = 0; i < NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount; ++i) {
                    NSRect r = [opaqueAncestor convertRect: ancestorRects[i]
                                                    toView: self];
                    // No need for the rects that are outside of the visibleRect
                    if (NSIntersectsRect(r, NS_EXTRA(NSView, self)->_visibleRect)) {
                        NS_EXTRA(NSView, self)->_rectsBeingRedrawn[rectsCount++] = r;
                    }
                }
                NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount = rectsCount;
                *rects = NS_EXTRA(NSView, self)->_rectsBeingRedrawn;
                *count = rectsCount;
            }
        } else {
            // We're opaque or the root - concatenate our invalid rect with the one from the
            // ancestor display root view.
            NSView *view = [self superview];
            if (view) {
                NSView *opaqueAncestor = drawnRectsRoot(view);
                const NSRect *ancestorRects = NULL;
                NSInteger ancestorRectsCount = 0;
                [opaqueAncestor getRectsBeingDrawn: &ancestorRects
                                             count: &ancestorRectsCount];
                if (ancestorRects == NULL)
                    ancestorRectsCount = 0;
                // No invalid rectangle, but in need of display: all of it is drawn.
                BOOL whole = NS_EXTRA(NSView, self)->_needsDisplay && NS_EXTRA(NSView, self)->_invalidRectCount == 0;
                if (ancestorRectsCount || NS_EXTRA(NSView, self)->_invalidRectCount) {
                    NS_EXTRA(NSView, self)->_rectsBeingRedrawn = NSZoneCalloc(
                            NULL, NS_EXTRA(NSView, self)->_invalidRectCount + ancestorRectsCount + whole,
                            sizeof(NSRect));
                    NSInteger rectsCount = 0;
                    for (int i = 0; i < ancestorRectsCount; ++i) {
                        NSRect r = [opaqueAncestor convertRect: ancestorRects[i]
                                                        toView: self];
                        // No need for the rects that are outside of the
                        // visibleRect
                        if (NSIntersectsRect(r, NS_EXTRA(NSView, self)->_visibleRect)) {
                            NS_EXTRA(NSView, self)->_rectsBeingRedrawn[rectsCount++] = r;
                        }
                    }
                    if (whole)
                        NS_EXTRA(NSView, self)->_rectsBeingRedrawn[rectsCount++] = NS_EXTRA(NSView, self)->_visibleRect;
                    for (int i = 0; i < NS_EXTRA(NSView, self)->_invalidRectCount; ++i) {
                        NS_EXTRA(NSView, self)->_rectsBeingRedrawn[rectsCount++] = NS_EXTRA(NSView, self)->_invalidRects[i];
                    }
                    NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount = rectsCount;
                    *rects = NS_EXTRA(NSView, self)->_rectsBeingRedrawn;
                    *count = NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount;
                }
            }
        }
    }
    // We had no info and no opaque ancestor gave us any useful rect - just use
    // our invalid rects
    if (*rects == NULL) {
        if (NS_EXTRA(NSView, self)->_invalidRects == NULL) {
            if (NS_EXTRA(NSView, self)->_needsDisplay) {
                *rects = &NS_EXTRA(NSView, self)->_visibleRect;
                *count = 1;
            }
        } else {
            *rects = NS_EXTRA(NSView, self)->_invalidRects;
            *count = NS_EXTRA(NSView, self)->_invalidRectCount;
        }
    }
}

- (void) getRectsExposedDuringLiveResize: (NSRect) rects
                                   count: (NSInteger *) count
{
    NSUnimplementedMethod();
}

- (BOOL) shouldDrawColor {
    // Documented default: views draw in colour, printing to a black and white
    // device is the only case that turns it off.
    return YES;
}

- (NSView *) opaqueAncestor {
    if ([self isOpaque])
        return self;

    return [[self superview] opaqueAncestor];
}

- (void) display {
    [self displayRect: [self visibleRect]];
}

// The display methods walk a snapshot of the subviews, since drawing may add or remove views. The
// snapshot is kept on the stack for the usual small counts instead of copying the array for every
// view displayed; the views in it are retained until the walk ends.
enum { kSubviewSnapshotInline = 16 };
typedef struct {
    NSView **views;
    NSUInteger count;
    NSView *inlineViews[kSubviewSnapshotInline];
} SubviewSnapshot;

static void takeSubviewSnapshot(NSView *self, SubviewSnapshot *snapshot) {
    NSUInteger count = [self->_subviews count];
    snapshot->count = count;
    snapshot->views = count <= kSubviewSnapshotInline ? snapshot->inlineViews : malloc(count * sizeof(NSView *));
    if (count != 0)
        [self->_subviews getObjects: snapshot->views range: NSMakeRange(0, count)];
    for (NSUInteger i = 0; i < count; ++i)
        [snapshot->views[i] retain];
}

static void releaseSubviewSnapshot(SubviewSnapshot *snapshot) {
    for (NSUInteger i = 0; i < snapshot->count; ++i)
        [snapshot->views[i] release];
    if (snapshot->views != snapshot->inlineViews)
        free(snapshot->views);
}

- (void) _displayInvalidRect: (NSRect) rect {
    displaysInvalidRectsOf = self;
    @try {
        [self displayRect: rect];
    } @finally {
        displaysInvalidRectsOf = nil;
    }
}

- (void) _displayIfNeededWithoutViewWillDraw {
    BOOL selfNeedsDisplay = [self needsDisplay];
    if (!selfNeedsDisplay && !NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
        return;

    if (selfNeedsDisplay) {
        int count = NS_EXTRA(NSView, self)->_invalidRectCount;
        if (count > 1 && count <= 16) {
            NSRect rects[16];
            memcpy(rects, NS_EXTRA(NSView, self)->_invalidRects, sizeof(NSRect) * count);
            BOOL merged;
            do {
                merged = NO;
                for (int i = 0; i < count; i++) {
                    for (int j = i + 1; j < count; j++) {
                        if (NSIntersectsRect(rects[i], rects[j])) {
                            rects[i] = NSUnionRect(rects[i], rects[j]);
                            rects[j] = rects[--count];
                            j = i;
                            merged = YES;
                        }
                    }
                }
            } while (merged);
            if (count > 1) {
                NSRect uni = rects[0];
                CGFloat sumArea = rects[0].size.width * rects[0].size.height;
                for (int i = 1; i < count; i++) {
                    uni = NSUnionRect(uni, rects[i]);
                    sumArea += rects[i].size.width * rects[i].size.height;
                }
                CGFloat uniArea = uni.size.width * uni.size.height;
                if (uniArea > sumArea * 1.5) {
                    for (int i = 0; i < count; i++)
                        [self _displayInvalidRect: rects[i]];
                    clearNeedsDisplay(self);
                    goto display_subviews;
                }
            }
        }
        [self _displayInvalidRect: unionOfInvalidRects(self)];
        clearNeedsDisplay(self);
    }

display_subviews:
    if (!NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
        return;

    if (![NSGraphicsContext inQuartzDebugMode])
        NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay = NO;

    BOOL stillDirty = NO;
    BOOL completed = NO;
    SubviewSnapshot snapshot;
    takeSubviewSnapshot(self, &snapshot);
    @try {
        for (NSUInteger index = 0; index < snapshot.count; ++index) {
            NSView *subView = snapshot.views[index];
            [subView _displayIfNeededWithoutViewWillDraw];
            if (!stillDirty && subView->_superview == self &&
                (NS_EXTRA(NSView, subView)->_needsDisplay ||
                 NS_EXTRA(NSView, subView)->_hasDescendantNeedsDisplay))
                stillDirty = YES;
        }
        completed = YES;
    } @finally {
        releaseSubviewSnapshot(&snapshot);
        if (!completed || stillDirty) {
            NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay = YES;
            markAncestorsHaveDirtyDescendant(self);
        }
    }
}

- (void) displayIfNeeded {
    [self _viewWillDrawDirty];
    [self _displayIfNeededWithoutViewWillDraw];
}

// A pass that draws a view can dirty another one already passed over in the walk (and marks the ancestors again), and the
// window's display must serve it in the same pass (macOS observation P58). A view's own request ends the loop because it
// is erased twice: its invalid rects are removed after the recursion (removeRectFromInvalidInVisibleRect) and
// clearNeedsDisplay runs after its display. Two views that dirty each other would keep the loop running, as P58 saw for
// unshown and alpha-0 windows; visible windows are unobserved (P59). The bound exists so that a visible window never freezes
// the main thread inside the pass (flush disabled, no events); 64 is far above what a backward chain needs (a 12-view one
// takes about 6). What is still dirty after the bound stays marked: the one chained cycle after an outside request draws it, and after that it waits for the next outside request (an event), a bounded cost of about 2x64 walks per event.
// Test: tests/appkit-window-display-request-in-pass.m
- (void) _displayIfNeededUntilSettled {
    static const int kMaxSettlingPasses = 64;
    for (int pass = 0; pass < kMaxSettlingPasses; ++pass) {
        [self displayIfNeeded];
        if (![self needsDisplay] && !NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
            break;
    }
}

- (void) displayIfNeededInRect: (NSRect) rect {
    BOOL selfNeedsDisplay = [self needsDisplay];
    if (!selfNeedsDisplay && !NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
        return;

    rect = NSIntersectionRect(unionOfInvalidRects(self), rect);

    if (selfNeedsDisplay)
        [self displayRect: rect];

    if (!NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
        return;

    SubviewSnapshot snapshot;
    takeSubviewSnapshot(self, &snapshot);
    for (NSUInteger index = 0; index < snapshot.count; ++index) {
        NSView *child = snapshot.views[index];
        NSRect converted = NSIntersectionRect(
                [self convertRect: rect toView: child], [child bounds]);
        if (!NSIsEmptyRect(converted)) {
            [child displayIfNeededInRect: converted];
        }
    }
    releaseSubviewSnapshot(&snapshot);
}

- (void) displayIfNeededInRectIgnoringOpacity: (NSRect) rect {
    BOOL selfNeedsDisplay = [self needsDisplay];
    if (!selfNeedsDisplay && !NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
        return;

    rect = NSIntersectionRect(unionOfInvalidRects(self), rect);

    if (selfNeedsDisplay)
        [self displayRectIgnoringOpacity: rect];

    if (!NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
        return;

    SubviewSnapshot snapshot;
    takeSubviewSnapshot(self, &snapshot);
    for (NSUInteger index = 0; index < snapshot.count; ++index) {
        NSView *child = snapshot.views[index];
        NSRect converted = NSIntersectionRect(
                [self convertRect: rect toView: child], [child bounds]);

        if (!NSIsEmptyRect(converted)) {
            [child displayIfNeededInRectIgnoringOpacity: converted];
        }
    }
    releaseSubviewSnapshot(&snapshot);
}

- (void) displayIfNeededIgnoringOpacity {
    BOOL selfNeedsDisplay = [self needsDisplay];
    if (!selfNeedsDisplay && !NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
        return;

    if (selfNeedsDisplay)
        [self displayRectIgnoringOpacity: unionOfInvalidRects(self)];

    if (!NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay)
        return;

    if (![NSGraphicsContext inQuartzDebugMode])
        NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay = NO;

    BOOL stillDirty = NO;
    BOOL completed = NO;
    SubviewSnapshot snapshot;
    takeSubviewSnapshot(self, &snapshot);
    @try {
        for (NSUInteger index = 0; index < snapshot.count; ++index) {
            NSView *child = snapshot.views[index];
            [child displayIfNeededIgnoringOpacity];
            if (!stillDirty && child->_superview == self &&
                (NS_EXTRA(NSView, child)->_needsDisplay ||
                 NS_EXTRA(NSView, child)->_hasDescendantNeedsDisplay))
                stillDirty = YES;
        }
        completed = YES;
    } @finally {
        releaseSubviewSnapshot(&snapshot);
        if (!completed || stillDirty) {
            NS_EXTRA(NSView, self)->_hasDescendantNeedsDisplay = YES;
            markAncestorsHaveDirtyDescendant(self);
        }
    }
}

- (void) displayRect: (NSRect) rect {
    NSView *target = displayRootView(self);

    if (target != self)
        rect = [self convertRect: rect toView: target];
    [target displayRectIgnoringOpacity: rect];
}

static BOOL rectsCover(const NSRect *rects, NSInteger count, NSRect rect) {
    if (rects == NULL)
        return YES;
    for (NSInteger i = 0; i < count; i++)
        if (NSContainsRect(rects[i], rect))
            return YES;
    return NO;
}

// Clips to the part of `rect` that the pass draws. NO if there is none.
static BOOL clipToRectsBeingDrawn(NSView *view, CGContextRef port, NSRect rect) {
    const NSRect *rects = NULL;
    NSInteger count = 0;

    CGContextClipToRect(port, rect);
    [view getRectsBeingDrawn: &rects count: &count];
    if (rectsCover(rects, count, rect))
        return YES;
    if (count > 0)
        CGContextClipToRects(port, rects, count);
    return count > 0;
}

static void beginDisplayPass(NSView *self, NSRect rect) {
    NSView *dirty = displaysInvalidRectsOf;
    NSInteger count = dirty != nil ? NS_EXTRA(NSView, dirty)->_invalidRectCount : 0;

    displaysInvalidRectsOf = nil;
    displayPass.root = self;
    displayPass.count = count > 0 ? count : 1;
    displayPass.rects = NSZoneMalloc(NULL, displayPass.count * sizeof(NSRect));
    displayPass.rects[0] = rect;
    for (NSInteger i = 0; i < count; i++) {
        NSRect invalid = NS_EXTRA(NSView, dirty)->_invalidRects[i];
        displayPass.rects[i] = dirty == self ? invalid : [dirty convertRect: invalid toView: self];
    }
}

- (void) displayRectIgnoringOpacity: (NSRect) rect {
    if (displayPassContinuesIn == self) {
        displayPassContinuesIn = nil;
        [self _drawRectAndSubviews: rect];
        return;
    }

    DisplayPass outer = displayPass;
    NSView *outerContinuesIn = displayPassContinuesIn;

    displayPassContinuesIn = nil;
    beginDisplayPass(self, rect);
    @try {
        [self _drawRectAndSubviews: rect];
    } @finally {
        NSZoneFree(NULL, displayPass.rects);
        displayPass = outer;
        displayPassContinuesIn = outerContinuesIn;
    }
    if (outer.root == nil)
        performRepaintRequests();
}

- (void) _drawRectAndSubviews: (NSRect) rect {
    NSRect visibleRect = [self visibleRect];
    // What a view shows on the screen does not matter when it is printed, nor what of it needs display there. The
    // printed view itself draws all of the page, also what is outside its bounds.
    BOOL printing = isBeingPrinted(self);

    if (!printing)
        rect = NSIntersectionRect(rect, visibleRect);
    else if (self != viewBeingPrinted)
        rect = NSIntersectionRect(rect, [self bounds]);

    if (NSIsEmptyRect(rect) || (printing && [self isHidden]))
        return;

    // They may be from a question asked outside of a pass.
    if (!printing)
        clearRectsBeingRedrawn(self);

    [self _layerBackSubviewsOverLayerBackedSiblings];

    BOOL shouldFlush = NO;

    if ([self canDraw]) {
        BOOL canSkipBitmapContext =
                viewBeingPrinted == nil && _layer != nil &&
                ![NSGraphicsContext inQuartzDebugMode] && !NSShowAllViews;

        BOOL hasNativeSubwindow = NO;
        if (_layer != nil) {
            for (NSView *anc = self; anc != nil; anc = anc->_superview) {
                if ([NS_EXTRA(NSView, anc)->_layerContext subwindow] != nil) {
                    hasNativeSubwindow = YES;
                    break;
                }
            }
        }
        CGImageRef directLayerContents = (canSkipBitmapContext && !hasNativeSubwindow && ![_layer isHidden] &&
                                          viewUsesDefaultNoOpDrawRect(self))
                ? copyLayerImage(_layer) : NULL;
        if (directLayerContents != NULL) {
            NSGraphicsContext *winCtx = [_window graphicsContext];
            CGContextRef winPort = [winCtx graphicsPort];
            if (winPort != NULL) {
                CGContextSaveGState(winPort);
                if (rotatedInChain(self))
                    clipWindowContextForRotatedView(self, winPort);
                CGContextSetCTM(winPort, [self transformToWindow]);
                CGContextClipToRect(winPort, rect);
                CGContextDrawImage(winPort, [self bounds], directLayerContents);
                CGContextRestoreGState(winPort);
                NSRect windowDirty = [self convertRect: rect toView: nil];
                if (!NSIsEmptyRect(windowDirty))
                    [_window dirtyRect: windowDirty];
                shouldFlush = YES;
            }
            CGImageRelease(directLayerContents);
        } else if (canSkipBitmapContext && [self _displaysThroughDisplayLayer]) {
            // The view sets its layer's contents itself. A layer of its own with the Never redraw policy (the default
            // for one) is not redisplayed when the view is.
            shouldFlush = YES;
            if ([_layer isKindOfClass: [NSViewBackingLayer class]] ||
                [self layerContentsRedrawPolicy] != NSViewLayerContentsRedrawNever) {
                NSAppearance *previousAppearance =
                        NSAppearanceBeginCurrentDrawing([self effectiveAppearance]);
                @try {
                    [(id) self displayLayer: _layer];
                } @finally {
                    NSAppearanceEndCurrentDrawing(previousAppearance);
                }
            }
        } else if (canSkipBitmapContext && [self wantsUpdateLayer]) {
            // Layer-updating views populate their layer in -updateLayer and
            // never draw into a backing bitmap context.
            shouldFlush = YES;
            NSAppearance *previousAppearance =
                    NSAppearanceBeginCurrentDrawing([self effectiveAppearance]);
            @try {
                [self updateLayer];
            } @finally {
                NSAppearanceEndCurrentDrawing(previousAppearance);
            }
        } else if (canSkipBitmapContext &&
                   [self _viewDrawingBecomesLayerContents] &&
                   ([_layer contents] == nil || [self _keepsClientLayerContents]) &&
                   viewUsesDefaultNoOpDrawRect(self)) {
            // A layer-backed container inheriting NSView's empty -drawRect:
            // draws nothing: without contents there is no full-frame clear bitmap
            // to allocate and snapshot, and a client's contents stay. What the
            // view itself put there (-lockFocus, a subview's overhanging text or
            // focus ring) is cleared below.
            shouldFlush = YES;
        } else {
            const NSRect *rects;
            NSInteger rectsCount;
            if (printing)
                printedRect = rect;
            [self getRectsBeingDrawn: &rects count: &rectsCount];

            // When redrawing the entire layer backing with no multi-rect clip or
            // custom lockFocus/gstate hook, the fresh bitmap is already cleared, so
            // skip copying the previous contents and clearing them right back out.
            NSRect bounds = [self bounds];
            Class viewClass = object_getClass(self);
            BOOL canSkipPreviousCopy = (_layer != nil && viewBeingPrinted == nil &&
                                        rectsCover(rects, rectsCount, rect) &&
                                        NSContainsRect(rect, bounds) &&
                                        bounds.size.width >= _frame.size.width &&
                                        bounds.size.height >= _frame.size.height &&
                                        class_getMethodImplementation(viewClass, @selector(lockFocus)) == defaultNSViewLockFocusIMP &&
                                        class_getMethodImplementation(viewClass, @selector(_lockFocusInContext:)) == defaultNSViewLockFocusInContextIMP &&
                                        class_getMethodImplementation(viewClass, @selector(setUpGState)) == defaultNSViewSetUpGStateIMP);

            // This view must be locked/unlocked prior to drawing subviews otherwise
            // gState changes may affect subviews.
            BOOL previousDamageTracked = lockFocusDamageTracked;
            lockFocusDamageTracked = YES;
            BOOL skippedPreviousCopy = NO;
            @try {
                if (canSkipPreviousCopy) {
                    LayerFullRedrawState saved = currentLayerFullRedraw;
                    currentLayerFullRedraw.view = self;
                    currentLayerFullRedraw.skippedCopy = NO;
                    @try {
                        [self lockFocus];
                        skippedPreviousCopy = currentLayerFullRedraw.skippedCopy;
                    } @finally {
                        currentLayerFullRedraw = saved;
                    }
                } else {
                    [self lockFocus];
                }
            } @finally {
                lockFocusDamageTracked = previousDamageTracked;
            }

            NSGraphicsContext *context = [NSGraphicsContext currentContext];
            CGContextRef graphicsPort = [context graphicsPort];

            shouldFlush = [context isDrawingToScreen];
            if (shouldFlush && context == [_window graphicsContext]) {
                NSRect windowDirty = [self convertRect: rect toView: nil];
                if (!NSIsEmptyRect(windowDirty))
                    [_window dirtyRect: windowDirty];
            }

            BOOL drawsAnything = clipToRectsBeingDrawn(self, graphicsPort, rect);

            // Round the corners of what this view draws (-_setCornerRadius:).
            CGFloat radius = [objc_getAssociatedObject(self, &cornerRadiusKey) doubleValue];
            if (radius > 0)
                [[NSBezierPath bezierPathWithRoundedRect: [self bounds] xRadius: radius yRadius: radius] addClip];

            // A layer keeps its earlier contents (see -_lockFocusInContext:), so
            // the part being redrawn starts out clear, as a new layer does.
            if (drawsAnything && _layer != nil && viewBeingPrinted == nil && !skippedPreviousCopy)
                CGContextClearRect(graphicsPort, rect);

            // [_window dirtyRect:[self convertRect:rect toView:nil]];
            if (!drawsAnything) {
                // The pass draws other parts only.
            } else if (graphicsPort == NULL) {
                // No bitmap for the layer (see -_lockFocusInContext:), so nothing is drawn, as in a layer of that size.
            } else if ([NSGraphicsContext inQuartzDebugMode]) {
                [[NSColor yellowColor] set];
                NSRectFill(rect);
            } else {
                NSAppearance *previousAppearance = NSAppearanceBeginCurrentDrawing([self effectiveAppearance]);
                @try {
                    if (_layer != nil && [self wantsUpdateLayer]) {
                        [self updateLayer];
                    }
                    else
                        [self drawRect: rect];
                } @finally {
                    NSAppearanceEndCurrentDrawing(previousAppearance);
                }
                if (NSShowAllViews) {
                    [[self _borderColorForNSShowAllViews] set];
                    NSFrameRect(rect);
                }
            }

            [self unlockFocus];
        }

        SubviewSnapshot snapshot;
        takeSubviewSnapshot(self, &snapshot);
        for (NSUInteger index = 0; index < snapshot.count; ++index) {
            NSView *child = snapshot.views[index];
            NSRect check = [self convertRect: rect toView: child];

            check = NSIntersectionRect(check, [child bounds]);

            if (!NSIsEmptyRect(check)) {
                displayPassContinuesIn = child;
                [child displayRectIgnoringOpacity: check];
                displayPassContinuesIn = nil;
            }
        }
        releaseSubviewSnapshot(&snapshot);

        NS_EXTRA(NSView, self)->_layerHasSubviewTextOverhangs = _layer != nil && anySubviewHasTextOverhang(self);
        NS_EXTRA(NSView, self)->_layerHasSubviewFocusRings = _layer != nil && anySubviewShowsFocusRing(self);

        if (anySubviewHasTextOverhang(self)) {
            BOOL previousDamageTracked = lockFocusDamageTracked;
            lockFocusDamageTracked = YES;
            @try {
                [self lockFocus];
            } @finally {
                lockFocusDamageTracked = previousDamageTracked;
            }
            CGContextRef port = [[NSGraphicsContext currentContext] graphicsPort];

            if (clipToRectsBeingDrawn(self, port, rect))
                drawSubviewTextOverhangs(self, port, rect);
            [self unlockFocus];
        }

        if (anySubviewShowsFocusRing(self)) {
            BOOL previousDamageTracked = lockFocusDamageTracked;
            lockFocusDamageTracked = YES;
            @try {
                [self lockFocus];
            } @finally {
                lockFocusDamageTracked = previousDamageTracked;
            }
            CGContextRef port = [[NSGraphicsContext currentContext] graphicsPort];

            if (clipToRectsBeingDrawn(self, port, rect))
                drawSubviewFocusRings(self, port);
            [self unlockFocus];
        }
    }

    [NS_EXTRA(NSView, self)->_layerContext render];

    // Don't do anything to interfere with what will be drawn in non-debug mode
    if ([NSGraphicsContext inQuartzDebugMode] == NO && !printing) {
        removeRectFromInvalidInVisibleRect(self, rect, visibleRect);

        // Rects being drawn are only valid while we redraw
        clearRectsBeingRedrawn(self);
    }

    if (shouldFlush) {
        [NS_EXTRA(NSView, self)->_layerContext flush];

        // We do the flushWindow here. If any of the display* methods are being
        // used, you want it to update on screen immediately. If the view
        // hierarchy is being displayed as needed at the end of an event,
        // flushing will be disabled and this will just mark the window as
        // needing flushing which will happen when all the views have finished
        // being displayed
        [[self window] flushWindow];
    }
}

// The view's coordinates are the context's, mirrored within the bounds when the two differ in flippedness; the rect is
// cut to the bounds (black-box observation on macOS 10.14.4). Unlike macOS the context's transform is restored.
// Test: tests/appkit-view-display-in-context.m
- (void) displayRectIgnoringOpacity: (NSRect) rect
                          inContext: (NSGraphicsContext *) context
{
    if (context != nil && context == [_window graphicsContext]) {
        [self displayRectIgnoringOpacity: rect];
        return;
    }

    NSRect bounds = [self bounds];
    CGContextRef port = [context graphicsPort];

    rect = NSIntersectionRect(rect, bounds);
    if (port == NULL || NSIsEmptyRect(rect))
        return;

    CGContextSaveGState(port);
    if ([self isFlipped] != [context isFlipped]) {
        CGContextTranslateCTM(port, 0, NSMinY(bounds) + NSMaxY(bounds));
        CGContextScaleCTM(port, 1, -1);
    }
    drawViewTreeInContext(self, port, rect);
    CGContextRestoreGState(port);
}

- (void) drawRect: (NSRect) rect {
    // do nothing
}

- (BOOL) autoscroll: (NSEvent *) event {
    return [[self superview] autoscroll: event];
}

- (void) scrollRect: (NSRect) rect by: (NSSize) delta {
    if (rotatedInChain(self)) {
        [self setNeedsDisplay: YES];
        return;
    }

    NSPoint point = rect.origin;

    point.x += delta.width;
    point.y += delta.height;

    if ([self lockFocusIfCanDraw]) {
        NSCopyBits([self gState], rect, point);
        [self unlockFocus];
    }
}

// A view that draws its whole frame is taken to handle the clicks in it; a
// transparent one lets them through to the window background.
- (BOOL) mouseDownCanMoveWindow {
    return ![self isOpaque];
}

- (void) print: sender {
    [[NSPrintOperation printOperationWithView: self] runOperation];
}

// For an operation run inside another one, whose -endDocument clears the view of the outer one
+ (NSView *) _viewBeingPrinted {
    return viewBeingPrinted;
}

+ (void) _setViewBeingPrinted: (NSView *) view {
    viewBeingPrinted = view;
}

- (void) beginDocument {
    viewBeingPrinted = self;
}

- (void) endDocument {
    viewBeingPrinted = nil;
}

// The paper as it is printed: the size of the print info stays that of the upright paper.
static NSSize pageSizeOfPrintInfo(NSPrintInfo *printInfo) {
    NSSize size = [printInfo paperSize];

    return [printInfo orientation] == NSLandscapeOrientation ? NSMakeSize(size.height, size.width) : size;
}

// The attribute of the print info decides, else the user default of the same name.
static BOOL shouldDrawPageHeaderAndFooter(NSPrintInfo *printInfo) {
    id setting = [[printInfo dictionary] objectForKey: NSPrintHeaderAndFooter];
    if (setting != nil)
        return [setting boolValue];
    return [[NSUserDefaults standardUserDefaults] boolForKey: NSPrintHeaderAndFooter];
}

- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    CGContextRef graphicsPort = NSCurrentGraphicsPort();
    CGRect mediaBox = NSMakeRect(0, 0, rect.size.width, rect.size.height);
    NSPrintOperation *operation = [NSPrintOperation currentOperation];
    CGFloat scale = [self _printScaleOfOperation: operation];
    CGAffineTransform transform = CGAffineTransformIdentity;

    // A page of a PrintCore job is begun by the operation, in the session that owns the context; a second begin
    // would leave that page open
    if (![operation _printCorePageIsOpen])
        CGContextBeginPage(graphicsPort, &mediaBox);
    CGContextSaveGState(graphicsPort);

    // The border is drawn on the whole paper, whose lower left corner is the origin, before the view. Only the
    // scaling factor of the print info applies, also when the view provides another for its own drawing.
    if ([operation _usesPrintCore]) {
        NSPrintInfo *printInfo = [operation printInfo];
        CGFloat factor = [printInfo scalingFactor] > 0 ? [printInfo scalingFactor] : 1;

        CGContextSaveGState(graphicsPort);
        CGContextScaleCTM(graphicsPort, factor, factor);
        [self drawPageBorderWithSize: pageSizeOfPrintInfo(printInfo)];
        CGContextRestoreGState(graphicsPort);
    }

    [NSCurrentFocusStack() addObject: self];

    // The rectangle of the view lands on the page at the placement (its lower left corner, or its upper left
    // one for a flipped view), scaled by the scaling factor of the print info, and nothing outside it is drawn.
    CGContextClipToRect(graphicsPort, CGRectMake(placement.x, placement.y, rect.size.width * scale,
                                                 rect.size.height * scale));
    if ([self isFlipped]) {
        transform = CGAffineTransformTranslate(transform, placement.x, placement.y + rect.size.height * scale);
        transform = CGAffineTransformScale(transform, scale, -scale);
    } else {
        transform = CGAffineTransformTranslate(transform, placement.x, placement.y);
        transform = CGAffineTransformScale(transform, scale, scale);
    }
    transform = CGAffineTransformTranslate(transform, -rect.origin.x, -rect.origin.y);

    CGContextConcatCTM(graphicsPort, transform);
    [operation _setPageTransform: CGContextGetCTM(graphicsPort)];

    [self setUpGState];
}

// The scale the view is drawn with on the paper. A view that divides itself into pages is not scaled: by the
// documentation of NSView, it takes the scaling factor into account itself.
// QUIRK: such a view can provide the scale by overriding this method, which has no public declaration. WebKit's open
// source does, to shrink a page to the paper. Evidence: that source, and black-box observation on macOS 26.7.3 (tier
// 2). Test: tests/appkit-print-page-borders.m
- (CGFloat) _provideTotalScaleFactorForPrintOperation: (NSPrintOperation *) operation {
    return [operation _isAutopaginated] ? [operation _autopaginatedScale] : 1;
}

// The scale the pages of a printing operation have; the PDF and EPS operations are made at the size of the view.
- (CGFloat) _printScaleOfOperation: (NSPrintOperation *) operation {
    CGFloat scale = [operation _usesPrintCore] ? [self _provideTotalScaleFactorForPrintOperation: operation] : 1;

    return scale > 0 ? scale : 1;
}

- (void) endPage {
    CGContextRef graphicsPort = NSCurrentGraphicsPort();

    CGContextRestoreGState(graphicsPort);
    if (![[NSPrintOperation currentOperation] _printCorePageIsOpen])
        CGContextEndPage(graphicsPort);
    [NSCurrentFocusStack() removeLastObject];
}

// How far the header and footer stay from the edges of the paper: 9 points, less where a margin is smaller.
static CGFloat pageMarkInset(NSPrintInfo *printInfo) {
    CGFloat margin = MIN(MIN([printInfo leftMargin], [printInfo rightMargin]),
                         MIN([printInfo topMargin], [printInfo bottomMargin]));

    return MAX(0, MIN(margin, 9));
}

// Text in Helvetica 9 with a tab stop at the right end of the line
static NSAttributedString *pageMark(NSString *text) {
    NSPrintInfo *printInfo = [[NSPrintOperation currentOperation] printInfo] ?: [NSPrintInfo sharedPrintInfo];
    CGFloat right = pageSizeOfPrintInfo(printInfo).width - 2 * pageMarkInset(printInfo);
    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    NSTextTab *tab = [[[NSTextTab alloc] initWithType: NSRightTabStopType location: right] autorelease];
    NSMutableDictionary *attributes = [NSMutableDictionary dictionaryWithObject: style forKey: NSParagraphStyleAttributeName];
    NSFont *font = [NSFont fontWithName: @"Helvetica" size: 9] ?: [NSFont userFontOfSize: 9];

    [style setTabStops: [NSArray arrayWithObject: tab]];
    if (font != nil)
        [attributes setObject: font forKey: NSFontAttributeName];
    return [[[NSAttributedString alloc] initWithString: text attributes: attributes] autorelease];
}

// The title of the job on the left and the date on the right, as on macOS 10.14.4 and 26.7.3
- (NSAttributedString *) pageHeader {
    NSString *title = [[NSPrintOperation currentOperation] jobTitle];
    NSString *date = [NSDateFormatter localizedStringFromDate: [NSDate date]
                                                    dateStyle: NSDateFormatterShortStyle
                                                    timeStyle: NSDateFormatterShortStyle];

    if ([title length] == 0)
        title = [self printJobTitle];
    if ([title length] == 0)
        title = @"Untitled";
    return pageMark([NSString stringWithFormat: @"%@\t%@", title, date]);
}

// The page and the number of pages on the right
- (NSAttributedString *) pageFooter {
    NSPrintOperation *operation = [NSPrintOperation currentOperation];
    NSRange range = [operation pageRange];
    NSInteger page = [operation currentPage];

    if (range.length > 0 && range.length < NSIntegerMax)
        return pageMark([NSString stringWithFormat: @"\tPage %ld of %ld", (long) page, (long) (NSMaxRange(range) - 1)]);
    return pageMark([NSString stringWithFormat: @"\tPage %ld", (long) page]);
}

// The window's document's display name, else the window's title.
- (NSString *) printJobTitle {
    NSWindow *window = [self window];
    NSDocument *document = [[window windowController] document];
    if (document != nil)
        return [document displayName];
    NSString *title = [window title];
    return [title length] > 0 ? title : nil;
}

- (void) drawSheetBorderWithSize: (NSSize) size {
    NSUnimplementedMethod();
}

// For views that mark the page outside the printed rectangle. Here it is the header and footer, if the job has them: a
// view that overrides this without calling super has none (macOS 10.14.4 and 26.7.3). They are drawn in the margins, at
// their own size whatever the scaling factor of the job.
// macOS has them the other way round for a view that is not flipped; the documentation puts the header at the top.
- (void) drawPageBorderWithSize: (NSSize) size {
    NSPrintInfo *printInfo = [[NSPrintOperation currentOperation] printInfo];
    CGContextRef port = NSCurrentGraphicsPort();
    CGFloat factor = [printInfo scalingFactor] > 0 ? [printInfo scalingFactor] : 1;
    CGFloat inset = pageMarkInset(printInfo);
    NSAttributedString *marks[2];
    CGFloat margins[2] = { [printInfo topMargin], [printInfo bottomMargin] };

    if (printInfo == nil || port == NULL || !shouldDrawPageHeaderAndFooter(printInfo))
        return;
    marks[0] = [self pageHeader];
    marks[1] = [self pageFooter];
    for (int i = 0; i < 2; i++) {
        NSRect margin = NSMakeRect(0, i == 0 ? size.height - margins[i] : 0, size.width, margins[i]);
        CGFloat height = ceil([marks[i] size].height);
        CGFloat y = i == 0 ? size.height - inset - height : inset;

        if ([marks[i] length] == 0 || margins[i] <= 0)
            continue;
        CGContextSaveGState(port);
        CGContextScaleCTM(port, 1 / factor, 1 / factor);
        CGContextClipToRect(port, NSRectToCGRect(margin));
        [marks[i] drawInRect: NSMakeRect(inset, y, size.width - 2 * inset, height)];
        CGContextRestoreGState(port);
    }
}

- (CGFloat) widthAdjustLimit {
    return 0.2;
}

- (CGFloat) heightAdjustLimit {
    return 0.2;
}

// Pulls the right edge of a page left so that it does not cut a subview, or this view itself when it is a
// small control. Mirrors -adjustPageHeightNew:top:bottom:limit: along the x axis.
- (void) adjustPageWidthNew: (CGFloat *) adjusted
                       left: (CGFloat) left
                      right: (CGFloat) right
                      limit: (CGFloat) limit
{
    CGFloat edge = *adjusted;
    const CGFloat tolerance = 0.01;
    BOOL narrowed;

    do {
        narrowed = NO;
        for (NSView *subview in [[[self subviews] copy] autorelease]) {
            if ([subview superview] != self || [subview isHidden] || [subview frameRotation] != 0 ||
                [subview boundsRotation] != 0)
                continue;
            NSRect shown = NSIntersectionRect([subview frame], [self bounds]);
            if (NSIsEmptyRect(shown) || NSMinX(shown) >= edge - tolerance || NSMaxX(shown) <= edge + tolerance)
                continue;

            CGFloat childLeft = [self convertPoint: NSMakePoint(left, 0) toView: subview].x;
            CGFloat childEdge = [self convertPoint: NSMakePoint(edge, 0) toView: subview].x;
            CGFloat childLimit = [self convertPoint: NSMakePoint(limit, 0) toView: subview].x;
            if (!(childEdge > childLeft))
                continue;
            CGFloat answer = childEdge;
            [subview adjustPageWidthNew: &answer left: childLeft right: childEdge limit: childLimit];
            answer = [self convertPoint: NSMakePoint(answer, 0) fromView: subview].x;
            if (answer < limit)
                answer = limit;
            if (answer < edge - tolerance) {
                edge = answer;
                narrowed = YES;
            }
        }
    } while (narrowed);

    if ([self isKindOfClass: [NSControl class]] && [[self subviews] count] == 0 &&
        ![self isKindOfClass: [NSTableView class]] && ![self isKindOfClass: [NSMatrix class]] &&
        ![self isKindOfClass: [NSBrowser class]] && ![self isKindOfClass: [NSScroller class]] &&
        [[NSPrintOperation currentOperation] view] != self) {
        NSRect shown = [self bounds];
        if ([self superview] != nil)
            shown = NSIntersectionRect(shown, [self convertRect: [[self superview] bounds]
                                                       fromView: [self superview]]);
        CGFloat start = NSMinX(shown);
        CGFloat finish = NSMaxX(shown);
        if (!NSIsEmptyRect(shown) && start > left + tolerance && start >= limit - tolerance &&
            start < edge - tolerance && finish > edge + tolerance)
            edge = MAX(start, limit);
    }

    *adjusted = edge;
}

// Raises the bottom edge of a page so that it does not cut a subview, or this view itself when it is a small
// control. Edges are in this view's coordinates; an override calls this after its own adjustment, which is
// why the edge starts at *adjust and only moves towards the top. Which subviews are asked and what counts as
// small are not documented.
- (void) adjustPageHeightNew: (CGFloat *) adjust
                         top: (CGFloat) top
                      bottom: (CGFloat) bottom
                       limit: (CGFloat) limit
{
    // 1 where y grows down the view, -1 where it grows up
    CGFloat down = [self isFlipped] ? 1 : -1;
    CGFloat edge = *adjust;
    // in points; converted coordinates are not exact
    const CGFloat tolerance = 0.01;
    BOOL raised;

    // a raised edge may cut a sibling that was already asked; it only rises, and not past the limit
    do {
        raised = NO;
        // a copy: an override may add or remove a sibling
        for (NSView *subview in [[[self subviews] copy] autorelease]) {
            if ([subview superview] != self || [subview isHidden] || [subview frameRotation] != 0 ||
                [subview boundsRotation] != 0)
                continue;
            NSRect shown = NSIntersectionRect([subview frame], [self bounds]);
            if (NSIsEmptyRect(shown) || NSMinY(shown) >= edge - tolerance || NSMaxY(shown) <= edge + tolerance)
                continue;

            CGFloat childTop = [self convertPoint: NSMakePoint(0, top) toView: subview].y;
            CGFloat childEdge = [self convertPoint: NSMakePoint(0, edge) toView: subview].y;
            CGFloat childLimit = [self convertPoint: NSMakePoint(0, limit) toView: subview].y;
            CGFloat answer = childEdge;
            [subview adjustPageHeightNew: &answer top: childTop bottom: childEdge limit: childLimit];
            answer = [self convertPoint: NSMakePoint(0, answer) fromView: subview].y;
            if (down * (answer - limit) < 0)
                answer = limit;
            if (down * (answer - edge) < -tolerance) {
                edge = answer;
                raised = YES;
            }
        }
    } while (raised);

    // A small view moves to the next page whole, if that is within the limit. Never the printed view.
    if ([self isKindOfClass: [NSControl class]] && [[self subviews] count] == 0 &&
        ![self isKindOfClass: [NSTableView class]] && ![self isKindOfClass: [NSMatrix class]] &&
        ![self isKindOfClass: [NSBrowser class]] && ![self isKindOfClass: [NSScroller class]] &&
        [[NSPrintOperation currentOperation] view] != self) {
        NSRect shown = [self bounds];
        if ([self superview] != nil)
            shown = NSIntersectionRect(shown, [self convertRect: [[self superview] bounds]
                                                       fromView: [self superview]]);
        CGFloat start = down > 0 ? NSMinY(shown) : NSMaxY(shown);
        CGFloat finish = down > 0 ? NSMaxY(shown) : NSMinY(shown);
        if (!NSIsEmptyRect(shown) && down * (start - top) > tolerance && down * (start - limit) >= -tolerance &&
            down * (start - edge) < -tolerance && down * (finish - edge) > tolerance)
            edge = start;
    }

    *adjust = edge;
}

- (BOOL) knowsPageRange: (NSRange *) range {
    return NO;
}

// The place of a page of the view on the paper: the upper left corner of the printable area (the page inside its
// margins), or the middle of it in the direction the print info centers in. The rectangle is as large on the paper
// as the scaling factor makes it. The operations that make PDF or EPS data have no paper: the rectangle is the page.
- (NSPoint) locationOfPrintRect: (NSRect) rect {
    NSPrintOperation *operation = [NSPrintOperation currentOperation];

    if (operation == nil || ![operation _usesPrintCore])
        return NSZeroPoint;

    NSPrintInfo *printInfo = [operation printInfo];
    NSRect area = [printInfo _printableArea];
    CGFloat scale = [self _printScaleOfOperation: operation];
    CGFloat width = rect.size.width * scale;
    CGFloat height = rect.size.height * scale;
    NSPoint location;

    location.x = [printInfo isHorizontallyCentered] ? NSMinX(area) + (NSWidth(area) - width) / 2 : NSMinX(area);
    location.y = [printInfo isVerticallyCentered] ? NSMinY(area) + (NSHeight(area) - height) / 2
                                                   : NSMaxY(area) - height;
    return location;
}

- (NSRect) rectForPage: (NSInteger) page {
    return NSZeroRect;
}

- (NSData *) dataWithEPSInsideRect: (NSRect) rect {
    NSMutableData *result = [NSMutableData data];
    NSPrintOperation *operation =
            [NSPrintOperation EPSOperationWithView: self
                                        insideRect: rect
                                            toData: result];

    [operation runOperation];

    return result;
}

- (NSData *) dataWithPDFInsideRect: (NSRect) rect {
    NSMutableData *result = [NSMutableData data];
    NSPrintOperation *operation =
            [NSPrintOperation PDFOperationWithView: self
                                        insideRect: rect
                                            toData: result];

    [operation runOperation];

    return result;
}

- (void) writeEPSInsideRect: (NSRect) rect
               toPasteboard: (NSPasteboard *) pasteboard
{
    NSData *data = [self dataWithEPSInsideRect: rect];

    [pasteboard declareTypes: [NSArray arrayWithObject: NSPostScriptPboardType]
                       owner: nil];
    [pasteboard setData: data forType: NSPostScriptPboardType];
}

- (void) writePDFInsideRect: (NSRect) rect
               toPasteboard: (NSPasteboard *) pasteboard
{
    NSData *data = [self dataWithPDFInsideRect: rect];

    [pasteboard declareTypes: [NSArray arrayWithObject: NSPDFPboardType]
                       owner: nil];
    [pasteboard setData: data forType: NSPDFPboardType];
}

- (void) dragImage: (NSImage *) image
                at: (NSPoint) location
            offset: (NSSize) offset
             event: (NSEvent *) event
        pasteboard: (NSPasteboard *) pasteboard
            source: source
         slideBack: (BOOL) slideBack
{
    [self _dragImage: image
        atWindowLocation: [self convertPoint: location toView: nil]
                  offset: offset
                   event: event
              pasteboard: pasteboard
                  source: source
               slideBack: slideBack];
}

// Writes each item's writer to the drag pasteboard as an item of its own; the drag itself starts when the event
// handler that called this has returned
- (NSDraggingSession *) beginDraggingSessionWithItems: (NSArray<NSDraggingItem *> *) items
                                                event: (NSEvent *) event
                                               source: (id<NSDraggingSource>) source
{
    // QUIRK: an item whose dragging frame has a zero size raises NSRangeException. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; darling's tests/collection-view.md).
    // Test: appkit-dragging-session.m test_begin_returns_session_with_pasteboard_items
    for (NSDraggingItem *item in items)
        if (NSEqualSizes([item draggingFrame].size, NSZeroSize))
            [NSException raise: NSRangeException
                        format: @"NSDraggingItem.draggingFrame cannot be set to a zero size %@",
                                NSStringFromRect([item draggingFrame])];

    // QUIRK: while a session is waiting to start or running, another one is
    // not started and nil is returned. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2): a second call made before the run
    // loop ran the first drag returns nil (an item with a zero-size frame
    // still raises first).
    // Test: tests/appkit-dragging-session.m, "a second session waits for none".
    if ([NSDraggingSession _isSessionPendingOrRunning])
        return nil;

    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSPasteboardNameDrag];
    NSMutableArray *writers = [NSMutableArray arrayWithCapacity: [items count]];
    for (NSDraggingItem *item in items)
        [writers addObject: [item item]];
    [pasteboard clearContents];
    [pasteboard writeObjects: writers];

    NSDraggingSession *session = [[NSDraggingSession alloc] _initWithItems: items
                                                                      view: self
                                                                     event: event
                                                                    source: source
                                                                pasteboard: pasteboard];
    [session _scheduleStart];
    return [session autorelease];
}

// -dragImage:at:..., with the image's corner already in the window's coordinates
- (void) _dragImage: (NSImage *) image
     atWindowLocation: (NSPoint) location
               offset: (NSSize) offset
                event: (NSEvent *) event
           pasteboard: (NSPasteboard *) pasteboard
               source: (id) source
            slideBack: (BOOL) slideBack
{
    if ([NSDraggingManager draggingManager] == nil) {
        // The window runs the drag in-process.
        [[self window] dragImage: image
                              at: location
                          offset: offset
                           event: event
                      pasteboard: pasteboard
                          source: source
                       slideBack: slideBack];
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

- (BOOL) dragFile: (NSString *) path
         fromRect: (NSRect) rect
        slideBack: (BOOL) slideBack
            event: (NSEvent *) event
{
    NSUnimplementedMethod();
    return NO;
}

- (BOOL) acceptsFirstResponder {
    return NO;
}

- (void) scrollWheel: (NSEvent *) event {
    NSScrollView *scrollView = [self enclosingScrollView];

    if (scrollView == nil || scrollView == self) {
        [super scrollWheel: event];
    } else {
        [scrollView scrollWheel: event];
    }
}

- (BOOL) performKeyEquivalent: (NSEvent *) event {
    int i, count = [_subviews count];

    for (i = 0; i < count; i++) {
        NSView *check = [_subviews objectAtIndex: i];

        if ([check performKeyEquivalent: event])
            return YES;
    }
    return NO;
}

- (BOOL) performMnemonic: (NSString *) string {
    NSUnimplementedMethod();
    return NO;
}

- (void) setMenu: (NSMenu *) menu {
    menu = [menu retain];
    [NS_EXTRA(NSView, self)->_menu release];
    NS_EXTRA(NSView, self)->_menu = menu;
}

- (void) rightMouseDown: (NSEvent *) event {
    NSMenu *menu = [self menuForEvent: event];

    // A view with no context menu for the click leaves it to the next responder.
    if (menu == nil) {
        [super rightMouseDown: event];
        return;
    }
    [NSMenu popUpContextMenu: menu
                   withEvent: event
                     forView: self];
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
    // is treated as accepting (prepared to receive data). Return YES by default so
    // views implementing draggingEntered: and performDragOperation: accept drops.
    return YES;
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) sender {
    return NO;
}

- (void) concludeDragOperation: (id<NSDraggingInfo>) sender {
    // do nothing
}

- (NSArray *) _draggedTypes {
    return NS_EXTRA(NSView, self)->_draggedTypes;
}

- (BOOL) dragPromisedFilesOfTypes: (NSArray *) types
                         fromRect: (NSRect) rect
                           source: (id) source
                        slideBack: (BOOL) slideBack
                            event: (NSEvent *) event
{
    NSUnimplementedMethod();
    return NO;
}

- (NSPoint) convertPointFromBase: (NSPoint) aPoint; {
    return aPoint;
}

- (NSPoint) convertPointToBase: (NSPoint) aPoint; {
    return aPoint;
}

- (NSSize) convertSizeFromBase: (NSSize) aSize {
    return aSize;
}

- (NSSize) convertSizeToBase: (NSSize) aSize {
    return aSize;
}

- (NSRect) convertRectFromBase: (NSRect) aRect {
    return aRect;
}

- (NSRect) convertRectToBase: (NSRect) aRect {
    return aRect;
}

static NSRect scaleRect(NSRect rect, CGFloat scale) {
    return NSMakeRect(rect.origin.x * scale, rect.origin.y * scale,
                      rect.size.width * scale, rect.size.height * scale);
}

// QUIRK: the backing store's y axis always points up, so between a flipped view
// and its backing y changes sign, both ways, and a view returns every converted
// rectangle (hence also size) with a non-negative width and height, which
// NSWindow does not. Not documented; observed on macOS 10.14.4 and 26.7.3.
// Test: appkit_view_backing_flipped
NSRect _NSViewBackingRect(NSView *view, NSRect rect) {
    rect.origin.x = MIN(rect.origin.x, rect.origin.x + rect.size.width);
    rect.origin.y = MIN(rect.origin.y, rect.origin.y + rect.size.height);
    rect.size.width = fabs(rect.size.width);
    rect.size.height = fabs(rect.size.height);
    if ([view isFlipped]) rect.origin.y = -(rect.origin.y + rect.size.height);
    return rect;
}

static CGFloat backingScaleFactor(NSView *view) {
    NSWindow *window = [view window];
    return window != nil ? [window backingScaleFactor] : 1.0;
}

- (NSRect) convertRectToBacking: (NSRect) rect {
    return _NSViewBackingRect(self, scaleRect(rect, backingScaleFactor(self)));
}

- (NSRect) convertRectFromBacking: (NSRect) rect {
    return _NSViewBackingRect(self, scaleRect(rect, 1.0 / backingScaleFactor(self)));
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

- (void) showDefinitionForAttributedString: (NSAttributedString *) string
                                   atPoint: (NSPoint) origin
{
    NSUnimplementedMethod();
}

// No implicit animations: a view animates only what its animations dictionary or an animation group asks for.
+ defaultAnimationForKey: (NSString *) key {
    return nil;
}

// The documented NSAnimatablePropertyContainer proxy: setting a property through it changes the view, as
// setting it on the view itself does (no animation is run, see NSAnimatorProxy).
- animator {
    return (id)[NSAnimatorProxy animatorProxyForTarget: self];
}

- (NSDictionary *) animations {
    return NS_EXTRA(NSView, self)->_animations;
}

- animationForKey: (NSString *) key {
    return [NS_EXTRA(NSView, self)->_animations objectForKey: key];
}

- (void) setAnimations: (NSDictionary *) dictionary {
    dictionary = [dictionary copy];
    [NS_EXTRA(NSView, self)->_animations release];
    NS_EXTRA(NSView, self)->_animations = dictionary;
}

#ifdef __BLOCKS__
- (void) showDefinitionForAttributedString: (NSAttributedString *) string
                                     range: (NSRange) range
                                   options: (NSDictionary *) options
                    baselineOriginProvider:
                            (NSPoint (^)(NSRange adjustedRange)) originProvider
{
    NSUnimplementedMethod();
}
#endif

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@[%p] frame: %@>", [self class],
                                       self, NSStringFromRect(_frame)];
}

+ (IBMetricsTable *) ibLayoutMetrics {
    NSUnimplementedMethod();
    return nil;
}

- (void) _nsib_setUsesPointIntegralizationForLayout: (BOOL) usesPointIntegralizationForLayout {
    NSUnimplementedMethod();
}

- (void) _setDefaultLayoutPriorities {
    NS_EXTRA(NSView, self)->_hasHorizontalContentHuggingPriority = NO;
    NS_EXTRA(NSView, self)->_hasVerticalContentHuggingPriority = NO;
    NS_EXTRA(NSView, self)->_horizontalContentCompressionResistancePriority = NSLayoutPriorityDefaultHigh;
    NS_EXTRA(NSView, self)->_verticalContentCompressionResistancePriority = NSLayoutPriorityDefaultHigh;
}

- (NSLayoutPriority) _defaultContentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    return NSLayoutPriorityDefaultLow;
}

- (NSLayoutPriority) contentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        if (NS_EXTRA(NSView, self)->_hasHorizontalContentHuggingPriority)
            return NS_EXTRA(NSView, self)->_horizontalContentHuggingPriority;
    } else {
        if (NS_EXTRA(NSView, self)->_hasVerticalContentHuggingPriority)
            return NS_EXTRA(NSView, self)->_verticalContentHuggingPriority;
    }
    return [self _defaultContentHuggingPriorityForOrientation: orientation];
}

- (void) setContentHuggingPriority: (NSLayoutPriority) contentHuggingPriority forOrientation: (NSLayoutConstraintOrientation) orientation {
    // Compare with the effective priority: a view without its own value
    // reports its class default, which may differ from what is stored.
    NSLayoutPriority previous = [self contentHuggingPriorityForOrientation: orientation];
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        NS_EXTRA(NSView, self)->_horizontalContentHuggingPriority = contentHuggingPriority;
        NS_EXTRA(NSView, self)->_hasHorizontalContentHuggingPriority = YES;
    } else {
        NS_EXTRA(NSView, self)->_verticalContentHuggingPriority = contentHuggingPriority;
        NS_EXTRA(NSView, self)->_hasVerticalContentHuggingPriority = YES;
    }
    if (previous != contentHuggingPriority) {
        layoutInputsChanged(self);
        [[self superview] _subviewContentHuggingPriorityDidChange: self];
    }
}

- (void) _subviewContentHuggingPriorityDidChange: (NSView *) subview {
}

- (NSLayoutPriority) contentCompressionResistancePriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        return NS_EXTRA(NSView, self)->_horizontalContentCompressionResistancePriority;
    } else {
        return NS_EXTRA(NSView, self)->_verticalContentCompressionResistancePriority;
    }
}

- (void) setContentCompressionResistancePriority: (NSLayoutPriority) contentCompressionResistancePriority forOrientation: (NSLayoutConstraintOrientation) orientation {
    NSLayoutPriority *slot = orientation == NSLayoutConstraintOrientationHorizontal
                                     ? &NS_EXTRA(NSView, self)->_horizontalContentCompressionResistancePriority
                                     : &NS_EXTRA(NSView, self)->_verticalContentCompressionResistancePriority;
    if (*slot == contentCompressionResistancePriority)
        return;
    *slot = contentCompressionResistancePriority;
    layoutInputsChanged(self);
}

- (NSSize) intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric);
}

// What the constraint solver reads as the view's intrinsic size. It is the public size unless a view
// class has a size that is known to the layout only (NSTextField: wrapped text height).
- (NSSize) _intrinsicContentSizeForLayout {
    return [self _activeContentSize: [self intrinsicContentSize]];
}

// The size without the axes whose content size constraints are turned off.
- (NSSize) _activeContentSize: (NSSize) size {
    if (NS_EXTRA(NSView, self)->_horizontalContentSizeConstraintDisabled)
        size.width = NSViewNoIntrinsicMetric;
    if (NS_EXTRA(NSView, self)->_verticalContentSizeConstraintDisabled)
        size.height = NSViewNoIntrinsicMetric;
    return size;
}

- (NSUserInterfaceLayoutDirection) userInterfaceLayoutDirection {
    return NS_EXTRA(NSView, self)->_hasExplicitUserInterfaceLayoutDirection
                   ? NS_EXTRA(NSView, self)->_userInterfaceLayoutDirection
                   : [NSApp userInterfaceLayoutDirection];
}

- (void) setUserInterfaceLayoutDirection:
        (NSUserInterfaceLayoutDirection) direction
{
    // QUIRK: any non-zero direction is stored as right-to-left (1), and out-of-range values do not
    // raise. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2, MAC-EVIDENCE
    // MC26.3, setting 2, 99 and -1 each read back 1).
    // Test: tests/appkit-view-layout-direction.m (out-of-range directions read back as 1)
    direction = direction != 0 ? NSUserInterfaceLayoutDirectionRightToLeft
                               : NSUserInterfaceLayoutDirectionLeftToRight;
    BOOL changed = [self userInterfaceLayoutDirection] != direction;
    NS_EXTRA(NSView, self)->_hasExplicitUserInterfaceLayoutDirection = YES;
    NS_EXTRA(NSView, self)->_userInterfaceLayoutDirection = direction;
    if (!changed)
        return;
    layoutInputsChanged(self);
    [self setNeedsDisplay: YES];
}

- (void) invalidateIntrinsicContentSize {
    // A view that is laid out with constraints has its intrinsic size taken into the layout when the
    // constraints are updated, so it is queued for an update; the next layout pass reads the size again.
    // QUIRK: a view whose autoresizing mask is translated into constraints is not queued, and
    // -needsLayout of the view and its superview does not change. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 and 10.14.4 (tier 2, MAC-EVIDENCE V619).
    // Test: tests/appkit-view-invalidate-intrinsic-size.m (flags after invalidation)
    if (![self translatesAutoresizingMaskIntoConstraints]) {
        if (!NS_EXTRA(NSView, self)->_needsUpdateConstraints)
            NS_EXTRA(NSView, self)->_updateOnlyForIntrinsicSize = YES;
        NS_EXTRA(NSView, self)->_needsUpdateConstraints = YES;
    }
    // Not an input change of its own: the next pass over the tree reads the size again and is skipped when it
    // is what the last pass used, as it is for a label that gets a text of the same width.
    viewLayoutChanged(self);
    NS_EXTRA(NSView, self)->_intrinsicInvalidatedAt = DarlingLayoutIntrinsicSizeInvalidated();
    [self->_window setViewsNeedDisplay: YES];
    NSView *superview = [self superview];
    [superview _subviewIntrinsicContentSizeDidChange: self];
    [superview _intrinsicContentSizeInvalidatedForChildView: self];
}

- (void) _intrinsicContentSizeInvalidatedForChildView: (NSView *) view {
}

- (uint64_t) _intrinsicInvalidatedAt {
    return NS_EXTRA(NSView, self)->_intrinsicInvalidatedAt;
}

- (uint64_t) _layoutChangedAt {
    return NS_EXTRA(NSView, self)->_layoutChangedAt;
}

- (uint64_t) _layoutSubtreeChangedAt {
    return NS_EXTRA(NSView, self)->_layoutSubtreeChangedAt;
}

- (void) _subviewIntrinsicContentSizeDidChange: (NSView *) subview {
    [[self superview] _subviewIntrinsicContentSizeDidChange: self];
}

- (NSArray *) constraints {
    return NS_EXTRA(NSView, self)->_constraints ? [[NS_EXTRA(NSView, self)->_constraints copy] autorelease] : [NSArray array];
}

- (void) _constraintNamingDidChange {
}

// Tells the views a constraint names, other than the one that stores it, that they are named or no longer named.
- (void) _noteItemsOfConstraint: (NSLayoutConstraint *) constraint {
    id items[4];
    NSUInteger count = [constraint _getItems: items];

    for (NSUInteger i = 0; i < count; i++)
        if (items[i] != self && [items[i] isKindOfClass: [NSView class]])
            [items[i] _constraintNamingDidChange];
}

- (void) addConstraint: (NSLayoutConstraint *) constraint {
    if ([NS_EXTRA(NSView, self)->_constraints containsObject: constraint])
        return;
    if (NS_EXTRA(NSView, self)->_constraints == nil)
        NS_EXTRA(NSView, self)->_constraints = [[NSMutableArray alloc] init];
    [NS_EXTRA(NSView, self)->_constraints addObject: constraint];
    [constraint _attachToOwner: self];
    layoutInputsChanged(self);
    [self setNeedsUpdateConstraints: YES];
    [self _noteItemsOfConstraint: constraint];
    [self _subtreeConstraintsDidChange];
}

- (void) addConstraints: (NSArray *) constraints {
    for (NSLayoutConstraint *constraint in constraints)
        [self addConstraint: constraint];
}

- (void) removeConstraint: (NSLayoutConstraint *) constraint {
    if (![NS_EXTRA(NSView, self)->_constraints containsObject: constraint])
        return;
    // Keep it alive until the owner link is cleared.
    [[constraint retain] autorelease];
    [NS_EXTRA(NSView, self)->_constraints removeObject: constraint];
    [constraint _detachFromOwner: self];
    layoutInputsChanged(self);
    [self setNeedsUpdateConstraints: YES];
    [self _noteItemsOfConstraint: constraint];
    [self _subtreeConstraintsDidChange];
}

// Sent by an installed constraint whose constant or priority changed. The view lists the same constraints as before.
- (void) _layoutConstraintDidChange: (NSLayoutConstraint *) constraint {
    DarlingLayoutInputsChangedInWindow(self->_window);
    [self->_window setViewsNeedDisplay: YES];
    [self _subtreeConstraintsDidChange];
}

// Sent up the superviews when a constraint held by a view is added, removed or changed, for a view that sizes itself
// by what is in it (a split view accessory).
- (void) _subtreeConstraintsDidChange {
    [[self superview] _subtreeConstraintsDidChange];
}

- (void) removeConstraints: (NSArray *) constraints {
    for (NSLayoutConstraint *constraint in constraints)
        [self removeConstraint: constraint];
}

static char installedViewLayoutGuidesKey;

static NSMutableArray *installedViewLayoutGuides(NSView *view, BOOL create) {
    NSMutableArray *guides = objc_getAssociatedObject(view, &installedViewLayoutGuidesKey);
    if (guides == nil && create) {
        guides = [NSMutableArray array];
        objc_setAssociatedObject(view, &installedViewLayoutGuidesKey, guides,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return guides;
}

- (NSArray *) _layoutEngineGuides {
    return [NSArray array];
}

- (NSArray *) _layoutEngineConstraints {
    return [NSArray array];
}

- (void) _layoutEngineListsChanged {
    layoutInputsChanged(self);
}

- (NSArray *) layoutGuides {
    NSArray *guides = installedViewLayoutGuides(self, NO);
    return guides ? [[guides copy] autorelease] : [NSArray array];
}

- (void) addLayoutGuide: (NSLayoutGuide *) guide {
    if (guide == nil) return;
    NSView *oldOwner = [guide owningView];
    if (oldOwner != nil && oldOwner != self) {
        [oldOwner removeLayoutGuide: guide];
    }
    NSMutableArray *guides = installedViewLayoutGuides(self, YES);
    if (![guides containsObject: guide]) {
        [guides addObject: guide];
        [guide setOwningView: self];
        layoutInputsChanged(self);
    }
}

- (void) removeLayoutGuide: (NSLayoutGuide *) guide {
    if (guide == nil) return;
    // QUIRK: macOS 26.7.3 raises and keeps the guide. Test: tests/appkit-view-safe-area-layout-guide.m
    if (guide == NS_EXTRA(NSView, self)->_safeAreaGuide)
        [NSException raise: NSInternalInconsistencyException
                    format: @"The safe area layout guide of %@ cannot be removed", self];
    NSMutableArray *guides = installedViewLayoutGuides(self, NO);
    if ([guides containsObject: guide]) {
        [guides removeObject: guide];
        if ([guide owningView] == self)
            [guide setOwningView: nil];
        layoutInputsChanged(self);
    }
}

@end

@implementation NSView (NSViewGestureRecognizers)

- (NSArray *) gestureRecognizers {
    return NS_EXTRA(NSView, self)->_gestureRecognizers != nil ? [[NS_EXTRA(NSView, self)->_gestureRecognizers copy] autorelease]
                                      : [NSArray array];
}

- (void) setGestureRecognizers: (NSArray *) recognizers {
    for (NSGestureRecognizer *recognizer in [self gestureRecognizers])
        [self removeGestureRecognizer: recognizer];
    for (NSGestureRecognizer *recognizer in recognizers)
        [self addGestureRecognizer: recognizer];
}

// A recognizer belongs to one view; adding it here takes it from any other.
- (void) addGestureRecognizer: (NSGestureRecognizer *) recognizer {
    if ([recognizer view] == self)
        return;
    [[recognizer view] removeGestureRecognizer: recognizer];
    if (NS_EXTRA(NSView, self)->_gestureRecognizers == nil)
        NS_EXTRA(NSView, self)->_gestureRecognizers = [[NSMutableArray alloc] init];
    [NS_EXTRA(NSView, self)->_gestureRecognizers addObject: recognizer];
    [recognizer _setView: self];
}

- (void) removeGestureRecognizer: (NSGestureRecognizer *) recognizer {
    if ([recognizer view] != self)
        return;
    [recognizer _setView: nil];
    [NS_EXTRA(NSView, self)->_gestureRecognizers removeObjectIdenticalTo: recognizer];
}

@end

@implementation NSView (NSViewHooks)

- (void) prepareContentInRect: (NSRect) rect {
    // The recommended area is simply adopted.
    [self setPreparedContentRect: rect];
}

+ (BOOL) isCompatibleWithResponsiveScrolling {
    return YES;
}

- (NSRect) rectForSmartMagnificationAtPoint: (NSPoint) location
                                     inRect: (NSRect) visibleRect
{
    // Documented default: no suggestion, which makes the scroll view fall
    // back to its own smart magnification.
    return NSZeroRect;
}

- (BOOL) allowsVibrancy {
    return NO;
}

- (void) noteFocusRingMaskChanged {
    // Only a view that is drawing a ring has anything to redraw.
    if (focusRingViewForResponder([[self window] firstResponder]) != self)
        return;

    [self _focusRingStateChanged];
}

- (void) willOpenMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    // Notification hook; the default implementation does nothing.
}

- (void) didCloseMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    // Notification hook; the default implementation does nothing.
}

@end

@implementation NSView (NSViewLayerGeometry)

- (BOOL) layerUsesCoreImageFilters {
    return NS_EXTRA(NSView, self)->_layerUsesCoreImageFilters;
}

- (void) setLayerUsesCoreImageFilters: (BOOL) flag {
    NS_EXTRA(NSView, self)->_layerUsesCoreImageFilters = flag;
}

// In the old layout the layer's y axis points up, so a flipped view's y axis is mirrored within its bounds to get to
// layer coordinates (and back, which is the same mirroring). In the new layout the layer's own coordinates are
// flipped like the view's (geometryFlipped), so the value is unchanged.
// QUIRK: the old layout mirrors like this; the new one returns the value unchanged for a layer-backed flipped view. Which one
// applies follows the layer layout, see layersUseGeometryFlipped. Evidence: black-box observation on macOS 10.14.4 (x86_64
// and i386, SDK 10.7: mirrored, SDK 10.14: unchanged) and 26.7.3 (unchanged), tier 2.
// Test: appkit-view-geometry-api (old layout), appkit-layer-flipped-geometry-sdk (both).
- (NSPoint) _layerPoint: (NSPoint) point {
    if ([self layer] == nil || ![self isFlipped] || layersUseGeometryFlipped())
        return point;
    NSRect bounds = [self bounds];
    point.y = NSMinY(bounds) + NSMaxY(bounds) - point.y;
    return point;
}

- (NSPoint) convertPointToLayer: (NSPoint) point {
    return [self _layerPoint: point];
}

- (NSPoint) convertPointFromLayer: (NSPoint) point {
    return [self _layerPoint: point];
}

- (NSSize) convertSizeToLayer: (NSSize) size {
    return size;
}

- (NSSize) convertSizeFromLayer: (NSSize) size {
    return size;
}

- (NSRect) convertRectToLayer: (NSRect) rect {
    if ([self layer] == nil || ![self isFlipped] || layersUseGeometryFlipped())
        return rect;
    NSRect bounds = [self bounds];
    rect.origin.y = NSMinY(bounds) + NSMaxY(bounds) - NSMaxY(rect);
    return rect;
}

- (NSRect) convertRectFromLayer: (NSRect) rect {
    return [self convertRectToLayer: rect];
}

@end

@implementation NSView (NSViewSafeAreas)

- (BOOL) prefersCompactControlSizeMetrics {
    return NS_EXTRA(NSView, self)->_prefersCompactControlSizeMetrics;
}

- (void) setPrefersCompactControlSizeMetrics: (BOOL) flag {
    NS_EXTRA(NSView, self)->_prefersCompactControlSizeMetrics = flag;
}

- (NSEdgeInsets) additionalSafeAreaInsets {
    return NS_EXTRA(NSView, self)->_additionalSafeAreaInsets;
}

static void collectViewsInSubtree(NSView *view, NSMutableArray *views) {
    [views addObject: view];
    NSArray *subviews = [view subviews];
    if ([subviews count] == 0)
        return;
    NSArray *children = [subviews copy];
    for (NSView *child in children)
        collectViewsInSubtree(child, views);
    [children release];
}

- (void) _collectSubtreeViewsInto: (NSMutableArray *) views {
    collectViewsInSubtree(self, views);
}

- (void) setAdditionalSafeAreaInsets: (NSEdgeInsets) insets {
    NSEdgeInsets old = [self additionalSafeAreaInsets];
    if (old.top == insets.top && old.left == insets.left && old.bottom == insets.bottom && old.right == insets.right)
        return;
    NSMutableArray *affected = [[NSMutableArray alloc] init];
    collectViewsInSubtree(self, affected);
    NSUInteger willCount = 0;
    @try {
        for (NSView *view in affected) {
            willCount++;
            [view willChangeValueForKey: @"safeAreaInsets"];
        }
        NS_EXTRA(NSView, self)->_additionalSafeAreaInsets = insets;
        // The next pass refreshes the constants of the guides here and below.
        layoutInputsChanged(self);
    } @finally {
        for (NSUInteger i = 0; i < willCount; i++)
            [[affected objectAtIndex: i] didChangeValueForKey: @"safeAreaInsets"];
        [affected release];
    }
}

// The part of this view that the superview's safe area leaves out, as insets from the visual edges of the view.
// Each edge inherits the superview's inset for that edge, reduced by how far the view's frame lies inside the
// superview's edge; a view that reaches or passes the edge inherits the whole inset. The overflow of a view past
// the superview adds nothing, and the size of the view does not cap the inset.
static CGFloat inheritedSafeAreaInset(CGFloat parentInset, CGFloat distanceInside) {
    if (parentInset <= 0)
        return 0;
    return MAX(0, parentInset - MAX(0, distanceInside));
}

- (NSEdgeInsets) _safeAreaInsetsFromSuperview {
    NSView *superview = [self superview];
    if (superview == nil)
        return NSEdgeInsetsMake(0, 0, 0, 0);

    NSEdgeInsets parentInsets = [superview safeAreaInsets];
    NSRect frame = [superview convertRect: [self bounds] fromView: self];
    NSRect superBounds = [superview bounds];
    BOOL superFlipped = [superview isFlipped];

    CGFloat left = inheritedSafeAreaInset(parentInsets.left, NSMinX(frame) - NSMinX(superBounds));
    CGFloat right = inheritedSafeAreaInset(parentInsets.right, NSMaxX(superBounds) - NSMaxX(frame));
    CGFloat top = inheritedSafeAreaInset(parentInsets.top,
            superFlipped ? NSMinY(frame) - NSMinY(superBounds) : NSMaxY(superBounds) - NSMaxY(frame));
    CGFloat bottom = inheritedSafeAreaInset(parentInsets.bottom,
            superFlipped ? NSMaxY(superBounds) - NSMaxY(frame) : NSMinY(frame) - NSMinY(superBounds));
    return NSEdgeInsetsMake(top, left, bottom, right);
}

// The documentation: the insets "reflect the superview's safe area plus any additional insets you specify". A window
// gives its content view no safe area yet (a full size content view under the title bar should get one).
- (NSEdgeInsets) safeAreaInsets {
    NSEdgeInsets inherited = [self _safeAreaInsetsFromSuperview];
    NSEdgeInsets additional = [self additionalSafeAreaInsets];
    return NSEdgeInsetsMake(inherited.top + additional.top, inherited.left + additional.left,
                            inherited.bottom + additional.bottom, inherited.right + additional.right);
}

- (NSRect) safeAreaRect {
    return [self _rectInsideInsets: [self safeAreaInsets]];
}

- (NSRect) _rectInsideInsets: (NSEdgeInsets) insets {
    NSRect rect = [self bounds];
    rect.origin.x += insets.left;
    rect.size.width -= insets.left + insets.right;
    // The insets are given from the visual top/bottom: with a flipped view
    // the top is at the low y end.
    if ([self isFlipped]) {
        rect.origin.y += insets.top;
    } else {
        rect.origin.y += insets.bottom;
    }
    rect.size.height -= insets.top + insets.bottom;
    // Insets wider than the view leave nothing, halfway between the crossed edges (macOS 26.7.3).
    if (rect.size.width < 0) {
        rect.origin.x += rect.size.width / 2;
        rect.size.width = 0;
    }
    if (rect.size.height < 0) {
        rect.origin.y += rect.size.height / 2;
        rect.size.height = 0;
    }
    return rect;
}

// The margins guide, which is placed inside the safe area, is one too.
- (BOOL) _isSafeAreaGuide: (NSLayoutGuide *) guide {
    return guide == NS_EXTRA(NSView, self)->_safeAreaGuide ||
           guide == NS_EXTRA(NSView, self)->_layoutMarginsGuide;
}

- (void) _installSafeAreaGuide: (NSLayoutGuide *) guide {
    NS_EXTRA(NSView, self)->_safeAreaGuide = [guide retain];
    [self addLayoutGuide: guide];
    noteSafeAreaGuideInSubtree(self);
    if (DarlingLayoutCanConstrain(guide, self)) {
        NSEdgeInsets insets = [self safeAreaInsets];
        NS_EXTRA(NSView, self)->_safeAreaConstraints = [[NSArray alloc] initWithObjects:
            [[guide leftAnchor] constraintEqualToAnchor: [self leftAnchor] constant: insets.left],
            [[guide topAnchor] constraintEqualToAnchor: [self topAnchor] constant: insets.top],
            [[self rightAnchor] constraintEqualToAnchor: [guide rightAnchor] constant: insets.right],
            [[self bottomAnchor] constraintEqualToAnchor: [guide bottomAnchor] constant: insets.bottom],
            nil];
        [NSLayoutConstraint activateConstraints: NS_EXTRA(NSView, self)->_safeAreaConstraints];
    }
}

// QUIRK: the margins are 20 points inside the safe area, 10 at the top of a window's content view, whatever the size of the
// view: the guide of a small one has a negative size. Not documented. Evidence: black-box observation on macOS 26.7.3 and
// 27.3 (tier 2), several windows and views. Test: tests/appkit-layout-controls-api.m
- (NSEdgeInsets) _marginsInsideSafeArea {
    return NSEdgeInsetsMake([[self window] contentView] == self ? 10 : 20, 20, 20, 20);
}

- (NSLayoutGuide *) layoutMarginsGuide {
    NSLayoutGuide *guide = NS_EXTRA(NSView, self)->_layoutMarginsGuide;
    NSLayoutGuide *safe = [self safeAreaLayoutGuide];
    NSEdgeInsets margins = [self _marginsInsideSafeArea];
    if (guide == nil) {
        guide = [[NSLayoutGuide alloc] init];
        [guide setIdentifier: @"NSViewLayoutMarginsGuide"];
        NS_EXTRA(NSView, self)->_layoutMarginsGuide = guide;
        [self addLayoutGuide: guide];
        if (DarlingLayoutCanConstrain(guide, self)) {
            NS_EXTRA(NSView, self)->_marginsTopConstraint =
                    [[[guide topAnchor] constraintEqualToAnchor: [safe topAnchor] constant: margins.top] retain];
            [NSLayoutConstraint activateConstraints: [NSArray arrayWithObjects:
                    NS_EXTRA(NSView, self)->_marginsTopConstraint,
                    [[guide leftAnchor] constraintEqualToAnchor: [safe leftAnchor] constant: margins.left],
                    [[safe rightAnchor] constraintEqualToAnchor: [guide rightAnchor] constant: margins.right],
                    [[safe bottomAnchor] constraintEqualToAnchor: [guide bottomAnchor] constant: margins.bottom], nil]];
        }
    }
    [self _updateLayoutMarginsGuide];
    return guide;
}

// A view that becomes the content view of a window, or ceases to be it, has another margin at the top.
- (void) _updateLayoutMarginsGuide {
    NSLayoutGuide *guide = NS_EXTRA(NSView, self)->_layoutMarginsGuide;
    if (guide == nil)
        return;
    NSEdgeInsets margins = [self _marginsInsideSafeArea];
    if (NS_EXTRA(NSView, self)->_marginsTopConstraint != nil)
        [NS_EXTRA(NSView, self)->_marginsTopConstraint setConstant: margins.top];
    else {
        NSRect frame = [[self safeAreaLayoutGuide] frame];
        frame.origin.x += margins.left;
        frame.origin.y += [self isFlipped] ? margins.top : margins.bottom;
        frame.size.width -= margins.left + margins.right;
        frame.size.height -= margins.top + margins.bottom;
        [(id <DarlingLayoutGuideItem>) guide _layoutSetFrame: frame];
    }
}

- (NSLayoutGuide *) safeAreaLayoutGuide {
    NSLayoutGuide *guide = NS_EXTRA(NSView, self)->_safeAreaGuide;
    if (guide == nil) {
        guide = [[[NSLayoutGuide alloc] init] autorelease];
        [guide setIdentifier: @"NSViewSafeAreaLayoutGuide"];
        [self _installSafeAreaGuide: guide];
    }
    // Without constraints no layout places the guide; its frame is relative to the view's origin.
    if (NS_EXTRA(NSView, self)->_safeAreaConstraints == nil) {
        // As the constraints do: inside the alignment rect, and negative when the insets are wider than it.
        NSEdgeInsets align = [self alignmentRectInsets], safe = [self safeAreaInsets];
        NSSize size = [self bounds].size;
        [(id <DarlingLayoutGuideItem>) guide _layoutSetFrame: NSMakeRect(align.left + safe.left,
                [self isFlipped] ? align.top + safe.top : align.bottom + safe.bottom,
                size.width - align.left - align.right - safe.left - safe.right,
                size.height - align.top - align.bottom - safe.top - safe.bottom)];
    }
    return guide;
}

// Inherited insets follow superview geometry, so no view is told when its own change; the callers compare.
- (BOOL) _updateSafeAreaConstants {
    BOOL changed = NO;
    NSArray *constraints = NS_EXTRA(NSView, self)->_safeAreaConstraints;
    if (constraints != nil) {
        NSEdgeInsets insets = [self safeAreaInsets];
        CGFloat constants[] = {insets.left, insets.top, insets.right, insets.bottom};
        for (NSUInteger i = 0; i < 4; i++) {
            NSLayoutConstraint *constraint = [constraints objectAtIndex: i];
            if ([constraint constant] != constants[i]) {
                [constraint setConstant: constants[i]];
                changed = YES;
            }
        }
    }
    return changed;
}

// Visits only the branches that have held a guide.
- (void) _updateSafeAreaConstantsBelow {
    NSArray *children = [_subviews copy];
    for (NSView *child in children) {
        if (NS_EXTRA(NSView, child)->_hasSafeAreaGuideInSubtree) {
            [child _updateSafeAreaConstants];
            [child _updateSafeAreaConstantsBelow];
        }
    }
    [children release];
}

@end

@implementation NSView (NSViewLayoutState)

- (BOOL) needsLayout {
    return NS_EXTRA(NSView, self)->_needsLayout;
}

static void ancestorsHaveLayout(NSView *self) {
    for (NSView *p = self->_superview; p != nil && !NS_EXTRA(NSView, p)->_hasDescendantNeedsLayout; p = p->_superview)
        NS_EXTRA(NSView, p)->_hasDescendantNeedsLayout = YES;
}

// Asks for the -layout of the view, which changes nothing that the constraints are solved from: the pass that calls it
// solves nothing for it. Test: tests/appkit-layout-passes-by-change.m
- (void) setNeedsLayout: (BOOL) flag {
    NS_EXTRA(NSView, self)->_needsLayout = flag;
    if (flag) {
        ancestorsHaveLayout(self);
        if (self != applyFrameNeedsLayoutView)
            [self->_window setViewsNeedDisplay: YES];
    }
}

- (BOOL) needsUpdateConstraints {
    return NS_EXTRA(NSView, self)->_needsUpdateConstraints;
}

- (void) setNeedsUpdateConstraints: (BOOL) flag {
    NS_EXTRA(NSView, self)->_needsUpdateConstraints = flag;
    NS_EXTRA(NSView, self)->_updateOnlyForIntrinsicSize = NO;
    if (flag) {
        NS_EXTRA(NSView, self)->_needsLayout = YES;
        ancestorsHaveLayout(self);
        // -updateConstraints may change what is solved, and tells of it then. Until it has run no pass or window fit is up to
        // date; both ask it before they decide.
        DarlingLayoutIntrinsicSizeInvalidated();
        [self->_window setViewsNeedDisplay: YES];
    }
}

// QUIRK: not in the public headers or documentation. Xcode 26 sends it to a view when it opens the New Project
// assistant (observed at run time). Black-box observation on macOS 27.3 (tier 2): the view's drawing gets rounded corners,
// its layer (also one it gets later) takes the radius and masks to its bounds, and -clipsToBounds answers YES then; a
// view without a layer keeps -clipsToBounds NO. macOS clips the subviews to the corners too; here only the view's own
// drawing and its layer are rounded.
// Test: tests/appkit-view-private-corner-radius.m
- (void) _setCornerRadius: (CGFloat) radius {
    objc_setAssociatedObject(self, &cornerRadiusKey, [NSNumber numberWithDouble: radius],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [_layer setCornerRadius: radius];
    if (radius > 0)
        [_layer setMasksToBounds: YES];
    [self setNeedsDisplay: YES];
}

// A change of this changes masksToBounds of the layer, and every new layer gets it.
// QUIRK: a change of masksToBounds changes this as well, but only when the layer is one that AppKit made; a layer from
// the program does not report back. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-view-clips-to-bounds-layer.m
- (BOOL) clipsToBounds {
    return [_layer isKindOfClass: [NSViewBackingLayer class]] ? [_layer masksToBounds]
                                                              : NS_EXTRA(NSView, self)->_clipsToBounds;
}

- (void) setClipsToBounds: (BOOL) flag {
    if (flag == [self clipsToBounds])
        return;
    NS_EXTRA(NSView, self)->_clipsToBounds = flag;
    [_layer setMasksToBounds: flag];
}

- (NSRect) preparedContentRect {
    return NS_EXTRA(NSView, self)->_hasPreparedContentRect ? NS_EXTRA(NSView, self)->_preparedContentRect : [self visibleRect];
}

- (void) setPreparedContentRect: (NSRect) rect {
    NS_EXTRA(NSView, self)->_preparedContentRect = rect;
    NS_EXTRA(NSView, self)->_hasPreparedContentRect = YES;
}

// -needsUpdateConstraints stays YES until a subclass calls super (macOS 26.7.3).
// Test: tests/appkit-view-update-constraints-flag.m
- (void) updateConstraints {
    NS_EXTRA(NSView, self)->_needsUpdateConstraints = NO;
    for (UpdatingView *u = updatingViews; u; u = u->outer)
        if (u->view == self)
            u->reachedNSView = YES;
}

- (void) updateConstraintsForSubtreeIfNeeded {
    // Constraint updates run from descendants toward their containing view.
    // An update callback can remove or reparent a sibling. Keep the snapshot
    // alive through callbacks, but only visit children still belonging here.
    NSArray *children = [_subviews copy];
    @try {
        for (NSView *child in children) {
            if ([child superview] == self)
                [child updateConstraintsForSubtreeIfNeeded];
        }
    } @finally {
        [children release];
    }
    // The flag is still set inside -updateConstraints, where a pass over the same view must not start it again.
    if (NS_EXTRA(NSView, self)->_needsUpdateConstraints && !isUpdatingConstraints(self)) {
        NS_EXTRA(NSView, self)->_updateOnlyForIntrinsicSize = NO;
        UpdatingView entry = {self, updatingViews, NO};
        updatingViews = &entry;
        @try {
            [self updateConstraints];
        } @finally {
            updatingViews = entry.outer;
            // A subclass that does not call super (macOS raises an exception) is not asked again without end.
            if (!entry.reachedNSView)
                NS_EXTRA(NSView, self)->_needsUpdateConstraints = NO;
        }
    }
    // Here, so that fitting and the window fit read current constants too.
    [self _updateSafeAreaConstants];
}

- (void) layout {
    NS_EXTRA(NSView, self)->_needsLayout = NO;
}

- (void) _layoutSubtreeAfterUpdatingConstraints {
    if (NS_EXTRA(NSView, self)->_needsLayout) {
        NSViewController *controller = [NS_EXTRA(NSView, self)->_viewController retain];
        @try {
            [controller viewWillLayout];
            [self layout];
            [controller viewDidLayout];
        } @finally {
            [controller release];
        }
    }
    NS_EXTRA(NSView, self)->_hasDescendantNeedsLayout = NO;
    NSArray *children = [_subviews copy];
    BOOL completed = NO;
    @try {
        for (NSView *child in children) {
            if ([child superview] == self)
                [child _layoutSubtreeAfterUpdatingConstraints];
        }
        completed = YES;
    } @finally {
        // An exception leaves views that were not reached. Test: tests/appkit-layout-wakeup.m
        if (!completed)
            NS_EXTRA(NSView, self)->_hasDescendantNeedsLayout = YES;
        [children release];
    }
}

// Whether a view of the subtree needs its constraints updated, after dropping the updates that the pass which began at
// generation `passStart` asked for by invalidating the intrinsic size of a view to what the pass had read from it:
// the update before that pass ran with this size, so it would only start the pass again (a host whose -layout
// invalidates its intrinsic size and whose -updateConstraints asks for a layout is one such loop).
- (BOOL) _subtreeNeedsUpdateConstraintsAfterPassAt: (uint64_t) passStart inPassOver: (NSView *) root {
    // The pass may have moved views, which changes what they inherit.
    BOOL needs = [self _updateSafeAreaConstants];
    // The check below calls into the application, which may change the subviews.
    NSArray *children = [_subviews copy];
    @try {
        for (NSView *child in children) {
            if ([child superview] == self && [child _subtreeNeedsUpdateConstraintsAfterPassAt: passStart inPassOver: root])
                needs = YES;
        }
    } @finally {
        [children release];
    }
    // The passes of a layout inside -updateConstraints cannot answer the update that is running.
    if (!NS_EXTRA(NSView, self)->_needsUpdateConstraints || isUpdatingConstraints(self))
        return needs;
    uint64_t invalidatedAt = NS_EXTRA(NSView, self)->_intrinsicInvalidatedAt;
    if (NS_EXTRA(NSView, self)->_updateOnlyForIntrinsicSize && invalidatedAt > passStart &&
        DarlingLayoutViewAnswersAsRead(self, root) && NS_EXTRA(NSView, self)->_intrinsicInvalidatedAt == invalidatedAt) {
        NS_EXTRA(NSView, self)->_needsUpdateConstraints = NO;
        NS_EXTRA(NSView, self)->_updateOnlyForIntrinsicSize = NO;
        return needs;
    }
    return YES;
}

- (BOOL) isHorizontalContentSizeConstraintActive {
    return !NS_EXTRA(NSView, self)->_horizontalContentSizeConstraintDisabled;
}

- (void) setHorizontalContentSizeConstraintActive: (BOOL) active {
    if (active == [self isHorizontalContentSizeConstraintActive])
        return;
    NS_EXTRA(NSView, self)->_horizontalContentSizeConstraintDisabled = !active;
    layoutInputsChanged(self);
}

- (BOOL) isVerticalContentSizeConstraintActive {
    return !NS_EXTRA(NSView, self)->_verticalContentSizeConstraintDisabled;
}

- (void) setVerticalContentSizeConstraintActive: (BOOL) active {
    if (active == [self isVerticalContentSizeConstraintActive])
        return;
    NS_EXTRA(NSView, self)->_verticalContentSizeConstraintDisabled = !active;
    layoutInputsChanged(self);
}

- (BOOL) hasAmbiguousLayout {
    return DarlingLayoutHasAmbiguity(self, nil);
}

- (void) exerciseAmbiguityInLayout {
    DarlingLayoutExerciseAmbiguity(self);
}

- (NSArray *) constraintsAffectingLayoutForOrientation: (NSLayoutConstraintOrientation) orientation {
    return DarlingLayoutAffectingConstraints(self, nil, orientation);
}

// A pass can invalidate constraints: a view's -layout may change what its intrinsic size depends on
// (a wrapping label setting its preferredMaxLayoutWidth from its new width is the usual case). The
// passes then repeat until nothing is invalidated, so the sizes that result from the last layout
// are applied. The count is bounded so that views that keep invalidating each other cannot hang.
//
// Nothing is done when nothing a pass reads (constraints, frames, intrinsic sizes, the view tree,
// the layout flags) changed since the last pass over this subtree, so display cycles of an idle
// window do not lay it out again.
// Whether a view of this thread is updating its constraints or being laid out; Example (#bybylang): def layingOut -> bool: phases > 0 or updating
+ (BOOL) _isLayingOut {
    return layoutPhaseDepth > 0 || updatingViews != NULL;
}

- (void) layoutSubtreeIfNeeded {
    BOOL selfOrDescendantNeedsLayout =
            NS_EXTRA(NSView, self)->_needsLayout || NS_EXTRA(NSView, self)->_hasDescendantNeedsLayout;
    if (DarlingLayoutLastGeneration(self, DarlingLayoutKindLayout) == DarlingLayoutGeneration() &&
        !selfOrDescendantNeedsLayout)
        return;
    uint64_t generation = 0;
    for (int pass = 0; pass < 10; ++pass) {
        // Finish the update phase for the whole subtree before laying out any view.
        [self updateConstraintsForSubtreeIfNeeded];
        selfOrDescendantNeedsLayout =
                NS_EXTRA(NSView, self)->_needsLayout || NS_EXTRA(NSView, self)->_hasDescendantNeedsLayout;
        if (pass == 0 && !selfOrDescendantNeedsLayout && !DarlingLayoutPassNeeded(self, DarlingLayoutKindLayout))
            return;
        // Changes made while the pass runs (by -layout, by observers of the new frames) are
        // laid out by the next one.
        generation = DarlingLayoutGeneration();
        // The -layout calls that are due need no solving when nothing changed that it reads.
        if (DarlingLayoutPassNeeded(self, DarlingLayoutKindLayout))
            DarlingLayoutSubtree(self);
        ++layoutPhaseDepth;
        @try {
            [self _layoutSubtreeAfterUpdatingConstraints];
        } @finally {
            --layoutPhaseDepth;
        }
        if (![self _subtreeNeedsUpdateConstraintsAfterPassAt: generation inPassOver: self])
            break;
    }
    DarlingLayoutSetLastGeneration(self, DarlingLayoutKindLayout, generation);
}

@end

@implementation NSView (NSViewLayoutAnchors)

static id anchorForView(NSView *view, Class anchorClass, NSLayoutAttribute attribute)
{
    return [[[anchorClass alloc] initWithItem: view attribute: attribute] autorelease];
}

- (NSLayoutDimension *) widthAnchor {
    return anchorForView(self, [NSLayoutDimension class], NSLayoutAttributeWidth);
}

- (NSLayoutDimension *) heightAnchor {
    return anchorForView(self, [NSLayoutDimension class], NSLayoutAttributeHeight);
}

- (NSLayoutXAxisAnchor *) leadingAnchor {
    return anchorForView(self, [NSLayoutXAxisAnchor class], NSLayoutAttributeLeading);
}

- (NSLayoutXAxisAnchor *) trailingAnchor {
    return anchorForView(self, [NSLayoutXAxisAnchor class], NSLayoutAttributeTrailing);
}

- (NSLayoutXAxisAnchor *) leftAnchor {
    return anchorForView(self, [NSLayoutXAxisAnchor class], NSLayoutAttributeLeft);
}

- (NSLayoutXAxisAnchor *) rightAnchor {
    return anchorForView(self, [NSLayoutXAxisAnchor class], NSLayoutAttributeRight);
}

- (NSLayoutXAxisAnchor *) centerXAnchor {
    return anchorForView(self, [NSLayoutXAxisAnchor class], NSLayoutAttributeCenterX);
}

- (NSLayoutYAxisAnchor *) topAnchor {
    return anchorForView(self, [NSLayoutYAxisAnchor class], NSLayoutAttributeTop);
}

- (NSLayoutYAxisAnchor *) bottomAnchor {
    return anchorForView(self, [NSLayoutYAxisAnchor class], NSLayoutAttributeBottom);
}

- (NSLayoutYAxisAnchor *) firstBaselineAnchor {
    return anchorForView(self, [NSLayoutYAxisAnchor class], NSLayoutAttributeFirstBaseline);
}

- (NSLayoutYAxisAnchor *) lastBaselineAnchor {
    return anchorForView(self, [NSLayoutYAxisAnchor class], NSLayoutAttributeLastBaseline);
}

- (NSLayoutYAxisAnchor *) centerYAnchor {
    return anchorForView(self, [NSLayoutYAxisAnchor class], NSLayoutAttributeCenterY);
}

@end

@implementation NSView (NSViewEffectiveAppearance)

+ (NSSet *) keyPathsForValuesAffectingEffectiveAppearance {
    return [NSSet setWithObject: @"appearance"];
}

- (NSAppearance *) effectiveAppearance {
    if (NS_EXTRA(NSView, self)->_appearance != nil)
        return NS_EXTRA(NSView, self)->_appearance;
    if (_superview != nil)
        return [_superview effectiveAppearance];
    if (_window != nil)
        return [_window effectiveAppearance];
    return [NSAppearance currentAppearance];
}

@end

// Private AppKit methods that SwiftUI calls on the views of its hosting view. They are not in the public header (the macOS
// SDK has none of them, and a framework that declares them itself, as OpenSwiftUI does, would see two declarations).
// -ignoreHitTest: a view that ignores hit testing is never the result of -hitTest:, but its subviews still are (SwiftUI
// sets it on the views that draw its content, so that mouse events go to the hosting view). -setFlipped: makes -isFlipped
// answer the flag, for a class that does not override it.
@implementation NSView (NSViewSwiftUISPI)

- (BOOL) ignoreHitTest {
    return NS_EXTRA(NSView, self)->_ignoresHitTest;
}

- (void) setIgnoreHitTest: (BOOL) ignore {
    NS_EXTRA(NSView, self)->_ignoresHitTest = ignore;
}

- (void) setFlipped: (BOOL) flipped {
    NS_EXTRA(NSView, self)->_hasFlippedOverride = YES;
    NS_EXTRA(NSView, self)->_flippedOverride = flipped;
}

// The sizes a hosted view is measured with (a method that is not in the public headers; type v40@0:8^{CGSize=dd}16^{CGSize=dd}24
// ^{CGSize=dd}32, observed on macOS 26.7.3, Mac OS X 10.14.4 has no such method). The ideal size is the intrinsic content size of
// each axis that has one and the fitting size of the others; a view that resists compression at priority 750 or more is not smaller
// than that, one that hugs its content at 750 or more is not larger, otherwise the minimum is 0 and the maximum unbounded
// (CGFLOAT_MAX). Observed on macOS 26.7.3 for views with fixed intrinsic sizes, a button, a label and a view without content
// (0 x 0). macOS crashes for a NULL out parameter; here each one is optional. Test: appkit-view-swiftui-spi.
- (void) measureMin: (NSSize *) min max: (NSSize *) max ideal: (NSSize *) ideal {
    NSSize fitting = [self fittingSize];
    NSSize intrinsic = [self intrinsicContentSize];
    NSSize base = NSMakeSize(intrinsic.width != NSViewNoIntrinsicMetric ? intrinsic.width : fitting.width,
                             intrinsic.height != NSViewNoIntrinsicMetric ? intrinsic.height : fitting.height);
    NSSize compression = NSMakeSize([self contentCompressionResistancePriorityForOrientation: NSLayoutConstraintOrientationHorizontal],
                                    [self contentCompressionResistancePriorityForOrientation: NSLayoutConstraintOrientationVertical]);
    NSSize hugging = NSMakeSize([self contentHuggingPriorityForOrientation: NSLayoutConstraintOrientationHorizontal],
                                [self contentHuggingPriorityForOrientation: NSLayoutConstraintOrientationVertical]);
    if (ideal != NULL)
        *ideal = base;
    if (min != NULL)
        *min = NSMakeSize(compression.width >= NSLayoutPriorityDefaultHigh ? base.width : 0,
                          compression.height >= NSLayoutPriorityDefaultHigh ? base.height : 0);
    if (max != NULL)
        *max = NSMakeSize(hugging.width >= NSLayoutPriorityDefaultHigh ? base.width : CGFLOAT_MAX,
                          hugging.height >= NSLayoutPriorityDefaultHigh ? base.height : CGFLOAT_MAX);
}

- (void) measureMin: (NSSize *) min max: (NSSize *) max ideal: (NSSize *) ideal stretchingPriority: (NSLayoutPriority) priority {
    [self measureMin: min max: max ideal: ideal];
}

#if __BLOCKS__
// A method that is not in the public headers (SwiftUI's hosting view registers one to learn when its geometry in the window changed).
// The token is retained by the caller; releasing it stops the callbacks. The set of changes that call the block, and the call at the
// start, are what macOS 26.7.3 does (see _NSViewGeometryObserver). Test: appkit-view-geometry-observer.
- (id) _observerForChangesInGeometryInWindow: (void (^)(NSView *)) block {
    return [[[_NSViewGeometryObserver alloc] initWithView: self block: block] autorelease];
}
#endif /* __BLOCKS__ */

// Methods that are not in the public headers (SwiftUI sets them on the views that render its display list).
// The frame transform is the transform of the view about its frame origin (see configureLayerFrameTransform). Only the layer of a
// layer-backed view shows it: a view without a layer is drawn, hit-tested and converted as if it had none.
// Test: appkit-view-frame-transform.
- (CGAffineTransform) frameTransform {
    return NS_EXTRA(NSView, self)->_hasFrameTransform ? NS_EXTRA(NSView, self)->_frameTransform : CGAffineTransformIdentity;
}

- (void) setFrameTransform: (CGAffineTransform) transform {
    BOOL had = NS_EXTRA(NSView, self)->_hasFrameTransform;

    NS_EXTRA(NSView, self)->_hasFrameTransform = !CGAffineTransformIsIdentity(transform);
    NS_EXTRA(NSView, self)->_frameTransform = transform;
    if (NS_EXTRA(NSView, self)->_hasFrameTransform || NS_EXTRA(NSView, self)->_frameRotation != 0)
        configureLayerFrameTransform(self);
    else if (had)
        [_layer setAffineTransform: CGAffineTransformIdentity];
}

// The view whose layer masks this view's layer: the layer shows only where the mask view's layer has content. The mask
// view is not a subview. A mask view that is in a view hierarchy is taken out of it first (its layer is the mask, so it
// would lose its own place in the layer tree): macOS 26.7.3 accepts such a view the same way (the old superview no longer has
// it among its subviews), and does not raise. macOS also makes the view the mask view's superview and gives it the window;
// this does not.
// Test: appkit-view-frame-transform.
- (NSView *) maskView {
    return NS_EXTRA(NSView, self)->_maskView;
}

- (void) setMaskView: (NSView *) view {
    NSView *old = NS_EXTRA(NSView, self)->_maskView;

    if (view == old)
        return;
    if (view == self)
        [NSException raise: NSInvalidArgumentException format: @"A view cannot be its own mask view"];
    if (view != nil && [[view window] contentView] == view)
        [NSException raise: NSInvalidArgumentException format: @"A mask view cannot be the content view of a window"];
    if ([view superview] != nil)
        [view removeFromSuperview];
    NS_EXTRA(NSView, self)->_maskView = [view retain];
    if (old != nil && [_layer mask] == [old layer])
        [_layer setMask: nil];
    [old release];
    configureLayerMask(self);
}

// Methods that are not in the public headers (the AppIntents glue that Apple Notes loads sends the getter to a view; without it
// the call is an unrecognized selector and the program aborts). Observed on macOS 26.1 (black-box probe P36): NSView and every
// subclass tried (plain, in a window, a window's content view, a custom subclass, NSTextView) respond to both methods and the
// getter returns nil for a view that was never given a provider; NSWindow, NSViewController, NSResponder and NSApplication
// respond to neither.
// GUESS: the setter retains the provider and the getter returns it unchanged afterwards; the probe never set one.
// Test: appkit-view-intelligence-provider.
- (id) _internalAppIntentsIntelligenceProvider {
    return NS_EXTRA(NSView, self)->_appIntentsIntelligenceProvider;
}

- (void) _setInternalAppIntentsIntelligenceProvider: (id) provider {
    id old = NS_EXTRA(NSView, self)->_appIntentsIntelligenceProvider;

    NS_EXTRA(NSView, self)->_appIntentsIntelligenceProvider = [provider retain];
    [old release];
}

- (NSWritingToolsCoordinator *) writingToolsCoordinator {
    return NS_EXTRA(NSView, self)->_writingToolsCoordinator;
}

// QUIRK: assigning a coordinator makes this view the coordinator's view, and nothing else changes: a view that
// had it keeps it, and a replaced or removed coordinator keeps its view. Not documented. Evidence: black-box
// observation on macOS 26.7.3 (tier 2). Test: tests/appkit-writing-tools-coordinator.m
- (void) setWritingToolsCoordinator: (NSWritingToolsCoordinator *) coordinator {
    [coordinator retain];
    NSWritingToolsCoordinator *old = NS_EXTRA(NSView, self)->_writingToolsCoordinator;
    NS_EXTRA(NSView, self)->_writingToolsCoordinator = coordinator;
    [coordinator _setView: self];
    [old release];
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSOcclusionDetectionViewDidBecomeOccludedNotification = @"NSOcclusionDetectionViewDidBecomeOccluded";
NSString *const NSOcclusionDetectionViewDidBecomeUnoccludedNotification = @"NSOcclusionDetectionViewDidBecomeUnoccluded";
NSString *const NSViewDidChangeBackingScaleNotification = @"NSViewDidChangeBackingScaleNotification";

@implementation NSView (NSViewInputDevices)

- (NSCandidateListTouchBarItem *) candidateListTouchBarItem {
    // A plain view has no text input candidates.
    return nil;
}

- (NSPressureConfiguration *) pressureConfiguration {
    return NS_EXTRA(NSView, self)->_pressureConfiguration;
}

- (void) setPressureConfiguration: (NSPressureConfiguration *) configuration {
    // The configuration is available to subclasses; the backend delivers no pressure sequences.
    [configuration retain];
    [NS_EXTRA(NSView, self)->_pressureConfiguration release];
    NS_EXTRA(NSView, self)->_pressureConfiguration = configuration;
}

@end
