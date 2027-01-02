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
#import <AppKit/DarlingLayout.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSDocument.h>
#import <AppKit/NSFontManager.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSItemBadge.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSSegmentedControl.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSToolbar.h>
#import <AppKit/NSToolbarItem.h>
#import <AppKit/NSToolbarItemView.h>
#import <AppKit/NSToolbarView.h>
#import "../NSImage+TemplateDrawing.h"
#import <Foundation/NSSet.h>

const NSToolbarItemIdentifier NSToolbarCustomizeToolbarItemIdentifier =
        @"NSToolbarCustomizeToolbarItem";
const NSToolbarItemIdentifier NSToolbarFlexibleSpaceItemIdentifier =
        @"NSToolbarFlexibleSpaceItem";
const NSToolbarItemIdentifier NSToolbarPrintItemIdentifier =
        @"NSToolbarPrintItem";
const NSToolbarItemIdentifier NSToolbarSeparatorItemIdentifier =
        @"NSToolbarSeparatorItem";
const NSToolbarItemIdentifier NSToolbarShowColorsItemIdentifier =
        @"NSToolbarShowColorsItem";
const NSToolbarItemIdentifier NSToolbarShowFontsItemIdentifier =
        @"NSToolbarShowFontsItem";
const NSToolbarItemIdentifier NSToolbarSpaceItemIdentifier =
        @"NSToolbarSpaceItem";
NSToolbarItemIdentifier NSToolbarToggleSidebarItemIdentifier =
        @"NSToolbarToggleSidebarItem";
NSToolbarItemIdentifier NSToolbarSidebarTrackingSeparatorItemIdentifier =
        @"NSToolbarSidebarTrackingSeparatorItemIdentifier";
NSToolbarItemIdentifier NSToolbarWritingToolsItemIdentifier =
        @"NSToolbarWritingToolsItem";

// Values observed on macOS 26.1 (black-box probe of the public constants).
NSToolbarItemIdentifier NSToolbarInspectorTrackingSeparatorItemIdentifier =
        @"NSToolbarInspectorTrackingSeparatorItemIdentifier";
NSToolbarItemIdentifier NSToolbarToggleInspectorItemIdentifier =
        @"NSToolbarToggleInspectorItem";

extern NSSize _NSToolbarSizeRegular;
extern NSSize _NSToolbarSizeSmall;
extern NSSize _NSToolbarIconSizeRegular;
extern NSSize _NSToolbarIconSizeSmall;

@interface NSToolbar (private)
- (NSView *) _view;
- (void) itemSizeDidChange;
- (void) _itemViewIntrinsicSizeDidChange: (NSToolbarItem *) item;
- (NSDictionary *) _labelAttributes;
- (NSDictionary *) _labelAttributesForSizeMode: (NSToolbarSizeMode) sizeMode;
@end

@implementation NSToolbarItem

extern NSSize _NSToolbarIconSizeRegular;
extern NSSize _NSToolbarIconSizeSmall;

