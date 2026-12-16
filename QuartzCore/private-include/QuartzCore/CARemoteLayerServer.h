// Copyright (C) 2026 Lubos Dolezel

#import <Foundation/NSObject.h>
#include <mach/port.h>
#include <stdint.h>

@class CALayer, CAContext;

@interface CARemoteLayerServer : NSObject

+ (instancetype) sharedServer;
@property(readonly) mach_port_t serverPort;

@end

@interface CARemoteLayerClient : NSObject {
  @private
    CAContext *_context;
}

- (instancetype) initWithServerPort: (mach_port_t) serverPort;
@property(readonly) uint32_t clientId;
@property(readonly) CAContext *context;
@property(retain) CALayer *layer;
- (void) invalidate;

@end
