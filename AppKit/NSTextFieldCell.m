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

#import "NSCoder+AppKit.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSTextFieldCell.h>
#import <AppKit/NSTextView+Placeholder.h>
#import <Foundation/NSKeyedArchiver.h>

// NSActionCell's private flush of the field editor into the cell.
@interface NSActionCell (NSTextFieldCellEditing)
- (void) _validateEditing;
@end

// Used before its definition: GCC, which builds the PowerPC slice, has to know the return type.
@interface NSTextFieldCell (RoundedBezelRect)
- (NSRect) _aquaRoundedBezelRectForFrame: (NSRect) frame inView: (NSView *) control;
- (NSRect) _textFrameForFrame: (NSRect) frame;
- (NSSize) _textSize: (NSAttributedString *) value inSize: (NSSize) room;
@end

@implementation NSTextFieldCell

NS_EXTRA_SYNTHESIZE_COPY(NSTextFieldCell, allowedInputSourceLocales, _allowedInputSourceLocales, NSArray *, allowedInputSourceLocales, setAllowedInputSourceLocales:)

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    if (coder.allowsKeyedCoding) {
        [coder encodeBool: NS_EXTRA(NSTextFieldCell, self)->_drawsBackground forKey: @"NSDrawsBackground"];
        [coder encodeObject: _backgroundColor forKey: @"NSBackgroundColor"];
        [coder encodeObject: _textColor forKey: @"NSTextColor"];
        [coder encodeInteger: NS_EXTRA(NSTextFieldCell, self)->_bezelStyle forKey: @"NSTextBezelStyle"];
        [coder encodeObject: NS_EXTRA(NSTextFieldCell, self)->_placeholder forKey: @"NSPlaceholderString"];
    } else {
        [NSException raise: NSInvalidArchiveOperationException
                    format: @"TODO: support unkeyed encoding in NSTextFieldCell"];
    }
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        NS_EXTRA(NSTextFieldCell, self)->_drawsBackground = [keyed decodeBoolForKey: @"NSDrawsBackground"];
        _backgroundColor =
                [[keyed decodeObjectForKey: @"NSBackgroundColor"] retain];
        _textColor = [[keyed decodeObjectForKey: @"NSTextColor"] retain];
        NS_EXTRA(NSTextFieldCell, self)->_bezelStyle = [keyed decodeIntegerForKey: @"NSTextBezelStyle"];
        NS_EXTRA(NSTextFieldCell, self)->_placeholder =
                [[keyed decodeObjectForKey: @"NSPlaceholderString"] retain];
    } else {
        NSInteger version = [coder versionForClassName: @"NSTextFieldCell"];
        if (version > 40) {
            uint8_t flags;
            [coder decodeValuesOfObjCTypes: "c@@", &flags, &_backgroundColor,
                                            &_textColor];

            NS_EXTRA(NSTextFieldCell, self)->_drawsBackground = flags & 1;
            NS_EXTRA(NSTextFieldCell, self)->_bezelStyle = (flags & 0xe) >> 1;

            if (version <= 60) {
                if ([_textColor isEqual: [NSColor textColor]])
                    [self setTextColor: [NSColor controlTextColor]];
            }
        } else if (version > 16) {
            char drawsBackground = 0;
            [coder decodeValuesOfObjCTypes: "c", &drawsBackground];
            NS_EXTRA(NSTextFieldCell, self)->_drawsBackground = drawsBackground != 0;
            [self setBackgroundColor: [coder decodeObject]];
            [self setTextColor: [coder decodeObject]];
        } else if (version > 1) {
            char drawsBackground = 0;
            [coder decodeValuesOfObjCTypes: "@@c", &_backgroundColor,
                                            &_textColor, &drawsBackground];
            NS_EXTRA(NSTextFieldCell, self)->_drawsBackground = drawsBackground != 0;
        } else {
            float bgcolor, fgcolor;
            [coder decodeValuesOfObjCTypes: "ff", &bgcolor, &fgcolor];

            if (bgcolor <= 0.0f) {
                NS_EXTRA(NSTextFieldCell, self)->_drawsBackground = FALSE;
                [self setBackgroundColor: [NSColor whiteColor]];
            } else {
                NS_EXTRA(NSTextFieldCell, self)->_drawsBackground = TRUE;
                [self setBackgroundColor:
                                [NSColor colorWithCalibratedWhite: bgcolor
                                                            alpha: 1.0]];
            }
            [self setTextColor: [NSColor colorWithCalibratedWhite: fgcolor
                                                            alpha: 1.0]];

            if (version != 0) {
                NSColor *color = [coder decodeNXColor];
                if (color != nil)
                    [self setTextColor: color];

                color = [coder decodeNXColor];
                if (color != nil)
                    [self setBackgroundColor: color];
            }
        }

        if (version <= 55) {
            // Fix some hardcoded colors
            if ([_backgroundColor isEqual: [NSColor whiteColor]])
                [self setBackgroundColor: [NSColor textBackgroundColor]];
            else if ([_backgroundColor isEqual: [NSColor lightGrayColor]])
                [self setBackgroundColor: [NSColor controlColor]];

            if ([_textColor isEqual: [NSColor blackColor]])
                [self setTextColor: [NSColor controlTextColor]];
        }
    }

    return self;
}

