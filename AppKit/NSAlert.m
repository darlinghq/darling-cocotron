/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2009 Markus Hitter <mah@jump-ing.de>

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

#import <AppKit/NSAlert.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSImageView.h>
#import <AppKit/NSPanel.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSScreen.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSWindow-Private.h>
#import <AppKit/NSApplication.h>
#import <Foundation/NSDictionary.h>
#include "darling-ustring.h"

#if __BLOCKS__
@interface _NSAlertCompletionHandler : NSObject {
    void (^completionHandler)(NSModalResponse returnCode);
}

- (id) initWithBlock: (void (^)(NSModalResponse returnCode)) handler;

- (void) alertDidEnd: (NSAlert *) alert
          returnCode: (NSModalResponse) returnCode
         contextInfo: (void *) contextInfo;

@end

@implementation _NSAlertCompletionHandler

- (id) initWithBlock: (void (^)(NSModalResponse returnCode)) handler {
    self = [super init];
    completionHandler = [handler copy];
    return self;
}

- (void) alertDidEnd: (NSAlert *) alert
          returnCode: (NSModalResponse) returnCode
         contextInfo: (void *) contextInfo
{
    if (completionHandler != nil) {
        completionHandler(returnCode);
    }
    [self release];
}

- (void) dealloc {
    [completionHandler release];
    [super dealloc];
}

@end
#endif /* __BLOCKS__ */

// Gives the buttons in range one size, the largest any of them needs with the given margin at each side of its
// title, but not less than minimum; returns it.
static NSSize sizeButtonRange(NSArray *buttons, NSRange range, NSStringDrawer *drawer, CGFloat margin,
                              NSSize minimum)
{
    NSSize result = minimum;
    NSUInteger end = NSMaxRange(range);
    for (NSUInteger idx = range.location; idx < end; idx++) {
        NSButton *check = [buttons objectAtIndex: idx];
        NSAttributedString *title = [check attributedTitle];
        NSSize size = [drawer sizeOfAttributedString: title inSize: NSZeroSize];
        NSEdgeInsets insets = [check alignmentRectInsets];
        CGFloat minHeight = MAX(size.height + insets.top + insets.bottom,
                                [[check cell] cellSize].height);

        result.width = MAX(size.width + margin * 2, result.width);
        result.height = MAX(minHeight, result.height);
    }
    for (NSUInteger idx = range.location; idx < end; idx++)
        [[buttons objectAtIndex: idx] setFrameSize: result];
    return result;
}

@implementation NSAlert

/*
 NSWarningAlertStyle - app icon
 NSInformationalAlertStyle - app icon
 NSCriticalAlertStyle - app icon with caution badge
 */

- init {
    _style = NSWarningAlertStyle;
    _icon = nil;
    _messageText = [NSLocalizedStringFromTableInBundle(
            @"Alert", nil, [NSBundle bundleForClass: [NSAlert class]],
            @"Default message text for NSAlert") copy];
    _informativeText = @"";
    _accessoryView = nil;
    _showsHelp = NO;
    _showsSuppressionButton = NO;
    _helpAnchor = nil;
    _buttons = [NSMutableArray new];
    _window = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, 10, 10)
                                         styleMask: NSTitledWindowMask
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
    _suppressionButton = [[NSButton alloc] init];
    [_suppressionButton setButtonType: NSSwitchButton];
    [_suppressionButton
            setTitle: NSLocalizedStringFromTableInBundle(
                              @"Do not show this message again", nil,
                              [NSBundle bundleForClass: [NSAlert class]],
                              @"Default NSAlert supression button title")];
    _needsLayout = YES;
    return self;
}

- (void) dealloc {
    [_icon release];
    [_messageText release];
    [_informativeText release];
    [_accessoryView release];
    [_helpAnchor release];
    [_buttons release];
    [_suppressionButton release];
    [_window release];
    [super dealloc];
}

- (NSButton *) _addButtonWithTitle: (NSString *) title
                        returnCode: (NSModalResponse) returnCode
{
    NSButton *result = [[NSButton alloc] init];
    [result setBezelStyle: NSRoundedBezelStyle];
    [result setTitle: title];
    [result setTarget: self];
    [result setAction: @selector(_alertButton:)];
    [result setTag: returnCode];
    if ([title isEqualToString: @"Cancel"]) {
        [result setKeyEquivalent: @"\e"];
    } else if ([title isEqualToString: @"Don't Save"] || [title isEqualToString: DARLING_USTR("Don\u2019t Save")]) {
        [result setKeyEquivalent: @"d"];
        [result setKeyEquivalentModifierMask: NSCommandKeyMask];
    }
    [_buttons addObject: result];
    [result release];
    _needsLayout = YES;
    return result;
}

