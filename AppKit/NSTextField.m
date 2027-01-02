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
#import "NSKeyValueBinding/NSObject+BindingSupport.h"
#import "NSKeyValueBinding/NSTextFieldBinder.h"
#import <AppKit/NSApplication.h>
#import "NSControl-Private.h"
#import "NSStringDrawer.h"
#import <AppKit/NSCursor.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSDragging.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSTableView.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSTextFieldCell.h>
#import <AppKit/NSTextStorage.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSWindow.h>
#import "NSViewLayoutInternal.h"
#import <AppKit/NSLinkedOnOrAfter.h>
#import <objc/runtime.h>

@interface NSTextFieldCell (BezelRect)
- (NSRect) _bezelRectForFrame: (NSRect) frame inView: (NSView *) control;
@end

@interface NSTextView (TypingAttributesPrivate)
- (void) _updateTypingAttributes;
@end

@interface NSTextFieldCell (Private)

- (CGFloat) _fontSize;
- (void) _setFontSize: (CGFloat) fontSize;
- (NSString *) _fontFamilyName;
- (void) _setFontFamilyName: (NSString *) familyName;

@end

@interface NSTextFieldCell (NSTextFieldInset)
- (NSSize) _textInsetSize;
- (NSInteger) _maximumNumberOfLines;
- (void) _setMaximumNumberOfLines: (NSInteger) value;
@end

@interface NSTextField ()
- (void) _setDefaultBackground;
- (void) _flushCurrentEditor;
@end

@implementation NSTextField

// A label and a borderless field let text reach past their bounds; a bezel or a border keeps it in (macOS 26.7.3).
- (NSRect) _textOverhangRect {
    if ([self isBezeled] || [self isBordered] || [self currentEditor] != nil)
        return NSZeroRect;
    NSTextFieldCell *cell = [self cell];
    if (![[NSStringDrawer sharedStringDrawer] _textMayOverhang: [cell stringValue]])
        return NSZeroRect;
    return [self _overhangRectForText: [cell attributedStringValue]
                               inRect: [cell drawingRectForBounds: [self bounds]]
                                wraps: [cell wraps]
                             centered: NO];
}

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

- (BOOL) importsGraphics {
    return [[self cell] importsGraphics];
}

- (void) setImportsGraphics: (BOOL) flag {
    [[self cell] setImportsGraphics: flag];
    NSText *editor = [self currentEditor];
    if ([editor isKindOfClass: [NSTextView class]])
        [(NSTextView *)editor setImportsGraphics: flag];
}

- (NSLineBreakStrategy) lineBreakStrategy {
    return NS_EXTRA(NSTextField, self)->_lineBreakStrategy;
}

