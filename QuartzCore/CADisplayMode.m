/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>

// QuartzCore's private display mode class. Nothing public describes its interface, so, like CADisplay, the class
// exists for clients that link it and answers no selector of its own: a message to it fails as an unrecognized
// selector instead of returning an invented answer. Its superclass (NSObject) was observed on macOS 26.7.3.
@interface CADisplayMode : NSObject
@end

@implementation CADisplayMode
@end

// Stub: the keys are NSString constants whose values were read from the exported data on macOS 26.7.3; what they
// are used for is not established.
NSString * const kCADisplayModeDolby = @"Dolby";
NSString * const kCADisplayModeGamutBT2020 = @"gamut_BT2020";
NSString * const kCADisplayModeGamutP3 = @"gamut_P3";
NSString * const kCADisplayModeHDR10 = @"HDR10";
NSString * const kCADisplayModeHLG = @"HLG";
