/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <objc/runtime.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSTouchBar.h>
#import <AppKit/NSView.h>

#import <AppKit/NSPrivateConstants.h>
#import "NSStubForwarding-Private.h"
#import "NSWeakOwner.h"

// i'm assuming this inherits from NSView (TODO: check this assumption)
@interface NSTouchBarView : NSView
@end

// again, i'm assuming this inherits from NSTouchBarView and this should be checked later
@interface NSTouchBarItemContainerView : NSTouchBarView
@end

// Private: the Touch Bar hardware. Apps check its availability.
@interface NSFunctionRow : NSObject
@end

@implementation NSFunctionRow

+ (BOOL) isDynamicFunctionRowAvailable
{
    return NO;
}

@end

@implementation NSTouchBar

// Documented as a convenience for the application's property
+ (BOOL) isAutomaticCustomizeTouchBarMenuItemEnabled {
    return [[NSApplication sharedApplication] isAutomaticCustomizeTouchBarMenuItemEnabled];
}

+ (void) setAutomaticCustomizeTouchBarMenuItemEnabled: (BOOL) enabled {
    [[NSApplication sharedApplication] setAutomaticCustomizeTouchBarMenuItemEnabled: enabled];
}

// There is no Touch Bar device on which to display the bar.
- (BOOL) isVisible {
    return NO;
}

NS_EXTRA_SYNTHESIZE_COPY(NSTouchBar, principalItemIdentifier, _principalItemIdentifier,
                        NSTouchBarItemIdentifier, principalItemIdentifier, setPrincipalItemIdentifier:)
NS_EXTRA_SYNTHESIZE_COPY(NSTouchBar, escapeKeyReplacementItemIdentifier, _escapeKeyReplacementItemIdentifier,
                        NSTouchBarItemIdentifier, escapeKeyReplacementItemIdentifier, setEscapeKeyReplacementItemIdentifier:)

- (NSSet *) templateItems {
    NSSet *items = NS_EXTRA(NSTouchBar, self)->_templateItems;
    return items != nil ? items : [NSSet set];
}

- (void) setTemplateItems: (NSSet *) items {
    NSSet *copy = [items copy];
    [NS_EXTRA(NSTouchBar, self)->_templateItems release];
    NS_EXTRA(NSTouchBar, self)->_templateItems = copy;
}

- (id<NSTouchBarDelegate>) delegate {
    return objc_loadWeak((id *) &_delegate);
}

- (void) setDelegate: (id<NSTouchBarDelegate>) delegate {
    storeWeakOwner((id *) &_delegate, delegate);
}
@synthesize defaultItemIdentifiers = _defaultItemIdentifiers;
@synthesize customizationIdentifier = _customizationIdentifier;
@synthesize customizationAllowedItemIdentifiers = _customizationAllowedItemIdentifiers;
@synthesize customizationRequiredItemIdentifiers = _customizationRequiredItemIdentifiers;

// QUIRK: a new bar has empty allowed and required lists. Setting nil leaves the allowed list empty but the required one
// nil. The keys below are the ones an archived bar uses. Tier 2 (black-box), macOS 26,
// tests/appkit-touchbar-customization.m
- (instancetype) init {
    if ((self = [super init]) != nil) {
        _customizationAllowedItemIdentifiers = [[NSArray alloc] init];
        _customizationRequiredItemIdentifiers = [[NSArray alloc] init];
    }
    return self;
}

- (void) setCustomizationAllowedItemIdentifiers: (NSArray *) identifiers {
    NSArray *copy = identifiers != nil ? [identifiers copy] : [[NSArray alloc] init];
    [_customizationAllowedItemIdentifiers release];
    _customizationAllowedItemIdentifiers = copy;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [self init]) != nil) {
        // Missing keys leave the new bar's defaults.
        if ([coder containsValueForKey: @"NSTouchBarCustomizationIdentifier"])
            [self setCustomizationIdentifier: [coder decodeObjectForKey: @"NSTouchBarCustomizationIdentifier"]];
        if ([coder containsValueForKey: @"NSTouchBarCustomizationAllowedItemIdentifiers"])
            [self setCustomizationAllowedItemIdentifiers:
                    [coder decodeObjectForKey: @"NSTouchBarCustomizationAllowedItemIdentifiers"]];
        if ([coder containsValueForKey: @"NSTouchBarCustomizationRequiredItemIdentifiers"])
            [self setCustomizationRequiredItemIdentifiers:
                    [coder decodeObjectForKey: @"NSTouchBarCustomizationRequiredItemIdentifiers"]];
        if ([coder containsValueForKey: @"NSTouchBarDefaultItemIdentifiers"])
            [self setDefaultItemIdentifiers: [coder decodeObjectForKey: @"NSTouchBarDefaultItemIdentifiers"]];
        if ([coder containsValueForKey: @"NSTouchBarTemplateItems"])
            [self setTemplateItems: [coder decodeObjectForKey: @"NSTouchBarTemplateItems"]];
        if ([coder containsValueForKey: @"NSTouchBarPrincipalItemIdentifier"])
            [self setPrincipalItemIdentifier: [coder decodeObjectForKey: @"NSTouchBarPrincipalItemIdentifier"]];
        if ([coder containsValueForKey: @"NSTouchBarDelegate"])
            [self setDelegate: [coder decodeObjectForKey: @"NSTouchBarDelegate"]];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: _customizationIdentifier forKey: @"NSTouchBarCustomizationIdentifier"];
    [coder encodeObject: _customizationAllowedItemIdentifiers
                 forKey: @"NSTouchBarCustomizationAllowedItemIdentifiers"];
    [coder encodeObject: _customizationRequiredItemIdentifiers
                 forKey: @"NSTouchBarCustomizationRequiredItemIdentifiers"];
    [coder encodeObject: _defaultItemIdentifiers forKey: @"NSTouchBarDefaultItemIdentifiers"];
    if (NS_EXTRA_ALLOCATED(NSTouchBar, self)) {
        [coder encodeObject: NS_EXTRA(NSTouchBar, self)->_templateItems forKey: @"NSTouchBarTemplateItems"];
        [coder encodeObject: [self principalItemIdentifier] forKey: @"NSTouchBarPrincipalItemIdentifier"];
    }
    // Documented: the delegate is archived only conditionally and the replacement of the Escape key not at all.
    [coder encodeConditionalObject: [self delegate] forKey: @"NSTouchBarDelegate"];
}

