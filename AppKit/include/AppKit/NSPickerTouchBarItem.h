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

@class NSColor, NSImage, NSSegmentedControl;

typedef NS_ENUM(NSInteger, NSPickerTouchBarItemSelectionMode) {
    NSPickerTouchBarItemSelectionModeSelectOne = 0,
    NSPickerTouchBarItemSelectionModeSelectAny = 1,
    NSPickerTouchBarItemSelectionModeMomentary = 2,
} API_AVAILABLE(macos(10.15));

typedef NS_ENUM(NSInteger, NSPickerTouchBarItemControlRepresentation) {
    NSPickerTouchBarItemControlRepresentationAutomatic = 0,
    NSPickerTouchBarItemControlRepresentationExpanded = 1,
    NSPickerTouchBarItemControlRepresentationCollapsed = 2,
} API_AVAILABLE(macos(10.15));

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.15))
@interface NSPickerTouchBarItem : NSTouchBarItem {
    NS_EXTRA_IVARS_BEGIN(NSPickerTouchBarItem)
        NSSegmentedControl *_control;
        NSString *_customizationLabel;
        NSString *_collapsedRepresentationLabel;
        NSImage *_collapsedRepresentationImage;
        NSColor *_selectionColor;
        NSPickerTouchBarItemControlRepresentation _controlRepresentation;
        id _target;
        SEL _action;
    NS_EXTRA_IVARS_END(NSPickerTouchBarItem)
}

+ (instancetype) pickerTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                          images: (NSArray<NSImage *> *) images
                                   selectionMode: (NSPickerTouchBarItemSelectionMode) mode
                                          target: (nullable id) target action: (nullable SEL) action;
+ (instancetype) pickerTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                          labels: (NSArray<NSString *> *) labels
                                   selectionMode: (NSPickerTouchBarItemSelectionMode) mode
                                          target: (nullable id) target action: (nullable SEL) action;

@property NSInteger numberOfOptions;
@property NSInteger selectedIndex;
@property NSPickerTouchBarItemSelectionMode selectionMode;
@property NSPickerTouchBarItemControlRepresentation controlRepresentation;
@property(getter=isEnabled) BOOL enabled;
@property(copy) NSString *customizationLabel;
@property(nullable, copy) NSString *collapsedRepresentationLabel;
@property(nullable, strong) NSImage *collapsedRepresentationImage;
@property(nullable, strong) NSColor *selectionColor;
@property(nullable, weak) id target;
@property(nullable) SEL action;

- (nullable NSImage *) imageAtIndex: (NSInteger) index;
- (void) setImage: (nullable NSImage *) image atIndex: (NSInteger) index;
- (nullable NSString *) labelAtIndex: (NSInteger) index;
- (void) setLabel: (nullable NSString *) label atIndex: (NSInteger) index;
- (BOOL) isEnabledAtIndex: (NSInteger) index;
- (void) setEnabled: (BOOL) enabled atIndex: (NSInteger) index;

@end

NS_ASSUME_NONNULL_END
