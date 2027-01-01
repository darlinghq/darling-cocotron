/*
 This file is part of Darling.

 Copyright (C) 2026 Darling contributors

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

// -accessibilityHitTest: of AppKit's classes

#import "NSAccessibilityServer.h"
#import <AppKit/NSAccessibility.h>
#import <AppKit/NSAccessibilityElement.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSCell.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSDisplay.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow.h>

@implementation NSView (NSAccessibilityHitTest)

// The window has found this view, so no subview is at the point. Elements that are not views can be.
- (id) accessibilityHitTest: (NSPoint) point {
    for (id child in [[self accessibilityChildren] reverseObjectEnumerator]) {
        NSRect frame;
        if ([child isKindOfClass: [NSView class]] || [child isKindOfClass: [NSCell class]] ||
            !_NSAccessibilityGetFrame(child, &frame) || !NSPointInRect(point, frame))
            continue;
        id hit = [child respondsToSelector: @selector(accessibilityHitTest:)] ? [child accessibilityHitTest: point] : child;
        if (hit != nil)
            return hit;
    }
    return NSAccessibilityUnignoredAncestor(self);
}

@end

@implementation NSControl (NSAccessibilityHitTest)

- (id) accessibilityHitTest: (NSPoint) point {
    NSCell *cell = [self isAccessibilityElement] ? nil : [self cell];
    return cell != nil ? [cell accessibilityHitTest: point] : [super accessibilityHitTest: point];
}

@end

@implementation NSCell (NSAccessibilityHitTest)

- (id) accessibilityHitTest: (NSPoint) point {
    return NSAccessibilityUnignoredAncestor(self);
}

@end

@implementation NSAccessibilityElement (NSAccessibilityHitTest)

- (id) accessibilityHitTest: (NSPoint) point {
    return NSAccessibilityUnignoredAncestor(self);
}

@end

@implementation NSWindow (NSAccessibilityHitTest)

- (id) accessibilityHitTest: (NSPoint) point {
    NSView *view = [_backgroundView hitTest: [self convertPointFromScreen: point]];
    // QUIRK: in a control that is being edited the point is in its editor, a subview, but the control answers.
    // Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-accessibility-hit-test.m
    NSView *control = view;
    while (control != nil && ![control isKindOfClass: [NSControl class]])
        control = [control superview];
    if ([(NSControl *) control currentEditor] != nil)
        view = control;
    id hit = [view accessibilityHitTest: point];
    return hit != nil ? hit : self;
}

@end

@implementation NSApplication (NSAccessibilityHitTest)

- (id) accessibilityHitTest: (NSPoint) point {
    // From front to back, with the panels that -orderedWindows leaves out
    for (NSNumber *number in [[NSDisplay currentDisplay] orderedWindowNumbers]) {
        NSWindow *window = [self windowWithWindowNumber: [number integerValue]];
        if ([window isVisible] && NSPointInRect(point, [window frame]) && [[self windows] containsObject: window])
            return [window accessibilityHitTest: point];
    }
    return nil;
}

@end
