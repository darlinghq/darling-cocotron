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

// The methods through which CoreAutoLayout's engine (DarlingLayoutItem.h) reaches AppKit's
// views and layout guides. They forward to the public methods, so subclass overrides are seen.
#import <AppKit/NSClipView.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSLayoutGuide.h>
#import <AppKit/NSView.h>
#import "NSViewLayoutInternal.h"

@interface NSView (DarlingLayoutHost)
- (BOOL) _layoutIsFlipped;
- (BOOL) _layoutIgnoresBoundsOrigin;
@end

@implementation NSView (DarlingLayoutHost)

- (BOOL) _layoutIsFlipped {
    return [self isFlipped];
}

- (BOOL) _layoutIsRightToLeft {
    return [self userInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft;
}

- (BOOL) _layoutIsDescendantOf: (NSView *) view {
    return [self isDescendantOf: view];
}

- (NSLayoutPriority) _layoutHuggingPriorityForAxis: (NSInteger) axis {
    return [self contentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) axis];
}

- (NSLayoutPriority) _layoutCompressionPriorityForAxis: (NSInteger) axis {
    return [self contentCompressionResistancePriorityForOrientation: (NSLayoutConstraintOrientation) axis];
}

- (CGFloat) _layoutFirstBaselineOffsetFromTop {
    return [self firstBaselineOffsetFromTop];
}

- (CGFloat) _layoutLastBaselineOffsetFromBottom {
    return [self lastBaselineOffsetFromBottom];
}

- (BOOL) _layoutIgnoresBoundsOrigin {
    return NO;
}

@end

// A clip view's bounds origin is its scroll position.
@interface NSClipView (DarlingLayoutHost)
@end

@implementation NSClipView (DarlingLayoutHost)

- (BOOL) _layoutIgnoresBoundsOrigin {
    return YES;
}

@end

// A control has the size of its cell, whose own setters do not tell the control of a change.
// Test: tests/appkit-layout-cell-size-change.m
@interface NSControl (DarlingLayoutHost)
@end

@implementation NSControl (DarlingLayoutHost)

- (BOOL) _layoutSizeChangesSilently {
    return YES;
}

@end

// Defined in NSLayoutGuide.m.
@interface NSLayoutGuide (DarlingLayoutFrame)
- (void) setFrame: (NSRect) frame;
@end

@implementation NSLayoutGuide (DarlingLayoutHost)

- (void) _layoutSetFrame: (NSRect) frame {
    [self setFrame: frame];
}

// Insets wider than the view give a safe area guide a negative size (macOS 26.7.3).
- (BOOL) _layoutHasSizeFloor {
    NSView *owner = [self owningView];
    return ![owner _isSafeAreaGuide: self];
}

@end