- (void) setLineBreakStrategy: (NSLineBreakStrategy) strategy {
    NS_EXTRA(NSTextField, self)->_lineBreakStrategy = strategy;
    // The text drawer currently uses the line break mode only.
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

// The placeholder shown is the first of several (the cell's, which is the one archived): nothing here chooses a shorter
// one where it does not fit.
static void setPlaceholders(NSTextField *self, NSArray *plain, NSArray *attributed) {
    plain = [plain copy];
    attributed = [attributed copy];
    [NS_EXTRA(NSTextField, self)->_placeholderStrings release];
    [NS_EXTRA(NSTextField, self)->_placeholderAttributedStrings release];
    NS_EXTRA(NSTextField, self)->_placeholderStrings = plain;
    NS_EXTRA(NSTextField, self)->_placeholderAttributedStrings = attributed;
}

- (NSArray *) placeholderStrings {
    NSArray *strings = NS_EXTRA(NSTextField, self)->_placeholderStrings;
    NSString *first = [self placeholderString];
    if (strings != nil)
        return strings;
    return first != nil ? [NSArray arrayWithObject: first] : [NSArray array];
}

- (void) setPlaceholderStrings: (NSArray *) strings {
    [self setPlaceholderString: [strings count] > 0 ? [strings objectAtIndex: 0] : nil];
    setPlaceholders(self, strings, nil);
}

- (NSArray *) placeholderAttributedStrings {
    NSArray *strings = NS_EXTRA(NSTextField, self)->_placeholderAttributedStrings;
    NSAttributedString *first = [self placeholderAttributedString];
    if (strings != nil)
        return strings;
    return first != nil ? [NSArray arrayWithObject: first] : nil;
}

- (void) setPlaceholderAttributedStrings: (NSArray *) strings {
    [self setPlaceholderAttributedString: [strings count] > 0 ? [strings objectAtIndex: 0] : nil];
    setPlaceholders(self, nil, strings);
}

- (BOOL) resolvesNaturalAlignmentWithBaseWritingDirection {
    return NS_EXTRA(NSTextField, self)->_resolvesNaturalAlignment;
}

- (void) setResolvesNaturalAlignmentWithBaseWritingDirection: (BOOL) flag {
    NS_EXTRA(NSTextField, self)->_resolvesNaturalAlignment = flag;
    NSText *editor = [self currentEditor];
    if (editor != nil && [self alignment] == NSTextAlignmentNatural) {
        NSWritingDirection direction = [self baseWritingDirection];
        NSTextAlignment alignment = NSTextAlignmentNatural;
        if (flag && direction != NSWritingDirectionNatural)
            alignment = direction == NSWritingDirectionRightToLeft ? NSTextAlignmentRight : NSTextAlignmentLeft;
        [editor setAlignment: alignment];
    }
    [self setNeedsDisplay: YES];
}

- (CGFloat) preferredMaxLayoutWidth {
    return NS_EXTRA(NSTextField, self)->_preferredMaxLayoutWidth;
}

// The width wrapped text is laid out in is part of the intrinsic size, so a change invalidates it.
- (void) setPreferredMaxLayoutWidth: (CGFloat) width {
    if (NS_EXTRA(NSTextField, self)->_preferredMaxLayoutWidth == width)
        return;
    NS_EXTRA(NSTextField, self)->_preferredMaxLayoutWidth = width;
    [self invalidateIntrinsicContentSize];
}

- (void) dealloc {
    // A weak slot has to be unregistered before the memory holding it goes.
    objc_storeWeak(&_delegate, nil);
    [NS_EXTRA(NSTextField, self)->_placeholderStrings release];
    [NS_EXTRA(NSTextField, self)->_placeholderAttributedStrings release];
    [NS_EXTRA(NSTextField, self)->_contentType release];
    NS_EXTRA_FREE(NSTextField, self);
    [super dealloc];
}

// A non-editable, non-selectable, borderless field without background that shows
// the attributed text, sized to fit it. The line break mode comes from the
// string's paragraph style; without one the cell's default (word wrapping)
// stays, as observed on macOS.
+ (instancetype) labelWithAttributedString: (NSAttributedString *) attributedStringValue {
    NSTextField *label = [[[self alloc] initWithFrame: NSZeroRect] autorelease];
    [label setAttributedStringValue: attributedStringValue];
    [label setBezeled: NO];
    [label setBordered: NO];
    [label setDrawsBackground: NO];
    [label setEditable: NO];
    [label setSelectable: NO];
    if ([attributedStringValue length] > 0) {
        NSParagraphStyle *style = [attributedStringValue attribute: NSParagraphStyleAttributeName
                                                           atIndex: 0
                                                    effectiveRange: NULL];
        // QUIRK: the field's lineBreakMode follows the paragraph style of the text. Not
        // documented beyond the header saying the mode is "determined by" the style.
        // Evidence: black-box observation on macOS 10.14.4 (tier 2; macOS 26.7.3 reports
        // word wrapping for every style, the wider older behaviour is followed).
        // Test: tests/appkit-text-field-label-attributed.m
        if (style != nil)
            [label setLineBreakMode: [style lineBreakMode]];
    }
    [label sizeToFit];
    return label;
}

+ (Class) cellClass {
    Class registered = [self _registeredCellClassUpTo: [NSTextField class]];
    return registered != Nil ? registered : [NSTextFieldCell class];
}

+ (instancetype) labelWithString: (NSString *) stringValue {
    NSTextField *label = [[[self alloc] initWithFrame: NSZeroRect] autorelease];
    [label setStringValue: (stringValue != nil) ? stringValue : @""];
    [label setBezeled: NO];
    [label setDrawsBackground: NO];
    [label setEditable: NO];
    [label setSelectable: NO];
    [label setFont: [NSFont systemFontOfSize: [NSFont systemFontSize]]];
    // A label stays on one line: it clips rather than wraps.
    [label setLineBreakMode: NSLineBreakByClipping];
    [label sizeToFit];
    return label;
}

+ (instancetype) wrappingLabelWithString: (NSString *) stringValue {
    NSTextField *label = [[[self alloc] initWithFrame: NSZeroRect] autorelease];
    [label setStringValue: (stringValue != nil) ? stringValue : @""];
    [label setBezeled: NO];
    [label setDrawsBackground: NO];
    [label setEditable: NO];
    [label setSelectable: YES];
    [label setFont: [NSFont systemFontOfSize: [NSFont systemFontSize]]];
    [label setLineBreakMode: NSLineBreakByWordWrapping];
    return label;
}

+ (instancetype) textFieldWithString: (NSString *) stringValue {
    NSTextField *field = [[[self alloc] initWithFrame: NSZeroRect] autorelease];
    [field setStringValue: (stringValue != nil) ? stringValue : @""];
    [field setBezeled: YES];
    [field setDrawsBackground: YES];
    [field setEditable: YES];
    [field setSelectable: YES];
    [field setFont: [NSFont systemFontOfSize: [NSFont systemFontSize]]];
    [field sizeToFit];
    return field;
}

+ (Class) _binderClassForBinding: (id) binding {
    if ([binding isEqual: @"value"])
        return [_NSTextFieldBinder class];
    else
        return [super _binderClassForBinding: binding];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];
    [self registerForDraggedTypes:
                    [NSArray arrayWithObject: NSStringPboardType]];
    NS_EXTRA(NSTextField, self)->_automaticTextCompletionEnabled = YES;

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        [self setDelegate: [keyed decodeObjectForKey: @"NSDelegate"]];
        NS_EXTRA(NSTextField, self)->_errorAction = NSSelectorFromString(
                [keyed decodeObjectForKey: @"NSErrorAction"]);

        NS_EXTRA(NSTextField, self)->_lineBreakStrategy = [keyed decodeIntegerForKey: @"NSLineBreakStrategy"];
        NS_EXTRA(NSTextField, self)->_resolvesNaturalAlignment =
                [keyed decodeBoolForKey: @"NS.resolvesNaturalAlignmentWithBaseWritingDirection"];
        NS_EXTRA(NSTextField, self)->_preferredMaxLayoutWidth =
                [keyed decodeDoubleForKey: @"NSPreferredMaxLayoutWidth"];
        // TODO
    } else {
        NSInteger version = [coder versionForClassName: @"NSTextField"];

        if (version < 25) {
            // As in NSView: a new field has no link to clear.
            NSView *nextKeyView = [coder decodeObject];
            if (nextKeyView != nil)
                [self setNextKeyView: nextKeyView];
            [[coder decodeObject] setNextKeyView: self];
        }

        [self setDelegate: [coder decodeObject]];
        [coder decodeValuesOfObjCTypes: ":", &NS_EXTRA(NSTextField, self)->_errorAction];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    if (coder.allowsKeyedCoding) {
        id delegate = objc_loadWeak(&_delegate);
        // A delegate that can be archived goes with the field; one that cannot is kept only where something else
        // encodes it, so that copying the field does not raise
        if ([delegate conformsToProtocol: @protocol(NSCoding)])
            [coder encodeObject: delegate forKey: @"NSDelegate"];
        else
            [coder encodeConditionalObject: delegate forKey: @"NSDelegate"];
        [coder encodeObject: NSStringFromSelector(NS_EXTRA(NSTextField, self)->_errorAction)
                     forKey: @"NSErrorAction"];
        if ([self lineBreakStrategy] != NSLineBreakStrategyNone)
            [coder encodeInteger: [self lineBreakStrategy] forKey: @"NSLineBreakStrategy"];
        if ([self resolvesNaturalAlignmentWithBaseWritingDirection])
            [coder encodeBool: YES forKey: @"NS.resolvesNaturalAlignmentWithBaseWritingDirection"];
        [coder encodeDouble: NS_EXTRA(NSTextField, self)->_preferredMaxLayoutWidth
                     forKey: @"NSPreferredMaxLayoutWidth"];
        // TODO
    } else {
        [NSException raise: NSInvalidArchiveOperationException
                    format: @"TODO: support unkeyed encoding in NSTextField"];
    }
}

