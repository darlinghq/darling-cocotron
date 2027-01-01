/*
 This file is part of Darling.

 Copyright (C) 2025 Darling Developers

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

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/CAMediaTiming.h>
#import <QuartzCore/LegacyIvarLayout.h>

// One kind of particle of a CAEmitterLayer. The renderer does not draw particles yet.
@interface CAEmitterCell : NSObject <NSCopying, NSSecureCoding, CAMediaTiming> {
    NS_LEGACY_IVAR_PAD(_legacyPadCAEmitterCell, 12)
    NS_EXTRA_IVARS_BEGIN(CAEmitterCell)
        NSMutableDictionary *_values;
        NSMutableDictionary *_undefinedKeyValues;
    NS_EXTRA_IVARS_END(CAEmitterCell)
}

+ (instancetype) emitterCell;
+ (id) defaultValueForKey: (NSString *) key;
- (BOOL) shouldArchiveValueForKey: (NSString *) key;

@property (copy) NSString *name;
@property (getter=isEnabled) BOOL enabled;
@property (copy) NSArray<CAEmitterCell *> *emitterCells;
@property (copy) NSDictionary *style;

@property (strong) id contents;
@property CGRect contentsRect;
@property CGColorRef color;
@property (copy) NSString *minificationFilter;
@property (copy) NSString *magnificationFilter;

@property float birthRate;
@property float lifetime;
@property float lifetimeRange;
@property CGFloat emissionLatitude;
@property CGFloat emissionLongitude;
@property CGFloat emissionRange;
@property CGFloat velocity;
@property CGFloat velocityRange;
@property CGFloat xAcceleration;
@property CGFloat yAcceleration;
@property CGFloat zAcceleration;
@property CGFloat scale;
@property CGFloat scaleRange;
@property CGFloat scaleSpeed;
@property CGFloat spin;
@property CGFloat spinRange;
@property float redRange;
@property float greenRange;
@property float blueRange;
@property float alphaRange;
@property float redSpeed;
@property float greenSpeed;
@property float blueSpeed;
@property float alphaSpeed;
@property CGFloat contentsScale;
@property float minificationFilterBias;

@end
