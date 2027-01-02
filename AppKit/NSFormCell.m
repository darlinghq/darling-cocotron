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

#import <objc/runtime.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSForm.h>
#import <AppKit/NSFormCell.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSTextFieldCell.h>
#import <Foundation/NSKeyedArchiver.h>

// QUIRK: between the title and the field. A title is as wide as its text and the padding. Evidence: black-box observation on macOS
// 26.7.3 (tier 2). Test: tests/appkit-form-entries.m
#define TITLE_GAP 3
#define TITLE_PADDING 4

@interface NSForm (Titles)
- (CGFloat) _widestTitle;
@end

@interface NSFormCell (Measuring)
- (CGFloat) _measuredTitleWidth;
@end

static char preferredTextWidthKey;

@implementation NSFormCell

// Keyed only; the keys -initWithCoder: reads, and a Darling one for the placeholder.
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        NSUnimplementedMethod();
        return;
    }
    [super encodeWithCoder: coder];
    [coder encodeDouble: _titleWidth forKey: @"NSTitleWidth"];
    if ([self preferredTextFieldWidth] >= 0)
        [coder encodeDouble: [self preferredTextFieldWidth] forKey: @"NSPreferredTextFieldWidth"];
    [coder encodeObject: _titleCell forKey: @"NSTitleCell"];
    [coder encodeObject: _placeholder forKey: @"DarlingPlaceholder"];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        _titleWidth = [keyed decodeDoubleForKey: @"NSTitleWidth"];
        if ([keyed containsValueForKey: @"NSPreferredTextFieldWidth"])
            [self setPreferredTextFieldWidth: [keyed decodeDoubleForKey: @"NSPreferredTextFieldWidth"]];
        _titleCell = [[keyed decodeObjectForKey: @"NSTitleCell"] retain];
        _placeholder = [[keyed decodeObjectForKey: @"DarlingPlaceholder"] copy];
    } else {
        // The title width and the title cell; versions 17 to 40 read the cell separately.
        // The width is archived as a float, which is narrower than a CGFloat.
        NSInteger version = [coder versionForClassName: @"NSFormCell"];
        float titleWidth;

        if (version >= 17 && version < 41) {
            [coder decodeValuesOfObjCTypes: "f", &titleWidth];
            _titleCell = [[coder decodeObject] retain];
        } else {
            [coder decodeValuesOfObjCTypes: "f@", &titleWidth, &_titleCell];
        }
        _titleWidth = titleWidth;
    }
    return self;
}

- copyWithZone: (NSZone *) zone {
    NSFormCell *copy = [super copyWithZone: zone];

    copy->_titleCell = [_titleCell copy];
    copy->_placeholder = [_placeholder copy];
    copy->_controlView = nil; // it is not in the form
    if ([self preferredTextFieldWidth] >= 0)
        [copy setPreferredTextFieldWidth: [self preferredTextFieldWidth]];

    return copy;
}

- initTextCell: (NSString *) value {
    [super initTextCell: @""];
    _titleCell = [[NSTextFieldCell alloc] initTextCell: value];
    [_titleCell setAlignment: NSRightTextAlignment];
    _titleWidth = -1;
    [self setEditable: YES];
    [self setBezeled: YES];
    return self;
}

- init {
    return [self initTextCell: @""];
}

- (void) dealloc {
    [_titleCell release];
    [_placeholder release];
    [super dealloc];
}

- (NSCellType) type {
    return NSTextCellType;
}

// -1 until it is set, as observed on macOS 10.14.4 and 26.7.3
- (CGFloat) preferredTextFieldWidth {
    NSNumber *width = objc_getAssociatedObject(self, &preferredTextWidthKey);
    return width != nil ? [width doubleValue] : -1;
}