- (NSButton *) addButtonWithTitle: (NSString *) title {
    return [self _addButtonWithTitle: title 
                          returnCode: NSAlertFirstButtonReturn + [_buttons count]];
}

+ (NSAlert *) alertWithError: (NSError *) error {
    NSArray *titles = [error localizedRecoveryOptions];
    NSString *defaultTitle =
            ([titles count] > 0) ? [titles objectAtIndex: 0] : nil;
    NSString *alternateTitle =
            ([titles count] > 1) ? [titles objectAtIndex: 1] : nil;
    NSString *otherTitle =
            ([titles count] > 2) ? [titles objectAtIndex: 2] : nil;

    NSAlert *result = [[[self alloc] init] autorelease];

    [result setMessageText: [error localizedDescription]];
    [result setInformativeText: [error localizedRecoverySuggestion]];
    NSUInteger i, count = [titles count];
    for (i = 0; i < count; i++)
        [result addButtonWithTitle: [titles objectAtIndex: i]];

    return result;
}

+ (NSAlert *) alertWithMessageText: (NSString *) messageText
                     defaultButton: (NSString *) defaultTitle
                   alternateButton: (NSString *) alternateTitle
                       otherButton: (NSString *) otherTitle
         informativeTextWithFormat: (NSString *) format, ...
{
    va_list arguments;
    NSString *informativeText;

    va_start(arguments, format);

    informativeText =
            [[[NSString alloc] initWithFormat: format
                                    arguments: arguments] autorelease];

    NSAlert *result = [[[self alloc] init] autorelease];

    [result setMessageText: messageText];
    [result setInformativeText: informativeText];
    if (defaultTitle == nil)
        defaultTitle = NSLocalizedStringFromTableInBundle(
                @"OK", nil, [NSBundle bundleForClass: [NSAlert class]],
                @"Default button title for NSAlert");
    [result _addButtonWithTitle: defaultTitle 
                     returnCode: NSAlertDefaultReturn];
    if (alternateTitle != nil)
        [result _addButtonWithTitle: alternateTitle 
                         returnCode: NSAlertAlternateReturn];
    if (otherTitle != nil)
        [result _addButtonWithTitle: otherTitle
                         returnCode: NSAlertOtherReturn];

    return result;
}

- delegate {
    return _delegate;
}

- (NSAlertStyle) alertStyle {
    return _style;
}

static void drawCriticalAlertIcon(NSRect rect, NSImage *application, NSImage *caution) {
    [application drawInRect: rect
                   fromRect: NSZeroRect
                  operation: NSCompositingOperationSourceOver
                   fraction: 1.0];
    [caution drawInRect: NSMakeRect(NSMaxX(rect) - 32, NSMinY(rect), 32, 32)
               fromRect: NSZeroRect
              operation: NSCompositingOperationSourceOver
               fraction: 1.0];
}

// With no icon of its own an alert shows the application icon; a critical alert adds a caution badge to it.
- (NSImage *) _defaultIcon {
    NSImage *application = [NSImage imageNamed: NSImageNameApplicationIcon];
    NSImage *caution = [NSImage imageNamed: @"NSAlertPanelExclamation"];

    if (_style != NSCriticalAlertStyle || application == nil || caution == nil)
        return application != nil ? application : caution;
    NSSize size = NSMakeSize(64, 64);
#if __BLOCKS__
    return [NSImage imageWithSize: size
                          flipped: NO
                   drawingHandler: ^BOOL(NSRect rect) {
                       drawCriticalAlertIcon(rect, application, caution);
                       return YES;
                   }];
#else
    NSImage *image = [[[NSImage alloc] initWithSize: size] autorelease];
    [image lockFocus];
    drawCriticalAlertIcon(NSMakeRect(0, 0, size.width, size.height), application, caution);
    [image unlockFocus];
    return image;
#endif /* __BLOCKS__ */
}

- (NSImage *) icon {
    return _icon != nil ? _icon : [self _defaultIcon];
}

- (NSString *) messageText {
    return _messageText;
}

- (NSString *) informativeText {
    return _informativeText;
}

- (NSView *) accessoryView {
    return _accessoryView;
}

- (BOOL) showsHelp {
    return _showsHelp;
}

- (BOOL) showsSuppressionButton {
    return _showsSuppressionButton;
}

