// Copyright (C) 2026 Lubos Dolezel
#import "_NSSavePanelNavigation.h"
#import <AppKit/NSAppearance.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSTextFieldCell.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPanel.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSTableColumn.h>
#import <AppKit/NSTableHeaderView.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSWorkspace.h>
#import <objc/runtime.h>
#import "../NSColor.subproj/NSColor_dynamic.h"
#import "../NSImage+TemplateDrawing.h"

static const char navigationKey;
static const char delegateEnabledCacheKey;
static const char delegateCacheOwnerKey;

static const CGFloat contentWidth = 660, contentHeight = 460;
static const CGFloat sidebarWidth = 150, margin = 16, gap = 12;
// Our own choice: the Kind column's starting width, and its widest, beyond which names get the room.
static const CGFloat kindColumnWidth = 180, kindColumnMaxWidth = 260;
// The message: measured on macOS 10.14.4, 16 points below the top of the content and 18 from each side, centred,
// in the small system font.
static const CGFloat messageTop = 16, messageInset = 18, messageSidebarGap = 8;
// The file list is never made lower than this for a long message; the message is cut off instead.
static const CGFloat messageListHeight = 100;

@interface NSColor_dynamic (NSSavePanelSidebar)
+ (NSColor *) _colorWithName: (NSColorName) name light: (NSColor *) light dark: (NSColor *) dark;
@end

// The sidebar's colours: greys of their own in the light appearance, the appearance's colours under DarkAqua.
// QUIRK: the dark sidebar is the grey 59. Evidence: black-box samples of the open panel's window image on macOS
// 10.14.4 with the panel in DarkAqua (tier 2; the sidebar is a translucent material there, the file list is 40).
// Test: tests/appkit-save-panel-dark-sidebar.m, its check of the dark sidebar's grey
static NSColor *sidebarBackgroundColor(void) {
    return [NSColor_dynamic _colorWithName: @"_savePanelSidebarColor"
                                     light: [NSColor colorWithCalibratedWhite: 0.92 alpha: 1.0]
                                      dark: [NSColor colorWithSRGBRed: 59.0 / 255 green: 59.0 / 255 blue: 59.0 / 255 alpha: 1.0]];
}

// The sidebar's table: a source list, whose selected row is a soft gray band
// with the text staying in the text colour, as in macOS's panels.
@interface _NSSavePanelSidebarTableView : NSTableView
@end

// A row with an icon: the icon of a sidebar place or of a file in the list, then its name.
@interface _NSSavePanelSidebarCell : NSTextFieldCell {
    NSImage *_icon;
}
- (void) setIcon: (NSImage *) icon;
- (NSImage *) icon;
@end

@implementation _NSSavePanelSidebarCell
static const CGFloat sidebarIconSize = 16, sidebarIconInset = 6, sidebarIconGap = 6;
// A text cell insets its text by 2 points; the title starts sidebarIconGap after the icon, not 2 more.
static const CGFloat sidebarTextCellInset = 2;

- (void) setIcon: (NSImage *) icon {
    [icon retain];
    [_icon release];
    _icon = icon;
}

- (NSImage *) icon {
    return _icon;
}

- (id) copyWithZone: (NSZone *) zone {
    _NSSavePanelSidebarCell *copy = [super copyWithZone: zone];
    copy->_icon = [_icon retain];
    return copy;
}

- (void) dealloc {
    [_icon release];
    [super dealloc];
}

- (void) drawInteriorWithFrame: (NSRect) frame inView: (NSView *) view {
    if (_icon != nil) {
        NSRect iconRect = NSMakeRect(NSMinX(frame) + sidebarIconInset,
                                     floor(NSMidY(frame) - sidebarIconSize / 2), sidebarIconSize, sidebarIconSize);
        NSString *appearance = [[view effectiveAppearance]
                bestMatchFromAppearancesWithNames: [NSArray arrayWithObjects: NSAppearanceNameAqua,
                                                                              NSAppearanceNameDarkAqua, nil]];
        if ([_icon isTemplate] && [appearance isEqualToString: NSAppearanceNameDarkAqua]) {
            // a template drawn as it is would be black on the dark sidebar; tinted as an image view tints it
            [NSGraphicsContext saveGraphicsState];
            CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
            if ([view isFlipped]) {
                CGContextTranslateCTM(context, 0, NSMinY(iconRect) + NSMaxY(iconRect));
                CGContextScaleCTM(context, 1, -1);
            }
            [_icon _drawTemplateInRect: iconRect
                                 color: [NSColor colorWithCalibratedWhite: 1.0 alpha: 0.5]
                              fraction: 1.0];
            [NSGraphicsContext restoreGraphicsState];
        } else {
            [_icon drawInRect: iconRect
                     fromRect: NSZeroRect
                    operation: NSCompositeSourceOver
                     fraction: 1.0
               respectFlipped: YES
                        hints: nil];
        }
        CGFloat taken = sidebarIconInset + sidebarIconSize + sidebarIconGap - sidebarTextCellInset;
        frame.origin.x += taken;
        frame.size.width -= taken;
    }
    [super drawInteriorWithFrame: frame inView: view];
}
@end

@implementation _NSSavePanelSidebarTableView
// As on macOS the sidebar takes no keys: what is typed goes to the file list, not to a place to go to.
- (BOOL) acceptsFirstResponder {
    return NO;
}

- (void) drawHighlightedSelectionForColumn: (NSInteger) column
                                       row: (NSInteger) row
                                    inRect: (NSRect) rect
{
    // the dark grey is that of an unfocused source list's selection (see _NSTableSelectionColor())
    [[NSColor_dynamic _colorWithName: @"_savePanelSidebarSelectionColor"
                               light: [NSColor colorWithCalibratedWhite: 0.80 alpha: 1.0]
                                dark: [NSColor colorWithCatalogName: @"System"
                                                          colorName: @"_sourceListUnemphasizedSelectionColor"]] setFill];
    NSRectFill(rect);
}
@end

// The file list. Its clicks go through the navigation first, see -listClickEventForEvent:.
@interface _NSSavePanelListView : NSOutlineView
@end
@implementation _NSSavePanelListView
// Typing "/" or "~" in the list starts a path: the Go to Folder sheet opens with the character in its field.
- (void) keyDown: (NSEvent *) event {
    NSString *characters = [event characters];
    NSUInteger flags = [event modifierFlags] & (NSCommandKeyMask | NSControlKeyMask | NSAlternateKeyMask);
    _NSSavePanelNavigation *navigation =
            [_NSSavePanelNavigation navigationForPanel: (NSSavePanel *) [self window]];
    // the panel's Command keys (Command-Up and so on) come before the list's own use of the arrows
    if ((flags & NSCommandKeyMask) != 0 && [navigation handleKeyEquivalent: event])
        return;
    if (navigation != nil && flags == 0 && [characters length] == 1 &&
        ([characters isEqual: @"/"] || [characters isEqual: @"~"])) {
        [navigation showGoToFolderWithText: characters];
        return;
    }
    [super keyDown: event];
}
- (void) mouseDown: (NSEvent *) event {
    _NSSavePanelNavigation *navigation =
            [_NSSavePanelNavigation navigationForPanel: (NSSavePanel *) [self window]];
    [super mouseDown: navigation != nil ? [navigation listClickEventForEvent: event] : event];
}
@end