// QUIRK: a new text field cell has textBackgroundColor as its background
// colour, although it does not draw a background (see -[NSTextField
// initWithFrame:]). Not documented. Evidence: black-box observation on macOS
// 10.14.4 and 26.7.3 (tier 2), probe mac-probes/aqua-metric-followups.m of the
// research notes. Test: appkit-text-field-defaults.m (test_quirk_cell_defaults)
- initTextCell: (NSString *) string {
    [super initTextCell: string];
    // default for _isBezeled=NO;
    _backgroundColor = [[NSColor textBackgroundColor] retain];
    return self;
}

// Override NSCell behavior of creating an image/null type cell
- init {
    return [self initTextCell: @""];
}

// Whether the field editor tells of a change while text is marked too (NSTextView).
// Not archived (Apple's keyed archive has no key for it).
- (BOOL) wantsNotificationForMarkedText {
    return NS_EXTRA(NSTextFieldCell, self)->_wantsNotificationForMarkedText;
}

- (BOOL) acceptsFirstResponder {
    return ([self isEditable] || [self isSelectable]) && [super acceptsFirstResponder];
}

// QUIRK: the expansion frame of text that is cut off is one point larger than the cell needs, and starts where the text
// does; a wrapping cell keeps its width and grows down. Not documented. Evidence: black-box observation on macOS 10.14.4
// (tier 2). Test: tests/appkit-layout-controls-api.m
- (NSRect) expansionFrameWithFrame: (NSRect) frame inView: (NSView *) view {
    if (NSIsEmptyRect(frame) || [[self stringValue] length] == 0)
        return NSZeroRect;
    if ([self wraps]) {
        CGFloat height = [self cellSizeForBounds: NSMakeRect(0, 0, NSWidth(frame), FLT_MAX)].height;
        return height > NSHeight(frame) ? NSMakeRect(NSMinX(frame), NSMinY(frame), NSWidth(frame), height) : NSZeroRect;
    }
    NSSize size = [self cellSize];
    if (size.width <= NSWidth(frame))
        return NSZeroRect;
    if ([self isBezeled] || [self isBordered]) {
        NSRect inner = [self _valueRectForBounds: frame];
        size.width -= NSWidth(frame) - NSWidth(inner);
        size.height -= NSHeight(frame) - NSHeight(inner);
        frame.origin = inner.origin;
    }
    return NSMakeRect(NSMinX(frame), NSMinY(frame), size.width + 1, size.height + 1);
}

- (void) setWantsNotificationForMarkedText: (BOOL) flag {
    NS_EXTRA(NSTextFieldCell, self)->_wantsNotificationForMarkedText = flag;
}

- (void) dealloc {
    [_backgroundColor release];
    [_textColor release];
    [NS_EXTRA(NSTextFieldCell, self)->_placeholder release];
    [NS_EXTRA(NSTextFieldCell, self)->_allowedInputSourceLocales release];
    NS_EXTRA_FREE(NSTextFieldCell, self);
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    NSTextFieldCell *cell = [super copyWithZone: zone];
    NS_EXTRA_COPY(NSTextFieldCell, cell, self);
    NS_EXTRA(NSTextFieldCell, cell)->_placeholder =
        [NS_EXTRA(NSTextFieldCell, self)->_placeholder copyWithZone: zone];
    NS_EXTRA(NSTextFieldCell, cell)->_allowedInputSourceLocales =
        [NS_EXTRA(NSTextFieldCell, self)->_allowedInputSourceLocales copyWithZone: zone];

    cell->_backgroundColor = [_backgroundColor copy];
    cell->_textColor = [_textColor copy];

    return cell;
}

- (NSCellType) type {
    return NSTextCellType;
}

- (NSColor *) backgroundColor {
    return _backgroundColor;
}

