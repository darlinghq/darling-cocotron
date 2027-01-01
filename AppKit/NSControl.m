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

#import "NSControl-Private.h"
#import "NSViewLayoutInternal.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSButtonCell.h>
#import <AppKit/NSCell.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSMatrix.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSControlAuxiliary.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSTextStorage.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSWindow.h>
#import "NSStringDrawer.h"
#import <Foundation/NSKeyedArchiver.h>
//#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSKeyValueBinding.h>
#import "NSKeyValueBinding/NSObject+BindingSupport.h"
#import "NSKeyValueBinding/NSTargetBinder.h"
#import <objc/runtime.h>

NSString *const NSControlTextDidBeginEditingNotification =
        @"NSControlTextDidBeginEditingNotification";
NSString *const NSControlTextDidChangeNotification =
        @"NSControlTextDidChangeNotification";
NSString *const NSControlTextDidEndEditingNotification =
        @"NSControlTextDidEndEditingNotification";

// Not declared in a public header.
APPKIT_EXPORT const NSNotificationName NSControlWillBeginContinuousTrackingNotification;
APPKIT_EXPORT const NSNotificationName NSControlDidEndContinuousTrackingNotification;
APPKIT_EXPORT const NSNotificationName NSControlDidCancelContinuousTrackingNotification;
const NSNotificationName NSControlWillBeginContinuousTrackingNotification =
        @"NSControlWillBeginContinuousTrackingNotification";
const NSNotificationName NSControlDidEndContinuousTrackingNotification =
        @"NSControlDidEndContinuousTrackingNotification";
const NSNotificationName NSControlDidCancelContinuousTrackingNotification =
        @"NSControlDidCancelContinuousTrackingNotification";

API_AVAILABLE(macos(11.0))
@interface NSControlEventTarget : NSObject {
@public
    id _target; // weak
    SEL _action;
    NSControlEvents _events;
}
@end

@implementation NSControlEventTarget

- (void) dealloc {
    objc_storeWeak(&_target, nil);
    [super dealloc];
}

@end

@interface NSControl (FieldEditor)
- (NSCell *) _cellOfFieldEditor;
- (void) _storeTextOfFieldEditor: (NSString *) text;
@end

@implementation NSControl

- (NSRect) _overhangRectForText: (NSAttributedString *) text inRect: (NSRect) textRect wraps: (BOOL) wraps centered: (BOOL) centered {
    CGFloat above, below;
    NSStringDrawer *drawer = [NSStringDrawer sharedStringDrawer];
    if (![drawer _overhangOfString: text above: &above below: &below])
        return NSZeroRect;

    NSSize size = [drawer sizeOfAttributedString: text
                                          inSize: wraps ? NSMakeSize(NSWidth(textRect), 1e7) : NSZeroSize];
    // A control is flipped. Text that does not fit is clipped (macOS 26.7.3).
    if (size.height > NSHeight(textRect) + 0.5)
        return NSZeroRect;
    CGFloat top = centered ? floor(NSMidY(textRect) - size.height / 2) : NSMinY(textRect);
    NSRect bounds = [self bounds];
    CGFloat over = MAX(0, NSMinY(bounds) - (top - above));
    CGFloat under = MAX(0, top + size.height + below - NSMaxY(bounds));
    if (over == 0 && under == 0)
        return NSZeroRect;
    return NSMakeRect(NSMinX(bounds), NSMinY(bounds) - over, NSWidth(bounds), NSHeight(bounds) + over + under);
}

// Controls resist growing taller than their content (observed on macOS 10.14.4 and 26.7.3).
- (NSLayoutPriority) _defaultContentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    return orientation == NSLayoutConstraintOrientationVertical ? NSLayoutPriorityDefaultHigh : NSLayoutPriorityDefaultLow;
}


// QUIRK: controls answer NO, whatever their opacity; NSTextField goes back
// to the view rule. Not documented. Evidence: black-box observation on
// macOS 27.0.1 arm64 (tier 2): NSButton and NSImageView answer NO, a label
// text field YES and an editable one NO, while a plain non-opaque NSView
// answers YES. Test: appkit_view_window_macos_defaults.m
// (mouseDownCanMoveWindow QUIRK).
- (BOOL) mouseDownCanMoveWindow {
    return NO;
}

NS_EXTRA_SYNTHESIZE_ASSIGN(NSControl, allowsExpansionToolTips, _allowsExpansionToolTips, BOOL, allowsExpansionToolTips, setAllowsExpansionToolTips:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSControl, allowsLogicalLayoutDirection, _allowsLogicalLayoutDirection, BOOL, allowsLogicalLayoutDirection, setAllowsLogicalLayoutDirection:)

static NSMutableDictionary *cellClassDictionary = nil;

+ (void) initialize {
    if (cellClassDictionary == nil)
        cellClassDictionary = [[NSMutableDictionary alloc] init];
}

+ (Class) _registeredCellClassUpTo: (Class) stopClass {
    for (Class cls = self; cls != Nil; cls = class_getSuperclass(cls)) {
        Class registered = [cellClassDictionary objectForKey: NSStringFromClass(cls)];
        if (registered != Nil)
            return registered;
        if (cls == stopClass)
            break;
    }
    return Nil;
}

