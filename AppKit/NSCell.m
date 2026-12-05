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

#import <AppKit/NSAttributedString.h>
#import <AppKit/NSCell.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSKeyedArchiver.h>

#import "NSCellUndoManager.h"
#import <AppKit/NSTextView.h>
#import <Foundation/NSLocale.h>
#import <Foundation/NSNumberFormatter.h>
#import <objc/runtime.h>

typedef NS_OPTIONS(unsigned int, NSCellAppleFlags) {
    NSCellAppleFlagOnState              = 1u << 31,
    NSCellAppleFlagHighlighted          = 1u << 30,
    NSCellAppleFlagDisabled             = 1u << 29,
    NSCellAppleFlagEditable             = 1u << 28,
    NSCellAppleFlagTypeShift            = 26,
    NSCellAppleFlagTypeMask             = 0x03u << NSCellAppleFlagTypeShift,
    NSCellAppleFlagVerticallyCentered   = 1u << 25,
    NSCellAppleFlagHorizontallyCentered = 1u << 24,
    NSCellAppleFlagBordered             = 1u << 23,
    NSCellAppleFlagBezeled              = 1u << 22,
    NSCellAppleFlagSelectable           = 1u << 21,
    NSCellAppleFlagScrollable           = 1u << 20,
    NSCellAppleFlagContinuous           = 1u << 19,
    NSCellAppleFlagActOnMouseDown       = 1u << 18,
    NSCellAppleFlagLeaf                 = 1u << 17,
    NSCellAppleFlagInvalidObjectValue   = 1u << 16,
    NSCellAppleFlagInvalidFont          = 1u << 15,
    NSCellAppleFlagReserved1            = 1u << 14,
    NSCellAppleFlagReserved2            = 1u << 13,
    NSCellAppleFlagReserved3            = 1u << 12,
    NSCellAppleFlagReserved4            = 1u << 11,
    NSCellAppleFlagSingleLineMode       = 1u << 10,
    NSCellAppleFlagReserved5            = 1u << 9,
    NSCellAppleFlagActOnMouseDrag       = 1u << 8,
    NSCellAppleFlagLoaded               = 1u << 7,
    NSCellAppleFlagTruncateLastLine     = 1u << 6,
    NSCellAppleFlagDontActOnMouseUp     = 1u << 5,
    NSCellAppleFlagWhite                = 1u << 4,
    NSCellAppleFlagUserKeyEquivalent    = 1u << 3,
    NSCellAppleFlagShowsFirstResponder  = 1u << 2,
    NSCellAppleFlagFocusRingTypeShift   = 0,
    NSCellAppleFlagFocusRingTypeMask    = 0x03u << NSCellAppleFlagFocusRingTypeShift,
};

typedef NS_OPTIONS(unsigned int, NSCellAppleFlags2) {
    NSCellAppleFlag2WasSelectable         = 1u << 31,
    NSCellAppleFlag2RichText              = 1u << 30,
    NSCellAppleFlag2Reserved1             = 1u << 29,
    //NSCellAppleFlag2ImportsGraph          = 1u << 28, // clearly wrong, since this would overlap with TextAlignmentMask
    NSCellAppleFlag2TextAlignmentShift    = 26,
    NSCellAppleFlag2TextAlignmentMask     = 0x07u << NSCellAppleFlag2TextAlignmentShift,
    NSCellAppleFlag2RefusesFirstResponder = 1u << 25,
    NSCellAppleFlag2AllowsMixedState      = 1u << 24,
    NSCellAppleFlag2InMixedState          = 1u << 23,
    NSCellAppleFlag2ActOnEditingEnd       = 1u << 22,
    NSCellAppleFlag2Reserved3             = 1u << 21,
    NSCellAppleFlag2Reserved4             = 1u << 20,
    NSCellAppleFlag2ControlSizeShift      = 17,
    NSCellAppleFlag2ControlSizeMask       = 0x07u << NSCellAppleFlag2ControlSizeShift,
    NSCellAppleFlag2Reserved5             = 1u << 16,
    NSCellAppleFlag2Reserved6             = 1u << 15,
    NSCellAppleFlag2Reserved7             = 1u << 14,
    NSCellAppleFlag2Reserved8             = 1u << 13,
    NSCellAppleFlag2Reserved9             = 1u << 12,
    NSCellAppleFlag2Reserved10            = 1u << 11,
    NSCellAppleFlag2LineBreakModeShift    = 9,
    NSCellAppleFlag2LineBreakModeMask     = 0x03u << NSCellAppleFlag2LineBreakModeShift,
    NSCellAppleFlag2Reserved11            = 1u << 8,
    NSCellAppleFlag2Reserved12            = 1u << 7,
    NSCellAppleFlag2Reserved13            = 1u << 6,
    NSCellAppleFlag2Reserved14            = 1u << 5,
    NSCellAppleFlag2Reserved15            = 1u << 4,
    NSCellAppleFlag2Reserved16            = 1u << 3,
    NSCellAppleFlag2Reserved17            = 1u << 2,
    NSCellAppleFlag2Reserved18            = 1u << 1,
    NSCellAppleFlag2Reserved19            = 1u << 0,
};

NSNotificationName NSControlTintDidChangeNotification = @"NSControlTintDidChangeNotification";

@implementation NSCell

static const char NSCellSendActionMaskKey;

// The event types that send the action; stored only (tracking still sends
// on mouse up, the default).
- (NSInteger) sendActionOn: (NSInteger) mask {
    NSNumber *previous = objc_getAssociatedObject(self, &NSCellSendActionMaskKey);
    objc_setAssociatedObject(self, &NSCellSendActionMaskKey,
                             [NSNumber numberWithInteger: mask],
                             OBJC_ASSOCIATION_RETAIN);
    return previous != nil ? [previous integerValue] : NSLeftMouseUpMask;
}

@synthesize identifier = _identifier;
@synthesize truncatesLastVisibleLine = _truncatesLastVisibleLine;
@synthesize allowsUndo = _allowsUndo;
@synthesize userInterfaceLayoutDirection = _userInterfaceLayoutDirection;

#pragma mark -
#pragma mark Class Methods

+ (NSFocusRingType) defaultFocusRingType {
    return NSFocusRingTypeExterior;
}

+ (NSMenu *) defaultMenu {
    return nil;
}

+ (BOOL) prefersTrackingUntilMouseUp {
    return NO;
}

#pragma mark -