// With a preferred maximum width, the cell's text wraps at that width: the intrinsic height is
// that of the wrapped lines and the width that of the widest of them. An editable field has no
// intrinsic width, and its height is that of a single line whatever width it wraps at (black-box
// observation on macOS 10.14.4 and 26.7.3, tests/appkit-toolbar-item-view-no-compound-resize.m).
- (NSSize) intrinsicContentSize {
    CGFloat maxWidth = NS_EXTRA(NSTextField, self)->_preferredMaxLayoutWidth;
    NSCell *cell = [self cell];

    if ([self isEditable]) {
        NSSize size = [super intrinsicContentSize];
        size.width = NSViewNoIntrinsicMetric;
        return size;
    }
    if (maxWidth > 0 && [cell wraps]) {
        NSSize size = [cell cellSizeForBounds: NSMakeRect(0, 0, maxWidth, NSStringDrawerLargeDimension)];
        NSSize inset = [(NSTextFieldCell *) cell _textInsetSize];

        return NSMakeSize(ceil(size.width - inset.width), size.height);
    }
    return [super intrinsicContentSize];
}

// QUIRK: a wrapping text field without a preferredMaxLayoutWidth that is laid out with constraints,
// in a program built against the 10.11 SDK or later, has the height of its text wrapped at the width
// layout gave it, while -intrinsicContentSize keeps answering the unwrapped single-paragraph size.
// With older SDKs the height stays that of the unwrapped text. Not documented. Evidence: black-box
// observation on macOS 10.14.4 and 26.7.3 (tier 2): a label of two paragraphs, 356 points wide by
// constraints, ends up 119 points high when the program records SDK 10.11 or later and 34 points
// (two lines) when it records 10.10 or earlier, with intrinsicContentSize {1602, 34} either way.
// Test: tests/appkit-wrapping-label-automatic-width.m
- (BOOL) _wrapsAtLayoutWidth {
    return NS_EXTRA(NSTextField, self)->_preferredMaxLayoutWidth <= 0 && [[self cell] wraps] &&
           NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_10_11);
}

- (NSSize) _intrinsicContentSizeForLayoutWidth: (CGFloat) width {
    NSSize size = [self intrinsicContentSize];

    if (width > 0 && [self _wrapsAtLayoutWidth] && size.height != NSViewNoIntrinsicMetric)
        size.height = [[self cell] cellSizeForBounds: NSMakeRect(0, 0, width, NSStringDrawerLargeDimension)].height;
    return [self _activeContentSize: size];
}

- (NSSize) _intrinsicContentSizeForLayout {
    CGFloat width = [self frame].size.width;

    if ([self _wrapsAtLayoutWidth])
        NS_EXTRA(NSTextField, self)->_layoutWidth = width;
    return [self _intrinsicContentSizeForLayoutWidth: width];
}

// The wrapped height depends on the width the solver produced, so a new width asks for another pass.
- (void) layout {
    [super layout];
    if ([self _wrapsAtLayoutWidth] && [self frame].size.width != NS_EXTRA(NSTextField, self)->_layoutWidth)
        [self invalidateIntrinsicContentSize];
}

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    // Default for a NSTextFieldCell is NOT the same as NSTextField
    [_cell setEditable: YES];
    [_cell setSelectable: YES];
    [_cell setBezeled: YES];
    // QUIRK: a new text field draws its background, in textBackgroundColor,
    // and has controlTextColor as its text colour. Not documented. Evidence:
    // black-box observation on macOS 10.14.4 and 26.7.3 (tier 2), probe
    // mac-probes/aqua-metric-followups.m of the research notes.
    // Test: appkit-text-field-defaults.m (test_quirk_field_defaults)
    [self _setDefaultBackground];
    [_cell setTextColor: [NSColor controlTextColor]];
    NS_EXTRA(NSTextField, self)->_automaticTextCompletionEnabled = YES;
    [self registerForDraggedTypes:
                    [NSArray arrayWithObject: NSStringPboardType]];
    return self;
}

// The background a new field of this class draws; see -initWithFrame:.
- (void) _setDefaultBackground {
    [_cell setDrawsBackground: YES];
    [_cell setBackgroundColor: [NSColor textBackgroundColor]];
}

- (BOOL) isFlipped {
    return YES;
}

// Stored only: there are no Writing Tools here.
- (BOOL) allowsWritingTools {
    return !NS_EXTRA(NSTextField, self)->_writingToolsDisallowed;
}

- (void) setAllowsWritingTools: (BOOL) value {
    NS_EXTRA(NSTextField, self)->_writingToolsDisallowed = !value;
}

