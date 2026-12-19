// Copyright (C) 2026 Lubos Dolezel

#import <Foundation/Foundation.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CAContext.h>
#import <QuartzCore/CALayerHost.h>
#import <QuartzCore/CARemoteLayerClient.h>
#import <QuartzCore/CARemoteLayerServer.h>
#include <assert.h>
#include <mach/mach.h>
#include <stdio.h>

@interface CARemoteLayerServer (Test)
- (instancetype) _init;
@end

@interface CARemoteLayerClient (Test)
@property(readonly) CAContext *context;
@end

int main(void) {
    @autoreleasepool {
        CARemoteLayerServer *server = [CARemoteLayerServer sharedServer];
        assert(server && [CARemoteLayerServer sharedServer] == server);
        assert([[CARemoteLayerServer alloc] init] == nil);
        CARemoteLayerServer *facade = [[CARemoteLayerServer alloc] _init];
        assert(facade && facade != server && facade.serverPort == server.serverPort);
        [facade release];

        mach_port_type_t type = 0;
        assert(mach_port_type(mach_task_self(), server.serverPort, &type) == KERN_SUCCESS);
        assert((type & MACH_PORT_TYPE_SEND) && (type & MACH_PORT_TYPE_RECEIVE));
        assert([[CARemoteLayerClient alloc] initWithServerPort: MACH_PORT_NULL] == nil);

        // A live port without a matching server must not produce a local fallback context.
        mach_port_t unrelated = MACH_PORT_NULL;
        assert(mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &unrelated) == KERN_SUCCESS);
        assert(mach_port_insert_right(mach_task_self(), unrelated, unrelated, MACH_MSG_TYPE_MAKE_SEND) == KERN_SUCCESS);
        assert([[CARemoteLayerClient alloc] initWithServerPort: unrelated] == nil);
        mach_port_deallocate(mach_task_self(), unrelated);
        mach_port_mod_refs(mach_task_self(), unrelated, MACH_PORT_RIGHT_RECEIVE, -1);

        CARemoteLayerClient *first = [[CARemoteLayerClient alloc] initWithServerPort: server.serverPort];
        CARemoteLayerClient *second = [[CARemoteLayerClient alloc] initWithServerPort: server.serverPort];
        assert(first && second && first.clientId && second.clientId && first.clientId != second.clientId);
        CAContext *context = first.context;
        uint32_t identifier = first.clientId;
        assert(context && context.contextId == identifier && first.layer == nil);
        assert(second.context && second.context.contextId == second.clientId && second.layer == nil);

        CALayer *layer = [CALayer layer];
        first.layer = layer;
        assert(first.layer == layer && context.layer == layer && second.layer == nil);
        [context retain];
        [first invalidate];
        // Invalidation tears the client down: its context is released and no
        // layer is carried any more, but the client keeps its ID.
        assert(first.clientId == identifier && first.context == nil && first.layer == nil && context.layer == nil);
        first.layer = layer;
        assert(first.layer == nil && context.layer == nil);
        [context release];

        // +layerWithRemoteClientId: gives a host for a client's ID, also for an ID that was never issued.
        CALayer *host = [CALayer layerWithRemoteClientId: second.clientId];
        assert([host isKindOfClass: [CALayerHost class]] && ((CALayerHost *) host).contextId == second.clientId);
        host = [CALayer layerWithRemoteClientId: 0];
        assert([host isKindOfClass: [CALayerHost class]] && ((CALayerHost *) host).contextId == 0);
        [first release];
        [second release];
    }
    puts("PASS remote layer server port, client contexts, and layer lifecycle");
    return 0;
}
