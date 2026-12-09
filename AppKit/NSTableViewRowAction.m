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

#import <AppKit/NSColor.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSTableViewRowAction.h>

static NSColor *defaultBackgroundColorForStyle(NSTableViewRowActionStyle style) {
    // The system red and blue are what macOS 10.14.4 and 26.7.3 answer for a new action.
    if (style == NSTableViewRowActionStyleDestructive)
        return [NSColor systemRedColor];
    return [NSColor systemBlueColor];
}

@implementation NSTableViewRowAction

#if __BLOCKS__
+ (instancetype)rowActionWithStyle:(NSTableViewRowActionStyle)style
                             title:(NSString *)title
                           handler:(void (^)(NSTableViewRowAction *action, NSInteger row))handler
{
    NSTableViewRowAction *action = [[self alloc] init];
    if (action == nil)
        return nil;

    NS_EXTRA(NSTableViewRowAction, action)->_style = style;
    NS_EXTRA(NSTableViewRowAction, action)->_title = [title copy];
    NS_EXTRA(NSTableViewRowAction, action)->_backgroundColor = [defaultBackgroundColorForStyle(style) copy];
    NS_EXTRA(NSTableViewRowAction, action)->_handler = [handler copy];
    return [action autorelease];
}
#endif

- (void)dealloc
{
    if (NS_EXTRA_ALLOCATED(NSTableViewRowAction, self)) {
        [NS_EXTRA(NSTableViewRowAction, self)->_title release];
        [NS_EXTRA(NSTableViewRowAction, self)->_backgroundColor release];
        [NS_EXTRA(NSTableViewRowAction, self)->_image release];
#if __BLOCKS__
        [NS_EXTRA(NSTableViewRowAction, self)->_handler release];
#endif
        NS_EXTRA_FREE(NSTableViewRowAction, self);
    }
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
    NSTableViewRowAction *copy = [[[self class] allocWithZone:zone] init];
    if (copy == nil)
        return nil;

    if (NS_EXTRA_ALLOCATED(NSTableViewRowAction, self)) {
        NS_EXTRA(NSTableViewRowAction, copy)->_style = NS_EXTRA(NSTableViewRowAction, self)->_style;
        NS_EXTRA(NSTableViewRowAction, copy)->_title = [NS_EXTRA(NSTableViewRowAction, self)->_title copyWithZone:zone];
        NS_EXTRA(NSTableViewRowAction, copy)->_backgroundColor = [NS_EXTRA(NSTableViewRowAction, self)->_backgroundColor copyWithZone:zone];
        // The image is not carried over to a copy (macOS 10.14.4 and 26.7.3).
#if __BLOCKS__
        NS_EXTRA(NSTableViewRowAction, copy)->_handler = [NS_EXTRA(NSTableViewRowAction, self)->_handler copy];
#endif
    }
    return copy;
}

- (NSTableViewRowActionStyle)style
{
    if (!NS_EXTRA_ALLOCATED(NSTableViewRowAction, self))
        return NSTableViewRowActionStyleRegular;
    return NS_EXTRA(NSTableViewRowAction, self)->_style;
}

- (NSString *)title
{
    if (!NS_EXTRA_ALLOCATED(NSTableViewRowAction, self))
        return nil;
    return NS_EXTRA(NSTableViewRowAction, self)->_title;
}

- (void)setTitle:(NSString *)title
{
    if (NS_EXTRA_ALLOCATED(NSTableViewRowAction, self) &&
        NS_EXTRA(NSTableViewRowAction, self)->_title == title)
        return;
    NSString *copied = [title copy];
    [NS_EXTRA(NSTableViewRowAction, self)->_title release];
    NS_EXTRA(NSTableViewRowAction, self)->_title = copied;
}

- (NSColor *)backgroundColor
{
    if (!NS_EXTRA_ALLOCATED(NSTableViewRowAction, self))
        return nil;
    return NS_EXTRA(NSTableViewRowAction, self)->_backgroundColor;
}

- (void)setBackgroundColor:(NSColor *)backgroundColor
{
    NSTableViewRowActionStyle style = [self style];
    NSColor *next = backgroundColor != nil
        ? backgroundColor
        : defaultBackgroundColorForStyle(style);
    if (NS_EXTRA_ALLOCATED(NSTableViewRowAction, self) &&
        NS_EXTRA(NSTableViewRowAction, self)->_backgroundColor == next)
        return;
    NSColor *copied = [next copy];
    [NS_EXTRA(NSTableViewRowAction, self)->_backgroundColor release];
    NS_EXTRA(NSTableViewRowAction, self)->_backgroundColor = copied;
}

- (NSImage *)image
{
    if (!NS_EXTRA_ALLOCATED(NSTableViewRowAction, self))
        return nil;
    return NS_EXTRA(NSTableViewRowAction, self)->_image;
}

- (void)setImage:(NSImage *)image
{
    if (NS_EXTRA_ALLOCATED(NSTableViewRowAction, self) &&
        NS_EXTRA(NSTableViewRowAction, self)->_image == image)
        return;
    [image retain];
    [NS_EXTRA(NSTableViewRowAction, self)->_image release];
    NS_EXTRA(NSTableViewRowAction, self)->_image = image;
}

@end