- (NSColor *) textColor {
    return _textColor;
}

- (BOOL) drawsBackground {
    return NS_EXTRA(NSTextFieldCell, self)->_drawsBackground;
}

- (NSTextFieldBezelStyle) bezelStyle {
    return NS_EXTRA(NSTextFieldCell, self)->_bezelStyle;
}

- (NSString *) placeholderString {
    if ([NS_EXTRA(NSTextFieldCell, self)->_placeholder isKindOfClass: [NSString class]])
        return NS_EXTRA(NSTextFieldCell, self)->_placeholder;

    return nil;
}

- (NSAttributedString *) placeholderAttributedString {
    if ([NS_EXTRA(NSTextFieldCell, self)->_placeholder isKindOfClass: [NSAttributedString class]])
        return NS_EXTRA(NSTextFieldCell, self)->_placeholder;

    return nil;
}

- (void) setBackgroundColor: (NSColor *) color {
    color = [color retain];
    [_backgroundColor release];
    _backgroundColor = color;
}

- (void) setTextColor: (NSColor *) color {
    color = [color retain];
    [_textColor release];
    _textColor = color;
}

- (void) setDrawsBackground: (BOOL) flag {
    NS_EXTRA(NSTextFieldCell, self)->_drawsBackground = flag;
}

- (void) setBezelStyle: (NSTextFieldBezelStyle) value {
    NS_EXTRA(NSTextFieldCell, self)->_bezelStyle = value;
}

- (void) setPlaceholderString: (NSString *) value {
    value = [value copy];
    [NS_EXTRA(NSTextFieldCell, self)->_placeholder release];
    NS_EXTRA(NSTextFieldCell, self)->_placeholder = value;
    [self _setPlaceholderOfFieldEditor: [self _fieldEditorInView: [self controlView]]];
}

- (void) setPlaceholderAttributedString: (NSAttributedString *) value {
    value = [value copy];
    [NS_EXTRA(NSTextFieldCell, self)->_placeholder release];
    NS_EXTRA(NSTextFieldCell, self)->_placeholder = value;
    [self _setPlaceholderOfFieldEditor: [self _fieldEditorInView: [self controlView]]];
}

// titleRectForBounds is not used for generating the value rect in a text field
//
// QUIRK: the interior of a square bezel starts 2 points in from the frame and is 4 points narrower and
// 5 lower than it (4 lower with the 9 point font of the mini size), so that a field of its natural height
// (21, 19 and 15 points at the regular, small and mini sizes) holds a whole line; inside a line border it
// is 1 point in on each side. Not documented. Evidence: black-box observation of -drawingRectForBounds:
// on macOS 10.14.4 (tier 2) for fonts of 8 to 24 points in frames 10 to 34 points high. Only a 13 point
// font in a frame 21 points high gives one point more there. macOS 26 has other values.
// Test: appkit-textfield-cell-interior.m
- (NSRect) _valueRectForBounds: (NSRect) rect {
    if ([self isBezeled]) {

        switch ([self bezelStyle]) {
        default:
        case NSTextFieldSquareBezel:
            rect.origin.x += 2;
            rect.origin.y += 2;
            rect.size.width -= 4;
            rect.size.height -= [[self font] pointSize] == 9 ? 4 : 5;
            break;

        case NSTextFieldRoundedBezel:;
            CGFloat radius = rect.size.height / 2;
            rect = NSInsetRect([self _textFrameForFrame: rect], radius, 3);
            break;
        }
    } else if ([self isBordered])
        rect = NSInsetRect(rect, 1, 1);
    else
        rect = NSInsetRect(rect, 2, 0);

    return rect;
}

// The frame a bezeled value is laid out in. A rounded or search bezel keeps its height in a taller frame: the text goes
// inside it, so that the field editor does not cover it. Not so when the text wraps and two lines fit in the frame, or
// when a line does not fit in the bezel (1 point over is allowed: a small rounded bezel leaves 13 for a line of 14).
// GUESS: these two fallbacks; macOS has not been measured. Limit: only the cell's font is measured, not fonts of an
// attributed value or placeholder.
- (NSRect) _textFrameForFrame: (NSRect) frame {
    NSRect bezel = [self _aquaRoundedBezelRectForFrame: frame inView: [self controlView]];
    // what -_valueRectForBounds: takes off the height
    CGFloat inset = [self bezelStyle] == NSTextFieldRoundedBezel ? 6 : ([[self font] pointSize] == 9 ? 4 : 5);

    CGFloat line = [self _textSize: nil inSize: NSZeroSize].height;

    if (([self wraps] && 2 * line <= NSHeight(frame) - inset) || line > NSHeight(bezel) - inset + 1)
        return frame;
    return bezel;
}