- (void) setPreferredTextFieldWidth: (CGFloat) width {
    objc_setAssociatedObject(self, &preferredTextWidthKey, [NSNumber numberWithDouble: width], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [[self controlView] invalidateIntrinsicContentSize];
}

// The title and the text beside it, or the preferred width of the text. Observed on macOS 10.14.4 and 26.7.3: 4 points are added to
// a preferred width, 12 to the width of the text. Test: tests/appkit-matrix-form-settings.m
- (NSSize) cellSize {
    CGFloat preferred = [self preferredTextFieldWidth];
    NSSize text = [[self attributedStringValue] size];
    NSSize title = [[self attributedTitle] size];
    CGFloat height = MAX(MAX(text.height, title.height), [(NSFont *) [self font] defaultLineHeightForFont]);
    return NSMakeSize([self titleWidth] + (preferred >= 0 ? preferred + 4 : text.width + 12),
                      ceil(height) + ([self isBezeled] ? 6 : [self isBordered] ? 2 : 0));
}

- (BOOL) isOpaque {
    if ((_titleWidth == 0 || [[self title] length] == 0) && [self isBezeled])
        return YES;

    return NO;
}

// The width of the title by itself; negative if the program has set one.
- (CGFloat) _automaticTitleWidth {
    return _titleWidth < 0 ? [self _measuredTitleWidth] : -1;
}

// The width that a nib or the program has set; negative if there is none.
- (CGFloat) _ownTitleWidth {
    return _titleWidth;
}

- (CGFloat) _measuredTitleWidth {
    return [[self attributedTitle] size].width + TITLE_PADDING;
}

// QUIRK: a title without a width of its own is as wide as the widest of these in its form, so that the fields line up. Before the form
// shows the entry it is as wide as its text. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-form-entries.m
- (CGFloat) titleWidth {
    if (_titleWidth >= 0)
        return _titleWidth;
    if ([[self controlView] isKindOfClass: [NSForm class]])
        return [(NSForm *) [self controlView] _widestTitle];
    return [self _automaticTitleWidth];
}

- (CGFloat) titleWidth: (NSSize) size {
    // FIX, a title that is too wide wraps
    return MIN([self titleWidth], size.width);
}

- (NSString *) title {
    return [_titleCell stringValue];
}

- (NSAttributedString *) attributedTitle {
    return [_titleCell attributedStringValue];
}

- (NSFont *) titleFont {
    return [_titleCell font];
}

- (NSTextAlignment) titleAlignment {
    return [_titleCell alignment];
}

- (NSWritingDirection) titleBaseWritingDirection {
    return [_titleCell baseWritingDirection];
}

- (NSString *) placeholderString {
    if ([_placeholder isKindOfClass: [NSString class]])
        return _placeholder;

    return nil;
}

- (NSAttributedString *) placeholderAttributedString {
    if ([_placeholder isKindOfClass: [NSAttributedString class]])
        return _placeholder;

    return nil;
}

// A negative width makes it follow the title again.
- (void) setTitleWidth: (CGFloat) value {
    _titleWidth = value;
    [[self controlView] setNeedsDisplay: YES]; // the other fields can move too
}

- (void) setTitle: (NSString *) value {
    [_titleCell setStringValue: value];
    [[self controlView] setNeedsDisplay: YES];
}

- (void) setAttributedTitle: (NSAttributedString *) value {
    [_titleCell setAttributedStringValue: value];
    [[self controlView] setNeedsDisplay: YES];
}

- (void) setTitleFont: (NSFont *) value {
    [_titleCell setFont: value];
    [[self controlView] setNeedsDisplay: YES];
}

- (void) setTitleAlignment: (NSTextAlignment) value {
    [_titleCell setAlignment: value];
}

- (void) setTitleBaseWritingDirection: (NSWritingDirection) value {
    [_titleCell setBaseWritingDirection: value];
}

- (void) setPlaceholderString: (NSString *) value {
    value = [value copy];
    [_placeholder release];
    _placeholder = value;
}

- (void) setPlaceholderAttributedString: (NSAttributedString *) value {
    value = [value copy];
    [_placeholder release];
    _placeholder = value;
}

- (void) setTitleWithMnemonic: (NSString *) value {
    NSString *stripped = value;
    if (value != nil) {
        NSRange marker = [value rangeOfString: @"&"];
        if (marker.location != NSNotFound)
            stripped = [value stringByReplacingCharactersInRange: marker withString: @""];
    }
    [self setTitle: stripped];
}

- (void) setEnabled: (BOOL) enabled {
    [super setEnabled: enabled];
    [_titleCell setEnabled: enabled];
}

- (NSAttributedString *) attributedStringValue {
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    NSMutableParagraphStyle *paraStyle =
            [[[NSParagraphStyle defaultParagraphStyle] mutableCopy]
                    autorelease];
    NSFont *font = [self font];

    if (font != nil)
        [attributes setObject: font forKey: NSFontAttributeName];

    [attributes setObject: [self isEnabled] ? [NSColor controlTextColor]
                                            : [NSColor disabledControlTextColor]
                   forKey: NSForegroundColorAttributeName];

    [attributes setObject: [NSColor whiteColor]
                   forKey: NSBackgroundColorAttributeName];

    [paraStyle setLineBreakMode: NS_EXTRA(NSCell, self)->_lineBreakMode];
    [paraStyle setAlignment: NS_EXTRA(NSCell, self)->_textAlignment];
    [attributes setObject: paraStyle forKey: NSParagraphStyleAttributeName];

    return [[[NSAttributedString alloc] initWithString: [self stringValue]
                                            attributes: attributes]
            autorelease];
}

- (void) drawInteriorWithFrame: (NSRect) frame inView: (NSView *) control {
    NSAttributedString *title = [self attributedTitle];
    NSAttributedString *value = [self attributedStringValue];
    NSSize titleSize = [title size];
    NSRect titleRect;
    NSRect valueRect;
    CGFloat titleWidth = round([self titleWidth]);

    titleRect.origin.x = frame.origin.x;
    titleRect.origin.y =
            frame.origin.y + floor((frame.size.height - titleSize.height) / 2);
    titleRect.size.width = titleWidth;
    titleRect.size.height = titleSize.height;

    [title _clipAndDrawInRect: titleRect];

    valueRect = frame;
    valueRect.origin.x += (titleWidth + TITLE_GAP);
    valueRect.size.width -= (titleWidth + TITLE_GAP);

    if ([self isBezeled]) {
        NSDrawWhiteBezel(valueRect, valueRect);
    }

    valueRect = [self titleRectForBounds: frame];

    [value _clipAndDrawInRect: valueRect];
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) control {
    _controlView = control;

    [self drawInteriorWithFrame: frame inView: control];
}

- (NSRect) titleRectForBounds: (NSRect) rect {
    CGFloat titleWidth = round([self titleWidth]);

    rect.origin.x += (titleWidth + TITLE_GAP);
    rect.size.width -= (titleWidth + TITLE_GAP);

    if ([self isBezeled])
        rect = NSInsetRect(rect, 3, 3);

    return rect;
}

- (void) editWithFrame: (NSRect) frame
                inView: (NSView *) view
                editor: (NSText *) editor
              delegate: (id) delegate
                 event: (NSEvent *) event
{

    frame = [self titleRectForBounds: frame];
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

    frame = [self titleRectForBounds: frame];
    [super selectWithFrame: frame
                    inView: view
                    editor: editor
                  delegate: delegate
                     start: location
                    length: length];
}

@end
