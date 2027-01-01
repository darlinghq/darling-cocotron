/*
 * This file is part of Darling.
 *
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Darling is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Darling.  If not, see <http://www.gnu.org/licenses/>.
 */

#import <QuartzCore/CADisplayLink.h>
#import <QuartzCore/CAMetalDisplayLink.h>
#import <QuartzCore/CAMetalDrawable.h>
#import <QuartzCore/CAMetalLayer.h>

// The display link retains its target, so it is given this object rather than the Metal display link,
// which can then go away without having been invalidated.
@interface CAMetalDisplayLinkTarget : NSObject {
@public
	CAMetalDisplayLink* _owner;
}
- (void)tick: (CADisplayLink*)link;
@end

@interface CAMetalDisplayLink (Private)
- (void)_tick: (CADisplayLink*)link;
@end

@implementation CAMetalDisplayLinkTarget

- (void)tick: (CADisplayLink*)link
{
	[_owner _tick: link];
}

@end

@implementation CAMetalDisplayLinkUpdate

@synthesize drawable = _drawable;
@synthesize targetTimestamp = _targetTimestamp;
@synthesize targetPresentationTimestamp = _targetPresentationTimestamp;

- (instancetype)_initWithDrawable: (id<CAMetalDrawable>)drawable timestamp: (CFTimeInterval)timestamp
{
	self = [super init];
	if (self != nil) {
		_drawable = [drawable retain];
		// the frame is shown as soon as it is ready, so the two times are the same
		_targetTimestamp = timestamp;
		_targetPresentationTimestamp = timestamp;
	}
	return self;
}

- (void)dealloc
{
	[_drawable release];
	[super dealloc];
}

@end

@implementation CAMetalDisplayLink

@synthesize delegate = _delegate;
@synthesize preferredFrameLatency = _preferredFrameLatency;

- (instancetype)initWithMetalLayer: (CAMetalLayer*)layer
{
	self = [super init];
	if (self != nil) {
		CAMetalDisplayLinkTarget* target = [CAMetalDisplayLinkTarget new];
		target->_owner = self;
		_target = target;
		_layer = [layer retain];
		_link = [[CADisplayLink displayLinkWithTarget: target selector: @selector(tick:)] retain];
		_preferredFrameLatency = 2;
	}
	return self;
}

- (void)dealloc
{
	[self invalidate];
	[_link release];
	[_target release];
	[super dealloc];
}

- (void)addToRunLoop: (NSRunLoop*)runLoop forMode: (NSRunLoopMode)mode
{
	[_link addToRunLoop: runLoop forMode: mode];
}

- (void)removeFromRunLoop: (NSRunLoop*)runLoop forMode: (NSRunLoopMode)mode
{
	[_link removeFromRunLoop: runLoop forMode: mode];
}

- (void)invalidate
{
	((CAMetalDisplayLinkTarget*)_target)->_owner = nil;
	[_link invalidate];
	[_layer release];
	_layer = nil;
}

- (CAFrameRateRange)preferredFrameRateRange
{
	return _link.preferredFrameRateRange;
}

- (void)setPreferredFrameRateRange: (CAFrameRateRange)range
{
	_link.preferredFrameRateRange = range;
}

- (BOOL)isPaused
{
	return _link.paused;
}

- (void)setPaused: (BOOL)paused
{
	_link.paused = paused;
}

- (void)_tick: (CADisplayLink*)link
{
	if (_delegate == nil) {
		return;
	}
	// no drawable, no update: there is nothing the delegate could draw into
	id<CAMetalDrawable> drawable = [_layer nextDrawable];
	if (drawable == nil) {
		return;
	}
	CAMetalDisplayLinkUpdate* update = [[CAMetalDisplayLinkUpdate alloc] _initWithDrawable: drawable timestamp: link.targetTimestamp];
	// the delegate may invalidate or release the link from inside the call
	[self retain];
	[_delegate metalDisplayLink: self needsUpdate: update];
	[update release];
	[self release];
}

@end
