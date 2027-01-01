/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSCell.h>
#import <AppKit/NSText.h>
#import <AppKit/NSView.h>

@class NSCell, NSColor, NSFont, NSText, NSTextView, NSControlAuxiliary;

NS_ASSUME_NONNULL_BEGIN

APPKIT_EXPORT const NSNotificationName NSControlTextDidBeginEditingNotification;
APPKIT_EXPORT const NSNotificationName NSControlTextDidChangeNotification;
APPKIT_EXPORT const NSNotificationName NSControlTextDidEndEditingNotification;

typedef NS_ENUM(NSInteger, NSControlBorderShape) {
    NSControlBorderShapeAutomatic = 0,
    NSControlBorderShapeCapsule = 1,
    NSControlBorderShapeRoundedRectangle = 2,
    NSControlBorderShapeCircle = 3,
};

typedef NS_ENUM(NSInteger, NSTintProminence) {
    NSTintProminenceAutomatic = 0,
    NSTintProminenceNone = 1,
    NSTintProminencePrimary = 2,
    NSTintProminenceSecondary = 3,
};

typedef NS_OPTIONS(NSUInteger, NSControlEvents) {
    NSControlEventTrackingBegan = 1 << 0,
    NSControlEventTrackingInside = 1 << 2,
    NSControlEventTrackingOutside = 1 << 3,
    NSControlEventTrackingEntered = 1 << 4,
    NSControlEventTrackingExited = 1 << 5,
    NSControlEventTrackingEndedInside = 1 << 6,
    NSControlEventTrackingEndedOutside = 1 << 7,
    NSControlEventTrackingCancelled = 1 << 8,

    NSControlEventAllTrackingEvents = 0x00000FFF,
    NSControlEventSystemReserved = 0xF0000000,
    NSControlEventAllEvents = 0xFFFFFFFF,
} API_AVAILABLE(macos(11.0));

// Legacy ObjC ABI (i386): instance size must stay 0x5c, Apple's; the ivars
// before the extras sit at Apple's offsets. Add new state to the extra
// struct, never as an ivar.
@interface NSControl : NSView {
    NSControlAuxiliary *_aux;
    id _cell;
    NS_EXTRA_IVARS_BEGIN(NSControl)
        NSText *_currentEditor;
        BOOL _allowsExpansionToolTips;
        BOOL _setsMaxLayoutWidthAtFirstLayout;
        BOOL _allowsLogicalLayoutDirection;
        BOOL _springLoaded;
        NSColor *_bezelColorOfSelectedSegment;
        NSControlBorderShape _borderShape;
        NSInteger _segmentDistributionFromFill; // segmentDistribution - NSSegmentDistributionFill (zero is the default)
        NSTintProminence _tintProminence;
        BOOL _celllessDisabled; // zero-initialized NO means enabled by default when _cell == nil
        BOOL _ignoresMultiClick;
        NSMutableArray *_controlTargets;
        NSInteger _toolbarAppearance; // GUESS: private toolbar appearance value stored as scalar
    NS_EXTRA_IVARS_END(NSControl)
}

@property BOOL allowsExpansionToolTips;
@property BOOL allowsLogicalLayoutDirection;

+ (nullable Class) cellClass;
+ (void) setCellClass: (nullable Class) aClass;

@property(null_unspecified, nonatomic, retain) id cell;

@property (assign, nullable) id target;
@property(nonatomic) SEL action;
@property(nonatomic) NSInteger tag;
@property (nullable, retain) NSFont *font;
@property(null_unspecified, nonatomic, retain) NSImage *image;
@property(nonatomic) NSTextAlignment alignment;
@property(nonatomic) NSWritingDirection baseWritingDirection;
@property(nonatomic, getter=isEnabled) BOOL enabled;
@property(getter=isHighlighted) BOOL highlighted;
@property(nonatomic, getter=isEditable) BOOL editable;
@property(nonatomic, getter=isSelectable) BOOL selectable;
@property(nonatomic, getter=isScrollable) BOOL scrollable;
@property(nonatomic, getter=isBordered) BOOL bordered;
@property(nonatomic, getter=isBezeled) BOOL bezeled;
@property(nonatomic, getter=isContinuous) BOOL continuous;
@property(nonatomic) BOOL refusesFirstResponder;
@property BOOL ignoresMultiClick;
@property(null_unspecified, nonatomic, retain) id formatter;
@property NSLineBreakMode lineBreakMode;
@property(nonatomic) BOOL usesSingleLineMode;
// The cell's control size.
@property(nonatomic) NSControlSize controlSize;

