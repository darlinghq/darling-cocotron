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

#import <AppKit/NSLayoutGuide.h>
#import <AppKit/NSView.h>
#import <AppKit/NSLayoutAnchor.h>
#import "../CoreAutoLayout/DarlingLayoutEngine.h"

@implementation NSLayoutGuide

- (instancetype) init {
    self = [super init];
    if (self) {
        _frame = NSZeroRect;
        _owningView = nil;
        _identifier = nil;
    }
    return self;
}

- (void) dealloc {
    [_identifier release];
    [super dealloc];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    self = [super init];
    if (self) {
        if ([coder allowsKeyedCoding]) {
            _frame = [coder decodeRectForKey: @"NSFrame"];
            // Observed on macOS 26.1: an archived layout guide keeps its identifier under NSLayoutGuideIdentifier.
            // Test: tests/appkit-nib-view-layout-guides.m
            _identifier = [[coder decodeObjectForKey: @"NSLayoutGuideIdentifier"] copy];
        } else {
            _frame = NSZeroRect;
            _identifier = nil;
        }
        _owningView = nil;
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        [coder encodeRect: _frame forKey: @"NSFrame"];
        [coder encodeObject: _identifier forKey: @"NSLayoutGuideIdentifier"];
    }
}

- (NSView *) owningView {
    return _owningView;
}

- (void) setOwningView: (NSView *) view {
    _owningView = view;
}

- (NSString *) identifier {
    return _identifier;
}

- (void) setIdentifier: (NSString *) identifier {
    if (_identifier != identifier) {
        [_identifier release];
        _identifier = [identifier copy];
    }
}

- (NSRect) frame {
    return _frame;
}

- (void) setFrame: (NSRect) frame {
    _frame = frame;
}

- (BOOL) hasAmbiguousLayout {
    return DarlingLayoutHasAmbiguity(self, nil);
}

- (NSArray *) constraintsAffectingLayoutForOrientation: (NSLayoutConstraintOrientation) orientation {
    return DarlingLayoutAffectingConstraints(self, nil, orientation);
}

- (NSLayoutDimension *) widthAnchor {
    return [[[NSLayoutDimension alloc] initWithItem: self attribute: NSLayoutAttributeWidth] autorelease];
}

- (NSLayoutDimension *) heightAnchor {
    return [[[NSLayoutDimension alloc] initWithItem: self attribute: NSLayoutAttributeHeight] autorelease];
}

- (NSLayoutXAxisAnchor *) leadingAnchor {
    return [[[NSLayoutXAxisAnchor alloc] initWithItem: self attribute: NSLayoutAttributeLeading] autorelease];
}

- (NSLayoutXAxisAnchor *) trailingAnchor {
    return [[[NSLayoutXAxisAnchor alloc] initWithItem: self attribute: NSLayoutAttributeTrailing] autorelease];
}

- (NSLayoutXAxisAnchor *) leftAnchor {
    return [[[NSLayoutXAxisAnchor alloc] initWithItem: self attribute: NSLayoutAttributeLeft] autorelease];
}

- (NSLayoutXAxisAnchor *) rightAnchor {
    return [[[NSLayoutXAxisAnchor alloc] initWithItem: self attribute: NSLayoutAttributeRight] autorelease];
}

- (NSLayoutXAxisAnchor *) centerXAnchor {
    return [[[NSLayoutXAxisAnchor alloc] initWithItem: self attribute: NSLayoutAttributeCenterX] autorelease];
}

- (NSLayoutYAxisAnchor *) topAnchor {
    return [[[NSLayoutYAxisAnchor alloc] initWithItem: self attribute: NSLayoutAttributeTop] autorelease];
}

- (NSLayoutYAxisAnchor *) bottomAnchor {
    return [[[NSLayoutYAxisAnchor alloc] initWithItem: self attribute: NSLayoutAttributeBottom] autorelease];
}

- (NSLayoutYAxisAnchor *) centerYAnchor {
    return [[[NSLayoutYAxisAnchor alloc] initWithItem: self attribute: NSLayoutAttributeCenterY] autorelease];
}

@end
