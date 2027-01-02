/* Copyright (c) 2006-2009 Christopher J. W. Lloyd <cjwl@objc.net>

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
#import <AppKit/NSLinkedOnOrAfter.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSThemeFrame.h>
#import <AppKit/NSTrackingSeparatorToolbarItem.h>
#import <AppKit/NSToolbar.h>
#import <AppKit/NSToolbar-Private.h>
#import <AppKit/NSToolbarCustomizationPalette.h>
#import <AppKit/NSToolbarItem.h>
#import <AppKit/NSToolbarView.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow-Private.h>
#import <Foundation/NSSet.h>
#import "../NSWindowFullSizeContent.h"

NSSize _NSToolbarSizeRegular = {40, 40};
NSSize _NSToolbarSizeSmall = {32, 32};
NSSize _NSToolbarIconSizeRegular = {32, 32};
NSSize _NSToolbarIconSizeSmall = {24, 24};

const NSNotificationName NSToolbarWillAddItemNotification =
        @"NSToolbarWillAddItemNotification";
const NSNotificationName NSToolbarDidRemoveItemNotification =
        @"NSToolbarDidRemoveItemNotification";
NSString *const NSToolbarItemKey = @"item";
// Values observed on macOS 26.1 (black-box probe of the public constants).
NSString *const NSToolbarNewIndexKey = @"newIndex";

// Private inter-toolbar notification.
const NSNotificationName NSToolbarChangeAppearanceNotification =
        @"__NSToolbarChangeAppearanceNotification";

@interface NSWindow (NSToolbarPrivate)
- (void) _toolbarSizeDidChangeFromOldHeight: (CGFloat) oldHeight;
@end

@interface NSToolbarItem (private)
- (void) _setToolbar: (NSToolbar *) toolbar;
- (NSView *) _enclosingView;
@end

@interface NSFont (NSToolbarLabelFonts)
+ (CGFloat) toolbarLabelFontSizeForToolbarSize: (NSUInteger) sizeMode;
+ (NSFont *) toolbarLabelFontOfSize: (CGFloat) size;
@end

// Full-screen accessory settings are stored until the toolbar has a full-screen accessory host.

@implementation NSToolbar

- (NSDictionary *) _labelAttributesForSizeMode: (NSToolbarSizeMode) sizeMode {
    NSMutableParagraphStyle *style = [[[NSParagraphStyle defaultParagraphStyle]
            mutableCopy] autorelease];

    [style setLineBreakMode: NSLineBreakByClipping];
    [style setAlignment: NSCenterTextAlignment];

    NSFont *font = [NSFont toolbarLabelFontOfSize: [NSFont toolbarLabelFontSizeForToolbarSize: sizeMode]];

    return [NSDictionary dictionaryWithObjectsAndKeys: font, NSFontAttributeName, style,
                                                       NSParagraphStyleAttributeName, nil];
}

- (NSDictionary *) _labelAttributes {
    return [self _labelAttributesForSizeMode: _sizeMode];
}

- initWithIdentifier: (NSString *) identifier {
    _identifier = [identifier copy];
    _delegate = nil;
    _items = [[NSMutableArray alloc] init];
    _selectedItemIdentifier = nil;
    _allowedItems = [[NSMutableArray alloc] init];
    _defaultItems = [[NSMutableArray alloc] init];
    _selectableItems = [[NSMutableArray alloc] init];
    _identifiedItems = [[NSMutableDictionary alloc] init];
    _window = nil;
    _view = [[NSToolbarView alloc] init];
    [_view setToolbar: self];
    _palette = nil;
    _sizeMode = NSToolbarSizeModeDefault;
    _displayMode = NSToolbarDisplayModeDefault;
    _autosavesConfiguration = NO;
    _visible = YES;
    _allowsUserCustomization = YES;
    _isLoadingConfiguration = NO;
    _loadDefaultItems = YES;

    [[NSNotificationCenter defaultCenter]
            addObserver: self
               selector: @selector(toolbarChangedAppearance:)
                   name: NSToolbarChangeAppearanceNotification
                 object: nil];
    // these cause notification loops
    //   [[NSNotificationCenter defaultCenter] addObserver:self
    //   selector:@selector(toolbarWillAddItem:)
    //   name:NSToolbarWillAddItemNotification object:nil];
    //   [[NSNotificationCenter defaultCenter] addObserver:self
    //   selector:@selector(toolbarDidRemoveItem:)
    //   name:NSToolbarDidRemoveItemNotification object:nil];

    return self;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];

    [_identifier release];
    [_items release];
    [_allowedItems release];
    [_defaultItems release];
    [_selectableItems release];
    [_identifiedItems release];
    _window = nil;
    // The view can outlive the toolbar, until a pool drains: it must not go on using it.
    [_view setToolbar: nil];
    [_view release];
    _palette = nil;
    if (NS_EXTRA_ALLOCATED(NSToolbar, self)) {
        [NS_EXTRA(NSToolbar, self)->_centeredItemIdentifier release];
        [NS_EXTRA(NSToolbar, self)->_centeredItemIdentifiers release];
        [NS_EXTRA(NSToolbar, self)->_delegateItemIdentifiers release];
    }
    NS_EXTRA_FREE(NSToolbar, self);

    [super dealloc];
}

- (NSToolbarView *) _view {
    return _view;
}

// Private AppKit name for the view that draws the toolbar.
- (NSToolbarView *) _toolbarView {
    return _view;
}

- (CGFloat) visibleHeight {
    if (!_visible)
        return 0;

    return [_view frame].size.height;
}

- (NSString *) _configurationKey {
    return [NSString stringWithFormat: @"NSToolbar identifier=%@", _identifier];
}

- (BOOL) loadConfiguration {
    NSDictionary *dictionary = [[NSUserDefaults standardUserDefaults]
            objectForKey: [self _configurationKey]];

    if (dictionary != nil) {
        _isLoadingConfiguration = YES;
        [self setConfigurationFromDictionary: dictionary];
        _isLoadingConfiguration = NO;
        return YES;
    }

    return NO;
}

- (void) saveConfiguration {
    if (_isLoadingConfiguration == NO) {
        [[NSUserDefaults standardUserDefaults]
                setObject: [self configurationDictionary]
                   forKey: [self _configurationKey]];
    }
}

- (NSString *) identifier {
    return _identifier;
}

- delegate {
    return _delegate;
}

- (BOOL) isVisible {
    return _visible;
}

- (NSToolbarSizeMode) sizeMode {
    return _sizeMode;
}

- (NSToolbarDisplayMode) displayMode {
    if ([_window _toolbarShowsIconsOnly])
        return NSToolbarDisplayModeIconOnly;
    return _displayMode;
}

- (BOOL) showsBaselineSeparator {
    return _showsBaselineSeparator;
}

- (NSArray *) items {
    return _items;
}

- (NSArray *) visibleItems {
    return [_view visibleItems];
}

- (BOOL) autosavesConfiguration {
    return _autosavesConfiguration;
}

- (BOOL) allowsUserCustomization {
    return _allowsUserCustomization;
}

- (NSString *) selectedItemIdentifier {
    return _selectedItemIdentifier;
}

- (NSArray *) itemIdentifiers {
    return [_items valueForKey: @"itemIdentifier"];
}

- (NSDictionary *) configurationDictionary {
    NSDictionary *dictionary = [NSDictionary
            dictionaryWithObjectsAndKeys:
                    [NSNumber numberWithInt: _displayMode], @"displayMode",
                    [NSNumber numberWithInt: _sizeMode], @"sizeMode",
                    [NSNumber numberWithBool: _visible], @"isVisible",
                    [NSNumber numberWithBool: _autosavesConfiguration],
                    @"autosavesConfiguration", [self itemIdentifiers],
                    @"itemIdentifiers", nil];

    return dictionary;
}

static NSUInteger indexOfItemWithIdentifier(NSArray *items, NSString *identifier) {
    for (NSUInteger i = 0; i < [items count]; i++)
        if ([[[items objectAtIndex: i] itemIdentifier] isEqualToString: identifier])
            return i;
    return NSNotFound;
}

// Views of no visible item sort to the end.
static NSComparisonResult compareItemViews(id first, id second, void *itemViews) {
    NSUInteger i = [(NSArray *) itemViews indexOfObjectIdenticalTo: first];
    NSUInteger j = [(NSArray *) itemViews indexOfObjectIdenticalTo: second];
    return i < j ? NSOrderedAscending : i > j ? NSOrderedDescending : NSOrderedSame;
}

static BOOL isStandardItemIdentifier(NSString *identifier) {
    if ([identifier isEqualToString: NSToolbarCustomizeToolbarItemIdentifier])
        return YES;
    if ([identifier isEqualToString: NSToolbarFlexibleSpaceItemIdentifier])
        return YES;
    if ([identifier isEqualToString: NSToolbarPrintItemIdentifier])
        return YES;
    if ([identifier isEqualToString: NSToolbarSeparatorItemIdentifier])
        return YES;
    if ([identifier isEqualToString: NSToolbarShowColorsItemIdentifier])
        return YES;
    if ([identifier isEqualToString: NSToolbarShowFontsItemIdentifier])
        return YES;
    if ([identifier isEqualToString: NSToolbarSidebarTrackingSeparatorItemIdentifier])
        return YES;
    if ([identifier isEqualToString: NSToolbarSpaceItemIdentifier])
        return YES;

    return NO;
}

static BOOL isDuplicateStandardItemIdentifier(NSString *identifier) {
    return [identifier isEqualToString: NSToolbarSpaceItemIdentifier] ||
           [identifier isEqualToString: NSToolbarFlexibleSpaceItemIdentifier] ||
           [identifier isEqualToString: NSToolbarSeparatorItemIdentifier];
}

- (NSToolbarItem *) _itemForItemIdentifier: (NSString *) identifier
                 willBeInsertedIntoToolbar: (BOOL) intoToolbar
{
    if (isDuplicateStandardItemIdentifier(identifier)) {
        NSToolbarItem *item = [[[[self toolbarItemClass] alloc]
                initWithItemIdentifier: identifier] autorelease];
        [item _setToolbar: self];
        return item;
    }

    NSToolbarItem *item = [_identifiedItems objectForKey: identifier];
    if (item != nil && ![item allowsDuplicatesInToolbar])
        return item;

    BOOL standardItem = isStandardItemIdentifier(identifier);
    NSToolbarItem *newItem = nil;
    BOOL asksDelegate = _delegate != nil && !standardItem &&
        [_delegate respondsToSelector: @selector(toolbar:itemForItemIdentifier:willBeInsertedIntoToolbar:)];

    if (asksDelegate) {
        newItem = [_delegate toolbar: self
               itemForItemIdentifier: identifier
           willBeInsertedIntoToolbar: intoToolbar];
    } else if (item == nil && [identifier isEqualToString: NSToolbarSidebarTrackingSeparatorItemIdentifier]) {
        // With no split view named, the toolbar view takes the window's sidebar.
        newItem = [NSTrackingSeparatorToolbarItem trackingSeparatorToolbarItemWithIdentifier: identifier
                                                                                  splitView: nil
                                                                               dividerIndex: 0];
        [newItem setEnabled: NO];
    } else if (item != nil) {
        newItem = [item view] == nil ? [[item copy] autorelease] : item;
    } else if (_delegate == nil || standardItem) {
        newItem = [[[[self toolbarItemClass] alloc]
                initWithItemIdentifier: identifier] autorelease];
    }

    if (newItem != nil) {
        if (item == nil && (_delegate == nil || ![newItem allowsDuplicatesInToolbar])) {
            [_identifiedItems setObject: newItem forKey: identifier];
            if (asksDelegate) {
                if (NS_EXTRA(NSToolbar, self)->_delegateItemIdentifiers == nil)
                    NS_EXTRA(NSToolbar, self)->_delegateItemIdentifiers = [[NSMutableSet alloc] init];
                [NS_EXTRA(NSToolbar, self)->_delegateItemIdentifiers addObject: identifier];
            }
        }
        [newItem _setToolbar: self];
    }

    return newItem;
}

// The delegate is told whether the items are for the toolbar, or only to show what could go there.
- (NSArray *) _itemsWithIdentifiers: (NSArray *) identifiers
          willBeInsertedIntoToolbar: (BOOL) intoToolbar
{
    NSMutableArray *result = [NSMutableArray array];

    for (NSToolbarItemIdentifier identifier in identifiers) {
        NSToolbarItem *item = [self _itemForItemIdentifier: identifier
                                 willBeInsertedIntoToolbar: intoToolbar];

        if (item != nil)
            [result addObject: item];
    }

    return result;
}

- (NSArray *) _itemsWithIdentifiers: (NSArray *) identifiers {
    return [self _itemsWithIdentifiers: identifiers willBeInsertedIntoToolbar: NO];
}

// The height of an expanded toolbar over a full-size content view depends on whether there are items and on their views.
- (void) _itemsChanged {
    if (NS_EXTRA(NSToolbar, self)->_updatingHeight || ![_window _hasFullSizeContentView])
        return;
    NS_EXTRA(NSToolbar, self)->_updatingHeight = YES; // the layout loads the default items
    [_window _toolbarSizeDidChangeFromOldHeight: [self visibleHeight]];
    NS_EXTRA(NSToolbar, self)->_updatingHeight = NO;
}

- (void) _insertItem: (NSToolbarItem *) item atIndex: (NSInteger) index {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSToolbarWillAddItemNotification
                          object: self
                        userInfo: [NSDictionary dictionaryWithObjectsAndKeys: item, @"item", [NSNumber numberWithInteger: index], @"index", nil]];

    [self willChangeValueForKey: @"itemIdentifiers"];
    [_items insertObject: item atIndex: index];
    [_view _insertItem: item atIndex: index];
    [self _itemsChanged];
    [self didChangeValueForKey: @"itemIdentifiers"];
}

- (void) _removeItemAtIndex: (NSInteger) index {
    NSToolbarItem *item = [[[_items objectAtIndex: index] retain] autorelease];

    [self willChangeValueForKey: @"itemIdentifiers"];
    [_items removeObjectAtIndex: index];
    [_view _removeItemAtIndex: index];
    [self _itemsChanged];
    [self didChangeValueForKey: @"itemIdentifiers"];

    [self _postDidRemoveItem: item atIndex: index];
}

- (void) _postDidRemoveItem: (NSToolbarItem *) item atIndex: (NSInteger) index {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSToolbarDidRemoveItemNotification
                          object: self
                        userInfo: [NSDictionary dictionaryWithObjectsAndKeys: item, @"item", [NSNumber numberWithInteger: index], @"index", nil]];
}

- (void) toolbarWillAddItem: (NSNotification *) note {
    NSToolbar *toolbar = [note object];

    if (toolbar == self)
        return;
    if (![[toolbar identifier] isEqualToString: _identifier])
        return;

    NSToolbarItem *item = [[note userInfo] objectForKey: @"item"];

    if ([_items containsObject: item])
        return;

    NSInteger index = [[[note userInfo] objectForKey: @"index"] integerValue];
    [self _insertItem: item atIndex: index];
}

- (void) toolbarDidRemoveItem: (NSNotification *) note {
    NSToolbar *toolbar = [note object];

    if (toolbar == self)
        return;
    if (![[toolbar identifier] isEqualToString: _identifier])
        return;

    NSToolbarItem *item = [[note userInfo] objectForKey: @"item"];
    NSInteger index = [[[note userInfo] objectForKey: @"index"] integerValue];

    [self _removeItemAtIndex: index];
}

- (void) insertItemWithItemIdentifier: (NSToolbarItemIdentifier) identifier
                              atIndex: (NSInteger) index
{
    NSToolbarItem *item = [self _itemForItemIdentifier: identifier
                             willBeInsertedIntoToolbar: YES];
    // the delegate knows no such item
    if (item == nil)
        return;
    [self _insertItem: item atIndex: index];

    if ([self autosavesConfiguration])
        [self saveConfiguration];
}

// The delegate is asked for a new item the next time.
- (void) _forgetItemWithIdentifier: (NSString *) identifier {
    [_identifiedItems removeObjectForKey: identifier];
}

- (void) removeItemAtIndex: (NSInteger) index {
    [self _removeItemAtIndex: index];

    if ([self autosavesConfiguration])
        [self saveConfiguration];
}

// Behaviour measured on macOS 26 through the public API: items whose identifier stays are kept, only new ones are
// asked for (as inserted) and announced, the removed ones are announced last (as macOS does in a window), and nil
// raises.
// Test: tests/appkit-toolbar-item-identifiers.m
- (void) setItemIdentifiers: (NSArray *) identifiers {
    if (identifiers == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"NSToolbar item identifiers cannot be nil"];

    NSArray *oldItems = [[_items copy] autorelease];
    NSMutableArray *unused = [NSMutableArray arrayWithArray: _items];
    [_items removeAllObjects];

    for (NSString *identifier in identifiers) {
        NSUInteger i = indexOfItemWithIdentifier(unused, identifier);
        if (i != NSNotFound) {
            [_items addObject: [unused objectAtIndex: i]];
            [unused removeObjectAtIndex: i];
            continue;
        }
        i = indexOfItemWithIdentifier(_items, identifier);
        // macOS drops duplicates only outside a window and raises in one; Darling always drops them.
        if (i != NSNotFound && ![[_items objectAtIndex: i] allowsDuplicatesInToolbar])
            continue;
        NSToolbarItem *item = [self _itemForItemIdentifier: identifier
                                 willBeInsertedIntoToolbar: YES];
        if (item != nil)
            [self _insertItem: item atIndex: [_items count]];
    }

    // Only the views of removed items leave: a kept one may hold the focus.
    for (NSToolbarItem *item in unused) {
        [[item _enclosingView] removeFromSuperview];

        // As on macOS, the delegate is asked again if the item comes back. Items from a nib stay cached: the
        // cache is their only source.
        NSString *identifier = [item itemIdentifier];
        if ([NS_EXTRA(NSToolbar, self)->_delegateItemIdentifiers containsObject: identifier] &&
            indexOfItemWithIdentifier(_items, identifier) == NSNotFound)
            [_identifiedItems removeObjectForKey: identifier];
    }
    // Layout leaves the views it already has where they are, and customizing takes a view's index for its item's.
    NSMutableArray *itemViews = [NSMutableArray array];
    for (NSToolbarItem *item in _items)
        [itemViews addObject: [item _enclosingView]];
    [_view sortSubviewsUsingFunction: compareItemViews context: itemViews];
    [_view layoutViews];

    for (NSToolbarItem *item in unused)
        [self _postDidRemoveItem: item atIndex: [oldItems indexOfObjectIdenticalTo: item]];

    if ([self autosavesConfiguration])
        [self saveConfiguration];
}

- (NSArray *) _defaultToolbarItems {
    return [self _defaultToolbarItemsToBeInserted: NO];
}

- (NSArray *) _defaultToolbarItemsToBeInserted: (BOOL) intoToolbar {
    NSArray *result = nil;

    if ([_delegate
                respondsToSelector: @selector(toolbarDefaultItemIdentifiers:)])
        result = [self _itemsWithIdentifiers:
                               [_delegate toolbarDefaultItemIdentifiers: self]
                   willBeInsertedIntoToolbar: intoToolbar];

    if (result == nil)
        result = _defaultItems;

    return result;
}

- (void) loadDefaultItemsIfNeeded {
    if (_loadDefaultItems) {
        _loadDefaultItems = NO;

        NSArray *items = [self _defaultToolbarItemsToBeInserted: YES];

        while ([_items count])
            [self _removeItemAtIndex: 0];

        for (NSToolbarItem *item in items)
            [self _insertItem: item atIndex: [_items count]];
    }
}

- (void) toolbarChangedAppearance: (NSNotification *) note {
    NSToolbar *toolbar = [note object];

    if (toolbar == self)
        return;

    if (![[toolbar identifier] isEqualToString: _identifier])
        return;

    _sizeMode = [toolbar sizeMode];
    _displayMode = toolbar->_displayMode;

    [_window _toolbarSizeDidChangeFromOldHeight: [self visibleHeight]];
}

- (void) layoutFrameSizeWithWidth: (CGFloat) width {
    [self loadDefaultItemsIfNeeded];
    [_view layoutViewsWithWidth: width setFrame: YES];
}

- (void) _itemViewIntrinsicSizeDidChange: (NSToolbarItem *) item {
    // The layout resizes views, which must not start another layout.
    static BOOL laidOut;
    if (laidOut)
        return;
    laidOut = YES;
    [_view layoutViews];
    [self _itemsChanged];
    laidOut = NO;
}

- (void) itemSizeDidChange {
    [_window _toolbarSizeDidChangeFromOldHeight: [self visibleHeight]];
}

- (void) setDelegate: delegate {
    struct {
        NSString *name;
        SEL selector;
    } notes[] = {
            {NSToolbarWillAddItemNotification, @selector(toolbarWillAddItem:)},
            {NSToolbarDidRemoveItemNotification,
             @selector(toolbarDidRemoveItem:)},
            {nil, NULL}};
    NSInteger i;

    if (_delegate != nil)
        for (i = 0; notes[i].name != nil; i++)
            [[NSNotificationCenter defaultCenter] removeObserver: _delegate
                                                            name: notes[i].name
                                                          object: self];

    _delegate = delegate;

    for (i = 0; notes[i].name != nil; i++)
        if ([_delegate respondsToSelector: notes[i].selector])
            [[NSNotificationCenter defaultCenter] addObserver: _delegate
                                                     selector: notes[i].selector
                                                         name: notes[i].name
                                                       object: self];

    // The delegate is not asked for its items here: a toolbar loads its default items once, when it is
    // attached to a window (or, from a nib, once the nib's connections are made), so the delegate may
    // still be getting its own outlets. Evidence: black-box observation on macOS 10.14.4 and 26.7.3.
    // Test: tests/appkit-toolbar-default-items.m
}

// Called by NSNib once every connection of the nib that contains this toolbar is made, before
// any object of the nib gets -awakeFromNib: the default items are then the delegate's
// (the items the nib marked as default when the delegate does not list any).
- (void) _nibDidConnectObjects {
    if (![_delegate respondsToSelector: @selector(toolbarDefaultItemIdentifiers:)])
        return;

    CGFloat oldHeight = [self visibleHeight];

    // The nib's own default items have not been seen by anyone yet: they are put aside without
    // posting NSToolbarDidRemoveItemNotification.
    for (NSToolbarItem *item in _items)
        [[item _enclosingView] removeFromSuperview];
    [_items removeAllObjects];

    _loadDefaultItems = YES;
    [self loadDefaultItemsIfNeeded];
    [_window _toolbarSizeDidChangeFromOldHeight: oldHeight];
}

- (void) didChangeAppearanceGlobal: (BOOL) global {
    if ([self autosavesConfiguration])
        [self saveConfiguration];

    [_window _toolbarSizeDidChangeFromOldHeight: [self visibleHeight]];
    if (global)
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSToolbarChangeAppearanceNotification
                              object: self];
}

// A hidden toolbar takes no room: its view is hidden (the window leaves it out of its frame and content
// computations), and the window's frame shrinks by its height, keeping the content's size
- (void) setVisible: (BOOL) flag {
    CGFloat oldHeight = [self visibleHeight];
    _visible = flag;
    [_view setHidden: !flag];
    [_window _toolbarSizeDidChangeFromOldHeight: oldHeight];
}

- (void) setSizeMode: (NSToolbarSizeMode) mode {
    _sizeMode = mode;
    [self didChangeAppearanceGlobal: YES];
}

- (void) setDisplayMode: (NSToolbarDisplayMode) mode {
    _displayMode = mode;
    [self didChangeAppearanceGlobal: YES];
}

- (void) setShowsBaselineSeparator: (BOOL) value {
    _showsBaselineSeparator = value;
    [self didChangeAppearanceGlobal: YES];
}

- (void) setConfigurationFromDictionary: (NSDictionary *) dictionary {
    NSToolbarDisplayMode displayMode =
            [[dictionary objectForKey: @"displayMode"] intValue];
    NSToolbarSizeMode sizeMode =
            [[dictionary objectForKey: @"sizeMode"] intValue];
    BOOL visible = [[dictionary objectForKey: @"isVisible"] boolValue];
    BOOL autosavesConfiguration =
            [[dictionary objectForKey: @"autosavesConfiguration"] boolValue];
    NSArray *identifiers = [dictionary objectForKey: @"itemIdentifiers"];

    [self setDisplayMode: displayMode];
    [self setSizeMode: sizeMode];

    _items = [[self _itemsWithIdentifiers: identifiers willBeInsertedIntoToolbar: YES] mutableCopy];

    [self setVisible: visible];
    [self setAutosavesConfiguration: autosavesConfiguration];
}

- (void) setAutosavesConfiguration: (BOOL) flag {
    _autosavesConfiguration = flag;
}

- (void) setAllowsUserCustomization: (BOOL) flag {
    if (!_allowsUserCustomization != !flag && !NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_15_0))
        NS_EXTRA(NSToolbar, self)->_displayModeCustomizationSet = NO;
    _allowsUserCustomization = flag;
}

// The display mode flag is only stored. The documentation says it defaults to YES for apps linked on
// macOS 15 and later.
// QUIRK: for a program built against an older SDK the value follows allowsUserCustomization: that is the
// default, and a change of allowsUserCustomization (not setting the value it already has) replaces a value set
// before. Not documented. Evidence: black-box observation on macOS 26.7.3 of the same program built against an old
// and against the current SDK (tier 2; the property is new in macOS 15, Mac OS X 10.14.4 has none; probes
// toolbar.m and toolbar4.m). Test: appkit-toolbar-extension-and-display-mode-flags.
// Nothing here keeps the user from changing the display mode, because the toolbar has no such control yet.
- (BOOL) allowsDisplayModeCustomization {
    if (NS_EXTRA(NSToolbar, self)->_displayModeCustomizationSet)
        return NS_EXTRA(NSToolbar, self)->_displayModeCustomization;
    if (NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_15_0))
        return YES;
    return [self allowsUserCustomization];
}

- (void) setAllowsDisplayModeCustomization: (BOOL) flag {
    NS_EXTRA(NSToolbar, self)->_displayModeCustomizationSet = YES;
    NS_EXTRA(NSToolbar, self)->_displayModeCustomization = flag;
}

// The flag is only stored: the configuration panel does not offer Action extension items.
- (BOOL) allowsExtensionItems {
    return NS_EXTRA(NSToolbar, self)->_extensionItemsAllowed;
}

- (void) setAllowsExtensionItems: (BOOL) flag {
    NS_EXTRA(NSToolbar, self)->_extensionItemsAllowed = flag;
}

- (BOOL) _wantsToolbarContextMenu {
    if (NS_EXTRA(NSToolbar, self)->_wantsToolbarContextMenuSet)
        return NS_EXTRA(NSToolbar, self)->_wantsToolbarContextMenu;
    return YES;
}

- (void) _setWantsToolbarContextMenu: (BOOL) flag {
    NS_EXTRA(NSToolbar, self)->_wantsToolbarContextMenuSet = YES;
    NS_EXTRA(NSToolbar, self)->_wantsToolbarContextMenu = flag;
}

- (CGFloat) preferredPrincipalItemWidthRatio {
    return NS_EXTRA(NSToolbar, self)->_preferredPrincipalItemWidthRatio;
}

- (void) setPreferredPrincipalItemWidthRatio: (CGFloat) ratio {
    NS_EXTRA(NSToolbar, self)->_preferredPrincipalItemWidthRatio = ratio;
}

// Private and undocumented. GUESS from the name: the least width kept for the window title when it is on one line with
// the toolbar items. The CGFloat type and the default of 0 are guesses too. Only stored: the layout does not use it.
- (CGFloat) minimumInlineWindowTitleWidth {
    return NS_EXTRA(NSToolbar, self)->_minimumInlineWindowTitleWidth;
}

- (void) setMinimumInlineWindowTitleWidth: (CGFloat) width {
    NS_EXTRA(NSToolbar, self)->_minimumInlineWindowTitleWidth = width;
}

- (NSToolbarItemIdentifier) centeredItemIdentifier {
    return NS_EXTRA(NSToolbar, self)->_centeredItemIdentifier;
}

- (void) setCenteredItemIdentifier: (NSToolbarItemIdentifier) identifier {
    identifier = [identifier copy];
    [NS_EXTRA(NSToolbar, self)->_centeredItemIdentifier release];
    NS_EXTRA(NSToolbar, self)->_centeredItemIdentifier = identifier;
    if ([_view window] != nil)
        [_view layoutViews];
}

- (NSSet<NSToolbarItemIdentifier> *) centeredItemIdentifiers {
    NSSet *identifiers = NS_EXTRA(NSToolbar, self)->_centeredItemIdentifiers;
    return identifiers != nil ? identifiers : [NSSet set];
}

- (void) setCenteredItemIdentifiers: (NSSet<NSToolbarItemIdentifier> *) identifiers {
    identifiers = [identifiers copy];
    [NS_EXTRA(NSToolbar, self)->_centeredItemIdentifiers release];
    NS_EXTRA(NSToolbar, self)->_centeredItemIdentifiers = identifiers;
    if ([_view window] != nil)
        [_view layoutViews];
}

- (void) removeItemWithItemIdentifier: (NSToolbarItemIdentifier) identifier {
    if (identifier == nil)
        return;
    for (NSInteger i = (NSInteger)[_items count] - 1; i >= 0; i--) {
        if ([[[_items objectAtIndex: i] itemIdentifier] isEqualToString: identifier]) {
            [self removeItemAtIndex: i];
        }
    }
}

- (void) setSelectedItemIdentifier: (NSString *) identifier {
    identifier = [identifier copy];
    [_selectedItemIdentifier release];
    _selectedItemIdentifier = identifier;
    [_view setNeedsDisplay: YES];
}

- (void) validateVisibleItems {
    NSArray *visibleItems = [self visibleItems];
    NSInteger i, count = [visibleItems count];

    for (i = 0; i < count; i++)
        [[visibleItems objectAtIndex: i] validate];
}

// QUIRK: an explicit -validateVisibleItems validates every visible item, autovalidates or not; only the automatic
// validation after events leaves out the items whose autovalidates is NO. Not documented. Evidence (tier 2, black-box
// probe of the public API on macOS 10.14.4 and 26.7.3): an item with autovalidates NO and an action nobody implements stays
// enabled while the window runs its automatic validation, and is disabled by an explicit -validateVisibleItems.
// Test: appkit-toolbar-custom-view-item-validation.
- (void) _validateAutovalidatingItems {
    NSArray *visibleItems = [self visibleItems];
    NSInteger i, count = [visibleItems count];

    for (i = 0; i < count; i++) {
        NSToolbarItem *item = [visibleItems objectAtIndex: i];
        if ([item autovalidates])
            [item validate];
    }
}

- (BOOL) _isSelectableItemIdentifier: (NSString *) identifier {
    return [_delegate respondsToSelector: @selector(toolbarSelectableItemIdentifiers:)] &&
            [[_delegate toolbarSelectableItemIdentifiers: self] containsObject: identifier];
}

- (void) didSelectToolbarItem: (NSString *) identifier {
    if ([self _isSelectableItemIdentifier: identifier])
        [self setSelectedItemIdentifier: identifier];
}

- (BOOL) customizationPaletteIsRunning {
    return _palette != nil;
}

- (void) sheetDidEnd: (NSWindow *) sheet
          returnCode: (int) returnCode
         contextInfo: (void *) contextInfo
{
    [_palette orderOut: nil];
    [_palette release];
    _palette = nil;
}

- (void) runCustomizationPalette: sender {
    if (_palette != nil || _allowsUserCustomization == NO || _visible == NO)
        return;

    _palette = [[NSToolbarCustomizationPalette toolbarCustomizationPalette]
            retain];
    [_palette setToolbar: self];

    [NSApp beginSheet: _palette
            modalForWindow: _window
             modalDelegate: self
            didEndSelector: @selector(sheetDidEnd:returnCode:contextInfo:)
               contextInfo: NULL];
}

- (void) _setWindow: (NSWindow *) window {
    _window = window;
}

// Private (not in the public documentation or headers). An application subclass of NSToolbar reads the window that the toolbar is in through
// the key-value coding key _logicalWindow while its toolbar creates its items, for instance to give a search field in the toolbar that window
// as its delegate. Without the key the lookup raised NSUnknownKeyException. GUESS (the name is what applications ask for; not confirmed on a
// Mac): the logical window is the window the toolbar was set on, and nil for a toolbar that is in no window.
- (NSWindow *) _logicalWindow {
    return _window;
}

- (NSWindow *) _window {
    return _window;
}

- (NSWindow *) _containingWindow {
    return _window;
}

- (BOOL) _fullScreenAutohidingEnabled {
    return NS_EXTRA(NSToolbar, self)->_fullScreenAutohidingEnabled;
}

- (void) _setFullScreenAutohidingEnabled: (BOOL) enabled {
    NS_EXTRA(NSToolbar, self)->_fullScreenAutohidingEnabled = enabled;
}

- (void) _disableFullScreenAutohiding {
    [self _setFullScreenAutohidingEnabled: NO];
}

- (void) _enableFullScreenAutohiding {
    [self _setFullScreenAutohidingEnabled: YES];
}

- (NSArray *) _allowedToolbarItems {
    NSArray *result = nil;

    if ([_delegate
                respondsToSelector: @selector(toolbarAllowedItemIdentifiers:)])
        result = [self _itemsWithIdentifiers:
                               [_delegate toolbarAllowedItemIdentifiers: self]];

    if (result == nil)
        result = _allowedItems;

    return result;
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        NSUnimplementedMethod();
    else {
        _identifier =
                [[coder decodeObjectForKey: @"NSToolbarIdentifier"] retain];
        [self setDelegate: [coder decodeObjectForKey: @"NSToolbarDelegate"]];
        _items = [[coder decodeObjectForKey: @"NSToolbarIBDefaultItems"]
                mutableCopy];
        _selectedItemIdentifier = nil;
        _allowedItems =
                [[coder decodeObjectForKey: @"NSToolbarIBAllowedItems"] retain];
        _defaultItems =
                [[coder decodeObjectForKey: @"NSToolbarIBDefaultItems"] retain];
        _selectableItems = [[coder
                decodeObjectForKey: @"NSToolbarIBSelectableItems"] retain];
        _identifiedItems = [[coder
                decodeObjectForKey: @"NSToolbarIBIdentifiedItems"] mutableCopy];
        [[_identifiedItems allValues]
                makeObjectsPerformSelector: @selector(_setToolbar:)
                                withObject: self];
        _window = nil;
        _view = [[NSToolbarView alloc] init];
        [_view setToolbar: self];
        _palette = nil;
        _sizeMode = [coder decodeIntForKey: @"NSToolbarSizeMode"];
        _displayMode = [coder decodeIntForKey: @"NSToolbarDisplayMode"];
        _autosavesConfiguration =
                [coder decodeBoolForKey: @"NSToolbarAutosavesConfiguration"];
        _visible = YES;
        _allowsUserCustomization =
                [coder decodeBoolForKey: @"NSToolbarAllowsUserCustomization"];
        _isLoadingConfiguration = NO;
        _loadDefaultItems = NO;
        [[NSNotificationCenter defaultCenter]
                addObserver: self
                   selector: @selector(toolbarChangedAppearance:)
                       name: NSToolbarChangeAppearanceNotification
                     object: nil];
        /*
         NSToolbarPrefersToBeShown = 1;
         NSToolbarShowsBaselineSeparator = 1;
         */
    }
    return self;
}

