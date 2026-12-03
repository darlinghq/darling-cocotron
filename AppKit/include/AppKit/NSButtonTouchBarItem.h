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

@class NSColor, NSImage;

// A touch bar item with a button (macOS 10.15). Only the properties and constructors of the public interface
// exist; the item is not shown, since there is no touch bar.
@interface NSButtonTouchBarItem : NSTouchBarItem {
    NSString *_title;
    NSImage *_image;
    NSColor *_bezelColor;
    id _target;
    SEL _action;
    BOOL _enabled;
    NSString *_customizationLabel;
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
// Setting nil resets it to the default, the item's title
@property(copy) NSString *customizationLabel;

@end