- (NSString *) helpAnchor {
    return _helpAnchor;
}

- (NSArray *) buttons {
    return _buttons;
}

- (NSButton *) suppressionButton {
    return _suppressionButton;
}

- window {
    return _window;
}

- (void) setDelegate: delegate {
    _delegate = delegate;
}

- (void) setAlertStyle: (NSAlertStyle) style {
    _style = style;
    _needsLayout = YES;
}

- (void) setIcon: (NSImage *) icon {
    icon = [icon copy];
    [_icon release];
    _icon = icon;
    _needsLayout = YES;
}

- (void) setMessageText: (NSString *) string {
    string = [string copy];
    [_messageText release];
    _messageText = string;
    _needsLayout = YES;
}

- (void) setInformativeText: (NSString *) string {
    string = [string copy];
    [_informativeText release];
    _informativeText = string;
    _needsLayout = YES;
}

- (void) setAccessoryView: (NSView *) value {
    value = [value retain];

    [_accessoryView removeFromSuperview];
    [_accessoryView release];
    _accessoryView = value;

    // We must add it as a subview here such that a makeFirstResponder:
    // immediately after works properly by setting up the field editor
    if (_accessoryView != nil)
        [[_window contentView] addSubview: _accessoryView];

    _needsLayout = YES;
}

- (void) setShowsHelp: (BOOL) flag {
    _showsHelp = flag;
    _needsLayout = YES;
}

- (void) setShowsSuppressionButton: (BOOL) value {
    _showsSuppressionButton = value;
    _needsLayout = YES;
}

- (void) setHelpAnchor: (NSString *) anchor {
    anchor = [anchor copy];
    [_helpAnchor release];
    _helpAnchor = anchor;
    _needsLayout = YES;
}

