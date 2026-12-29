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

#import <QuartzCore/CAReplicatorLayer.h>

// The properties are stored, with their documented defaults; the layer is not replicated yet.
@implementation CAReplicatorLayer

@synthesize instanceCount = _instanceCount;
@synthesize preservesDepth = _preservesDepth;
@synthesize instanceDelay = _instanceDelay;
@synthesize instanceTransform = _instanceTransform;
@synthesize instanceColor = _instanceColor;
@synthesize instanceRedOffset = _instanceRedOffset;
@synthesize instanceGreenOffset = _instanceGreenOffset;
@synthesize instanceBlueOffset = _instanceBlueOffset;
@synthesize instanceAlphaOffset = _instanceAlphaOffset;

- (instancetype) init {
    if ((self = [super init])) {
        _instanceCount = 1;
        _instanceTransform = CATransform3DIdentity;
        _instanceColor = CGColorCreateGenericGray(1, 1);
    }
    return self;
}

- (void) dealloc {
    CGColorRelease(_instanceColor);
    [super dealloc];
}

- (CGColorRef) instanceColor {
    return _instanceColor;
}

- (void) setInstanceColor: (CGColorRef) color {
    CGColorRetain(color);
    CGColorRelease(_instanceColor);
    _instanceColor = color;
}

@end
