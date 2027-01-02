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

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSGestureRecognizer.h>
#import <Foundation/Foundation.h>

#define _NS_SIDE_NSClickGestureRecognizer 0, 1,
@interface NSClickGestureRecognizer : NSGestureRecognizer <NSCoding> {
    NS_LEGACY_IVAR_PAD(_NSClickGestureRecognizerReserved, 40)
    NS_EXTRA_IVARS_BEGIN(NSClickGestureRecognizer)
        NSInteger _numberOfClicksRequired;
        BOOL _numberOfClicksRequiredSet; // NO until set: the count is 1
        NSInteger _numberOfTouchesRequired;
        BOOL _numberOfTouchesRequiredSet; // NO until set: the count is 1
        BOOL _hadAllButtons;
        NSUInteger _buttonMask;
        NSUInteger _pressedButtons; // those of the mask
        NSInteger _clicks;
        NSPoint _startLocation; // in the window
        NSTimeInterval _startTime;
    NS_SIDE_IVARS_END(NSClickGestureRecognizer)
}

// All of these buttons have to be down together for a click (1: the primary one, 2: the secondary one, and so on).
@property NSUInteger buttonMask;
@property NSInteger numberOfClicksRequired;
@property NSInteger numberOfTouchesRequired API_AVAILABLE(macos(10.12.2));

@end
