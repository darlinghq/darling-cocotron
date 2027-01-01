/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

// Private, Mail links it: the view that highlights found text. It draws nothing here.
#import <AppKit/NSView.h>

@interface NSTextIndicatorOverlay : NSView
@end

@implementation NSTextIndicatorOverlay

// Nothing is masked because the overlay draws nothing here.
+ (void) setMaskReferenceClassNames: (id) names {
}

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]))
        [self setWantsLayer: YES];
    return self;
}

- (BOOL) isFlipped {
    return YES;
}

@end
