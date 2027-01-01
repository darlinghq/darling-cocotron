/*
 * This file is part of Darling.
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifdef __OBJC__
#import <Foundation/NSObject.h>
#include <mach/port.h>
#include <stdint.h>

@class CALayer;

@interface CARemoteLayerClient : NSObject {
@private
    id _impl;
}

- (instancetype)initWithServerPort:(mach_port_t)port;
@property(readonly) uint32_t clientId;
@property(retain) CALayer *layer;
- (void)invalidate;

@end
#endif
