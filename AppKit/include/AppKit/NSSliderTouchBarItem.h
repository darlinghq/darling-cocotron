/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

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

@class NSButton, NSSlider, NSSliderAccessory, NSStackView, NSTextField;

NS_ASSUME_NONNULL_BEGIN

#define _NS_SIDE_NSSliderTouchBarItem 0, 1,
API_AVAILABLE(macos(10.12.2))
@interface NSSliderTouchBarItem : NSTouchBarItem {
    NS_LEGACY_IVAR_PAD(_NSSliderTouchBarItemReserved, 36)
    NS_EXTRA_IVARS_BEGIN(NSSliderTouchBarItem)
        NSSlider *_slider;
        NSStackView *_sliderView;
        NSTextField *_labelField;
        NSButton *_minimumButton;
        NSButton *_maximumButton;
        NSSliderAccessory *_minimumValueAccessory;
        NSSliderAccessory *_maximumValueAccessory;
        NSString *_label;
        NSString *_customizationLabel;
        CGFloat _minimumSliderWidth;
        CGFloat _maximumSliderWidth;
        NSSliderAccessoryWidth _valueAccessoryWidth;
        id _target;
        SEL _action;
    NS_SIDE_IVARS_END(NSSliderTouchBarItem)
}

@property(strong) NSSlider *slider;
@property double doubleValue API_AVAILABLE(macos(10.15));
@property(nullable, copy) NSString *label;
@property(null_resettable, copy) NSString *customizationLabel;
@property CGFloat minimumSliderWidth API_AVAILABLE(macos(10.15));
@property CGFloat maximumSliderWidth API_AVAILABLE(macos(10.15));
@property(nullable, strong) NSSliderAccessory *minimumValueAccessory;
@property(nullable, strong) NSSliderAccessory *maximumValueAccessory;
@property NSSliderAccessoryWidth valueAccessoryWidth;
@property(nullable, weak) id target;
@property(nullable) SEL action;

@end

NS_ASSUME_NONNULL_END
