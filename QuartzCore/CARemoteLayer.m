/*
 * This file is part of Darling.
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// CARemoteLayerServer and CARemoteLayerClient. The server owns one Mach port
// per process. A client asks it for a context ID, creates a remote CAContext
// under that ID (frames reach hosts as for any remote context), and registers the
// context's port with the server, so that +layerWithRemoteClientId: can build a
// CALayerHost that subscribes through the transferred send right.
#import <QuartzCore/CARemoteLayerClient.h>
#import <QuartzCore/CARemoteLayerServer.h>
#import <QuartzCore/CARemoteLayerPrivate.h>
#import <QuartzCore/CAContext.h>
#import <QuartzCore/CALayerHost.h>
#import <CoreFoundation/CFDictionary.h>
#import "CARemoteContextProtocol.h"
#include <dispatch/dispatch.h>
#include <mach/mach.h>
#include <pthread.h>
#include <stdlib.h>
#include <unistd.h>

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

// Records a context's port under the ID the server issued for it. Returns 0
// for an unusable or already taken ID.
static uint32_t registerLayer(uint32_t clientId, mach_port_t port) {
    pthread_mutex_lock(&layerRegistryLock);
    pruneDeadContexts();
    if (clientId == 0 || storedPort(clientId) != MACH_PORT_NULL)
        clientId = 0;
    else
        CFDictionarySetValue(layerRegistry, layerKey(clientId), (const void *)(uintptr_t)port);
    pthread_mutex_unlock(&layerRegistryLock);
    return clientId;
}

// A fresh nonzero ID that no registered context uses.
static uint32_t newContextID(void) {
    pthread_mutex_lock(&layerRegistryLock);
    uint32_t clientId;
    do {
        clientId = arc4random();
    } while (clientId == 0 || storedPort(clientId) != MACH_PORT_NULL);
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

static BOOL sendReply(mach_msg_header_t *reply, mach_msg_size_t size, mach_port_t replyPort, mach_msg_id_t id) {
    reply->msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND_ONCE, 0);
    reply->msgh_size = size;
    reply->msgh_remote_port = replyPort;
    reply->msgh_id = id;
    if (mach_msg(reply, MACH_SEND_MSG | MACH_SEND_TIMEOUT, size, 0,
                 MACH_PORT_NULL, 0, MACH_PORT_NULL) != MACH_MSG_SUCCESS) {
        mach_port_deallocate(mach_task_self(), replyPort);
        return NO;
    }
    return YES;
}

// A plain request for a context ID: no port is transferred.
static void handleContextIDRequest(const CARemoteContextIDRequest *request) {
    const mach_msg_header_t *header = &request->header;
    if (header->msgh_size != sizeof(*request) || (header->msgh_bits & MACH_MSGH_BITS_COMPLEX) ||
            header->msgh_voucher_port != MACH_PORT_NULL || request->version != CA_REMOTE_PROTOCOL_VERSION ||
            MACH_MSGH_BITS_REMOTE(header->msgh_bits) != MACH_MSG_TYPE_PORT_SEND_ONCE ||
            !MACH_PORT_VALID(header->msgh_remote_port)) {
        mach_msg_destroy((mach_msg_header_t *)header);
        return;
    }
    CARemoteContextIDReply reply = {0};
    reply.version = CA_REMOTE_PROTOCOL_VERSION;
    reply.contextId = newContextID();
    sendReply(&reply.header, sizeof(reply), header->msgh_remote_port, kCARemoteReplyContextID);
}

static void handleLayerRegistration(LayerRequest *request) {
    mach_msg_header_t *header = &request->header;
    if (header->msgh_size != sizeof(*request) || !(header->msgh_bits & MACH_MSGH_BITS_COMPLEX) ||
            request->body.msgh_descriptor_count != 1 || request->context.type != MACH_MSG_PORT_DESCRIPTOR ||
            request->context.disposition != MACH_MSG_TYPE_PORT_SEND || !MACH_PORT_VALID(request->context.name) ||
            request->version != remoteLayerVersion ||
            MACH_MSGH_BITS_REMOTE(header->msgh_bits) != MACH_MSG_TYPE_PORT_SEND_ONCE) {
        mach_msg_destroy(header);
        return;
    }

    const mach_msg_audit_trailer_t *trailer = (const void *)((const uint8_t *)header + round_msg(header->msgh_size));
    if (trailer->msgh_trailer_size < sizeof(*trailer) ||
            (trailer->msgh_audit.val[1] != geteuid() && trailer->msgh_audit.val[1] != 0)) {
        mach_msg_destroy(header);
        return;
    }

    mach_port_t layer = request->context.name;
    uint32_t clientId = request->clientId;
    if (header->msgh_id == registerLayerId) {
        clientId = registerLayer(clientId, layer);
        if (clientId == 0)
            mach_port_deallocate(mach_task_self(), layer);
    } else {
        unregisterLayer(clientId, layer);
        mach_port_deallocate(mach_task_self(), layer);
    }

    LayerReply reply = {0};
    reply.clientId = clientId;
    // A client that cannot be told its ID does not stay registered.
    if (!sendReply(&reply.header, sizeof(reply), header->msgh_remote_port, remoteLayerReplyId) &&
            header->msgh_id == registerLayerId && clientId != 0)
        unregisterLayer(clientId, layer);
}

static void handleLayerRequests(void *context) {
    mach_port_t port = (mach_port_t)(uintptr_t)context;
    for (unsigned count = 0; count < 32; count++) {
        struct {
            union {
                mach_msg_header_t header;
                LayerRequest layer;
                CARemoteContextIDRequest contextID;
            } request;
            mach_msg_max_trailer_t trailer;
        } buffer;
        mach_msg_return_t result = mach_msg(&buffer.request.header, CA_REMOTE_RECEIVE_OPTIONS, 0,
                                            sizeof(buffer), port, 0, MACH_PORT_NULL);
        if (result == MACH_RCV_TOO_LARGE) continue;
        if (result != MACH_MSG_SUCCESS) return;

        switch (buffer.request.header.msgh_id) {
        case kCARemoteRequestContextID:
            handleContextIDRequest(&buffer.request.contextID);
            break;
        case registerLayerId:
        case unregisterLayerId:
            handleLayerRegistration(&buffer.request.layer);
            break;
        default:
            mach_msg_destroy(&buffer.request.header);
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

// Asks the server behind the port for a context ID. Returns 0 on failure.
uint32_t CARemoteRequestLayerContextID(mach_port_t port) {
    mach_port_t task = mach_task_self();
    mach_port_t replyPort = MACH_PORT_NULL;
    if (mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &replyPort) != KERN_SUCCESS)
        return 0;

    union {
        mach_msg_header_t header;
        CARemoteContextIDRequest request;
        CARemoteContextIDReply reply;
        uint8_t storage[512];
    } message = {{0}};
    message.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE);
    message.header.msgh_size = sizeof(message.request);
    message.header.msgh_remote_port = port;
    message.header.msgh_local_port = replyPort;
    message.header.msgh_id = kCARemoteRequestContextID;
    message.request.version = CA_REMOTE_PROTOCOL_VERSION;

    mach_msg_return_t result = mach_msg(&message.header,
            MACH_SEND_MSG | MACH_SEND_TIMEOUT | MACH_RCV_MSG | MACH_RCV_TIMEOUT,
            sizeof(message.request), sizeof(message), replyPort, remoteLayerTimeout, MACH_PORT_NULL);
    mach_port_mod_refs(task, replyPort, MACH_PORT_RIGHT_RECEIVE, -1);
    if (result != MACH_MSG_SUCCESS)
        return 0;

    if (message.header.msgh_id != kCARemoteReplyContextID ||
            (message.header.msgh_bits & MACH_MSGH_BITS_COMPLEX) ||
            message.header.msgh_remote_port != MACH_PORT_NULL ||
            message.header.msgh_voucher_port != MACH_PORT_NULL ||
            message.header.msgh_size != sizeof(message.reply) ||
            message.reply.version != CA_REMOTE_PROTOCOL_VERSION) {
        mach_msg_destroy(&message.header);
        return 0;
    }
    return message.reply.contextId;
}

// The process's server port and the dispatch source that serves it. It is
// shared by every CARemoteLayerServer object.
static mach_port_t processServerPort(void) {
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
        CFMutableDictionaryRef registry = CFDictionaryCreateMutable(kCFAllocatorSystemDefault, 0, NULL, NULL);
        if (registry == NULL) {
            dispatch_source_cancel(source);
            dispatch_resume(source);
            dispatch_release(source);
            mach_port_destroy(mach_task_self(), port);
            return;
        }
        pthread_mutex_lock(&layerRegistryLock);
        layerRegistry = registry;
        pthread_mutex_unlock(&layerRegistryLock);
        dispatch_set_context(source, (void *)(uintptr_t)port);
        dispatch_source_set_event_handler_f(source, handleLayerRequests);
        dispatch_resume(source);
        sharedLayerPort = port;
    });
    return sharedLayerPort;
}

@implementation CARemoteLayerServer

+ (instancetype)sharedServer {
    static CARemoteLayerServer *singleton;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ singleton = [[CARemoteLayerServer alloc] _init]; });
    return singleton;
}

// Servers are obtained through +sharedServer.
- (instancetype)init {
    [self release];
    return nil;
}

- (instancetype)_init {
    self = [super init];
    if (self != nil && processServerPort() == MACH_PORT_NULL) {
        [self release];
        return nil;
    }
    return self;
}

- (mach_port_t)serverPort {
    return processServerPort();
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
    // The server issues the context ID; a port that is no server yields no context.
    state->context = [[CAContext alloc] _initRemoteWithServerPort:port];
    mach_port_t layer = [state->context _copyLayerContextPort];
    if (MACH_PORT_VALID(layer)) {
        uint32_t contextId = [state->context contextId];
        if (requestLayer(state->server, registerLayerId, layer, contextId) == contextId)
            state->clientId = contextId;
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

- (CAContext *)context {
    DARemoteLayerClientState *state = _impl;
    return state != nil ? state->context : nil;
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
    mach_port_t port = copyLayerPort(clientId);
    if (MACH_PORT_VALID(port))
        [host _setRemoteLayerPort:port contextId:clientId];
    else
        // Not registered with this process's server: the ID is also the
        // bootstrap name of a remote context, which the host looks up itself.
        [host setContextId:clientId];
    return host;
}

@end
