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

#import <QuartzCore/CAAnimation.h>
#import <QuartzCore/LegacyIvarLayout.h>

// Animates along a damped spring (mass on a spring with a damper) from
// fromValue to toValue instead of a timing function. Time is in seconds
// since the animation began; set duration to settlingDuration to let the
// spring come to rest.
#define _NS_SIDE_CASpringAnimation 0, 1,
@interface CASpringAnimation : CABasicAnimation {
    NS_EXTRA_IVARS_BEGIN(CASpringAnimation)
        CGFloat _mass;
        CGFloat _stiffness;
        CGFloat _damping;
        CGFloat _initialVelocity;
    NS_SIDE_IVARS_END(CASpringAnimation)
}

@property CGFloat mass;            // default 1; a value <= 0 resets it to 1
@property CGFloat stiffness;       // default 100; a value <= 0 resets it to 100
@property CGFloat damping;         // default 10; a negative value resets it to 10
@property CGFloat initialVelocity; // default 0, in fromValue-to-toValue distances per second
@property(readonly) CFTimeInterval settlingDuration; // FLT_MAX for an undamped spring

// A spring of mass 1 with the period perceptualDuration (in seconds) when undamped. bounce is 1 for no damping,
// 0 for critical damping and less than 0, down to -1, for overdamping. Sets duration to settlingDuration.
- (instancetype) initWithPerceptualDuration: (CFTimeInterval) perceptualDuration
                                     bounce: (CGFloat) bounce API_AVAILABLE(macos(14.0));

// Both follow from mass, stiffness and damping.
@property(readonly) CFTimeInterval perceptualDuration API_AVAILABLE(macos(14.0));
@property(readonly) CGFloat bounce API_AVAILABLE(macos(14.0));

@end