- (void) _configureAsStandardItemIfNeeded {
    if ([NS_EXTRA(NSToolbarItem, self)->_itemIdentifier isEqualToString: NSToolbarSeparatorItemIdentifier]) {
        NSSize size;

        [self setLabel: @""];
        [self setPaletteLabel: NSLocalizedStringFromTableInBundle(
                                       @"Separator", nil,
                                       [NSBundle
                                               bundleForClass: [NSToolbarItem
                                                                       class]],
                                       @"Describes a toolbar separator item")];
        [self setEnabled: NO];

        size = [self minSize];
        size.width = floor(size.width / 2);
        [self setMinSize: size];
        size = [self maxSize];
        size.width = floor(size.width / 2);
        [self setMaxSize: size];

    } else if ([NS_EXTRA(NSToolbarItem, self)->_itemIdentifier
                       isEqualToString: NSToolbarSpaceItemIdentifier]) {
        NSSize size;

        [self setLabel: @""];
        [self setPaletteLabel: NSLocalizedStringFromTableInBundle(
                                       @"Space", nil,
                                       [NSBundle
                                               bundleForClass: [NSToolbarItem
                                                                       class]],
                                       @"Describes a toolbar space item")];
        [self setEnabled: NO];

        size = [self minSize];
        size.width /= 2;
        [self setMinSize: size];
        size = [self maxSize];
        size.width /= 2;
        [self setMaxSize: size];

    } else if ([NS_EXTRA(NSToolbarItem, self)->_itemIdentifier
                       isEqualToString: NSToolbarFlexibleSpaceItemIdentifier]) {
        NSSize size;

        [self setLabel: @""];
        [self setPaletteLabel:
                        NSLocalizedStringFromTableInBundle(
                                @"Flexible Space", nil,
                                [NSBundle
                                        bundleForClass: [NSToolbarItem class]],
                                @"Describes a toolbar flexible space item")];
        [self setEnabled: NO];

        size = [self minSize];
        size.width /= 2;
        [self setMinSize: size];
        [self setMaxSize: NSMakeSize(-1, [self maxSize].height)];

    } else if ([NS_EXTRA(NSToolbarItem, self)->_itemIdentifier
                       isEqualToString: NSToolbarShowColorsItemIdentifier]) {
        [self setLabel: NSLocalizedStringFromTableInBundle(
                                @"Colors", nil,
                                [NSBundle
                                        bundleForClass: [NSToolbarItem class]],
                                @"Reveals a color picker")];
        [self setPaletteLabel: NSLocalizedStringFromTableInBundle(
                                       @"Show Colors", nil,
                                       [NSBundle
                                               bundleForClass: [NSToolbarItem
                                                                       class]],
                                       @"Reveals a color picker")];
        [self setTarget: [NSApplication sharedApplication]];
        [self setAction: @selector(orderFrontColorPanel:)];
        [self setImage: [NSImage
                                imageNamed: NSToolbarShowColorsItemIdentifier]];
        [self setToolTip: NSLocalizedStringFromTableInBundle(
                                  @"Show the Colors panel.", nil,
                                  [NSBundle bundleForClass: [NSToolbarItem
                                                                    class]],
                                  @"Reveals a color picker")];
    } else if ([NS_EXTRA(NSToolbarItem, self)->_itemIdentifier
                       isEqualToString: NSToolbarShowFontsItemIdentifier]) {
        [self setLabel: NSLocalizedStringFromTableInBundle(
                                @"Fonts", nil,
                                [NSBundle
                                        bundleForClass: [NSToolbarItem class]],
                                @"Reveals a font picker")];
        [self setPaletteLabel: NSLocalizedStringFromTableInBundle(
                                       @"Show Fonts", nil,
                                       [NSBundle
                                               bundleForClass: [NSToolbarItem
                                                                       class]],
                                       @"Reveals a font picker")];
        [self setTarget: [NSFontManager sharedFontManager]];
        [self setAction: @selector(orderFrontFontPanel:)];
        [self setImage: [NSImage imageNamed: NSToolbarShowFontsItemIdentifier]];
        [self setToolTip: NSLocalizedStringFromTableInBundle(
                                  @"Show the Fonts panel.", nil,
                                  [NSBundle bundleForClass: [NSToolbarItem
                                                                    class]],
                                  @"Reveals a font picker")];
    } else if ([NS_EXTRA(NSToolbarItem, self)->_itemIdentifier
                       isEqualToString:
                               NSToolbarCustomizeToolbarItemIdentifier]) {
        [self setLabel: NSLocalizedStringFromTableInBundle(
                                @"Customize", nil,
                                [NSBundle
                                        bundleForClass: [NSToolbarItem class]],
                                @"Reveals a toolbar customization dialog")];
        [self setPaletteLabel:
                        NSLocalizedStringFromTableInBundle(
                                @"Customize", nil,
                                [NSBundle
                                        bundleForClass: [NSToolbarItem class]],
                                @"Reveals a toolbar customization dialog")];
        [self setTarget: nil];
        [self setAction: @selector(runToolbarCustomizationPalette:)];
        [self setImage: [NSImage
                                imageNamed:
                                        NSToolbarCustomizeToolbarItemIdentifier]];
        [self setToolTip: NSLocalizedStringFromTableInBundle(
                                  @"Customize this toolbar.", nil,
                                  [NSBundle bundleForClass: [NSToolbarItem
                                                                    class]],
                                  @"Reveals a toolbar customization dialog")];
    } else if ([NS_EXTRA(NSToolbarItem, self)->_itemIdentifier
                       isEqualToString: NSToolbarPrintItemIdentifier]) {
        [self setLabel: NSLocalizedStringFromTableInBundle(
                                @"Print", nil,
                                [NSBundle
                                        bundleForClass: [NSToolbarItem class]],
                                @"")];
        [self setPaletteLabel: NSLocalizedStringFromTableInBundle(
                                       @"Print Document", nil,
                                       [NSBundle
                                               bundleForClass: [NSToolbarItem
                                                                       class]],
                                       @"")];
        [self setTarget: nil];
        [self setAction: @selector(printDocument:)];
        [self setImage: [NSImage imageNamed: NSToolbarPrintItemIdentifier]];
        [self setToolTip: NSLocalizedStringFromTableInBundle(
                                  @"Print this document.", nil,
                                  [NSBundle bundleForClass: [NSToolbarItem
                                                                    class]],
                                  @"")];
    }
}

- (instancetype) initWithItemIdentifier: (NSToolbarItemIdentifier) identifier {
    NS_EXTRA(NSToolbarItem, self)->_itemIdentifier = [identifier retain];
    NS_EXTRA(NSToolbarItem, self)->_toolbar = nil;
    NS_EXTRA(NSToolbarItem, self)->_enclosingView = [[NSToolbarItemView alloc] init];
    [NS_EXTRA(NSToolbarItem, self)->_enclosingView setToolbarItem: self];
    NS_EXTRA(NSToolbarItem, self)->_image = nil;
    NS_EXTRA(NSToolbarItem, self)->_label = @"";
    NS_EXTRA(NSToolbarItem, self)->_paletteLabel = @"";
    NS_EXTRA(NSToolbarItem, self)->_target = nil;
    NS_EXTRA(NSToolbarItem, self)->_action = NULL;
    NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation = nil;
    NS_EXTRA(NSToolbarItem, self)->_view = nil;
    NS_EXTRA(NSToolbarItem, self)->_minSize = NSZeroSize;
    NS_EXTRA(NSToolbarItem, self)->_maxSize = NSZeroSize;
    NS_EXTRA(NSToolbarItem, self)->_visibilityPriority = NSToolbarItemVisibilityPriorityStandard;
    NS_EXTRA(NSToolbarItem, self)->_autovalidates = YES;
    NS_EXTRA(NSToolbarItem, self)->_isEnabled = YES;
    NS_EXTRA(NSToolbarItem, self)->_badge = nil;
    [self _configureAsStandardItemIfNeeded];

    return self;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSToolbarItem, self)) {
        [NS_EXTRA(NSToolbarItem, self)->_itemIdentifier release];
        NS_EXTRA(NSToolbarItem, self)->_toolbar = nil;
        [NS_EXTRA(NSToolbarItem, self)->_enclosingView setToolbarItem: nil];
        [NS_EXTRA(NSToolbarItem, self)->_enclosingView release];
        [NS_EXTRA(NSToolbarItem, self)->_toolTip release];
        [NS_EXTRA(NSToolbarItem, self)->_image release];
        [NS_EXTRA(NSToolbarItem, self)->_label release];
        [NS_EXTRA(NSToolbarItem, self)->_paletteLabel release];
        [NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation release];
        [NS_EXTRA(NSToolbarItem, self)->_view release];
        [NS_EXTRA(NSToolbarItem, self)->_badge release];
        [NS_EXTRA(NSToolbarItem, self)->_title release];
        [NS_EXTRA(NSToolbarItem, self)->_possibleLabels release];
        [NS_EXTRA(NSToolbarItem, self)->_backgroundTintColor release];
    }
    NS_EXTRA_FREE(NSToolbarItem, self);
    [super dealloc];
}

