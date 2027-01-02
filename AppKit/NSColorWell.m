/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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

#import "NSViewLayoutInternal.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSColorPanel.h>
#import <AppKit/NSColorWell.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSImage.h>
#import "NSCoder+AppKit.h"
#import <AppKit/NSController.h>
#import <AppKit/NSDragging.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSRaise.h>
#import <Foundation/NSKeyValueObserving.h>
#import <Foundation/NSKeyedArchiver.h>
#import "NSWeakOwner.h"

#pragma clang diagnostic ignored "-Wunguarded-availability-new" // AppKit itself is never older

// see +_exclusiveColorPanelOwner
static NSColorWell *exclusiveColorPanelOwner;

@implementation NSColorWell

// QUIRK: a well made for a style has the size 48 x 24, in the expanded style 72 x 24. Not documented. Evidence:
// black-box observation on macOS 26.7.3 and 27.3 (tier 2). Test: test_quirk_color_well_sizes in
// tests/appkit-controls-properties.m
- (NSSize) _styleSize {
    return NSMakeSize([self colorWellStyle] == NSColorWellStyleExpanded ? 72 : 48, 24);
}

+ (instancetype) colorWellWithStyle: (NSColorWellStyle) style {
    NSColorWell *well = [[[self alloc] initWithFrame: NSZeroRect] autorelease];
    [well setColorWellStyle: style];
    [well setFrameSize: [well _styleSize]];
    return well;
}

- (SEL) pulldownAction {
    return NS_EXTRA(NSColorWell, self)->_pulldownAction;
}

- (void) setPulldownAction: (SEL) action {
    NS_EXTRA(NSColorWell, self)->_pulldownAction = action;
}

- (id) pulldownTarget {
    return objc_loadWeak(&NS_EXTRA(NSColorWell, self)->_pulldownTarget);
}

- (void) setPulldownTarget: (id) target {
    storeWeakOwner(&NS_EXTRA(NSColorWell, self)->_pulldownTarget, target);
}

- (CGFloat) maximumLinearExposure {
    return NS_EXTRA(NSColorWell, self)->_maximumLinearExposureSet
            ? NS_EXTRA(NSColorWell, self)->_maximumLinearExposure : 1;
}

- (void) setMaximumLinearExposure: (CGFloat) exposure {
    // The color panel can currently select standard-dynamic-range colors only.
    if (exposure < 1)
        return;
    NS_EXTRA(NSColorWell, self)->_maximumLinearExposure = exposure;
    NS_EXTRA(NSColorWell, self)->_maximumLinearExposureSet = YES;
}

- (NSImage *) image {
    return NS_EXTRA(NSColorWell, self)->_image;
}

- (void) setImage: (NSImage *) image {
    [image retain];
    [NS_EXTRA(NSColorWell, self)->_image release];
    NS_EXTRA(NSColorWell, self)->_image = image;
    [self setNeedsDisplay: YES];
}

// See -[NSControl canBecomeKeyView].
- (BOOL) _tabsOnlyWithFullKeyboardAccess {
    return YES;
}

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

// A color well hugs like a plain view (observed on macOS 10.14.4 and 26.7.3).
- (NSLayoutPriority) _defaultContentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    return NSLayoutPriorityDefaultLow;
}


+ (void) initialize {
    // FIXME: need [NSObject setKeys:triggerChangeNotificationsForDependentKey:]

    // [self setKeys:[NSArray arrayWithObjects:@"color", @"something", nil]
    //   triggerChangeNotificationsForDependentKey:@"value"];
}

- (id) _replacementKeyPathForBinding: (id) binding {
    if ([binding isEqual: @"value"])
        return @"color";
    return [super _replacementKeyPathForBinding: binding];
}

// private
NSNotificationName _NSColorWellDidBecomeExclusiveNotification =
        @"_NSColorWellDidBecomeExclusiveNotification";

