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

    [_familyPopUp setToolTip: @"Font"];
    [_facePopUp setToolTip: @"Typeface"];
    [_sizePopUp setToolTip: @"Size"];
    [_familyPopUp addItemsWithTitles: [[NSFontManager sharedFontManager] availableFontFamilies]];
    static const int sizes[] = {9, 10, 11, 12, 13, 14, 18, 24, 36, 48, 64, 72}; // Darling's own choice
    for (int i = 0; i < (int) (sizeof(sizes) / sizeof(sizes[0])); i++)
        [_sizePopUp addItemWithTitle: [NSString stringWithFormat: @"%d", sizes[i]]];

    return self;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_faceFamily release];
    [_textViews release];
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

    BOOL editable = [_client isEditable];
    for (id control in [self subviews])
        [control setEnabled: editable];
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

@end