// NSView does not adopt NSCopying, so a view is duplicated through keyed
// archiving, which is what its coding support is for.
static NSView *copyToolbarItemView(NSView *view) {
    if (view == nil)
        return nil;
    if ([view conformsToProtocol: @protocol(NSCopying)])
        return [view copy];
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: view];
    return [[NSKeyedUnarchiver unarchiveObjectWithData: data] retain];
}

- copyWithZone: (NSZone *) zone {
    NSToolbarItem *copy = NSCopyObject(self, 0, zone);
    NS_EXTRA_COPY(NSToolbarItem, copy, self);

    NS_EXTRA(NSToolbarItem, copy)->_itemIdentifier = [NS_EXTRA(NSToolbarItem, self)->_itemIdentifier copy];
    NS_EXTRA(NSToolbarItem, copy)->_toolbar = nil;
    NS_EXTRA(NSToolbarItem, copy)->_toolTip = [NS_EXTRA(NSToolbarItem, self)->_toolTip copy];
    NS_EXTRA(NSToolbarItem, copy)->_image = [NS_EXTRA(NSToolbarItem, self)->_image copy];
    NS_EXTRA(NSToolbarItem, copy)->_label = [NS_EXTRA(NSToolbarItem, self)->_label copy];
    NS_EXTRA(NSToolbarItem, copy)->_paletteLabel = [NS_EXTRA(NSToolbarItem, self)->_paletteLabel copy];
    NS_EXTRA(NSToolbarItem, copy)->_menuFormRepresentation = [NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation copy];
    NS_EXTRA(NSToolbarItem, copy)->_view = copyToolbarItemView(NS_EXTRA(NSToolbarItem, self)->_view);
    NS_EXTRA(NSToolbarItem, copy)->_enclosingView = [[NSToolbarItemView alloc]
            initWithFrame: [NS_EXTRA(NSToolbarItem, self)->_enclosingView frame]];
    [NS_EXTRA(NSToolbarItem, copy)->_enclosingView setToolbarItem: copy];
    [NS_EXTRA(NSToolbarItem, copy)->_enclosingView setSubview: NS_EXTRA(NSToolbarItem, copy)->_view];
    [NS_EXTRA(NSToolbarItem, copy)->_enclosingView setHidden: NS_EXTRA(NSToolbarItem, copy)->_hidden];
    NS_EXTRA(NSToolbarItem, copy)->_badge = [NS_EXTRA(NSToolbarItem, self)->_badge retain];
    NS_EXTRA(NSToolbarItem, copy)->_title = [NS_EXTRA(NSToolbarItem, self)->_title copy];
    NS_EXTRA(NSToolbarItem, copy)->_possibleLabels = [NS_EXTRA(NSToolbarItem, self)->_possibleLabels copy];
    NS_EXTRA(NSToolbarItem, copy)->_backgroundTintColor = [NS_EXTRA(NSToolbarItem, self)->_backgroundTintColor copy];

    return copy;
}

- (NSView *) _enclosingView {
    return NS_EXTRA(NSToolbarItem, self)->_enclosingView;
}

- (void) _setToolbar: (NSToolbar *) toolbar {
    NS_EXTRA(NSToolbarItem, self)->_toolbar = toolbar;
}

- (NSToolbarItemIdentifier) itemIdentifier {
    return NS_EXTRA(NSToolbarItem, self)->_itemIdentifier;
}

- (NSToolbar *) toolbar {
    return NS_EXTRA(NSToolbarItem, self)->_toolbar;
}

- (NSString *) label {
    return NS_EXTRA(NSToolbarItem, self)->_label;
}

- (NSString *) paletteLabel {
    return NS_EXTRA(NSToolbarItem, self)->_paletteLabel;
}

// By default, this method returns a singleton menu item with item label as the
// title.  For standard items, the target, action is set.
- (NSMenuItem *) menuFormRepresentation {
    // FIX should update standard item for action/target/label changes?
    if (NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation == nil && [self label] != nil) {
        NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation =
                [[NSMenuItem alloc] initWithTitle: [self label]
                                           action: [self action]
                                    keyEquivalent: @""];
        [NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation setImage: [self image]];
        [NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation setTarget: [self target]];
        [NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation setRepresentedObject: self];
    }

    return NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation;
}

// A private selector sent to toolbar items. Observed on macOS 26.7.3: an item created with an identifier answers nil until a view
// is set, then that view.
- (NSView *) _view {
    return NS_EXTRA(NSToolbarItem, self)->_view;
}

- (NSView *) view {
    return NS_EXTRA(NSToolbarItem, self)->_view;
}

// The view the toolbar shows, sizes and lays out for the item: the item's view. A subclass that draws its own view
// without exposing it as -view (NSToolbarItemGroup) answers that one and calls -_contentViewDidChange when it changes.
- (NSView *) _contentView {
    return NS_EXTRA(NSToolbarItem, self)->_view;
}