- (void) layout {
// The geometry follows the layout macOS 10.14 gives an alert (measured through
// the public API, see tests/appkit-alert-layout.m): a 64 point icon at the
// left, a 290 point wide text column to its right, and the buttons right
// aligned under it. The panel is 420 points wide unless the buttons need more.
#define BOTTOM_MARGIN 17
#define TOP_MARGIN 16
#define LEFT_MARGIN 24
#define RIGHT_MARGIN 26
#define BUTTON_RIGHT_MARGIN 20

// A NSTextField adds a small margin around the text.
#define TEXTFIELD_MARGIN 2.

#define INTERTEXT_GAP 8.
// The suppression checkbox is 18 points tall; it sits 10 points below the
// informative text (which has its own 2 point margin) and 6 above an accessory
// view, as on macOS 10.14.
#define SUPPRESSION_HEIGHT 18.
#define SUPPRESSION_TEXT_GAP 10.
#define SUPPRESSION_ACCESSORY_GAP 6.
#define BUTTON_MARGIN 22
#define MIN_BUTTON_WIDTH 79.
#define INTERBUTTON_GAP 14
#define OTHER_GAP 28
#define ICON_MAIN_GAP 16
#define MAIN_BUTTON_GAP 12
#define ICON_SIDE 64.
#define TEXT_COLUMN_WIDTH 290.

    NSSize textSize = NSZeroSize;
    NSStringDrawer *drawer = [NSStringDrawer sharedStringDrawer];
    NSImage *icon = [self icon];
    NSSize iconSize = (icon != nil) ? NSMakeSize(ICON_SIDE, ICON_SIDE) : NSZeroSize;
    NSDictionary *messageAttributes = [NSDictionary
            dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 0],
                                          NSFontAttributeName, nil];
    NSSize messageSize = NSZeroSize;
    NSDictionary *informativeAttributes = [NSDictionary
            dictionaryWithObjectsAndKeys: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]],
                                          NSFontAttributeName, nil];
    NSSize informativeSize = NSZeroSize;
    CGFloat messageInformativeGap = 0.;
    NSDictionary *suppressionAttributes = [NSDictionary
            dictionaryWithObjectsAndKeys: [NSFont systemFontOfSize: 0],
                                          NSFontAttributeName, nil];
    NSSize supressionSize = NSZeroSize;
    CGFloat informativeSuppressionGap = 0.;
    NSSize accessorySize = NSZeroSize;
    if (_accessoryView != nil) {
        BOOL tamic = [_accessoryView translatesAutoresizingMaskIntoConstraints];
        accessorySize = [_accessoryView frame].size;
        if (accessorySize.width <= 0 || accessorySize.height <= 0 || !tamic) {
            [_accessoryView updateConstraintsForSubtreeIfNeeded];
            NSSize fitted = [_accessoryView fittingSize];
            if ((accessorySize.width <= 0 || !tamic) && isfinite(fitted.width) && fitted.width > 0)
                accessorySize.width = ceil(fitted.width);
            if ((accessorySize.height <= 0 || !tamic) && isfinite(fitted.height) && fitted.height > 0)
                accessorySize.height = ceil(fitted.height);
        }
    }
    CGFloat suppressionAccessoryGap = 0.;
    NSSize mainSize = NSZeroSize;
    NSSize panelSize = NSZeroSize;
    // A button with an empty title and no picture is in -buttons but is not shown and takes no room (black-box
    // observation on macOS 10.14.4). Test: tests/appkit-alert-empty-button-title.m
    NSMutableArray *shownButtons = [NSMutableArray array];
    for (NSButton *button in _buttons) {
        if ([[button title] length] == 0 && [button image] == nil) {
            [button setHidden: YES];
            [[_window contentView] addSubview: button];
        } else {
            [shownButtons addObject: button];
        }
    }
    NSUInteger i, count = [shownButtons count];
    NSSize okCancelButtonSize = NSMakeSize(MIN_BUTTON_WIDTH, 24);
    NSSize otherButtonSize = okCancelButtonSize;
    NSSize allButtonsSize = NSZeroSize;

    // Size the buttons, reserving room for rounded bezel alignment insets. Both groups start from the minimum size.
    NSSize minimumButtonSize = okCancelButtonSize;
    if (count > 0)
        okCancelButtonSize = sizeButtonRange(shownButtons, NSMakeRange(0, MIN(count, (NSUInteger) 2)), drawer,
                                             BUTTON_MARGIN, minimumButtonSize);
    if (count > 2)
        otherButtonSize = sizeButtonRange(shownButtons, NSMakeRange(2, count - 2), drawer, BUTTON_MARGIN,
                                          minimumButtonSize);

    for (i = 0; i < count; i++) {
        NSButton *button = [shownButtons objectAtIndex: i];

        allButtonsSize.width += [button frame].size.width;
        allButtonsSize.height =
                MAX(allButtonsSize.height, [button frame].size.height);

        if (i > 0)
            allButtonsSize.width += INTERBUTTON_GAP;
        if (i == 2)
            allButtonsSize.width += OTHER_GAP;
    }

    // The text wraps at a fixed width that does not depend on the screen (a
    // short message gives a narrow alert, as on macOS), unless an accessory
    // view is wider.
    CGFloat wrapWidth = MAX(TEXT_COLUMN_WIDTH, accessorySize.width);
    textSize = NSMakeSize(wrapWidth - TEXTFIELD_MARGIN * 2,
                          NSStringDrawerLargeDimension);

    if (_messageText != nil) {
        messageSize = [drawer sizeOfString: _messageText
                            withAttributes: messageAttributes
                                    inSize: textSize];
        messageSize.width += TEXTFIELD_MARGIN * 2;
        messageSize.height += TEXTFIELD_MARGIN * 2;
    }

    if (_informativeText != nil) {
        informativeSize = [drawer sizeOfString: _informativeText
                                withAttributes: informativeAttributes
                                        inSize: textSize];
        informativeSize.width += TEXTFIELD_MARGIN * 2;
        informativeSize.height += TEXTFIELD_MARGIN * 2;
    }

    // The text fields and the suppression checkbox span the whole text column.
    mainSize.width = wrapWidth;
    messageSize.width = informativeSize.width = mainSize.width;

    if (_messageText != nil && _informativeText != nil)
        messageInformativeGap = INTERTEXT_GAP;

    if (_showsSuppressionButton) {
        NSSize titleSize = [drawer sizeOfString: [_suppressionButton title]
                                 withAttributes: suppressionAttributes
                                         inSize: textSize];

        supressionSize = NSMakeSize(mainSize.width,
                                    MAX(SUPPRESSION_HEIGHT, titleSize.height));
        informativeSuppressionGap = SUPPRESSION_TEXT_GAP;
        if (_accessoryView != nil)
            suppressionAccessoryGap = SUPPRESSION_ACCESSORY_GAP;
    }

    // Now we can size the heights as well.
    mainSize.height = messageSize.height + informativeSize.height +
                      messageInformativeGap + supressionSize.height +
                      informativeSuppressionGap + accessorySize.height +
                      suppressionAccessoryGap;

    // The buttons never reach left of the text column, and the panel grows to
    // make that so.
    panelSize.width = MAX(LEFT_MARGIN + iconSize.width + ICON_MAIN_GAP +
                                  mainSize.width + RIGHT_MARGIN,
                          LEFT_MARGIN + iconSize.width + ICON_MAIN_GAP +
                                  allButtonsSize.width + BUTTON_RIGHT_MARGIN);
    panelSize.height = TOP_MARGIN + MAX(mainSize.height, iconSize.height) +
                       MAIN_BUTTON_GAP + allButtonsSize.height + BOTTOM_MARGIN;

    // Resize the window before placing subviews (with autoresizesSubviews off so the
    // initial 10x10 content view never shifts or stretches _accessoryView, and so
    // constraint-based autoresizing masks see the final panel bounds).
    NSView *contentView = [_window contentView];
    NSRect contentRect = {{0, 0}, panelSize};
    NSRect frame = [_window frameRectForContentRect: contentRect];

    // This stops the platform window from trying to impose a different size on
    // us Which for some reason it wants to do.
    [_window setMinSize: frame.size];
    [_window setMaxSize: frame.size];

    BOOL savedAutoresizes = [contentView autoresizesSubviews];
    [contentView setAutoresizesSubviews: NO];
    @try {
        [_window setFrame: frame display: NO];
    } @finally {
        [contentView setAutoresizesSubviews: savedAutoresizes];
    }

    if (icon != nil) {
        NSRect iconFrame;
        NSImageView *imageView;

        iconFrame.origin.x = LEFT_MARGIN;
        iconFrame.origin.y = panelSize.height - TOP_MARGIN - iconSize.height;
        iconFrame.size = iconSize;
        imageView = [[[NSImageView alloc] initWithFrame: iconFrame] autorelease];
        [imageView setImage: icon];
        [contentView addSubview: imageView];
    }

    if (_messageText != nil) {
        NSRect msgFrame;
        NSTextField *textField;

        msgFrame.origin.x = LEFT_MARGIN + iconSize.width + ICON_MAIN_GAP;
        msgFrame.origin.y = panelSize.height - TOP_MARGIN - messageSize.height;
        msgFrame.size = messageSize;
        textField = [[[NSTextField alloc] initWithFrame: msgFrame] autorelease];
        [textField setAttributedStringValue:
                           [[[NSAttributedString alloc]
                                   initWithString: _messageText
                                       attributes: messageAttributes]
                                   autorelease]];
        [textField setEditable: NO];
        [textField setSelectable: YES];
        [textField setBordered: NO];
        [textField setDrawsBackground: NO];
        [contentView addSubview: textField];
    }

    if (_informativeText != nil) {
        NSRect infoFrame;
        NSTextField *textField;

        infoFrame.origin.x = LEFT_MARGIN + iconSize.width + ICON_MAIN_GAP;
        infoFrame.origin.y = panelSize.height - TOP_MARGIN - messageSize.height -
                             messageInformativeGap - informativeSize.height;
        infoFrame.size = informativeSize;
        textField = [[[NSTextField alloc] initWithFrame: infoFrame] autorelease];
        [textField
                setAttributedStringValue: [[[NSAttributedString alloc]
                                        initWithString: _informativeText
                                            attributes: informativeAttributes]
                                        autorelease]];
        [textField setEditable: NO];
        [textField setSelectable: YES];
        [textField setBordered: NO];
        [textField setDrawsBackground: NO];
        [contentView addSubview: textField];
    }

    if (_showsSuppressionButton) {
        NSRect supFrame;

        supFrame.origin.x = LEFT_MARGIN + iconSize.width + ICON_MAIN_GAP;
        supFrame.size = supressionSize;
        supFrame.origin.y = panelSize.height - TOP_MARGIN - messageSize.height -
                            messageInformativeGap - informativeSize.height -
                            informativeSuppressionGap - supFrame.size.height;
        [_suppressionButton setFrame: supFrame];
        [contentView addSubview: _suppressionButton];
    } else {
        [_suppressionButton removeFromSuperview];
    }

    if (_accessoryView != nil) {
        NSRect accFrame;

        accFrame.origin.x = LEFT_MARGIN + iconSize.width + ICON_MAIN_GAP;
        accFrame.size = accessorySize;
        accFrame.origin.y = panelSize.height - TOP_MARGIN - messageSize.height -
                            messageInformativeGap - informativeSize.height -
                            informativeSuppressionGap - supressionSize.height -
                            suppressionAccessoryGap - accFrame.size.height;
        [_accessoryView setFrame: accFrame];
    }

    NSPoint origin = {panelSize.width - BUTTON_RIGHT_MARGIN, BOTTOM_MARGIN};

    for (i = 0; i < count; i++) {
        NSButton *button = [shownButtons objectAtIndex: i];
        NSSize bSize = [button frame].size;

        origin.x -= bSize.width;
        [button setFrameOrigin: origin];
        origin.x -= INTERBUTTON_GAP;
        if (i == 1)
            origin.x -= OTHER_GAP;
        [contentView addSubview: button];
    }

    // Return answers a laid out alert, also one whose window the program runs itself (black-box observation on macOS
    // 10.14.4). Test: tests/appkit-alert-empty-button-title.m
    if ([_buttons count] > 0)
        [_window setDefaultButtonCell: [[self _defaultButton] cell]];
    _needsLayout = NO;
}