// Stored only: Darling has no Touch Bar. The documentation names no default; NO is a guess.
- (BOOL) allowsCharacterPickerTouchBarItem {
    return NS_EXTRA(NSTextField, self)->_allowsCharacterPickerTouchBarItem;
}

- (void) setAllowsCharacterPickerTouchBarItem: (BOOL) value {
    NS_EXTRA(NSTextField, self)->_allowsCharacterPickerTouchBarItem = value;
}

- (BOOL) allowsWritingToolsAffordance {
    return NS_EXTRA(NSTextField, self)->_writingToolsAffordance;
}

- (void) setAllowsWritingToolsAffordance: (BOOL) value {
    NS_EXTRA(NSTextField, self)->_writingToolsAffordance = value;
}

- (NSTextContentType) contentType {
    return NS_EXTRA(NSTextField, self)->_contentType;
}

- (void) setContentType: (NSTextContentType) value {
    NSString *copy = [value copy];
    [NS_EXTRA(NSTextField, self)->_contentType release];
    NS_EXTRA(NSTextField, self)->_contentType = copy;
}

// Stored only: field editing offers no completions yet.
- (BOOL) isAutomaticTextCompletionEnabled {
    return NS_EXTRA(NSTextField, self)->_automaticTextCompletionEnabled;
}

- (void) setAutomaticTextCompletionEnabled: (BOOL) value {
    NS_EXTRA(NSTextField, self)->_automaticTextCompletionEnabled = value;
}

// A text field does not claim to cover its frame whatever it draws: a bezel with transparent corners or a
// clear background leaves part of it to the views behind (observed on macOS 26.7.3 for every combination of
// bezel, background drawing and background colour; test: appkit-text-field-opaque).
- (BOOL) isOpaque {
    return NO;
}

// See the QUIRK in NSControl: a label lets a mouse down move the window and a bezeled, editable field
// does not (a field that draws its background or a bezel counts as editable here, as it always did;
// this is not derived from -isOpaque, which is NO for every field).
- (BOOL) mouseDownCanMoveWindow {
    return ![_cell drawsBackground] && ![_cell isBezeled];
}

- (void) resetCursorRects {
    [_cell resetCursorRect: [self bounds] inView: self];
}

// QUIRK: the delegate is a zeroing weak reference: it reads nil once the delegate is deallocated and the field never
// messages it then (ending an edit after the delegate's pane died). Evidence: the public documentation declares the
// delegate property weak (tier 1); a third-party app that releases the delegate of an edited field crashed here
// (runtime observation under Darling, tier 3).
// Test: tests/appkit-textfield-weak-delegate.m
- delegate {
    return objc_loadWeak(&_delegate);
}

- (void) setDelegate: delegate {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    struct {
        SEL selector;
        NSString *name;
    } notes[] = {{@selector(controlTextDidBeginEditing:),
                  NSControlTextDidBeginEditingNotification},
                 {@selector(controlTextDidChange:),
                  NSControlTextDidChangeNotification},
                 {@selector(controlTextDidEndEditing:),
                  NSControlTextDidEndEditingNotification},
                 {NULL, nil}};
    int i;

    // The slot's raw value is only an identity here, never messaged: while the old delegate is deallocating (a
    // -dealloc that calls -setDelegate: nil) the weak load already reads nil but its registrations must still go.
    id oldDelegate = _delegate;
    if (oldDelegate != nil)
        for (i = 0; notes[i].selector != NULL; i++)
            [center removeObserver: oldDelegate name: notes[i].name object: self];

    objc_storeWeak(&_delegate, delegate);

    for (i = 0; notes[i].selector != NULL; i++)
        if ([delegate respondsToSelector: notes[i].selector])
            [center addObserver: delegate
                       selector: notes[i].selector
                           name: notes[i].name
                         object: self];
}

- (NSColor *) backgroundColor {
    return [_cell backgroundColor];
}

- (NSColor *) textColor {
    return [_cell textColor];
}

- (BOOL) drawsBackground {
    return [_cell drawsBackground];
}

- (void) setBackgroundColor: (NSColor *) color {
    [_cell setBackgroundColor: color];
    [self setNeedsDisplay: YES];
}

- (void) setTextColor: (NSColor *) color {
    [_cell setTextColor: color];
    [self setNeedsDisplay: YES];
}

- (void) setDrawsBackground: (BOOL) flag {
    [_cell setDrawsBackground: flag];
    [self setNeedsDisplay: YES];
}

- (NSTextFieldBezelStyle) bezelStyle {
    return [_cell bezelStyle];
}

- (void) setBezelStyle: (NSTextFieldBezelStyle) style {
    [_cell setBezelStyle: style];
    [self setNeedsDisplay: YES];
}

- (BOOL) allowsEditingTextAttributes {
    return [_cell allowsEditingTextAttributes];
}

- (void) setAllowsEditingTextAttributes: (BOOL) flag {
    [_cell setAllowsEditingTextAttributes: flag];
}

- (NSString *) placeholderString {
    return [_cell placeholderString];
}

- (void) setPlaceholderString: (NSString *) placeholderString {
    setPlaceholders(self, nil, nil);
    [_cell setPlaceholderString: placeholderString];
    [self setNeedsDisplay: YES];
}

- (NSAttributedString *) placeholderAttributedString {
    return [_cell placeholderAttributedString];
}

- (void) setPlaceholderAttributedString:
        (NSAttributedString *) placeholderAttributedString
{
    setPlaceholders(self, nil, nil);
    [_cell setPlaceholderAttributedString: placeholderAttributedString];
    [self setNeedsDisplay: YES];
}

- (NSInteger) maximumNumberOfLines {
    return [_cell respondsToSelector: @selector(_maximumNumberOfLines)]
            ? [(NSTextFieldCell *) _cell _maximumNumberOfLines]
            : 0;
}