- (void) _contentViewDidChange {
    [NS_EXTRA(NSToolbarItem, self)->_enclosingView setSubview: [self _contentView]];
    [NS_EXTRA(NSToolbarItem, self)->_toolbar _itemViewIntrinsicSizeDidChange: self];
    [self _didChange];
}

// The size of an item whose view brings its own: the view's intrinsic content size, or in a dimension without
// one the size its constraints fit it to, or else its frame. Black-box observation on macOS 26.7.3: a view sized
// by width and height constraints gets that size whether or not it translates its autoresizing mask (also with an
// empty frame); a view that translates its mask, has a 200 x 30 frame and a subview that fits it to 50 x 10 gets
// 50 x 10; a view without constraints gets its frame (tests/appkit-toolbar-item-view-constraint-size.m,
// tests/appkit-toolbar-item-view-sizes.m).
- (BOOL) _sizeFollowsView {
    return [self _contentView] != nil && !NS_EXTRA(NSToolbarItem, self)->_hasExplicitSizes;
}

- (NSSize) _viewSizeAllowingWidthExpansion: (BOOL) allowExpansion {
    NSView *view = [self _contentView];
    NSSize size = [view intrinsicContentSize];
    NSSize frameSize = [view frame].size;
    BOOL fitWidth = size.width == NSViewNoIntrinsicMetric;
    BOOL fitHeight = size.height == NSViewNoIntrinsicMetric;
    NSSize fitting = fitWidth || fitHeight ? [view fittingSize] : NSZeroSize;
    if (fitWidth) {
        if (allowExpansion && fitting.width > 0) {
            NSSize maxFitting = DarlingLayoutMaxFittingSize(view);
            size.width = MAX(fitting.width, maxFitting.width);
        } else {
            size.width = fitting.width > 0 ? fitting.width : frameSize.width;
        }
    }
    if (fitHeight)
        size.height = fitting.height > 0 ? fitting.height : frameSize.height;
    return size;
}

- (NSSize) _viewSize {
    return [self _viewSizeAllowingWidthExpansion: NO];
}

- (NSSize) minSize {
    if ([self _sizeFollowsView])
        return [self _viewSizeAllowingWidthExpansion: NO];
    return NS_EXTRA(NSToolbarItem, self)->_minSize;
}

- (NSSize) maxSize {
    if ([self _sizeFollowsView])
        return [self _viewSizeAllowingWidthExpansion: YES];
    return NS_EXTRA(NSToolbarItem, self)->_maxSize;
}

- (NSInteger) visibilityPriority {
    return NS_EXTRA(NSToolbarItem, self)->_visibilityPriority;
}

- (BOOL) autovalidates {
    return NS_EXTRA(NSToolbarItem, self)->_autovalidates;
}

- (BOOL) allowsDuplicatesInToolbar {
    NSString *identifier = NS_EXTRA(NSToolbarItem, self)->_itemIdentifier;
    return [identifier isEqualToString: NSToolbarSpaceItemIdentifier] ||
           [identifier isEqualToString: NSToolbarFlexibleSpaceItemIdentifier] ||
           [identifier isEqualToString: NSToolbarSeparatorItemIdentifier];
}

- (void) _didChange {
    // Changing a toolbar item doesn't change the height of the toolbar - so
    // this call is not helping
    // [_toolbar itemSizeDidChange];

    [NS_EXTRA(NSToolbarItem, self)->_enclosingView setNeedsDisplay: YES];
}

- (void) setLabel: (NSString *) label {
    // does not forward to view
    NSString *oldLabel = NS_EXTRA(NSToolbarItem, self)->_label;
    BOOL changed = (label != oldLabel) && ![label isEqualToString: oldLabel];
    label = [label copy];
    [oldLabel release];
    NS_EXTRA(NSToolbarItem, self)->_label = label;
    if (changed && !NS_EXTRA(NSToolbarItem, self)->_hidden &&
        NS_EXTRA(NSToolbarItem, self)->_toolbar != nil &&
        [NS_EXTRA(NSToolbarItem, self)->_toolbar displayMode] != NSToolbarDisplayModeIconOnly) {
        [NS_EXTRA(NSToolbarItem, self)->_toolbar _itemViewIntrinsicSizeDidChange: self];
    }
    [self _didChange];
}

- (void) setPaletteLabel: (NSString *) label {
    // does not forward to view
    [NS_EXTRA(NSToolbarItem, self)->_paletteLabel release];
    NS_EXTRA(NSToolbarItem, self)->_paletteLabel = [label retain];
    [self _didChange];
}

- (void) setMenuFormRepresentation: (NSMenuItem *) menuItem {
    // does not forward to view
    menuItem = [menuItem retain];
    [NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation release];
    NS_EXTRA(NSToolbarItem, self)->_menuFormRepresentation = menuItem;
}

- (void) setView: (NSView *) view {
    view = [view retain];
    [NS_EXTRA(NSToolbarItem, self)->_view release];
    NS_EXTRA(NSToolbarItem, self)->_view = view;
    [self _contentViewDidChange];
}

- (void) setMinSize: (NSSize) size {
    NSSize oldSize = NS_EXTRA(NSToolbarItem, self)->_minSize;
    BOOL hadExplicit = NS_EXTRA(NSToolbarItem, self)->_hasExplicitSizes;
    NS_EXTRA(NSToolbarItem, self)->_minSize = size;
    NS_EXTRA(NSToolbarItem, self)->_hasExplicitSizes = YES;
    if ((!hadExplicit || !NSEqualSizes(oldSize, size)) &&
        !NS_EXTRA(NSToolbarItem, self)->_hidden &&
        NS_EXTRA(NSToolbarItem, self)->_toolbar != nil) {
        [NS_EXTRA(NSToolbarItem, self)->_toolbar _itemViewIntrinsicSizeDidChange: self];
    }
    [self _didChange];
}

