/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2010 Markus Hitter <mah@jump-ing.de>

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

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/Foundation.h>
#import <CoreGraphics/CGEventTypes.h>

@class NSEvent, NSWindow, NSGraphicsContext, NSTrackingArea, NSView, NSSet;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, NSEventType) {
    NSEventTypeLeftMouseDown = 1,

    NSEventTypeLeftMouseUp = 2,

    NSEventTypeRightMouseDown = 3,

    NSEventTypeRightMouseUp = 4,

    NSEventTypeMouseMoved = 5,

    NSEventTypeLeftMouseDragged = 6,

    NSEventTypeRightMouseDragged = 7,

    NSEventTypeMouseEntered = 8,

    NSEventTypeMouseExited = 9,

    NSEventTypeKeyDown = 10,

    NSEventTypeKeyUp = 11,

    NSEventTypeFlagsChanged = 12,

    NSEventTypeAppKitDefined = 13,

    NSEventTypeSystemDefined = 14,

    NSEventTypeApplicationDefined = 15,

    NSEventTypePeriodic = 16,

    NSEventTypeCursorUpdate = 17,

    NSEventTypeRotate = 18,

    NSEventTypeBeginGesture = 19,

    NSEventTypeEndGesture = 20,

    NSEventTypeScrollWheel = 22,

    // Graphics tablets: the CGEvent types of the same number. A pointer event carries the
    // pressure, tilt, rotation and button state in the tablet accessors below; a proximity event
    // describes the tool that entered or left the tablet.
    NSEventTypeTabletPoint = 23,
    NSEventTypeTabletProximity = 24,

    NSEventTypeOtherMouseDown = 25,

    NSEventTypeOtherMouseUp = 26,

    NSEventTypeOtherMouseDragged = 27,

    NSEventTypeGesture = 29,

    NSEventTypeMagnify = 30,

    NSEventTypeSwipe = 31,

    NSEventTypeSmartMagnify = 32,

    NSEventTypeQuickLook = 33,

    // Force Touch trackpads (macOS 10.10.3); see -stage and -pressure.
    NSEventTypePressure = 34,

    // A touch screen; see NSTouch.h.
    NSEventTypeDirectTouch = 37,
};

// Names used before the modern spellings; plain constants, so Swift does not see them.
enum {
    NSLeftMouseDown = 1,
    NSLeftMouseUp = 2,
    NSRightMouseDown = 3,
    NSRightMouseUp = 4,
    NSMouseMoved = 5,
    NSLeftMouseDragged = 6,
    NSRightMouseDragged = 7,
    NSMouseEntered = 8,
    NSMouseExited = 9,
    NSKeyDown = 10,
    NSKeyUp = 11,
    NSFlagsChanged = 12,
    NSAppKitDefined = 13,
    NSSystemDefined = 14,
    NSApplicationDefined = 15,
    NSPeriodic = 16,
    NSCursorUpdate = 17,
    NSScrollWheel = 22,
    NSTabletPoint = 23,
    NSTabletProximity = 24,
    NSOtherMouseDown = 25,
    NSOtherMouseUp = 26,
    NSOtherMouseDragged = 27,

    // Cocotron-private; numbered where AppKit defines no event type.
    NSAppKitSystem = 100,
    NSPlatformSpecific = 21,
    NSPlatformSpecificDisplayEvent = 28,
};