// The keys -initWithCoder: reads; there is no unkeyed form
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        NSUnimplementedMethod();
        return;
    }
    [super encodeWithCoder: coder];
    // replaces the control's value for a view without a cell
    [coder encodeBool: _isEnabled forKey: @"NSEnabled"];
    [coder encodeBool: !_isContinuous forKey: @"NSIsNotContinuous"];
    [coder encodeBool: _isBordered forKey: @"NSIsBordered"];
    [coder encodeObject: _color forKey: @"NSColor"];
    [coder encodeInteger: NS_EXTRA(NSColorWell, self)->_colorWellStyle forKey: @"NSColorWellStyle"];
    [coder encodeBool: [self supportsAlpha] forKey: @"NSColorWellSupportsAlpha"];
    if (NS_EXTRA(NSColorWell, self)->_maximumLinearExposureSet)
        [coder encodeDouble: NS_EXTRA(NSColorWell, self)->_maximumLinearExposure
                     forKey: @"DarlingMaximumLinearExposure"];
    [coder encodeObject: NS_EXTRA(NSColorWell, self)->_image forKey: @"NSColorWellImage"];
    [coder encodeConditionalObject: [self pulldownTarget] forKey: @"DarlingPulldownTarget"];
    if ([self pulldownAction] != NULL)
        [coder encodeObject: NSStringFromSelector([self pulldownAction]) forKey: @"NSColorWellPullDownAction"];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        _isEnabled = [keyed decodeBoolForKey: @"NSEnabled"];
        _isContinuous = ![keyed decodeBoolForKey: @"NSIsNotContinuous"];
        _isBordered = [keyed decodeBoolForKey: @"NSIsBordered"];
        _color = [[keyed decodeObjectForKey: @"NSColor"] retain];
        _doesNotSupportAlpha = [keyed containsValueForKey: @"NSColorWellSupportsAlpha"] &&
                               ![keyed decodeBoolForKey: @"NSColorWellSupportsAlpha"];
        NS_EXTRA(NSColorWell, self)->_image = [[keyed decodeObjectForKey: @"NSColorWellImage"] retain];
        if ([keyed containsValueForKey: @"DarlingMaximumLinearExposure"]) {
            NS_EXTRA(NSColorWell, self)->_maximumLinearExposureSet = YES;
            NS_EXTRA(NSColorWell, self)->_maximumLinearExposure =
                    [keyed decodeDoubleForKey: @"DarlingMaximumLinearExposure"];
        }
        storeWeakOwner(&NS_EXTRA(NSColorWell, self)->_pulldownTarget,
                       [keyed decodeObjectForKey: @"DarlingPulldownTarget"]);
        NSString *actionName = [keyed decodeObjectForKey: @"NSColorWellPullDownAction"];
        if (actionName != nil)
            NS_EXTRA(NSColorWell, self)->_pulldownAction = NSSelectorFromString(actionName);
        // written by macOS 26.7.3 only when the style is not the default (probe p770.m of batch 12a in
        // mac-probes/cristim)
        if ([keyed containsValueForKey: @"NSColorWellStyle"])
            NS_EXTRA(NSColorWell, self)->_colorWellStyle = (NSColorWellStyle) [keyed decodeIntegerForKey: @"NSColorWellStyle"];
    } else {
        NSInteger version = [coder versionForClassName: @"NSColorWell"];
        char bordered = 0, notContinuous = 0, unknown = 0;
        id color = nil;

        // Layouts per class version as recorded from Mac archives. Bytes whose meaning is
        // unknown are read and dropped; enabled state is not archived here.
        if (version >= 17) {
            [coder decodeValuesOfObjCTypes: "c", &unknown];
            [coder decodeValuesOfObjCTypes: "c", &bordered];
            [coder decodeValuesOfObjCTypes: "c", &notContinuous];
            color = [[coder decodeObject] retain];
        } else if (version >= 1) {
            [coder decodeValuesOfObjCTypes: "@cc", &color, &bordered, &unknown];
        } else {
            color = [[coder decodeNXColor] retain];
            [coder decodeValuesOfObjCTypes: "cc", &bordered, &unknown];
        }

        _isEnabled = YES;
        _isContinuous = !notContinuous;
        _isBordered = bordered != 0;
        _color = color != nil ? color : [[NSColor whiteColor] copy];
    }
    return self;
}

