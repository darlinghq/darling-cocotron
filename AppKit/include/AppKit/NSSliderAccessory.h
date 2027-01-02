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

#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/Foundation.h>

@class NSImage, NSSlider, NSSliderAccessoryBehavior;

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.12))
@interface NSSliderAccessory : NSObject <NSCoding> {
    NS_LEGACY_IVAR_PAD(_NSSliderAccessoryReserved, 24)
    NS_EXTRA_IVARS_BEGIN(NSSliderAccessory)
        NSImage *_image;
        NSSliderAccessoryBehavior *_behavior;
        BOOL _disabled;
        NSSlider *_actionSlider;
        BOOL _actionIsMaximum;
    NS_EXTRA_IVARS_END(NSSliderAccessory)
}

+ (instancetype) accessoryWithImage: (NSImage *) image;
@property(copy) NSSliderAccessoryBehavior *behavior;
@property(getter=isEnabled) BOOL enabled;

@end

#define _NS_SIDE_NSSliderAccessoryBehavior 0, 1,
API_AVAILABLE(macos(10.12))
@interface NSSliderAccessoryBehavior : NSObject <NSCoding, NSCopying> {
    NS_EXTRA_IVARS_BEGIN(NSSliderAccessoryBehavior)
        id _target;
        SEL _action;
        NSInteger _kind;
#if __BLOCKS__
        id _handler;
#endif
    NS_SIDE_IVARS_END(NSSliderAccessoryBehavior)
}

+ (NSSliderAccessoryBehavior *) automaticBehavior;
+ (NSSliderAccessoryBehavior *) valueResetBehavior;
+ (NSSliderAccessoryBehavior *) valueStepBehavior;
+ (NSSliderAccessoryBehavior *) behaviorWithTarget: (nullable id) target action: (SEL) action;
#if __BLOCKS__
+ (NSSliderAccessoryBehavior *) behaviorWithHandler: (void (^)(NSSliderAccessory *sender)) handler;
#endif
- (void) handleAction: (NSSliderAccessory *) sender;

@end

NS_ASSUME_NONNULL_END