typedef NS_OPTIONS(unsigned long long, NSEventMask) {
    NSEventMaskLeftMouseDown = 1ULL << NSEventTypeLeftMouseDown,
    NSEventMaskLeftMouseUp = 1ULL << NSEventTypeLeftMouseUp,
    NSEventMaskRightMouseDown = 1ULL << NSEventTypeRightMouseDown,
    NSEventMaskRightMouseUp = 1ULL << NSEventTypeRightMouseUp,
    NSEventMaskMouseMoved = 1ULL << NSEventTypeMouseMoved,
    NSEventMaskLeftMouseDragged = 1ULL << NSEventTypeLeftMouseDragged,
    NSEventMaskRightMouseDragged = 1ULL << NSEventTypeRightMouseDragged,
    NSEventMaskMouseEntered = 1ULL << NSEventTypeMouseEntered,
    NSEventMaskMouseExited = 1ULL << NSEventTypeMouseExited,
    NSEventMaskKeyDown = 1ULL << NSEventTypeKeyDown,
    NSEventMaskKeyUp = 1ULL << NSEventTypeKeyUp,
    NSEventMaskFlagsChanged = 1ULL << NSEventTypeFlagsChanged,
    NSEventMaskPeriodic = 1ULL << NSEventTypePeriodic,
    NSEventMaskCursorUpdate = 1ULL << NSEventTypeCursorUpdate,
    NSEventMaskScrollWheel = 1ULL << NSEventTypeScrollWheel,
    NSEventMaskTabletPoint = 1ULL << NSEventTypeTabletPoint,
    NSEventMaskTabletProximity = 1ULL << NSEventTypeTabletProximity,
    NSEventMaskApplicationDefined = 1ULL << NSEventTypeApplicationDefined,
    NSEventMaskAppKitDefined = 1ULL << NSEventTypeAppKitDefined,
    NSEventMaskOtherMouseDown = 1ULL << NSEventTypeOtherMouseDown,
    NSEventMaskOtherMouseUp = 1ULL << NSEventTypeOtherMouseUp,
    NSEventMaskOtherMouseDragged = 1ULL << NSEventTypeOtherMouseDragged,
    NSEventMaskRotate = 1ULL << NSEventTypeRotate,
    NSEventMaskBeginGesture = 1ULL << NSEventTypeBeginGesture,
    NSEventMaskEndGesture = 1ULL << NSEventTypeEndGesture,
    NSEventMaskGesture = 1ULL << NSEventTypeGesture,
    NSEventMaskMagnify = 1ULL << NSEventTypeMagnify,
    NSEventMaskSwipe = 1ULL << NSEventTypeSwipe,
    NSEventMaskSmartMagnify = 1ULL << NSEventTypeSmartMagnify,
    NSEventMaskPressure = 1ULL << NSEventTypePressure,
    NSEventMaskDirectTouch = 1ULL << NSEventTypeDirectTouch,
    NSEventMaskAny = NSUIntegerMax,
};

// Pre-10.12 spellings. NSAnyEventMask is AppKit's NSEventMaskAny.
static const NSEventMask NSLeftMouseDownMask = NSEventMaskLeftMouseDown;
static const NSEventMask NSLeftMouseUpMask = NSEventMaskLeftMouseUp;
static const NSEventMask NSRightMouseDownMask = NSEventMaskRightMouseDown;
static const NSEventMask NSRightMouseUpMask = NSEventMaskRightMouseUp;
static const NSEventMask NSMouseMovedMask = NSEventMaskMouseMoved;
static const NSEventMask NSLeftMouseDraggedMask = NSEventMaskLeftMouseDragged;
static const NSEventMask NSRightMouseDraggedMask = NSEventMaskRightMouseDragged;
static const NSEventMask NSMouseEnteredMask = NSEventMaskMouseEntered;
static const NSEventMask NSMouseExitedMask = NSEventMaskMouseExited;
static const NSEventMask NSKeyDownMask = NSEventMaskKeyDown;
static const NSEventMask NSKeyUpMask = NSEventMaskKeyUp;
static const NSEventMask NSFlagsChangedMask = NSEventMaskFlagsChanged;
static const NSEventMask NSPeriodicMask = NSEventMaskPeriodic;
static const NSEventMask NSCursorUpdateMask = NSEventMaskCursorUpdate;
static const NSEventMask NSScrollWheelMask = NSEventMaskScrollWheel;
static const NSEventMask NSTabletPointMask = NSEventMaskTabletPoint;
static const NSEventMask NSTabletProximityMask = NSEventMaskTabletProximity;
static const NSEventMask NSApplicationDefinedMask = NSEventMaskApplicationDefined;
static const NSEventMask NSAppKitDefinedMask = NSEventMaskAppKitDefined;
static const NSEventMask NSOtherMouseDownMask = NSEventMaskOtherMouseDown;
static const NSEventMask NSOtherMouseUpMask = NSEventMaskOtherMouseUp;
static const NSEventMask NSOtherMouseDraggedMask = NSEventMaskOtherMouseDragged;
static const NSEventMask NSAnyEventMask = NSEventMaskAny;
static const NSEventMask NSPlatformSpecificDisplayMask =
        1ULL << NSPlatformSpecificDisplayEvent;

typedef NS_OPTIONS(NSUInteger, NSEventModifierFlags) {
    NSEventModifierFlagCapsLock = 1 << 16,
    NSEventModifierFlagShift = 1 << 17,
    NSEventModifierFlagControl = 1 << 18,
    NSEventModifierFlagOption = 1 << 19,
    NSEventModifierFlagCommand = 1 << 20,
    NSEventModifierFlagNumericPad = 1 << 21,
    NSEventModifierFlagHelp = 1 << 22,
    NSEventModifierFlagFunction = 1 << 23,
    NSEventModifierFlagDeviceIndependentFlagsMask = 0xffff0000UL
} NS_SWIFT_NAME(NSEvent.ModifierFlags);