@interface _NSSavePanelNavigation ()
- (void) _layoutAccessoryNow;
@end

@implementation _NSSavePanelNavigation

+ (_NSSavePanelNavigation *) navigationForPanel: (NSSavePanel *) panel {
    return objc_getAssociatedObject(panel, &navigationKey);
}

- (id) initWithPanel: (NSSavePanel *) panel
         outlineView: (NSOutlineView *) list
           nameField: (NSTextField *) nameField
{
    self = [super init];
    _panel = panel;
    _list = list;
    _nameField = nameField;
    _history = [[NSMutableArray alloc] init];
    _historyIndex = -1;
    _source = [[_NSFileSystemDataSource alloc] init];
    // not retained by the source: the source is owned by this object
    _source.entryTester = self;
    // The panel owns the navigation; the caller's reference can go.
    objc_setAssociatedObject(panel, &navigationKey, self,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return self;
}

- (void) detachFromViews {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    _accessory = nil;
    _accessoryHost = nil;
    [_hostWidth release];
    [_hostHeight release];
    _hostWidth = nil;
    _hostHeight = nil;
    _optionsButton = nil;
    _content = nil;
    _listScroll = nil;
    _sidebarScroll = nil;
    _messageLabel = nil;
    [_topViews release];
    [_topInsets release];
    _topViews = nil;
    _topInsets = nil;
    [_list setDataSource: nil];
    [_list setDelegate: nil];
    [_list setTarget: nil];
    [_sidebar setDataSource: nil];
    [_sidebar setDelegate: nil];
    [_goToSheet setDelegate: nil];
    _list = nil;
    _sidebar = nil;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    // The list and sidebar belong to the panel's windows and are gone by now: detachFromViews already ran, while the
    // panel was being deallocated and its views were alive.
    _source.entryTester = nil;
    [_source release];
    [_places release];
    [_history release];
    [_notifiedDirectory release];
    [_goToSheet setDelegate: nil];
    [_goToSheet release];
    [super dealloc];
}

#pragma mark - Layout

static NSTextField *makeLabel(NSString *text, NSRect frame) {
    NSTextField *label = [[[NSTextField alloc] initWithFrame: frame] autorelease];
    [label setStringValue: text];
    [label setEditable: NO];
    [label setSelectable: NO];
    [label setBezeled: NO];
    [label setDrawsBackground: NO];
    return label;
}

- (NSArray *) _favoritePlaces {
    NSFileManager *manager = [NSFileManager defaultManager];
    NSBundle *bundle = [NSBundle bundleForClass: [NSSavePanel class]];
    NSString *home = NSHomeDirectory();
    NSMutableArray *places = [NSMutableArray array];
    [places addObject: [NSDictionary dictionaryWithObjectsAndKeys: NSUserName(), @"title", home, @"path", nil]];
    NSArray *names = [NSArray arrayWithObjects: @"Desktop", @"Documents", @"Downloads", nil];
    for (NSString *name in names) {
        NSString *path = [home stringByAppendingPathComponent: name];
        BOOL isDirectory = NO;
        if ([manager fileExistsAtPath: path isDirectory: &isDirectory] &&
            isDirectory)
            [places addObject: [NSDictionary dictionaryWithObjectsAndKeys:
                NSLocalizedStringFromTableInBundle(
                        name, nil, bundle, @"A favorite folder in a file panel"), @"title",
                path, @"path", nil
            ]];
    }
    if ([manager fileExistsAtPath: @"/Applications"])
        [places addObject: [NSDictionary dictionaryWithObjectsAndKeys:
            NSLocalizedStringFromTableInBundle(
                    @"Applications", nil, bundle,
                    @"A favorite folder in a file panel"), @"title",
            @"/Applications", @"path", nil
        ]];
    [places addObject: [NSDictionary dictionaryWithObjectsAndKeys: @"/", @"title", @"/", @"path", nil]];
    return places;
}

- (void) installLayout {
    // The nib's outline view becomes the panel's list view (the subclass adds no state).
    object_setClass(_list, [_NSSavePanelListView class]);
    NSScrollView *listScroll = [_list enclosingScrollView];
    NSView *content = [listScroll superview];
    NSButton *okButton = nil, *cancelButton = nil;
    for (NSView *view in [content subviews]) {
        if (![view isKindOfClass: [NSButton class]])
            continue;
        if ([(NSButton *) view action] == @selector(_cancel:))
            cancelButton = (NSButton *) view;
        else if ([(NSButton *) view action] == @selector(_selectFile:))
            okButton = (NSButton *) view;
    }

    [_panel setContentSize: NSMakeSize(contentWidth, contentHeight)];
    [_panel setMinSize: NSMakeSize(480, 320)];

    const CGFloat buttonHeight = 28, buttonWidth = 90, rowHeight = 26;
    CGFloat listX = sidebarWidth + gap;
    CGFloat right = contentWidth - margin;

    [okButton setFrame: NSMakeRect(right - buttonWidth, margin, buttonWidth,
                                   buttonHeight)];
    [okButton setAutoresizingMask: NSViewMinXMargin | NSViewMaxYMargin];
    [okButton setKeyEquivalent: @"\r"];
    [cancelButton setFrame: NSMakeRect(right - 2 * buttonWidth - gap, margin,
                                       buttonWidth, buttonHeight)];
    [cancelButton setAutoresizingMask: NSViewMinXMargin | NSViewMaxYMargin];
    [cancelButton setKeyEquivalent: @"\033"];

    CGFloat top = contentHeight - margin;
    if (_nameField != nil) {
        NSRect labelFrame = NSMakeRect(listX, top - 22, 70, 22);
        NSTextField *label = nil;
        for (NSView *view in [content subviews])
            if ([view isKindOfClass: [NSTextField class]] && view != _nameField)
                label = (NSTextField *) view;
        [label setFrame: labelFrame];
        [label setAutoresizingMask: NSViewMinYMargin];
        [_nameField setFrame: NSMakeRect(listX + 70, top - 22,
                                         right - listX - 70, 22)];
        [_nameField setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
        top -= 22 + gap;
    }

    NSBundle *bundle = [NSBundle bundleForClass: [NSSavePanel class]];
    _backButton = [[[NSButton alloc]
            initWithFrame: NSMakeRect(listX, top - rowHeight, 30, rowHeight)]
            autorelease];
    _forwardButton = [[[NSButton alloc]
            initWithFrame: NSMakeRect(listX + 32, top - rowHeight, 30, rowHeight)]
            autorelease];
    // Chevrons, as the public back and forward template images draw them.
    [_backButton setImage: [NSImage imageNamed: NSImageNameGoBackTemplate]];
    [_forwardButton setImage: [NSImage imageNamed: NSImageNameGoForwardTemplate]];
    [_backButton setToolTip: NSLocalizedStringFromTableInBundle(
                                     @"Back", nil, bundle,
                                     @"The back button of a file panel")];
    [_forwardButton setToolTip: NSLocalizedStringFromTableInBundle(
                                        @"Forward", nil, bundle,
                                        @"The forward button of a file panel")];
    for (NSButton *button in [NSArray arrayWithObjects: _backButton, _forwardButton, nil]) {
        // A new button is titled "Button"; these show only their image.
        [button setTitle: @""];
        [button setBezelStyle: NSRoundedBezelStyle];
        [button setImagePosition: NSImageOnly];
        [button setTarget: self];
        [button setAutoresizingMask: NSViewMinYMargin];
        [content addSubview: button];
    }
    [_backButton setAction: @selector(goBack:)];
    [_forwardButton setAction: @selector(goForward:)];

    CGFloat popUpX = listX + 70;
    _pathPopUp = [[[NSPopUpButton alloc]
            initWithFrame: NSMakeRect(popUpX, top - rowHeight, right - popUpX,
                                      rowHeight)
                pullsDown: NO] autorelease];
    [_pathPopUp setTarget: self];
    [_pathPopUp setAction: @selector(_pathPopUpChanged:)];
    [_pathPopUp setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
    [content addSubview: _pathPopUp];
    top -= rowHeight + gap;

    CGFloat bottom = margin + buttonHeight + gap;
    [listScroll setFrame: NSMakeRect(listX, bottom, right - listX, top - bottom)];
    [listScroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

    // the list: names and kinds, one folder at a time
    NSTableColumn *nameColumn = [[_list tableColumns] firstObject];
    [nameColumn setIdentifier: @"name"];
    // the name cell keeps the look of the nib's cell (font, truncation, alignment, colour), with the icon added
    NSTextFieldCell *oldNameCell = [nameColumn dataCell];
    _NSSavePanelSidebarCell *nameCell = [[[_NSSavePanelSidebarCell alloc] initTextCell: @""] autorelease];
    [nameCell setFont: [oldNameCell font]];
    [nameCell setLineBreakMode: [oldNameCell lineBreakMode]];
    [nameCell setAlignment: [oldNameCell alignment]];
    [nameCell setTextColor: [oldNameCell textColor]];
    [nameColumn setDataCell: nameCell];
    [[nameColumn headerCell]
            setStringValue: NSLocalizedStringFromTableInBundle(
                                    @"Name", nil, bundle,
                                    @"The name column of a file panel")];
    NSTableColumn *kindColumn =
            [[[NSTableColumn alloc] initWithIdentifier: @"kind"] autorelease];
    [[kindColumn headerCell]
            setStringValue: NSLocalizedStringFromTableInBundle(
                                    @"Kind", nil, bundle,
                                    @"The kind column of a file panel")];
    [[kindColumn dataCell] setLineBreakMode: NSLineBreakByTruncatingTail];
    [kindColumn setWidth: kindColumnWidth];
    [kindColumn setMinWidth: 140];
    [kindColumn setMaxWidth: kindColumnMaxWidth];
    [kindColumn setEditable: NO];
    [nameColumn setEditable: NO];
    [_list addTableColumn: kindColumn];
    // less two 3-point intercell spacings, the 2-point border and the 15-point scroller
    [nameColumn setWidth: right - listX - kindColumnWidth - 6 - 17];
    if ([_list headerView] == nil) {
        NSTableHeaderView *header = [[[NSTableHeaderView alloc]
                initWithFrame: NSMakeRect(0, 0, right - listX, 17)] autorelease];
        [_list setHeaderView: header];
    }
    [_list setColumnAutoresizingStyle: NSTableViewUniformColumnAutoresizingStyle];
    [_list setIndentationPerLevel: 0];
    [_list setAllowsTypeSelect: YES];
    [_list setDataSource: _source];
    [_list setDelegate: self];
    [_list setTarget: self];
    [_list setDoubleAction: @selector(_listDoubleClicked:)];

    // the sidebar
    // mutable, to keep each place's icon once it is looked up
    _places = [[NSMutableArray alloc] init];
    for (NSDictionary *place in [self _favoritePlaces])
        [(NSMutableArray *) _places addObject: [NSMutableDictionary dictionaryWithDictionary: place]];
    NSScrollView *sidebarScroll = [[[NSScrollView alloc]
            initWithFrame: NSMakeRect(0, 0, sidebarWidth, contentHeight)]
            autorelease];
    [sidebarScroll setHasVerticalScroller: YES];
    [sidebarScroll setBorderType: NSNoBorder];
    [sidebarScroll setAutoresizingMask: NSViewHeightSizable | NSViewMaxXMargin];
    _sidebar = [[[_NSSavePanelSidebarTableView alloc]
            initWithFrame: NSMakeRect(0, 0, sidebarWidth, contentHeight)]
            autorelease];
    NSTableColumn *placeColumn =
            [[[NSTableColumn alloc] initWithIdentifier: @"place"] autorelease];
    [placeColumn setWidth: sidebarWidth];
    [placeColumn setDataCell: [[[_NSSavePanelSidebarCell alloc] initTextCell: @""] autorelease]];
    [placeColumn setEditable: NO];
    [_sidebar addTableColumn: placeColumn];
    [_sidebar setHeaderView: nil];
    [_sidebar setBackgroundColor: sidebarBackgroundColor()];
    [sidebarScroll setBackgroundColor: sidebarBackgroundColor()];
    [_sidebar setRowHeight: 24];
    [_sidebar setAllowsEmptySelection: YES];
    [_sidebar setAllowsMultipleSelection: NO];
    [_sidebar setDataSource: self];
    [_sidebar setDelegate: self];
    [sidebarScroll setDocumentView: _sidebar];
    [content addSubview: sidebarScroll];
    [_sidebar reloadData];
    _content = content;
    _listScroll = listScroll;
    _sidebarScroll = sidebarScroll;
    _baseSize = NSMakeSize(contentWidth, contentHeight);
    _listTopInset = contentHeight - NSMaxY([listScroll frame]);
    // The views that keep their distance from the top, and that distance without a message.
    _topViews = [[NSMutableArray alloc] init];
    _topInsets = [[NSMutableArray alloc] init];
    for (NSView *view in [content subviews]) {
        if (([view autoresizingMask] & NSViewMinYMargin) == 0)
            continue;
        [_topViews addObject: view];
        [_topInsets addObject: [NSNumber numberWithDouble: contentHeight - NSMaxY([view frame])]];
    }
    // The window system may answer a resize later than the call (Wayland): the layout is applied again
    // whenever the panel's size changes.
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(_panelDidResize:)
                                                 name: NSWindowDidResizeNotification
                                               object: _panel];

    [self messageDidChange];
    [self directoryDidChange];
}

#pragma mark - The message

// NSSavePanel.message: text across the top of the panel, above everything else, wrapped to the panel's width. An
// empty or nil message takes no room. The panel keeps its size and the file list gives up the height.
// GUESS: macOS 10.14.4 instead widens the panel until a long message fits on one line, without limit (3361 points
// for 540 characters on a 1280 point screen); wrapping keeps the panel and its buttons on the screen.
- (void) messageDidChange {
    if (_content == nil)
        return;
    NSString *message = [_panel message];
    if ([message length] > 0) {
        if (_messageLabel == nil) {
            _messageLabel = [[[NSTextField alloc] initWithFrame: NSZeroRect] autorelease];
            [_messageLabel setEditable: NO];
            [_messageLabel setSelectable: NO];
            [_messageLabel setBezeled: NO];
            [_messageLabel setDrawsBackground: NO];
            [_messageLabel setFont: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]]];
            [_messageLabel setTextColor: [NSColor controlTextColor]];
            [_messageLabel setAlignment: NSCenterTextAlignment];
            [[_messageLabel cell] setLineBreakMode: NSLineBreakByWordWrapping];
            [_content addSubview: _messageLabel];
        }
        [_messageLabel setStringValue: message];
    } else if (_messageLabel != nil) {
        [_messageLabel removeFromSuperview];
        _messageLabel = nil;
    }
    [self _placeViews];
}

// Places the message and returns the height it takes from the top of the panel.
- (CGFloat) _placeMessage: (NSSize) content listBottom: (CGFloat) listBottom {
    if (_messageLabel == nil)
        return 0;
    CGFloat width = MAX(content.width - 2 * messageInset, 1);
    CGFloat height = ceil([[_messageLabel cell] cellSizeForBounds: NSMakeRect(0, 0, width, 10000)].height);
    CGFloat room = content.height - listBottom - _listTopInset - messageListHeight - messageTop;
    height = MAX(MIN(height, room), 0);
    NSRect frame = NSMakeRect(messageInset, content.height - messageTop - height, width, height);
    if (!NSEqualRects(frame, [_messageLabel frame])) {
        [_messageLabel setFrame: frame];
        [_messageLabel setNeedsDisplay: YES];
    }
    return messageTop + height;
}

#pragma mark - The accessory view

// The accessory view sits between the file list and the row of buttons, centred in the panel, and the panel is made
// as much taller as the view is high (and as wide as the view if it is wider than the panel), so that the file list
// keeps its size. The panel follows later changes of the view's frame and replacing or removing the view. The view is
// in the panel's view hierarchy from the moment it is set, shown or not, inside a plain host view (as on macOS, where
// the view's superview is an intermediate view too). An open panel shows it only while accessoryViewDisclosed is YES,
// which its "Options" button changes; a save panel always shows it.
//
// A view laid out by Auto Layout (translatesAutoresizingMaskIntoConstraints is NO) has the size its constraints ask
// for (-fittingSize); the host pins the view to its corner at that size. A view with a frame has its frame's size.

// The top of the accessory area: the buttons and the gap above them are below it.
static CGFloat accessoryAreaBottom(void) {
    return margin + 28 + gap;
}

- (BOOL) _isOpenPanel {
    return [_panel isKindOfClass: NSClassFromString(@"NSOpenPanel")];
}

- (BOOL) _accessoryIsShown {
    return _accessory != nil && (![self _isOpenPanel] || _accessoryDisclosed);
}

- (BOOL) _accessoryUsesConstraints {
    return ![_accessory translatesAutoresizingMaskIntoConstraints];
}

// The size the accessory view asks for. The size constraints that pin a view laid out by constraints are taken out
// while its fitting size is measured, since they would decide the answer.
- (NSSize) _accessorySize {
    if (![self _accessoryUsesConstraints])
        return [_accessory frame].size;
    BOOL pinned = [[_accessoryHost constraints] containsObject: _hostWidth];
    if (pinned)
        [_accessoryHost removeConstraints: [NSArray arrayWithObjects: _hostWidth, _hostHeight, nil]];
    NSSize fitting = [_accessory fittingSize];
    if (pinned)
        [_accessoryHost addConstraints: [NSArray arrayWithObjects: _hostWidth, _hostHeight, nil]];
    return fitting.width > 0 && fitting.height > 0 ? fitting : [_accessory frame].size;
}

// Resizes the panel's content, keeping the top and the horizontal centre of the panel where they are.
- (void) _setPanelContentSize: (NSSize) size {
    NSRect frame = [_panel frame];
    NSRect contentRect = [_panel contentRectForFrameRect: frame];
    if (NSEqualSizes(contentRect.size, size)) {
        _hasRequest = NO;
        return;
    }
    contentRect.size = size;
    NSRect newFrame = [_panel frameRectForContentRect: contentRect];
    newFrame.origin.y = NSMaxY(frame) - NSHeight(newFrame);
    newFrame.origin.x = floor(NSMidX(frame) - NSWidth(newFrame) / 2);
    // set before the call: the window may answer within it
    _requestedSize = size;
    _hasRequest = YES;
    [_panel setFrame: newFrame display: [_panel isVisible]];
}

// Puts the views of the panel in their places for the panel's size at the moment. Safe to repeat.
- (void) _placeViews {
    BOOL shown = [self _accessoryIsShown];
    NSSize content = [_content frame].size;
    CGFloat listBottom = accessoryAreaBottom() + _reservedSize.height;
    CGFloat message = [self _placeMessage: content listBottom: listBottom];
    NSUInteger i, count = [_topViews count];
    for (i = 0; i < count; i++) {
        NSView *view = [_topViews objectAtIndex: i];
        NSRect frame = [view frame];
        frame.origin.y = content.height - message - [[_topInsets objectAtIndex: i] doubleValue] - NSHeight(frame);
        if (!NSEqualRects(frame, [view frame]))
            [view setFrame: frame];
    }
    NSRect listFrame = [_listScroll frame];
    listFrame.origin.y = listBottom;
    listFrame.size.height = MAX(content.height - message - _listTopInset - listBottom, 0);
    if (!NSEqualRects(listFrame, [_listScroll frame]))
        [_listScroll setFrame: listFrame];
    NSRect sidebarFrame = [_sidebarScroll frame];
    sidebarFrame.origin.y = shown ? listBottom : 0;
    CGFloat sidebarTop = content.height - (message > 0 ? message + messageSidebarGap : 0);
    sidebarFrame.size.height = MAX(sidebarTop - sidebarFrame.origin.y, 0);
    if (!NSEqualRects(sidebarFrame, [_sidebarScroll frame]))
        [_sidebarScroll setFrame: sidebarFrame];
    if (_accessoryHost != nil && shown) {
        NSRect hostFrame = NSMakeRect(floor((content.width - _reservedSize.width) / 2), accessoryAreaBottom(),
                                      _reservedSize.width, _reservedSize.height);
        if (!NSEqualRects(hostFrame, [_accessoryHost frame]))
            [_accessoryHost setFrame: hostFrame];
    }
}

- (void) _panelDidResize: (NSNotification *) notification {
    if (_content == nil)
        return;
    NSSize live = [_content frame].size;
    if (_hasRequest) {
        // an answer to what was asked, or an earlier size still on its way
        if (NSEqualSizes(live, _requestedSize))
            _hasRequest = NO;
    } else {
        // resized by the user (or the window system): what is left of the size once the accessory view is out is
        // the panel's own
        _baseSize = NSMakeSize(live.width, live.height - _reservedSize.height);
    }
    [self _placeViews];
}

- (void) _layoutAccessory {
    // Laying the view out changes its frame and constraints, which are reported back here.
    if (_content == nil || _layingOutAccessory)
        return;
    _layingOutAccessory = YES;
    [self _layoutAccessoryNow];
    _layingOutAccessory = NO;
}

- (void) _layoutAccessoryNow {
    BOOL shown = [self _accessoryIsShown];
    NSSize wanted = shown ? [self _accessorySize] : NSZeroSize;
    _reservedSize = wanted;
    // a view wider than the panel makes it as wide; the panel is as wide as before when the view is gone or narrower
    [_panel setMinSize: NSMakeSize(MAX(480, wanted.width), 320)];
    [self _setPanelContentSize: NSMakeSize(MAX(_baseSize.width, wanted.width), _baseSize.height + wanted.height)];

    if (_accessoryHost != nil) {
        [_accessoryHost setHidden: !shown];
        if (shown) {
            if (_hostWidth != nil) {
                [_hostWidth setConstant: wanted.width];
                [_hostHeight setConstant: wanted.height];
                if (![[_accessoryHost constraints] containsObject: _hostWidth])
                    [_accessoryHost addConstraints: [NSArray arrayWithObjects: _hostWidth, _hostHeight, nil]];
            }
            [_accessoryHost setAutoresizingMask: NSViewMinXMargin | NSViewMaxXMargin | NSViewMaxYMargin];
            [self _placeViews];
            [_accessory setFrameOrigin: NSZeroPoint];
            if (![self _accessoryUsesConstraints])
                [_accessory setFrameSize: wanted];
            else
                [_accessoryHost layoutSubtreeIfNeeded];
            return;
        }
    }
    [self _placeViews];
}

- (void) _accessoryFrameDidChange: (NSNotification *) notification {
    if (_layingOutAccessory)
        return;
    if ([self _accessoryIsShown] && !NSEqualSizes([self _accessorySize], _reservedSize))
        [self _layoutAccessory];
}

- (void) _toggleAccessory: (id) sender {
    [self setAccessoryViewDisclosed: !_accessoryDisclosed];
}

// The "Options" button of an open panel that has an accessory view.
- (void) _updateOptionsButton {
    BOOL wanted = _accessory != nil && [self _isOpenPanel];
    if (wanted && _optionsButton == nil) {
        _optionsButton = [[[NSButton alloc]
                initWithFrame: NSMakeRect(margin, margin, 90, 28)] autorelease];
        [_optionsButton setTitle: NSLocalizedStringFromTableInBundle(
                                          @"Options", nil, [NSBundle bundleForClass: [NSSavePanel class]],
                                          @"The button of an open panel that discloses its accessory view")];
        [_optionsButton setBezelStyle: NSRoundedBezelStyle];
        // A momentary push button: an "on" state would draw it as the default button, and the default is the Open button.
        [_optionsButton setButtonType: NSMomentaryPushInButton];
        [_optionsButton setTarget: self];
        [_optionsButton setAction: @selector(_toggleAccessory:)];
        [_optionsButton setAutoresizingMask: NSViewMaxXMargin | NSViewMaxYMargin];
        [_content addSubview: _optionsButton];
    }
    if (_optionsButton != nil) {
        [_optionsButton setHidden: !wanted];
        // A click moves the button to its next state whatever its type; the panel keeps the disclosure state itself.
        [_optionsButton setState: NSOffState];
    }
}

- (void) _removeAccessoryHost {
    [[NSNotificationCenter defaultCenter] removeObserver: self
                                                    name: NSViewFrameDidChangeNotification
                                                  object: _accessory];
    if ([_accessory superview] == _accessoryHost)
        [_accessory removeFromSuperview];
    [_accessoryHost removeFromSuperview];
    _accessoryHost = nil;
    [_hostWidth release];
    [_hostHeight release];
    _hostWidth = nil;
    _hostHeight = nil;
    _accessory = nil;
}

- (void) accessoryViewDidChangeFrom: (NSView *) oldView {
    if (_content == nil)
        return;
    NSView *view = [_panel accessoryView];
    if (view != _accessory) {
        if (_accessory != nil)
            [self _removeAccessoryHost];
        _accessory = view;
        if (view != nil) {
            _accessoryHost = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
            [_accessoryHost setHidden: YES];
            [_content addSubview: _accessoryHost];
            [_accessoryHost addSubview: view];
            if ([self _accessoryUsesConstraints]) {
                // pin the view's corner, and its size once it is known, so that the constraint engine has nothing else to decide
                NSArray *pins = [NSArray arrayWithObjects:
                    [NSLayoutConstraint constraintWithItem: view attribute: NSLayoutAttributeLeading
                                                 relatedBy: NSLayoutRelationEqual toItem: _accessoryHost
                                                 attribute: NSLayoutAttributeLeading multiplier: 1 constant: 0],
                    [NSLayoutConstraint constraintWithItem: view attribute: NSLayoutAttributeTop
                                                 relatedBy: NSLayoutRelationEqual toItem: _accessoryHost
                                                 attribute: NSLayoutAttributeTop multiplier: 1 constant: 0],
                nil];
                // owned here: they are in the host's constraints only while the view is shown
                _hostWidth = [[NSLayoutConstraint constraintWithItem: view attribute: NSLayoutAttributeWidth
                                                           relatedBy: NSLayoutRelationEqual toItem: nil
                                                           attribute: NSLayoutAttributeNotAnAttribute multiplier: 1 constant: 0] retain];
                _hostHeight = [[NSLayoutConstraint constraintWithItem: view attribute: NSLayoutAttributeHeight
                                                            relatedBy: NSLayoutRelationEqual toItem: nil
                                                            attribute: NSLayoutAttributeNotAnAttribute multiplier: 1 constant: 0] retain];
                [_accessoryHost addConstraints: pins];
                // the size constraints are added once the size is known, see -_layoutAccessory
            }
            [view setPostsFrameChangedNotifications: YES];
            [[NSNotificationCenter defaultCenter] addObserver: self
                                                     selector: @selector(_accessoryFrameDidChange:)
                                                         name: NSViewFrameDidChangeNotification
                                                       object: view];
        }
    }
    [self _updateOptionsButton];
    [self _layoutAccessory];
}

- (BOOL) accessoryViewDisclosed {
    return _accessoryDisclosed;
}

- (void) setAccessoryViewDisclosed: (BOOL) disclosed {
    if (_accessoryDisclosed == disclosed)
        return;
    _accessoryDisclosed = disclosed;
    [self _updateOptionsButton];
    [self _layoutAccessory];
}

#pragma mark - Which entries can be selected

- (BOOL) _cachedDelegateAllowsURL: (NSURL *) url {
    id delegate = [_panel delegate];
    if (![delegate respondsToSelector: @selector(panel:shouldEnableURL:)])
        return YES;
    NSMutableDictionary *cache = objc_getAssociatedObject(self, &delegateEnabledCacheKey);
    NSValue *owner = objc_getAssociatedObject(self, &delegateCacheOwnerKey);
    if (cache == nil || owner == nil || [owner pointerValue] != (const void *) delegate) {
        cache = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(self, &delegateEnabledCacheKey, cache,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &delegateCacheOwnerKey,
                                 [NSValue valueWithPointer: delegate],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSNumber *cached = [cache objectForKey: url];
    if (cached != nil)
        return [cached boolValue];
    BOOL allowed = [delegate panel: _panel shouldEnableURL: url];
    [cache setObject: [NSNumber numberWithBool: allowed] forKey: url];
    return allowed;
}

- (BOOL) _isEnabledURL: (NSURL *) url isDirectory: (BOOL) isDirectory {
    if (![_panel _canSelectURL: url isDirectory: isDirectory])
        return NO;
    return [self _cachedDelegateAllowsURL: url];
}

#pragma mark - The directory

- (void) _updatePathPopUp {
    [_pathPopUp removeAllItems];
    NSString *directory = [_panel directory];
    if ([directory length] == 0)
        directory = @"/";
    NSString *path = directory;
    while (YES) {
        NSString *title = [path isEqual: @"/"] ? @"/" : [path lastPathComponent];
        [_pathPopUp addItemWithTitle: title];
        [[_pathPopUp lastItem] setRepresentedObject: path];
        if ([path isEqual: @"/"] || [path length] == 0)
            break;
        path = [path stringByDeletingLastPathComponent];
        if ([path length] == 0)
            path = @"/";
    }
    [_pathPopUp selectItemAtIndex: 0];
}

- (void) _updateSidebarSelection {
    NSString *directory = [[_panel directory] stringByStandardizingPath];
    NSInteger match = -1;
    for (NSUInteger i = 0; i < [_places count]; i++)
        if ([[[_places objectAtIndex: i] objectForKey: @"path"]
                    isEqual: directory])
            match = i;
    _updatingSidebar = YES;
    if (match >= 0)
        [_sidebar selectRowIndexes: [NSIndexSet indexSetWithIndex: match]
              byExtendingSelection: NO];
    else
        [_sidebar deselectAll: nil];
    _updatingSidebar = NO;
}

// A double-click is two clicks on one listing. The window system counts clicks at one place in quick succession
// (a third and fourth click are what a second double-click on the same spot is), but once the list shows another
// folder the clicks made on the earlier one are no part of the next click sequence: a double-click on a folder
// entered by double-click must enter the next one, not be taken for a third and fourth click.
- (NSEvent *) listClickEventForEvent: (NSEvent *) event {
    if ([event type] != NSLeftMouseDown)
        return event;
    NSInteger count = [event clickCount];
    if (count <= 1)
        _clickCountOffset = 0;
    _lastClickCount = count;
    NSInteger effective = count - _clickCountOffset;
    if (effective < 1)
        effective = 1;
    if (effective == count)
        return event;
    return [NSEvent mouseEventWithType: [event type]
                              location: [event locationInWindow]
                         modifierFlags: [event modifierFlags]
                             timestamp: [event timestamp]
                          windowNumber: [event windowNumber]
                               context: nil
                           eventNumber: [event eventNumber]
                            clickCount: effective
                              pressure: 1.0];
}

- (void) reloadList {
    _clickCountOffset = _lastClickCount;
    objc_setAssociatedObject(self, &delegateEnabledCacheKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &delegateCacheOwnerKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSString *directory = [_panel directory];
    [_source setRootURL: [directory length] > 0
                                 ? [NSURL fileURLWithPath: directory isDirectory: YES]
                                 : nil];
    [_source setShowsHiddenFiles: [_panel showsHiddenFiles]];
    // Entries are only offered to the delegate once the panel is on screen.
    if (_shown)
        [_source reload];
    [_list deselectAll: nil];
    [_list reloadData];
}

- (void) _notifyDirectoryChange {
    NSString *directory = [_panel directory];
    id delegate = [_panel delegate];
    if (![directory length] || [directory isEqual: _notifiedDirectory])
        return;
    [_notifiedDirectory release];
    _notifiedDirectory = [directory copy];
    if ([delegate respondsToSelector: @selector(panel:didChangeToDirectoryURL:)])
        [delegate panel: _panel
                didChangeToDirectoryURL: [NSURL fileURLWithPath: directory
                                                    isDirectory: YES]];
}

- (void) _updateHistory {
    NSString *directory = [_panel directory];
    if (!_navigatingHistory && [directory length] > 0 &&
        ![directory isEqual: [_history lastObject]] &&
        !(_historyIndex >= 0 &&
          [directory isEqual: [_history objectAtIndex: _historyIndex]])) {
        while ((NSInteger) [_history count] > _historyIndex + 1)
            [_history removeLastObject];
        [_history addObject: directory];
        _historyIndex = [_history count] - 1;
    }
    [_backButton setEnabled: _historyIndex > 0];
    [_forwardButton setEnabled: _historyIndex + 1 < (NSInteger) [_history count]];
}

- (void) directoryDidChange {
    [self _updatePathPopUp];
    [self _updateSidebarSelection];
    [self _updateHistory];
    [self reloadList];
    if (_shown)
        [self _notifyDirectoryChange];
}

- (void) panelWillShow {
    _shown = YES;
    NSBundle *bundle = [NSBundle bundleForClass: [NSSavePanel class]];
    for (NSView *view in [[[_list enclosingScrollView] superview] subviews]) {
        if (![view isKindOfClass: [NSButton class]] ||
            [(NSButton *) view action] != @selector(_selectFile:))
            continue;
        NSString *prompt = [_panel prompt];
        if ([prompt length] == 0)
            prompt = [_panel isKindOfClass: NSClassFromString(@"NSOpenPanel")]
                             ? NSLocalizedStringFromTableInBundle(
                                       @"Open", nil, bundle,
                                       @"The default button of the open panel")
                             : NSLocalizedStringFromTableInBundle(
                                       @"Save", nil, bundle,
                                       @"The default button of the save panel");
        [(NSButton *) view setTitle: prompt];
    }
    if ([_panel respondsToSelector: @selector(allowsMultipleSelection)])
        [_list setAllowsMultipleSelection:
                       [(id) _panel allowsMultipleSelection]];
    // a panel without a name field starts with the file list
    if (_nameField == nil)
        [_panel makeFirstResponder: _list];
    [self reloadList];
    [self _notifyDirectoryChange];
}

- (void) panelDidEnd {
    _shown = NO;
    objc_setAssociatedObject(self, &delegateEnabledCacheKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &delegateCacheOwnerKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [_notifiedDirectory release];
    _notifiedDirectory = nil;
}

#pragma mark - Moving around

- (void) goUp {
    NSString *directory = [_panel directory];
    if ([directory length] == 0 || [directory isEqual: @"/"])
        return;
    [_panel setDirectory: [directory stringByDeletingLastPathComponent]];
}

- (void) _goToHistoryIndex: (NSInteger) index {
    if (index < 0 || index >= (NSInteger) [_history count])
        return;
    _historyIndex = index;
    _navigatingHistory = YES;
    [_panel setDirectory: [_history objectAtIndex: index]];
    _navigatingHistory = NO;
    [self _updateHistory];
}

- (IBAction) goBack: (id) sender {
    [self _goToHistoryIndex: _historyIndex - 1];
}

- (IBAction) goForward: (id) sender {
    [self _goToHistoryIndex: _historyIndex + 1];
}

- (IBAction) _pathPopUpChanged: (id) sender {
    NSString *path = [[_pathPopUp selectedItem] representedObject];
    if ([path length] > 0)
        [_panel setDirectory: path];
}

- (NSURL *) selectedFolderToOpen {
    if ([_list numberOfSelectedRows] != 1)
        return nil;
    NSURL *url = [_list itemAtRow: [_list selectedRow]];
    if ([_source isDirectoryEntry: url] && ![_panel _packageAtURL: url] &&
        [self _isEnabledURL: url isDirectory: YES])
        return url;
    return nil;
}

- (IBAction) _listDoubleClicked: (id) sender {
    NSInteger row = [_list clickedRow];
    if (row < 0)
        return;
    NSURL *url = [_list itemAtRow: row];
    BOOL isDir = [_source isDirectoryEntry: url];
    if (![self _isEnabledURL: url isDirectory: isDir])
        return;
    if (isDir && ![_panel _packageAtURL: url])
        [_panel setDirectory: [url path]];
    else
        [_panel _selectFile: self];
}

#pragma mark - Go to Folder

- (void) showGoToFolder {
    [self showGoToFolderWithText: @""];
}

- (void) showGoToFolderWithText: (NSString *) text {
    if (_goToSheet != nil)
        return;
    NSBundle *bundle = [NSBundle bundleForClass: [NSSavePanel class]];
    const CGFloat width = 420, height = 130;
    _goToSheet = [[NSPanel alloc]
            initWithContentRect: NSMakeRect(0, 0, width, height)
                      styleMask: NSTitledWindowMask
                        backing: NSBackingStoreBuffered
                          defer: NO];
    [_goToSheet setDelegate: self];
    NSView *content = [_goToSheet contentView];
    [content addSubview:
                     makeLabel(NSLocalizedStringFromTableInBundle(
                                       @"Go to the folder:", nil, bundle,
                                       @"The prompt of the Go to Folder sheet"),
                               NSMakeRect(margin, height - 36, width - 2 * margin,
                                          20))];
    _goToField = [[[NSTextField alloc]
            initWithFrame: NSMakeRect(margin, height - 64, width - 2 * margin, 24)]
            autorelease];
    [_goToField setStringValue: text];
    // Return ends editing in the field and sends its action. The sheet is not the
    // key window's default button while the field editor has the keys, so confirm
    // from the field itself, as macOS does.
    [_goToField setTarget: self];
    [_goToField setAction: @selector(_goToFolderConfirmed:)];
    [content addSubview: _goToField];
    _goToMessage = makeLabel(@"", NSMakeRect(margin, height - 86,
                                             width - 2 * margin, 18));
    [content addSubview: _goToMessage];

    NSButton *go = [[[NSButton alloc]
            initWithFrame: NSMakeRect(width - margin - 80, 12, 80, 28)] autorelease];
    [go setTitle: NSLocalizedStringFromTableInBundle(
                          @"Go", nil, bundle, @"The Go to Folder sheet's button")];
    [go setBezelStyle: NSRoundedBezelStyle];
    [go setKeyEquivalent: @"\r"];
    [go setTarget: self];
    [go setAction: @selector(_goToFolderConfirmed:)];
    [content addSubview: go];
    NSButton *cancel = [[[NSButton alloc]
            initWithFrame: NSMakeRect(width - margin - 172, 12, 80, 28)] autorelease];
    [cancel setTitle: NSLocalizedStringFromTableInBundle(
                              @"Cancel", nil, bundle,
                              @"The Go to Folder sheet's cancel button")];
    [cancel setBezelStyle: NSRoundedBezelStyle];
    [cancel setKeyEquivalent: @"\033"];
    [cancel setTarget: self];
    [cancel setAction: @selector(_goToFolderCancelled:)];
    [content addSubview: cancel];

    [_goToSheet makeFirstResponder: _goToField];
    if ([text length] > 0)
        [[_goToField currentEditor] setSelectedRange: NSMakeRange([text length], 0)];
    [NSApp beginSheet: _goToSheet
            modalForWindow: _panel
             modalDelegate: self
            didEndSelector: @selector(_goToSheetDidEnd:returnCode:contextInfo:)
               contextInfo: NULL];
}

- (void) _goToSheetDidEnd: (NSWindow *) sheet
               returnCode: (NSInteger) code
              contextInfo: (void *) info
{
    [_goToSheet setDelegate: nil];
    [sheet orderOut: nil];
    [_goToSheet release];
    _goToSheet = nil;
    _goToField = nil;
    _goToMessage = nil;
}

- (IBAction) _goToFolderCancelled: (id) sender {
    [NSApp endSheet: _goToSheet returnCode: NSCancelButton];
}

- (void) cancelOperation: (id) sender {
    if (_goToSheet != nil)
        [self _goToFolderCancelled: sender];
}

- (IBAction) _goToFolderConfirmed: (id) sender {
    NSString *typed = [[_goToField stringValue]
            stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceCharacterSet]];
    NSString *path = [typed stringByExpandingTildeInPath];
    if (![path isAbsolutePath])
        path = [[_panel directory] stringByAppendingPathComponent: path];
    path = [path stringByStandardizingPath];

    BOOL isDirectory = NO;
    if ([typed length] == 0 ||
        ![[NSFileManager defaultManager] fileExistsAtPath: path
                                              isDirectory: &isDirectory]) {
        [_goToMessage setStringValue:
                              NSLocalizedStringFromTableInBundle(
                                      @"The folder can't be found.", nil,
                                      [NSBundle bundleForClass: [NSSavePanel class]],
                                      @"Shown when Go to Folder gets a missing path")];
        NSBeep();
        return;
    }
    // a file, or a package the panel shows as a file: show the folder holding it
    NSString *selectName = nil;
    if (!isDirectory || [_panel _packageAtURL: [NSURL fileURLWithPath: path isDirectory: YES]]) {
        selectName = [path lastPathComponent];
        path = [path stringByDeletingLastPathComponent];
    }
    [NSApp endSheet: _goToSheet returnCode: NSOKButton];
    [_panel setDirectory: path];
    if (selectName != nil) {
        NSArray *entries = [_source entries];
        for (NSUInteger i = 0; i < [entries count]; i++) {
            NSURL *entry = [entries objectAtIndex: i];
            if ([[entry lastPathComponent] isEqual: selectName] &&
                [self _isEnabledURL: entry
                        isDirectory: [_source isDirectoryEntry: entry]]) {
                [_list selectRowIndexes: [NSIndexSet indexSetWithIndex: i]
                   byExtendingSelection: NO];
                [_list scrollRowToVisible: i];
                break;
            }
        }
    }
}

- (BOOL) handleKeyEquivalent: (NSEvent *) event {
    if ([event type] != NSKeyDown)
        return NO;
    NSUInteger flags = [event modifierFlags] & (NSCommandKeyMask | NSShiftKeyMask |
                                                NSAlternateKeyMask |
                                                NSControlKeyMask);
    NSString *key = [event charactersIgnoringModifiers];
    if ([key length] != 1)
        return NO;
    unichar c = [key characterAtIndex: 0];
    if (flags == (NSCommandKeyMask | NSShiftKeyMask) && (c == 'g' || c == 'G')) {
        [self showGoToFolder];
        return YES;
    }
    if (flags == (NSCommandKeyMask | NSShiftKeyMask) && (c == '.' || c == '>')) {
        [_panel setShowsHiddenFiles: ![_panel showsHiddenFiles]];
        [self reloadList];
        return YES;
    }
    if (flags == NSCommandKeyMask && c == '[') {
        [self goBack: nil];
        return YES;
    }
    if (flags == NSCommandKeyMask && c == ']') {
        [self goForward: nil];
        return YES;
    }
    if (flags == NSCommandKeyMask && c == NSUpArrowFunctionKey) {
        [self goUp];
        return YES;
    }
    return NO;
}

#pragma mark - The sidebar

- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView {
    return [_places count];
}

- (id) tableView: (NSTableView *) tableView
        objectValueForTableColumn: (NSTableColumn *) column
                              row: (NSInteger) row
{
    return [[_places objectAtIndex: row] objectForKey: @"title"];
}

- (void) tableView: (NSTableView *) tableView
        willDisplayCell: (id) cell
         forTableColumn: (NSTableColumn *) column
                    row: (NSInteger) row
{
    if (tableView == _sidebar) {
        [cell setTextColor: [NSColor_dynamic _colorWithName: @"_savePanelSidebarTextColor"
                                                      light: [NSColor blackColor]
                                                       dark: [NSColor controlTextColor]]];
        NSMutableDictionary *place = [_places objectAtIndex: row];
        NSImage *icon = [place objectForKey: @"icon"];
        if (icon == nil) {
            NSString *path = [place objectForKey: @"path"];
            icon = [path isEqualToString: NSHomeDirectory()] ? [NSImage imageNamed: NSImageNameHomeTemplate]
                                                              : [[NSWorkspace sharedWorkspace] iconForFile: path];
            if (icon != nil)
                [place setObject: icon forKey: @"icon"];
        }
        [(_NSSavePanelSidebarCell *) cell setIcon: icon];
    }
}

// Typing selects by the names only: the Kind text of every row would be looked up for each keystroke.
- (NSString *) tableView: (NSTableView *) tableView
        typeSelectStringForTableColumn: (NSTableColumn *) column
                                   row: (NSInteger) row
{
    if (tableView == _sidebar)
        return [[_places objectAtIndex: row] objectForKey: @"title"];
    return [[column identifier] isEqual: @"name"]
            ? [[[(NSOutlineView *) tableView itemAtRow: row] lastPathComponent]
                      stringByReplacingOccurrencesOfString: @":" withString: @"/"]
            : nil;
}

- (void) tableViewSelectionDidChange: (NSNotification *) notification {
    if ([notification object] != _sidebar || _updatingSidebar)
        return;
    NSInteger row = [_sidebar selectedRow];
    if (row >= 0)
        [_panel setDirectory: [[_places objectAtIndex: row] objectForKey: @"path"]];
}

#pragma mark - The list

- (BOOL) outlineView: (NSOutlineView *) outlineView shouldSelectItem: (NSURL *) url {
    return [self _isEnabledURL: url isDirectory: [_source isDirectoryEntry: url]];
}

- (void) outlineView: (NSOutlineView *) outlineView
         willDisplayCell: (id) cell
          forTableColumn: (NSTableColumn *) column
                    item: (NSURL *) url
{
    [cell setEnabled: [self _isEnabledURL: url
                              isDirectory: [_source isDirectoryEntry: url]]];
    // the icon NSWorkspace gives the file
    if ([[column identifier] isEqual: @"name"])
        [(_NSSavePanelSidebarCell *) cell setIcon: [_source iconOfEntry: url]];
}

- (void) outlineViewSelectionDidChange: (NSNotification *) notification {
    [_panel _navigationSelectionChanged];
}

@end
