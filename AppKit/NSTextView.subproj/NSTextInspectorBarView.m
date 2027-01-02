/*
 * The formatting bar of a text view with usesInspectorBar. Every control works through the text view's public methods, so
 * the delegate is asked and the change can be undone, and shows the attributes at the selection (the first character of a
 * selection, the typing attributes at a caret).
 * GUESS: the arrangement, and that the bar sits at the top of the enclosing scroll view; a text view without a scroll view
 * gets none.
 * Test: tests/appkit-textview-inspector-bar.m
 */
#import "NSTextInspectorBarView.h"
#include <math.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSColorWell.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSFontManager.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSSegmentedControl.h>
#import <AppKit/NSTextList.h>
#import <AppKit/NSTextStorage.h>
#import <AppKit/NSTextTab.h>
#import <AppKit/NSTextView.h>
#import <AppKit/UIFontUnwrap.h>

enum { _NSFontChangeFamily = 1, _NSFontChangeFace, _NSFontChangeSize, _NSFontChangeBold, _NSFontChangeItalic };

static const CGFloat _NSInspectorBarHeight = 30;

// Left, centred, right and justified, in the order of the segments.
static const NSTextAlignment _NSBarAlignments[] = {NSLeftTextAlignment, NSCenterTextAlignment, NSRightTextAlignment,
                                                   NSJustifiedTextAlignment};

// The line height multiples on offer are Darling's own choice.
static const double _NSBarSpacings[] = {1.0, 1.15, 1.5, 2.0};

// The list menu after its first item, "No list".
static NSString *_NSBarListFormat(NSInteger index) {
    switch (index) {
    case 1:
        return NSTextListMarkerDisc;
    case 2:
        return NSTextListMarkerHyphen;
    case 3:
        return [NSString stringWithFormat: @"%@.", NSTextListMarkerDecimal];
    case 4:
        return [NSString stringWithFormat: @"%@.", NSTextListMarkerLowercaseAlpha];
    }
    return nil;
}

// Darling's own list layout: the marker starts at the first indent and one tab leads to the text, which every line of the
// paragraph aligns to.
static const CGFloat _NSBarMarkerIndent = 12, _NSBarListIndent = 40;

// Item numbers this far are looked for in every list; with letters they end at "z".
static const int _NSBarAlwaysNumbers = 26;

// How many paragraphs are in this list.
static int _NSBarListLength(NSAttributedString *text, NSTextList *list) {
    NSString *string = [text string];
    int count = 0;

    for (NSUInteger location = 0; location < [string length];
         location = NSMaxRange([string paragraphRangeForRange: NSMakeRange(location, 0)])) {
        NSDictionary *attributes = [text attributesAtIndex: location effectiveRange: NULL];
        if ([[[attributes objectForKey: NSParagraphStyleAttributeName] textLists] lastObject] == list)
            count++;
    }
    return count;
}

// What is known of the list searched last, so that one action counts its paragraphs once and finds the markers of items
// that follow each other at the first try.
typedef struct {
    NSTextList *list;
    int length; // its paragraphs, 0 until counted
    int next;   // the number expected next
} _NSBarMarkerSearch;

// The length of the marker and tab a paragraph starts with, if they are a marker of its own list; 0 otherwise, so that
// other text is never removed. The numbers go up to _NSBarAlwaysNumbers, and further in a list longer than that.
static NSUInteger _NSBarMarkerLength(NSAttributedString *text, NSRange paragraph, NSAttributedString *whole,
                                     _NSBarMarkerSearch *search) {
    if (paragraph.length == 0)
        return 0;
    NSTextList *list = [[[text attribute: NSParagraphStyleAttributeName atIndex: paragraph.location effectiveRange: NULL]
            textLists] lastObject];
    NSRange tab = [[text string] rangeOfString: @"\t" options: 0 range: paragraph];
    if (list == nil || tab.location == NSNotFound)
        return 0;
    NSUInteger length = tab.location - paragraph.location;
    // No marker is empty, or much longer than its format.
    if (length == 0 || length > [[list markerFormat] length] + 8)
        return 0;

    NSString *start = [[text string] substringWithRange: NSMakeRange(paragraph.location, length)];
    if (list != search->list) {
        search->list = list;
        search->length = 0;
        search->next = 1;
    }
    int number = search->next;
    if (number > _NSBarAlwaysNumbers && search->length == 0)
        search->length = _NSBarListLength(whole, list);
    if (number > MAX(_NSBarAlwaysNumbers, search->length) ||
        ![start isEqualToString: [list markerForItemNumber: number]]) {
        for (number = 1;; number++) {
            if (number > _NSBarAlwaysNumbers) {
                if (search->length == 0)
                    search->length = _NSBarListLength(whole, list);
                if (number > search->length)
                    return 0;
            }
            if ([start isEqualToString: [list markerForItemNumber: number]])
                break;
        }
    }
    search->next = number + 1;
    return NSMaxRange(tab) - paragraph.location;
}

