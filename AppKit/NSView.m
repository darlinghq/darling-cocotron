/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2009-2010 Markus Hitter <mah@jump-ing.de>
                 2020 Lubos Dolezel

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
#import <AppKit/NSAppearance.h>
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSCursorRect.h>
#import <AppKit/NSDragging.h>
#import <AppKit/NSDraggingManager.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSPrintInfo.h>
#import <AppKit/NSPrintOperation.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSDocument.h>
#import <AppKit/NSTextInput.h>
#import <AppKit/NSTextInputClient.h>
#import <AppKit/NSTouch.h>
#import <AppKit/NSTrackingArea.h>
#import <AppKit/NSView.h>
#import <AppKit/NSViewBackingLayer.h>
#import <AppKit/NSWindow-Private.h>
#import <CoreGraphics/CGWindow.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Onyx2D/O2Context.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSStringDrawing.h>
#import "NSLayoutEngine.h"
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CATextLayer.h>
#import <QuartzCore/CATransaction.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSGestureRecognizer.h>
#import <AppKit/NSLayoutGuide.h>
#import <Foundation/NSLayoutAnchor.h>
#import <Foundation/NSLayoutConstraint.h>
#import <objc/runtime.h>
#import <limits.h>
#import <math.h>

@class IBMetricsTable;

@interface NSMenuItem (NSViewMenuLookup)
- (NSView *) view;
@end

static NSMenuItem *findMenuItemForViewInMenu(NSMenu *menu, NSView *view) {
    for (NSMenuItem *item in [menu itemArray]) {
        NSView *itemView = [item view];
        if (itemView != nil &&
            (view == itemView || [view isDescendantOf: itemView]))
            return item;

        NSMenuItem *found = findMenuItemForViewInMenu([item submenu], view);
        if (found != nil)
            return found;
    }

    return nil;
}

NSString *const NSViewFrameDidChangeNotification =
        @"NSViewFrameDidChangeNotification";
NSString *const NSViewBoundsDidChangeNotification =
        @"NSViewBoundsDidChangeNotification";
NSString *const NSViewFocusDidChangeNotification =
        @"NSViewFocusDidChangeNotification";
const NSNotificationName NSViewGlobalFrameDidChangeNotification =
        @"NSViewGlobalFrameDidChangeNotification";

const NSViewFullScreenModeOptionKey NSFullScreenModeApplicationPresentationOptions =
        @"NSFullScreenModeApplicationPresentationOptions";

@interface NSObject (NSView_pasteboardWriting)
- (NSArray *) writableTypesForPasteboard: (NSPasteboard *) pasteboard;
- (id) pasteboardPropertyListForType: (NSString *) type;
@end

@interface NSView (NSView_forward)
- (CGAffineTransform) transformFromWindow;
- (CGAffineTransform) transformToWindow;
- (CGAffineTransform) transformToLayer;
- (NSAppearance *)_appearanceForDrawing;
- (void)_displayRectIgnoringOpacity:(NSRect)rect;
- (void)_displayRectIgnoringOpacity:(NSRect)rect inContext:(NSGraphicsContext *)context;
- (void) _trackingAreasChanged;
@end

// Goes up whenever some view may need laying out.
static NSUInteger NSViewLayoutGeneration = 1;

@interface CALayer (HostView)
- (void) _setHostView: (id) view;
@end

@implementation NSView

@synthesize identifier = _identifier;
@synthesize translatesAutoresizingMaskIntoConstraints = _translatesAutoresizingMaskIntoConstraints;
@synthesize appearance = _appearance;

static BOOL NSViewLayersEnabled = YES;
static BOOL NSShowAllViews = NO;
static char NSViewWantsRestingTouchesKey;

+ (void) initialize {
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

+ (NSFocusRingType) defaultFocusRingType {
    return NSFocusRingTypeDefault;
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
        vFlags |= _autoresizingMask & 0x3f;
        vFlags |= _autoresizesSubviews ? 0x100 : 0;
        vFlags |= _isHidden ? 0x80000000 : 0;
        // TODO: there are almost certainly more vFlags

        [coder encodeInt: vFlags forKey: @"NSvFlags"];
        [coder encodeRect: _frame forKey: @"NSFrame"];
        [coder encodeRect: _bounds forKey: @"NSBounds"];
        [coder encodeInt: _tag forKey: @"NSTag"];
        // TODO: do we need to order the subviews here in back-to-front order ourselves?
        [coder encodeObject: _subviews forKey: @"NSSubviews"];
        [coder encodeObject: _window forKey: @"NSWindow"];
        [coder encodeObject: _superview forKey: @"NSSuperview"];
        [coder encodeObject: _nextKeyView forKey: @"NSNextKeyView"];
        [coder encodeObject: _shadow forKey: @"NSViewShadow"];
        [coder encodeObject: _compositingFilter
                     forKey: @"NSViewCompositeFilter"];
        [coder encodeObject: _backgroundFilters
                     forKey: @"NSViewBackgroundFilters"];
        [coder encodeObject: _animations forKey: @"NSViewAnimations"];
        [coder encodeBool: _canDrawConcurrently
                   forKey: @"NSViewCanDrawConcurrently"];
        [coder encodeBool: _wantsLayer forKey: @"NSViewIsLayerTreeHost"];
        [coder encodeInteger: _layerContentsRedrawPolicy
                      forKey: @"NSViewLayerContentsRedrawPolicy"];
        [coder encodeObject: _contentFilters forKey: @"NSViewContentFilters"];
    } else {
        [NSException raise: NSInvalidArchiveOperationException
                    format: @"TODO: support unkeyed encoding in NSView"];
    }
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    _translatesAutoresizingMaskIntoConstraints = YES;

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
        _postsNotificationOnFrameChange = YES;
        _postsNotificationOnBoundsChange = YES;
        _autoresizingMask = vFlags & 0x3F;
        if ([keyed containsValueForKey: @"NSvFlags"])
            _autoresizesSubviews = (vFlags & 0x100) ? YES : NO;
        // Despite the fact it appears _autoresizesSubviews is encoded in the
        // flags, it should always be ON
        // *** Do not turn off or base on the flags unless you have an
        // alternative for enabling it when it should be.
        _autoresizesSubviews = YES;
        _isHidden = (vFlags & 0x80000000) ? YES : NO;
        _tag = 0; // IB assigns a default tag id of 0 - which is different from
                  // the default in the docs.
        if ([keyed containsValueForKey: @"NSTag"])
            _tag = [keyed decodeIntForKey: @"NSTag"];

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
        [self setNextKeyView: [keyed decodeObjectForKey: @"NSNextKeyView"]];

        if ([keyed containsValueForKey: @"NSViewShadow"])
            [self setShadow: [keyed decodeObjectForKey: @"NSViewShadow"]];

        if ([keyed containsValueForKey: @"NSViewCompositeFilter"])
            [self setCompositingFilter:
                            [keyed decodeObjectForKey:
                                            @"NSViewCompositeFilter"]];

        if ([keyed containsValueForKey: @"NSViewBackgroundFilters"])
            [self setBackgroundFilters:
                            [keyed decodeObjectForKey:
                                            @"NSViewBackgroundFilters"]];

        if ([keyed containsValueForKey: @"NSViewAnimations"])
            [self setAnimations:
                            [keyed decodeObjectForKey: @"NSViewAnimations"]];

        [self setCanDrawConcurrently:
                        [keyed decodeBoolForKey: @"NSViewCanDrawConcurrently"]];

        _translatesAutoresizingMaskIntoConstraints =
                ![keyed decodeBoolForKey: @"NSDoNotTranslateAutoresizingMask"];
        // They are between this view and those in it, which are decoded by now.
        [self addConstraints: [keyed decodeObjectForKey: @"NSViewConstraints"]];
        // TODO: NSViewLayoutGuides, ...

        _needsDisplay = YES;
        _invalidRectCount = 0;
        _invalidRects = NULL;
        _trackingAreas = [[NSMutableArray alloc] init];
        [self setWantsLayer:
                        [keyed decodeBoolForKey: @"NSViewIsLayerTreeHost"]];

        _layerContentsRedrawPolicy =
                [keyed decodeIntegerForKey: @"NSViewLayerContentsRedrawPolicy"];

        _contentFilters =
                [[keyed decodeObjectForKey: @"NSViewContentFilters"] retain];
    } else {
        NSInteger version = [coder versionForClassName: @"NSView"];
        if (version == 0)
            [NSException raise: NSInvalidArgumentException
                        format: @"%@ can not initWithCoder:%@", [self class],
                                [coder class]];

        NSLog(@"NSView version is %ld\n", (long) version);

        union {
            _VFlags vf;
            uint32_t value;
        } vflags;

        vflags.value = 0;
        NSLog(@"NSView version is %ld\n", (long) version);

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

            vflags.vf.rotatedFromBase = (flags1 & 0x400) != 0;
            vflags.vf.rotatedOrScaledFromBase = vflags.vf.validGState =
                    (flags1 & 0x200) != 0;
            vflags.vf.autosizing = (flags2 & 0xFC00) >> 10;
            vflags.vf.autoresizeSubviews = (flags2 & 0x200) != 0;
            vflags.vf.wantsGState = (flags2 & 0x10) != 0;
        } else if (version <= 40) {
            NSUnarchiver *una = (NSUnarchiver *) coder;
            _frame = [coder decodeRect];
            _bounds = [coder decodeRect];

            _superview = [coder decodeObject];
            _window = [coder decodeObject];

            id dummy, frameMatrix;
            [coder decodeValuesOfObjCTypes: "@@@@", &_subviews, &dummy,
                                            &frameMatrix, &_draggedTypes];

            uint8_t flags1, flags2;
            flags1 = [una decodeByte];
            flags2 = [una decodeByte];

            union {
                _VFlags vf;
                uint32_t value;
            } vflags;

            vflags.value = 0;
            vflags.vf.rotatedFromBase = flags1 & 1;
            vflags.vf.rotatedOrScaledFromBase = flags2 & 1;

            uint8_t flags3, flags4, flags5;
            flags3 = [una decodeByte];
            flags4 = [una decodeByte];
            flags5 = [una decodeByte];
            [una decodeByte];

            vflags.vf.autosizing = flags3 & 0x3F;
            vflags.vf.autoresizeSubviews = flags4 & 1;
            vflags.vf.wantsGState = flags5 & 1;

            if (version >= 25) {
                [self setNextKeyView: [coder decodeObject]];
                [una decodeByte];
            }
        } else {
            int flags;
            [coder decodeValuesOfObjCTypes: "i", &flags];

            vflags.value = flags & 0xFFC00000;

            id drawMatrix, frameMatrix;

            float fx, fy, fw, fh;
            float bx, by, bw, bh;
            [coder decodeValuesOfObjCTypes: "@@@@ffffffff", &_subviews,
                                            &drawMatrix, &frameMatrix, &_draggedTypes,
                                            &fx, &fy, &fw, &fh, &bx, &by, &bw,
                                            &bh];

            // Discard for now
            [drawMatrix release];
            [frameMatrix release];

            _frame = NSMakeRect(fx, fy, fw, fh);
            _bounds = NSMakeRect(bx, by, bw, bh);

            _superview = [coder decodeObject];
            _window = [coder decodeObject];
            [self setNextKeyView: [coder decodeObject]];
            id dummy = [coder decodeObject];
        }

        _autoresizingMask = vflags.vf.autosizing;
        _autoresizesSubviews = vflags.vf.autoresizeSubviews;
    }

    return self;
}

- init {
    return [self initWithFrame: NSMakeRect(0, 0, 1, 1)];
}

- initWithFrame: (NSRect) frame {
    _frame = frame;
    _bounds.origin = NSMakePoint(0, 0);
    _bounds.size = frame.size;
    _window = nil;
    _menu = nil;
    _superview = nil;
    _subviews = [NSMutableArray new];
    _postsNotificationOnFrameChange = YES;
    _postsNotificationOnBoundsChange = YES;
    _autoresizesSubviews = YES;
    _autoresizingMask = NSViewNotSizable;
    _tag = -1; // according to the docs - loading from a nib gets a default of
               // 0.
    _needsDisplay = YES;
    _invalidRectCount = 0;
    _invalidRects = NULL;
    _trackingAreas = [[NSMutableArray alloc] init];

    _validTransforms = NO;
    _transformFromWindow = CGAffineTransformIdentity;
    _transformToWindow = CGAffineTransformIdentity;
    _transformToLayer = CGAffineTransformIdentity;

    // according to some Apple sample code ("Creating a Custom Metal View"),
    // it's valid for a subclass of NSView to set `wantsLayer` before invoking the superclass `initWithFrame:`.
    // thus, we might have a layer context already but with an incorrect frame.
    [_layerContext setFrame: _frame];

    _translatesAutoresizingMaskIntoConstraints = YES;

    return self;
}

- (void) dealloc {

    // Do this first?
    [self _unbindAllBindings];

    _window = nil;
    [_menu release];

    _superview = nil;
    [_subviews makeObjectsPerformSelector: @selector(_setSuperview:)
                               withObject: nil];

    [_subviews release];
    [_draggedTypes release];
    [_trackingAreas release];
    [_contentFilters release];
    [_backgroundFilters release];
    [_inputContext release];

    if (_invalidRects != NULL)
        NSZoneFree(NULL, _invalidRects);

    if (_rectsBeingRedrawn != NULL) {
        NSZoneFree(NULL, _rectsBeingRedrawn);
    }
    if ([_layer isKindOfClass: [NSViewBackingLayer class]])
        [(NSViewBackingLayer *) _layer _setOwningView: nil];
    [self _disownLayer];
    if ([_layer delegate] == (id) self)
        [_layer setDelegate: nil];
    [_layer release];

    [_layerContext invalidate];
    [_layerContext release];

    [_identifier release];

    [_constraints release];
    [_layoutGuides release];
    [_gestureRecognizers makeObjectsPerformSelector: @selector(_setView:)
                                         withObject: nil];
    [_gestureRecognizers release];
    [_leadingAnchor release];
    [_trailingAnchor release];
    [_leftAnchor release];
    [_rightAnchor release];
    [_topAnchor release];
    [_bottomAnchor release];
    [_centerXAnchor release];
    [_centerYAnchor release];
    [_firstBaselineAnchor release];
    [_widthAnchor release];
    [_heightAnchor release];

    [super dealloc];
}