- (void) _applyAppleFlags: (unsigned int) flags flags2: (unsigned int) flags2 {
    // These flags are big endian so the first flag is over on the left of the
    // int
    _state = (flags & NSCellAppleFlagOnState) ? NSControlStateValueOn : NSControlStateValueOff;
    _isHighlighted = (flags & NSCellAppleFlagHighlighted) ? YES : NO;
    _isEnabled = (flags & NSCellAppleFlagDisabled) ? NO : YES; // "disabled" in Cocoa
    _isEditable = (flags & NSCellAppleFlagEditable) ? YES : NO;
    _cellType = (flags & NSCellAppleFlagTypeMask) >> NSCellAppleFlagTypeShift;

    // vCentered     = (flags & 0x02000000)
    // hCentered     = (flags & 0x01000000)

    _isBordered = (flags & NSCellAppleFlagBordered) ? YES : NO;
    _isBezeled = (flags & NSCellAppleFlagBezeled) ? YES : NO;
    _isSelectable = (flags & NSCellAppleFlagSelectable) ? YES : NO;
    _isScrollable = (flags & NSCellAppleFlagScrollable) ? YES : NO;
    // _wraps        = (flags & 0x00100000) ? NO : YES; // ! scrollable, use
    // lineBreakMode ?

    // 0x00080000 = continuous
    // 0x00040000 = action on mouse down
    // 0x00000100 = action on mouse drag
    _isContinuous = (flags & (NSCellAppleFlagContinuous | NSCellAppleFlagActOnMouseDrag)) ? YES : NO;

    // actOnMouseDown = (flags & 0x00040000)
    // isLeaf         = (flags & 0x00020000)

    // invObjectVal  = (flags & 0x00010000)
    _hasValidObjectValue = YES;

    // invalidFont   = (flags & 0x00008000)
    // cellReserved1 = (flags & 0x00001800)
    // singleLineMode= (flags & 0x00000400)
    // actOnMouseDrag= (flags & 0x00000100)
    // isLoaded      = (flags & 0x00000080)
    // truncLastLine = (flags & 0x00000040)
    // dontActOnMsUp = (flags & 0x00000020)
    // isWhite       = (flags & 0x00000010)
    // userKeyEquiv  = (flags & 0x00000008)
    // showsFirstResp= (flags & 0x00000004)

    _focusRingType = (flags & NSCellAppleFlagFocusRingTypeMask) >> NSCellAppleFlagFocusRingTypeShift;

    // Now for flags2 - the layout of these flags seems to be more
    // random. So the best way to find out which bit(s) you need is
    // to diff a xib file before and after you make the change you're
    // trying to support (i.e. check a checkbox) and convert the decimal
    // NSCellFlags2 value to hex
    // wasSelectable = (flags2 & 0x80000000)

    _isRichText = (flags2 & NSCellAppleFlag2RichText) ? YES : NO;

    // importsGraph  = (flags2 & 0x10000000)

    _textAlignment = (flags2 & NSCellAppleFlag2TextAlignmentMask) >> NSCellAppleFlag2TextAlignmentShift;

    // layoutDirRTL  = (flags2 & 0x01000000)
    _writingDirection = NSWritingDirectionNatural;

    // backgrdStyle  = (flags2 & 0x00c00000) >> 21;
    // cellReserved  = (flags2 & 0x003c0000)
    _refusesFirstResponder = (flags2 & NSCellAppleFlag2RefusesFirstResponder) ? YES : NO;
    _allowsMixedState = (flags2 & NSCellAppleFlag2AllowsMixedState) ? YES : NO;

    // inMixedState  = (flags2 & 0x00800000)

    _sendsActionOnEndEditing = (flags2 & NSCellAppleFlag2ActOnEditingEnd) ? YES : NO;

    // Odd this isn't in flags - it's near other items in flags in the Cocoa
    // struct from which these are derived.
    _lineBreakMode = (flags2 & NSCellAppleFlag2LineBreakModeMask) >> NSCellAppleFlag2LineBreakModeShift;
    _controlSize = (flags2 & NSCellAppleFlag2ControlSizeMask) >> NSCellAppleFlag2ControlSizeShift;
}

- (void) _generateAppleFlags: (unsigned int *) flags flags2: (unsigned int *) flags2 {
    *flags = 0;
    *flags2 = 0;

    if (_state == NSControlStateValueOn)
        *flags |= NSCellAppleFlagOnState;
    else if (_state == NSControlStateValueMixed)
        *flags2 |= NSCellAppleFlag2InMixedState;

    if (_isHighlighted)
        *flags |= NSCellAppleFlagHighlighted;
    if (!_isEnabled)
        *flags |= NSCellAppleFlagDisabled;
    if (_isEditable)
        *flags |= NSCellAppleFlagEditable;

    *flags |= (_cellType << NSCellAppleFlagTypeShift) & NSCellAppleFlagTypeMask;

    if (_isBordered)
        *flags |= NSCellAppleFlagBordered;
    if (_isBezeled)
        *flags |= NSCellAppleFlagBezeled;
    if (_isSelectable)
        *flags |= NSCellAppleFlagSelectable;
    if (_isScrollable)
        *flags |= NSCellAppleFlagScrollable;

    // we don't really store whether it's continuous or mouse drag, so assume it's continuous
    if (_isContinuous)
        *flags |= NSCellAppleFlagContinuous;

    *flags |= (_focusRingType << NSCellAppleFlagFocusRingTypeShift) & NSCellAppleFlagFocusRingTypeMask;

    if (_isRichText)
        *flags2 |= NSCellAppleFlag2RichText;

    *flags2 |= (_textAlignment << NSCellAppleFlag2TextAlignmentShift) & NSCellAppleFlag2TextAlignmentMask;

    if (_refusesFirstResponder)
        *flags2 |= NSCellAppleFlag2RefusesFirstResponder;

    if (_allowsMixedState)
        *flags2 |= NSCellAppleFlag2AllowsMixedState;

    if (_sendsActionOnEndEditing)
        *flags2 |= NSCellAppleFlag2ActOnEditingEnd;

    *flags2 |= (_lineBreakMode << NSCellAppleFlag2LineBreakModeShift) & NSCellAppleFlag2LineBreakModeMask;
    *flags2 |= (_controlSize << NSCellAppleFlag2ControlSizeShift) & NSCellAppleFlag2ControlSizeMask;
}