- (void) setMaxSize: (NSSize) size {
    NSSize oldSize = NS_EXTRA(NSToolbarItem, self)->_maxSize;
    BOOL hadExplicit = NS_EXTRA(NSToolbarItem, self)->_hasExplicitSizes;
    NS_EXTRA(NSToolbarItem, self)->_maxSize = size;
    NS_EXTRA(NSToolbarItem, self)->_hasExplicitSizes = YES;
    if ((!hadExplicit || !NSEqualSizes(oldSize, size)) &&
        !NS_EXTRA(NSToolbarItem, self)->_hidden &&
        NS_EXTRA(NSToolbarItem, self)->_toolbar != nil) {
        [NS_EXTRA(NSToolbarItem, self)->_toolbar _itemViewIntrinsicSizeDidChange: self];
    }
    [self _didChange];
}

- (void) setVisibilityPriority: (NSInteger) value {
    NSInteger oldValue = NS_EXTRA(NSToolbarItem, self)->_visibilityPriority;
    NS_EXTRA(NSToolbarItem, self)->_visibilityPriority = value;
    if (oldValue != value &&
        !NS_EXTRA(NSToolbarItem, self)->_hidden &&
        NS_EXTRA(NSToolbarItem, self)->_toolbar != nil) {
        [NS_EXTRA(NSToolbarItem, self)->_toolbar _itemViewIntrinsicSizeDidChange: self];
    }
    [self _didChange];
}

- (void) setAutovalidates: (BOOL) value {
    NS_EXTRA(NSToolbarItem, self)->_autovalidates = value;
}

// The drawing of the item itself is unchanged, so the flag is stored and, as the documentation says,
// handed to the item's view when that has a -setBordered:. A view set later is not given the value
// (observed on macOS 26.7.3, probe toolbar.m), and while the item has a view that answers -isBordered the
// getter answers the view's value, not the stored one (same observation).
- (BOOL) isBordered {
    id view = NS_EXTRA(NSToolbarItem, self)->_view;

    if ([view respondsToSelector: @selector(isBordered)])
        return [view isBordered];
    return NS_EXTRA(NSToolbarItem, self)->_bordered;
}

// The view is told only when the stored value changes (a bordered button in a new item stays bordered when the
// item is set to the default NO); observed on macOS 26.7.3, probes toolbar.m and the PR's test.
- (void) setBordered: (BOOL) flag {
    BOOL changed = !NS_EXTRA(NSToolbarItem, self)->_bordered != !flag;

    NS_EXTRA(NSToolbarItem, self)->_bordered = flag;
    if (changed && [NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(setBordered:)])
        [(id) NS_EXTRA(NSToolbarItem, self)->_view setBordered: flag];
}

/* The understanding is that NSToolbarItem only forwards
 * enabled/tag/action/target/image setters and getters to the publicly settable
 * view. The rest are managed internally.
 */

- (NSImage *) image {
    if ([NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(image)])
        return [(id) NS_EXTRA(NSToolbarItem, self)->_view image];

    return NS_EXTRA(NSToolbarItem, self)->_image;
}

- target {
    if ([NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(target)])
        return [(id) NS_EXTRA(NSToolbarItem, self)->_view target];

    return NS_EXTRA(NSToolbarItem, self)->_target;
}

- (SEL) action {
    if ([NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(action)])
        return [(id) NS_EXTRA(NSToolbarItem, self)->_view action];

    return NS_EXTRA(NSToolbarItem, self)->_action;
}

- (NSInteger) tag {
    if ([NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(tag)])
        return [(id) NS_EXTRA(NSToolbarItem, self)->_view tag];

    return NS_EXTRA(NSToolbarItem, self)->_tag;
}

- (BOOL) isEnabled {
    if ([NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(isEnabled)])
        return [(id) NS_EXTRA(NSToolbarItem, self)->_view isEnabled];

    return NS_EXTRA(NSToolbarItem, self)->_isEnabled;
}

- (NSString *) toolTip {
    return NS_EXTRA(NSToolbarItem, self)->_toolTip;
}

- (NSItemBadge *) badge {
    return NS_EXTRA(NSToolbarItem, self)->_badge;
}

- (void) setBadge: (NSItemBadge *) badge
{
    badge = [badge copy];
    [NS_EXTRA(NSToolbarItem, self)->_badge release];
    NS_EXTRA(NSToolbarItem, self)->_badge = badge;
}

- (void) setImage: (NSImage *) image {
    image = [image retain];
    [NS_EXTRA(NSToolbarItem, self)->_image release];
    NS_EXTRA(NSToolbarItem, self)->_image = image;

    if ([NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(setImage:)]) {
        [(id) NS_EXTRA(NSToolbarItem, self)->_view setImage: image];
    }
    [self _didChange];
}

- (void) setTarget: target {
    NS_EXTRA(NSToolbarItem, self)->_target = target;

    if ([NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(setTarget:)])
        [(id) NS_EXTRA(NSToolbarItem, self)->_view setTarget: target];
}

- (void) setAction: (SEL) action {
    NS_EXTRA(NSToolbarItem, self)->_action = action;

    if ([NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(setAction:)])
        [(id) NS_EXTRA(NSToolbarItem, self)->_view setAction: action];
}

- (void) setTag: (NSInteger) tag {
    NS_EXTRA(NSToolbarItem, self)->_tag = tag;
    if ([NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(setTag:)])
        [(id) NS_EXTRA(NSToolbarItem, self)->_view setTag: tag];
}

