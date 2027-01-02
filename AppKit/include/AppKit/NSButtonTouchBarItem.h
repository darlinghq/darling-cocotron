/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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
#import <AppKit/NSTouchBarItem.h>
#import <Foundation/Foundation.h>

@class NSColor, NSImage, NSButton;

// A button that can be used in a Touch Bar item or an ordinary view hierarchy.
#define _NS_SIDE_NSButtonTouchBarItem 0, 1,
@interface NSButtonTouchBarItem : NSTouchBarItem {
    NSString *_title;
    NSImage *_image;
    NSColor *_bezelColor;
    id _target;
    SEL _action;
    BOOL _enabled;
    NSString *_customizationLabel;
    NS_EXTRA_IVARS_BEGIN(NSButtonTouchBarItem)
        NSButton *_button;
    NS_SIDE_IVARS_END(NSButtonTouchBarItem)
}

+ (instancetype) buttonTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                            title: (NSString *) title
                                           target: (id) target
                                           action: (SEL) action;
+ (instancetype) buttonTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                            image: (NSImage *) image
                                           target: (id) target
                                           action: (SEL) action;
+ (instancetype) buttonTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                            title: (NSString *) title
                                            image: (NSImage *) image
                                           target: (id) target
                                           action: (SEL) action;

@property(copy) NSString *title;
@property(retain) NSImage *image;
@property(copy) NSColor *bezelColor;
@property(weak) id target;
@property SEL action;
@property(getter = isEnabled) BOOL enabled;
@property(copy) NSString *customizationLabel;

@end