static void invalidateTransform(NSView *self) {
    self->_validTransforms = NO;
    self->_validTrackingAreas = NO;

    for (NSView *check in self->_subviews)
        invalidateTransform(check);
}

static CGAffineTransform concatViewTransform(CGAffineTransform result,
                                             NSView *view, NSView *superview,
                                             BOOL doFrame, BOOL flip)
{
    NSRect bounds = [view bounds];
    NSRect frame = [view frame];

    if (doFrame) {
        result = CGAffineTransformTranslate(result, frame.origin.x,
                                            frame.origin.y);
        if ([view frameRotation] != 0.0)
            result = CGAffineTransformRotate(
                    result, [view frameRotation] * 0.017453292519943295769);
    }

    // Apply bounds scaling to fit in the frame
    // (an empty side has no scale, and a transform with one can't be inverted)
    CGFloat scaleX = 1, scaleY = 1;
    if (NSWidth(frame) != 0 && NSWidth(bounds) != 0)
        scaleX = NSWidth(frame) / NSWidth(bounds);
    if (NSHeight(frame) != 0 && NSHeight(bounds) != 0)
        scaleY = NSHeight(frame) / NSHeight(bounds);
    CGAffineTransform scale = CGAffineTransformMakeScale(scaleX, scaleY);
    result = CGAffineTransformConcat(scale, result);

    if ([view boundsRotation] != 0.0)
        result = CGAffineTransformRotate(
                result, [view boundsRotation] * 0.017453292519943295769);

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

    result = concatViewTransform(result, self, superview, doFrame, flip);

    return result;
}

- (CGAffineTransform) createTransformToLayer {
    CGAffineTransform result = CGAffineTransformIdentity;
    NSRect bounds = [self bounds];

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

static inline void configureLayerGeometry(NSView *self) {
    CALayer *layer = self->_layer;

    if (layer == nil)
        return;

    [CATransaction begin];
    [CATransaction setDisableActions: YES];

    [layer setAnchorPoint: CGPointMake(0, 0)];

    if ([layer superlayer] == nil)
        [layer setPosition: CGPointMake(0, 0)];
    else
        [layer setPosition: self->_frame.origin];

    [layer setBounds: self->_bounds];
    [CATransaction commit];
}

static inline void buildTransformsIfNeeded(NSView *self) {
    if (!self->_validTransforms) {
        self->_transformToWindow = [self createTransformToWindow];
        self->_transformFromWindow =
                CGAffineTransformInvert(self->_transformToWindow);
        self->_transformToLayer = [self createTransformToLayer];
        self->_validTransforms = YES;

        self->_visibleRect = [self calculateVisibleRect];
        configureLayerGeometry(self);
    }
}

- (CGAffineTransform) transformFromWindow {
    buildTransformsIfNeeded(self);

    return _transformFromWindow;
}

- (CGAffineTransform) transformToWindow {
    buildTransformsIfNeeded(self);

    return _transformToWindow;
}

- (CGAffineTransform) transformToLayer {
    buildTransformsIfNeeded(self);

    return _transformToLayer;
}

- (NSRect) frame {
    return _frame;
}

- (CGFloat) frameRotation {
    return _frameRotation;
}

- (CGFloat) frameCenterRotation {
    // This coordinate system has no independent layer-anchor rotation.
    return 0.0;
}

- (NSRect) bounds {
    return _bounds;
}

- (CGFloat) boundsRotation {
    return _boundsRotation;
}

- (BOOL) isRotatedFromBase {
    CGAffineTransform transform = [self transformToWindow];
    return fabs(atan2(transform.b, transform.a)) > 1.0e-6;
}

- (BOOL) isRotatedOrScaledFromBase {
    CGAffineTransform transform = [self transformToWindow];
    CGFloat xScale = hypot(transform.a, transform.b);
    CGFloat yScale = hypot(transform.c, transform.d);

    return [self isRotatedFromBase] || fabs(xScale - 1.0) > 1.0e-6 ||
           fabs(yScale - 1.0) > 1.0e-6;
}

- (void) translateOriginToPoint: (NSPoint) point {
    [self setBoundsOrigin: point];
}

- (void) rotateByAngle: (CGFloat) angle {
    [self setBoundsRotation: [self boundsRotation] + angle];
}

- (BOOL) postsFrameChangedNotifications {
    return _postsNotificationOnFrameChange;
}

- (BOOL) postsBoundsChangedNotifications {
    return _postsNotificationOnBoundsChange;
}

- (void) scaleUnitSquareToSize: (NSSize) size {
    if (size.width == 0.0 || size.height == 0.0)
        return;

    NSSize boundsSize = [self bounds].size;
    [self setBoundsSize: NSMakeSize(boundsSize.width / size.width,
                                    boundsSize.height / size.height)];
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
    if (view == nil)
        return nil;

    for (NSView *ancestor = self; ancestor != nil;
         ancestor = [ancestor superview]) {
        if ([view isDescendantOf: ancestor])
            return ancestor;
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
    return toRect;
}

- (NSArray *) subviews {
    return _subviews;
}

- (BOOL) autoresizesSubviews {
    return _autoresizesSubviews;
}

- (NSAutoresizingMaskOptions) autoresizingMask {
    return _autoresizingMask;
}

- (NSFocusRingType) focusRingType {
    return _focusRingType;
}

- (NSInteger) tag {
    return _tag;
}

- (BOOL) isFlipped {
    return NO;
}

- (BOOL) isOpaque {
    return NO;
}

// The value round-trips; there is no layer compositing to apply it with, so drawing
// is not faded.
- (CGFloat) alphaValue {
    return _alphaValueIsSet ? _alphaValue : 1.0;
}

- (void) setAlphaValue: (CGFloat) alpha {
    if (alpha < 0.0)
        alpha = 0.0;
    else if (alpha > 1.0)
        alpha = 1.0;
    if (_alphaValueIsSet && _alphaValue == alpha)
        return;
    _alphaValue = alpha;
    _alphaValueIsSet = YES;
    [self setNeedsDisplay: YES];
}

- (int) gState {
    return 0;
}

- (NSRect) visibleRect {
    buildTransformsIfNeeded(self);

    return _visibleRect;
}

- (BOOL) wantsDefaultClipping {
    return YES;
}

- (NSBitmapImageRep *) bitmapImageRepForCachingDisplayInRect: (NSRect) rect {
    CGFloat width = ceil(NSWidth(rect));
    CGFloat height = ceil(NSHeight(rect));

    if (width <= 0.0 || height <= 0.0 || width > INT_MAX ||
        height > INT_MAX)
        return nil;

    return [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: (int) width
                          pixelsHigh: (int) height
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace
                         bytesPerRow: 0
                        bitsPerPixel: 32] autorelease];
}

- (void) cacheDisplayInRect: (NSRect) rect
           toBitmapImageRep: (NSBitmapImageRep *) imageRep
{
    if (imageRep == nil || NSIsEmptyRect(rect))
        return;

    NSGraphicsContext *context =
            [NSGraphicsContext graphicsContextWithBitmapImageRep: imageRep];

    NSRect previousCacheRect = _cacheDisplayRect;
    BOOL previousCacheState = _cacheDisplayInProgress;
    NSView *previousViewBeingPrinted = viewBeingPrinted;
    _cacheDisplayRect = rect;
    _cacheDisplayInProgress = YES;
    viewBeingPrinted = self;

    [self displayRectIgnoringOpacity: rect inContext: context];

    viewBeingPrinted = previousViewBeingPrinted;
    _cacheDisplayRect = previousCacheRect;
    _cacheDisplayInProgress = previousCacheState;
}

- (BOOL) isHidden {
    return _isHidden;
}

- (BOOL) isHiddenOrHasHiddenAncestor {
    return _isHidden || [_superview isHiddenOrHasHiddenAncestor];
}

- (void) setHidden: (BOOL) flag {
    flag = flag ? YES : NO;

    if (_isHidden != flag) {
        invalidateTransform(self);
        if ((_isHidden = flag)) {
            id view = [_window firstResponder];

            if ([view isKindOfClass: [NSView class]])
                for (; view; view = [view superview]) {
                    if (self == view) {
                        [_window makeFirstResponder: [self nextValidKeyView]];
                        break;
                    }
                }
        }

        [[self superview] setNeedsDisplay: YES];

        if (_isHidden)
            [self viewDidHide];
        else
            [self viewDidUnhide];
    }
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
    return _nextKeyView;
}

- (NSView *) nextValidKeyView {
    NSView *result = [self nextKeyView];

    while (result != nil && ![result canBecomeKeyView]) {
        // prevent an infinite loop
        if (result == self)
            return nil;

        result = [result nextKeyView];
    }

    return result;
}

- (NSView *) previousKeyView {
    return _previousKeyView;
}

- (NSView *) previousValidKeyView {
    NSView *result = [self previousKeyView];

    while (result != nil && ![result canBecomeKeyView]) {
        // prevent an infinite loop
        if (result == self)
            return nil;
        result = [result previousKeyView];
    }

    return result;
}

- (NSMenu *) menu {
    return _menu;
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
    NSMenu *menu = [self menu];
    NSMenuItem *item = findMenuItemForViewInMenu(menu, self);
    if (item != nil)
        return item;

    menu = [[NSApplication sharedApplication] mainMenu];
    return findMenuItemForViewInMenu(menu, self);
}

- (NSString *) toolTip {
    NSUInteger i, count = [_trackingAreas count];
    NSString *toolTip = nil;

    // In case there's more than one ToolTip the behavior
    // is undocumented. Return the first one.
    for (i = 0; i < count; i++) {
        NSTrackingArea *area = [_trackingAreas objectAtIndex: i];

        if ([area _isToolTip] == YES) {
            toolTip = [area owner];
            break;
        }
    }

    return toolTip;
}

- viewWithTag: (NSInteger) tag {
    int i, count = [_subviews count];

    if (_tag == tag)
        return self;

    for (i = 0; i < count; i++) {
        NSView *view = [[_subviews objectAtIndex: i] viewWithTag: tag];

        if (view != nil)
            return view;
    }

    return nil;
}

- (NSView *) hitTest: (NSPoint) point {
    if (_isHidden) {
        return nil;
    }

    point = [self convertPoint: point fromView: [self superview]];

    if (NSMouseInRect(point, [self visibleRect], [self isFlipped]) == NO) {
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
    return self;
}

- (NSPoint) convertPoint: (NSPoint) point fromView: (NSView *) viewOrNil {
    NSView *fromView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform toWindow = [fromView transformToWindow];
    CGAffineTransform fromWindow = [self transformFromWindow];

    return CGPointApplyAffineTransform(
            CGPointApplyAffineTransform(point, toWindow), fromWindow);
}

- (NSPoint) convertPoint: (NSPoint) point toView: (NSView *) viewOrNil {
    NSView *toView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform toWindow = [self transformToWindow];
    CGAffineTransform fromWindow = [toView transformFromWindow];

    return CGPointApplyAffineTransform(
            CGPointApplyAffineTransform(point, toWindow), fromWindow);
}

// Going between flipped and other views turns no size around.
static NSSize NSViewPositiveSize(NSSize size) {
    return NSMakeSize(fabs(size.width), fabs(size.height));
}

- (NSSize) convertSize: (NSSize) size fromView: (NSView *) viewOrNil {
    NSView *fromView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform toWindow = [fromView transformToWindow];
    CGAffineTransform fromWindow = [self transformFromWindow];

    return NSViewPositiveSize(CGSizeApplyAffineTransform(
            CGSizeApplyAffineTransform(size, toWindow), fromWindow));
}

- (NSSize) convertSize: (NSSize) size toView: (NSView *) viewOrNil {
    NSView *toView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform toWindow = [self transformToWindow];
    CGAffineTransform fromWindow = [toView transformFromWindow];

    return NSViewPositiveSize(CGSizeApplyAffineTransform(
            CGSizeApplyAffineTransform(size, toWindow), fromWindow));
}

- (NSRect) convertRect: (NSRect) rect fromView: (NSView *) viewOrNil {
    NSView *fromView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform toWindow = [fromView transformToWindow];
    CGAffineTransform fromWindow = [self transformFromWindow];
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
    CGAffineTransform fromWindow = [toView transformFromWindow];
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

// Subclasses follow changes by overriding the setters of the origin and the
// size, so this goes through them.
- (void) setFrame: (NSRect) frame {
    if (!NSEqualPoints(_frame.origin, frame.origin))
        [self setFrameOrigin: frame.origin];
    if (!NSEqualSizes(_frame.size, frame.size))
        [self setFrameSize: frame.size];
}

- (void) _setFrame: (NSRect) frame {
    // Cocoa does not post the notification if the frames are equal
    // Possible that resizeSubviewsWithOldSize is not called if the sizes are
    // equal
    if (NSEqualRects(_frame, frame))
        return;

    NSSize oldSize = _bounds.size;

    if (_bounds.size.width == 0 || _bounds.size.height == 0 ||
        _frame.size.width == 0 || _frame.size.height == 0 ||
        (_frameRotation == 0 && NSEqualSizes(_bounds.size, _frame.size))) {
        // The bounds are not scaled (or there is no telling how): they have the
        // size of the frame.
        _bounds.size = frame.size;
    } else {
        // Get the bounds->frame transform
        CGAffineTransform transform = concatViewTransform(
                CGAffineTransformIdentity, self, nil, YES, NO);
        // ... and invert it so we can get the new bounds size from the new
        // frame size
        transform = CGAffineTransformInvert(transform);

        _bounds.size = CGSizeApplyAffineTransform(frame.size, transform);
    }
    if (!NSEqualSizes(_frame.size, frame.size))
        [self setNeedsLayout: YES];
    _frame = frame;

    [_window invalidateCursorRectsForView: self]; // this also invalidates
                                                  // tracking areas

    if (_autoresizesSubviews) {
        [self resizeSubviewsWithOldSize: oldSize];
    }

    NSRect layerFrame = _frame;

    if (_superview != nil)
        layerFrame = [_superview convertRect: layerFrame toView: nil];

    [_layerContext setFrame: layerFrame];

    invalidateTransform(self);

    if (_postsNotificationOnFrameChange)
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSViewFrameDidChangeNotification
                              object: self];
}

- (void) setFrameSize: (NSSize) size {
    NSRect frame = _frame;

    frame.size = size;
    [self _setFrame: frame];
}

- (void) setFrameOrigin: (NSPoint) origin {
    NSRect frame = _frame;

    frame.origin = origin;
    [self _setFrame: frame];
}

- (void) setFrameRotation: (CGFloat) angle {
    if (_frameRotation == angle)
        return;

    _frameRotation = angle;
    invalidateTransform(self);
    [_window invalidateCursorRectsForView: self];

    if (_postsNotificationOnFrameChange)
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSViewFrameDidChangeNotification
                              object: self];
}

- (void) setFrameCenterRotation: (CGFloat) angle {
    (void) angle;
}

- (void) setBounds: (NSRect) bounds {
    if (!NSEqualRects(bounds, _bounds)) {
        _bounds = bounds;
        invalidateTransform(self);

        [_window invalidateCursorRectsForView: self]; // this also invalidates
                                                      // tracking areas

        if (_postsNotificationOnBoundsChange)
            [[NSNotificationCenter defaultCenter]
                    postNotificationName: NSViewBoundsDidChangeNotification
                                  object: self];
    }
}

- (void) setBoundsSize: (NSSize) size {
    NSRect bounds = [self bounds];

    bounds.size = size;

    [self setBounds: bounds];
}

- (void) setBoundsOrigin: (NSPoint) origin {
    NSRect bounds = [self bounds];

    bounds.origin = origin;

    [self setBounds: bounds];
}

- (void) setBoundsRotation: (CGFloat) angle {
    if (_boundsRotation == angle)
        return;

    _boundsRotation = angle;
    invalidateTransform(self);
    [_window invalidateCursorRectsForView: self];

    if (_postsNotificationOnBoundsChange)
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSViewBoundsDidChangeNotification
                              object: self];
}