// The default button is the first one, unless the caller gave another button the Return key equivalent
// (and took it from the first), as the NSAlert documentation describes for choosing a different default.
- (NSButton *) _defaultButton {
    for (NSButton *button in _buttons) {
        if ([[button keyEquivalent] isEqualToString: @"\r"])
            return button;
    }
    // A first button titled "Cancel" or "Don't Save" keeps its own key.
    NSButton *first = [_buttons objectAtIndex: 0];
    return [[first keyEquivalent] length] > 0 ? nil : first;
}

- (void) layoutIfNeeded {
    // This isn't an optimization per se, it is to prevent relayout after a
    // manual layout
    if (_needsLayout) {
        if ([_buttons count] == 0) {
            [self addButtonWithTitle:
                            NSLocalizedStringFromTableInBundle(
                                    @"OK", nil,
                                    [NSBundle bundleForClass: [NSAlert class]],
                                    @"Default button title for NSAlert")];
        }

        [self layout];
    }
}

- (void) sheetDidEnd: (NSWindow *) sheet
          returnCode: (NSModalResponse) returnCode
         contextInfo: (void *) contextInfo
{
    typedef void (*alertDidEnd)(id, SEL, NSAlert *, NSModalResponse, void *);
    if (_sheetDelegate != nil && _sheetDidEnd != NULL) {
        alertDidEnd endFunction =
                (alertDidEnd) [_sheetDelegate methodForSelector: _sheetDidEnd];

        if (endFunction != NULL) {
            endFunction(_sheetDelegate, _sheetDidEnd, self, returnCode,
                        contextInfo);
        }
    }
    [self release];
}

