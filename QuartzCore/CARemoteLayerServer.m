// Copyright (C) 2026 Lubos Dolezel

#import <QuartzCore/CAContext.h>
#import <QuartzCore/CARemoteLayerServer.h>
#import "CARemoteContextProtocol.h"
#include <dispatch/dispatch.h>
#include <stdlib.h>

@interface CAContext (RemoteLayerServer)
- (instancetype) _initRemoteWithServerPort: (mach_port_t) serverPort;
@end

typedef union {
    mach_msg_header_t header;
    CARemoteContextIDRequest request;
    CARemoteContextIDReply reply;
    uint8_t storage[512];
} CARemoteServerMessage;

uint32_t CARemoteRequestLayerContextID(mach_port_t port) {
    mach_port_t task = mach_task_self();
    mach_port_t replyPort = MACH_PORT_NULL;
    if (mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &replyPort) != KERN_SUCCESS)
        return 0;

    CARemoteServerMessage message = {0};
    message.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE);
    message.header.msgh_size = sizeof(message.request);
    message.header.msgh_remote_port = port;
    message.header.msgh_local_port = replyPort;
    message.header.msgh_id = kCARemoteRequestContextID;
    message.request.version = CA_REMOTE_PROTOCOL_VERSION;

    mach_msg_return_t result = mach_msg(&message.header,
            MACH_SEND_MSG | MACH_SEND_TIMEOUT | MACH_RCV_MSG | MACH_RCV_TIMEOUT,
            sizeof(message.request), sizeof(message), replyPort, 1000, MACH_PORT_NULL);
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

static void handleServerMessages(mach_port_t port) {
    for (unsigned count = 0; count < 32; ++count) {
        CARemoteServerMessage message;
        mach_msg_return_t result = mach_msg(&message.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT,
                0, sizeof(message), port, 0, MACH_PORT_NULL);
        if (result != MACH_MSG_SUCCESS)
            return;

        if (message.header.msgh_id != kCARemoteRequestContextID ||
                (message.header.msgh_bits & MACH_MSGH_BITS_COMPLEX) ||
                message.header.msgh_voucher_port != MACH_PORT_NULL ||
                message.header.msgh_size != sizeof(message.request) ||
                message.request.version != CA_REMOTE_PROTOCOL_VERSION ||
                MACH_MSGH_BITS_REMOTE(message.header.msgh_bits) != MACH_MSG_TYPE_PORT_SEND_ONCE ||
                !MACH_PORT_VALID(message.header.msgh_remote_port)) {
            mach_msg_destroy(&message.header);
            continue;
        }

        CARemoteContextIDReply reply = {0};
        reply.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND_ONCE, 0);
        reply.header.msgh_size = sizeof(reply);
        reply.header.msgh_remote_port = message.header.msgh_remote_port;
        reply.header.msgh_id = kCARemoteReplyContextID;
        reply.version = CA_REMOTE_PROTOCOL_VERSION;
        reply.contextId = arc4random_uniform(UINT32_MAX) + 1U;
        if (mach_msg(&reply.header, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof(reply),
                     0, MACH_PORT_NULL, 0, MACH_PORT_NULL) != MACH_MSG_SUCCESS)
            mach_msg_destroy(&reply.header);
    }
}

static mach_port_t processServerPort(void) {
    static dispatch_once_t once;
    static mach_port_t serverPort = MACH_PORT_NULL;
    dispatch_once(&once, ^{
        mach_port_t task = mach_task_self(), port;
        if (mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &port) != KERN_SUCCESS)
            return;
        if (mach_port_insert_right(task, port, port, MACH_MSG_TYPE_MAKE_SEND) != KERN_SUCCESS) {
            mach_port_mod_refs(task, port, MACH_PORT_RIGHT_RECEIVE, -1);
            return;
        }
        // The receive source belongs to the process, so independent server facades share it.
        dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_MACH_RECV,
                port, 0, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
        if (!source) {
            mach_port_deallocate(task, port);
            mach_port_mod_refs(task, port, MACH_PORT_RIGHT_RECEIVE, -1);
            return;
        }
        dispatch_source_set_event_handler(source, ^{ handleServerMessages(port); });
        dispatch_resume(source);
        serverPort = port;
    });
    return serverPort;
}

@implementation CARemoteLayerServer

+ (instancetype) sharedServer {
    static dispatch_once_t once;
    static CARemoteLayerServer *server;
    dispatch_once(&once, ^{ server = [[CARemoteLayerServer alloc] _init]; });
    return server;
}

- (instancetype) init {
    [self release];
    return nil;
}

- (instancetype) _init {
    self = [super init];
    if (self && processServerPort() == MACH_PORT_NULL) {
        [self release];
        return nil;
    }
    return self;
}

- (mach_port_t) serverPort {
    return processServerPort();
}

@end

@implementation CARemoteLayerClient

- (instancetype) initWithServerPort: (mach_port_t) serverPort {
    self = [super init];
    if (!self)
        return nil;
    if (MACH_PORT_VALID(serverPort))
        _context = [[CAContext alloc] _initRemoteWithServerPort: serverPort];
    if (_context == nil) {
        [self release];
        return nil;
    }
    return self;
}

- (void) dealloc {
    [_context release];
    [super dealloc];
}

- (CAContext *) context {
    return _context;
}

- (uint32_t) clientId {
    return [_context contextId];
}

- (CALayer *) layer {
    return [_context layer];
}

- (void) setLayer: (CALayer *) layer {
    [_context setLayer: layer];
}

- (void) invalidate {
    [self setLayer: nil];
}

@end