// The cap changes how many lines the cell draws and measures, so the size and the drawing are stale.
- (void) setMaximumNumberOfLines: (NSInteger) maximumNumberOfLines {
    if (![_cell respondsToSelector: @selector(_setMaximumNumberOfLines:)])
        return;
    // A negative cap is kept as given and lays the text out without a limit (the cell only limits for a cap
    // above zero). Observed by black-box test on macOS 26.7.3 and 10.14.4: the getter returns what was set.
    // Test: appkit-text-field-maximum-number-of-lines.m
    [(NSTextFieldCell *) _cell _setMaximumNumberOfLines: maximumNumberOfLines];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

// Only an editable field accepts the keys; a selectable one takes them when pressed (macOS 10.14.4 and 26.7.3; test:
// appkit-textfield-label-mouse-down.m)
- (BOOL) acceptsFirstResponder {
    return [self isEditable];
}

- (BOOL) canBecomeKeyView {
    if (![self isEditable])
        return NO;

    return [super canBecomeKeyView];
}

- (BOOL) needsPanelToBecomeKey {
    return YES;
}

// The ring of a text field is drawn around its bounds while it is being edited (its field editor has the focus). A field
// whose text can only be selected has none (macOS 10.14.4; test: appkit-label-selected-look.m).
- (NSRect) focusRingMaskBounds {
    return [self isEditable] && [self currentEditor] != nil ? [self bounds] : NSZeroRect;
}

- (void) drawFocusRingMask {
    NSBezierPath *shape = nil;

    if ([_cell isBezeled] && [_cell isKindOfClass: [NSTextFieldCell class]])
        shape = [[self graphicsStyle] textFieldFocusRingPathInRect:
            [(NSTextFieldCell *) _cell _bezelRectForFrame: [self bounds] inView: self]];
    if (shape != nil)
        [shape fill];
    else
        NSRectFill([self bounds]);
}

- (BOOL) becomeFirstResponder {
    [self selectText: nil];
    return YES;
}

static BOOL fieldTakesEditor(NSTextField *field) {
    NSCell *cell = [field selectedCell];
    return [field window] != nil && [cell isEnabled] && ([cell isEditable] || [cell isSelectable]);
}

// The controls of a window share the field editor, so the one that is being edited has to end that first, also if it is this field.
// QUIRK: that happens even if its delegate refuses. The text it refused stays in the cell here; on macOS only if somebody read the
// value since it was typed. Evidence: black-box observation on
// macOS 10.14.4 and 26.7.3 (tier 2). Test: tests/appkit-field-editor-owner.m
- (void) _selectTextWithRange: (NSRange) range {
    NSTextFieldCell *cell = [self selectedCell];

    if (!fieldTakesEditor(self))
        return;
    [[self retain] autorelease]; // who hears of the end may release the field, or take it out of the window
    [[self window] endEditingFor: self];

    if (fieldTakesEditor(self)) {
        if (NS_EXTRA(NSControl, self)->_currentEditor == nil) {
            NSText *editor = [[self window] fieldEditor: YES forObject: self];
            NS_EXTRA(NSControl, self)->_currentEditor = [[cell setUpFieldEditorAttributes: editor] retain];
            [NS_EXTRA(NSControl, self)->_currentEditor setDelegate: self];
            [NS_EXTRA(NSControl, self)->_currentEditor registerForDraggedTypes: [self _draggedTypes]];
            [NS_EXTRA(NSControl, self)->_currentEditor becomeFirstResponder];
        }
        range = NSIntersectionRange(range, NSMakeRange(0, [[NS_EXTRA(NSControl, self)->_currentEditor string] length]));

        [cell selectWithFrame: [self bounds]
                       inView: self
                       editor: NS_EXTRA(NSControl, self)->_currentEditor
                     delegate: self
                        start: range.location
                       length: range.length];
    }
}

- (void) selectText: sender {
    [self _selectTextWithRange: NSMakeRange(0, NSIntegerMax)];
}

- (void) setPreviousText: text {
    // FIX, not sure how to implement this
    //   [self setPreviousKeyView:text];
}

- (void) setNextText: text {
    [self setNextKeyView: text];
}

- previousText {
    return [self previousKeyView];
}

- nextText {
    return [self nextKeyView];
}

// Copies the text of the field editor into the cell. The cell's setters tell the key-value observers of the
// field about the change, and an observer's read of the old value goes back through -[NSActionCell objectValue]
// into -validateEditing. The flush is therefore off while it runs, or that read would start another one without
// end. Text the cell already shows is not stored again, so the read of a value that does not change takes no
// part in redisplay and observers see no change.
- (void) validateEditing {
    if (NS_EXTRA(NSTextField, self)->_suppressesEditorFlush)
        return;
    if (NS_EXTRA(NSControl, self)->_currentEditor) {
        NS_EXTRA(NSTextField, self)->_suppressesEditorFlush = YES;
        @try {
            [self _flushCurrentEditor];
        } @finally {
            NS_EXTRA(NSTextField, self)->_suppressesEditorFlush = NO;
        }
    }
}

- (void) _flushCurrentEditor {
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
                [[self selectedCell] setObjectValue: objectValue];
            } else {
                // Ask the delegate what to do
                SEL sel = @selector(control:
                        didFailToFormatString:errorDescription:);
                id delegate = objc_loadWeak(&_delegate);
                if ([delegate respondsToSelector: sel]) {
                    acceptsString = [delegate control: self
                                 didFailToFormatString: string
                                      errorDescription: error];
                }
            }
        }
        if (acceptsString) {
            if ([NS_EXTRA(NSControl, self)->_currentEditor isRichText]) {
                if ([NS_EXTRA(NSControl, self)->_currentEditor isKindOfClass: [NSTextView class]]) {
                    NSTextView *textview = (NSTextView *) NS_EXTRA(NSControl, self)->_currentEditor;
                    NSAttributedString *text = [textview textStorage];
                    NSAttributedString *attrStr = [[[NSAttributedString alloc]
                            initWithAttributedString: text] autorelease];
                    if (![attrStr isEqual: [[self selectedCell] objectValue]])
                        [[self selectedCell] setAttributedStringValue: attrStr];
                } else {
                    [[self selectedCell] setStringValue: string];
                }
            } else if (![[[self selectedCell] stringValue] isEqualToString: string]) {
                [[self selectedCell] setStringValue: string];
            }
        }
    }
}