- (void) setPostsFrameChangedNotifications: (BOOL) flag {
    _postsNotificationOnFrameChange = flag;
}

- (void) setPostsBoundsChangedNotifications: (BOOL) flag {
    _postsNotificationOnBoundsChange = flag;
}

- (void) _setWindow: (NSWindow *) window {
    if (_window != window) {
        BOOL windowRecalulatesKeyViewLoop =
                [window autorecalculatesKeyViewLoop];
        if (windowRecalulatesKeyViewLoop)
            [self setNextKeyView: nil];

        [self viewWillMoveToWindow: window];

        _window = window;

        if (_layerContext) {
            [_layerContext setSubwindow: [_window _createSubWindowWithFrame: [self frame]]];
        }

        [_subviews makeObjectsPerformSelector: _cmd withObject: window];
        _validTrackingAreas = NO;
        [_window invalidateCursorRectsForView: self]; // this also invalidates
                                                      // tracking areas

        if (windowRecalulatesKeyViewLoop)
            [_window recalculateKeyViewLoop];

        [self viewDidMoveToWindow];
    }
}

- (void) _setSuperview: superview {
    _superview = superview;

    [_window invalidateCursorRectsForView: self]; // this also invalidates
                                                  // tracking areas

    [self setNextResponder: superview];
}

- (void) _insertSubview: (NSView *) view atIndex: (NSInteger) index {

    [view retain];
    if ([view superview] == self)
        [_subviews removeObjectIdenticalTo: view];
    else {
        [view removeFromSuperview];

        // As in AppKit, the superview is set before the view moves to the
        // window, so -viewDidMoveToWindow sees both (Xcode's view
        // controllers assert that an installed view has a superview).
        [view viewWillMoveToSuperview: self];
        [view _setSuperview: self];
        [view _setWindow: _window];
    }

    if (index == NSNotFound)
        [_subviews addObject: view];
    else
        [_subviews insertObject: view atIndex: index];
    [view release];

    invalidateTransform(view);

    [self setNeedsDisplayInRect: [view frame]];

    [view viewDidMoveToSuperview];
    [self didAddSubview: view];

    if (_wantsLayer)
        [view setWantsLayer: YES];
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
    NSUInteger index = [_subviews indexOfObjectIdenticalTo: oldView];

    [oldView retain];
    [oldView removeFromSuperview];
    [self _insertSubview: newView atIndex: index];
    [oldView release];
}

- (void) setSubviews: (NSArray *) array {
    // This method marks as needing display per doc.s

    while ([_subviews count])
        [[_subviews lastObject] removeFromSuperview];

    for (NSView *view in array) {
        [self addSubview: view];
        [view setNeedsDisplay: YES];
    }
}

- (void) sortSubviewsUsingFunction:
                 (NSComparisonResult (*)(id, id, void *)) compareFunction
                           context: (void *) context
{
    [_subviews sortUsingFunction: compareFunction context: context];
}

- (void) didAddSubview: (NSView *) subview {
    (void) subview;
}

- (void) willRemoveSubview: (NSView *) subview {
    (void) subview;
}

- (void) setAutoresizesSubviews: (BOOL) flag {
    _autoresizesSubviews = flag;
}

- (void) setAutoresizingMask: (NSAutoresizingMaskOptions) mask {
    _autoresizingMask = mask;
}

- (void) setFocusRingType: (NSFocusRingType) value {
    _focusRingType = value;
    [self setNeedsDisplay: YES];
}

- (void) setTag: (NSInteger) tag {
    _tag = tag;
}

- (void) _setPreviousKeyView: (NSView *) previous {
    _previousKeyView = previous;
}

- (void) setNextKeyView: (NSView *) next {
    if (next)
        [next _setPreviousKeyView: self];
    else
        [_nextKeyView _setPreviousKeyView: nil];

    _nextKeyView = next;
}

- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    (void) event;
    return NO;
}

- (BOOL) acceptsTouchEvents {
    return (_allowedTouchTypes & NSTouchTypeMaskIndirect) != 0;
}

- (void) setAcceptsTouchEvents: (BOOL) accepts {
    if (accepts)
        _allowedTouchTypes |= NSTouchTypeMaskIndirect;
    else
        _allowedTouchTypes &= ~NSTouchTypeMaskIndirect;
}

- (BOOL) wantsRestingTouches {
    return [objc_getAssociatedObject(self, &NSViewWantsRestingTouchesKey)
            boolValue];
}