// Pre-10.12 spellings.
static const NSEventModifierFlags NSAlphaShiftKeyMask = NSEventModifierFlagCapsLock;
static const NSEventModifierFlags NSShiftKeyMask = NSEventModifierFlagShift;
static const NSEventModifierFlags NSControlKeyMask = NSEventModifierFlagControl;
static const NSEventModifierFlags NSAlternateKeyMask = NSEventModifierFlagOption;
static const NSEventModifierFlags NSCommandKeyMask = NSEventModifierFlagCommand;
static const NSEventModifierFlags NSNumericPadKeyMask = NSEventModifierFlagNumericPad;
static const NSEventModifierFlags NSHelpKeyMask = NSEventModifierFlagHelp;
static const NSEventModifierFlags NSFunctionKeyMask = NSEventModifierFlagFunction;
static const NSEventModifierFlags NSDeviceIndependentModifierFlagsMask =
        NSEventModifierFlagDeviceIndependentFlagsMask;

enum : unsigned int {
    NSUpArrowFunctionKey = 0xF700,
    NSDownArrowFunctionKey = 0xF701,
    NSLeftArrowFunctionKey = 0xF702,
    NSRightArrowFunctionKey = 0xF703,
    NSF1FunctionKey = 0xF704,
    NSF2FunctionKey = 0xF705,
    NSF3FunctionKey = 0xF706,
    NSF4FunctionKey = 0xF707,
    NSF5FunctionKey = 0xF708,
    NSF6FunctionKey = 0xF709,
    NSF7FunctionKey = 0xF70A,
    NSF8FunctionKey = 0xF70B,
    NSF9FunctionKey = 0xF70C,
    NSF10FunctionKey = 0xF70D,
    NSF11FunctionKey = 0xF70E,
    NSF12FunctionKey = 0xF70F,
    NSF13FunctionKey = 0xF710,
    NSF14FunctionKey = 0xF711,
    NSF15FunctionKey = 0xF712,
    NSF16FunctionKey = 0xF713,
    NSF17FunctionKey = 0xF714,
    NSF18FunctionKey = 0xF715,
    NSF19FunctionKey = 0xF716,
    NSF20FunctionKey = 0xF717,
    NSF21FunctionKey = 0xF718,
    NSF22FunctionKey = 0xF719,
    NSF23FunctionKey = 0xF71A,
    NSF24FunctionKey = 0xF71B,
    NSF25FunctionKey = 0xF71C,
    NSF26FunctionKey = 0xF71D,
    NSF27FunctionKey = 0xF71E,
    NSF28FunctionKey = 0xF71F,
    NSF29FunctionKey = 0xF720,
    NSF30FunctionKey = 0xF721,
    NSF31FunctionKey = 0xF722,
    NSF32FunctionKey = 0xF723,
    NSF33FunctionKey = 0xF724,
    NSF34FunctionKey = 0xF725,
    NSF35FunctionKey = 0xF726,
    NSInsertFunctionKey = 0xF727,
    NSDeleteFunctionKey = 0xF728,
    NSHomeFunctionKey = 0xF729,
    NSBeginFunctionKey = 0xF72A,
    NSEndFunctionKey = 0xF72B,
    NSPageUpFunctionKey = 0xF72C,
    NSPageDownFunctionKey = 0xF72D,
    NSPrintScreenFunctionKey = 0xF72E,
    NSScrollLockFunctionKey = 0xF72F,
    NSPauseFunctionKey = 0xF730,
    NSSysReqFunctionKey = 0xF731,
    NSBreakFunctionKey = 0xF732,
    NSResetFunctionKey = 0xF733,
    NSStopFunctionKey = 0xF734,
    NSMenuFunctionKey = 0xF735,
    NSUserFunctionKey = 0xF736,
    NSSystemFunctionKey = 0xF737,
    NSPrintFunctionKey = 0xF738,
    NSClearLineFunctionKey = 0xF739,
    NSClearDisplayFunctionKey = 0xF73A,
    NSInsertLineFunctionKey = 0xF73B,
    NSDeleteLineFunctionKey = 0xF73C,
    NSInsertCharFunctionKey = 0xF73D,
    NSDeleteCharFunctionKey = 0xF73E,
    NSPrevFunctionKey = 0xF73F,
    NSNextFunctionKey = 0xF740,
    NSSelectFunctionKey = 0xF741,
    NSExecuteFunctionKey = 0xF742,
    NSUndoFunctionKey = 0xF743,
    NSRedoFunctionKey = 0xF744,
    NSFindFunctionKey = 0xF745,
    NSHelpFunctionKey = 0xF746,
    NSModeSwitchFunctionKey = 0xF747
};