// An observer that reads the value must get what was stored last, not the editor's text once more.
- (void) _announceEndOfEditing: (NSNotification *) note {
    BOOL wasSuppressing = NS_EXTRA(NSTextField, self)->_suppressesEditorFlush;
    NS_EXTRA(NSTextField, self)->_suppressesEditorFlush = YES;
    @try {
        [super _announceEndOfEditing: note];
    } @finally {
        NS_EXTRA(NSTextField, self)->_suppressesEditorFlush = wasSuppressing;
    }
}

- (NSView *) _enclosingTableView {
    for (NSView *view = [self superview]; view != nil; view = [view superview])
        if ([view isKindOfClass: [NSTableView class]])
            return view;
    return nil;
}

- (void) textDidEndEditing: (NSNotification *) note {

    int movement = [[[note userInfo] objectForKey: @"NSTextMovement"] intValue];

    // The delegate and the action may release the field or close the window.
    [[self retain] autorelease];
    NSWindow *window = [[[self window] retain] autorelease];
    BOOL wasVisible = [window isVisible];

    [super textDidEndEditing: note];

    BOOL sent = NO;
    if (movement == NSReturnTextMovement ||
        [[self selectedCell] sendsActionOnEndEditing])
        sent = [self sendAction: [self action] to: [self target]];

    // QUIRK: Return goes on to the default button unless the action took it; an action that is also sent whenever
    // editing ends does not take it. Not documented. Evidence: real key presses on macOS 26.7.3 (tier 2); Mac OS X
    // 10.14.4 not observed. A window closed on the way has answered Return.
    // Test: tests/appkit-window-default-button-return.m
    if (movement == NSReturnTextMovement && (!sent || [[self selectedCell] sendsActionOnEndEditing]) &&
        (!wasVisible || [window isVisible])) {
        // A button that is hidden or gone from the window is not pressed, as for its key equivalent
        NSView *button = [[window defaultButtonCell] controlView];
        if ([[window defaultButtonCell] isEnabled] && [button window] == window && ![button isHiddenOrHasHiddenAncestor])
            [window insertNewline: self];
    }

    // QUIRK: after Return the field is edited again, all of its text selected. Evidence: black-box observation on
    // macOS 10.14.4 and 26.7.3 (tier 2). Test: tests/appkit-textfield-return-keeps-editing.m
    // The window is the first responder after the end of editing unless the action or the button moved the focus, and a
    // field in a table gives it to the table.
    // A value the formatter rejected gets no editor: its field would refuse to give up the focus again
    if (movement == NSReturnTextMovement && [self window] != nil && [[self window] firstResponder] == [self window] &&
        [[self selectedCell] hasValidObjectValue] && (!wasVisible || [window isVisible])) {
        NSView *table = [self _enclosingTableView];
        if (table != nil)
            [[self window] makeFirstResponder: table];
        else
            [self selectText: nil];
    }

    if (movement == NSTabTextMovement)
        [[self window] selectKeyViewFollowingView: self];

    if (movement == NSBacktabTextMovement)
        [[self window] selectKeyViewPrecedingView: self];

    // QUIRK: without another view to go to, the field is edited again. Evidence and test as for Return above.
    if ((movement == NSTabTextMovement || movement == NSBacktabTextMovement) && [self window] != nil &&
        [[self window] firstResponder] == [self window] && [[self selectedCell] hasValidObjectValue])
        [self selectText: nil];
}

- (void) mouseDown: (NSEvent *) event {
    NSTextFieldCell *cell = [self selectedCell];

    // A label takes no press: it goes up the responder chain, as on macOS (10.14.4 and 26.7.3; test:
    // appkit-textfield-label-mouse-down.m), so a click on a label in a table's cell reaches the table
    if (![self isEditable] && ![self isSelectable]) {
        [[self nextResponder] mouseDown: event];
        return;
    }

    if (![cell isEnabled])
        return;

    if (NS_EXTRA(NSControl, self)->_currentEditor == nil && [[self window] firstResponder] != self) {
        // This will create our editor if needed
        [[self window] makeFirstResponder: self];
    }

    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
    NSRect editingFrame = [cell drawingRectForBounds: [self bounds]];

    // In case we get the mouse down because we hadn't an editor yet, propagate
    // the mouse event to the editor
    if (NS_EXTRA(NSControl, self)->_currentEditor &&
        NSMouseInRect(point, editingFrame, [self isFlipped])) {
        [NS_EXTRA(NSControl, self)->_currentEditor mouseDown: event];
    } else {
        [super mouseDown: event];
    }
}

- (BOOL) textShouldBeginEditing: (NSText *) text {
    id delegate = objc_loadWeak(&_delegate);
    if ([delegate respondsToSelector: @selector(control:
                                               textShouldBeginEditing:)])
        if ([delegate control: self textShouldBeginEditing: text] == NO) {
            NSBeep();
            return NO;
        }
    return YES;
}

