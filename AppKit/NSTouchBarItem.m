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

#import <AppKit/NSTouchBarItem.h>
#import <AppKit/AppKitIvarLayout.h>
#import "NSStubForwarding-Private.h"

NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceLarge =
        @"NSTouchBarItemIdentifierFixedSpaceLarge";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceSmall =
        @"NSTouchBarItemIdentifierFixedSpaceSmall";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFlexibleSpace =
        @"NSTouchBarItemIdentifierFlexibleSpace";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierOtherItemsProxy =
        @"NSTouchBarItemIdentifierOtherItemsProxy";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierCandidateList =
        @"NSTouchBarItemIdentifierCandidateList";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierCharacterPicker =
        @"NSTouchBarItemIdentifierCharacterPicker";
// AppKit.tbd lists the name, no header or documentation gives the value. The value is what the constant holds on
// macOS 26.7.3 (read through dlsym, black-box observation); test: tests/appkit-tbd-string-constants.m
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierSystemCloseButton =
        @"NSTouchBarItemIdentifierSystemCloseButton";
// Values observed on macOS 26.1 (arm64, Xcode 26.3 probe X54); test: tests/appkit-slider-accessory-width.m
const NSSliderAccessoryWidth NSSliderAccessoryWidthDefault = 36.0;
const NSSliderAccessoryWidth NSSliderAccessoryWidthWide = 72.0;

@interface NSColorPickerTouchBarItem : NSTouchBarItem {
    NS_LEGACY_IVAR_PAD(_NSColorPickerTouchBarItemReserved, 64)
}
@end

@interface NSSharingServicePickerTouchBarItem : NSTouchBarItem {
    NS_LEGACY_IVAR_PAD(_NSSharingServicePickerTouchBarItemReserved, 32)
}
@end

@interface NSSliderTouchBarItem : NSTouchBarItem {
    NS_LEGACY_IVAR_PAD(_NSSliderTouchBarItemReserved, 36)
}
@end

@implementation NSTouchBarItem

@synthesize identifier = _identifier;
NS_EXTRA_SYNTHESIZE_ASSIGN(NSTouchBarItem, visibilityPriority, _visibilityPriority,
                           NSTouchBarItemPriority, visibilityPriority, setVisibilityPriority:)

NS_STUB_FORWARDING

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super init]) != nil)
        _identifier = [identifier copy];
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) != nil) {
        // The keys are those of an archive made by macOS 26.7.3 and 27.3; archives that omit
        // them (including nibs using private keys) still decode a valid item
        // instead of falling through NS_STUB_FORWARDING and returning nil.
        if ([coder allowsKeyedCoding]) {
            if ([coder containsValueForKey: @"NSTouchBarItemIdentifier"])
                _identifier = [[coder decodeObjectForKey: @"NSTouchBarItemIdentifier"] copy];
            if ([coder containsValueForKey: @"NSTouchBarItemVisibilityPriority"])
                [self setVisibilityPriority: [coder decodeFloatForKey: @"NSTouchBarItemVisibilityPriority"]];
        }
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        if (_identifier != nil)
            [coder encodeObject: _identifier forKey: @"NSTouchBarItemIdentifier"];
        if ([self visibilityPriority] != NSTouchBarItemPriorityNormal)
            [coder encodeFloat: [self visibilityPriority] forKey: @"NSTouchBarItemVisibilityPriority"];
    }
}

- (void) dealloc {
    [_identifier release];
    NS_EXTRA_FREE(NSTouchBarItem, self);
    [super dealloc];
}

@end

@implementation NSColorPickerTouchBarItem

NS_STUB_FORWARDING

@end

@implementation NSSharingServicePickerTouchBarItem

NS_STUB_FORWARDING

@end

@implementation NSSliderTouchBarItem

NS_STUB_FORWARDING

@end
