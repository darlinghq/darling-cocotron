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

#import <AppKit/NSGestureRecognizer.h>

API_AVAILABLE(macos(10.10))
@interface NSRotationGestureRecognizer : NSGestureRecognizer {
    NS_LEGACY_IVAR_PAD(_NSRotationGestureRecognizerReserved, 28)
    NS_EXTRA_IVARS_BEGIN(NSRotationGestureRecognizer)
        CGFloat _rotation;
    NS_EXTRA_IVARS_END(NSRotationGestureRecognizer)
}

@property CGFloat rotation;
@property CGFloat rotationInDegrees;

@end