- (BOOL) textShouldEndEditing: (NSText *) text {
    NSFormatter *formatter = [[self selectedCell] formatter];
    BOOL acceptsString = YES;
    id objectValue = [text string];
    if (formatter) {
        // Ask the formatter if the string is valid, before the delegate
        // If it's not, then we'll present an error and refuse the end of the
        // editing

        NSString *string = [text string];
        objectValue = nil;
        NSError *error = nil;
        if ([formatter isKindOfClass: [NSNumberFormatter class]]) {
            NSNumberFormatter *numberFormatter =
                    (NSNumberFormatter *) formatter;
            acceptsString = [numberFormatter getObjectValue: &objectValue
                                                  forString: string
                                                      range: NULL
                                                      error: &error];
        } else {
            NSString *errorString;
            if ([formatter getObjectValue: &objectValue
                                forString: string
                         errorDescription: &errorString] == NO) {

                acceptsString = NO;
                NSDictionary *info = nil;
                if (errorString == nil) {
                    // Just in case we get no error from the formatter
                    errorString = NSLocalizedStringFromTableInBundle(
                            @"Invalid number", nil,
                            [NSBundle bundleForClass: [NSTextField class]],
                            @"");
                }
                info = [NSDictionary
                        dictionaryWithObject: errorString
                                      forKey: NSLocalizedDescriptionKey];
                error = [NSError errorWithDomain: NSCocoaErrorDomain
                                            code: 2048
                                        userInfo: info];
            }
        }
        if (error) {
            [self presentError: error];
        }
    }
    return acceptsString && [self _delegateAcceptsValue: objectValue andEndOfEditing: text];
}

- (void) setEditable: (BOOL) flag {
    BOOL wasEditable = [self isEditable];
    [super setEditable: flag];
    [NS_EXTRA(NSControl, self)->_currentEditor setEditable: [self isEditable]];
    if (wasEditable != [self isEditable])
        [self invalidateIntrinsicContentSize];
}

- (void) setSelectable: (BOOL) flag {
    [super setSelectable: flag];
    [NS_EXTRA(NSControl, self)->_currentEditor setSelectable: [self isSelectable]];
}

// Gives every run of text that has no value for the attribute the value.
static void addAttributeWhereMissing(NSMutableAttributedString *text, NSString *name, id value) {
    NSUInteger index = 0;
    while (index < [text length]) {
        NSRange run = NSMakeRange(0, 0);
        if ([text attribute: name atIndex: index effectiveRange: &run] == nil)
            [text addAttribute: name value: value range: run];
        if (run.length == 0)
            break;
        index = NSMaxRange(run);
    }
}

// What the field editor shows for the cell's value: the formatter's editing string, else the string value
// (as -[NSCell setUpFieldEditorAttributes:] does).
- (NSString *) _editorStringForCellValue {
    NSCell *cell = [self selectedCell];
    NSString *editing = nil;
    if ([cell formatter] != nil)
        editing = [[cell formatter] editingStringForObjectValue: [cell objectValue]];
    return editing ?: [cell stringValue];
}