// Whether two colours look the same; the colour panel can hand a colour back in another colour space.
static BOOL _NSBarSameColor(NSColor *first, NSColor *second) {
    NSColor *a = [first colorUsingColorSpaceName: NSDeviceRGBColorSpace];
    NSColor *b = [second colorUsingColorSpaceName: NSDeviceRGBColorSpace];

    if (a == nil || b == nil)
        return [first isEqual: second];
    return fabs([a redComponent] - [b redComponent]) < 0.002 && fabs([a greenComponent] - [b greenComponent]) < 0.002 &&
           fabs([a blueComponent] - [b blueComponent]) < 0.002 && fabs([a alphaComponent] - [b alphaComponent]) < 0.002;
}

// Four lines of text, ragged the way the alignment leaves them.
static NSImage *_NSBarAlignmentImage(int index) {
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(14, 12)] autorelease];

    [image lockFocus];
    [[NSColor blackColor] setFill];
    for (int line = 0; line < 4; line++) {
        CGFloat width = (line % 2 != 0 && index != 3) ? 8 : 14;
        CGFloat x = index == 1 ? (14 - width) / 2 : (index == 2 ? 14 - width : 0);
        NSRectFill(NSMakeRect(x, 10 - 3 * line, width, 1));
    }
    [image unlockFocus];
    return image;
}

@implementation _NSTextInspectorBarView

+ (CGFloat) barHeight {
    return _NSInspectorBarHeight;
}

- (NSPopUpButton *) _popUpAt: (CGFloat) x width: (CGFloat) width action: (SEL) action {
    NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(x, 4, width, 22) pullsDown: NO];
    [popUp setTarget: self];
    [popUp setAction: action];
    [popUp setRefusesFirstResponder: YES];
    [popUp setControlSize: NSSmallControlSize];
    [self addSubview: popUp];
    [popUp release];
    return popUp;
}

- (NSButton *) _toggleAt: (CGFloat) x title: (NSString *) title toolTip: (NSString *) toolTip action: (SEL) action {
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(x, 4, 22, 22)];
    [button setButtonType: NSPushOnPushOffButton];
    [button setBezelStyle: NSTexturedSquareBezelStyle];
    [button setTitle: title];
    [button setToolTip: toolTip];
    [button setTarget: self];
    [button setAction: action];
    [button setRefusesFirstResponder: YES];
    [self addSubview: button];
    [button release];
    return button;
}

// The controls from the left, 622 points wide with widths and gaps of Darling's own choice. A narrower bar first takes
// width from the list, font and typeface menus, then hides the controls that still do not fit, from the right.
- (void) _layoutControls {
    NSView *controls[] = {_familyPopUp, _facePopUp, _sizePopUp, _boldButton, _italicButton, _underlineButton,
                          _textColorWell, _backgroundColorWell, _alignmentControl, _spacingPopUp, _listPopUp};
    CGFloat widths[] = {104, 80, 48, 22, 22, 22, 22, 22, 112, 52, 82};
    static const CGFloat gaps[] = {2, 2, 2, 0, 0, 6, 2, 6, 4, 4, 0};
    static const int narrowed[] = {10, 0, 1};
    static const CGFloat slacks[] = {26, 24, 20};
    const int count = sizeof(controls) / sizeof(controls[0]);
    CGFloat available = NSWidth([self bounds]);
    CGFloat excess = 6 - available;

    for (int i = 0; i < count; i++)
        excess += widths[i] + gaps[i];
    for (int i = 0; i < 3 && excess > 0; i++) {
        CGFloat taken = MIN(excess, slacks[i]);
        widths[narrowed[i]] -= taken;
        excess -= taken;
    }

    CGFloat x = 6;
    for (int i = 0; i < count; i++) {
        [controls[i] setFrame: NSMakeRect(x, 4, widths[i], 22)];
        [controls[i] setHidden: x + widths[i] > available];
        x += widths[i] + gaps[i];
    }
}

- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    [self _layoutControls];
}

- (NSColorWell *) _colorWellAt: (CGFloat) x toolTip: (NSString *) toolTip action: (SEL) action {
    NSColorWell *well = [[NSColorWell alloc] initWithFrame: NSMakeRect(x, 4, 22, 22)];
    [well setToolTip: toolTip];
    [well setTarget: self];
    [well setAction: action];
    [self addSubview: well];
    [well release];
    return well;
}

- initWithFrame: (NSRect) frame {
    self = [super initWithFrame: frame];
    if (self == nil)
        return nil;

    _familyPopUp = [self _popUpAt: 6 width: 104 action: @selector(_familyChosen:)];
    _facePopUp = [self _popUpAt: 112 width: 80 action: @selector(_faceChosen:)];
    _sizePopUp = [self _popUpAt: 194 width: 48 action: @selector(_sizeChosen:)];
    _boldButton = [self _toggleAt: 244 title: @"B" toolTip: @"Bold" action: @selector(_toggleBold:)];
    _italicButton = [self _toggleAt: 266 title: @"I" toolTip: @"Italic" action: @selector(_toggleItalic:)];
    _underlineButton = [self _toggleAt: 288 title: @"U" toolTip: @"Underline" action: @selector(_toggleUnderline:)];

    _textColorWell = [self _colorWellAt: 316 toolTip: @"Text colour" action: @selector(_textColorChosen:)];
    _backgroundColorWell =
            [self _colorWellAt: 340 toolTip: @"Highlight colour" action: @selector(_backgroundColorChosen:)];
    _alignmentControl = [[[NSSegmentedControl alloc] initWithFrame: NSMakeRect(368, 4, 112, 22)] autorelease];
    [_alignmentControl setSegmentCount: 4];
    for (int i = 0; i < 4; i++) {
        [_alignmentControl setImage: _NSBarAlignmentImage(i) forSegment: i];
        [_alignmentControl setWidth: 26 forSegment: i];
    }
    [_alignmentControl setToolTip: @"Alignment"];
    [_alignmentControl setTarget: self];
    [_alignmentControl setAction: @selector(_alignmentChosen:)];
    [_alignmentControl setRefusesFirstResponder: YES];
    [self addSubview: _alignmentControl];

    [_familyPopUp setToolTip: @"Font"];
    [_facePopUp setToolTip: @"Typeface"];
    [_sizePopUp setToolTip: @"Size"];
    [_familyPopUp addItemsWithTitles: [[NSFontManager sharedFontManager] availableFontFamilies]];
    _spacingPopUp = [self _popUpAt: 484 width: 52 action: @selector(_spacingChosen:)];
    [_spacingPopUp setToolTip: @"Line spacing"];
    [_spacingPopUp addItemsWithTitles: [NSArray arrayWithObjects: @"1.0", @"1.15", @"1.5", @"2.0", nil]];
    _listPopUp = [self _popUpAt: 540 width: 82 action: @selector(_listChosen:)];
    [_listPopUp setToolTip: @"List"];
    [_listPopUp addItemsWithTitles:
                        [NSArray arrayWithObjects: @"No list", @"Bullets", @"Dashes", @"Numbers", @"Letters", nil]];

    static const int sizes[] = {9, 10, 11, 12, 13, 14, 18, 24, 36, 48, 64, 72}; // Darling's own choice
    for (int i = 0; i < (int) (sizeof(sizes) / sizeof(sizes[0])); i++)
        [_sizePopUp addItemWithTitle: [NSString stringWithFormat: @"%d", sizes[i]]];

    return self;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_faceFamily release];
    [_textViews release];
    [_shownTextColor release];
    [_shownHighlight release];
    [super dealloc];
}

