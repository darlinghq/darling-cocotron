// Copyright (C) 2026 Lubos Dolezel
//
// Internal interfaces between CARemoteLayer.m, CAContext.m and CALayerHost.m.
// The public classes are declared in CARemoteLayerServer.h and
// CARemoteLayerClient.h.

#import <Foundation/NSObject.h>
#import <QuartzCore/CAContext.h>
#import <QuartzCore/CALayerHost.h>
#import <QuartzCore/CARemoteLayerClient.h>
#import <QuartzCore/CARemoteLayerServer.h>
#include <mach/port.h>
#include <stdint.h>

@interface CARemoteLayerServer ()
// The process's server facade; -init refuses, +sharedServer is the way in.
- (instancetype)_init;
@end

@interface CARemoteLayerClient ()
// The remote context that carries the client's layer, until -invalidate.
@property(readonly) CAContext *context;
@end

@interface CAContext (RemoteLayerPort)
// A send right to the remote context's port, to be released by the caller.
- (mach_port_t)_copyLayerContextPort;
// Creates a remote context whose ID the server behind the port issues.
- (instancetype)_initRemoteWithServerPort:(mach_port_t)serverPort;
@end

@interface CALayerHost (RemoteLayerPort)
// Takes ownership of the send right, if present.
- (void)_setRemoteLayerPort:(mach_port_t)port contextId:(CAContextID)contextId;
@end