+ (Class) cellClass {
    return [self _registeredCellClassUpTo: [NSControl class]];
}

+ (void) setCellClass: (Class) aClass {
    if (cellClassDictionary == nil)
        cellClassDictionary = [[NSMutableDictionary alloc] init];
    NSString *key = NSStringFromClass(self);
    if (aClass == Nil)
        [cellClassDictionary removeObjectForKey: key];
    else
        [cellClassDictionary setObject: aClass forKey: key];
}

- (NSControlSize) controlSize {
    return [_cell controlSize];
}

- (void) setControlSize: (NSControlSize) size {
    [_cell setControlSize: size];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    if (coder.allowsKeyedCoding) {
        [coder encodeObject: _cell forKey: @"NSCell"];
        if (_cell == nil)
            [coder encodeBool: !NS_EXTRA(NSControl, self)->_celllessDisabled
                       forKey: @"NSEnabled"];
        if (NS_EXTRA(NSControl, self)->_ignoresMultiClick)
            [coder encodeBool: YES forKey: @"NSIgnoreMultiClick"];
        [coder encodeInteger: _aux.tag forKey: @"NSTag"];
        [coder encodeConditionalObject: _aux.target forKey: @"NSControlTarget"];
        if (_aux.action != NULL) {
            [coder encodeObject: NSStringFromSelector(_aux.action)
                         forKey: @"NSControlAction"];
        }
    } else {
        [NSException raise: NSInvalidArchiveOperationException
                    format: @"TODO: support unkeyed encoding in NSControl"];
    }
}

// A hook so that a subclass can limit what it changes in the decoder to the
// decoding of its own cell (see NSSecureTextField).
- (id) _decodeCellWithKeyedCoder: (NSCoder *) coder {
    return [coder decodeObjectForKey: @"NSCell"];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    _aux = [[NSControlAuxiliary alloc] init];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        [self setCell: [self _decodeCellWithKeyedCoder: keyed]];

        [_aux setTag: [keyed decodeIntegerForKey: @"NSTag"]];

        SEL sel = NSSelectorFromString(
                [keyed decodeObjectForKey: @"NSControlAction"]);
        if (sel)
            [_aux setAction: sel];
        [_aux setTarget: [keyed decodeObjectForKey: @"NSControlTarget"]];
        if (_cell == nil && [keyed containsValueForKey: @"NSEnabled"])
            NS_EXTRA(NSControl, self)->_celllessDisabled =
                    ![keyed decodeBoolForKey: @"NSEnabled"];
        if ([keyed decodeBoolForKey: @"NSIgnoreMultiClick"])
            [self setIgnoresMultiClick: YES];
    } else {
        NSInteger version = [coder versionForClassName: @"NSControl"];

        // Layouts 17 and later start with a flag byte whose lowest bit is the
        // control's own enabled state; it is what a control without a cell
        // (a scroller, a colour well) reports, a control with a cell reports
        // the cell's state and ignores it. The other flag bytes (and the flag
        // short of the oldest layout) are read but not interpreted: setting
        // them one at a time changes nothing that the control reports through
        // public accessors on macOS, so what they stand for is unknown.
        if (version <= 16) {
            int tag;
            id cell;
            unsigned short flags;

            [coder decodeValuesOfObjCTypes: "i@s", &tag, &cell, &flags];
            [_aux setTag: tag];
            NS_EXTRA(NSView, self)->_tag = tag;
            [self setCell: cell];
            [cell release];
        } else if (version <= 40) {
            int tag = 0;
            uint8_t flags1 = 0, flags2 = 0, flags3 = 0;

            [coder decodeValuesOfObjCTypes: "i", &tag];
            [coder decodeValuesOfObjCTypes: "c", &flags1];
            [coder decodeValuesOfObjCTypes: "c", &flags2];
            [coder decodeValuesOfObjCTypes: "c", &flags3];

            [_aux setTag: tag];
            NS_EXTRA(NSView, self)->_tag = tag;
            [self setCell: [coder decodeObject]];
            if (_cell == nil)
                [self setEnabled: (flags1 & 1) != 0];
        } else {
            int tag = 0;
            uint8_t flags1 = 0, flags2 = 0;
            id cell = nil;

            [coder decodeValuesOfObjCTypes: "icc@", &tag, &flags1, &flags2,
                                            &cell];

            [_aux setTag: tag];
            NS_EXTRA(NSView, self)->_tag = tag;
            [self setCell: cell];
            [cell release];
            if (_cell == nil)
                [self setEnabled: (flags1 & 1) != 0];
        }
    }

    return self;
}

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    // FIX, verify in subclasses
    _aux = [[NSControlAuxiliary alloc] init];
    Class cellClass = [[self class] cellClass];
    if (cellClass != nil) {
        NSCell *cell = [[[cellClass alloc] init] autorelease];
        [self setCell: cell];
    }
    return self;
}