- initWithCoder: (NSCoder *) coder {
    unsigned int flags = 0, flags2 = 0;
    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        flags = [keyed decodeIntForKey: @"NSCellFlags"];
        flags2 = [keyed decodeIntForKey: @"NSCellFlags2"];
        id check;

        [self _applyAppleFlags: flags flags2: flags2];

        _objectValue = [[keyed decodeObjectForKey: @"NSContents"] retain];
        check = [keyed decodeObjectForKey: @"NSNormalImage"];
        if ([check isKindOfClass: [NSImage class]])
            _image = [check retain];
        else if ([check isKindOfClass: [NSFont class]])
            _font = [check retain];

        check = [keyed decodeObjectForKey: @"NSSupport"];
        if ([check isKindOfClass: [NSFont class]])
            _font = [check retain];

        [self setFormatter: [keyed decodeObjectForKey: @"NSFormatter"]];

        if (_font == nil)
            _font = [[NSFont userFontOfSize: 13 - _controlSize * 2] retain];
    } else {
        NSInteger version = [coder versionForClassName: @"NSCell"];
        if (version < 54)
            [NSException raise: NSInvalidArgumentException
                        format: @"%@ can not initWithCoder:%@ for version %ld",
                                [self class], [coder class], (long) version];

        NSLog(@"NSCell version is %ld\n", (long) version);
        [coder decodeValuesOfObjCTypes: "ii", &flags, &flags2];

        /*
        flags |= inFlags >> 31;
        flags |= ((inFlags >> 29) & 2);
        flags |= (inFlags >> 27) & 4;
        flags |= (inFlags >> 25) & 8;
        flags |= (inFlags >> 22) & 0x30;
        flags |= (inFlags >> 19) & 0x40;
        flags |= (inFlags >> 17) & 0x80;
        flags |= (inFlags >> 15) & 0x100;
        flags |= (inFlags >> 13) & 0x200;
        flags |= (inFlags >> 11) & 0x400;
        flags |= (inFlags >> 9) & 0x800;
        flags |= (inFlags >> 7) & 0x1000;
        flags |= (inFlags >> 5) & 0x2000;
        flags |= (inFlags >> 3) & 0x4000;

        flags |= (inFlags << 15) & 0x800000;
        flags |= (inFlags << 17) & 0x1000000;
        flags |= (inFlags & 0x40) << 12;
        flags |= (inFlags << 21) & 0x4000000;
        flags |= (inFlags << 23) & 0x8000000;

        // flags &= 0x8E271FFFF;

        flags |= (inFlags << 25) & 0x10000000;
        */

        [self _applyAppleFlags: flags flags2: flags2];

        id o1, o2, o3;
        [coder decodeValuesOfObjCTypes: "@@@@", &_objectValue, &o1, &o2, &o3];
        NSLog(@"out: %p %p %p %p\n", _objectValue, o1, o2, o3);
        NSLog(@"out &: %p %p %p %p\n", &_objectValue, &o1, &o2, &o3);
        if (o1) {
            if ([o1 isKindOfClass: [NSImage class]])
                _image = o1;
            else if ([o1 isKindOfClass: [NSFont class]])
                _font = o1;
        }

        [self setFormatter: o2];
        [self setRepresentedObject: o3];

        // Is this correct?
        _font = [[NSFont userFontOfSize: 13 - _controlSize * 2] retain];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    unsigned int flags = 0;
    unsigned int flags2 = 0;

    [self _generateAppleFlags: &flags flags2: &flags2];

    if (coder.allowsKeyedCoding) {
        [coder encodeInt: flags forKey: @"NSCellFlags"];
        [coder encodeInt: flags2 forKey: @"NSCellFlags2"];
        [coder encodeObject: _objectValue forKey: @"NSContents"];
        if (_image != nil) {
            [coder encodeObject: _image forKey: @"NSNormalImage"];
            if (_font != nil)
                [coder encodeObject: _font forKey: @"NSSupport"];
        } else if (_font != nil)
            [coder encodeObject: _font forKey: @"NSNormalImage"];
        [coder encodeObject: _formatter forKey: @"NSFormatter"];
    } else {
        [NSException raise: NSInvalidArchiveOperationException
                    format: @"TODO: support unkeyed encoding in NSCell"];
    }
}

- initTextCell: (NSString *) string {
    _focusRingType = [[self class] defaultFocusRingType];
    _state = NSControlStateValueOff;
    _font = [[NSFont userFontOfSize: 0] retain];
    _objectValue = [string copy];
    _image = nil;
    _cellType = NSTextCellType;
    _isEnabled = YES;
    _isEditable = NO;
    _isSelectable = NO;
    _isBordered = NO;
    _isBezeled = NO;
    _isHighlighted = NO;
    _refusesFirstResponder = NO;
    _lineBreakMode = NSLineBreakByWordWrapping;
    _hasValidObjectValue = YES;
    return self;
}

- initImageCell: (NSImage *) image {
    _focusRingType = [[self class] defaultFocusRingType];
    _state = NSControlStateValueOff;
    _font = nil;
    _objectValue = nil;
    _image = [image retain];
    _cellType = NSImageCellType;
    _isEnabled = YES;
    _isEditable = NO;
    _isSelectable = NO;
    _isBordered = NO;
    _isBezeled = NO;
    _isHighlighted = NO;
    _refusesFirstResponder = NO;
    _lineBreakMode = NSLineBreakByWordWrapping;
    _hasValidObjectValue = YES;
    return self;
}

- init {
    return [self initImageCell: nil];
}

- (void) dealloc {
    [_font release];
    [_objectValue release];
    [_image release];
    [_formatter release];
    [_representedObject release];
    [_identifier release];
    [_cellMenu release];
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    NSCell *copy = NSCopyObject(self, 0, zone);

    copy->_font = [_font retain];
    copy->_objectValue = [_objectValue copy];
    copy->_image = [_image retain];
    copy->_formatter = [_formatter retain];
    copy->_representedObject = [_representedObject retain];
    copy->_cellMenu = [_cellMenu retain];

    return copy;
}

- (NSView *) controlView {
    return nil;
}

- (NSCellType) type {
    return _cellType;
}

- (NSControlStateValue) state {
    if (_allowsMixedState) {
        if (_state < 0)
            return -1;
        else if (_state > 0)
            return 1;
        else
            return 0;
    } else
        return (ABS(_state) > 0) ? 1 : 0;
}

- target {
    return nil;
}

- (SEL) action {
    return NULL;
}

- (NSInteger) tag {
    return -1;
}

- (NSInteger) entryType {
    return _entryType;
}

- (id) formatter {
    return _formatter;
}

- (NSFont *) font {
    return _font;
}

- (NSImage *) image {
    return _image;
}

- (NSTextAlignment) alignment {
    return _textAlignment;
}

- (NSLineBreakMode) lineBreakMode {
    return _lineBreakMode;
}

- (BOOL) usesSingleLineMode {
    return _usesSingleLineMode;
}

- (NSWritingDirection) baseWritingDirection {
    return _writingDirection;
}

- (BOOL) wraps {
    return (_lineBreakMode == NSLineBreakByWordWrapping ||
            _lineBreakMode == NSLineBreakByCharWrapping)
                   ? YES
                   : NO;
}

- (NSString *) title {
    return [self stringValue];
}

- (BOOL) isEnabled {
    return _isEnabled;
}

- (BOOL) isEditable {
    return _isEditable;
}

- (BOOL) isSelectable {
    return _isSelectable;
}

- (BOOL) isScrollable {
    return _isScrollable;
}

- (BOOL) isBordered {
    return _isBordered;
}

- (BOOL) isBezeled {
    return _isBezeled;
}

- (BOOL) isContinuous {
    return _isContinuous;
}

- (BOOL) showsFirstResponder {
    return _showsFirstResponder;
}

- (BOOL) refusesFirstResponder {
    return _refusesFirstResponder;
}

- (BOOL) isHighlighted {
    return _isHighlighted;
}

- (BOOL) hasValidObjectValue {
    return _hasValidObjectValue;
}

/*
 "Returns the receiver's object value, or nil if a valid object has not been
 associated with the receiver."
 */
- objectValue {
    if (_hasValidObjectValue) {
        return _objectValue;
    } else {
        return nil;
    }
}