- (instancetype) initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    _isEnabled = YES;
    _isContinuous = YES;
    _isBordered = YES;
    _color = [[NSColor whiteColor] copy];

    [[NSNotificationCenter defaultCenter]
            addObserver: self
               selector: @selector(colorPanelWillClose:)
                   name: NSWindowWillCloseNotification
                 object: [NSColorPanel sharedColorPanel]];
    [[NSNotificationCenter defaultCenter]
            addObserver: self
               selector: @selector(colorWellDidBecomeExclusive:)
                   name: _NSColorWellDidBecomeExclusiveNotification
                 object: nil];

    [self registerForDraggedTypes: [NSArray arrayWithObject: NSColorPboardType]];

    return self;
}

- (void) awakeFromNib {
    // this should be moved the nib initWithCoder:
    [[NSNotificationCenter defaultCenter]
            addObserver: self
               selector: @selector(colorPanelWillClose:)
                   name: NSWindowWillCloseNotification
                 object: [NSColorPanel sharedColorPanel]];
    [[NSNotificationCenter defaultCenter]
            addObserver: self
               selector: @selector(colorWellDidBecomeExclusive:)
                   name: _NSColorWellDidBecomeExclusiveNotification
                 object: nil];
    [self registerForDraggedTypes: [NSArray arrayWithObject: NSColorPboardType]];
}

// The property starts as NSColorWellStyleDefault (the side storage starts zeroed) and any value is stored, one that
// is not a case included, as on macOS 26.7.3 (probe p770.m of batch 12a in mac-probes/cristim).
- (NSColorWellStyle) colorWellStyle {
    return NS_EXTRA(NSColorWell, self)->_colorWellStyle;
}

- (void) setColorWellStyle: (NSColorWellStyle) style {
    NS_EXTRA(NSColorWell, self)->_colorWellStyle = style;
    [self setNeedsDisplay: YES];
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSColorWell, self)) {
        storeWeakOwner(&NS_EXTRA(NSColorWell, self)->_pulldownTarget, nil);
        [NS_EXTRA(NSColorWell, self)->_image release];
    }
    NS_EXTRA_FREE(NSColorWell, self);
    if (exclusiveColorPanelOwner == self)
        exclusiveColorPanelOwner = nil;
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_color release];
    [super dealloc];
}

- (void) colorWellDidBecomeExclusive: (NSNotification *) note {
    if ([note object] != self)
        [self deactivate];
}

- (void) colorPanelWillClose: (NSNotification *) note {
    if ([self isActive])
        [self deactivate];
}

- (BOOL) isContinuous {
    return _isContinuous;
}

- (void) setContinuous: (BOOL) flag {
    _isContinuous = flag;
}

- (id) target {
    return _target;
}

- (void) setTarget: (id) target {
    _target = target;
}

- (SEL) action {
    return _action;
}

- (void) setAction: (SEL) action {
    _action = action;
}

- (BOOL) isEnabled {
    return _isEnabled;
}

- (void) setEnabled: (BOOL) flag {
    _isEnabled = flag;
    [self setNeedsDisplay: YES];
}

- (NSColor *) color {
    return _color;
}

- (BOOL) isBordered {
    return _isBordered;
}

- (BOOL) isActive {
    return _isActive && [self isEnabled];
}

- (void) setColor: (NSColor *) color {
    if (NSIsControllerMarker(color))
        return [self setColor: [NSColor blackColor]];

    if ([_color isEqual: color]) {
        return;
    }

    color = [color retain];
    [_color release];
    _color = color;

    if ([self isActive] && color != nil) {
        // Pass it on.
        _notifyingColorPanel = YES;
        [[NSColorPanel sharedColorPanel] setColor: color];
        _notifyingColorPanel = NO;
    }
    [self setNeedsDisplay: YES];
}

- (void) setBordered: (BOOL) flag {
    _isBordered = flag;
    [self setNeedsDisplay: YES];
}

- (BOOL) supportsAlpha {
    return !_doesNotSupportAlpha;
}

- (void) setSupportsAlpha: (BOOL) supportsAlpha {
    _doesNotSupportAlpha = !supportsAlpha;
    if (_isActive)
        [[NSColorPanel sharedColorPanel] setShowsAlpha: supportsAlpha];
}

// The active popover-style well that has the color panel to itself, or nil. Wells that show the
// color panel directly are not recorded (observed on macOS 26.7.3).
// Test: tests/appkit-popover-color-well.m.
+ (NSColorWell *) _exclusiveColorPanelOwner {
    return exclusiveColorPanelOwner;
}