enum { NSApplicationActivated = 0, NSApplicationDeactivated = 1 };

typedef NS_ENUM(short, NSEventSubtype) {
    NSEventSubtypeMouseEvent = 0,
    NSEventSubtypeTabletPoint = 1,
    NSEventSubtypeTabletProximity = 2,
    NSEventSubtypeTouch = 3,
};

enum {
    NSMouseEventSubtype = NSEventSubtypeMouseEvent,
    NSTabletPointEventSubtype = NSEventSubtypeTabletPoint,
    NSTabletProximityEventSubtype = NSEventSubtypeTabletProximity,
    NSTouchEventSubtype = NSEventSubtypeTouch,
};

// How a Force Touch trackpad's pressure gesture behaves (see
// NSPressureConfiguration).
typedef NS_ENUM(NSInteger, NSPressureBehavior) {
    NSPressureBehaviorUnknown = -1,
    NSPressureBehaviorPrimaryDefault = 0,
    NSPressureBehaviorPrimaryClick = 1,
    NSPressureBehaviorPrimaryGeneric = 2,
    NSPressureBehaviorPrimaryAccelerator = 3,
    NSPressureBehaviorPrimaryDeepClick = 5,
    NSPressureBehaviorPrimaryDeepDrag = 6,
};

typedef NS_OPTIONS(NSUInteger, NSEventPhase) {
    NSEventPhaseNone = 0,
    NSEventPhaseBegan = 0x1 << 0,
    NSEventPhaseStationary = 0x1 << 1,
    NSEventPhaseChanged = 0x1 << 2,
    NSEventPhaseEnded = 0x1 << 3,
    NSEventPhaseCancelled = 0x1 << 4,
    NSEventPhaseMayBegin = 0x1 << 5,
} NS_SWIFT_NAME(NSEvent.Phase);

typedef NS_ENUM(NSUInteger, NSPointingDeviceType) {
    NSPointingDeviceTypeUnknown = 0,
    NSPointingDeviceTypePen = 1,
    NSPointingDeviceTypeCursor = 2,
    NSPointingDeviceTypeEraser = 3,
};

typedef NS_OPTIONS(NSUInteger, NSEventButtonMask) {
    NSEventButtonMaskPenTip = 1,
    NSEventButtonMaskPenLowerSide = 2,
    NSEventButtonMaskPenUpperSide = 4,
};

typedef NS_ENUM(NSInteger, NSEventGestureAxis) {
    NSEventGestureAxisNone = 0,
    NSEventGestureAxisHorizontal,
    NSEventGestureAxisVertical,
};

typedef NS_OPTIONS(NSUInteger, NSEventSwipeTrackingOptions) {
    NSEventSwipeTrackingLockDirection = 0x1 << 0,
    NSEventSwipeTrackingClampGestureAmount = 0x1 << 1,
};

// Legacy ObjC ABI (i386): instance size must stay 0x3c, Apple's; an
// application's subclass is laid out right after it. New state goes to a
// side structure, never to a larger ivar block.
@interface NSEvent : NSObject <NSCopying> {
    NSEventType _type;
    NSPoint _locationInWindow;
    NSEventModifierFlags _modifierFlags;
    NS_LEGACY_IVAR_PAD(_NSEventReserved1, 4)
    NSTimeInterval _timestamp;
    NSInteger _windowNumber;
    NS_LEGACY_IVAR_PAD(_NSEventReserved2, 20)
    NS_EXTRA_IVARS_BEGIN(NSEvent)
        // The CGEvent and the Carbon event the event was made from or taken from the queue
        // as, or NULL
        CGEventRef _cgEvent;
        void *_eventRef;
        NSGraphicsContext *_context;
    NS_EXTRA_IVARS_END(NSEvent)
}

@property(class, readonly) NSPoint mouseLocation;
@property (class, readonly) NSEventModifierFlags modifierFlags;
@property(class, readonly) NSUInteger pressedMouseButtons;
@property(class, readonly) NSTimeInterval doubleClickInterval;