- (NSRect) titleRectForBounds: (NSRect) rect {
    return [self _valueRectForBounds: rect];
}

- (NSRect) drawingRectForBounds: (NSRect) rect {
    return [self _valueRectForBounds: rect];
}

// The system text colours that lighten on an emphasized (selected row) background,
// and the light colour each is drawn with. Measured on macOS 26.7.3 and Mac OS X 10.14.4, which agree, by drawing
// over several greys: primary colours turn full white, secondary/tertiary/quaternary translucent white, disabled an
// opaque light grey, and textColor and custom colours stay unchanged. macOS changes the three translucent ones
// only as it draws; here -attributedStringValue has them already.
static NSColor *emphasizedColorForSystemTextColor(NSColor *color) {
    NSColor *selected = [NSColor alternateSelectedControlTextColor];
    if (color == nil || [color isEqual: [NSColor controlTextColor]] ||
        [color isEqual: [NSColor labelColor]])
        return selected;
    if ([color isEqual: [NSColor secondaryLabelColor]])
        return [selected colorWithAlphaComponent: 0.765];
    if ([color isEqual: [NSColor disabledControlTextColor]])
        return [NSColor colorWithSRGBRed: 0.82 green: 0.82 blue: 0.82 alpha: 1];
    if ([color isEqual: [NSColor tertiaryLabelColor]])
        return [selected colorWithAlphaComponent: 0.415];
    if ([color isEqual: [NSColor quaternaryLabelColor]])
        return [selected colorWithAlphaComponent: 0.25];
    return nil;
}

// A cell that draws a fully transparent background (such as [NSColor clearColor]) leaves
// the emphasized selection behind it visible, just as when drawsBackground is NO.
static BOOL drawsOpaqueBackground(NSTextFieldCell *cell) {
    if (![cell drawsBackground])
        return NO;
    NSColor *bg = [cell backgroundColor];
    if (bg == nil)
        return YES;
    return [bg alphaComponent] > 0.0;
}

- (NSAttributedString *) attributedStringValue {
    // Reading the value validates the editing, as NSActionCell's readers do: this override replaces NSActionCell's.
    [self _validateEditing];

    // On an emphasized (dark) background, as in a selected row of a table, a borderless, transparent cell
    // draws its system text colour as the selected text colour.
    BOOL onDarkBackground = [self isEnabled] && [self backgroundStyle] == NSBackgroundStyleEmphasized &&
                            ![self isBezeled] && !drawsOpaqueBackground(self);
    NSColor *textColor = _textColor;

    if (onDarkBackground) {
        NSColor *emphasized = emphasizedColorForSystemTextColor(textColor);
        if (emphasized != nil)
            textColor = emphasized;
    }

    if ([NS_EXTRA(NSCell, self)->_objectValue isKindOfClass: [NSAttributedString class]]) {
        if (textColor == nil && !onDarkBackground)
            return NS_EXTRA(NSCell, self)->_objectValue;
        else {
            NSMutableAttributedString *result =
                    [[NS_EXTRA(NSCell, self)->_objectValue mutableCopy] autorelease];
            NSUInteger location = 0, length = [result length];

            // The text colour fills in where the attributed text has no
            // colour of its own: the colours of the text are kept (macOS
            // 10.14.4, tests/appkit-text-field-label-attributed.m).
            while (location < length) {
                NSRange range;
                id color = [result attribute: NSForegroundColorAttributeName
                                     atIndex: location
                       longestEffectiveRange: &range
                                     inRange: NSMakeRange(location, length - location)];
                if (color == nil) {
                    if (textColor != nil)
                        [result addAttribute: NSForegroundColorAttributeName value: textColor range: range];
                } else if (onDarkBackground) {
                    NSColor *emphasized = emphasizedColorForSystemTextColor(color);
                    if (emphasized != nil)
                        [result addAttribute: NSForegroundColorAttributeName
                                       value: emphasized
                                       range: range];
                }
                location = NSMaxRange(range);
            }

            return result;
        }
    } else {
        NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
        NSMutableParagraphStyle *paraStyle =
                [[[NSParagraphStyle defaultParagraphStyle] mutableCopy]
                        autorelease];
        NSFont *font = [self font];

        if (font != nil)
            [attributes setObject: font forKey: NSFontAttributeName];

        if ([self isEnabled]) {
            if (textColor != nil)
                [attributes setObject: textColor
                               forKey: NSForegroundColorAttributeName];
        } else {
            [attributes setObject: [NSColor disabledControlTextColor]
                           forKey: NSForegroundColorAttributeName];
        }

#if 0
    if([self drawsBackground]/* && ![self isBezeled]*/){
     NSColor *color=(_backgroundColor==nil)?[NSColor controlColor]:_backgroundColor;
     [attributes setObject:color
                    forKey:NSBackgroundColorAttributeName];
    }
#endif

        [paraStyle setLineBreakMode: NS_EXTRA(NSCell, self)->_lineBreakMode];
        [paraStyle setAlignment: NS_EXTRA(NSCell, self)->_textAlignment];
        [paraStyle setBaseWritingDirection: NS_EXTRA(NSCell, self)->_writingDirection];
        [attributes setObject: paraStyle forKey: NSParagraphStyleAttributeName];

        return [[[NSAttributedString alloc] initWithString: [self stringValue]
                                                attributes: attributes]
                autorelease];
    }
}

