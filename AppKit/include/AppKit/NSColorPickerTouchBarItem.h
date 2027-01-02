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

@class NSColor, NSColorList, NSColorSpace, NSColorWell, NSImage, NSButton, NSStackView;

NS_ASSUME_NONNULL_BEGIN

#define _NS_SIDE_NSColorPickerTouchBarItem 0, 1,
API_AVAILABLE(macos(10.12.2))
@interface NSColorPickerTouchBarItem : NSTouchBarItem {
    NS_LEGACY_IVAR_PAD(_NSColorPickerTouchBarItemReserved, 64)
    NS_EXTRA_IVARS_BEGIN(NSColorPickerTouchBarItem)
        NSColorWell *_well;
        NSButton *_imageButton;
        NSStackView *_pickerView;
        NSColor *_color;
        NSArray *_allowedColorSpaces;
        NSColorList *_colorList;
        NSImage *_buttonImage;
        NSString *_customizationLabel;
        id _target;
        SEL _action;
        BOOL _disabled;
        BOOL _showsAlpha;
    NS_SIDE_IVARS_END(NSColorPickerTouchBarItem)
}

+ (instancetype) colorPickerWithIdentifier: (NSTouchBarItemIdentifier) identifier;
+ (instancetype) colorPickerWithIdentifier: (NSTouchBarItemIdentifier) identifier buttonImage: (NSImage *) image;
+ (instancetype) textColorPickerWithIdentifier: (NSTouchBarItemIdentifier) identifier;
+ (instancetype) strokeColorPickerWithIdentifier: (NSTouchBarItemIdentifier) identifier;

@property(copy) NSColor *color;
@property(null_resettable, strong) NSColorList *colorList;
@property(nullable, copy) NSArray<NSColorSpace *> *allowedColorSpaces API_AVAILABLE(macos(10.13));
@property(null_resettable, copy) NSString *customizationLabel;
@property(getter=isEnabled) BOOL enabled;
@property BOOL showsAlpha;
@property(nullable, weak) id target;
@property(nullable) SEL action;

@end

NS_ASSUME_NONNULL_END