- (NSString *) stringValue {
    NSString *formatted;
    if (_formatter != nil)
        if ((formatted = [_formatter stringForObjectValue: _objectValue]) !=
            nil)
            return formatted;
    if ([_objectValue isKindOfClass: [NSAttributedString class]])
        return [_objectValue string];
    else if ([_objectValue isKindOfClass: [NSString class]])
        return _objectValue;

    if ([_objectValue respondsToSelector: @selector(descriptionWithLocale:)])
        return [_objectValue descriptionWithLocale: [NSLocale currentLocale]];
    else if ([_objectValue respondsToSelector: @selector(description)])
        return [_objectValue description];
    else
        return @"";
}

- (int) intValue {
    NSString *objString =
            ([_objectValue isKindOfClass: [NSAttributedString class]])
                    ? [_objectValue string]
                    : (NSString *) _objectValue;
    if ([objString isKindOfClass: [NSString class]]) {
        int i = 0;
        [[NSScanner localizedScannerWithString: objString] scanInt: &i];
        return i;
    } else
        return [_objectValue intValue];
}

- (float) floatValue {
    if (_objectValue == nil) {
        // [nil someFloatMethod] doesn't return 0.f on Cocotron - tmp fix until
        // the runtime is fixed
        return 0.f;
    }
    NSString *objString =
            ([_objectValue isKindOfClass: [NSAttributedString class]])
                    ? [_objectValue string]
                    : (NSString *) _objectValue;
    if ([objString isKindOfClass: [NSString class]]) {
        float f = 0.0;
        [[NSScanner localizedScannerWithString: objString] scanFloat: &f];
        return f;
    } else {
        return [_objectValue floatValue];
    }
}

- (double) doubleValue {
    if (_objectValue == nil) {
        // [nil someDoubleMethod] doesn't return 0. on Cocotron - tmp fix until
        // the runtime is fixed
        return 0.;
    }

    NSString *objString =
            ([_objectValue isKindOfClass: [NSAttributedString class]])
                    ? [_objectValue string]
                    : (NSString *) _objectValue;
    if ([objString isKindOfClass: [NSString class]]) {
        double d = 0.0;
        [[NSScanner localizedScannerWithString: objString] scanDouble: &d];
        return d;
    } else
        return [_objectValue doubleValue];
}

- (NSInteger) integerValue {
    NSString *objString =
            ([_objectValue isKindOfClass: [NSAttributedString class]])
                    ? [_objectValue string]
                    : (NSString *) _objectValue;
    if ([objString isKindOfClass: [NSString class]]) {
        NSInteger i = 0;
        [[NSScanner localizedScannerWithString: objString] scanInteger: &i];
        return i;
    } else
        return [_objectValue integerValue];
}

- (NSAttributedString *) attributedStringValue {
    if ([_objectValue isKindOfClass: [NSAttributedString class]])
        return _objectValue;
    else {
        NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
        NSMutableParagraphStyle *paraStyle =
                [[[NSParagraphStyle defaultParagraphStyle] mutableCopy]
                        autorelease];
        NSFont *font = [self font];

        if (font != nil)
            [attributes setObject: font forKey: NSFontAttributeName];

        if ([self isEnabled]) {
            if ([self isHighlighted] || [self state])
                [attributes setObject: [NSColor whiteColor]
                               forKey: NSForegroundColorAttributeName];
            else
                [attributes setObject: [NSColor controlTextColor]
                               forKey: NSForegroundColorAttributeName];
        } else {
            [attributes setObject: [NSColor disabledControlTextColor]
                           forKey: NSForegroundColorAttributeName];
        }

        [paraStyle setLineBreakMode: _lineBreakMode];
        [paraStyle setAlignment: _textAlignment];
        [attributes setObject: paraStyle forKey: NSParagraphStyleAttributeName];

        return [[[NSAttributedString alloc] initWithString: [self stringValue]
                                                attributes: attributes]
                autorelease];
    }
}

- (id) representedObject {
    return _representedObject;
}

- (NSControlSize) controlSize {
    return _controlSize;
}

- (NSFocusRingType) focusRingType {
    return _focusRingType;
}

- (NSBackgroundStyle) backgroundStyle {
    return _backgroundStyle;
}

- (void) setControlView: (NSView *) view {
    // Do nothing or raise?
}

- (void) setType: (NSCellType) type {
    if (_cellType != type) {
        _cellType = type;
        if (type == NSTextCellType) {
            // FIX, localization
            [self setTitle: @"Cell"]; // mostly clarified in setEntryType dox
            [self setFont: [NSFont systemFontOfSize: 12.0]];
        }
        [[[self controlView] window]
                invalidateCursorRectsForView: [self controlView]];
    }
}

- (void) setState: (NSControlStateValue) value {
    if (_allowsMixedState) {
        if (value < 0)
            _state = -1;
        else if (value > 0)
            _state = 1;
        else
            _state = 0;
    } else
        _state = (ABS(value) > 0) ? 1 : 0;
}

- (NSControlStateValue) nextState {
    if (_allowsMixedState) {
        NSControlStateValue value = [self state];
        return value - ((value == -1) ? -2 : 1);
    } else
        return 1 - [self state];
}

- (void) setNextState {
    _state = [self nextState];
}

- (BOOL) allowsMixedState; {
    return _allowsMixedState;
}

- (void) setAllowsMixedState: (BOOL) allow {
    _allowsMixedState = allow;
}

- (BOOL) allowsEditingTextAttributes {
    return _allowsEditingTextAttributes;
}

- (void) setAllowsEditingTextAttributes: (BOOL) allow {
    _allowsEditingTextAttributes = allow;
}

- (void) setTarget: target {
    [NSException
             raise: NSInternalInconsistencyException
            format: @"-[%@ %s] Unimplemented", [self class], sel_getName(_cmd)];
}

- (void) setAction: (SEL) action {
    [NSException
             raise: NSInternalInconsistencyException
            format: @"-[%@ %s] Unimplemented", [self class], sel_getName(_cmd)];
}

- (void) setTag: (NSInteger) tag {
    [NSException
             raise: NSInternalInconsistencyException
            format: @"-[%@ %s] Unimplemented", [self class], sel_getName(_cmd)];
}

- (void) setEntryType: (NSInteger) type {
    _entryType = type;
    [self setType: NSTextCellType];
}

- (void) setFormatter: (NSFormatter *) formatter {
    formatter = [formatter retain];
    [_formatter release];
    _formatter = formatter;
}

- (void) setFont: (NSFont *) font {
    font = [font retain];
    [_font release];
    _font = font;
}

- (void) setImage: (NSImage *) image {
    if (image != nil)
        [self setType: NSImageCellType];

    image = [image retain];
    [_image release];
    _image = image;
    if ([[self controlView] respondsToSelector: @selector(updateCell:)]) {
        [[self controlView] performSelector: @selector(updateCell:)
                                 withObject: self];
    } else {
        [[self controlView] setNeedsDisplay: YES];
    }
}

- (void) setAlignment: (NSTextAlignment) alignment {
    _textAlignment = alignment;
}

- (void) setLineBreakMode: (NSLineBreakMode) value {
    _lineBreakMode = value;
}

- (void) setUsesSingleLineMode: (BOOL) flag {
    _usesSingleLineMode = flag;
}

- (void) setBaseWritingDirection: (NSWritingDirection) value {
    _writingDirection = value;
}