// The space around the text that cellSize adds for the cell's border style.
// QUIRK: a square bezel adds 8 points across and 5 down (4 at the mini size),
// a line border 8 and 4, no border 4 across; a rounded bezel adds 21, 20 and
// 19 points across at the regular, small and mini sizes, and its height is
// that of the bezel (see -_aquaRoundedBezelHeight). The bezeled sizes are
// rounded up to whole points. Not documented. Evidence: black-box observation
// of cellSize, sizeToFit and titleRectForBounds: on macOS 10.14.4 (tier 2),
// probes mac-probes/aqua-metric-followups.m and -3.m of the research notes.
// Test: appkit-text-field-defaults.m (test_quirk_cell_size)
- (NSSize) _textInsetSize {
    NSControlSize size = [self controlSize];

    if ([self isBezeled]) {
        if ([self bezelStyle] == NSTextFieldRoundedBezel)
            return NSMakeSize(size == NSMiniControlSize ? 19 : (size == NSSmallControlSize ? 20 : 21), 0);
        return NSMakeSize(8, size == NSMiniControlSize ? 4 : 5);
    }
    if ([self isBordered])
        return NSMakeSize(8, 4);
    return NSMakeSize(4, 0);
}

- (CGFloat) _aquaRoundedBezelHeight {
    static const CGFloat heights[3] = {22, 19, 17};
    NSControlSize size = [self controlSize];

    return heights[size == NSSmallControlSize ? 1 : (size == NSMiniControlSize ? 2 : 0)];
}

// Rounds a bezeled cell's size up to whole points and gives a rounded bezel
// its fixed height.
- (NSSize) _adjustedCellSize: (NSSize) size {
    if (![self isBezeled])
        return size;
    size.width = ceil(size.width);
    size.height = [self bezelStyle] == NSTextFieldRoundedBezel ? [self _aquaRoundedBezelHeight] : ceil(size.height);
    return size;
}

// The number of lines a wrapping field shows at most; 0 means no limit. NSTextField's
// maximumNumberOfLines is kept here, where the text is laid out.
- (NSInteger) _maximumNumberOfLines {
    return NS_EXTRA(NSTextFieldCell, self)->_maximumNumberOfLines;
}

- (void) _setMaximumNumberOfLines: (NSInteger) value {
    NS_EXTRA(NSTextFieldCell, self)->_maximumNumberOfLines = value;
}

// The size of the value's text. Without characters it still has the height of a line of the cell's font.
- (NSSize) _textSize: (NSAttributedString *) value inSize: (NSSize) room {
    if ([value length] > 0)
        return [[NSStringDrawer sharedStringDrawer] sizeOfAttributedString: value inSize: room];
    NSFont *font = [self font];
    return [@"" sizeWithAttributes: font != nil ? [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName]
                                               : nil];
}

