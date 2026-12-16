/*
 * This file is part of Darling.
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// The legacy server assigns IDs to CAContext endpoints. CALayerHost uses
// the same frame subscription as other contexts, through a transferred send right.
#import <QuartzCore/CARemoteLayerClient.h>
#import <QuartzCore/CARemoteLayerServer.h>
#import <QuartzCore/CAContext.h>
#import <QuartzCore/CALayerHost.h>
#import <CoreFoundation/CFDictionary.h>
#import "CARemoteContextProtocol.h"
#include <dispatch/dispatch.h>
#include <mach/mach.h>
#include <pthread.h>
#include <stdlib.h>
#include <unistd.h>

@interface CAContext (RemoteLayerPort)
- (mach_port_t)_copyLayerContextPort;
@end

@interface CALayerHost (RemoteLayerPort)
// Takes ownership of the send right, if present.
- (void)_setRemoteLayerPort:(mach_port_t)port contextId:(CAContextID)contextId;
@end

enum {
    registerLayerId = 19040,
    unregisterLayerId,
    remoteLayerReplyId,
    remoteLayerVersion = 1,
    remoteLayerTimeout = 1000
};

typedef struct {
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t context;
    uint32_t version;
    uint32_t clientId;
} LayerRequest;

typedef struct {
    mach_msg_header_t header;
    uint32_t clientId;
} LayerReply;

static pthread_mutex_t layerRegistryLock = PTHREAD_MUTEX_INITIALIZER;
static CFMutableDictionaryRef layerRegistry;
static mach_port_t sharedLayerPort;

static const void *layerKey(uint32_t clientId) {
    return (const void *)(uintptr_t)clientId;
}

static mach_port_t storedPort(uint32_t clientId) {
    return (mach_port_t)(uintptr_t)CFDictionaryGetValue(layerRegistry, layerKey(clientId));
}

// A context port may have died without a client sending an explicit unregister.
static void pruneDeadContexts(void) {
    CFIndex count = CFDictionaryGetCount(layerRegistry);
    if (count == 0) return;
    const void **keys = malloc((size_t)count * sizeof(*keys));
    if (keys == NULL) return;
    CFDictionaryGetKeysAndValues(layerRegistry, keys, NULL);
    for (CFIndex index = 0; index < count; index++) {
        mach_port_t port = storedPort((uint32_t)(uintptr_t)keys[index]);
        mach_port_type_t type = 0;
        if (mach_port_type(mach_task_self(), port, &type) != KERN_SUCCESS || !(type & MACH_PORT_TYPE_SEND)) {
            CFDictionaryRemoveValue(layerRegistry, keys[index]);
            mach_port_deallocate(mach_task_self(), port);
        }
    }
    free(keys);
}

static uint32_t registerLayer(mach_port_t port) {
    pthread_mutex_lock(&layerRegistryLock);
    pruneDeadContexts();
    uint32_t clientId;
    do {
        clientId = arc4random();
    } while (clientId == 0 || storedPort(clientId) != MACH_PORT_NULL);
    CFDictionarySetValue(layerRegistry, layerKey(clientId), (const void *)(uintptr_t)port);
    pthread_mutex_unlock(&layerRegistryLock);
    return clientId;
}

static void unregisterLayer(uint32_t clientId, mach_port_t port) {
    pthread_mutex_lock(&layerRegistryLock);
    if (clientId != 0 && storedPort(clientId) == port) {
        CFDictionaryRemoveValue(layerRegistry, layerKey(clientId));
        mach_port_deallocate(mach_task_self(), port);
    }
    pthread_mutex_unlock(&layerRegistryLock);
}

static mach_port_t copyLayerPort(uint32_t clientId) {
    if (clientId == 0) return MACH_PORT_NULL;
    pthread_mutex_lock(&layerRegistryLock);
    mach_port_t port = layerRegistry != NULL ? storedPort(clientId) : MACH_PORT_NULL;
    if (port != MACH_PORT_NULL && mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_SEND, 1) != KERN_SUCCESS) {
        CFDictionaryRemoveValue(layerRegistry, layerKey(clientId));
        mach_port_deallocate(mach_task_self(), port);
        port = MACH_PORT_NULL;
    }
    pthread_mutex_unlock(&layerRegistryLock);
    return port;
}

static void handleLayerRequests(void *context) {
    mach_port_t port = (mach_port_t)(uintptr_t)context;
    for (;;) {
        struct {
            LayerRequest request;
            mach_msg_max_trailer_t trailer;
        } buffer;
        mach_msg_header_t *header = &buffer.request.header;
        mach_msg_return_t result = mach_msg(header, CA_REMOTE_RECEIVE_OPTIONS, 0,
                                            sizeof(buffer), port, 0, MACH_PORT_NULL);
        if (result == MACH_RCV_TOO_LARGE) continue;
        if (result != MACH_MSG_SUCCESS) return;

        LayerRequest *request = &buffer.request;
        if (header->msgh_size != sizeof(*request) || !(header->msgh_bits & MACH_MSGH_BITS_COMPLEX) ||
                request->body.msgh_descriptor_count != 1 || request->context.type != MACH_MSG_PORT_DESCRIPTOR ||
                request->context.disposition != MACH_MSG_TYPE_PORT_SEND || !MACH_PORT_VALID(request->context.name) ||
                request->version != remoteLayerVersion ||
                (header->msgh_id != registerLayerId && header->msgh_id != unregisterLayerId) ||
                MACH_MSGH_BITS_REMOTE(header->msgh_bits) != MACH_MSG_TYPE_PORT_SEND_ONCE) {
            mach_msg_destroy(header);
            continue;
        }

        const mach_msg_audit_trailer_t *trailer = (const void *)((const uint8_t *)header + round_msg(header->msgh_size));
        if (trailer->msgh_trailer_size < sizeof(*trailer) ||
                (trailer->msgh_audit.val[1] != geteuid() && trailer->msgh_audit.val[1] != 0)) {
            mach_msg_destroy(header);
            continue;
        }

        mach_port_t layer = request->context.name;
        uint32_t clientId;
        if (header->msgh_id == registerLayerId) {
            clientId = registerLayer(layer);
        } else {
            clientId = request->clientId;
            unregisterLayer(clientId, layer);
            mach_port_deallocate(mach_task_self(), layer);
        }

        LayerReply reply = {0};
        reply.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND_ONCE, 0);
        reply.header.msgh_size = sizeof(reply);
        reply.header.msgh_remote_port = header->msgh_remote_port;
        reply.header.msgh_id = remoteLayerReplyId;
        reply.clientId = clientId;
        if (mach_msg(&reply.header, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof(reply), 0,
                     MACH_PORT_NULL, 0, MACH_PORT_NULL) != MACH_MSG_SUCCESS) {
            mach_port_deallocate(mach_task_self(), header->msgh_remote_port);
            if (header->msgh_id == registerLayerId) unregisterLayer(clientId, layer);
        }
    }
}

static uint32_t requestLayer(mach_port_t server, mach_msg_id_t operation, mach_port_t layer, uint32_t clientId) {
    mach_port_t receive = MACH_PORT_NULL;
    if (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &receive) != KERN_SUCCESS) return 0;
    LayerRequest request = {0};
    request.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE) | MACH_MSGH_BITS_COMPLEX;
    request.header.msgh_size = sizeof(request);
    request.header.msgh_remote_port = server;
    request.header.msgh_local_port = receive;
    request.header.msgh_id = operation;
    request.body.msgh_descriptor_count = 1;
    request.context.name = layer;
    request.context.disposition = MACH_MSG_TYPE_COPY_SEND;
    request.context.type = MACH_MSG_PORT_DESCRIPTOR;
    request.version = remoteLayerVersion;
    request.clientId = clientId;

    struct {
        LayerReply reply;
        mach_msg_max_trailer_t trailer;
    } answer;
    uint32_t assigned = 0;
    if (mach_msg(&request.header, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof(request), 0,
                 MACH_PORT_NULL, remoteLayerTimeout, MACH_PORT_NULL) == MACH_MSG_SUCCESS &&
            mach_msg(&answer.reply.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof(answer),
                     receive, remoteLayerTimeout, MACH_PORT_NULL) == MACH_MSG_SUCCESS) {
        if (answer.reply.header.msgh_id == remoteLayerReplyId &&
                answer.reply.header.msgh_size == sizeof(LayerReply) &&
                !(answer.reply.header.msgh_bits & MACH_MSGH_BITS_COMPLEX))
            assigned = answer.reply.clientId;
        mach_msg_destroy(&answer.reply.header);
    }
    mach_port_mod_refs(mach_task_self(), receive, MACH_PORT_RIGHT_RECEIVE, -1);
    return assigned;
}

@implementation CARemoteLayerServer

+ (instancetype)sharedServer {
    static CARemoteLayerServer *singleton;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        mach_port_t port = MACH_PORT_NULL;
        if (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port) != KERN_SUCCESS) return;
        if (mach_port_insert_right(mach_task_self(), port, port, MACH_MSG_TYPE_MAKE_SEND) != KERN_SUCCESS) {
            mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
            return;
        }
        dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_MACH_RECV, port, 0,
            dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
        if (source == NULL) {
            mach_port_destroy(mach_task_self(), port);
            return;
        }
        pthread_mutex_lock(&layerRegistryLock);
        layerRegistry = CFDictionaryCreateMutable(kCFAllocatorSystemDefault, 0, NULL, NULL);
        pthread_mutex_unlock(&layerRegistryLock);
        if (layerRegistry == NULL) {
            dispatch_source_cancel(source);
            dispatch_resume(source);
            dispatch_release(source);
            mach_port_destroy(mach_task_self(), port);
            return;
        }
        sharedLayerPort = port;
        singleton = [[self alloc] init];
        dispatch_set_context(source, (void *)(uintptr_t)port);
        dispatch_source_set_event_handler_f(source, handleLayerRequests);
        dispatch_resume(source);
    });
    return singleton;
}

- (mach_port_t)serverPort {
    return sharedLayerPort;
}

@end

@interface DARemoteLayerClientState : NSObject {
@public
    CAContext *context;
    mach_port_t server;
    uint32_t clientId;
}
@end

@implementation DARemoteLayerClientState
- (void)dealloc {
    [context release];
    if (MACH_PORT_VALID(server)) mach_port_deallocate(mach_task_self(), server);
    [super dealloc];
}
@end

@implementation CARemoteLayerClient

- (instancetype)initWithServerPort:(mach_port_t)port {
    self = [super init];
    if (self == nil) return nil;
    DARemoteLayerClientState *state = [[DARemoteLayerClientState alloc] init];
    _impl = state;
    if (state == nil) {
        [self release];
        return nil;
    }
    if (!MACH_PORT_VALID(port) || mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_SEND, 1) != KERN_SUCCESS) {
        [self release];
        return nil;
    }
    state->server = port;
    state->context = [[CAContext remoteContext] retain];
    mach_port_t layer = [state->context _copyLayerContextPort];
    if (MACH_PORT_VALID(layer)) {
        state->clientId = requestLayer(state->server, registerLayerId, layer, 0);
        mach_port_deallocate(mach_task_self(), layer);
    }
    if (state->clientId == 0) {
        [self release];
        return nil;
    }
    return self;
}

- (void)dealloc {
    [self invalidate];
    [_impl release];
    [super dealloc];
}

- (uint32_t)clientId {
    DARemoteLayerClientState *state = _impl;
    return state != nil ? state->clientId : 0;
}

- (CALayer *)layer {
    DARemoteLayerClientState *state = _impl;
    return state != nil ? [state->context layer] : nil;
}

- (void)setLayer:(CALayer *)layer {
    DARemoteLayerClientState *state = _impl;
    if (state != nil) [state->context setLayer:layer];
}

- (void)invalidate {
    DARemoteLayerClientState *state = _impl;
    if (state == nil || state->context == nil) return;
    mach_port_t layer = [state->context _copyLayerContextPort];
    if (state->clientId != 0 && MACH_PORT_VALID(layer))
        requestLayer(state->server, unregisterLayerId, layer, state->clientId);
    if (MACH_PORT_VALID(layer)) mach_port_deallocate(mach_task_self(), layer);
    [state->context invalidate];
    [state->context release];
    state->context = nil;
}

@end

@implementation CALayer (CARemoteLayerServer)

+ (CALayer *)layerWithRemoteClientId:(uint32_t)clientId {
    CALayerHost *host = [CALayerHost layer];
    [host _setRemoteLayerPort:copyLayerPort(clientId) contextId:clientId];
    return host;
}

@end