@property(nullable, nonatomic, retain) id objectValue;
@property(nonatomic, copy) NSString *stringValue;
@property(nonatomic, copy) NSAttributedString *attributedStringValue;
@property(nonatomic) int intValue;
@property(nonatomic) float floatValue;
@property double doubleValue;
@property(nonatomic) NSInteger integerValue;

@property(null_unspecified, nonatomic, readonly) id selectedCell;
@property(nonatomic, readonly) NSInteger selectedTag;

- (void) setFloatingPointFormat: (BOOL) fpp
                           left: (NSUInteger) left
                          right: (NSUInteger) right;


- (void) takeObjectValueFrom: (nullable id) sender;
- (void) takeStringValueFrom: (nullable id) sender;
- (void) takeIntValueFrom: (nullable id) sender;
- (void) takeFloatValueFrom: (nullable id) sender;
- (void) takeDoubleValueFrom: (nullable id) sender;
- (void) takeIntegerValueFrom: (nullable id) sender;

- (void) selectCell: (NSCell *) cell;

- (void) drawCell: (NSCell *) cell;
- (void) drawCellInside: (NSCell *) cell;
- (void) updateCell: (NSCell *) cell;
- (void) updateCellInside: (NSCell *) cell;
- (void) invalidateIntrinsicContentSizeForCell: (NSCell *) cell API_AVAILABLE(macos(10.10));

- (NSRect) expansionFrameWithFrame: (NSRect) frame;
- (void) drawWithExpansionFrame: (NSRect) frame inView: (NSView *) view;
- (void) editWithFrame: (NSRect) frame editor: (NSText *) editor delegate: (nullable id) delegate event: (nullable NSEvent *) event;
- (void) selectWithFrame: (NSRect) frame editor: (NSText *) editor delegate: (nullable id) delegate
                   start: (NSInteger) start length: (NSInteger) length;
- (void) endEditing: (NSText *) editor;
- (void) performClick: (nullable id) sender;
- (BOOL) sendAction: (nullable SEL) action to: (nullable id) target;
- (NSInteger) sendActionOn: (NSInteger) mask;

- (void) addTarget: (nullable id) target
                  action: (SEL) action
        forControlEvents: (NSControlEvents) controlEvents API_AVAILABLE(macos(11.0));
- (void) removeTarget: (nullable id) target
                  action: (nullable SEL) action
        forControlEvents: (NSControlEvents) controlEvents API_AVAILABLE(macos(11.0));

- (nullable NSText *) currentEditor;
- (void) validateEditing;
- (BOOL) abortEditing;

- (void) calcSize;
- (void) sizeToFit;
- (NSSize) sizeThatFits: (NSSize) size;
- (void) setNeedsDisplay;

@end

@protocol NSControlTextEditingDelegate <NSObject>
@optional
- (BOOL) control: (NSControl *) control
                   textView: (NSTextView *) textView
        doCommandBySelector: (SEL) selector;
- (BOOL) control: (NSControl *) control
        textShouldBeginEditing: (NSText *) fieldEditor;
- (BOOL) control: (NSControl *) control
        textShouldEndEditing: (NSText *) fieldEditor;
- (BOOL) control: (NSControl *) control
        didFailToFormatString: (NSString *) string
             errorDescription: (nullable NSString *) error;
- (void) control: (NSControl *) control
        didFailToValidatePartialString: (NSString *) string
                      errorDescription: (nullable NSString *) error;
- (BOOL) control: (NSControl *) control isValidObject: (nullable id) obj;
- (void) controlTextDidBeginEditing: (NSNotification *) notification;
- (void) controlTextDidChange: (NSNotification *) notification;
- (void) controlTextDidEndEditing: (NSNotification *) notification;
@end

@interface NSControl (AppKitInternal)
+ (nullable Class) _registeredCellClassUpTo: (Class) stopClass;
@end

NS_ASSUME_NONNULL_END
