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

NS_ASSUME_NONNULL_BEGIN

@class NSColor, NSImage;

typedef NS_ENUM(NSInteger, NSTableViewRowActionStyle) {
    NSTableViewRowActionStyleRegular = 0,
    NSTableViewRowActionStyleDestructive = 1,
};

@interface NSTableViewRowAction : NSObject <NSCopying> {
    NS_LEGACY_IVAR_PAD(_NSTableViewRowActionReserved, 20)
    NS_EXTRA_IVARS_BEGIN(NSTableViewRowAction)
        NSTableViewRowActionStyle _style;
        NSString *_title;
        NSColor *_backgroundColor;
        NSImage *_image;
#if __BLOCKS__
        void (^_handler)(NSTableViewRowAction *action, NSInteger row);
#else
        id _handler;
#endif
    NS_EXTRA_IVARS_END(NSTableViewRowAction)
}

#if __BLOCKS__
+ (instancetype)rowActionWithStyle:(NSTableViewRowActionStyle)style
                             title:(nullable NSString *)title
                           handler:(void (^ _Nullable)(NSTableViewRowAction *action, NSInteger row))handler;
#endif

@property (readonly) NSTableViewRowActionStyle style;
@property (nullable, copy) NSString *title;
@property (copy, null_resettable) NSColor *backgroundColor;
@property (strong, nullable) NSImage *image;

@end

NS_ASSUME_NONNULL_END