// A cell that wraps its text needs more height as the width shrinks: the width is that of the
// widest line the text breaks into (never more than offered) and the height that of all the
// lines, capped at the height offered and at the lines the field may show.
// -cellSize delegates to -cellSizeForBounds:{{0, 0}, {40000, 40000}} (matching macOS 26.1),
// so subclasses overriding only -cellSizeForBounds: drive both -cellSize and -cellSizeForBounds:.
- (NSSize) cellSizeForBounds: (NSRect) rect {
    CGFloat maxW = rect.size.width > 0 ? rect.size.width : 0;
    CGFloat maxH = rect.size.height > 0 ? rect.size.height : 0;
    if (maxW == 0 && maxH == 0)
        return NSZeroSize;

    NSSize inset = [self _textInsetSize];
    if (![self wraps]) {
        NSSize size = [self _textSize: [self attributedStringValue] inSize: NSZeroSize];
        NSSize adjusted = [self _adjustedCellSize: NSMakeSize(size.width + inset.width, size.height + inset.height)];
        return NSMakeSize(MIN(maxW, adjusted.width), MIN(maxH, adjusted.height));
    }

    if (maxW == 0)
        return NSZeroSize;

    NSSize room = NSMakeSize(MAX(maxW - inset.width, 1), NSStringDrawerLargeDimension);
    NSInteger maximumLines = NS_EXTRA(NSTextFieldCell, self)->_maximumNumberOfLines;
    NSSize text = NSZeroSize;
    BOOL capped = NO;
    if (maximumLines > 0) {
        // Only text with more lines than the cap is measured as capped; any other is measured as
        // without a cap, so a cap above the number of lines changes nothing.
        BOOL hidden = NO;
        NSSize cappedText = [[NSStringDrawer sharedStringDrawer] sizeOfAttributedString: [self attributedStringValue]
                                                                          fittingInSize: room
                                                                   maximumNumberOfLines: maximumLines
                                                                          lastLineRange: NULL
                                                                          hasHiddenText: &hidden];
        if (hidden) {
            text = cappedText;
            capped = YES;
        }
    }
    if (!capped)
        text = [self _textSize: [self attributedStringValue] inSize: room];

    NSSize size = [self _adjustedCellSize: NSMakeSize(text.width + inset.width, ceil(text.height) + inset.height)];

    return NSMakeSize(MIN(maxW, size.width), MIN(maxH, size.height));
}

- (NSSize) cellSize {
    return [self cellSizeForBounds: NSMakeRect(0, 0, 40000, 40000)];
}

- (void) editWithFrame: (NSRect) frame
                inView: (NSView *) view
                editor: (NSText *) editor
              delegate: (id) delegate
                 event: (NSEvent *) event
{
    frame = [self drawingRectForBounds: frame];
    [super editWithFrame: frame
                  inView: view
                  editor: editor
                delegate: delegate
                   event: event];
}

- (void) selectWithFrame: (NSRect) frame
                  inView: (NSView *) view
                  editor: (NSText *) editor
                delegate: (id) delegate
                   start: (NSInteger) location
                  length: (NSInteger) length
{
    frame = [self drawingRectForBounds: frame];
    [super selectWithFrame: frame
                    inView: view
                    editor: editor
                  delegate: delegate
                     start: location
                    length: length];
}

// The placeholder as it is drawn, or nil without one: an attributed placeholder as it is, a plain
// one in the placeholder text color.
- (NSAttributedString *) _placeholderToDrawWithValue: (NSAttributedString *) value {
    id placeholder = NS_EXTRA(NSTextFieldCell, self)->_placeholder;
    if ([placeholder length] == 0)
        return nil;
    if ([placeholder isKindOfClass: [NSAttributedString class]])
        return placeholder;
    if (![placeholder isKindOfClass: [NSString class]])
        return nil;
    NSMutableAttributedString *placeString = [[value mutableCopy] autorelease];
    [[placeString mutableString] setString: placeholder];
    // in the cell's font and alignment, as a value is: an empty value has no attributes to take them from
    NSMutableParagraphStyle *style = [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];
    [style setAlignment: [self alignment]];
    [style setBaseWritingDirection: [self baseWritingDirection]];
    NSMutableDictionary *attributes = [NSMutableDictionary dictionaryWithObjectsAndKeys:
            [NSColor placeholderTextColor], NSForegroundColorAttributeName, style, NSParagraphStyleAttributeName, nil];
    if ([self font] != nil)
        [attributes setObject: [self font] forKey: NSFontAttributeName];
    [placeString addAttributes: attributes range: NSMakeRange(0, [placeString length])];
    return placeString;
}

// The field editor shown over this cell in the given view, or nil.
- (NSText *) _fieldEditorInView: (NSView *) view {
    if (![view isKindOfClass: [NSTextField class]] || [(NSTextField *) view cell] != self)
        return nil;
    NSText *editor = [(NSTextField *) view currentEditor];
    return [editor isDescendantOf: view] ? editor : nil;
}

// While the field is edited, the field editor covers the cell; it shows the placeholder while
// the text is empty, as the cell does.
- (void) _setPlaceholderOfFieldEditor: (NSText *) editor {
    if (![editor isKindOfClass: [NSTextView class]])
        return;
    NSAttributedString *placeholder = [self _placeholderToDrawWithValue: [[[NSAttributedString alloc] init] autorelease]];
    [(NSTextView *) editor _setPlaceholderForEmptyText: placeholder];
}