- (BOOL) isFlipped {
    return YES;
}

- (void) drawRect: (NSRect) rect {
    [[NSColor controlColor] setFill];
    NSRectFill(rect);
    [[NSColor gridColor] setFill];
    NSRectFill(NSMakeRect(0, NSHeight([self bounds]) - 1, NSWidth([self bounds]), 1));
}

- (void) addTextView: (NSTextView *) view {
    if (_textViews == nil)
        _textViews = [[NSMutableArray alloc] init];
    [_textViews addObject: [NSValue valueWithNonretainedObject: view]];
}

- (void) removeTextView: (NSTextView *) view {
    [_textViews removeObject: [NSValue valueWithNonretainedObject: view]];
    if (_client == view)
        [self setClient: nil];
}

- (NSTextView *) anyTextView {
    return [[_textViews lastObject] nonretainedObjectValue];
}

- (NSTextView *) client {
    return _client;
}

- (void) setClient: (NSTextView *) client {
    if (client == _client)
        return;

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center removeObserver: self];
    _client = client;
    if (client == nil)
        return;

    [center addObserver: self selector: @selector(_clientChanged:)
                   name: NSTextViewDidChangeSelectionNotification object: client];
    [center addObserver: self selector: @selector(_clientChanged:)
                   name: NSTextViewDidChangeTypingAttributesNotification object: client];
    // Undo and other edits change attributes without moving the selection. Undo reports them on the first text view of a
    // layout manager, so the text storage decides, not the sender.
    [center addObserver: self selector: @selector(_textChanged:) name: NSTextDidChangeNotification object: nil];
    // A bar that passes on while its views leave updates only from one that is still in its scroll view and in a window:
    // the storage of the others may be gone already (see -[NSTextView viewDidMoveToWindow]).
    NSView *scrollView = [self superview];
    if (scrollView != nil && [client enclosingScrollView] == scrollView && [client window] != nil)
        [self update];
}

- (void) _clientChanged: (NSNotification *) note {
    [self update];
}

- (void) _textChanged: (NSNotification *) note {
    if ([[note object] respondsToSelector: @selector(textStorage)] && [[note object] textStorage] == [_client textStorage])
        [self update];
}

- (NSDictionary *) _selectionAttributes {
    NSRange selection = [_client selectedRange];
    NSTextStorage *storage = [_client textStorage];

    if (selection.length > 0 && selection.location < [storage length])
        return [storage attributesAtIndex: selection.location effectiveRange: NULL];
    return [_client typingAttributes];
}

- (NSFont *) _fontOfAttributes: (NSDictionary *) attributes {
    NSFont *font = _NSFontUnwrappingUIFont([attributes objectForKey: NSFontAttributeName]);
    if (font == nil)
        font = _NSFontUnwrappingUIFont([_client font]);
    return font != nil ? font : [NSFont userFontOfSize: 0];
}

- (void) _select: (NSString *) title in: (NSPopUpButton *) popUp {
    if (title == nil)
        return;
    if ([popUp indexOfItemWithTitle: title] < 0)
        [popUp addItemWithTitle: title];
    [popUp selectItemWithTitle: title];
}

- (void) _showFacesOfFamily: (NSString *) family current: (NSString *) fontName {
    if (![family isEqualToString: _faceFamily]) {
        [_faceFamily release];
        _faceFamily = [family copy];
        [_facePopUp removeAllItems];
        for (NSArray *member in [[NSFontManager sharedFontManager] availableMembersOfFontFamily: family]) {
            [_facePopUp addItemWithTitle: [member objectAtIndex: 1]];
            [[_facePopUp lastItem] setRepresentedObject: [member objectAtIndex: 0]];
        }
    }
    NSInteger index = [_facePopUp indexOfItemWithRepresentedObject: fontName];
    if (index < 0) {
        // A face the family does not list is shown by its own name.
        [_facePopUp addItemWithTitle: fontName];
        [[_facePopUp lastItem] setRepresentedObject: fontName];
        index = [_facePopUp numberOfItems] - 1;
    }
    [_facePopUp selectItemAtIndex: index];
}

