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

#import <QuartzCore/CALayer.h>

CA_EXPORT NSString *const kCAScrollNone;
CA_EXPORT NSString *const kCAScrollVertically;
CA_EXPORT NSString *const kCAScrollHorizontally;
CA_EXPORT NSString *const kCAScrollBoth;

@interface CAScrollLayer : CALayer
@property(copy) NSString *scrollMode;
- (void) scrollToPoint: (CGPoint) point;
- (void) scrollToRect: (CGRect) rect;
@end

@interface CALayer (CALayerScrolling)
@property(readonly) CGRect visibleRect;
- (void) scrollPoint: (CGPoint) point;
- (void) scrollRectToVisible: (CGRect) rect;
@end