- (void) setEnabled: (BOOL) enabled {
    NS_EXTRA(NSToolbarItem, self)->_isEnabled = enabled;
    if ([NS_EXTRA(NSToolbarItem, self)->_view respondsToSelector: @selector(setEnabled:)])
        [(id) NS_EXTRA(NSToolbarItem, self)->_view setEnabled: enabled];
    [self _didChange];
}

- (void) setToolTip: (NSString *) tip {
    tip = [tip copy];
    [NS_EXTRA(NSToolbarItem, self)->_toolTip release];
    NS_EXTRA(NSToolbarItem, self)->_toolTip = tip;
}

- (void) validate {
    BOOL enabled = NO;

    // Views can be arbitrarily complex - so let's not try to figure out
    // what they want. Apple docs say validating an item with a custom view is
    // the job of a subclass overriding this method. The view's own action and
    // target (-action and -target forward to it) don't make the item validated
    // by the responder chain either.
    if ([self view] != nil)
        return;

    id target = [NSApp targetForAction: [self action]
                                    to: [self target]
                                  from: nil];

    if ([self action] == nil && [self _contentView] != nil) {
        // A group shown as its own control, with no action of its own, has nothing to validate against.
        enabled = YES;
    } else if ((target == nil) || ![target respondsToSelector: [self action]]) {
        enabled = NO;
    } else if ([target respondsToSelector: @selector(validateToolbarItem:)]) {
        enabled = [target validateToolbarItem: self];
    } else if ([target respondsToSelector: @selector
                       (validateUserInterfaceItem:)]) { // New validation scheme
        enabled = [target validateUserInterfaceItem: self];
    } else {
        enabled = YES;
    }
    if (enabled != [self isEnabled]) {
        [self setEnabled: enabled];
    }
}

// The room the label needs: as wide as the widest of the label and the possible labels.
- (NSSize) _labelSizeForSizeMode: (NSToolbarSizeMode) sizeMode {
    NSDictionary *attributes = [NS_EXTRA(NSToolbarItem, self)->_toolbar _labelAttributesForSizeMode: sizeMode];
    NSSize size = [NS_EXTRA(NSToolbarItem, self)->_label sizeWithAttributes: attributes];

    for (NSString *label in NS_EXTRA(NSToolbarItem, self)->_possibleLabels)
        size.width = MAX(size.width, [label sizeWithAttributes: attributes].width);
    return size;
}

- (NSSize) _labelSize {
    switch ([NS_EXTRA(NSToolbarItem, self)->_toolbar displayMode]) {
    case NSToolbarDisplayModeIconOnly:
        return NSZeroSize;

    case NSToolbarDisplayModeLabelOnly:
    case NSToolbarDisplayModeIconAndLabel:
    case NSToolbarDisplayModeDefault:
    default:
        return [self _labelSizeForSizeMode: [NS_EXTRA(NSToolbarItem, self)->_toolbar sizeMode]];
    }
}

// The item keeps the height a label would need, so a later label fits; until then its content is centred in it.
- (BOOL) _hasNoLabelToShow {
    NSToolbarDisplayMode mode = [NS_EXTRA(NSToolbarItem, self)->_toolbar displayMode];

    return mode != NSToolbarDisplayModeIconOnly && mode != NSToolbarDisplayModeLabelOnly &&
           [self _labelSize].width == 0;
}

- (NSSize) sizeForSizeMode: (NSToolbarSizeMode) sizeMode
               displayMode: (NSToolbarDisplayMode) displayMode
                   minSize: (NSSize) minSize
                   maxSize: (NSSize) maxSize
{
    NSSize result;

    switch (sizeMode) {
    case NSToolbarSizeModeSmall:
        result = _NSToolbarSizeSmall;
        break;

    case NSToolbarSizeModeRegular:
    case NSToolbarSizeModeDefault:
    default:
        result = _NSToolbarSizeRegular;
        break;
    }

    if (minSize.width > 0 && result.width < minSize.width)
        result.width = minSize.width;
    if (minSize.height > 0 && result.height < minSize.height)
        result.height = minSize.height;
    if (maxSize.width > 0 && result.width > maxSize.width)
        result.width = maxSize.width;
    if (maxSize.height > 0 && result.height > maxSize.height)
        result.height = maxSize.height;

    NSSize labelSize = [self _labelSizeForSizeMode: sizeMode];
    labelSize.width += 8; // label margins

    CGFloat labelHeight = labelSize.height > 0 ? labelSize.height + 4 : 0;

    switch (displayMode) {
    case NSToolbarDisplayModeIconOnly:
        break;

    case NSToolbarDisplayModeLabelOnly:
        result.height = labelHeight;
        if (result.width < labelSize.width)
            result.width = labelSize.width;
        break;

    case NSToolbarDisplayModeIconAndLabel:
    case NSToolbarDisplayModeDefault:
    default:
        result.height += labelHeight;
        if (result.width < labelSize.width)
            result.width = labelSize.width;
        break;
    }

    return result;
}

- (NSSize) sizeForSizeMode: (NSToolbarSizeMode) sizeMode
               displayMode: (NSToolbarDisplayMode) displayMode
{
    return [self sizeForSizeMode: sizeMode
                     displayMode: displayMode
                         minSize: [self minSize]
                         maxSize: [self maxSize]];
}

- (NSSize) constrainedSize {
    return [self sizeForSizeMode: [NS_EXTRA(NSToolbarItem, self)->_toolbar sizeMode]
                     displayMode: [NS_EXTRA(NSToolbarItem, self)->_toolbar displayMode]
                         minSize: [self minSize]
                         maxSize: [self maxSize]];
}

- (void) _setItemViewFrame: (NSRect) rect {
    [NS_EXTRA(NSToolbarItem, self)->_enclosingView setFrame: rect];
}