- (void) viewWillMoveToWindow: (NSWindow *) newWindow {
    NSWindow *oldWindow = [self window];
    if (oldWindow != nil && newWindow != oldWindow) {
        // Who watches the editing hears that it ends (macOS 10.14.4 and 26.7.3; test: appkit-field-editor-owner.m)
        if (NS_EXTRA(NSControl, self)->_currentEditor != nil && ![oldWindow _isTearingDown])
            [oldWindow endEditingFor: self];
        if (NS_EXTRA(NSControl, self)->_currentEditor != nil)
            [self abortEditing];
        if ([oldWindow firstResponder] == self)
            [oldWindow makeFirstResponder: nil];
    }
    [super viewWillMoveToWindow: newWindow];
}

- (void) dealloc {
    // Don't do anything with the cell until we've cleared the bindings!
    [self _unbindAllBindings];
    if ([_cell controlView] == self)
        [_cell setControlView: nil];
    [_aux release];
    [_cell release];
    if (NS_EXTRA_ALLOCATED(NSControl, self)) {
        [NS_EXTRA(NSControl, self)->_bezelColorOfSelectedSegment release];
        [NS_EXTRA(NSControl, self)->_controlTargets release];
    }
    NS_EXTRA_FREE(NSControl, self);
    [super dealloc];
}

- cell {
    return _cell;
}

- (BOOL) _shouldDelegateTargetActionForSelector: (SEL) selector {
    if (_cell == nil) {
        return NO;
    }
    IMP baseImp = class_getMethodImplementation([NSCell class], selector);
    IMP cellImp = class_getMethodImplementation([_cell class], selector);

    return baseImp == nil || cellImp != baseImp;
}

- target {
    if ([self _shouldDelegateTargetActionForSelector: _cmd]) {
        return [_cell target];
    } else {
        return [_aux target];
    }
}

- (SEL) action {
    if ([self _shouldDelegateTargetActionForSelector: _cmd]) {
        return [_cell action];
    } else {
        return [_aux action];
    }
}

- (NSInteger) tag {
    return NS_EXTRA(NSView, self)->_tag;
}

- (NSFont *) font {
    return [_cell font];
}

- (NSImage *) image {
    return [[self cell] image];
}

- (NSTextAlignment) alignment {
    return [_cell alignment];
}

- (NSWritingDirection) baseWritingDirection {
    return _cell != nil ? [_cell baseWritingDirection] : NSWritingDirectionNatural;
}

- (BOOL) isEnabled {
    if (_cell != nil)
        return [_cell isEnabled];
    return !NS_EXTRA(NSControl, self)->_celllessDisabled;
}

- (BOOL) isHighlighted {
    return [_cell isHighlighted];
}

- (BOOL) isEditable {
    return [_cell isEditable];
}

- (BOOL) isSelectable {
    return [_cell isSelectable];
}

- (BOOL) isScrollable {
    return [_cell isScrollable];
}

- (BOOL) isBordered {
    return [_cell isBordered];
}

- (BOOL) isBezeled {
    return [_cell isBezeled];
}

- (BOOL) isContinuous {
    return [_cell isContinuous];
}

- (BOOL) needsPanelToBecomeKey {
    // The Apple way
    return [_cell isSelectable];
}

- (BOOL) refusesFirstResponder {
    return [_cell refusesFirstResponder];
}

- (BOOL) ignoresMultiClick {
    return NS_EXTRA(NSControl, self)->_ignoresMultiClick;
}

- (id) formatter {
    return [_cell formatter];
}

- (NSLineBreakMode) lineBreakMode {
    return [_cell lineBreakMode];
}

- (BOOL) usesSingleLineMode {
    return [_cell usesSingleLineMode];
}

- objectValue {
    return [[self selectedCell] objectValue];
}

- (NSString *) stringValue {
    return [[self selectedCell] stringValue];
}

- (NSAttributedString *) attributedStringValue {
    return [[self selectedCell] attributedStringValue];
}

- (int) intValue {
    return [[self selectedCell] intValue];
}

- (float) floatValue {
    return [[self selectedCell] floatValue];
}

- (double) doubleValue {
    return [[self selectedCell] doubleValue];
}

- (NSInteger) integerValue {
    return [[self selectedCell] integerValue];
}

- selectedCell {
    return _cell;
}

- (NSInteger) selectedTag {
    return [[self selectedCell] tag];
}

- (void) setCell: (NSCell *) cell {
    cell = [cell retain];
    [_cell release];
    _cell = cell;
    // The cell belongs to this control from now on, also before the first drawing.
    [_cell setControlView: self];
}

- (void) setTarget: target {
    if ([self _shouldDelegateTargetActionForSelector: _cmd]) {
        [_cell setTarget: target];
    } else {
        [_aux setTarget: target];
    }
}

- (void) setAction: (SEL) action {
    if ([self _shouldDelegateTargetActionForSelector: _cmd]) {
        [_cell setAction: action];
    } else {
        [_aux setAction: action];
    }
}

- (void) setTag: (NSInteger) tag {
    NS_EXTRA(NSView, self)->_tag = tag;
}

- (void) setFont: (NSFont *) font {
    NSFont *before = [[_cell font] retain];

    [_cell setFont: font];
    if (!(before == font || [before isEqual: font]))
        [self invalidateIntrinsicContentSize];
    [before release];
    [self setNeedsDisplay: YES];
}

