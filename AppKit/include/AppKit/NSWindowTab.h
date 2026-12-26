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
#import <Foundation/NSLegacyIvarLayout.h>

@class NSAttributedString, NSString, NSView, NSWindow;

NS_ASSUME_NONNULL_BEGIN

// What a window shows as a tab (macOS 10.13). Every window has one. No tab bar
// is drawn, so the values are only kept for callers to read.
@interface NSWindowTab : NSObject {
    NS_EXTRA_IVARS_BEGIN(NSWindowTab)
    NSWindow *_window; // not retained, cleared as the window goes away
    NSString *_title;
    NSString *_toolTip;
    NSAttributedString *_attributedTitle;
    NSView *_accessoryView;
    NS_EXTRA_IVARS_END(NSWindowTab)
}

@property(null_resettable, copy) NSString *title;
@property(nullable, copy) NSAttributedString *attributedTitle;
@property(null_resettable, copy) NSString *toolTip;
@property(nullable, strong) NSView *accessoryView;

@end

NS_ASSUME_NONNULL_END