- (CGFloat) _expandWidth: (CGFloat) width {
    if ([self _contentView] != nil) {
        return MIN(width, [self maxSize].width);
    }

    if ([NS_EXTRA(NSToolbarItem, self)->_itemIdentifier isEqualToString: NSToolbarFlexibleSpaceItemIdentifier])
        return width;

    return [self constrainedSize].width;
}

- (void) drawInRect: (NSRect) bounds highlighted: (BOOL) highlighted {

    if ([NS_EXTRA(NSToolbarItem, self)->_itemIdentifier isEqualToString: NSToolbarSeparatorItemIdentifier]) {
        bounds.origin.x = floor(bounds.origin.x + (bounds.size.width / 2));
        bounds.size.width = 1;
        [[NSColor blackColor] set];
        NSDottedFrameRect(bounds);

        return;
    }
    CGFloat labelHeight = 0;
    CGFloat padding = 4;

    if ([NS_EXTRA(NSToolbarItem, self)->_toolbar displayMode] != NSToolbarDisplayModeIconOnly) {
        NSMutableDictionary *attributes = [NSMutableDictionary
                dictionaryWithDictionary: [NS_EXTRA(NSToolbarItem, self)->_toolbar _labelAttributes]];
        NSColor *color = [self isEnabled] ? [NSColor controlTextColor]
                                          : [NSColor disabledControlTextColor];

        [attributes setObject: color forKey: NSForegroundColorAttributeName];

        NSRect labelRect;
        labelRect.size = [NS_EXTRA(NSToolbarItem, self)->_label sizeWithAttributes: attributes];
        labelRect.origin.x =
                floor((bounds.size.width - labelRect.size.width) / 2);
        labelRect.origin.y = bounds.origin.y;

        if (!highlighted) {
            NSMutableDictionary *shadowAttributes =
                    [[attributes mutableCopy] autorelease];
            NSRect shadowRect = labelRect;

            [shadowAttributes setObject: [NSColor whiteColor]
                                 forKey: NSForegroundColorAttributeName];

            shadowRect.origin.y--;

            [NS_EXTRA(NSToolbarItem, self)->_label _clipAndDrawInRect: shadowRect
                        withAttributes: shadowAttributes];
        }

        [NS_EXTRA(NSToolbarItem, self)->_label _clipAndDrawInRect: labelRect withAttributes: attributes];
        labelHeight = labelRect.size.height;
        labelHeight += padding;
    }

    if ([NS_EXTRA(NSToolbarItem, self)->_toolbar displayMode] != NSToolbarDisplayModeLabelOnly) {
        if ([self _contentView] == nil) {
            NSImage *image = [self image];
            NSRect imageRect;

            if ([NS_EXTRA(NSToolbarItem, self)->_toolbar sizeMode] == NSToolbarSizeModeSmall)
                imageRect.size = _NSToolbarIconSizeSmall;
            else
                imageRect.size = _NSToolbarIconSizeRegular;

            imageRect.origin.y = bounds.origin.y + labelHeight;
            if ([self _hasNoLabelToShow])
                imageRect.origin.y = bounds.origin.y + floor((bounds.size.height - imageRect.size.height) / 2);
            imageRect.origin.x =
                    bounds.origin.x +
                    floor((bounds.size.width - imageRect.size.width) / 2);
            CGFloat fraction = highlighted ? 0.5 : 1.0;
            if ([image isTemplate]) {
                // A template has no colour of its own, so it takes the colour of the label.
                NSColor *color = [self isEnabled] ? [NSColor controlTextColor]
                                                  : [NSColor disabledControlTextColor];
                [image _drawTemplateInRect: imageRect color: color fraction: fraction];
            } else {
                // Measured on macOS 26.1: a disabled image is lighter than an enabled one. 0.75 is our estimate.
                if ([self isEnabled] == NO)
                    fraction *= 0.75;
                [image drawInRect: imageRect
                         fromRect: NSZeroRect
                        operation: NSCompositeSourceOver
                         fraction: fraction];
            }
        }
    }
}

- (NSString *) description {
    return [NSString
            stringWithFormat: @"<%@[%p] %@ label: \"%@\" image: %@ view: %@>",
                              [self class], self, NS_EXTRA(NSToolbarItem, self)->_itemIdentifier, NS_EXTRA(NSToolbarItem, self)->_label,
                              [self image], NS_EXTRA(NSToolbarItem, self)->_view];
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        NSUnimplementedMethod();
    else {
        NS_EXTRA(NSToolbarItem, self)->_itemIdentifier =
                [[coder decodeObjectForKey: @"NSToolbarItemIdentifier"] retain];

        NS_EXTRA(NSToolbarItem, self)->_enclosingView = [[NSToolbarItemView alloc] init];
        [NS_EXTRA(NSToolbarItem, self)->_enclosingView setToolbarItem: self];
        [self setView: [coder decodeObjectForKey: @"NSToolbarItemView"]];
        [self setTarget: [coder decodeObjectForKey: @"NSToolbarItemTarget"]];
        [self setAction: NSSelectorFromString([coder
                                 decodeObjectForKey: @"NSToolbarItemAction"])];

        [self setImage: [coder decodeObjectForKey: @"NSToolbarItemImage"]];
        [self setLabel: [coder decodeObjectForKey: @"NSToolbarItemLabel"]];
        [self setPaletteLabel: [coder decodeObjectForKey:
                                               @"NSToolbarItemPaletteLabel"]];

        NS_EXTRA(NSToolbarItem, self)->_maxSize = [coder decodeSizeForKey: @"NSToolbarItemMaxSize"];
        NS_EXTRA(NSToolbarItem, self)->_minSize = [coder decodeSizeForKey: @"NSToolbarItemMinSize"];
        // An item that ignores its minimum and maximum size is as big as its view wants to be.
        NS_EXTRA(NSToolbarItem, self)->_hasExplicitSizes =
                ![coder decodeBoolForKey: @"NSToolbarItemIgnoreMinMaxSizes"];
        [self setEnabled: [coder decodeBoolForKey: @"NSToolbarItemEnabled"]];
        [self setTag: [coder decodeIntForKey: @"NSToolbarItemTag"]];

        [self setAutovalidates: [coder decodeBoolForKey:
                                                @"NSToolbarItemAutovalidates"]];
        [self setToolTip: [coder decodeObjectForKey: @"NSToolbarItemToolTip"]];
        [self setVisibilityPriority:
                        [coder decodeIntForKey:
                                        @"NSToolbarItemVisibilityPriority"]];

        /*
         NSToolbarIsUserRemovable = 1;
         */
        [self _configureAsStandardItemIfNeeded];
    }

    return self;
}