#if __BLOCKS__
+ (nullable id) addLocalMonitorForEventsMatchingMask: (NSEventMask) mask
                                    handler: (NSEvent *_Nullable (^)(NSEvent *_Nonnull event)) block;
#endif /* __BLOCKS__ */
#if __BLOCKS__
+ (nullable id) addGlobalMonitorForEventsMatchingMask: (NSEventMask) mask
                                      handler: (void (^)(NSEvent *_Nonnull event)) block;
#endif /* __BLOCKS__ */
+ (void) removeMonitor: (id) eventMonitor;
+ (void) setMouseCoalescingEnabled: (BOOL) flag;
+ (BOOL) isMouseCoalescingEnabled;
- (NSSet *) touchesMatchingPhase: (NSUInteger) phase inView: (nullable NSView *) view;
// Touch events only: the fingers down in the window, each in the phase this
// event left it in, or those that went to a view or one of its subviews.
- (NSSet *) allTouches;
- (NSSet *) touchesForView: (NSView *) view;
- (NSArray *) coalescedTouchesForTouch: (id) touch;

- (null_unspecified instancetype) initWithType: (NSEventType) type
                     location: (NSPoint) location
                modifierFlags: (NSEventModifierFlags) modifierFlags
                       window: (null_unspecified NSWindow *) window;

// FIXME: get rid of
+ (null_unspecified NSEvent *) mouseEventWithType: (NSEventType) type
                        location: (NSPoint) location
                   modifierFlags: (NSEventModifierFlags) modifierFlags
                          window: (null_unspecified NSWindow *) window
                      clickCount: (NSInteger) clickCount
                          deltaX: (CGFloat) deltaX
                          deltaY: (CGFloat) deltaY;

// FIXME: get rid of
+ (null_unspecified NSEvent *) mouseEventWithType: (NSEventType) type
                        location: (NSPoint) location
                   modifierFlags: (NSEventModifierFlags) modifierFlags
                          window: (null_unspecified NSWindow *) window
                          deltaY: (CGFloat) deltaY;

+ (nullable NSEvent *) enterExitEventWithType: (NSEventType) type
                            location: (NSPoint) location
                       modifierFlags: (NSEventModifierFlags) flags
                           timestamp: (NSTimeInterval) timestamp
                        windowNumber: (NSInteger) windowNumber
                             context: (null_unspecified NSGraphicsContext *) context
                         eventNumber: (NSInteger) eventNumber
                      trackingNumber: (NSInteger) tracking
                            userData: (nullable void *) userData;

+ (nullable NSEvent *) mouseEventWithType: (NSEventType) type
                        location: (NSPoint) location
                   modifierFlags: (NSEventModifierFlags) flags
                       timestamp: (NSTimeInterval) timestamp
                    windowNumber: (NSInteger) windowNumber
                         context: (null_unspecified NSGraphicsContext *) context
                     eventNumber: (NSInteger) eventNumber
                      clickCount: (NSInteger) clickCount
                        pressure: (float) pressure;

+ (nullable NSEvent *) keyEventWithType: (NSEventType) type
                           location: (NSPoint) location
                      modifierFlags: (NSEventModifierFlags) modifierFlags
                          timestamp: (NSTimeInterval) timestamp
                       windowNumber: (NSInteger) windowNumber
                            context: (null_unspecified NSGraphicsContext *) context
                         characters: (NSString *) characters
        charactersIgnoringModifiers: (NSString *) charactersIgnoringModifiers
                          isARepeat: (BOOL) isARepeat
                            keyCode: (unsigned short) keyCode;

+ (nullable NSEvent *) otherEventWithType: (NSEventType) type
                        location: (NSPoint) location
                   modifierFlags: (NSEventModifierFlags) flags
                       timestamp: (NSTimeInterval) timestamp
                    windowNumber: (NSInteger) windowNum
                         context: (null_unspecified NSGraphicsContext *) context
                         subtype: (short) subtype
                           data1: (NSInteger) data1
                           data2: (NSInteger) data2;

@property(nonatomic, readonly) NSEventType type;
@property (readonly) NSTimeInterval timestamp;
@property (readonly) NSPoint locationInWindow;
@property (readonly) NSEventModifierFlags modifierFlags;
@property (nullable, readonly, weak) NSWindow *window;
@property(nonatomic, readonly) NSInteger windowNumber;
@property (nullable, readonly, strong) NSGraphicsContext *context;

@property (readonly) NSInteger clickCount;
@property (readonly) NSInteger eventNumber;
@property(nonatomic, readonly) CGFloat deltaX;
@property(nonatomic, readonly) CGFloat deltaY;
@property(nonatomic, readonly) CGFloat deltaZ;