static NSTextAlignment resolvedFieldAlignment(NSTextFieldCell *cell, NSView *view) {
    NSTextAlignment alignment = [cell alignment];
    if (alignment == NSTextAlignmentNatural &&
            [view isKindOfClass: [NSTextField class]] &&
            [(NSTextField *)view resolvesNaturalAlignmentWithBaseWritingDirection]) {
        NSWritingDirection direction = [cell baseWritingDirection];
        if (direction == NSWritingDirectionLeftToRight)
            return NSTextAlignmentLeft;
        if (direction == NSWritingDirectionRightToLeft)
            return NSTextAlignmentRight;
    }
    return alignment;
}

- (NSText *) setUpFieldEditorAttributes: (NSText *) editor {
    editor = [super setUpFieldEditorAttributes: editor];
    NSTextAlignment alignment = resolvedFieldAlignment(self, [self controlView]);
    if (alignment != [self alignment])
        [editor setAlignment: alignment];
    [self _setPlaceholderOfFieldEditor: editor];
    return editor;
}

- (void) drawInteriorWithFrame: (NSRect) frame inView: (NSView *) control {
    // The field editor of an edited field shows the text or placeholder, and may draw no background to hide a second copy.
    if ([self _fieldEditorInView: control] != nil)
        return;

    // Subclasses such as token field cells reserve interior space by overriding -drawingRectForBounds:
    // without overriding -titleRectForBounds: (observed on macOS 26.1: -drawInteriorWithFrame:inView:,
    // -editWithFrame:..., and -selectWithFrame:... call -drawingRectForBounds: and not -titleRectForBounds:).
    NSRect titleRect = [self drawingRectForBounds: frame];

    NSAttributedString *drawValue = [self attributedStringValue];

    if ([drawValue length] == 0) {
        NSAttributedString *placeholder = [self _placeholderToDrawWithValue: drawValue];
        if (placeholder != nil)
            drawValue = placeholder;
    }
    NSTextAlignment alignment = resolvedFieldAlignment(self, control);
    if (alignment != [self alignment] && [drawValue length] > 0) {
        NSMutableAttributedString *resolved = [[drawValue mutableCopy] autorelease];
        NSUInteger index = 0;
        while (index < [resolved length]) {
            NSRange range;
            NSParagraphStyle *style = [resolved attribute: NSParagraphStyleAttributeName atIndex: index effectiveRange: &range];
            if (style == nil || [style alignment] == NSTextAlignmentNatural) {
                NSMutableParagraphStyle *newStyle = [[(style ?: [NSParagraphStyle defaultParagraphStyle]) mutableCopy] autorelease];
                [newStyle setAlignment: alignment];
                [resolved addAttribute: NSParagraphStyleAttributeName value: newStyle range: range];
            }
            index = NSMaxRange(range);
        }
        drawValue = resolved;
    }
    NSInteger maximumLines = NS_EXTRA(NSTextFieldCell, self)->_maximumNumberOfLines;
    BOOL hidden = NO;
    NSSize lines = NSZeroSize;
    if (maximumLines > 0 && [self wraps] && [drawValue length] > 0)
        lines = [[NSStringDrawer sharedStringDrawer] sizeOfAttributedString: drawValue
                                                              fittingInSize: NSMakeSize(titleRect.size.width, NSStringDrawerLargeDimension)
                                                       maximumNumberOfLines: maximumLines
                                                              lastLineRange: NULL
                                                              hasHiddenText: &hidden];
    // Text that fits the cap is drawn as without one.
    if (hidden) {
        // Show whole lines only, the first maximumLines of them, with the last one ending in an
        // ellipsis when the cell truncates its last visible line.
        NSRect textRect = titleRect;
        textRect.size.height = MIN(lines.height, titleRect.size.height);
        // GUESS: the text is anchored at the top edge of the rect it is drawn in, as the
        // -drawWithRect:options: path does for a context that is not flipped; not checked on a display.
        if (![[NSGraphicsContext currentContext] isFlipped])
            textRect.origin.y = NSMaxY(titleRect) - textRect.size.height;

        NSStringDrawingOptions options = NSStringDrawingUsesLineFragmentOrigin;
        if ([self truncatesLastVisibleLine])
            options |= NSStringDrawingTruncatesLastVisibleLine;
        [drawValue drawWithRect: textRect options: options];
        return;
    }
    [drawValue _clipAndDrawInRect: titleRect
                   lineBreakMode: NS_EXTRA(NSCell, self)->_lineBreakMode];
}