- (void) setImage: (NSImage *) image {
    [[self cell] setImage: image];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setBaseWritingDirection: (NSWritingDirection) direction {
    [_cell setBaseWritingDirection: direction];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setAlignment: (NSTextAlignment) alignment {
    [_cell setAlignment: alignment];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setFloatingPointFormat: (BOOL) fpp
                           left: (NSUInteger) left
                          right: (NSUInteger) right
{
    [_cell setFloatingPointFormat: fpp left: left right: right];
}

- (void) setEnabled: (BOOL) flag {
    NS_EXTRA(NSControl, self)->_celllessDisabled = !flag;
    [_cell setEnabled: flag];
    [self setNeedsDisplay: YES];
}

- (void) setHighlighted: (BOOL) flag {
    [_cell setHighlighted: flag];
    [self setNeedsDisplay: YES];
}

- (void) setEditable: (BOOL) flag {
    [_cell setEditable: flag];
}

- (void) setSelectable: (BOOL) flag {
    [_cell setSelectable: flag];
}

- (void) setScrollable: (BOOL) flag {
    [_cell setScrollable: flag];
}

- (void) setBordered: (BOOL) flag {
    [_cell setBordered: flag];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setBezeled: (BOOL) flag {
    [_cell setBezeled: flag];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setContinuous: (BOOL) flag {
    [_cell setContinuous: flag];
}

- (void) setRefusesFirstResponder: (BOOL) flag {
    [_cell setRefusesFirstResponder: flag];
}

- (void) setIgnoresMultiClick: (BOOL) flag {
    NS_EXTRA(NSControl, self)->_ignoresMultiClick = flag;
}

- (void) setFormatter: (NSFormatter *) formatter {
    [_cell setFormatter: formatter];
    [self setNeedsDisplay: YES];
}

- (void) setLineBreakMode: (NSLineBreakMode) lineBreakMode {
    BOOL changed = [_cell lineBreakMode] != lineBreakMode;

    [_cell setLineBreakMode: lineBreakMode];
    if (changed)
        [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setUsesSingleLineMode: (BOOL) flag {
    [_cell setUsesSingleLineMode: flag];
}

// Whether the value a control shows is part of its intrinsic size, as the text of a label is. A control that is the same
// size whatever its value (a slider) says no, so that moving it does not have the layout of its window solved again.
- (BOOL) _intrinsicContentSizeDependsOnValue {
    return YES;
}

- (void) invalidateIntrinsicContentSizeForCell: (NSCell *) cell {
    if (cell != nil && (cell == _cell || cell == [self selectedCell]))
        [self invalidateIntrinsicContentSize];
}

// The value a control shows is part of its intrinsic size; setting the value it already has changes nothing.
- (void) _intrinsicContentSizeMayHaveChangedFromValue: (id) before {
    id after = [[self selectedCell] objectValue];

    if ([self _intrinsicContentSizeDependsOnValue] && !(before == after || [before isEqual: after]))
        [self invalidateIntrinsicContentSize];
    [before release];
}

- (void) setObjectValue: (id<NSCopying>) object {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [(NSCell *) [self selectedCell] setObjectValue: object];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) setStringValue: (NSString *) value {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] setStringValue: value];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) setIntValue: (int) value {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] setIntValue: value];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) setFloatValue: (float) value {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] setFloatValue: value];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) setDoubleValue: (double) value {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] setDoubleValue: value];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) setIntegerValue: (NSInteger) value {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] setIntegerValue: value];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) setAttributedStringValue: (NSAttributedString *) value {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] setAttributedStringValue: value];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) takeObjectValueFrom: sender {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] takeObjectValueFrom: sender];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) takeStringValueFrom: sender {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] takeStringValueFrom: sender];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) takeIntValueFrom: sender {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] takeIntValueFrom: sender];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) takeFloatValueFrom: sender {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] takeFloatValueFrom: sender];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) takeDoubleValueFrom: sender {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] takeDoubleValueFrom: sender];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) takeIntegerValueFrom: sender {
    [self abortEditing];
    id before = [[[self selectedCell] objectValue] retain];
    [[self selectedCell] takeIntegerValueFrom: sender];
    [self _intrinsicContentSizeMayHaveChangedFromValue: before];
    [self setNeedsDisplay: YES];
}

- (void) selectCell: (NSCell *) cell {
    if (_cell == cell) {
        [_cell setState: YES];
        [self setNeedsDisplay: YES];
    }
}

- (void) drawCell: (NSCell *) cell {
    if (_cell == cell) {
        [_cell setControlView: self];
        [_cell drawWithFrame: _bounds inView: self];
    }
}

- (void) drawCellInside: (NSCell *) cell {
    if (_cell == cell)
        [_cell drawInteriorWithFrame: _bounds inView: self];
}

- (void) updateCell: (NSCell *) cell {
    if (_cell == cell) {
        [self setNeedsDisplay: YES];
    }
}

- (void) updateCellInside: (NSCell *) cell {
    if (_cell == cell)
        [self setNeedsDisplay: YES];
}

- (NSRect) expansionFrameWithFrame: (NSRect) frame {
    return _cell ? [_cell expansionFrameWithFrame: frame inView: self] : NSZeroRect;
}

- (void) drawWithExpansionFrame: (NSRect) frame inView: (NSView *) view {
    [_cell drawWithExpansionFrame: frame inView: view];
}

