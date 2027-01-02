/* Copyright (c) 2006-2009 Christopher J. W. Lloyd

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

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSUserInterfaceValidation.h>
#import <Foundation/NSGeometry.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSSet.h>

@class NSString, NSImage, NSView, NSMenuItem, NSToolbar, NSToolbarItemView, NSItemBadge, NSColor;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, NSToolbarItemStyle) {
    NSToolbarItemStylePlain = 0,
    NSToolbarItemStyleProminent = 1
};

typedef NSInteger NSToolbarItemVisibilityPriority NS_TYPED_EXTENSIBLE_ENUM;

static const NSToolbarItemVisibilityPriority NSToolbarItemVisibilityPriorityStandard = 0;
static const NSToolbarItemVisibilityPriority NSToolbarItemVisibilityPriorityLow = -1000;
static const NSToolbarItemVisibilityPriority NSToolbarItemVisibilityPriorityHigh = 1000;
static const NSToolbarItemVisibilityPriority NSToolbarItemVisibilityPriorityUser = 2000;

typedef NSString *NSToolbarItemIdentifier NS_EXTENSIBLE_STRING_ENUM;

APPKIT_EXPORT const NSToolbarItemIdentifier
        NSToolbarCustomizeToolbarItemIdentifier;
APPKIT_EXPORT const NSToolbarItemIdentifier
        NSToolbarFlexibleSpaceItemIdentifier;
APPKIT_EXPORT const NSToolbarItemIdentifier NSToolbarPrintItemIdentifier;
APPKIT_EXPORT const NSToolbarItemIdentifier NSToolbarSeparatorItemIdentifier;
APPKIT_EXPORT const NSToolbarItemIdentifier NSToolbarShowColorsItemIdentifier;
APPKIT_EXPORT const NSToolbarItemIdentifier NSToolbarShowFontsItemIdentifier;
APPKIT_EXPORT const NSToolbarItemIdentifier NSToolbarSpaceItemIdentifier;
// The system SDK declares these three without const.
APPKIT_EXPORT NSToolbarItemIdentifier NSToolbarToggleSidebarItemIdentifier;
APPKIT_EXPORT NSToolbarItemIdentifier
        NSToolbarSidebarTrackingSeparatorItemIdentifier;
APPKIT_EXPORT NSToolbarItemIdentifier NSToolbarWritingToolsItemIdentifier;
APPKIT_EXPORT NSToolbarItemIdentifier NSToolbarInspectorTrackingSeparatorItemIdentifier;
APPKIT_EXPORT NSToolbarItemIdentifier NSToolbarToggleInspectorItemIdentifier;

@interface NSToolbarItem : NSObject <NSCopying, NSValidatedUserInterfaceItem> {
    NS_LEGACY_IVAR_PAD(_NSToolbarItemReserved, 64)
    NS_EXTRA_IVARS_BEGIN(NSToolbarItem)
    NSToolbarItemIdentifier _itemIdentifier;
    NSToolbar *_toolbar;
    NSToolbarItemView *_enclosingView;
    NSString *_toolTip;
    NSInteger _tag;
    NSImage *_image;
    NSString *_label;
    NSString *_paletteLabel;
    id _target;
    SEL _action;
    NSMenuItem *_menuFormRepresentation;
    NSView *_view;
    NSSize _minSize;
    NSSize _maxSize;
    // Whether _minSize and _maxSize were given (set, or decoded from a nib that does not ignore them);
    // without them an item with a view is as big as the view's intrinsic content size.
    BOOL _hasExplicitSizes;
    NSInteger _visibilityPriority;
    BOOL _autovalidates;
    BOOL _isEnabled;
    BOOL _bordered;
    NSItemBadge *_badge;
    BOOL _hidden;
    BOOL _navigational;
    NSString *_title;
    NSArray<NSString *> *_possibleLabels;
    NSColor *_backgroundTintColor;
    NSToolbarItemStyle _style;
    NS_EXTRA_IVARS_END(NSToolbarItem)
}

- (instancetype) initWithItemIdentifier: (NSToolbarItemIdentifier) identifier;

- (NSToolbarItemIdentifier) itemIdentifier;
- (nullable NSToolbar *) toolbar;

@property(nonatomic, copy) NSString *label;
@property(nonatomic, copy) NSString *paletteLabel;
@property(nullable, nonatomic, retain) NSMenuItem *menuFormRepresentation;
@property(nullable, nonatomic, retain) NSView *view;
@property(nonatomic) NSSize minSize;
@property(nonatomic) NSSize maxSize;
@property(nonatomic) NSInteger visibilityPriority;
@property(nonatomic) BOOL autovalidates;
// Whether the item has a bordered style; the default is NO. A custom view that has a bordered property gets
// the value too.
@property(nonatomic, getter=isBordered) BOOL bordered API_AVAILABLE(macos(10.15));
- (BOOL) allowsDuplicatesInToolbar;


@property(null_unspecified, nonatomic, retain) NSImage *image;
- (nullable id) target;
@property(nonatomic) SEL action;
@property(nonatomic) NSInteger tag;
@property(nonatomic, getter=isEnabled) BOOL enabled;
@property(nullable, nonatomic, copy) NSString *toolTip;
@property(nullable, nonatomic, copy) NSItemBadge *badge API_AVAILABLE(macos(26.0));
@property(nonatomic, getter=isHidden) BOOL hidden API_AVAILABLE(macos(15.0));
@property(nonatomic, getter=isNavigational) BOOL navigational API_AVAILABLE(macos(11.0));
@property(null_resettable, nonatomic, copy) NSString *title API_AVAILABLE(macos(10.15));
@property(nonatomic, copy) NSSet<NSString *> *possibleLabels API_AVAILABLE(macos(13.0));
@property(nullable, nonatomic, copy) NSColor *backgroundTintColor API_AVAILABLE(macos(26.0));
@property(nonatomic) NSToolbarItemStyle style API_AVAILABLE(macos(15.0));

- (void) setTarget: (nullable id) target;

- (void) validate;

@property(readonly, getter=isVisible) BOOL visible API_AVAILABLE(macos(10.15));
@end

// A controller that validates the toolbar items it owns. AppKit sends
// -validateToolbarItem: to the item's target (or to the toolbar delegate) when
// the toolbar is about to be displayed.
@protocol NSToolbarItemValidation <NSObject>
- (BOOL) validateToolbarItem: (NSToolbarItem *) item;
@end

@interface NSObject (NSToolbarItem_validation)
- (BOOL) validateToolbarItem: (NSToolbarItem *) item;
@end

NS_ASSUME_NONNULL_END