// Whether activating the well orders the color panel front; a popover-style well shows its
// popover instead.
- (BOOL) _activationShowsColorPanel {
    return YES;
}

- (void) activate: (BOOL) exclusive {
    if (_isActive == YES) {
        return;
    }

    if (exclusive) {
        NSNotification *notification = [NSNotification
                notificationWithName: _NSColorWellDidBecomeExclusiveNotification
                              object: self];

        [[NSNotificationQueue defaultQueue]
                enqueueNotification: notification
                       postingStyle: NSPostNow
                       coalesceMask: NSNotificationCoalescingOnName
                           forModes: nil];
    }
    // Update the color panel with our color.
    [[NSColorPanel sharedColorPanel] setShowsAlpha: [self supportsAlpha]];
    [[NSColorPanel sharedColorPanel] setColor: [self color]];

    if ([self _activationShowsColorPanel])
        [NSApp orderFrontColorPanel: self];
    else if (exclusive)
        exclusiveColorPanelOwner = self;
    // Only now: giving the panel our color is no pick, and macOS sends no action
    // for it (hosted run 53091982784).
    [[NSNotificationCenter defaultCenter]
            addObserver: self
               selector: @selector(changeColorWhenActive:)
                   name: NSColorPanelColorDidChangeNotification
                 object: [NSColorPanel sharedColorPanel]];
    _isActive = YES;
    [self setNeedsDisplay: YES];
}

- (void) deactivate {
    if (_isActive == NO)
        return;

    _isActive = NO;
    if (exclusiveColorPanelOwner == self)
        exclusiveColorPanelOwner = nil;
    [[NSNotificationCenter defaultCenter]
            removeObserver: self
                      name: NSColorPanelColorDidChangeNotification
                    object: [NSColorPanel sharedColorPanel]];
    [self setNeedsDisplay: YES];
}

- (void) changeColorWhenActive: (NSNotification *) note {
    if (_notifyingColorPanel == NO) {
        [self setColor: [[note object] color]];
        [self sendAction: _action to: _target];
    }
}

- (BOOL) isOpaque {
    return [[self graphicsStyle] colorWellSwatchPathInRect: _bounds] == nil;
}

- (void) drawWellInside: (NSRect) rect {
    NSBezierPath *shape = [[self graphicsStyle] colorWellSwatchPathInRect: rect];

    if (shape == nil) {
        [_color drawSwatchInRect: rect];
        return;
    }
    [NSGraphicsContext saveGraphicsState];
    [shape addClip];
    [_color drawSwatchInRect: rect];
    [NSGraphicsContext restoreGraphicsState];
}

// The part of an expanded well that shows the color panel, next to the one that pulls down.
- (NSRect) _panelButtonRect {
    NSRect rect = [self bounds];
    CGFloat width = MIN(24, NSWidth(rect) / 2);
    return NSMakeRect(NSMaxX(rect) - width, NSMinY(rect), width, NSHeight(rect));
}

- (void) drawRect: (NSRect) rect {
    rect = _bounds;
    NSColorWellStyle style = NS_EXTRA(NSColorWell, self)->_colorWellStyle;
    if (style == NSColorWellStyleMinimal) {
        [self drawWellInside: NSInsetRect(rect, 1, 1)];
        return;
    }
    if (style == NSColorWellStyleExpanded) {
        NSRect button = [self _panelButtonRect];
        NSImage *image = [self image] ?: [NSImage imageNamed: NSImageNameColorPanel];
        NSRect box = NSInsetRect(button, 4, 4);
        NSSize size = [image size];

        if (size.width > 0 && size.height > 0 && !NSIsEmptyRect(box)) {
            CGFloat scale = MIN(1, MIN(NSWidth(box) / size.width, NSHeight(box) / size.height));

            size = NSMakeSize(size.width * scale, size.height * scale);
            [image drawInRect: NSMakeRect(NSMidX(box) - size.width / 2, NSMidY(box) - size.height / 2, size.width, size.height)
                     fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: [self isEnabled] ? 1 : 0.5
               respectFlipped: YES hints: nil];
        }
        rect.size.width -= NSWidth(button);
    }

    rect = [[self graphicsStyle] drawColorWellBorderInRect: rect
                                                   enabled: [self isEnabled]
                                                  bordered: [self isBordered]
                                                    active: [self isActive]];

    [self drawWellInside: rect];
}