- (void) editWithFrame: (NSRect) frame editor: (NSText *) editor delegate: (id) delegate event: (NSEvent *) event {
    editor = [_cell setUpFieldEditorAttributes: editor];
    [_cell editWithFrame: frame inView: self editor: editor delegate: delegate event: event];
}

- (void) selectWithFrame: (NSRect) frame editor: (NSText *) editor delegate: (id) delegate
                   start: (NSInteger) start length: (NSInteger) length {
    editor = [_cell setUpFieldEditorAttributes: editor];
    [_cell selectWithFrame: frame inView: self editor: editor delegate: delegate start: start length: length];
}

- (void) endEditing: (NSText *) editor {
    if (editor != nil)
        [_cell endEditing: editor];
}

// Hmm, shouldn't this just noop?
- (void) performClick: sender {
    //   NSUnimplementedMethod();
}

// The target and argument bindings name a message of their own, sent with
// the control's action; they do not change the control's target and action.
+ (Class) _binderClassForBinding: (id) binding {
    if (_NSIsTargetOrArgumentBinding(binding))
        return [_NSTargetBinder class];
    return [super _binderClassForBinding: binding];
}

- (BOOL) sendAction: (SEL) action to: target {
    BOOL sentBound = _NSSendTargetBindingAction(self);
    return [NSApp sendAction: action to: target from: self] || sentBound;
}

- (NSInteger) sendActionOn: (NSInteger) mask {
    return [_cell sendActionOn: mask];
}

// QUIRK: adding a pair that is there already adds the events to it and moves it behind the others; the pairs of an event
// get it in the order they were added. A NULL action and an empty mask raise NSInternalInconsistencyException.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-control-events.m
- (void) addTarget: (id) target
                  action: (SEL) action
        forControlEvents: (NSControlEvents) controlEvents
{
    if (action == NULL)
        [NSException raise: NSInternalInconsistencyException
                    format: @"The action of target %@ for control events 0x%lx is NULL", target,
                            (unsigned long) controlEvents];
    if (controlEvents == 0)
        [NSException raise: NSInternalInconsistencyException
                    format: @"The control events of target %@, action %@ are empty", target,
                            NSStringFromSelector(action)];

    if (NS_EXTRA(NSControl, self)->_controlTargets == nil)
        NS_EXTRA(NSControl, self)->_controlTargets = [[NSMutableArray alloc] init];

    NSMutableArray *targets = NS_EXTRA(NSControl, self)->_controlTargets;
    NSControlEventTarget *entry = [[NSControlEventTarget alloc] init];
    objc_storeWeak(&entry->_target, target);
    entry->_action = action;
    entry->_events = controlEvents;
    for (NSControlEventTarget *old in targets) {
        if (objc_loadWeak(&old->_target) == target && sel_isEqual(old->_action, action)) {
            entry->_events |= old->_events;
            [targets removeObjectIdenticalTo: old];
            break;
        }
    }
    [targets addObject: entry];
    [entry release];
}

- (void) removeTarget: (id) target
                  action: (SEL) action
        forControlEvents: (NSControlEvents) controlEvents
{
    NSMutableArray *targets = NS_EXTRA(NSControl, self)->_controlTargets;

    for (NSControlEventTarget *entry in [[targets copy] autorelease]) {
        if (target != nil && objc_loadWeak(&entry->_target) != target)
            continue;
        if (action != NULL && !sel_isEqual(entry->_action, action))
            continue;
        entry->_events &= ~controlEvents;
        if (entry->_events == 0)
            [targets removeObjectIdenticalTo: entry];
    }
}

// QUIRK: the messages go through the application's -sendAction:to:from: and not through the control's -sendAction:to:, a
// target that is gone counts as nil (the responder chain), and a pair that an earlier action removed gets nothing.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-control-events.m
- (void) _sendControlEvents: (NSControlEvents) events {
    NSMutableArray *targets = NS_EXTRA(NSControl, self)->_controlTargets;

    if (targets == nil)
        return;

    [[self retain] autorelease];
    for (NSControlEventTarget *entry in [[targets copy] autorelease]) {
        if ((entry->_events & events) != 0)
            [NSApp sendAction: entry->_action to: objc_loadWeak(&entry->_target) from: self];
    }
}

// A control whose single cell draws its own bezel or glyph has the ring drawn along it (see NSCell).
- (NSBezierPath *) _focusRingShape {
    if ([self isKindOfClass: [NSMatrix class]])
        return nil;

    NSCell *cell = [self selectedCell];

    if (![cell _hasKeyboardFocusInView: self])
        return nil;
    return [cell _focusRingPathWithFrame: [self bounds] inView: self];
}

- (NSText *) currentEditor {
    return NS_EXTRA(NSControl, self)->_currentEditor;
}

// The cell that the text of the field editor belongs to; NSMatrix can select another one meanwhile.
- (NSCell *) _cellOfFieldEditor {
    return [self selectedCell];
}

- (void) _storeTextOfFieldEditor: (NSString *) text {
    [[self _cellOfFieldEditor] setStringValue: text];
}