// An active well hands its colour to the colour panel, whose action would then recolour the new selection.
- (void) _showColor: (NSColor *) color in: (NSColorWell *) well shown: (NSColor **) shown {
    [color retain];
    [*shown release];
    *shown = color;
    if ([[well color] isEqual: color])
        return;
    [well deactivate];
    [well setColor: color];
}

- (void) update {
    if (_client == nil)
        return;

    NSDictionary *attributes = [self _selectionAttributes];
    NSFont *font = [self _fontOfAttributes: attributes];
    NSFontTraitMask traits = [[NSFontManager sharedFontManager] traitsOfFont: font];

    [self _select: [font familyName] in: _familyPopUp];
    [self _showFacesOfFamily: [font familyName] current: [font fontName]];
    [self _select: [NSString stringWithFormat: @"%g", (double) [font pointSize]] in: _sizePopUp];
    [_boldButton setState: (traits & NSBoldFontMask) != 0 ? NSOnState : NSOffState];
    [_italicButton setState: (traits & NSItalicFontMask) != 0 ? NSOnState : NSOffState];
    [_underlineButton
            setState: [[attributes objectForKey: NSUnderlineStyleAttributeName] integerValue] != 0 ? NSOnState : NSOffState];

    NSColor *textColor = [attributes objectForKey: NSForegroundColorAttributeName];
    [self _showColor: textColor != nil ? textColor : [NSColor blackColor] in: _textColorWell shown: &_shownTextColor];
    NSColor *highlight = [attributes objectForKey: NSBackgroundColorAttributeName];
    // Without a highlight the well is opaque too: the colour panel would otherwise start with an opacity of zero. White
    // is no highlight worth picking, so nothing is lost when it counts as no choice.
    [self _showColor: highlight != nil ? highlight : [NSColor whiteColor]
                  in: _backgroundColorWell
               shown: &_shownHighlight];

    NSParagraphStyle *style = [attributes objectForKey: NSParagraphStyleAttributeName];
    NSTextAlignment alignment = style != nil ? [style alignment] : NSNaturalTextAlignment;
    NSInteger segment = 0; // natural alignment shows as left
    for (int i = 1; i < 4; i++)
        if (alignment == _NSBarAlignments[i])
            segment = i;
    [_alignmentControl setSelectedSegment: segment];

    double spacing = [style lineHeightMultiple] > 0 ? (double) [style lineHeightMultiple] : 1.0;
    NSInteger spacingIndex = -1;
    for (int i = 0; i < 4; i++)
        if (spacing > _NSBarSpacings[i] - 0.01 && spacing < _NSBarSpacings[i] + 0.01)
            spacingIndex = i;
    if (spacingIndex >= 0)
        [_spacingPopUp selectItemAtIndex: spacingIndex];
    else
        [self _select: [NSString stringWithFormat: @"%g", spacing] in: _spacingPopUp];

    NSString *listFormat = [[[style textLists] lastObject] markerFormat];
    NSInteger listIndex = 0;
    for (NSInteger i = 1; i <= 4; i++)
        if ([listFormat isEqualToString: _NSBarListFormat(i)])
            listIndex = i;
    [_listPopUp selectItemAtIndex: listIndex];

    BOOL editable = [_client isEditable];
    for (id control in [self subviews])
        [control setEnabled: editable];
    [_listPopUp setEnabled: editable && [_client isRichText]];
}

// -changeFont: asks its sender for the new font of every run.
- (NSFont *) convertFont: (NSFont *) font {
    NSFontManager *manager = [NSFontManager sharedFontManager];
    NSFont *result = nil;

    switch (_fontChange) {
    case _NSFontChangeFamily:
        result = [manager convertFont: font toFamily: [_familyPopUp titleOfSelectedItem]];
        break;
    case _NSFontChangeFace:
        result = [NSFont fontWithName: [[_facePopUp selectedItem] representedObject] size: [font pointSize]];
        break;
    case _NSFontChangeSize:
        result = [manager convertFont: font toSize: [[_sizePopUp titleOfSelectedItem] doubleValue]];
        break;
    // The state of the button, which follows the first character, decides for the whole selection.
    case _NSFontChangeBold:
        result = [_boldButton state] == NSOnState ? [manager convertFont: font toHaveTrait: NSBoldFontMask]
                                                  : [manager convertFont: font toNotHaveTrait: NSBoldFontMask];
        break;
    case _NSFontChangeItalic:
        result = [_italicButton state] == NSOnState ? [manager convertFont: font toHaveTrait: NSItalicFontMask]
                                                    : [manager convertFont: font toNotHaveTrait: NSItalicFontMask];
        break;
    }
    return result != nil ? result : font;
}