- (void) beginSheetModalForWindow: (NSWindow *) window
                    modalDelegate: delegate
                   didEndSelector: (SEL) selector
                      contextInfo: (void *) info
{
    [_window setStyleMask: NSDocModalWindowMask];
    [self layoutIfNeeded];
    [_window setDefaultButtonCell: [[self _defaultButton] cell]];
    _sheetDelegate = delegate;
    _sheetDidEnd = selector;

    [self retain];
    [NSApp beginSheet: _window
            modalForWindow: window
             modalDelegate: self
            didEndSelector: @selector(sheetDidEnd:returnCode:contextInfo:)
               contextInfo: info];
}

#if __BLOCKS__
- (void) beginSheetModalForWindow: (NSWindow *) sheetWindow
                completionHandler:
                        (void (^)(NSModalResponse returnCode)) handler
{
    [self beginSheetModalForWindow: sheetWindow
                     modalDelegate: [[_NSAlertCompletionHandler alloc]
                                            initWithBlock: handler]
                    didEndSelector: @selector(alertDidEnd:returnCode:contextInfo:)
                       contextInfo: 0];
}
#endif /* __BLOCKS__ */

- (NSModalResponse) runModal {
    [_window setLevel: NSModalPanelWindowLevel];
    [_window _setNormalLevelWhileInactive];
    [_window setStyleMask: NSTitledWindowMask];
    [self layoutIfNeeded];
    [_window setDefaultButtonCell: [[self _defaultButton] cell]];
    return [NSApp runModalForWindow: _window];
}

- (void) _alertButton: sender {
    // Ending the sheet runs the caller's end handler and -sheetDidEnd:'s
    // balancing release, which can drop the last reference to the alert.
    // Hold it until this method is done with its window.
    [[self retain] autorelease];

    if ([_window isSheet])
        [NSApp endSheet: _window returnCode: [sender tag]];
    else
        [NSApp stopModalWithCode: [sender tag]];

    [_window close];
}

@end