- (void) validateEditing {
    if (NS_EXTRA(NSControl, self)->_currentEditor) {
        NSString *string = [NS_EXTRA(NSControl, self)->_currentEditor string];
        BOOL acceptsString = YES;
        NSFormatter *formatter = [self formatter];
        if (formatter) {
            acceptsString = NO;

            id objectValue = nil;
            NSString *error = nil;
            if ([formatter getObjectValue: &objectValue
                                forString: string
                         errorDescription: &error] == YES) {
                [[self _cellOfFieldEditor] setObjectValue: objectValue];
            }
        }
        if (acceptsString) {
            if ([NS_EXTRA(NSControl, self)->_currentEditor isRichText]) {
                if ([NS_EXTRA(NSControl, self)->_currentEditor isKindOfClass: [NSTextView class]]) {
                    NSTextView *textview = (NSTextView *) NS_EXTRA(NSControl, self)->_currentEditor;
                    NSAttributedString *text = [textview textStorage];
                    NSAttributedString *string = [[[NSAttributedString alloc]
                            initWithAttributedString: text] autorelease];
                    [[self _cellOfFieldEditor] setAttributedStringValue: string];
                } else {
                    [[self _cellOfFieldEditor] setStringValue: string];
                }
            } else {
                [[self _cellOfFieldEditor] setStringValue: string];
            }
        }
    }
}

- (BOOL) abortEditing {
    NSText *editor = NS_EXTRA(NSControl, self)->_currentEditor;
    if (editor == nil)
        return NO;

    NS_EXTRA(NSControl, self)->_currentEditor = nil;
    // we don't want delegate messages when aborting
    [editor setDelegate: nil];
    if ([self window] != nil) {
        [[self window] _retireFieldEditor: (NSTextView *) editor];
    } else {
        NSView *superview = [[[editor superview] retain] autorelease];
        [editor removeFromSuperview];
        if ([superview isKindOfClass: [NSClipView class]])
            [superview removeFromSuperview];
    }
    [editor release];
    [self _focusRingStateChanged];
    return YES;
}

- (void) calcSize {
    // do nothing
}

// The cell's size is that of the frame; the intrinsic size is that of the alignment rectangle.
// A control asks for whole pixels: widths of text are not whole points, and macOS rounds a label's intrinsic size and
// its size to fit up to the next pixel of the window (observed on macOS 10.14.4 and 27.3), though not its cell's size.
// Test: appkit-label-whole-pixels
- (NSSize) _sizeInWholePixels: (NSSize) size {
    CGFloat scale = [self window] != nil ? [[self window] backingScaleFactor] : 1;

    if (size.width > 0)
        size.width = ceil(size.width * scale - 0.001) / scale;
    if (size.height > 0)
        size.height = ceil(size.height * scale - 0.001) / scale;
    return size;
}

- (NSSize) intrinsicContentSize {
    NSCell *cell = [self cell];

    if (cell == nil)
        return [super intrinsicContentSize];

    NSSize size = [cell cellSize];
    NSEdgeInsets insets = [self alignmentRectInsets];

    size.width = MAX(size.width - insets.left - insets.right, 0);
    size.height = MAX(size.height - insets.top - insets.bottom, 0);
    return [self _sizeInWholePixels: size];
}

// Text is centered vertically in the alignment rectangle, whose height is the
// control's intrinsic height when it has one (it is the height of one line of
// the font otherwise): the first baseline is below the top by the space above
// the line and the ascent, the last above the bottom by the space below it and
// the descent. A control without a font has no baselines.
- (CGFloat) _textBaselineSpaceAbove: (BOOL) above {
    NSFont *font = [self font];

    if (font == nil)
        return -1;

    CGFloat ascent = ceil([font ascender]);
    CGFloat descent = ceil(-[font descender]);
    CGFloat height = [self intrinsicContentSize].height;

    // The two offsets always add up to the control's height: when the
    // intrinsic height is less than the rounded-up ascent plus descent, the
    // descent gives way.
    if (height > 0 && height < ascent + descent)
        descent = MAX(height - ascent, 0);

    CGFloat spare = height > ascent + descent ? height - ascent - descent : 0;
    CGFloat spaceAbove = floor(spare / 2);

    return above ? spaceAbove + ascent : spare - spaceAbove + descent;
}

- (CGFloat) firstBaselineOffsetFromTop {
    CGFloat offset = [self _textBaselineSpaceAbove: YES];

    return offset >= 0 ? offset : [super firstBaselineOffsetFromTop];
}

- (CGFloat) lastBaselineOffsetFromBottom {
    CGFloat offset = [self _textBaselineSpaceAbove: NO];

    return offset >= 0 ? offset : [super lastBaselineOffsetFromBottom];
}

- (void) sizeToFit {
    [self setFrameSize: [self _sizeInWholePixels: [[self cell] cellSize]]];
}

// The size the cell needs within the given one; a wrapping text cell wraps at
// its width. A control without a cell keeps the size it has.
- (NSSize) sizeThatFits: (NSSize) size {
    NSCell *cell = [self cell];

    if (cell == nil)
        return [self frame].size;
    return [cell cellSizeForBounds: NSMakeRect(0, 0, size.width, size.height)];
}

- (void) setNeedsDisplay {
    [self setNeedsDisplay: YES];
}

- (BOOL) acceptsFirstResponder {
    return ![self refusesFirstResponder];
}