- (void) takeColorFrom: (id) sender {
    [self setColor: [sender color]];
}

- (void) mouseDown: (NSEvent *) event {

    if (![self isEnabled]) {
        return;
    }

    NSColorWellStyle style = [self colorWellStyle];
    if (style == NSColorWellStyleMinimal || style == NSColorWellStyleExpanded) {
        NSPoint location = [self convertPoint: [event locationInWindow] fromView: nil];
        BOOL pullsDown = style == NSColorWellStyleMinimal || !NSPointInRect(location, [self _panelButtonRect]);

        // GUESS: documented is that a small picker of the system's pops up if there is no pull-down action. Without
        // one here, the color panel is shown instead.
        if (pullsDown && [self pulldownAction] != NULL)
            [self sendAction: [self pulldownAction] to: [self pulldownTarget]];
        else if ([self isActive])
            [self deactivate];
        else
            [self activate: YES];
        return;
    }

    if ([self isBordered]) {
        /*
         * Bordered color wells have interesting logic:

         o If the user clicks and drags in the swatch then they
         can drag a color out - and the well becomes disabled

         o If the user clicks on the border and drags then the control
         activates or not depending on whether the mouse is within the
         control or not

         o If the user simply clicks in the swatch or the border
         the well is toggled between active and inactive states
        */
        BOOL wasActive = [self isActive];
        NSPoint point = [self convertPoint: [event locationInWindow]
                                  fromView: nil];
        BOOL mouseInBorder = !NSMouseInRect(point, NSInsetRect(_bounds, 8, 8),
                                            [self isFlipped]);
        BOOL canStartDrag = !mouseInBorder;
        if (mouseInBorder) {
            // Toggle the initial state.
            if (wasActive)
                [self deactivate];
            else
                [self activate: YES];
        }

        BOOL shouldStartDrag = NO;
        do {
            event = [[self window]
                    nextEventMatchingMask: NSLeftMouseUpMask |
                                           NSLeftMouseDraggedMask];
            point = [self convertPoint: [event locationInWindow] fromView: nil];
            BOOL mouseInBounds =
                    NSMouseInRect(point, _bounds, [self isFlipped]);
            if ([event type] == NSLeftMouseDragged) {
                if (canStartDrag) {
                    // Get dragging the color.
                    shouldStartDrag = YES;
                } else {
                    // Toggle the state based on where the cursor is.
                    if (mouseInBounds) {
                        if (wasActive) {
                            [self deactivate];
                        } else {
                            [self activate: YES];
                        }
                    } else {
                        if (wasActive) {
                            [self activate: YES];
                        } else {
                            [self deactivate];
                        }
                    }
                }
            } else if (mouseInBounds) {
                // Just toggle the state.
                if (wasActive) {
                    [self deactivate];
                } else {
                    [self activate: YES];
                }
            }
        } while ([event type] != NSLeftMouseUp && shouldStartDrag == NO);

        if (shouldStartDrag == NO) {
            if ([self isActive] == YES) {
                if (!([event modifierFlags] & NSShiftKeyMask)) {
                    [self activate: YES];
                }
                [[NSColorPanel sharedColorPanel] setColor: [self color]];
                [NSApp orderFrontColorPanel: self];
            }
            return;
        } else {
            // We're going to drag a swatch so deactivate (like Cocoa)
            [self deactivate];
        }
    }

    [NSColorPanel dragColor: _color withEvent: event fromView: self];
}

- (NSDragOperation) draggingSourceOperationMaskForLocal: (BOOL) isLocal {
    return NSDragOperationCopy;
}

- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>) sender {
    return NSDragOperationCopy;
}

- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) sender {
    return NSDragOperationCopy;
}

- (BOOL) prepareForDragOperation: (id<NSDraggingInfo>) sender {
    return YES;
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) sender {
    NSPasteboard *pboard = [sender draggingPasteboard];
    NSColor *color = [NSColor colorFromPasteboard: pboard];

    [self setColor: color];
    [self sendAction: _action to: _target];

    return YES;
}

@end
