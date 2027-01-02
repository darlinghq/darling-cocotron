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

#import <AppKit/NSSharingService.h>
#import <AppKit/NSTouchBarItem.h>

@class NSButton, NSImage, NSSharingServicePicker;
@protocol NSSharingServicePickerTouchBarItemDelegate;

NS_ASSUME_NONNULL_BEGIN

#define _NS_SIDE_NSSharingServicePickerTouchBarItem 0, 1,
API_AVAILABLE(macos(10.12.2))
@interface NSSharingServicePickerTouchBarItem : NSTouchBarItem {
    NS_LEGACY_IVAR_PAD(_NSSharingServicePickerTouchBarItemReserved, 32)
    NS_EXTRA_IVARS_BEGIN(NSSharingServicePickerTouchBarItem)
        NSButton *_button;
        NSSharingServicePicker *_picker;
        NSImage *_buttonImage;
        NSString *_buttonTitle;
        id<NSSharingServicePickerTouchBarItemDelegate> _delegate;
        BOOL _disabled;
    NS_SIDE_IVARS_END(NSSharingServicePickerTouchBarItem)
}

@property(nullable, strong) NSImage *buttonImage;
@property(copy) NSString *buttonTitle;
@property(getter=isEnabled) BOOL enabled;
@property(nullable, weak) id<NSSharingServicePickerTouchBarItemDelegate> delegate;

@end

@protocol NSSharingServicePickerTouchBarItemDelegate <NSSharingServicePickerDelegate>
- (NSArray *) itemsForSharingServicePickerTouchBarItem: (NSSharingServicePickerTouchBarItem *) pickerTouchBarItem;
@end

NS_ASSUME_NONNULL_END
