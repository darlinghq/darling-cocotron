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

#import <Foundation/Foundation.h>
#import <QuartzCore/CADisplayLink.h>

@class NSScreen;

@interface CADisplayLink (AppKitRefreshRate)
#if __BLOCKS__
- (void)_setRefreshRateProvider:(double (^)(void))provider;
#endif /* __BLOCKS__ */
@end

// The callback target behind -[NSView displayLinkWithTarget:selector:] and
// -[NSWindow displayLinkWithTarget:selector:]: it forwards a frame to the real
// target while the owner (a view or a window, held weakly) is shown on a
// screen, and gives the link the refresh rate of that screen. For
// -[NSScreen displayLinkWithTarget:selector:] the owner is the screen, which is
// retained: AppKit replaces its screens when the displays change.
@interface _NSDisplayLinkTarget : NSObject {
    NSHashTable *_owner;
    NSScreen *_screen;
    id _target;
    SEL _selector;
}
- (instancetype)initWithOwner:(id)owner target:(id)target selector:(SEL)selector;
- (CADisplayLink *)displayLink;
- (void)frame:(CADisplayLink *)link;
- (double)refreshRate;
@end