- (void) setWraps: (BOOL) wraps {
    _lineBreakMode = wraps ? NSLineBreakByWordWrapping : NSLineBreakByClipping;
}

- (void) setTitle: (NSString *) title {
    [self setStringValue: title];
}

- (void) setEnabled: (BOOL) flag {
    if (_isEnabled != flag) {
        _isEnabled = flag;
        [[[self controlView] window]
                invalidateCursorRectsForView: [self controlView]];
    }
}

- (void) setEditable: (BOOL) flag {
    if (_isEditable != flag) {
        _isEditable = flag;
        [[[self controlView] window]
                invalidateCursorRectsForView: [self controlView]];
    }
}

- (void) setSelectable: (BOOL) flag {
    if (_isSelectable != flag) {
        _isSelectable = flag;
        [[[self controlView] window]
                invalidateCursorRectsForView: [self controlView]];
    }
}

- (void) setScrollable: (BOOL) flag {
    _isScrollable = flag;
}

- (void) setBordered: (BOOL) flag {
    _isBordered = flag;
    _isBezeled = NO;
}

- (void) setBezeled: (BOOL) flag {
    _isBezeled = flag;
}

- (void) setContinuous: (BOOL) flag {
    _isContinuous = flag;
}

- (void) setShowsFirstResponder: (BOOL) value {
    _showsFirstResponder = value;
}

- (void) setRefusesFirstResponder: (BOOL) flag {
    _refusesFirstResponder = flag;
}

- (void) setHighlighted: (BOOL) flag {
    _isHighlighted = flag;
}

// the problem with this method is that the dox specify that if autorange is
// YES, then the field becomes one big floating-point entry, but
// NSNumberFormatter doesn't work that way. - dwy
- (void) setFloatingPointFormat: (BOOL) fpp
                           left: (NSUInteger) left
                          right: (NSUInteger) right
{
    NSMutableString *format = [NSMutableString string];

    [self setFormatter: [[[NSNumberFormatter alloc] init] autorelease]];
    if (fpp == YES) { // autorange
        NSUInteger fieldWidth = left + right;
        while (fieldWidth--)
            [format appendString: @"#"];
    } else {
        while (left--)
            [format appendString: @"#"];
        [format appendString: @"."];
        while (right--)
            [format appendString: @"0"];
    }
    [_formatter performSelector: @selector(setFormat:) withObject: format];
}

- (void) setObjectValue: (id<NSCopying>) value {
    value = [value copyWithZone: NULL];

    [[self controlView] willChangeValueForKey: @"objectValue"];
    [_objectValue release];
    _objectValue = value;
    _hasValidObjectValue = YES;
    [[self controlView] didChangeValueForKey: @"objectValue"];

    if ([[self controlView] respondsToSelector: @selector(updateCell:)]) {
        [[self controlView] performSelector: @selector(updateCell:)
                                 withObject: self];
    } else {
        [[self controlView] setNeedsDisplay: YES];
    }
}

- (void) setStringValue: (NSString *) value {
    if (value == nil) {
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] value==nil", [self class],
                            sel_getName(_cmd)];
        return;
    }

    [self setType: NSTextCellType];

    if (_formatter != nil) {
        id formattedValue = nil;
        if ([_formatter getObjectValue: &formattedValue
                             forString: value
                      errorDescription: NULL]) {
            value = formattedValue;
        } else {
            // Invalid format
            _hasValidObjectValue = NO;
            return;
        }
    }
    [self setObjectValue: value];
}

- (void) setIntValue: (int) value {
    [self setObjectValue: [NSNumber numberWithInt: value]];
}

- (void) setFloatValue: (float) value {
    [self setObjectValue: [NSNumber numberWithFloat: value]];
}

- (void) setDoubleValue: (double) value {
    [self setObjectValue: [NSNumber numberWithDouble: value]];
}

- (void) setIntegerValue: (NSInteger) value {
    [self setObjectValue: [NSNumber numberWithInteger: value]];
}

- (void) setAttributedStringValue: (NSAttributedString *) value {
    [self setObjectValue: value];
}

- (void) setRepresentedObject: (id) object {
    object = [object retain];
    [_representedObject release];
    _representedObject = object;
}

- (void) setControlSize: (NSControlSize) size {
    _controlSize = size;
    [_font release];
    _font = [[NSFont userFontOfSize: 13 - _controlSize * 2] retain];
    if ([[self controlView] respondsToSelector: @selector(updateCell:)]) {
        [[self controlView] performSelector: @selector(updateCell:)
                                 withObject: self];
    } else {
        [[self controlView] setNeedsDisplay: YES];
    }
}

- (void) setFocusRingType: (NSFocusRingType) focusRingType {
    _focusRingType = focusRingType;
}

- (void) setBackgroundStyle: (NSBackgroundStyle) value {
    _backgroundStyle = value;
}

- (void) takeObjectValueFrom: sender {
    [self setObjectValue: [sender objectValue]];
}

- (void) takeStringValueFrom: sender {
    [self setStringValue: [sender stringValue]];
}

- (void) takeIntValueFrom: sender {
    [self setIntValue: [sender intValue]];
}

- (void) takeFloatValueFrom: sender {
    [self setFloatValue: [sender floatValue]];
}

- (void) takeDoubleValueFrom: sender {
    [self setDoubleValue: [sender doubleValue]];
}

- (void) takeIntegerValueFrom: sender {
    [self setIntegerValue: [sender integerValue]];
}

- (NSSize) cellSize {
    return NSMakeSize(10000, 10000);
}

- (NSSize) cellSizeForBounds: (NSRect) rect {
    NSSize result = [self cellSize];

    return NSMakeSize(MIN(rect.size.width, result.width),
                      MIN(rect.size.height, result.height));
}

- (NSRect) imageRectForBounds: (NSRect) rect {
    return rect;
}

- (NSRect) titleRectForBounds: (NSRect) rect {
    return rect;
}

- (NSRect) drawingRectForBounds: (NSRect) rect {
    return rect;
}

