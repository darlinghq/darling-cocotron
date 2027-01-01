/*
 * This file is part of Darling.
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifdef __OBJC__
#import <QuartzCore/CALayer.h>
#include <mach/port.h>
#include <stdint.h>

@interface CARemoteLayerServer : NSObject

+ (instancetype)sharedServer;
@property(readonly) mach_port_t serverPort;

@end

@interface CALayer (CARemoteLayerServer)
+ (CALayer *)layerWithRemoteClientId:(uint32_t)clientId;
@end
#endif
