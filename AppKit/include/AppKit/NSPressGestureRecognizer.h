/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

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

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/Foundation.h>
#import <AppKit/NSGestureRecognizer.h>

#define _NS_SIDE_NSPressGestureRecognizer 0, 1,
@interface NSPressGestureRecognizer : NSGestureRecognizer <NSCoding> {
    NS_LEGACY_IVAR_PAD(_NSPressGestureRecognizerReserved, 36)
    NS_EXTRA_IVARS_BEGIN(NSPressGestureRecognizer)
        NSTimeInterval _minimumPressDuration;
        BOOL _minimumPressDurationSet;
        BOOL _allowableMovementSet;
        BOOL _buttonMaskSet;
        CGFloat _allowableMovement;
        NSUInteger _buttonMask;
        NSInteger _numberOfTouchesRequired;
        BOOL _numberOfTouchesRequiredSet; // NO until set: the count is 1
        NSUInteger _pressedButtons;
        NSPoint _startLocation;
        NSTimer *_timer;
        id _timerTarget;
    NS_SIDE_IVARS_END(NSPressGestureRecognizer)
}

@property CGFloat allowableMovement;
@property NSUInteger buttonMask;
@property NSInteger numberOfTouchesRequired API_AVAILABLE(macos(10.12.2));
@property NSTimeInterval minimumPressDuration;

@end