// Set on magnify and rotate events and on precise scroll events; NSEventPhaseNone, 0 and 0 on every other event.
@property(nonatomic, readonly) NSEventPhase phase;
@property(nonatomic, readonly) NSEventPhase momentumPhase;
@property(nonatomic, readonly) CGFloat magnification;
@property(readonly) float pressure;
@property(readonly) NSInteger stage;
@property(readonly) CGFloat stageTransition;
@property(nonatomic, readonly) float rotation;

// Tablet accessors (NSEventTypeTabletPoint and NSEventTypeTabletProximity). Every other event
// gives the documented neutral value. The absolute coordinates are in the tablet's coordinate
// space, not the screen's; use -locationInWindow for where on screen the tool is.
@property(readonly) NSInteger absoluteX;
@property(readonly) NSInteger absoluteY;
@property(readonly) NSInteger absoluteZ;
@property(readonly) NSEventButtonMask buttonMask;
@property(readonly) NSPoint tilt;
@property(readonly) float tangentialPressure;
@property(readonly) NSUInteger vendorID;
@property(readonly) NSUInteger tabletID;
@property(readonly) NSUInteger pointingDeviceID;
@property(readonly) NSUInteger deviceID;
@property(readonly) NSUInteger systemTabletID;
@property(readonly) NSUInteger vendorPointingDeviceType;
@property(readonly) NSUInteger pointingDeviceSerialNumber;
@property(readonly) unsigned long long uniqueID;
@property(readonly) NSUInteger capabilityMask;
@property(readonly) NSPointingDeviceType pointingDeviceType;
@property(getter=isEnteringProximity, readonly) BOOL enteringProximity;
@property(nonatomic, readonly) BOOL hasPreciseScrollingDeltas;
@property(nonatomic, readonly) CGFloat scrollingDeltaX;
@property(nonatomic, readonly) CGFloat scrollingDeltaY;
@property(nonatomic, getter=isDirectionInvertedFromDevice, readonly) BOOL directionInvertedFromDevice;
+ (BOOL) isSwipeTrackingFromScrollEventsEnabled;
@property(class, readonly) NSTimeInterval keyRepeatDelay;
@property(class, readonly) NSTimeInterval keyRepeatInterval;
@property(readonly) NSEventMask associatedEventsMask;
@property(readonly) NSPressureBehavior pressureBehavior API_AVAILABLE(macos(10.11));
@property(nullable, readonly, strong) id vendorDefined;
#if __BLOCKS__
- (void) trackSwipeEventWithOptions: (NSEventSwipeTrackingOptions) options
         dampenAmountThresholdMin: (CGFloat) minimum
                              max: (CGFloat) maximum
                     usingHandler: (void (^)(CGFloat gestureAmount, NSEventPhase phase,
                                              BOOL isComplete, BOOL *stop)) handler;
#endif

- (nullable CGEventRef) CGEvent;
+ (nullable NSEvent *) eventWithCGEvent: (CGEventRef) cgEvent;
@property(readonly) const void *_Nullable eventRef;
+ (nullable NSEvent *) eventWithEventRef: (const void *) eventRef;

@property(nullable, nonatomic, readonly) NSString *characters;
@property(nullable, readonly, copy) NSString *charactersIgnoringModifiers;
- (nullable NSString *) charactersByApplyingModifiers: (NSEventModifierFlags) modifiers API_AVAILABLE(macos(10.15));
@property(nonatomic, readonly) unsigned short keyCode;

+ (void) startPeriodicEventsAfterDelay: (NSTimeInterval) delay
                            withPeriod: (NSTimeInterval) period;
+ (void) stopPeriodicEvents;

@property(nonatomic, readonly) short subtype;
@property(nonatomic, readonly) NSInteger data1;
@property(nonatomic, readonly) NSInteger data2;
@property(nonatomic, readonly) NSInteger trackingNumber;
@property(nullable, nonatomic, readonly) NSTrackingArea *trackingArea;
@property(nullable, nonatomic, readonly) void *userData;

@property(getter=isARepeat, readonly) BOOL ARepeat;
@property(nonatomic, getter=isARepeat, readonly) BOOL aRepeat;
@property(readonly) NSInteger buttonNumber;
- (NSInteger) buttonNumber;

@end

APPKIT_EXPORT NSEventMask NSEventMaskFromType(NSEventType type);

NS_ASSUME_NONNULL_END
