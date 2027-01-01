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

#import <Foundation/NSObject.h>
#import <Foundation/NSRunLoop.h>
#import <QuartzCore/CABase.h>
#import <QuartzCore/CAFrameRateRange.h>

@class CADisplayLink, CAMetalLayer, CAMetalDisplayLink, CAMetalDisplayLinkUpdate;
@protocol CAMetalDrawable;

@protocol CAMetalDisplayLinkDelegate <NSObject>

- (void)metalDisplayLink:(CAMetalDisplayLink *)link needsUpdate:(CAMetalDisplayLinkUpdate *)update;

@end

@interface CAMetalDisplayLinkUpdate : NSObject {
@private
    id<CAMetalDrawable> _drawable;
    CFTimeInterval _targetTimestamp;
    CFTimeInterval _targetPresentationTimestamp;
}

@property(readonly, nonatomic) id<CAMetalDrawable> drawable;
@property(readonly, nonatomic) CFTimeInterval targetTimestamp;
@property(readonly, nonatomic) CFTimeInterval targetPresentationTimestamp;

@end

/* A display link which hands its delegate the next drawable of a Metal layer on each frame. */
@interface CAMetalDisplayLink : NSObject {
@private
    CAMetalLayer *_layer;
    CADisplayLink *_link;
    id _target;
    id<CAMetalDisplayLinkDelegate> _delegate;
    float _preferredFrameLatency;
}

- (instancetype)initWithMetalLayer:(CAMetalLayer *)layer;

- (void)addToRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
- (void)removeFromRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
- (void)invalidate;

@property(assign, nonatomic) id<CAMetalDisplayLinkDelegate> delegate;
@property(nonatomic) float preferredFrameLatency;
@property(nonatomic) CAFrameRateRange preferredFrameRateRange;
@property(getter=isPaused, nonatomic) BOOL paused;

@end