- (BOOL) isHidden {
    return NS_EXTRA(NSToolbarItem, self)->_hidden;
}

- (void) setHidden: (BOOL) hidden {
    BOOL changed = !NS_EXTRA(NSToolbarItem, self)->_hidden != !hidden;
    NS_EXTRA(NSToolbarItem, self)->_hidden = hidden;
    [[self _enclosingView] setHidden: hidden];
    if (changed && NS_EXTRA(NSToolbarItem, self)->_toolbar != nil)
        [(NSToolbarView *) [NS_EXTRA(NSToolbarItem, self)->_toolbar _view] layoutViews];
}

- (BOOL) isNavigational {
    return NS_EXTRA(NSToolbarItem, self)->_navigational;
}

- (void) setNavigational: (BOOL) navigational {
    NS_EXTRA(NSToolbarItem, self)->_navigational = navigational;
}

- (NSString *) title {
    NSString *title = NS_EXTRA(NSToolbarItem, self)->_title;
    return title != nil ? title : @"";
}

- (void) setTitle: (NSString *) title {
    title = [title copy];
    [NS_EXTRA(NSToolbarItem, self)->_title release];
    NS_EXTRA(NSToolbarItem, self)->_title = title;
    NSView *view = NS_EXTRA(NSToolbarItem, self)->_view;
    if ([view respondsToSelector: @selector(setTitle:)])
        [(id) view setTitle: title != nil ? title : @""];
}

- (NSSet<NSString *> *) possibleLabels {
    return [NSSet setWithArray: [self _allPossibleLabelsToFit]];
}

- (void) setPossibleLabels: (NSSet<NSString *> *) labels {
    [self _setAllPossibleLabelsToFit: [labels allObjects]];
}

// QUIRK: the private array form of possibleLabels: each setter replaces what the other set, it is empty
// by default, and the item is wide enough for the widest of them. Tier 2 (black-box), macOS 26.
// Test: tests/appkit-private-messages.m
- (NSArray *) _allPossibleLabelsToFit {
    NSArray *labels = NS_EXTRA(NSToolbarItem, self)->_possibleLabels;
    return labels != nil ? labels : [NSArray array];
}

- (void) _setAllPossibleLabelsToFit: (NSArray *) labels {
    labels = [labels copy];
    [NS_EXTRA(NSToolbarItem, self)->_possibleLabels release];
    NS_EXTRA(NSToolbarItem, self)->_possibleLabels = labels;
    if (!NS_EXTRA(NSToolbarItem, self)->_hidden &&
        [NS_EXTRA(NSToolbarItem, self)->_toolbar displayMode] != NSToolbarDisplayModeIconOnly)
        [NS_EXTRA(NSToolbarItem, self)->_toolbar _itemViewIntrinsicSizeDidChange: self];
}

- (NSColor *) backgroundTintColor {
    return NS_EXTRA(NSToolbarItem, self)->_backgroundTintColor;
}

- (void) setBackgroundTintColor: (NSColor *) color {
    color = [color copy];
    [NS_EXTRA(NSToolbarItem, self)->_backgroundTintColor release];
    NS_EXTRA(NSToolbarItem, self)->_backgroundTintColor = color;
}

- (NSToolbarItemStyle) style {
    return NS_EXTRA(NSToolbarItem, self)->_style;
}

- (void) setStyle: (NSToolbarItemStyle) style {
    NS_EXTRA(NSToolbarItem, self)->_style = style;
}

// Private; an undocumented call must not raise. The flag is only stored, nothing is drawn yet;
// a call before the item has its control is ignored.
- (void) setMenuIndicatorShown: (BOOL) shown forSegment: (NSInteger) segment {
    NSSegmentedControl *control = (NSSegmentedControl *) [self _contentView];

    if ([control isKindOfClass: [NSSegmentedControl class]] && segment >= 0 && segment < [control segmentCount])
        [control setShowsMenuIndicator: shown forSegment: segment];
}

- (BOOL) isVisible {
    NSToolbar *toolbar = NS_EXTRA(NSToolbarItem, self)->_toolbar;
    NSArray *visibleItems = [toolbar visibleItems];
    return [toolbar isVisible] && visibleItems != nil && [visibleItems indexOfObjectIdenticalTo: self] != NSNotFound;
}

@end

@interface NSToolbarSpaceItem : NSToolbarItem
@end

@implementation NSToolbarSpaceItem
@end

@interface NSToolbarFlexibleSpaceItem : NSToolbarItem
@end

@implementation NSToolbarFlexibleSpaceItem
@end

@interface NSToolbarSeparatorItem : NSToolbarItem
@end

@implementation NSToolbarSeparatorItem
@end
