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

#import <AppKit/NSAccessibility.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSMutableParagraphStyle.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSWindowTab.h>
#import <AppKit/NSWindowTabGroup+Private.h>
#import "NSStringDrawer.h"
#import <AppKit/_NSWindowTabStripView.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSString.h>

@implementation _NSWindowTabStripView

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) != nil) {
        [self setAccessibilityElement: YES];
        [self setAccessibilityRole: NSAccessibilityTabGroupRole];
    }
    return self;
}

- (NSArray *) _windows {
    return [[[self window] _tabGroupIfMade] windows];
}

- (void) _tabsDidChange {
    [self setAccessibilityLabel: [NSString stringWithFormat: @"Tab bar, %lu tabs.",
                                                            (unsigned long) [[self _windows] count]]];
    [self setNeedsDisplay: YES];
}

// Equal widths. Both edges are floored, so neighbouring tabs share one.
- (NSRect) _rectForTabAtIndex: (NSUInteger) index count: (NSUInteger) count {
    NSRect bounds = [self bounds];
    CGFloat left = floor(NSWidth(bounds) * index / count);
    CGFloat right = floor(NSWidth(bounds) * (index + 1) / count);

    return NSMakeRect(NSMinX(bounds) + left, NSMinY(bounds), right - left, NSHeight(bounds));
}

- (void) drawRect: (NSRect) rect {
    NSArray *windows = [self _windows];
    NSUInteger count = [windows count];
    NSWindow *selected = [[[self window] _tabGroupIfMade] selectedWindow];
    NSGraphicsStyle *style = [self graphicsStyle];
    NSMutableParagraphStyle *paragraph = [[[NSMutableParagraphStyle alloc] init] autorelease];

    [paragraph setAlignment: NSCenterTextAlignment];
    [paragraph setLineBreakMode: NSLineBreakByTruncatingTail];
    [[NSColor windowBackgroundColor] setFill];
    NSRectFill([self bounds]);

    for (NSUInteger i = 0; i < count; i++) {
        NSWindow *window = [windows objectAtIndex: i];
        NSRect tab = [self _rectForTabAtIndex: i count: count];

        // The strip's own look is the lighter one; the style's selected look is darker than it.
        if (window == selected)
            [style drawTabStripInRect: NSInsetRect(tab, 1, 3)];
        else if (i > 0 && [windows objectAtIndex: i - 1] != selected) {
            [[NSColor separatorColor] setFill];
            NSRectFillUsingOperation(NSMakeRect(NSMinX(tab), NSMinY(tab) + 6, 1, NSHeight(tab) - 12),
                                     NSCompositingOperationSourceOver);
        }

        NSString *title = [[window tab] title];
        NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys:
                [NSFont systemFontOfSize: [NSFont smallSystemFontSize]], NSFontAttributeName,
                window == selected ? [NSColor controlTextColor] : [NSColor secondaryLabelColor],
                NSForegroundColorAttributeName, paragraph, NSParagraphStyleAttributeName, nil];
        NSAttributedString *label = [[[NSAttributedString alloc] initWithString: title
                                                                     attributes: attributes] autorelease];
        CGFloat height = [label size].height;
        CGFloat width = NSWidth(tab) - 16;

        // -drawInRect: does not truncate here.
        if (width > 0)
            [label _clipAndDrawInRect: NSMakeRect(NSMinX(tab) + 8, floor(NSMidY(tab) - height / 2), width, height)
                        lineBreakMode: NSLineBreakByTruncatingTail];
    }
}

// The group's window under the event, nil outside every tab.
- (NSWindow *) _windowForEvent: (NSEvent *) event {
    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
    NSArray *windows = [self _windows];
    NSUInteger count = [windows count];

    for (NSUInteger i = 0; i < count; i++) {
        if (NSMouseInRect(point, [self _rectForTabAtIndex: i count: count], [self isFlipped]))
            return [windows objectAtIndex: i];
    }
    return nil;
}

- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

// As on macOS the press selects, wherever the button is let go.
- (void) mouseDown: (NSEvent *) event {
    NSWindow *target = [self _windowForEvent: event];
    if (target == nil)
        return;

    // Selecting hides this window and runs application code, which may close any of these.
    [[self retain] autorelease];
    NSWindow *window = [[[self window] retain] autorelease];
    NSWindowTabGroup *group = [[[window _tabGroupIfMade] retain] autorelease];
    BOOL wasKey = [window isKeyWindow];

    [group setSelectedWindow: target];
    if (wasKey && target != window && [group selectedWindow] == target)
        [target makeKeyAndOrderFront: nil];
}

@end