- (void) _changeFont: (int) change {
    _fontChange = change;
    [_client changeFont: self];
    _fontChange = 0;
    [self update];
}

- (void) _familyChosen: (id) sender {
    [self _changeFont: _NSFontChangeFamily];
}

- (void) _faceChosen: (id) sender {
    [self _changeFont: _NSFontChangeFace];
}

- (void) _sizeChosen: (id) sender {
    [self _changeFont: _NSFontChangeSize];
}

- (void) _toggleBold: (id) sender {
    [self _changeFont: _NSFontChangeBold];
}

- (void) _toggleItalic: (id) sender {
    [self _changeFont: _NSFontChangeItalic];
}

- (void) _toggleUnderline: (id) sender {
    [_client underline: self];
    [self update];
}

// Opening a well sends its action with the colour it already shows.
- (void) _textColorChosen: (id) sender {
    if (_NSBarSameColor([sender color], _shownTextColor))
        return;
    [_client changeColor: sender];
    [self update];
}

// -changeAttributes: asks its sender for the new attributes of every run.
- (NSDictionary *) convertAttributes: (NSDictionary *) attributes {
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary: attributes];
    NSColor *color = [_backgroundColorWell color];

    // A fully transparent colour takes the highlight away.
    if ([[color colorUsingColorSpaceName: NSDeviceRGBColorSpace] alphaComponent] == 0)
        [result removeObjectForKey: NSBackgroundColorAttributeName];
    else
        [result setObject: color forKey: NSBackgroundColorAttributeName];
    return result;
}

- (void) _backgroundColorChosen: (id) sender {
    if (_NSBarSameColor([sender color], _shownHighlight))
        return;
    [_client changeAttributes: self];
    [self update];
}

- (void) _alignmentChosen: (id) sender {
    NSInteger segment = [_alignmentControl selectedSegment];

    if (segment == 0)
        [_client alignLeft: self];
    else if (segment == 1)
        [_client alignCenter: self];
    else if (segment == 2)
        [_client alignRight: self];
    else if (segment == 3)
        [_client alignJustified: self];
    [self update];
}

- (NSMutableParagraphStyle *) _styleOfAttributes: (NSDictionary *) attributes {
    NSParagraphStyle *style = [attributes objectForKey: NSParagraphStyleAttributeName];

    return [[(style != nil ? style : [NSParagraphStyle defaultParagraphStyle]) mutableCopy] autorelease];
}

- (void) _setTypingStyle: (NSParagraphStyle *) style {
    NSMutableDictionary *attributes = [NSMutableDictionary dictionaryWithDictionary: [_client typingAttributes]];

    [attributes setObject: style forKey: NSParagraphStyleAttributeName];
    [_client setTypingAttributes: attributes];
}

- (void) _spacingChosen: (id) sender {
    NSRange range = [_client rangeForUserParagraphAttributeChange];
    if (range.location == NSNotFound)
        return;

    CGFloat multiple = [[_spacingPopUp titleOfSelectedItem] doubleValue];
    NSTextStorage *storage = [_client textStorage];

    if (range.length > 0) {
        if (![_client shouldChangeTextInRange: range replacementString: nil]) {
            [self update];
            return;
        }
        for (NSUInteger location = range.location; location < NSMaxRange(range);) {
            NSRange paragraph = [[storage string] paragraphRangeForRange: NSMakeRange(location, 0)];
            NSMutableParagraphStyle *style =
                    [self _styleOfAttributes: [storage attributesAtIndex: location effectiveRange: NULL]];
            [style setLineHeightMultiple: multiple];
            [storage addAttribute: NSParagraphStyleAttributeName value: style range: paragraph];
            location = NSMaxRange(paragraph);
        }
        [_client didChangeText];
    }

    NSMutableParagraphStyle *style = [self _styleOfAttributes: [_client typingAttributes]];
    [style setLineHeightMultiple: multiple];
    [self _setTypingStyle: style];
    [self update];
}

