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

#import <AppKit/NSTouchBar.h>
#import <AppKit/NSView.h>
#import <AppKit/NSPrivateConstants.h>
#import "NSStubForwarding-Private.h"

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

@synthesize delegate = _delegate;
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
        // GUESS: a key the archive lacks leaves the value of a new bar.
        // Known difference: only these four keys are read and written. Items in the
        // archive, such as template items, are left out.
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
    [_customizationIdentifier release];
    [_customizationAllowedItemIdentifiers release];
    [_customizationRequiredItemIdentifiers release];
    [_defaultItemIdentifiers release];
    [_items release];
    [super dealloc];
}

// Without Touch Bar hardware nothing customizes the bar, so it shows the defaults.
- (NSArray *) itemIdentifiers {
    return _defaultItemIdentifiers ? _defaultItemIdentifiers : [NSArray array];
}

- (NSTouchBarItem *) itemForIdentifier: (NSTouchBarItemIdentifier) identifier {
    NSTouchBarItem *item = [_items objectForKey: identifier];
    if (item == nil &&
        [_delegate respondsToSelector: @selector(touchBar:makeItemForIdentifier:)])
    {
        item = [_delegate touchBar: self makeItemForIdentifier: identifier];
        if (item != nil) {
            if (_items == nil)
                _items = [[NSMutableDictionary alloc] init];
            [_items setObject: item forKey: identifier];
        }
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