// QUIRK: with full keyboard access off, Tab and Shift-Tab skip the button-like controls (NSButton, NSPopUpButton,
// NSSegmentedControl, NSSlider, NSStepper, NSColorWell, NSSwitch, NSComboButton, a matrix of button cells) and stop only at
// text boxes and lists; with it on they stop at every control. Other controls (NSLevelIndicator, NSPathControl) are not
// covered yet. Documented: https://support.apple.com/guide/mac-help/mchlc06d1059 (Keyboard navigation). Only the on case
// was measured (macOS 26.1, acceptsFirstResponder and canBecomeKeyView both YES), so putting the off case in
// canBecomeKeyView and not in acceptsFirstResponder is Darling's choice: clicks and makeFirstResponder: still work.
// Without an NSApp the setting reads as off, like its default. Test: appkit-tab-skips-controls-without-full-keyboard-access.m
- (BOOL) _tabsOnlyWithFullKeyboardAccess {
    return NO;
}

- (BOOL) canBecomeKeyView {
    if ([self _tabsOnlyWithFullKeyboardAccess] && ![NSApp isFullKeyboardAccessEnabled])
        return NO;

    return [super canBecomeKeyView];
}

- (BOOL) resignFirstResponder {
    if (NS_EXTRA(NSControl, self)->_currentEditor) {
        return [[self selectedCell] hasValidObjectValue];
    }
    return YES;
}

- (void) lockFocus {
    [self calcSize];
    [super lockFocus];
}

- (void) textDidBeginEditing: (NSNotification *) note {
    if ([note object] != NS_EXTRA(NSControl, self)->_currentEditor)
        return;

    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSControlTextDidBeginEditingNotification
                          object: self
                        userInfo: [NSDictionary
                                          dictionaryWithObject: [note object]
                                                        forKey: @"NSFieldEdito"
                                                                @"r"]];

    // If this control's value is bound to an object that conforms to
    // NSEditorRegistration, register as an editor.
    NSDictionary *bindingInfo = nil; // [self infoForBinding:@"value"];
    if (bindingInfo) {
        id observedObject = [bindingInfo objectForKey: NSObservedObjectKey];
        if ([observedObject
                    respondsToSelector: @selector(objectDidBeginEditing:)])
            [observedObject objectDidBeginEditing: self];
    }
}

- (void) textDidChange: (NSNotification *) note {
    if ([note object] != NS_EXTRA(NSControl, self)->_currentEditor)
        return;

    // FIX, Add formatter logic here
    [self _storeTextOfFieldEditor: [[note object] string]];

    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSControlTextDidChangeNotification
                          object: self
                        userInfo: [NSDictionary
                                          dictionaryWithObject: [note object]
                                                        forKey: @"NSFieldEdito"
                                                                @"r"]];
}

- (void) textDidEndEditing: (NSNotification *) note {
    // It is possible for an NSControl subclass to be the delegate of another
    // text view
    if ([note object] != NS_EXTRA(NSControl, self)->_currentEditor)
        return;

    NSText *editor = [[[note object] retain] autorelease];
    [self validateEditing];
    [self _announceEndOfEditing: note];
    [self _releaseEditor: editor];

    // If this control's value is bound to an object that conforms to
    // NSEditorRegistration, unregister as an editor.
    NSDictionary *bindingInfo = nil; // [self infoForBinding:@"value"];
    if (bindingInfo) {
        id observedObject = [bindingInfo objectForKey: NSObservedObjectKey];
        if ([observedObject
                    respondsToSelector: @selector(objectDidEndEditing:)])
            [observedObject objectDidEndEditing: self];
    }

    [self setNeedsDisplay: YES];
}

- (void) _releaseEditor: (NSText *) editor {
    id owner = [[[editor delegate] retain] autorelease];

    if (NS_EXTRA(NSControl, self)->_currentEditor == editor)
        [self abortEditing];
    else if ([owner isKindOfClass: [NSControl class]] && [(NSControl *) owner currentEditor] == editor)
        [(NSControl *) owner abortEditing];
}

// QUIRK: the value comes first. Not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2).
// Test: tests/appkit-field-editor-owner.m
- (BOOL) _delegateAcceptsValue: (id) value andEndOfEditing: (NSText *) editor {
    id delegate = [(id) self delegate];

    if ([delegate respondsToSelector: @selector(control:isValidObject:)] && ![delegate control: self isValidObject: value])
        return NO;
    if ([delegate respondsToSelector: @selector(control:textShouldEndEditing:)] &&
        ![delegate control: self textShouldEndEditing: editor]) {
        NSBeep();
        return NO;
    }
    return YES;
}

// QUIRK: the control still has its editor, and the editor its text, while the observers hear of the end. Evidence: black-box
// observation on macOS 10.14.4 and 26.7.3 (tier 2). Test: tests/appkit-field-editor-owner.m
- (void) _announceEndOfEditing: (NSNotification *) note {
    // How the editing ended; delegates read it here as well as in the editor's notification.
    NSNumber *movement = [[note userInfo] objectForKey: @"NSTextMovement"];
    if (movement == nil)
        movement = [NSNumber numberWithInt: 0];

    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSControlTextDidEndEditingNotification
                          object: self
                        userInfo: [NSDictionary
                                          dictionaryWithObjectsAndKeys: [note object],
                                                                        @"NSFieldEditor",
                                                                        movement,
                                                                        @"NSTextMovement",
                                                                        nil]];
}