// QUIRK: the rounded bezel of a text field and the bezel of a search field are 22, 19 and 17 points high (regular,
// small and mini control sizes) and are centred vertically in a taller frame, the odd point going above. Not
// documented. Evidence: black-box renders of NSTextField and NSSearchField in frames 14 to 32 points high on macOS
// 10.14.4 (tier 2), probe mac-probes/aqua-toolbar-2.m of the research notes.
// Test: appkit-toolbar-controls-aqua.m (test_quirk_field_bezels)
- (NSRect) _aquaRoundedBezelRectForFrame: (NSRect) frame inView: (NSView *) control {
    CGFloat height = [self _aquaRoundedBezelHeight];

    if (NSHeight(frame) <= height)
        return frame;

    CGFloat above = ceil((NSHeight(frame) - height) / 2);

    frame.origin.y += [control isFlipped] ? above : NSHeight(frame) - height - above;
    frame.size.height = height;
    return frame;
}

- (void) _drawSquareBezelInRect: (NSRect) frame inView: (NSView *) control {
    [[control graphicsStyle] drawTextFieldBorderInRect: frame bezeledNotLine: YES enabled: [self isEnabled]];
}

// Where the bezel is drawn in the frame
- (NSRect) _bezelRectForFrame: (NSRect) frame inView: (NSView *) control {
    return [self bezelStyle] == NSTextFieldRoundedBezel ? [self _aquaRoundedBezelRectForFrame: frame inView: control] : frame;
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) control {
    // What the background fills inside a border that is not a bezel.
    NSRect backRect = frame;

    _controlView = control;

    if ([self isBezeled]) {
        switch ([self bezelStyle]) {
        default:
        case NSTextFieldSquareBezel:
            [self _drawSquareBezelInRect: frame inView: control];
            break;

        case NSTextFieldRoundedBezel:
            // QUIRK: the rounded bezel has a 4 point radius on macOS 10.14, not that of a capsule; see
            // -drawRoundedTextFieldBezelInRect:radius:enabled:
            [[control graphicsStyle] drawRoundedTextFieldBezelInRect: [self _aquaRoundedBezelRectForFrame: frame
                                                                                                  inView: control]
                                                              radius: 4
                                                             enabled: [self isEnabled]];
            break;
        }

    } else {
        if ([self isBordered]) {
            [[control graphicsStyle] drawTextFieldBorderInRect: frame
                                                bezeledNotLine: NO
                                                       enabled: [self isEnabled]];
            backRect = NSInsetRect(frame, 1, 1);
        } else {
            backRect = [self _valueRectForBounds: frame];
        }
    }

    if ([self drawsBackground]) {
        NSColor *color = (_backgroundColor == nil) ? [NSColor controlColor] : _backgroundColor;

        if ([self isBezeled])
            [[control graphicsStyle] drawTextFieldBackground: color
                                                     inFrame: frame
                                                   bezelRect: [self _bezelRectForFrame: frame inView: control]
                                                     rounded: [self bezelStyle] == NSTextFieldRoundedBezel];
        else if (!NSIsEmptyRect(backRect)) {
            [color setFill];
            NSRectFillUsingOperation(backRect, NSCompositeSourceOver);
        }
    }

    [self drawInteriorWithFrame: frame inView: control];
}

@end

@implementation NSTextFieldCell (Bindings)

- (CGFloat) _fontSize {
    return [NS_EXTRA(NSCell, self)->_font pointSize];
}
- (void) _setFontSize: (CGFloat) fontSize {
    NSString *fontName = [NS_EXTRA(NSCell, self)->_font fontName];
    [self setFont: [NSFont fontWithName: fontName size: fontSize]];
}
- (NSString *) _fontFamilyName {
    return [NS_EXTRA(NSCell, self)->_font familyName];
}
- (void) _setFontFamilyName: (NSString *) familyName {
    if (!familyName) {
        return;
    }

    NSLog(@"_setFontFamilyName: %@", familyName);

    CGFloat currentSize = [NS_EXTRA(NSCell, self)->_font pointSize];
    [self setFont: [NSFont fontWithName: familyName size: currentSize]];
}

- (id) _replacementKeyPathForBinding: (id) binding {
    if ([binding isEqual: @"value"])
        return @"objectValue";
    return [super _replacementKeyPathForBinding: binding];
}

@end