+ (void) presentSystemModalTouchBar: (NSTouchBar *) touchBar
           systemTrayItemIdentifier: (NSTouchBarItemIdentifier) identifier
{
    (void) touchBar;
    (void) identifier;
}

+ (void) presentSystemModalTouchBar: (NSTouchBar *) touchBar
                          placement: (long long) placement
           systemTrayItemIdentifier: (NSTouchBarItemIdentifier) identifier
{
    (void) touchBar;
    (void) placement;
    (void) identifier;
}

+ (void) minimizeSystemModalTouchBar: (NSTouchBar *) touchBar {
    (void) touchBar;
}

+ (void) dismissSystemModalTouchBar: (NSTouchBar *) touchBar {
    (void) touchBar;
}

+ (void) presentSystemModalFunctionBar: (NSTouchBar *) touchBar
              systemTrayItemIdentifier: (NSTouchBarItemIdentifier) identifier
{
    (void) touchBar;
    (void) identifier;
}

+ (void) presentSystemModalFunctionBar: (NSTouchBar *) touchBar
                             placement: (long long) placement
              systemTrayItemIdentifier: (NSTouchBarItemIdentifier) identifier
{
    (void) touchBar;
    (void) placement;
    (void) identifier;
}

+ (void) minimizeSystemModalFunctionBar: (NSTouchBar *) touchBar {
    (void) touchBar;
}

+ (void) dismissSystemModalFunctionBar: (NSTouchBar *) touchBar {
    (void) touchBar;
}

NS_STUB_FORWARDING

- (void) dealloc {
    storeWeakOwner((id *) &_delegate, nil);
    [_customizationIdentifier release];
    [_customizationAllowedItemIdentifiers release];
    [_customizationRequiredItemIdentifiers release];
    [_defaultItemIdentifiers release];
    [_items release];
    if (NS_EXTRA_ALLOCATED(NSTouchBar, self)) {
        [NS_EXTRA(NSTouchBar, self)->_templateItems release];
        [NS_EXTRA(NSTouchBar, self)->_principalItemIdentifier release];
        [NS_EXTRA(NSTouchBar, self)->_escapeKeyReplacementItemIdentifier release];
    }
    NS_EXTRA_FREE(NSTouchBar, self);
    [super dealloc];
}

// Without Touch Bar hardware nothing customizes the bar, so it shows the defaults.
- (NSArray *) itemIdentifiers {
    return _defaultItemIdentifiers ? _defaultItemIdentifiers : [NSArray array];
}

- (NSTouchBarItem *) itemForIdentifier: (NSTouchBarItemIdentifier) identifier {
    if (identifier == nil)
        return nil;
    for (NSTouchBarItem *item in [self templateItems]) {
        if ([[item identifier] isEqualToString: identifier])
            return item;
    }

    NSTouchBarItem *item = [_items objectForKey: identifier];
    id<NSTouchBarDelegate> delegate = [self delegate];
    if (item == nil &&
        [delegate respondsToSelector: @selector(touchBar:makeItemForIdentifier:)])
    {
        item = [delegate touchBar: self makeItemForIdentifier: identifier];
    }
    // The bar makes the items with a standard meaning on its own.
    if (item == nil && ([identifier isEqualToString: NSTouchBarItemIdentifierFixedSpaceSmall] ||
                        [identifier isEqualToString: NSTouchBarItemIdentifierFixedSpaceLarge] ||
                        [identifier isEqualToString: NSTouchBarItemIdentifierFlexibleSpace] ||
                        [identifier isEqualToString: NSTouchBarItemIdentifierOtherItemsProxy]))
        item = [[[NSTouchBarItem alloc] initWithIdentifier: identifier] autorelease];
    if (item != nil && [_items objectForKey: identifier] == nil) {
        if (_items == nil)
            _items = [[NSMutableDictionary alloc] init];
        [_items setObject: item forKey: identifier];
    }
    return item;
}

@end

@implementation NSTouchBarView

NS_STUB_FORWARDING

@end

@implementation NSTouchBarItemContainerView

NS_STUB_FORWARDING

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSTouchBarDidExitCustomization = @"NSTouchBarDidExitCustomization";
NSString *const NSTouchBarWillEnterCustomization = @"NSTouchBarWillEnterCustomization";