// Shows the cell's value in the field editor, with the field's alignment, line break mode, font and color.
- (void) _syncCurrentEditorSelectingEntireString: (BOOL) isEntireString previousRange: (NSRange) selectedRange {
    NSText *editor = NS_EXTRA(NSControl, self)->_currentEditor;
    if (editor == nil)
        return;
    id value = [[self selectedCell] objectValue];
    NSAttributedString *attrValue =
            [value isKindOfClass: [NSAttributedString class]] && [value length] > 0 ? value : nil;
    if ([editor isKindOfClass: [NSTextView class]]) {
        NSMutableParagraphStyle *paraStyle = [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];
        [paraStyle setAlignment: [self alignment]];
        [paraStyle setLineBreakMode: [self lineBreakMode]];
        NSFont *defaultFont = [self font] ?: [editor font];
        NSMutableAttributedString *text;
        if (attrValue != nil) {
            text = [[attrValue mutableCopy] autorelease];
            if (defaultFont != nil)
                addAttributeWhereMissing(text, NSFontAttributeName, defaultFont);
            addAttributeWhereMissing(text, NSParagraphStyleAttributeName, paraStyle);
        } else {
            NSMutableDictionary *attrs =
                    [NSMutableDictionary dictionaryWithObject: paraStyle forKey: NSParagraphStyleAttributeName];
            if (defaultFont != nil)
                [attrs setObject: defaultFont forKey: NSFontAttributeName];
            NSColor *color = [self textColor] ?: [editor textColor];
            if (color != nil)
                [attrs setObject: color forKey: NSForegroundColorAttributeName];
            text = [[[NSMutableAttributedString alloc] initWithString: [self _editorStringForCellValue]
                                                           attributes: attrs] autorelease];
        }
        [[(NSTextView *) editor textStorage] setAttributedString: text];
    } else {
        [editor setString: [self _editorStringForCellValue]];
    }

    NSRange entireString = NSMakeRange(0, [[editor string] length]);
    if (isEntireString) {
        // NSTextField will re-select entire string on a setString: if the
        // previous value is completely selected
        [editor setSelectedRange: entireString];
    } else {
        // otherwise it will re-select what it can
        if (selectedRange.location > entireString.length)
            selectedRange = NSMakeRange(entireString.length, 0);
        else if (NSMaxRange(selectedRange) > entireString.length)
            selectedRange.length = entireString.length - selectedRange.location;
        [editor setSelectedRange: selectedRange];
    }
    if ([editor isKindOfClass: [NSTextView class]])
        [(NSTextView *) editor _updateTypingAttributes];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

// Store a value of one type in the cell.
typedef void (*CellStore)(NSCell *cell, const void *value);
static void storeObject(NSCell *cell, const void *value) { [cell setObjectValue: *(id const *) value]; }
static void storeString(NSCell *cell, const void *value) { [cell setStringValue: *(NSString *const *) value]; }
static void storeAttributedString(NSCell *cell, const void *value) {
    [cell setAttributedStringValue: *(NSAttributedString *const *) value];
}
static void storeInt(NSCell *cell, const void *value) { [cell setIntValue: *(const int *) value]; }
static void storeFloat(NSCell *cell, const void *value) { [cell setFloatValue: *(const float *) value]; }
static void storeDouble(NSCell *cell, const void *value) { [cell setDoubleValue: *(const double *) value]; }
static void storeInteger(NSCell *cell, const void *value) { [cell setIntegerValue: *(const NSInteger *) value]; }

// Stores a new value in the cell and shows it in the active field editor without ending editing (NSControl's
// setters abort editing first). Does nothing and returns NO when there is no editor, and the caller takes the
// NSControl path. -validateEditing is off while the cell is set: the cell's KVO old-value read goes through
// -[NSActionCell objectValue], which would flush the editor's previous text into the cell before the new
// value is stored and write it over the new value.
- (BOOL) _storeValueKeepingEditor: (CellStore) store value: (const void *) value {
    NSText *editor = NS_EXTRA(NSControl, self)->_currentEditor;
    if (editor == nil)
        return NO;
    NSRange selectedRange = [editor selectedRange];
    NSUInteger length = [[editor string] length];
    BOOL isEntireString = NSEqualRanges(selectedRange, NSMakeRange(0, length));
    // A caret at the end stays at the end of a longer value too (macOS 26.7.3): the sync brings a location
    // past the end back to the end.
    if (!isEntireString && NSEqualRanges(selectedRange, NSMakeRange(length, 0)))
        selectedRange.location = NSNotFound;
    BOOL wasSuppressing = NS_EXTRA(NSTextField, self)->_suppressesEditorFlush;
    NS_EXTRA(NSTextField, self)->_suppressesEditorFlush = YES;
    @try {
        store([self selectedCell], value);
        [self _syncCurrentEditorSelectingEntireString: isEntireString previousRange: selectedRange];
    } @finally {
        NS_EXTRA(NSTextField, self)->_suppressesEditorFlush = wasSuppressing;
    }
    return YES;
}

// The value setters keep an active field editor and show the new value in it. The -take...ValueFrom: methods
// stay NSControl's and end editing first.
- (void) setObjectValue: (id<NSCopying>) object {
    if (![self _storeValueKeepingEditor: storeObject value: &object])
        [super setObjectValue: object];
}

- (void) setStringValue: (NSString *) value {
    if (![self _storeValueKeepingEditor: storeString value: &value])
        [super setStringValue: value];
}

- (void) setAttributedStringValue: (NSAttributedString *) value {
    if (![self _storeValueKeepingEditor: storeAttributedString value: &value])
        [super setAttributedStringValue: value];
}

- (void) setIntValue: (int) value {
    if (![self _storeValueKeepingEditor: storeInt value: &value])
        [super setIntValue: value];
}

- (void) setFloatValue: (float) value {
    if (![self _storeValueKeepingEditor: storeFloat value: &value])
        [super setFloatValue: value];
}

- (void) setDoubleValue: (double) value {
    if (![self _storeValueKeepingEditor: storeDouble value: &value])
        [super setDoubleValue: value];
}

- (void) setIntegerValue: (NSInteger) value {
    if (![self _storeValueKeepingEditor: storeInteger value: &value])
        [super setIntegerValue: value];
}

- (void) setFont: (NSFont *) font {
    // Don't do extra work if we don't need to...
    if (font != [self font]) {
        [super setFont: font];
        [NS_EXTRA(NSControl, self)->_currentEditor setFont: [self font]];
    }
}

- (void) setAlignment: (NSTextAlignment) alignment {
    [super setAlignment: alignment];
    [NS_EXTRA(NSControl, self)->_currentEditor setAlignment: [self alignment]];
}

- (void) setRefusesFirstResponder: (BOOL) flag {
    [_cell setRefusesFirstResponder: flag];
}

// The field is its field editor's delegate, and asks its own delegate about each command. Only here: the delegate is not
// asked again when a command the text view does not handle comes up the responder chain (macOS 26.7.3).
- (BOOL) textView: (NSTextView *) textView doCommandBySelector: (SEL) selector {
    id delegate = objc_loadWeak(&_delegate);
    if ([delegate respondsToSelector: @selector(control:textView:doCommandBySelector:)])
        return [delegate control: self textView: textView doCommandBySelector: selector];
    return NO;
}

- (void) setTitleWithMnemonic: (NSString *) value {
    [self setStringValue: value];
}

// Stored only: truncation tightening is not applied during layout.
- (BOOL) allowsDefaultTighteningForTruncation {
    return NS_EXTRA(NSTextField, self)->_allowsDefaultTighteningForTruncation;
}

- (void) setAllowsDefaultTighteningForTruncation: (BOOL) flag {
    NS_EXTRA(NSTextField, self)->_allowsDefaultTighteningForTruncation = flag;
}

@end

@implementation NSTextField (Bindings)

- (CGFloat) _fontSize {
    return [(NSTextFieldCell *) _cell _fontSize];
}
- (void) _setFontSize: (CGFloat) fontSize {
    [(NSTextFieldCell *) _cell _setFontSize: fontSize];
}
- (NSString *) _fontFamilyName {
    return [(NSTextFieldCell *) _cell _fontFamilyName];
}
- (void) _setFontFamilyName: (NSString *) familyName {
    [(NSTextFieldCell *) _cell _setFontFamilyName: familyName];
}

@end

@implementation NSTextField (NonVibrantAppearance)

// GUESS: private selector a text field subclass sends from -awakeFromNib, a flag for text drawn without vibrancy
// (about 1230 caught unrecognized-selector exceptions in one run).
// Cocotron draws no vibrancy, so there is nothing to switch and the flag is not kept.
- (void) _setUsesNonVibrantAppearance: (BOOL) usesNonVibrantAppearance {
}

@end
