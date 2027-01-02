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

@class NSView, NSWindow;

NS_ASSUME_NONNULL_BEGIN

#define _NS_SIDE_NSWindowTab 0, 1,
API_AVAILABLE(macos(10.13))
@interface NSWindowTab : NSObject {
    NSString *_title;
    NSAttributedString *_attributedTitle;
    NSString *_toolTip;
    NSView *_accessoryView;
    NS_EXTRA_IVARS_BEGIN(NSWindowTab)
        NSWindow *_window;
    NS_SIDE_IVARS_END(NSWindowTab)
}

// Follows the title of the window until it is set, and again after nil
@property(null_resettable, copy) NSString *title;
@property(nullable, copy) NSAttributedString *attributedTitle;
// Follows the title of the tab in the same way
@property(null_resettable, copy) NSString *toolTip;
@property(nullable, strong) NSView *accessoryView;

@end

NS_ASSUME_NONNULL_END
