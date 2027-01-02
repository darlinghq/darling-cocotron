/*
 * This file is part of Darling.
 *
 * Copyright (C) 2027 Lubos Dolezel
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSDraggingItem.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSView.h>

static inline NSImage *NSDraggingImageOfViewRect(NSView *view, NSRect bounds)
{
    if (view == nil || NSIsEmptyRect(bounds))
        return nil;
    NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect: bounds];
    if (bitmap == nil)
        return nil;
    [view cacheDisplayInRect: bounds toBitmapImageRep: bitmap];
    NSImage *image = [[[NSImage alloc] initWithSize: bounds.size] autorelease];
    [image addRepresentation: bitmap];
    return image;
}

// Where -dragImage:at:offset:event:pasteboard:source:slideBack: has to place an image in a flipped view: it takes the lower left corner.
// The offset a program returns with a drag image moves the image's centre away from the pointer, upwards if y is positive.
static inline NSPoint NSDraggingImageOriginInFlippedView(NSPoint pointer, NSSize size, NSPoint offset)
{
    return NSMakePoint(pointer.x + offset.x - size.width / 2, pointer.y - offset.y + size.height / 2);
}

static inline void NSAddViewDraggingImageComponent(NSMutableArray *components, NSView *view,
                                                  NSView *container, NSDraggingImageComponentKey key)
{
    if (view == nil || [view isHidden])
        return;
    NSImage *image = NSDraggingImageOfViewRect(view, [view bounds]);
    if (image == nil)
        return;
    NSDraggingImageComponent *component = [NSDraggingImageComponent draggingImageComponentWithKey: key];
    [component setContents: image];
    [component setFrame: [container convertRect: [view bounds] fromView: view]];
    [components addObject: component];
}