- (void) setWantsRestingTouches: (BOOL) wants {
    objc_setAssociatedObject(self, &NSViewWantsRestingTouchesKey,
                             [NSNumber numberWithBool: wants],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
    [_trackingAreas addObject: area];
    [area release];

    [self _trackingAreasChanged];

    return area;
}

- (void) removeToolTip: (NSToolTipTag) tag {
    [self removeTrackingArea: tag];
}

- (void) removeAllToolTips {
    NSInteger count = [_trackingAreas count];

    while (--count >= 0) {
        if ([[_trackingAreas objectAtIndex: count] _isToolTip] == YES)
            [_trackingAreas removeObjectAtIndex: count];
    }

    [self _trackingAreasChanged];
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
    [_trackingAreas addObject: area];
    [area release];
    [cursorRect release];

    [self _trackingAreasChanged];
}

- (void) removeCursorRect: (NSRect) rect cursor: (NSCursor *) cursor {
    NSInteger count = [_trackingAreas count];

    while (--count >= 0) {
        NSTrackingArea *area = [_trackingAreas objectAtIndex: count];
        NSObject *candidate = [area owner];

        if ([area _isLegacy] == YES &&
            [candidate isKindOfClass: [NSCursorRect class]] == YES &&
            [(NSCursorRect *) candidate cursor] == cursor) {
            [_trackingAreas removeObjectAtIndex: count];
            break;
        }
    }

    [self _trackingAreasChanged];
}

- (void) discardCursorRects {
    NSInteger count = [_trackingAreas count];

    while (--count >= 0) {
        NSTrackingArea *area = [_trackingAreas objectAtIndex: count];

        if ([area _isLegacy] == YES &&
            ([area options] & NSTrackingCursorUpdate)) {
            [_trackingAreas removeObjectAtIndex: count];
        }
    }

    [[self subviews] makeObjectsPerformSelector: _cmd];

    [self _trackingAreasChanged];
}

- (void) resetCursorRects {
    // do nothing
}

- (void) _collectTrackingAreasForWindowInto: (NSMutableArray *) collector {
    if (_isHidden == NO) {
        NSUInteger i, count;

        if (!_validTrackingAreas) {
            /* We don't clear the tracking areas, they are managed by the view
             * with add/remove
             */
            [self updateTrackingAreas];
            _validTrackingAreas = YES;
        }

        count = [_trackingAreas count];
        for (i = 0; i < count; i++) {
            NSTrackingArea *area = [_trackingAreas objectAtIndex: i];
            NSRect rectOfInterest;

            rectOfInterest = NSIntersectionRect([area rect], [self bounds]);

            if (rectOfInterest.size.width > 0. &&
                rectOfInterest.size.height > 0.) {
                [area _setView: self];

                [area _setRectInWindow: [self convertRect: rectOfInterest
                                                   toView: nil]];

                [collector addObject: [_trackingAreas objectAtIndex: i]];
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

- (NSArray *) trackingAreas {
    return _trackingAreas;
}

- (void) _trackingAreasChanged {
    [[self window] _invalidateTrackingAreas];
}

- (void) addTrackingArea: (NSTrackingArea *) trackingArea {
    [_trackingAreas addObject: trackingArea];
    [self _trackingAreasChanged];
}

- (void) removeTrackingArea: (NSTrackingArea *) trackingArea {
    [_trackingAreas removeObjectIdenticalTo: trackingArea];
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
    [_trackingAreas addObject: area];
    [area release];

    [self _trackingAreasChanged];

    return area;
}

- (void) removeTrackingRect: (NSTrackingRectTag) tag {
    [self removeTrackingArea: tag];
}

- (NSTextInputContext *) inputContext {
    if (![self conformsToProtocol: @protocol(NSTextInputClient)])
        return nil;

    if (_inputContext == nil)
        _inputContext = [[NSTextInputContext alloc] initWithClient:
                                                        (id<NSTextInputClient>) self];
    return _inputContext;
}

- (void) registerForDraggedTypes: (NSArray *) types {
    types = [types copy];
    [_draggedTypes release];
    _draggedTypes = types;
}

- (void) unregisterDraggedTypes {
    [_draggedTypes release];
    _draggedTypes = nil;
}

- (NSArray *) registeredDraggedTypes {
    return _draggedTypes;
}

- (void) _deepResignFirstResponder {
    if ([_window firstResponder] == self)
        [_window makeFirstResponder: nil];

    [[self subviews] makeObjectsPerformSelector: _cmd];
}

- (void) removeFromSuperview {
    [_superview setNeedsDisplayInRect: [self frame]];
    [self removeFromSuperviewWithoutNeedingDisplay];
}

- (void) _removeViewWithoutDisplay: (NSView *) view {
    [_subviews removeObjectIdenticalTo: view];
}

- (void) removeFromSuperviewWithoutNeedingDisplay {
    NSView *removeFrom = _superview;
    NSWindow *window = [self window];

    if (removeFrom == nil) {
        [self _deepResignFirstResponder];
        [self _setWindow: nil];
        [window _invalidateTrackingAreas];
        return;
    }

    // The same notifications, in the same order, as when the view was added;
    // keep the view alive until they have been sent.
    [self retain];
    [removeFrom willRemoveSubview: self];
    [self viewWillMoveToSuperview: nil];
    [self _deepResignFirstResponder];
    [self _setSuperview: nil];
    [self _setWindow: nil];

    [removeFrom _removeViewWithoutDisplay: self];
    [self viewDidMoveToSuperview];
    [self release];
    [window _invalidateTrackingAreas];
}

- (void) viewWillMoveToSuperview: (NSView *) view {
    // Intentionally empty.
}

- (void) viewDidMoveToSuperview {
    // Intentionally empty.
}

- (void) viewWillMoveToWindow: (NSWindow *) window {
    // Intentionally empty.
}

- (void) viewDidMoveToWindow {
    // Default implementation does nothing
}

- (BOOL) shouldDelayWindowOrderingForEvent: (NSEvent *) event {
    (void) event;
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

    if (_autoresizingMask & NSViewMinXMargin) {
        if (_autoresizingMask & NSViewWidthSizable) {
            if (_autoresizingMask & NSViewMaxXMargin) {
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
        } else if (_autoresizingMask & NSViewMaxXMargin) {
            frame.origin.x += ((superFrame.size.width - oldSize.width) / 2);
            originChanged = YES;
        } else {
            frame.origin.x += superFrame.size.width - oldSize.width;
            originChanged = YES;
        }
    } else if (_autoresizingMask & NSViewWidthSizable) {
        if (_autoresizingMask & NSViewMaxXMargin)
            frame.size.width += ((superFrame.size.width - oldSize.width) / 2);
        else
            frame.size.width += superFrame.size.width - oldSize.width;
        sizeChanged = YES;
    } else if (_autoresizingMask & NSViewMaxXMargin) {
        // don't move or resize
    }

    if (_autoresizingMask & NSViewMinYMargin) {
        if (_autoresizingMask & NSViewHeightSizable) {
            if (_autoresizingMask & NSViewMaxYMargin) {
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
        } else if (_autoresizingMask & NSViewMaxYMargin) {
            frame.origin.y += ((superFrame.size.height - oldSize.height) / 2);
            originChanged = YES;
        } else {
            frame.origin.y += superFrame.size.height - oldSize.height;
            originChanged = YES;
        }
    } else if (_autoresizingMask & NSViewHeightSizable) {
        if (_autoresizingMask & NSViewMaxYMargin)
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
    return _inLiveResize;
}

- (BOOL) preservesContentDuringLiveResize {
    // NSView does not preserve content unless a subclass opts in.
    return NO;
}

- (NSRect) rectPreservedDuringLiveResize {
    return NSZeroRect;
}

- (void) viewWillStartLiveResize {
    _inLiveResize = YES;
    [_subviews makeObjectsPerformSelector: _cmd];
}

- (void) viewDidEndLiveResize {
    _inLiveResize = NO;
    [_subviews makeObjectsPerformSelector: _cmd];
}

- (BOOL) enterFullScreenMode: (NSScreen *) screen
                 withOptions: (NSDictionary *) options
{
    (void) screen;
    (void) options;
    return NO;
}

- (BOOL) isInFullScreenMode {
    // dont issue warning
    return NO;
}

- (void) exitFullScreenModeWithOptions: (NSDictionary *) options {
    (void) options;
}

- (NSClipView *) _enclosingClipView {
    id result = [self superview];

    for (; result != nil; result = [result superview])
        if ([result isKindOfClass: [NSClipView class]])
            return result;

    return nil;
}

- (void) scrollPoint: (NSPoint) point {
    NSClipView *clipView = [self _enclosingClipView];

    if (clipView != nil) {
        NSPoint origin = [self convertPoint: point toView: clipView];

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
    [clipView scrollToPoint: newOrigin];
}

- (BOOL) mouse: (NSPoint) point inRect: (NSRect) rect {
    return NSMouseInRect(point, rect, [self isFlipped]);
}

- (void) reflectScrolledClipView: (NSClipView *) view {
    NSScrollView *scrollView = [self enclosingScrollView];
    if (scrollView != nil)
        [scrollView reflectScrolledClipView: view];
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
    return _wantsLayer;
}

- (CALayer *) layer {
    return _layer;
}

- (CALayer *) makeBackingLayer {
    return [NSViewBackingLayer layer];
}

- (void) _removeLayerFromSuperlayer {
    [_layer removeFromSuperlayer];
    [_layerContext invalidate];
    [_layerContext release];
    _layerContext = nil;
}

// Layer-backed views draw into the window's backing store like any other view,
// and the view paints what Core Animation would show for its layer (background
// color, contents, border, corner radius) around its own drawing. Cocotron
// used to render each layer tree into its own GL child window (CALayerContext);
// on X11 that child window never showed anything, so layer-backed windows such
// as Xcode's welcome window came up solid black. Only layers whose content
// needs GL (CAOpenGLLayer, CAMetalLayer) still get a CALayerContext.
static BOOL NSViewLayerNeedsGLContext(CALayer *layer) {
    static Class openGLLayerClass = Nil, metalLayerClass = Nil;
    static BOOL looked = NO;

    if (layer == nil)
        return NO;
    if (!looked) {
        openGLLayerClass = NSClassFromString(@"CAOpenGLLayer");
        metalLayerClass = NSClassFromString(@"CAMetalLayer");
        looked = YES;
    }
    return (openGLLayerClass != Nil && [layer isKindOfClass: openGLLayerClass]) ||
           (metalLayerClass != Nil && [layer isKindOfClass: metalLayerClass]);
}

static void NSViewAddRoundedRect(CGContextRef ctx, CGRect r, CGFloat radius) {
    radius = MIN(radius, MIN(r.size.width, r.size.height) / 2);
    if (radius <= 0) {
        CGContextAddRect(ctx, r);
        return;
    }
    CGFloat minX = CGRectGetMinX(r), maxX = CGRectGetMaxX(r);
    CGFloat minY = CGRectGetMinY(r), maxY = CGRectGetMaxY(r);

    CGContextMoveToPoint(ctx, minX + radius, minY);
    CGContextAddArcToPoint(ctx, maxX, minY, maxX, maxY, radius);
    CGContextAddArcToPoint(ctx, maxX, maxY, minX, maxY, radius);
    CGContextAddArcToPoint(ctx, minX, maxY, minX, minY, radius);
    CGContextAddArcToPoint(ctx, minX, minY, maxX, minY, radius);
    CGContextClosePath(ctx);
}

static void NSViewDrawLayerContents(CGContextRef ctx, id contents, CGRect rect) {
    static Class imageClass = Nil;

    if (contents == nil)
        return;
    if ([contents isKindOfClass: [NSImage class]]) {
        [(NSImage *) contents drawInRect: NSRectFromCGRect(rect)
                                fromRect: NSZeroRect
                               operation: NSCompositeSourceOver
                                fraction: 1.0];
        return;
    }
    if (imageClass == Nil)
        imageClass = NSClassFromString(@"O2Image");
    if (imageClass != Nil && [contents isKindOfClass: imageClass])
        CGContextDrawImage(ctx, rect, (CGImageRef) contents);
}

// The layers are painted from top to bottom of the image, whichever way y goes.
static void NSViewDrawLayerImage(CGContextRef ctx, id contents, CGRect rect,
                                 BOOL flipped)
{
    if (contents == nil)
        return;
    if (!flipped || [contents isKindOfClass: [NSImage class]]) {
        NSViewDrawLayerContents(ctx, contents, rect);
        return;
    }
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, 0, CGRectGetMinY(rect) + CGRectGetMaxY(rect));
    CGContextScaleCTM(ctx, 1, -1);
    NSViewDrawLayerContents(ctx, contents, rect);
    CGContextRestoreGState(ctx);
}

// Where the gravity of a layer puts its image.
static CGRect NSViewLayerContentsRect(CALayer *layer, CGRect bounds,
                                      BOOL flipped)
{
    NSString *gravity = [layer contentsGravity];
    id contents = [layer contents];
    CGFloat scale = [layer contentsScale] > 0 ? [layer contentsScale] : 1;
    CGSize size;

    if (gravity == nil || contents == nil ||
        [gravity isEqual: kCAGravityResize])
        return bounds;
    if ([contents isKindOfClass: [NSImage class]])
        size = NSSizeToCGSize([(NSImage *) contents size]);
    else
        size = CGSizeMake(CGImageGetWidth((CGImageRef) contents) / scale,
                          CGImageGetHeight((CGImageRef) contents) / scale);
    if (size.width <= 0 || size.height <= 0)
        return bounds;

    if ([gravity isEqual: kCAGravityResizeAspect] ||
        [gravity isEqual: kCAGravityResizeAspectFill]) {
        CGFloat x = bounds.size.width / size.width;
        CGFloat y = bounds.size.height / size.height;
        CGFloat factor = [gravity isEqual: kCAGravityResizeAspect] ? MIN(x, y)
                                                                    : MAX(x, y);
        size.width *= factor;
        size.height *= factor;
    }

    CGRect rect = {bounds.origin, size};
    NSString *name = [gravity lowercaseString];
    if ([name hasSuffix: @"right"])
        rect.origin.x = CGRectGetMaxX(bounds) - size.width;
    else if (![name hasSuffix: @"left"])
        rect.origin.x = CGRectGetMidX(bounds) - size.width / 2;
    // Top is where y is greatest, unless the geometry is flipped.
    if ([name hasPrefix: flipped ? @"bottom" : @"top"])
        rect.origin.y = CGRectGetMaxY(bounds) - size.height;
    else if (![name hasPrefix: flipped ? @"top" : @"bottom"])
        rect.origin.y = CGRectGetMidY(bounds) - size.height / 2;
    return rect;
}

static void NSViewDrawTextLayer(CATextLayer *layer, CGRect bounds) {
    id string = [layer string];

    if ([string isKindOfClass: [NSString class]]) {
        id font = (id) [layer font];
        NSFont *nsFont = nil;
        if ([font isKindOfClass: [NSFont class]])
            nsFont = [NSFont fontWithName: [font fontName]
                                     size: [layer fontSize]];
        else if ([font isKindOfClass: [NSString class]])
            nsFont = [NSFont fontWithName: font size: [layer fontSize]];
        if (nsFont == nil)
            nsFont = [NSFont systemFontOfSize: [layer fontSize]];
        NSMutableParagraphStyle *style =
                [[[NSMutableParagraphStyle alloc] init] autorelease];
        if ([[layer alignmentMode] isEqual: kCAAlignmentCenter])
            [style setAlignment: NSCenterTextAlignment];
        else if ([[layer alignmentMode] isEqual: kCAAlignmentRight])
            [style setAlignment: NSRightTextAlignment];
        NSColor *color = [layer foregroundColor] != NULL
                                 ? [NSColor colorWithCGColor:
                                                    [layer foregroundColor]]
                                 : [NSColor whiteColor];
        string = [[[NSAttributedString alloc]
                initWithString: string
                    attributes: [NSDictionary
                                        dictionaryWithObjectsAndKeys:
                                                nsFont, NSFontAttributeName,
                                                color,
                                                NSForegroundColorAttributeName,
                                                style,
                                                NSParagraphStyleAttributeName,
                                                nil]] autorelease];
    }
    if ([string isKindOfClass: [NSAttributedString class]])
        [(NSAttributedString *) string drawInRect: NSRectFromCGRect(bounds)];
}

static void NSViewFillLayerBackground(CGContextRef ctx, CALayer *layer, CGRect bounds) {
    if (layer == nil)
        return;
    CGColorRef background = [layer backgroundColor];

    if (background == NULL || CGColorGetAlpha(background) <= 0)
        return;
    CGContextSaveGState(ctx);
    CGContextBeginPath(ctx);
    NSViewAddRoundedRect(ctx, bounds, [layer cornerRadius]);
    CGContextSetFillColorWithColor(ctx, background);
    CGContextFillPath(ctx);
    CGContextRestoreGState(ctx);
}

static void NSViewStrokeLayerBorder(CGContextRef ctx, CALayer *layer, CGRect bounds) {
    if (layer == nil)
        return;
    CGFloat width = [layer borderWidth];
    CGColorRef color = [layer borderColor];

    if (width <= 0 || color == NULL || CGColorGetAlpha(color) <= 0)
        return;
    CGContextSaveGState(ctx);
    CGContextBeginPath(ctx);
    NSViewAddRoundedRect(ctx, CGRectInset(bounds, width / 2, width / 2),
                         MAX([layer cornerRadius] - width / 2, 0));
    CGContextSetStrokeColorWithColor(ctx, color);
    CGContextSetLineWidth(ctx, width);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
}

// Sublayers that code added to a view's layer directly (not the layers of
// subviews, which their views draw).
static void NSViewDrawForeignSublayers(CALayer *layer, CGContextRef ctx, NSArray *subviews, BOOL flipped) {
    for (CALayer *sublayer in [layer sublayers]) {
        BOOL ownedBySubview = NO;

        for (NSView *subview in subviews) {
            if ([subview layer] == sublayer) {
                ownedBySubview = YES;
                break;
            }
        }
        if (ownedBySubview)
            continue;
        if ([sublayer isKindOfClass: [NSViewBackingLayer class]] &&
            [(NSViewBackingLayer *) sublayer _owningView] != nil)
            continue;
        if ([sublayer opacity] <= 0 || [sublayer isHidden])
            continue;

        // Core Animation lays out and displays the layers before it shows them.
        [sublayer layoutIfNeeded];
        [sublayer displayIfNeeded];

        CGRect frame = [sublayer frame];
        CGRect bounds = [sublayer bounds];

        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, frame.origin.x - bounds.origin.x,
                              frame.origin.y - bounds.origin.y);
        if ([sublayer masksToBounds])
            CGContextClipToRect(ctx, bounds);
        NSViewFillLayerBackground(ctx, sublayer, bounds);
        BOOL down = flipped != [sublayer isGeometryFlipped];
        NSViewDrawLayerImage(ctx, [sublayer contents],
                             NSViewLayerContentsRect(sublayer, bounds, down),
                             down);
        if ([sublayer isKindOfClass: [CATextLayer class]])
            NSViewDrawTextLayer((CATextLayer *) sublayer, bounds);
        [sublayer drawInContext: ctx];
        if ([sublayer isGeometryFlipped]) {
            CGContextTranslateCTM(ctx, 0,
                                  CGRectGetMinY(bounds) + CGRectGetMaxY(bounds));
            CGContextScaleCTM(ctx, 1, -1);
        }
        NSViewDrawForeignSublayers(sublayer, ctx, nil,
                                   flipped != [sublayer isGeometryFlipped]);
        NSViewStrokeLayerBorder(ctx, sublayer, bounds);
        CGContextRestoreGState(ctx);
    }
}

static BOOL NSViewPaintingLayers = NO;

// A layer below this view's own changed.
- (void) _hostedLayersDidChange {
    if (!NSViewPaintingLayers)
        [self setNeedsDisplay: YES];
}

- (void) _layerNeedsLayout {
    NSViewLayoutGeneration++;
    [_window setViewsNeedDisplay: YES];
}

// Backing layers know their view; others are told here.
- (void) _adoptLayer {
    if (_layer != nil && ![_layer isKindOfClass: [NSViewBackingLayer class]])
        [_layer _setHostView: self];
}

- (void) _disownLayer {
    if (_layer != nil && ![_layer isKindOfClass: [NSViewBackingLayer class]])
        [_layer _setHostView: nil];
}

- (BOOL) _drawsLayerIntoWindow {
    return _layer != nil && _layerContext == nil;
}

// Runs -updateLayer without the layer changes it makes scheduling another
// redisplay of this view.
- (void) _updateBackingLayer {
    BOOL backing = [_layer isKindOfClass: [NSViewBackingLayer class]];

    if (backing)
        [(NSViewBackingLayer *) _layer _setUpdatingFromView: YES];
    [self updateLayer];
    if (backing)
        [(NSViewBackingLayer *) _layer _setUpdatingFromView: NO];
}

- (void) _drawContentsAndLayerInRect: (NSRect) rect context: (CGContextRef) ctx {
    if (![self _drawsLayerIntoWindow]) {
        [self drawRect: rect];
        return;
    }

    CGRect bounds = NSRectToCGRect([self bounds]);
    BOOL updatesLayer = [self wantsUpdateLayer];

    if (updatesLayer)
        [self _updateBackingLayer];

    NSViewFillLayerBackground(ctx, _layer, bounds);
    if ([_layer contents] != nil) {
        CGFloat radius = [_layer isKindOfClass: [NSViewBackingLayer class]]
                ? [(NSViewBackingLayer *) _layer cornerRadius] : 0;
        CGContextSaveGState(ctx);
        if (radius > 0) {
            CGContextBeginPath(ctx);
            NSViewAddRoundedRect(ctx, bounds, radius);
            CGContextClip(ctx);
        }
        NSViewDrawLayerImage(ctx, [_layer contents], bounds, [self isFlipped]);
        CGContextRestoreGState(ctx);
    }

    if (!updatesLayer)
        [self drawRect: rect];

    // Laying out and displaying the layers must not ask for another redraw.
    BOOL wasPainting = NSViewPaintingLayers;
    NSViewPaintingLayers = YES;
    if ([_layer isKindOfClass: [NSViewBackingLayer class]])
        [(NSViewBackingLayer *) _layer _setUpdatingFromView: YES];
    NSViewDrawForeignSublayers(_layer, ctx, _subviews, [self isFlipped]);
    if ([_layer isKindOfClass: [NSViewBackingLayer class]])
        [(NSViewBackingLayer *) _layer _setUpdatingFromView: NO];
    NSViewPaintingLayers = wasPainting;
    NSViewStrokeLayerBorder(ctx, _layer, bounds);
}

- (void) _createLayerContextIfNeeded {
    if ([_superview layer] == nil && _layerContext == nil &&
        NSViewLayerNeedsGLContext(_layer)) {
        _layerContext = [[CALayerContext alloc] initWithFrame: [self frame]];
        [_layerContext setLayer: _layer];
        if (_window) {
            [_layerContext setSubwindow: [_window _createSubWindowWithFrame: [self frame]]];
        }
    }
}

- (void) _addLayerToSuperlayer {
    [[_superview layer] addSublayer: _layer];
    [self _createLayerContextIfNeeded];
}

/*
  When turning off layering, we only turn off layers below us which did not want
  a layer Layers which did want a layer are not touched, nor are their children.
 */
- (void) _removeLayerBackedViewsFromTree {
    if (_wantsLayer)
        [self _createLayerContextIfNeeded];
    else {
        [self _removeLayerFromSuperlayer];

        // A backing layer is removed regardless of whether it was set
        // implicitly or explicitly The distinction appears to be based on the
        // layers class, not how it was set (host vs. backing)
        if ([_layer isKindOfClass: [NSViewBackingLayer class]]) {
            [(NSViewBackingLayer *) _layer _setOwningView: nil];
            [_layer release];
            _layer = nil;
        }

        [_subviews makeObjectsPerformSelector: _cmd];
    }
}

- (void) _createLayersInTreeIfNeeded {
    if (!NSViewLayersEnabled)
        return;

    if (_layer == nil) {
        _layer = [[self makeBackingLayer] retain];
        if ([_layer isKindOfClass: [NSViewBackingLayer class]])
            [(NSViewBackingLayer *) _layer _setOwningView: self];
        [self _adoptLayer];
        if ([_layer delegate] == nil)
            [_layer setDelegate: (id) self];
        configureLayerGeometry(self);
    }

    [self _addLayerToSuperlayer];

    [_subviews makeObjectsPerformSelector: _cmd];
}

- (void) setWantsLayer: (BOOL) value {
    if (!value) {
        if (_wantsLayer) {
            _wantsLayer = NO;
            [self _removeLayerBackedViewsFromTree];
        }
    } else {
        if (!_wantsLayer) {
            _wantsLayer = YES;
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

        value = [value retain];
        [self _disownLayer];

        if (_layer == nil) {
            if (value != nil) {
                _layer = value;
                [self _addLayerToSuperlayer];
            }
        } else if (value == nil) {
            [self _removeLayerFromSuperlayer];
            [_layer release];
            _layer = nil;
        } else {
            [[_superview layer] replaceSublayer: _layer with: value];
            [_layer release];
            _layer = value;
        }

        [self _adoptLayer];
        [_subviews
                makeObjectsPerformSelector: @selector(_addLayerToSuperlayer)];
    }
}

- (NSViewLayerContentsPlacement) layerContentsPlacement {
    return _layerContentsPlacement;
}

- (void) setLayerContentsPlacement: (NSViewLayerContentsPlacement) value {
    _layerContentsPlacement = value;
}

- (NSViewLayerContentsRedrawPolicy) layerContentsRedrawPolicy {
    return _layerContentsRedrawPolicy;
}

- (void) setLayerContentsRedrawPolicy: (NSViewLayerContentsRedrawPolicy) value {
    _layerContentsRedrawPolicy = value;
}

- (NSArray *) backgroundFilters {
    return _backgroundFilters != nil ? _backgroundFilters : [NSArray array];
}

- (void) setBackgroundFilters: (NSArray *) filters {
    filters = [filters copy];
    if (_backgroundFilters != filters) {
        [_backgroundFilters release];
        _backgroundFilters = filters;
    } else {
        [filters release];
    }
}

- (NSArray *) contentFilters {
    return _contentFilters;
}

- (void) setContentFilters: (NSArray *) filters {
    filters = [filters copy];
    [_contentFilters release];
    _contentFilters = filters;
}

- (CIFilter *) compositingFilter {
    return _compositingFilter;
}

- (void) setCompositingFilter: (CIFilter *) filter {
    filter = [filter copy];
    [_compositingFilter release];
    _compositingFilter = filter;
}

- (NSShadow *) shadow {
    return _shadow;
}

- (void) setShadow: (NSShadow *) shadow {
    shadow = [shadow copy];
    [_shadow release];
    _shadow = shadow;
}

- (BOOL) needsDisplay {
    return _needsDisplay;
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

    if (self->_invalidRectCount == 0)
        result = [self visibleRect];
    else {
        int i;

        result = self->_invalidRects[0];

        for (i = 1; i < self->_invalidRectCount; i++)
            result = NSUnionRect(result, self->_invalidRects[i]);
    }

    return result;
}

static void removeRectFromInvalidInVisibleRect(NSView *self, NSRect rect,
                                               NSRect visibleRect)
{
    int count = self->_invalidRectCount;

    while (--count >= 0) {
        self->_invalidRects[count] =
                NSIntersectionRect(self->_invalidRects[count], visibleRect);

        if (NSContainsRect(rect, self->_invalidRects[count])) {
            int i;

            self->_invalidRectCount--;
            for (i = count; i < self->_invalidRectCount; i++)
                self->_invalidRects[i] = self->_invalidRects[i + 1];
        }
    }
    if (self->_invalidRectCount == 0) {
        if (self->_invalidRects != NULL) {
            NSZoneFree(NULL, self->_invalidRects);
            self->_invalidRects = NULL;
            // We killed the last invalidRect - we're clean now
            self->_needsDisplay = NO;
        } else if (NSContainsRect(rect, visibleRect)) {
            // We had no invalidRect, which means the full visibleRect was dirty
            // We're now clean
            self->_needsDisplay = NO;
        }
    }
}

static void clearRectsBeingRedrawn(NSView *self) {
    if (self->_rectsBeingRedrawn) {
        NSZoneFree(NULL, self->_rectsBeingRedrawn);
        self->_rectsBeingRedrawn = NULL;
        self->_rectsBeingRedrawnCount = 0;
    }
}

static void clearInvalidRects(NSView *self) {
    if (self->_invalidRects != NULL)
        NSZoneFree(NULL, self->_invalidRects);
    self->_invalidRects = NULL;
    self->_invalidRectCount = 0;
    clearRectsBeingRedrawn(self);
}

static void clearNeedsDisplay(NSView *self) {
    if ([NSGraphicsContext inQuartzDebugMode]) {
        return;
    }
    clearInvalidRects(self);
    self->_needsDisplay = NO;
}

- (void) setNeedsDisplay: (BOOL) flag {
    _needsDisplay = flag;

    // We removed them for YES to indicate entire view, and NO for obvious
    // reasons
    clearInvalidRects(self);

    if (_needsDisplay)
        [[self window] setViewsNeedDisplay: YES];
}

- (void) setNeedsDisplayInRect: (NSRect) rect {
    // We only add rects if its not the entire view
    if (!_needsDisplay || _invalidRects != NULL) {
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
            _invalidRectCount++;
            _invalidRects = NSZoneRealloc(NULL, _invalidRects,
                                          sizeof(NSRect) * _invalidRectCount);
            _invalidRects[_invalidRectCount - 1] = rect;
        }
        clearRectsBeingRedrawn(self);

        // We also needs to be sure all of our superviews will properly redraw
        // this area, even if they are smart about what to redraw (using
        // needsDisplayInRect:)
        NSView *opaqueAncestor = [self opaqueAncestor];
        if (opaqueAncestor != self) {
            NSRect dirtyRect = [self convertRect: rect toView: opaqueAncestor];
            [opaqueAncestor setNeedsDisplayInRect: dirtyRect];
        }
    }

    _needsDisplay = YES;
    [[self window] setViewsNeedDisplay: YES];
}

- (void) setKeyboardFocusRingNeedsDisplayInRect: (NSRect) rect {
    [self setNeedsDisplayInRect: rect];
}

- (void) translateRectsNeedingDisplayInRect: (NSRect) rect by: (NSSize) delta {
    if (!_needsDisplay || _invalidRects == NULL || _invalidRectCount == 0 ||
        NSIsEmptyRect(rect) || (delta.width == 0 && delta.height == 0))
        return;

    NSUInteger capacity = _invalidRectCount * 5;
    NSRect *translatedRects = NSZoneCalloc(NULL, capacity, sizeof(NSRect));
    NSUInteger translatedCount = 0;
    NSRect visibleRect = [self visibleRect];

    for (NSUInteger i = 0; i < _invalidRectCount; i++) {
        NSRect invalidRect = _invalidRects[i];
        NSRect intersection = NSIntersectionRect(invalidRect, rect);

        if (NSIsEmptyRect(intersection)) {
            translatedRects[translatedCount++] = invalidRect;
            continue;
        }

        NSRect outside = NSMakeRect(NSMinX(invalidRect), NSMinY(invalidRect),
                                    NSMinX(intersection) - NSMinX(invalidRect),
                                    NSHeight(invalidRect));
        if (!NSIsEmptyRect(outside))
            translatedRects[translatedCount++] = outside;

        outside = NSMakeRect(NSMaxX(intersection), NSMinY(invalidRect),
                             NSMaxX(invalidRect) - NSMaxX(intersection),
                             NSHeight(invalidRect));
        if (!NSIsEmptyRect(outside))
            translatedRects[translatedCount++] = outside;

        outside = NSMakeRect(NSMinX(intersection), NSMinY(invalidRect),
                             NSWidth(intersection),
                             NSMinY(intersection) - NSMinY(invalidRect));
        if (!NSIsEmptyRect(outside))
            translatedRects[translatedCount++] = outside;

        outside = NSMakeRect(NSMinX(intersection), NSMaxY(intersection),
                             NSWidth(intersection),
                             NSMaxY(invalidRect) - NSMaxY(intersection));
        if (!NSIsEmptyRect(outside))
            translatedRects[translatedCount++] = outside;

        intersection.origin.x += delta.width;
        intersection.origin.y += delta.height;
        intersection = NSIntersectionRect(intersection, visibleRect);
        if (!NSIsEmptyRect(intersection))
            translatedRects[translatedCount++] = intersection;
    }

    NSZoneFree(NULL, _invalidRects);
    _invalidRects = NULL;
    _invalidRectCount = translatedCount;
    if (translatedCount != 0)
        _invalidRects = NSZoneRealloc(NULL, translatedRects,
                                      sizeof(NSRect) * translatedCount);
    else
        NSZoneFree(NULL, translatedRects);

    _needsDisplay = translatedCount != 0;
    clearRectsBeingRedrawn(self);

    if (_needsDisplay) {
        NSView *opaqueAncestor = [self opaqueAncestor];
        if (opaqueAncestor != nil && opaqueAncestor != self) {
            for (NSUInteger i = 0; i < _invalidRectCount; i++) {
                NSRect dirtyRect = [self convertRect: _invalidRects[i]
                                              toView: opaqueAncestor];
                [opaqueAncestor setNeedsDisplayInRect: dirtyRect];
            }
        }
        [[self window] setViewsNeedDisplay: YES];
    }
}

static NSView *viewBeingPrinted = nil;

- (BOOL) canDraw {
    return (viewBeingPrinted != nil &&
            [self isDescendantOf: viewBeingPrinted]) ||
           (_window != nil && ![self isHiddenOrHasHiddenAncestor]);
}

- (BOOL) canDrawConcurrently {
    return _canDrawConcurrently;
}

- (void) viewWillDraw {
    [_subviews makeObjectsPerformSelector: _cmd];
}

- (void) setCanDrawConcurrently: (BOOL) canDraw {
    // AppKit threads drawing itself; nothing to do without concurrent drawing.
    _canDrawConcurrently = canDraw ? YES : NO;
}

- (void) _lockFocusInContext: (NSGraphicsContext *) context {
    NSGraphicsContext *windowContext = [_window graphicsContext];

    if (context == nil) {
        if (viewBeingPrinted != nil) {
            context = [[NSPrintOperation currentOperation] context];
        } else if (_layerContext != nil) {
            // Only views whose layer renders through GL (see
            // NSViewLayerNeedsGLContext) draw into a bitmap that becomes the
            // layer's contents; other layer-backed views draw into the window.
            CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
            CGFloat width = _frame.size.width;
            CGFloat height = _frame.size.height;
            CGContextRef graphicsPort = CGBitmapContextCreate(
                    NULL, width, height, 8, 0, colorSpace,
                    kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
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
        CGContextSetCTM(graphicsPort, [self transformToWindow]);
        CGContextClipToRect(graphicsPort, [self visibleRect]);
    } else {
        CGAffineTransform transform = CGAffineTransformIdentity;
        if (viewBeingPrinted != nil) {
            transform = CGAffineTransformConcat(
                    [self transformToWindow],
                    [viewBeingPrinted transformFromWindow]);
        }
        NSView *targetView = viewBeingPrinted == nil ? self : viewBeingPrinted;
        transform = CGAffineTransformConcat(transform,
                                            [targetView transformToLayer]);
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

- (void) unlockFocus {
    NSGraphicsContext *graphicsContext = [NSGraphicsContext currentContext];
    CGContextRef context = [graphicsContext graphicsPort];

    if (viewBeingPrinted == nil && _layerContext != nil &&
        graphicsContext != [_window graphicsContext]) {
        CGImageRef image = CGBitmapContextCreateImage(context);
        [_layer setContents:(id)image];
        CGImageRelease(image);
    }

    CGContextRestoreGState(context);

    [[graphicsContext focusStack] removeLastObject];
    [NSGraphicsContext restoreGraphicsState];
}

- (BOOL) needsToDrawRect: (NSRect) rect {
    BOOL needsToDrawRect = NO;

    if (NSIntersectsRect(rect, _visibleRect)) {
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

- (void) getRectsBeingDrawn: (const NSRect **) rects
                      count: (NSInteger *) count
{
    // This method returns all the rects being drawn concerning the view
    // That's all of the dirty rects from the view, but also all the ones
    // from the superview that might have caused the redraw.
    // Since invalidating a rect also invalidates the first opaque superview,
    // only the opaque views need to be checked
    *rects = _rectsBeingRedrawn;
    *count = _rectsBeingRedrawnCount;

    if (_rectsBeingRedrawn == NULL) {
        NSView *opaqueAncestor = [self opaqueAncestor];
        if (opaqueAncestor != self) {
            // Ask our opaque ancestor what to draw
            const NSRect *ancestorRects;
            [opaqueAncestor getRectsBeingDrawn: &ancestorRects
                                         count: &_rectsBeingRedrawnCount];
            if (_rectsBeingRedrawnCount) {
                _rectsBeingRedrawn = NSZoneCalloc(NULL, _rectsBeingRedrawnCount,
                                                  sizeof(NSRect));
                int rectsCount = 0;
                for (int i = 0; i < _rectsBeingRedrawnCount; ++i) {
                    NSRect r = [opaqueAncestor convertRect: ancestorRects[i]
                                                    toView: self];
                    // No need for the rects that are outside of the visibleRect
                    if (NSIntersectsRect(r, _visibleRect)) {
                        _rectsBeingRedrawn[rectsCount++] = r;
                    }
                }
                *rects = _rectsBeingRedrawn;
                *count = rectsCount;
            }
        } else {
            // We're opaque - concatenate our invalid rect with the one from the
            // previous opaque view
            NSView *view = [self superview];
            if (view) {
                NSView *opaqueAncestor = [view opaqueAncestor];
                const NSRect *ancestorRects;
                NSInteger ancestorRectsCount;
                [opaqueAncestor getRectsBeingDrawn: &ancestorRects
                                             count: &ancestorRectsCount];
                if (ancestorRectsCount || _invalidRectCount) {
                    _rectsBeingRedrawn = NSZoneCalloc(
                            NULL, _invalidRectCount + ancestorRectsCount,
                            sizeof(NSRect));
                    NSInteger rectsCount = 0;
                    for (int i = 0; i < ancestorRectsCount; ++i) {
                        NSRect r = [opaqueAncestor convertRect: ancestorRects[i]
                                                        toView: self];
                        // No need for the rects that are outside of the
                        // visibleRect
                        if (NSIntersectsRect(r, _visibleRect)) {
                            _rectsBeingRedrawn[rectsCount++] = r;
                        }
                    }
                    for (int i = 0; i < _invalidRectCount; ++i) {
                        _rectsBeingRedrawn[rectsCount++] = _invalidRects[i];
                    }
                    _rectsBeingRedrawnCount = rectsCount;
                    *rects = _rectsBeingRedrawn;
                    *count = _rectsBeingRedrawnCount;
                }
            }
        }
    }
    // We had no info and no opaque ancestor gave us any useful rect - just use
    // our invalid rects
    if (*rects == NULL) {
        if (_invalidRects == NULL) {
            if (_needsDisplay) {
                *rects = &_visibleRect;
                *count = 1;
            }
        } else {
            *rects = _invalidRects;
            *count = _invalidRectCount;
        }
    }
}

- (void) getRectsExposedDuringLiveResize: (NSRect) rects
                                   count: (NSInteger *) count
{
    if (count != NULL)
        *count = 0;
}

- (BOOL) shouldDrawColor {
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

- (NSEnumerator *) _subviewsInDisplayOrderEnumerator {
    // Subviews are ordered back to front -
    return [_subviews objectEnumerator];
}

- (void) _displayIfNeededWithoutViewWillDraw {
    if ([self needsDisplay]) {
        [self displayRect: unionOfInvalidRects(self)];
        clearNeedsDisplay(self);
    }

    NSEnumerator *viewEnumerator = [self _subviewsInDisplayOrderEnumerator];

    NSView *subView = nil;
    while ((subView = [viewEnumerator nextObject])) {
        [subView _displayIfNeededWithoutViewWillDraw];
    }
}

- (void) displayIfNeeded {
    [self viewWillDraw];
    [self _displayIfNeededWithoutViewWillDraw];
}

- (void) displayIfNeededInRect: (NSRect) rect {

    rect = NSIntersectionRect(unionOfInvalidRects(self), rect);

    if ([self needsDisplay])
        [self displayRect: rect];

    NSEnumerator *viewEnumerator = [self _subviewsInDisplayOrderEnumerator];

    NSView *child = nil;
    while ((child = [viewEnumerator nextObject])) {
        NSRect converted = NSIntersectionRect(
                [self convertRect: rect toView: child], [child bounds]);
        if (!NSIsEmptyRect(converted)) {
            [child displayIfNeededInRect: converted];
        }
    }
}

- (void) displayIfNeededInRectIgnoringOpacity: (NSRect) rect {

    rect = NSIntersectionRect(unionOfInvalidRects(self), rect);

    if ([self needsDisplay])
        [self displayRectIgnoringOpacity: rect];

    NSEnumerator *viewEnumerator = [self _subviewsInDisplayOrderEnumerator];

    NSView *child = nil;
    while ((child = [viewEnumerator nextObject])) {
        NSRect converted = NSIntersectionRect(
                [self convertRect: rect toView: child], [child bounds]);

        if (!NSIsEmptyRect(converted)) {
            [child displayIfNeededInRectIgnoringOpacity: converted];
        }
    }
}

- (void) displayIfNeededIgnoringOpacity {

    if ([self needsDisplay])
        [self displayRectIgnoringOpacity: unionOfInvalidRects(self)];

    NSEnumerator *viewEnumerator = [self _subviewsInDisplayOrderEnumerator];

    NSView *child = nil;
    while ((child = [viewEnumerator nextObject])) {
        [child displayIfNeededIgnoringOpacity];
    }
}

- (void) displayRect: (NSRect) rect {
    NSView *opaque = [self opaqueAncestor];

    if (opaque != self)
        rect = [self convertRect: rect toView: opaque];
    [opaque displayRectIgnoringOpacity: rect];
}

- (void) displayRectIgnoringOpacity: (NSRect) rect {
    NSAppearance *appearance = [self _appearanceForDrawing];
    [appearance performAsCurrentDrawingAppearance:^{
        [self _displayRectIgnoringOpacity:rect];
    }];
}

- (void)_displayRectIgnoringOpacity:(NSRect)rect {
    NSRect visibleRect = [self visibleRect];

    rect = NSIntersectionRect(rect, visibleRect);

    if (NSIsEmptyRect(rect))
        return;

    BOOL shouldFlush = NO;

    if ([self canDraw]) {
        // This view must be locked/unlocked prior to drawing subviews otherwise
        // gState changes may affect subviews.
        [self lockFocus];

        NSGraphicsContext *context = [NSGraphicsContext currentContext];
        CGContextRef graphicsPort = [context graphicsPort];

        shouldFlush = [context isDrawingToScreen];

        CGContextClipToRect(graphicsPort, rect);

        const NSRect *rects;
        NSInteger rectsCount;
        [self getRectsBeingDrawn: &rects count: &rectsCount];
        // If there is only one rect, it's the visible rect - it's already
        // clipped
        if (rectsCount > 1)
            CGContextClipToRects(graphicsPort, rects, rectsCount);

        // [_window dirtyRect:[self convertRect:rect toView:nil]];
        if ([NSGraphicsContext inQuartzDebugMode]) {
            [[NSColor yellowColor] set];
            NSRectFill(rect);
        } else {
            [self _drawContentsAndLayerInRect: rect context: graphicsPort];
            if (NSShowAllViews) {
                [[self _borderColorForNSShowAllViews] set];
                NSFrameRect(rect);
            }
        }

        [self unlockFocus];

        NSEnumerator *viewEnumerator = [self _subviewsInDisplayOrderEnumerator];

        NSView *child = nil;
        while ((child = [viewEnumerator nextObject])) {
            NSRect check = [self convertRect: rect toView: child];

            check = NSIntersectionRect(check, [child bounds]);

            if (!NSIsEmptyRect(check))
                [child displayRectIgnoringOpacity: check];
        }
    }

    [_layerContext render];

    // Don't do anything to interfere with what will be drawn in non-debug mode
    if ([NSGraphicsContext inQuartzDebugMode] == NO) {
        removeRectFromInvalidInVisibleRect(self, rect, visibleRect);

        // Rects being drawn are only valid while we redraw
        clearRectsBeingRedrawn(self);
    }

    if (shouldFlush) {
        [_layerContext flush];

        // We do the flushWindow here. If any of the display* methods are being
        // used, you want it to update on screen immediately. If the view
        // hierarchy is being displayed as needed at the end of an event,
        // flushing will be disabled and this will just mark the window as
        // needing flushing which will happen when all the views have finished
        // being displayed
        [[self window] flushWindow];
    }
}

- (void) displayRectIgnoringOpacity: (NSRect) rect
                          inContext: (NSGraphicsContext *) context
{
    NSAppearance *appearance = [self _appearanceForDrawing];
    [appearance performAsCurrentDrawingAppearance:^{
        [self _displayRectIgnoringOpacity:rect inContext:context];
    }];
}

- (void)_displayRectIgnoringOpacity:(NSRect)rect
                          inContext:(NSGraphicsContext *)context
{
    if (context == nil)
        return;

    rect = NSIntersectionRect(rect, [self bounds]);
    if (NSIsEmptyRect(rect))
        return;

    NSView *previousViewBeingPrinted = viewBeingPrinted;
    if (viewBeingPrinted == nil)
        viewBeingPrinted = self;

    if ([self lockFocusIfCanDrawInContext: context]) {
        CGContextRef graphicsPort = [context graphicsPort];
        if (viewBeingPrinted != nil &&
            viewBeingPrinted->_cacheDisplayInProgress) {
            NSPoint origin = viewBeingPrinted->_cacheDisplayRect.origin;
            CGContextTranslateCTM(graphicsPort, -origin.x, -origin.y);
        }
        CGContextClipToRect(graphicsPort, rect);
        [self drawRect: rect];
        [self unlockFocus];

        NSEnumerator *viewEnumerator = [self _subviewsInDisplayOrderEnumerator];
        NSView *child = nil;
        while ((child = [viewEnumerator nextObject])) {
            NSRect childRect = [self convertRect: rect toView: child];
            childRect = NSIntersectionRect(childRect, [child bounds]);
            if (!NSIsEmptyRect(childRect))
                [child displayRectIgnoringOpacity: childRect inContext: context];
        }
    }

    viewBeingPrinted = previousViewBeingPrinted;
}

- (NSAppearance *)_appearanceForDrawing
{
    for (NSView *view = self; view != nil; view = view->_superview) {
        if (view->_appearance != nil)
            return view->_appearance;
    }

    id environment = [self window];
    SEL appearanceSelector = @selector(appearance);
    if ([environment respondsToSelector:appearanceSelector]) {
        NSAppearance *appearance = [environment performSelector:appearanceSelector];
        if (appearance != nil)
            return appearance;
    }

    environment = [NSApplication sharedApplication];
    if ([environment respondsToSelector:appearanceSelector]) {
        NSAppearance *appearance = [environment performSelector:appearanceSelector];
        if (appearance != nil)
            return appearance;
    }

    return [NSAppearance currentDrawingAppearance];
}

- (void) drawRect: (NSRect) rect {
    // do nothing
}

- (BOOL) autoscroll: (NSEvent *) event {
    return [[self superview] autoscroll: event];
}

- (void) scrollRect: (NSRect) rect by: (NSSize) delta {
    NSPoint point = rect.origin;

    point.x += delta.width;
    point.y += delta.height;

    if ([self lockFocusIfCanDraw]) {
        NSCopyBits([self gState], rect, point);
        [self unlockFocus];
    }
}

- (BOOL) mouseDownCanMoveWindow {
    return ![self isOpaque];
}

- (void) print: sender {
    [[NSPrintOperation printOperationWithView: self] runOperation];
}

- (void) beginDocument {
    viewBeingPrinted = self;
}

- (void) endDocument {
    viewBeingPrinted = nil;
}

- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    CGContextRef graphicsPort = NSCurrentGraphicsPort();
    CGRect mediaBox = NSMakeRect(0, 0, rect.size.width, rect.size.height);
    NSPrintInfo *printInfo = [[NSPrintOperation currentOperation] printInfo];
    NSRect imageableRect = [printInfo imageablePageBounds];
    CGAffineTransform transform = CGAffineTransformIdentity;

    [NSCurrentFocusStack() addObject: self];

    CGContextBeginPage(graphicsPort, &mediaBox);
    CGContextSaveGState(graphicsPort);

    transform = CGAffineTransformIdentity;
    if ([self isFlipped]) {
        transform = CGAffineTransformMake(1, 0, 0, -1, 0,
                                          [printInfo paperSize].height);
    }

    transform = CGAffineTransformTranslate(transform, -rect.origin.x,
                                           -rect.origin.y);

    CGContextConcatCTM(graphicsPort, transform);

    [self setUpGState];
}

- (void) endPage {
    CGContextRef graphicsPort = NSCurrentGraphicsPort();

    CGContextRestoreGState(graphicsPort);
    CGContextEndPage(graphicsPort);
    [NSCurrentFocusStack() removeLastObject];
}

- (NSAttributedString *) pageHeader {
    return nil;
}

- (NSAttributedString *) pageFooter {
    return nil;
}

- (NSString *) printJobTitle {
    NSWindow *window = [self window];
    id document = [[window windowController] document];
    NSString *title = [document displayName];
    if (title == nil || [title length] == 0)
        title = [window title];
    if (title == nil)
        title = [[NSProcessInfo processInfo] processName];
    return title != nil ? title : @"";
}

- (void) drawSheetBorderWithSize: (NSSize) size {
}

- (void) drawPageBorderWithSize: (NSSize) size {
}

- (CGFloat) widthAdjustLimit {
    return 0.5;
}

- (CGFloat) heightAdjustLimit {
    return 0.5;
}

- (void) adjustPageWidthNew: (CGFloat *) adjusted
                       left: (CGFloat) left
                      right: (CGFloat) right
                      limit: (CGFloat) limit
{
    // FIX, give subviews a chance
}

- (void) adjustPageHeightNew: (CGFloat *) adjust
                         top: (CGFloat) top
                      bottom: (CGFloat) bottom
                       limit: (CGFloat) limit
{
    // FIX, give subviews a chance
}

- (BOOL) knowsPageRange: (NSRange *) range {
    return NO;
}

- (NSPoint) locationOfPrintRect: (NSRect) rect {
    return NSZeroPoint;
}

- (NSRect) rectForPage: (int) page {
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
    location = [self convertPoint: location toView: nil];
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
    if (path == nil || event == nil || [self window] == nil ||
        NSIsEmptyRect(rect) ||
        ![[NSFileManager defaultManager] fileExistsAtPath: path])
        return NO;

    NSBitmapImageRep *imageRep =
            [self bitmapImageRepForCachingDisplayInRect: rect];
    if (imageRep == nil)
        return NO;

    NSImage *image = [[NSImage alloc] initWithSize: rect.size];
    [image addRepresentation: imageRep];

    NSPasteboard *pasteboard =
            [NSPasteboard pasteboardWithName: NSDragPboard];
    [pasteboard declareTypes: [NSArray arrayWithObject: NSFilenamesPboardType]
                       owner: nil];
    [pasteboard setPropertyList: [NSArray arrayWithObject: path]
                        forType: NSFilenamesPboardType];

    [self dragImage: image
                 at: rect.origin
             offset: NSZeroSize
              event: event
         pasteboard: pasteboard
             source: self
          slideBack: slideBack];
    [image release];
    return YES;
}

- (BOOL) acceptsFirstResponder {
    return NO;
}

- (void) scrollWheel: (NSEvent *) event {
    NSScrollView *scrollView = [self enclosingScrollView];

    if (scrollView == nil) {
        /* If we can't handle it, pass up responder chain, yep, it does this. */
        [super scrollWheel: event];
    } else {
        NSView *documentView = [scrollView documentView];
        NSRect bounds = [documentView bounds];
        NSRect visible = [documentView visibleRect];
        CGFloat direction = [documentView isFlipped] ? -1 : 1;

        visible.origin.x +=
                [event deltaX] * [scrollView horizontalLineScroll] * 3;
        visible.origin.y += [event deltaY] * direction *
                            [scrollView verticalLineScroll] * 3;

        // Something equivalent to this should be in scrollRectToVisible:
        if (visible.origin.y < bounds.origin.y)
            visible.origin.y = bounds.origin.y;
        if (visible.origin.x < bounds.origin.x)
            visible.origin.x = bounds.origin.x;
        if (NSMaxY(visible) > NSMaxY(bounds))
            visible.origin.y = NSMaxY(bounds) - visible.size.height;
        if (NSMaxX(visible) > NSMaxX(bounds))
            visible.origin.x = NSMaxX(bounds) - visible.size.width;

        [documentView scrollRectToVisible: visible];
    }
}

- (BOOL) performKeyEquivalent: (NSEvent *) event {
    // Hidden views don't take part, and an action can change the subviews.
    for (NSView *check in [[_subviews copy] autorelease]) {
        if (![check isHidden] && [check performKeyEquivalent: event])
            return YES;
    }
    return NO;
}

- (BOOL) performMnemonic: (NSString *) string {
    (void) string;
    return NO;
}

- (void) setMenu: (NSMenu *) menu {
    menu = [menu retain];
    [_menu release];
    _menu = menu;
}

- (void) rightMouseDown: (NSEvent *) event {
    NSMenu *menu = [self menuForEvent: event];

    // Like AppKit: a view with no context menu passes the click up the
    // responder chain instead of popping up nothing.
    if (menu == nil) {
        [super rightMouseDown: event];
        return;
    }

    [NSMenu popUpContextMenu: menu withEvent: event forView: self];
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
    return NO;
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) sender {
    return NO;
}

- (void) concludeDragOperation: (id<NSDraggingInfo>) sender {
    // do nothing
}

- (NSArray *) _draggedTypes {
    return _draggedTypes;
}

- (BOOL) dragPromisedFilesOfTypes: (NSArray *) types
                         fromRect: (NSRect) rect
                           source: (id) source
                        slideBack: (BOOL) slideBack
                            event: (NSEvent *) event
{
    (void) types;
    (void) rect;
    (void) source;
    (void) slideBack;
    (void) event;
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

- (void) showDefinitionForAttributedString: (NSAttributedString *) string
                                   atPoint: (NSPoint) origin
{
    (void) string;
    (void) origin;
}

+ defaultAnimationForKey: (NSString *) key {
    (void) key;
    return nil;
}

- animator {
    // should return animating proxy. returning self does not animate.
    return self;
}

- (NSDictionary *) animations {
    return _animations;
}

- animationForKey: (NSString *) key {
    return [_animations objectForKey: key];
}

- (void) setAnimations: (NSDictionary *) dictionary {
    dictionary = [dictionary copy];
    [_animations release];
    _animations = dictionary;
}

#ifdef __BLOCKS__
- (void) showDefinitionForAttributedString: (NSAttributedString *) string
                                     range: (NSRange) range
                                   options: (NSDictionary *) options
                    baselineOriginProvider:
                            (NSPoint (^)(NSRange adjustedRange)) originProvider
{
    (void) string;
    (void) range;
    (void) options;
    (void) originProvider;
}
#endif

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@[%p] frame: %@>", [self class],
                                       self, NSStringFromRect(_frame)];
}

// XXX: this probably shouldn't be here, but it's a convenient way for CALayers to request a re-render
- (void)displayLayer: (CALayer*)layer
{
    [self display];
}

+ (IBMetricsTable *) ibLayoutMetrics {
    // Interface Builder supplies its metrics table at runtime; Cocotron has
    // no corresponding service.
    return nil;
}

- (void) _nsib_setUsesPointIntegralizationForLayout: (BOOL) usesPointIntegralizationForLayout {
    _usesPointIntegralizationForLayout = usesPointIntegralizationForLayout;
}

#pragma mark - Constraint based layout

+ (BOOL) isCompatibleWithResponsiveScrolling {
    return NO;
}

- (void) addConstraint: (NSLayoutConstraint *) constraint {
    if (constraint == nil)
        return;
    if (_constraints == nil)
        _constraints = [[NSMutableArray alloc] init];
    if (![_constraints containsObject: constraint])
        [_constraints addObject: constraint];
    [self setNeedsUpdateConstraints: YES];
}

- (void) addConstraints: (NSArray *) constraints {
    for (NSLayoutConstraint *constraint in constraints)
        [self addConstraint: constraint];
}

- (void) removeConstraint: (NSLayoutConstraint *) constraint {
    if (constraint == nil || ![_constraints containsObject: constraint])
        return;
    [_constraints removeObject: constraint];
    [self setNeedsUpdateConstraints: YES];
}

- (void) removeConstraints: (NSArray *) constraints {
    for (NSLayoutConstraint *constraint in [[constraints copy] autorelease])
        [self removeConstraint: constraint];
}

- (NSArray *) constraints {
    return _constraints != nil ? [[_constraints copy] autorelease]
                               : [NSArray array];
}

- (NSArray *) constraintsAffectingLayoutForOrientation:
        (NSLayoutConstraintOrientation) orientation {
    // There is no constraint solver, so no constraint is known to affect the
    // layout of this view.
    return [NSArray array];
}

- (BOOL) hasAmbiguousLayout {
    return NO;
}

- (void) exerciseAmbiguityInLayout {
    // Without a constraint solver the layout is never ambiguous, so there is
    // no alternative frame to switch to.
}

- (BOOL) needsUpdateConstraints {
    return _needsUpdateConstraints;
}

- (void) setNeedsUpdateConstraints: (BOOL) flag {
    _needsUpdateConstraints = flag;
    if (flag)
        [self setNeedsLayout: YES];
}

- (void) updateConstraints {
    _needsUpdateConstraints = NO;
}

- (BOOL) needsLayout {
    return _needsLayout;
}

- (void) setNeedsLayout: (BOOL) flag {
    _needsLayout = flag;
    if (flag) {
        NSViewLayoutGeneration++;
        [_window setViewsNeedDisplay: YES];
    }
}

- (void) layout {
    _needsLayout = NO;
}

- (void) _updateConstraintsInSubtree {
    for (NSView *subview in [[_subviews copy] autorelease])
        [subview _updateConstraintsInSubtree];
    if (_needsUpdateConstraints)
        [self updateConstraints];
}

- (void) _layOutSubtree {
    if (_needsLayout)
        [self layout];
    if ([_layer needsLayout])
        [_layer layoutIfNeeded];
    for (NSView *subview in [[_subviews copy] autorelease])
        [subview _layOutSubtree];
}

// Laying out a view can change the constraints and frames of others, so this
// goes on until nothing changes.
- (void) layoutSubtreeIfNeeded {
    static BOOL layingOut = NO;

    if (layingOut)
        return;
    layingOut = YES;
    @try {
        for (int pass = 0; pass < 8; pass++) {
            NSUInteger generation = NSViewLayoutGeneration;
            [self _updateConstraintsInSubtree];
            NSLayoutEngineLayOutSubtree(self);
            [self _layOutSubtree];
            if (generation == NSViewLayoutGeneration)
                break;
        }
    } @finally {
        layingOut = NO;
    }
}

+ (NSUInteger) _layoutGeneration {
    return NSViewLayoutGeneration;
}

- (NSSize) intrinsicContentSize {
    return NSMakeSize(-1.0, -1.0); // NSViewNoIntrinsicMetric
}

- (void) invalidateIntrinsicContentSize {
    [self setNeedsLayout: YES];
}

- (NSSize) fittingSize {
    if (_translatesAutoresizingMaskIntoConstraints)
        return _frame.size;

    NSSize size = [self intrinsicContentSize];
    if (size.width < 0.0)
        size.width = 0.0;
    if (size.height < 0.0)
        size.height = 0.0;
    return size;
}

- (NSEdgeInsets) alignmentRectInsets {
    return NSEdgeInsetsMake(0, 0, 0, 0);
}

- (NSRect) alignmentRectForFrame: (NSRect) frame {
    NSEdgeInsets insets = [self alignmentRectInsets];
    BOOL flipped = [self isFlipped];

    frame.origin.x += insets.left;
    frame.size.width -= insets.left + insets.right;
    frame.origin.y += flipped ? insets.top : insets.bottom;
    frame.size.height -= insets.top + insets.bottom;
    return frame;
}

- (NSRect) frameForAlignmentRect: (NSRect) alignmentRect {
    NSEdgeInsets insets = [self alignmentRectInsets];
    BOOL flipped = [self isFlipped];

    alignmentRect.origin.x -= insets.left;
    alignmentRect.size.width += insets.left + insets.right;
    alignmentRect.origin.y -= flipped ? insets.top : insets.bottom;
    alignmentRect.size.height += insets.top + insets.bottom;
    return alignmentRect;
}

- (CGFloat) baselineOffsetFromBottom {
    return 0.0;
}

- (CGFloat) firstBaselineOffsetFromTop {
    return 0.0;
}

- (CGFloat) lastBaselineOffsetFromBottom {
    return [self baselineOffsetFromBottom];
}

// Anchors carry their view and attribute (Foundation's NSLayoutAnchor holds the
// item without retaining it, so caching them here makes no retain cycle).
#define NSVIEW_LAZY_ANCHOR(getter, ivar, cls, attr)                            \
    - (NSLayoutAnchor *) getter {                                              \
        if (ivar == nil)                                                       \
            ivar = (id) [[cls alloc] initWithItem: self                        \
                                        attribute: attr                        \
                                             name: nil];                       \
        return ivar;                                                           \
    }

NSVIEW_LAZY_ANCHOR(leadingAnchor, _leadingAnchor, NSLayoutXAxisAnchor, NSLayoutAttributeLeading)
NSVIEW_LAZY_ANCHOR(trailingAnchor, _trailingAnchor, NSLayoutXAxisAnchor, NSLayoutAttributeTrailing)
NSVIEW_LAZY_ANCHOR(leftAnchor, _leftAnchor, NSLayoutXAxisAnchor, NSLayoutAttributeLeft)
NSVIEW_LAZY_ANCHOR(rightAnchor, _rightAnchor, NSLayoutXAxisAnchor, NSLayoutAttributeRight)
NSVIEW_LAZY_ANCHOR(topAnchor, _topAnchor, NSLayoutYAxisAnchor, NSLayoutAttributeTop)
NSVIEW_LAZY_ANCHOR(bottomAnchor, _bottomAnchor, NSLayoutYAxisAnchor, NSLayoutAttributeBottom)
NSVIEW_LAZY_ANCHOR(centerXAnchor, _centerXAnchor, NSLayoutXAxisAnchor, NSLayoutAttributeCenterX)
NSVIEW_LAZY_ANCHOR(centerYAnchor, _centerYAnchor, NSLayoutYAxisAnchor, NSLayoutAttributeCenterY)
NSVIEW_LAZY_ANCHOR(firstBaselineAnchor, _firstBaselineAnchor, NSLayoutYAxisAnchor, NSLayoutAttributeFirstBaseline)

#undef NSVIEW_LAZY_ANCHOR

- (NSLayoutDimension *) widthAnchor {
    if (_widthAnchor == nil)
        _widthAnchor = [[NSLayoutDimension alloc] initWithItem: self
                                                     attribute: NSLayoutAttributeWidth
                                                          name: nil];
    return _widthAnchor;
}

- (NSLayoutDimension *) heightAnchor {
    if (_heightAnchor == nil)
        _heightAnchor = [[NSLayoutDimension alloc] initWithItem: self
                                                      attribute: NSLayoutAttributeHeight
                                                           name: nil];
    return _heightAnchor;
}

- (NSLayoutAnchor *) lastBaselineAnchor {
    // No ivar for it: anchors don't retain the view, so a fresh one is fine.
    return [[[NSLayoutYAxisAnchor alloc] initWithItem: self
                                            attribute: NSLayoutAttributeLastBaseline
                                                 name: nil] autorelease];
}

- (NSArray *) layoutGuides {
    return _layoutGuides != nil ? [[_layoutGuides copy] autorelease]
                                : [NSArray array];
}

- (void) addLayoutGuide: (NSLayoutGuide *) guide {
    if (guide == nil)
        return;
    if (_layoutGuides == nil)
        _layoutGuides = [[NSMutableArray alloc] init];
    if (![_layoutGuides containsObject: guide])
        [_layoutGuides addObject: guide];
    if ([guide respondsToSelector: @selector(setOwningView:)])
        [(id) guide setOwningView: self];
    [self setNeedsUpdateConstraints: YES];
}

#pragma mark - Gesture recognizers and touches

- (NSArray *) gestureRecognizers {
    return _gestureRecognizers != nil ? _gestureRecognizers : [NSArray array];
}

- (void) setGestureRecognizers: (NSArray *) recognizers {
    NSArray *copy = [recognizers copy];
    for (NSGestureRecognizer *old in _gestureRecognizers)
        if (![copy containsObject: old])
            [old _setView: nil];
    [_gestureRecognizers release];
    _gestureRecognizers = copy;
    for (NSGestureRecognizer *recognizer in _gestureRecognizers)
        [recognizer _setView: self];
}

- (void) addGestureRecognizer: (NSGestureRecognizer *) recognizer {
    if (recognizer == nil || [_gestureRecognizers containsObject: recognizer])
        return;
    NSView *previous = [recognizer view];
    if (previous != nil && previous != self)
        [previous removeGestureRecognizer: recognizer];
    NSArray *updated = _gestureRecognizers != nil
            ? [_gestureRecognizers arrayByAddingObject: recognizer]
            : [NSArray arrayWithObject: recognizer];
    [self setGestureRecognizers: updated];
}

- (void) removeGestureRecognizer: (NSGestureRecognizer *) recognizer {
    if (recognizer == nil || ![_gestureRecognizers containsObject: recognizer])
        return;
    NSMutableArray *updated = [_gestureRecognizers mutableCopy];
    [updated removeObject: recognizer];
    [self setGestureRecognizers: updated];
    [updated release];
}

/* Called by NSWindow before it delivers a mouse/magnify event to this view.
   Gives the enabled recognizers of this view and its superviews the event first.
   Returns YES if a recognizer that delays the event's button has just recognized
   its gesture, in which case the view must not receive the event itself. */
- (BOOL) _gestureRecognizersHandleEvent: (NSEvent *) event {
    SEL selector = NULL;
    NSInteger button = 0;
    BOOL isUp = NO, isMagnify = NO;

    switch ((int)[event type]) {
    case 1: selector = @selector(mouseDown:); break;
    case 2: selector = @selector(mouseUp:); isUp = YES; break;
    case 3: selector = @selector(rightMouseDown:); button = 1; break;
    case 4: selector = @selector(rightMouseUp:); button = 1; isUp = YES; break;
    case 6: selector = @selector(mouseDragged:); break;
    case 7: selector = @selector(rightMouseDragged:); button = 1; break;
    case 25: selector = @selector(otherMouseDown:); button = 2; break;
    case 26: selector = @selector(otherMouseUp:); button = 2; isUp = YES; break;
    case 27: selector = @selector(otherMouseDragged:); button = 2; break;
    case 30: selector = @selector(magnifyWithEvent:); isMagnify = YES; break;
    default: return NO; // scrollWheel and the rest have no recognizer entry point
    }

    BOOL consumed = NO;
    for (NSView *view = self; view != nil; view = [view superview]) {
        if (view->_gestureRecognizers == nil)
            continue;
        for (NSGestureRecognizer *recognizer in [[view->_gestureRecognizers copy] autorelease]) {
            if (![recognizer isEnabled])
                continue;
            NSGestureRecognizerState before = [recognizer state];
            if (before == NSGestureRecognizerStateFailed) {
                if (isUp)
                    [recognizer reset];
                continue;
            }
            [recognizer performSelector: selector withObject: event];
            NSGestureRecognizerState after = [recognizer state];
            if (before == NSGestureRecognizerStatePossible &&
                (after == NSGestureRecognizerStateBegan || after == NSGestureRecognizerStateEnded) &&
                [recognizer _delaysEventsForButton: button])
                consumed = YES;
            else if (isMagnify && after == NSGestureRecognizerStateBegan && [recognizer delaysMagnificationEvents])
                consumed = YES;
            if (after == NSGestureRecognizerStateEnded || after == NSGestureRecognizerStateCancelled ||
                (after == NSGestureRecognizerStateFailed && isUp))
                [recognizer reset];
        }
    }
    return consumed;
}

- (NSUInteger) allowedTouchTypes {
    return _allowedTouchTypes;
}

- (void) setAllowedTouchTypes: (NSUInteger) types {
    _allowedTouchTypes = types;
}

#pragma mark - Layer backing and misc properties

- (BOOL) allowsVibrancy {
    return NO;
}

- (BOOL) wantsUpdateLayer {
    return NO;
}

- (void) updateLayer {
    // Views that return YES from -wantsUpdateLayer override this.
}

- (BOOL) canDrawSubviewsIntoLayer {
    return _canDrawSubviewsIntoLayer;
}

- (void) setCanDrawSubviewsIntoLayer: (BOOL) flag {
    _canDrawSubviewsIntoLayer = flag;
}

- (BOOL) layerUsesCoreImageFilters {
    return _layerUsesCoreImageFilters;
}

- (void) setLayerUsesCoreImageFilters: (BOOL) flag {
    _layerUsesCoreImageFilters = flag;
}

- (BOOL) wantsBestResolutionOpenGLSurface {
    return _wantsBestResolutionOpenGLSurface;
}

- (void) setWantsBestResolutionOpenGLSurface: (BOOL) flag {
    _wantsBestResolutionOpenGLSurface = flag;
}

- (NSInteger) userInterfaceLayoutDirection {
    return _userInterfaceLayoutDirection;
}

- (void) setUserInterfaceLayoutDirection: (NSInteger) direction {
    if (_userInterfaceLayoutDirection == direction)
        return;
    _userInterfaceLayoutDirection = direction;
    [self setNeedsLayout: YES];
    [self setNeedsDisplay: YES];
}

- (void) viewDidChangeBackingProperties {
    // Override point, nothing to do by default.
}

- (void) viewDidChangeEffectiveAppearance {
    // Override point, nothing to do by default.
}

- (void) prepareForReuse {
    // Override point, nothing to do by default.
}

- (void) prepareContentInRect: (NSRect) rect {
    [self setPreparedContentRect: rect];
}

- (NSRect) preparedContentRect {
    return _preparedContentRect;
}

- (void) setPreparedContentRect: (NSRect) rect {
    _preparedContentRect = rect;
}

- (void) willOpenMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    // Override point, nothing to do by default.
}

#pragma mark - Backing and layer coordinate conversion

- (CGFloat) _backingScaleFactor {
    CGFloat scale = 1.0;
    if (_window != nil)
        scale = [_window userSpaceScaleFactor];
    return scale > 0.0 ? scale : 1.0;
}

- (NSPoint) convertPointToBacking: (NSPoint) point {
    CGFloat scale = [self _backingScaleFactor];
    return NSMakePoint(point.x * scale, point.y * scale);
}

- (NSPoint) convertPointFromBacking: (NSPoint) point {
    CGFloat scale = [self _backingScaleFactor];
    return NSMakePoint(point.x / scale, point.y / scale);
}

- (NSSize) convertSizeToBacking: (NSSize) size {
    CGFloat scale = [self _backingScaleFactor];
    return NSMakeSize(size.width * scale, size.height * scale);
}

- (NSSize) convertSizeFromBacking: (NSSize) size {
    CGFloat scale = [self _backingScaleFactor];
    return NSMakeSize(size.width / scale, size.height / scale);
}

- (NSRect) convertRectToBacking: (NSRect) rect {
    return NSMakeRect([self convertPointToBacking: rect.origin].x,
                      [self convertPointToBacking: rect.origin].y,
                      [self convertSizeToBacking: rect.size].width,
                      [self convertSizeToBacking: rect.size].height);
}

- (NSRect) convertRectFromBacking: (NSRect) rect {
    return NSMakeRect([self convertPointFromBacking: rect.origin].x,
                      [self convertPointFromBacking: rect.origin].y,
                      [self convertSizeFromBacking: rect.size].width,
                      [self convertSizeFromBacking: rect.size].height);
}

- (NSRect) backingAlignedRect: (NSRect) rect options: (NSAlignmentOptions) options {
    // Align in backing store pixels, then return to view coordinates.
    NSRect backing = [self convertRectToBacking: rect];
    backing = NSIntegralRectWithOptions(backing, options);
    return [self convertRectFromBacking: backing];
}

// The layer's coordinate space has the same bounds as the view (see
// configureLayerGeometry), so converting between the two is the identity.
- (NSPoint) convertPointToLayer: (NSPoint) point {
    return point;
}

- (NSPoint) convertPointFromLayer: (NSPoint) point {
    return point;
}

- (NSSize) convertSizeToLayer: (NSSize) size {
    return size;
}

- (NSSize) convertSizeFromLayer: (NSSize) size {
    return size;
}

- (NSRect) convertRectToLayer: (NSRect) rect {
    return rect;
}

- (NSRect) convertRectFromLayer: (NSRect) rect {
    return rect;
}

#pragma mark - Dragging sessions

- (NSDraggingSession *) beginDraggingSessionWithItems: (NSArray *) items
                                                event: (NSEvent *) event
                                               source: (id) source
{
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSDragPboard];
    NSMutableArray *types = [NSMutableArray array];
    NSMutableArray *writers = [NSMutableArray array];

    for (id draggingItem in items) {
        id writer = [draggingItem respondsToSelector: @selector(item)]
                ? [draggingItem performSelector: @selector(item)]
                : draggingItem;
        if (![writer respondsToSelector: @selector(writableTypesForPasteboard:)])
            continue;
        [writers addObject: writer];
        for (NSString *type in [writer writableTypesForPasteboard: pasteboard])
            if (![types containsObject: type])
                [types addObject: type];
    }

    [pasteboard declareTypes: types owner: nil];
    for (id writer in writers) {
        for (NSString *type in [writer writableTypesForPasteboard: pasteboard]) {
            id value = [writer respondsToSelector:
                                       @selector(pasteboardPropertyListForType:)]
                    ? [writer pasteboardPropertyListForType: type]
                    : nil;
            if ([value isKindOfClass: [NSData class]])
                [pasteboard setData: value forType: type];
            else if ([value isKindOfClass: [NSString class]])
                [pasteboard setString: value forType: type];
            else if (value != nil)
                [pasteboard setPropertyList: value forType: type];
        }
    }

    // There is no NSDraggingSession implementation, so the drag is performed
    // through the legacy drag manager using the first item's image, if any.
    NSImage *image = nil;
    NSPoint location = [event locationInWindow];
    id first = [items firstObject];
    if ([first respondsToSelector: @selector(draggingFrame)]) {
        NSRect frame = [[first valueForKey: @"draggingFrame"] rectValue];
        location = [self convertPoint: frame.origin toView: nil];
    }
    if ([first respondsToSelector: @selector(imageComponents)]) {
        id component = [[first performSelector: @selector(imageComponents)]
                firstObject];
        id contents = [component respondsToSelector: @selector(contents)]
                ? [component performSelector: @selector(contents)]
                : nil;
        if ([contents isKindOfClass: [NSImage class]])
            image = contents;
    }
    if (image != nil) {
        [[NSDraggingManager draggingManager] dragImage: image
                                                    at: location
                                                offset: NSZeroSize
                                                 event: event
                                            pasteboard: pasteboard
                                                source: source
                                             slideBack: YES];
    }

    return nil;
}

- (NSLayoutPriority) contentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        return _horizontalContentHuggingPriority;
    } else {
        return _verticalContentHuggingPriority;
    }
}

- (void) setContentHuggingPriority: (NSLayoutPriority) contentHuggingPriority forOrientation: (NSLayoutConstraintOrientation) orientation {
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        _horizontalContentHuggingPriority = contentHuggingPriority;
    } else {
        _verticalContentHuggingPriority = contentHuggingPriority;
    }
}

- (NSLayoutPriority) contentCompressionResistancePriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        return _horizontalContentCompressionResistancePriority;
    } else {
        return _verticalContentCompressionResistancePriority;
    }
}

- (void) setContentCompressionResistancePriority: (NSLayoutPriority) contentCompressionResistancePriority forOrientation: (NSLayoutConstraintOrientation) orientation {
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        _horizontalContentCompressionResistancePriority = contentCompressionResistancePriority;
    } else {
        _verticalContentCompressionResistancePriority = contentCompressionResistancePriority;
    }
}

@end

// Private AppKit API that Xcode's buttons call: whether controls in the view
// draw active (their window is main or key; key focus does not matter).
@implementation NSView (XcodeActiveAppearance)

- (BOOL) _hasActiveAppearanceIgnoringKeyFocus {
    NSWindow *window = [self window];
    return window == nil || [window isMainWindow] || [window isKeyWindow];
}

// Private AppKit API: drops the adaptor that registers the view's bindings
// with their editors. Darling's views keep none; Xcode's view controllers
// call this when they are invalidated.
- (void) _releaseBindingAdaptor {
}

@end