- (void) postAwakeFromNib {
    // this causes animation, display, frame changes, do post in initWithCoder:
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSToolbarChangeAppearanceNotification
                          object: self];
}

+ (BOOL) _shouldIgnoreItemIdentifier: (NSString *) identifier {
    NSLog(@"STUB: %s", __PRETTY_FUNCTION__);
    return NO;
}

- (NSView *) fullScreenAccessoryView {
    return objc_getAssociatedObject(self, @selector(fullScreenAccessoryView));
}

- (void) setFullScreenAccessoryView: (NSView *) value {
    objc_setAssociatedObject(self, @selector(fullScreenAccessoryView), value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (CGFloat) fullScreenAccessoryViewMinHeight {
    return [objc_getAssociatedObject(self, @selector(fullScreenAccessoryViewMinHeight)) doubleValue];
}

- (void) setFullScreenAccessoryViewMinHeight: (CGFloat) value {
    objc_setAssociatedObject(self, @selector(fullScreenAccessoryViewMinHeight),
            [NSNumber numberWithDouble: value], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (CGFloat) fullScreenAccessoryViewMaxHeight {
    return [objc_getAssociatedObject(self, @selector(fullScreenAccessoryViewMaxHeight)) doubleValue];
}

- (void) setFullScreenAccessoryViewMaxHeight: (CGFloat) value {
    objc_setAssociatedObject(self, @selector(fullScreenAccessoryViewMaxHeight),
            [NSNumber numberWithDouble: value], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

@implementation NSToolbar (NSToolbarCustomization)

- (Class) toolbarItemClass {
    return [NSToolbarItem class];
}

@end