- (void) drawInteriorWithFrame: (NSRect) frame inView: (NSView *) view {
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view {

    if ([self type] == NSTextCellType) {
        if ([self isBezeled])
            NSDrawWhiteBezel(frame, frame);
    }

    [self drawInteriorWithFrame: [self drawingRectForBounds: frame]
                         inView: view];
}

- (void) highlight: (BOOL) highlight
         withFrame: (NSRect) frame
            inView: (NSView *) view
{
    if (_isHighlighted != highlight) {
        _isHighlighted = highlight;
    }
}

- (BOOL) startTrackingAt: (NSPoint) startPoint inView: (NSView *) view {
    return YES;
}

- (BOOL) continueTracking: (NSPoint) lastPoint
                       at: (NSPoint) currentPoint
                   inView: (NSView *) view
{
    return YES;
}

- (void) stopTracking: (NSPoint) lastPoint
                   at: (NSPoint) stopPoint
               inView: (NSView *) view
            mouseIsUp: (BOOL) flag
{
}

- (BOOL) trackMouse: (NSEvent *) event
              inRect: (NSRect) frame
              ofView: (NSView *) view
        untilMouseUp: (BOOL) untilMouseUp
{
    NSPoint lastPoint;
    BOOL result = NO;

    if (![self startTrackingAt: [event locationInWindow] inView: view])
        return NO;

    do {
        NSPoint currentPoint;
        BOOL isWithinCellFrame;

        lastPoint = [event locationInWindow];
        currentPoint = [view convertPoint: [event locationInWindow]
                                 fromView: nil];
        isWithinCellFrame =
                NSMouseInRect(currentPoint, frame, [view isFlipped]);

        if (untilMouseUp) {
            if ([event type] == NSLeftMouseUp) {
                [self stopTracking: lastPoint
                                at: [event locationInWindow]
                            inView: view
                         mouseIsUp: YES];
                result = YES;
                break;
            }
        } else if (isWithinCellFrame) {
            if ([event type] == NSLeftMouseUp) {
                [self stopTracking: lastPoint
                                at: [event locationInWindow]
                            inView: view
                         mouseIsUp: YES];
                result = YES;
                break;
            }
        } else {
            [self stopTracking: lastPoint
                            at: [event locationInWindow]
                        inView: view
                     mouseIsUp: NO];
            result = NO;
            break;
        }

        if (untilMouseUp || isWithinCellFrame) {
            if (![self continueTracking: lastPoint
                                     at: [event locationInWindow]
                                 inView: view])
                break;

            if ([self isContinuous])
                [(NSControl *) view sendAction: [(NSControl *) view action]
                                            to: [(NSControl *) view target]];
        }

        [[view window] flushWindow];

        event = [[view window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                      NSLeftMouseDraggedMask];

    } while (YES);

    return result;
}

- (NSText *) setUpFieldEditorAttributes: (NSText *) editor {
    [editor setEditable: [self isEditable]];
    [editor setSelectable: [self isSelectable]];
    NSString *strValue = nil;
    if (_formatter) {
        // Prioritize the editing string value over everything else
        strValue = [_formatter editingStringForObjectValue: [self objectValue]];
    }
    if (strValue == nil) {
        strValue = [self stringValue];
    }
    [editor setRichText: _isRichText];
    [editor setString: strValue];
    [editor setFont: [self font]];
    [editor setAlignment: [self alignment]];
    if ([self respondsToSelector: @selector(drawsBackground)])
        [editor setDrawsBackground: (BOOL)(int) [self performSelector: @selector
                                                      (drawsBackground)]];
    if ([self respondsToSelector: @selector(backgroundColor)])
        [editor setBackgroundColor: [self performSelector: @selector
                                            (backgroundColor)]];

    return editor;
}

- (void) _setupFieldEditorWithFrame: (NSRect) frame
                        controlView: (NSView *) view
                             editor: (NSText *) editor
                           delegate: delegate
{
    /* There is some funkiness here where the editor is already in the control
       and it is moving to a different cell or the same cell is being edited
       after a makeFirstResponder This needs to be straightened out
     */
    if ([self isScrollable] || [self wraps]) {
        NSClipView *clipView;

        if ([[editor superview] isKindOfClass: [NSClipView class]] &&
            [[editor superview] superview] == view) {
            clipView = (NSClipView *) [editor superview];
            [clipView setFrame: frame];
        } else {
            clipView = [[[NSClipView alloc] initWithFrame: frame] autorelease];
            [editor setFrameOrigin: NSZeroPoint];
            [editor setFrameSize: frame.size];
            [clipView setDocumentView: editor];
            [view addSubview: clipView];
        }

        [clipView
                setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [editor setAutoresizingMask: 0];
        [editor setHorizontallyResizable: [self isScrollable]];
        [editor setVerticallyResizable: YES];
        [editor sizeToFit];
        [editor setNeedsDisplay: YES];
    } else {
        [editor setHorizontallyResizable: NO];
        [editor setVerticallyResizable: NO];
        [editor setFrame: frame];
        [view addSubview: editor];
    }
    [[view window] makeFirstResponder: editor];
    [editor setDelegate: delegate];

    if ([editor isKindOfClass: [NSTextView class]]) {
        NSCellUndoManager *undoManager = [[NSCellUndoManager alloc] init];
        [undoManager setNextUndoManager: [[view window] undoManager]];
        [(NSTextView *) editor _setFieldEditorUndoManager: undoManager];
        [undoManager release];
        [(NSTextView *) editor setAllowsUndo: YES];
    }
}

- (void) editWithFrame: (NSRect) frame
                inView: (NSView *) view
                editor: (NSText *) editor
              delegate: (id) delegate
                 event: (NSEvent *) event
{

    if (![self isEditable] && ![self isSelectable])
        return;

    if (view == nil || editor == nil || [self font] == nil ||
        _cellType != NSTextCellType)
        return;

    [self _setupFieldEditorWithFrame: frame
                         controlView: view
                              editor: editor
                            delegate: delegate];
    [editor mouseDown: event];
}

- (void) selectWithFrame: (NSRect) frame
                  inView: (NSView *) view
                  editor: (NSText *) editor
                delegate: (id) delegate
                   start: (NSInteger) location
                  length: (NSInteger) length
{
    if (![self isEditable] && ![self isSelectable])
        return;

    if (view == nil || editor == nil || [self font] == nil ||
        _cellType != NSTextCellType)
        return;

    [self _setupFieldEditorWithFrame: frame
                         controlView: view
                              editor: editor
                            delegate: delegate];
    NSRange range = NSMakeRange(location, length);
    NSRange maxRange = NSMakeRange(0, [[editor string] length]);
    [editor setSelectedRange: NSIntersectionRange(range, maxRange)];
}

- (void) endEditing: (NSText *) editor {
    [self setStringValue: [editor string]];
}

- (void) resetCursorRect: (NSRect) rect inView: (NSView *) view {
    if (([self type] == NSTextCellType) && [self isEnabled]) {
        if ([self isEditable] || [self isSelectable]) {
            NSRect titleRect = [self titleRectForBounds: rect];

            titleRect = NSIntersectionRect(titleRect, [view visibleRect]);

            if (!NSIsEmptyRect(titleRect))
                [view addCursorRect: titleRect cursor: [NSCursor IBeamCursor]];
        }
    }
}

- (void) setSendsActionOnEndEditing: (BOOL) flag {
    _sendsActionOnEndEditing = flag;
}

- (BOOL) sendsActionOnEndEditing {
    return _sendsActionOnEndEditing;
}

static NSString *NSStringFromCellType(NSCellType type) {
    switch (type) {
    case NSNullCellType:
        return @"NSNullCellType";
    case NSImageCellType:
        return @"NSImageCellType";
    case NSTextCellType:
        return @"NSTextCellType";
    default:
        break;
    }
    return [NSString stringWithFormat: @"Unknown: %lu", (unsigned long) type];
}

- (NSString *) description {
    return [NSString
            stringWithFormat: @"%@\n\ttype: %@\n\tfont: %@\n\tobjectValue: %@",
                              [super description],
                              NSStringFromCellType(_cellType), _font,
                              _objectValue];
}

- (BOOL) acceptsFirstResponder {
    return _isEnabled && !_refusesFirstResponder;
}

- (NSInteger) cellAttribute: (NSCellAttribute) parameter {
    switch (parameter) {
    case NSCellDisabled:
        return _isEnabled ? 0 : 1;
    case 1: // NSCellState
        return [self state];
    case NSCellEditable:
        return _isEditable ? 1 : 0;
    case NSCellHighlighted:
        return _isHighlighted ? 1 : 0;
    case NSCellIsBordered:
        return _isBordered ? 1 : 0;
    case NSCellAllowsMixedState:
        return _allowsMixedState ? 1 : 0;
    default:
        return 0;
    }
}

- (void) setCellAttribute: (NSCellAttribute) parameter to: (NSInteger) value {
    switch (parameter) {
    case NSCellDisabled:
        [self setEnabled: value == 0];
        break;
    case 1: // NSCellState
        [self setState: (NSControlStateValue) value];
        break;
    case NSCellEditable:
        [self setEditable: value != 0];
        break;
    case NSCellHighlighted:
        [self setHighlighted: value != 0];
        break;
    case NSCellIsBordered:
        [self setBordered: value != 0];
        break;
    case NSCellAllowsMixedState:
        [self setAllowsMixedState: value != 0];
        break;
    default:
        break;
    }
}

- (NSComparisonResult) compare: (id) otherCell {
    if (![otherCell isKindOfClass: [NSCell class]]) {
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] other object is not an NSCell",
                            [self class], sel_getName(_cmd)];
    }
    if (_cellType == NSTextCellType &&
        [(NSCell *) otherCell type] == NSTextCellType) {
        return [[self stringValue] compare: [otherCell stringValue]];
    }
    id left = [self objectValue];
    id right = [otherCell objectValue];
    if ([left respondsToSelector: @selector(compare:)] && right != nil)
        return [left compare: right];
    return [[self stringValue] compare: [otherCell stringValue]];
}

- (NSControlTint) controlTint {
    return _controlTint;
}

- (void) setControlTint: (NSControlTint) tint {
    _controlTint = tint;
}

- (void) drawFocusRingMaskWithFrame: (NSRect) cellFrame
                             inView: (NSView *) controlView {
    NSRectFill(cellFrame);
}

- (void) drawWithExpansionFrame: (NSRect) cellFrame inView: (NSView *) view {
    [self drawInteriorWithFrame: cellFrame inView: view];
}

- (NSRect) expansionFrameWithFrame: (NSRect) cellFrame inView: (NSView *) view {
    // Empty rect means the cell content is not truncated and needs no
    // expansion tool tip.
    return NSZeroRect;
}

- (NSTextView *) fieldEditorForView: (NSView *) controlView {
    // nil selects the window's default field editor.
    return nil;
}

- (NSCellHitResult) hitTestForEvent: (NSEvent *) event
                             inRect: (NSRect) cellFrame
                             ofView: (NSView *) controlView {
    NSPoint point = [controlView convertPoint: [event locationInWindow]
                                     fromView: nil];
    if (!NSMouseInRect(point, cellFrame, [controlView isFlipped]))
        return NSCellHitNone;

    NSCellHitResult result = NSCellHitContentArea;
    if (_cellType == NSTextCellType && (_isEditable || _isSelectable))
        result |= NSCellHitEditableTextArea;
    else if (_isEnabled && [self action] != NULL)
        result |= NSCellHitTrackableArea;
    return result;
}

- (BOOL) importsGraphics {
    return _importsGraphics;
}

- (void) setImportsGraphics: (BOOL) flag {
    _importsGraphics = flag;
    if (flag)
        _allowsEditingTextAttributes = YES;
}

- (NSBackgroundStyle) interiorBackgroundStyle {
    return _backgroundStyle;
}

- (BOOL) isOpaque {
    return NO;
}

- (NSString *) keyEquivalent {
    return @"";
}

- (NSMenu *) menu {
    return _cellMenu != nil ? _cellMenu : [[self class] defaultMenu];
}

- (void) setMenu: (NSMenu *) menu {
    menu = [menu retain];
    [_cellMenu release];
    _cellMenu = menu;
}

- (NSString *) mnemonic {
    return @"";
}

- (void) performClick: (id) sender {
    NSView *view = [self controlView];

    if (![self isEnabled] || view == nil)
        return;

    [view lockFocus];
    [self highlight: YES withFrame: [view bounds] inView: view];
    [view unlockFocus];
    [[view window] flushWindow];

    if ([view isKindOfClass: [NSControl class]])
        [(NSControl *) view sendAction: [self action] to: [self target]];

    [view lockFocus];
    [self highlight: NO withFrame: [view bounds] inView: view];
    [view unlockFocus];
    [[view window] flushWindow];
}

- (void) _validateEditing: (id)unknown
{
    // required by ibtool
}

@end

static void NSCellDrawImageInRect(NSImage *image, NSRect rect,
                                  NSCompositingOperation operation,
                                  CGFloat alpha)
{
    if (image == nil || NSIsEmptyRect(rect))
        return;

    [image drawInRect: rect
             fromRect: NSZeroRect
            operation: operation
             fraction: alpha];
}

static void NSCellTileImage(NSImage *image, NSRect rect,
                            NSCompositingOperation operation, CGFloat alpha,
                            CGFloat tileWidth, CGFloat tileHeight, BOOL flipped)
{
    CGFloat x, y;

    if (image == nil || NSIsEmptyRect(rect) || tileWidth <= 0.0 ||
        tileHeight <= 0.0)
        return;

    [NSGraphicsContext saveGraphicsState];
    NSRectClip(rect);
    if (flipped) {
        for (y = NSMinY(rect); y < NSMaxY(rect); y += tileHeight) {
            for (x = NSMinX(rect); x < NSMaxX(rect); x += tileWidth)
                NSCellDrawImageInRect(image,
                        NSMakeRect(x, y, tileWidth, tileHeight), operation,
                        alpha);
        }
    } else {
        for (y = NSMaxY(rect) - tileHeight;
             y > NSMinY(rect) - tileHeight; y -= tileHeight) {
            for (x = NSMinX(rect); x < NSMaxX(rect); x += tileWidth)
                NSCellDrawImageInRect(image,
                        NSMakeRect(x, y, tileWidth, tileHeight), operation,
                        alpha);
        }
    }
    [NSGraphicsContext restoreGraphicsState];
}

void NSDrawThreePartImage(NSRect frame, NSImage *startCap, NSImage *centerFill,
                          NSImage *endCap, BOOL vertical,
                          NSCompositingOperation operation, CGFloat alpha,
                          BOOL flipped)
{
    NSSize startSize = [startCap size];
    NSSize endSize = [endCap size];
    NSSize fillSize = [centerFill size];
    NSRect startRect = frame, fillRect = frame, endRect = frame;
    CGFloat startLength = 0.0, endLength = 0.0;

    if (NSIsEmptyRect(frame))
        return;

    if (vertical) {
        if (startCap != nil && startSize.width > 0.0)
            startLength = startSize.height * frame.size.width / startSize.width;
        if (endCap != nil && endSize.width > 0.0)
            endLength = endSize.height * frame.size.width / endSize.width;

        startRect.size.height = startLength;
        endRect.size.height = endLength;
        if (flipped) {
            startRect.origin.y = NSMinY(frame);
            endRect.origin.y = NSMaxY(frame) - endLength;
            fillRect.origin.y = NSMinY(frame) + startLength;
        } else {
            startRect.origin.y = NSMaxY(frame) - startLength;
            endRect.origin.y = NSMinY(frame);
            fillRect.origin.y = NSMinY(frame) + endLength;
        }
        fillRect.size.height = MAX(0.0, frame.size.height - startLength - endLength);
        if (fillSize.width > 0.0)
            NSCellTileImage(centerFill, fillRect, operation, alpha,
                    frame.size.width,
                    fillSize.height * frame.size.width / fillSize.width,
                    flipped);
    } else {
        if (startCap != nil && startSize.height > 0.0)
            startLength = startSize.width * frame.size.height / startSize.height;
        if (endCap != nil && endSize.height > 0.0)
            endLength = endSize.width * frame.size.height / endSize.height;

        startRect.size.width = startLength;
        endRect.size.width = endLength;
        startRect.origin.x = NSMinX(frame);
        endRect.origin.x = NSMaxX(frame) - endLength;
        fillRect.origin.x = NSMinX(frame) + startLength;
        fillRect.size.width = MAX(0.0, frame.size.width - startLength - endLength);
        if (fillSize.height > 0.0)
            NSCellTileImage(centerFill, fillRect, operation, alpha,
                    fillSize.width * frame.size.height / fillSize.height,
                    frame.size.height, flipped);
    }

    [NSGraphicsContext saveGraphicsState];
    NSRectClip(frame);
    NSCellDrawImageInRect(startCap, startRect, operation, alpha);
    NSCellDrawImageInRect(endCap, endRect, operation, alpha);
    [NSGraphicsContext restoreGraphicsState];
}

void NSDrawNinePartImage(NSRect frame, NSImage* topLeftCorner,
                          NSImage* topEdgeFill, NSImage* topRightCorner,
                          NSImage* leftEdgeFill, NSImage* centerFill,
                          NSImage* rightEdgeFill, NSImage* bottomLeftCorner,
                          NSImage* bottomEdgeFill, NSImage* bottomRightCorner,
                          NSCompositingOperation operation, CGFloat alpha,
                          BOOL flipped)
{
    NSSize topLeftSize = [topLeftCorner size];
    NSSize topRightSize = [topRightCorner size];
    NSSize bottomLeftSize = [bottomLeftCorner size];
    NSSize bottomRightSize = [bottomRightCorner size];
    CGFloat leftWidth = MAX(topLeftSize.width, bottomLeftSize.width);
    CGFloat rightWidth = MAX(topRightSize.width, bottomRightSize.width);
    CGFloat topHeight = MAX(topLeftSize.height, topRightSize.height);
    CGFloat bottomHeight = MAX(bottomLeftSize.height, bottomRightSize.height);
    CGFloat middleWidth, middleHeight, middleY, topY, bottomY;
    NSRect middle, topEdge, bottomEdge, leftEdge, rightEdge;

    if (NSIsEmptyRect(frame))
        return;

    middleWidth = MAX(0.0, frame.size.width - leftWidth - rightWidth);
    middleHeight = MAX(0.0, frame.size.height - topHeight - bottomHeight);
    if (flipped) {
        topY = NSMinY(frame);
        bottomY = NSMaxY(frame) - bottomHeight;
        middleY = NSMinY(frame) + topHeight;
    } else {
        topY = NSMaxY(frame) - topHeight;
        bottomY = NSMinY(frame);
        middleY = NSMinY(frame) + bottomHeight;
    }

    middle = NSMakeRect(NSMinX(frame) + leftWidth, middleY,
                        middleWidth, middleHeight);
    topEdge = NSMakeRect(NSMinX(frame) + leftWidth, topY,
                         middleWidth, topHeight);
    bottomEdge = NSMakeRect(NSMinX(frame) + leftWidth, bottomY,
                            middleWidth, bottomHeight);
    leftEdge = NSMakeRect(NSMinX(frame), middleY, leftWidth, middleHeight);
    rightEdge = NSMakeRect(NSMaxX(frame) - rightWidth, middleY,
                           rightWidth, middleHeight);

    [NSGraphicsContext saveGraphicsState];
    NSRectClip(frame);
    NSCellDrawImageInRect(topLeftCorner,
            NSMakeRect(NSMinX(frame), topY, topLeftSize.width,
                       topLeftSize.height), operation, alpha);
    NSCellDrawImageInRect(topRightCorner,
            NSMakeRect(NSMaxX(frame) - topRightSize.width, topY,
                       topRightSize.width, topRightSize.height), operation,
            alpha);
    NSCellDrawImageInRect(bottomLeftCorner,
            NSMakeRect(NSMinX(frame), bottomY, bottomLeftSize.width,
                       bottomLeftSize.height), operation, alpha);
    NSCellDrawImageInRect(bottomRightCorner,
            NSMakeRect(NSMaxX(frame) - bottomRightSize.width, bottomY,
                       bottomRightSize.width, bottomRightSize.height),
            operation, alpha);

    NSCellTileImage(topEdgeFill, topEdge, operation, alpha,
                    [topEdgeFill size].width, [topEdgeFill size].height,
                    flipped);
    NSCellTileImage(bottomEdgeFill, bottomEdge, operation, alpha,
                    [bottomEdgeFill size].width, [bottomEdgeFill size].height,
                    flipped);
    NSCellTileImage(leftEdgeFill, leftEdge, operation, alpha,
                    [leftEdgeFill size].width, [leftEdgeFill size].height,
                    flipped);
    NSCellTileImage(rightEdgeFill, rightEdge, operation, alpha,
                    [rightEdgeFill size].width, [rightEdgeFill size].height,
                    flipped);
    NSCellTileImage(centerFill, middle, operation, alpha,
                    [centerFill size].width, [centerFill size].height,
                    flipped);
    [NSGraphicsContext restoreGraphicsState];
};

// Private AppKit API: the size AppKit computes for the cell. Subclasses
// override -cellSize and call this (Xcode's IDEVariablesViewPopUpButtonCell),
// so it uses the -cellSize of the nearest AppKit class instead of sending
// -cellSize again.
@implementation NSCell (XcodePrivate)

- (NSSize) _autolayout_cellSize {
    const char *appKitImage = class_getImageName([NSCell class]);
    for (Class cls = [self class]; cls != Nil; cls = class_getSuperclass(cls)) {
        const char *image = class_getImageName(cls);
        if (image != NULL && appKitImage != NULL && strcmp(image, appKitImage) == 0) {
            NSSize (*cellSize)(id, SEL) = (NSSize (*)(id, SEL))
                    class_getMethodImplementation(cls, @selector(cellSize));
            return cellSize(self, @selector(cellSize));
        }
    }
    return NSZeroSize;
}

@end