- (void) drawRect: (NSRect) rect {
    [_cell setControlView: self];
    [_cell drawWithFrame: _bounds inView: self];
}

- (void) mouseDown: (NSEvent *) event {
    [[self retain] autorelease];
    BOOL sendAction = NO;
    BOOL untilMouseUp = [[_cell class] prefersTrackingUntilMouseUp];

    if (![self isEnabled])
        return;

    if ([self ignoresMultiClick] && [event clickCount] > 1) {
        [super mouseDown: event];
        return;
    }

    [self lockFocus];

    do {
        NSPoint point = [self convertPoint: [event locationInWindow]
                                  fromView: nil];

        if (NSMouseInRect(point, [self bounds], [self isFlipped])) {
            [_cell highlight: YES withFrame: [self bounds] inView: self];
            [self setNeedsDisplay: YES];

            if ([_cell trackMouse: event
                              inRect: [self bounds]
                              ofView: self
                        untilMouseUp: untilMouseUp]) {
                if ([_cell isKindOfClass: [NSButtonCell class]])
                    [_cell setNextState];
                else
                    [_cell setState: ![_cell state]];
                [self setNeedsDisplay: YES];
                sendAction = YES;
                break;
            }

            [_cell highlight: NO withFrame: [self bounds] inView: self];
            [self setNeedsDisplay: YES];
            if (untilMouseUp)
                break;
        }

        [[self window] flushWindow];
        event = [[self window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                      NSLeftMouseDraggedMask];
    } while (event != nil && [event type] != NSLeftMouseUp);

    [self unlockFocus];

    if (sendAction) {
        [self sendAction: [self action] to: [self target]];
        [self lockFocus];
        [_cell highlight: NO withFrame: [self bounds] inView: self];
        [self unlockFocus];
        [self setNeedsDisplay: YES];
    }
}

- (BOOL) _setsMaxLayoutWidthAtFirstLayout {
    return NS_EXTRA(NSControl, self)->_setsMaxLayoutWidthAtFirstLayout;
}

- (void) _setSetsMaxLayoutWidthAtFirstLayout: (BOOL) setsMaxLayoutWidthAtFirstLayout {
    NS_EXTRA(NSControl, self)->_setsMaxLayoutWidthAtFirstLayout = setsMaxLayoutWidthAtFirstLayout;
}

// NSEditor methods

- (BOOL) commitEditing {
    [self validateEditing];
    return YES;
}

- (void) discardEditing {
    [self abortEditing];
}

@end

// There is one pointer with one left button, so one control at a time is tracked.
static NSControl *trackedControl;
static BOOL trackedInside;
static NSControlEvents trackedEnd; // sent once the control has handled the event that ended the tracking

static BOOL trackedControlContains(NSEvent *event) {
    return NSMouseInRect([trackedControl convertPoint: [event locationInWindow] fromView: nil], [trackedControl bounds],
                         [trackedControl isFlipped]);
}

void _NSControlTrackingBegin(NSView *view, NSEvent *event) {
    _NSControlTrackingFinish();
    _NSControlTrackingCancel();

    while (view != nil && ![view isKindOfClass: [NSControl class]])
        view = [view superview];

    NSControl *control = (NSControl *) view;
    if (control == nil || ![control isEnabled] || ([control ignoresMultiClick] && [event clickCount] > 1))
        return;

    trackedControl = [control retain];
    trackedInside = YES;
    [control _sendControlEvents: NSControlEventTrackingBegan];
}

void _NSControlTrackingDequeued(NSEvent *event) {
    if (trackedControl == nil || trackedEnd != 0)
        return;

    NSEventType type = [event type];
    if (type != NSEventTypeLeftMouseUp && type != NSEventTypeLeftMouseDragged)
        return;

    if ([event window] != [trackedControl window]) {
        // The release went to another window, such as that of a menu that the press has opened.
        if (type == NSEventTypeLeftMouseUp)
            _NSControlTrackingCancel();
        return;
    }

    BOOL inside = trackedControlContains(event);
    if (type == NSEventTypeLeftMouseUp) {
        trackedEnd = inside ? NSControlEventTrackingEndedInside : NSControlEventTrackingEndedOutside;
        return;
    }

    NSControlEvents events = inside ? NSControlEventTrackingInside : NSControlEventTrackingOutside;
    if (inside != trackedInside)
        events |= inside ? NSControlEventTrackingEntered : NSControlEventTrackingExited;
    trackedInside = inside;
    [trackedControl _sendControlEvents: events];
}

void _NSControlTrackingFinish(void) {
    if (trackedEnd == 0)
        return;

    NSControl *control = trackedControl;
    NSControlEvents events = trackedEnd;
    trackedControl = nil;
    trackedEnd = 0;
    [control _sendControlEvents: events];
    [control release];
}

void _NSControlTrackingCancel(void) {
    if (trackedControl == nil || trackedEnd != 0)
        return;
    trackedEnd = NSControlEventTrackingCancelled;
    _NSControlTrackingFinish();
}