// A list paragraph starts with its marker and a tab, laid out as above, and carries the list in its paragraph style.
- (void) _listChosen: (id) sender {
    NSRange range = [_client rangeForUserParagraphAttributeChange];
    if (range.location == NSNotFound || ![_client isRichText])
        return;

    NSString *format = _NSBarListFormat([_listPopUp indexOfSelectedItem]);
    NSTextList *list = format != nil
            ? [[[NSTextList alloc] initWithMarkerFormat: format options: 0] autorelease]
            : nil;
    NSTextStorage *storage = [_client textStorage];
    NSRange selection = [_client selectedRange];
    NSMutableAttributedString *text = [[[NSMutableAttributedString alloc]
            initWithAttributedString: [storage attributedSubstringFromRange: range]] autorelease];
    NSMutableParagraphStyle *style = nil;
    NSUInteger location = 0;
    NSInteger number = 1;
    NSInteger firstShift = 0;
    BOOL changed = NO;
    _NSBarMarkerSearch search = {nil, 0, 1};

    // An empty last paragraph is one paragraph too.
    do {
        NSRange paragraph = [[text string] paragraphRangeForRange: NSMakeRange(location, 0)];
        NSDictionary *attributes = paragraph.location < [text length]
                ? [text attributesAtIndex: paragraph.location effectiveRange: NULL]
                : [_client typingAttributes];
        // "No list" leaves a paragraph that is in no list as it is, indents and tabs included.
        if (list == nil && [[[attributes objectForKey: NSParagraphStyleAttributeName] textLists] count] == 0) {
            location = NSMaxRange(paragraph);
            continue;
        }
        changed = YES;
        NSUInteger oldLength = _NSBarMarkerLength(text, paragraph, storage, &search);
        NSString *marker = list != nil
                ? [NSString stringWithFormat: @"%@\t", [list markerForItemNumber: number]]
                : @"";

        style = [self _styleOfAttributes: attributes];
        [style setTextLists: list != nil ? [NSArray arrayWithObject: list] : [NSArray array]];
        [style setFirstLineHeadIndent: list != nil ? _NSBarMarkerIndent : 0];
        [style setHeadIndent: list != nil ? _NSBarListIndent : 0];
        if (list != nil) {
            NSTextTab *textTab =
                    [[[NSTextTab alloc] initWithType: NSLeftTabStopType location: _NSBarListIndent] autorelease];
            [style setTabStops: [NSArray arrayWithObject: textTab]];
        } else {
            [style setTabStops: [[NSParagraphStyle defaultParagraphStyle] tabStops]];
        }

        // The marker is no part of a link or an attachment that starts the paragraph.
        NSMutableDictionary *markerAttributes = [NSMutableDictionary dictionaryWithDictionary: attributes];
        [markerAttributes removeObjectForKey: NSLinkAttributeName];
        [markerAttributes removeObjectForKey: NSAttachmentAttributeName];
        NSAttributedString *markerText =
                [[[NSAttributedString alloc] initWithString: marker attributes: markerAttributes] autorelease];
        [text replaceCharactersInRange: NSMakeRange(paragraph.location, oldLength) withAttributedString: markerText];
        paragraph.length = paragraph.length - oldLength + [marker length];
        [text addAttribute: NSParagraphStyleAttributeName value: style range: paragraph];

        if (number == 1)
            firstShift = (NSInteger) [marker length] - (NSInteger) oldLength;
        location = NSMaxRange(paragraph);
        number++;
    } while (location < [text length]);

    if (!changed || ![_client shouldChangeTextInRange: range replacementString: [text string]]) {
        [self update];
        return;
    }
    [storage replaceCharactersInRange: range withAttributedString: text];
    [_client didChangeText];

    if (selection.length > 0) {
        [_client setSelectedRange: NSMakeRange(range.location, [text length])];
    } else {
        NSInteger caret = MAX((NSInteger) selection.location + firstShift, (NSInteger) range.location);
        [_client setSelectedRange: NSMakeRange(MIN((NSUInteger) caret, [storage length]), 0)];
    }
    [self _setTypingStyle: style];
    [self update];
}

@end
