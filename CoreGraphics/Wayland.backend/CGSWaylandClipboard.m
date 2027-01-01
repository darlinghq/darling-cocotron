/*
This file is part of Darling.

Copyright (C) 2026 Lubos Dolezel

Darling is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

Darling is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import "CGSWaylandClipboard.h"
#import "CGSWaylandDrag.h"
#import "WaylandLibrary.h"
#import "WaylandProtocol.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <unistd.h>

static const NSTimeInterval TransferTimeout = 5;

static void destroyProxy(struct wl_proxy *proxy, uint32_t opcode) {
    if (proxy != NULL) {
        union wl_argument args[1] = {{.o = NULL}};
        WaylandMarshal(proxy, opcode, NULL, WL_MARSHAL_FLAG_DESTROY, args);
    }
}

// What the read of an offer's data asks about while it waits: whether the selection is still the one it began with.
struct SelectionValidity {
    CGSWaylandClipboard *clipboard;
    NSUInteger generation;
};

static BOOL selectionUnchanged(void *context) {
    struct SelectionValidity *validity = context;
    return [validity->clipboard selectionGenerationIs: validity->generation];
}

@implementation CGSWaylandClipboard

- (id<CGSSelectionSource>) source {
    return _delegateSource;
}

- (void) setSource: (id<CGSSelectionSource>) source {
    _delegateSource = source;
}

- (id) initWithConnection: (CGSConnectionWayland *) connection manager: (struct wl_proxy *) manager seat: (struct wl_proxy *) seat {
    if ((self = [super init])) {
        _connection = connection;
        _manager = manager;
        _offers = [NSMutableDictionary new];
        _offerActions = [NSMutableDictionary new];
        _types = [NSMutableArray new];
        union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) seat}};
        _device = [connection createObject: manager
                                    opcode: WP_DATA_MANAGER_GET_DEVICE
                                 interface: &wl_data_device_interface
                                 arguments: args
                                      kind: CGSWaylandObjectDataDevice
                                    object: self];
        if (_device == NULL) {
            [self release];
            return nil;
        }
    }
    return self;
}

- (void) observeDataControl: (struct wl_proxy *) manager
                 deviceInterface: (const struct wl_interface *) deviceInterface seat: (struct wl_proxy *) seat {
    if (manager == NULL)
        return;
    union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) seat}};
    _controlOffers = [NSMutableDictionary new];
    _controlDevice = [_connection createObject: manager opcode: WP_DATA_CONTROL_GET_DEVICE interface: deviceInterface
                                     arguments: args kind: CGSWaylandObjectControlDevice object: self];
}

- (void) invalidateDataControl {
    for (NSValue *key in _controlOffers)
        destroyProxy([key pointerValue], WP_DATA_CONTROL_OFFER_DESTROY);
    [_controlOffers removeAllObjects];
    _controlSelection = NULL;
    destroyProxy(_controlDevice, WP_DATA_CONTROL_DESTROY_DEVICE);
    _controlDevice = NULL;
}

- (void) invalidate {
    [self invalidateDataControl];
    destroyProxy(_source, WP_DATA_SOURCE_DESTROY);
    _source = NULL;
    for (NSValue *key in _offers)
        destroyProxy([key pointerValue], WP_DATA_OFFER_DESTROY);
    [_offers removeAllObjects];
    [_offerActions removeAllObjects];
    _selection = NULL;
    if (_device != NULL) {
        if (WL.wl_proxy_get_version(_device) >= 2)
            destroyProxy(_device, WP_DATA_DEVICE_RELEASE);
        else
            WL.wl_proxy_destroy(_device);
    }
    _device = _manager = NULL;
    _connection = nil;
}

- (void) dealloc {
    [self invalidate];
    [_offers release];
    [_controlOffers release];
    [_offerActions release];
    [_types release];
    [_sourceData release];
    [_deferredTypes release];
    [super dealloc];
}

- (struct wl_proxy *) dataDevice {
    return _device;
}

- (void) setDrag: (id) drag {
    _drag = drag;
}

- (BOOL) ownsSelection {
    return _owned;
}

- (void) setHostChangeTarget: (id) target action: (SEL) action {
    _hostChangeTarget = target;
    _hostChangeAction = action;
}

- (void) deliverHostChange {
    if (!_owned && [self remoteOffer] != NULL && _hostChangeTarget != nil &&
        _notifiedGeneration != _selectionGeneration) {
        _notifiedGeneration = _selectionGeneration;
        [_hostChangeTarget performSelector: _hostChangeAction];
    }
}

- (void) queueHostChange {
    if (_hostChangeTarget != nil)
        [_connection performAfterDispatchTarget: self action: @selector(deliverHostChange) object: nil other: nil];
}

- (NSInteger) changeCount {
    [_connection processPendingEvents];
    return _changeCount;
}

- (void) bumpChangeCount {
    _changeCount++;
}

- (void) inputAvailable {
    if (!_needsPublish || _publishQueued || _publishing || _device == NULL)
        return;
    _publishQueued = YES;
#if __BLOCKS__
    [_connection performAfterDispatch: ^{
      [self publishQueuedSelection];
    }];
#else
    [_connection performAfterDispatchTarget: self action: @selector(publishQueuedSelection) object: nil other: nil];
#endif
}

- (void) publishQueuedSelection {
    _publishQueued = NO;
    [self publishSelection];
}

// The process holds the selection and what it holds is not yet with the compositor.
- (void) changed {
    _owned = YES;
    if (_publishing)
        return;
    // The serial is taken while the input that caused the change is handled: by the time the
    // selection is published the focus may have left, and a later input must not stand in for it.
    _changeSerial = [_connection clipboardSerial];
    _needsPublish = YES;
    [self inputAvailable];
}

- (void) acquire {
    [self changed];
}

- (void) setLocalTypes: (NSArray<NSString *> *) types {
    [_types setArray: types];
    [self changed];
}

- (void) relinquish {
    _owned = NO;
    _needsPublish = NO;
    [_types removeAllObjects];
}

- (struct wl_proxy *) remoteOffer {
    return _controlDevice != NULL ? _controlSelection : _selection;
}

- (NSArray *) remoteMimeTypes {
    NSDictionary *offers = _controlDevice != NULL ? _controlOffers : _offers;
    return [offers objectForKey: [NSValue valueWithPointer: [self remoteOffer]]];
}

- (NSArray<NSString *> *) remoteTypes {
    [_connection processPendingEvents];
    if (_owned || _device == NULL)
        return [NSArray array];
    NSMutableArray *types = [NSMutableArray array];
    for (NSString *mime in [self remoteMimeTypes]) {
        for (NSString *type in _CGSSelectionTypesForMime(mime))
            if (![types containsObject: type])
                [types addObject: type];
    }
    return types;
}

// Preserve snapshot data for stored types. A deferred type carries only its
// pasteboard name until a receiver asks for bytes.
- (void) publishSelection {
    uint32_t serial = _changeSerial ? _changeSerial : [_connection clipboardSerial];
    if (!_needsPublish || _device == NULL || !serial || !_owned)
        return;
    NSMutableDictionary *snapshot = [NSMutableDictionary dictionary];
    NSMutableDictionary *deferred = [NSMutableDictionary dictionary];
    _publishing = YES;
    @try {
        for (NSString *type in [[_types copy] autorelease]) {
            if ([_delegateSource respondsToSelector: @selector(selectionTypeIsDeferred:)] &&
                [_delegateSource selectionTypeIsDeferred: type]) {
                for (NSString *mime in _CGSSelectionMimeTypesForType(type))
                    [deferred setObject: type forKey: mime];
                if ([type isEqual: @"public.utf8-plain-text"])
                    [deferred setObject: type forKey: @"STRING"];
                continue;
            }
            NSData *data = _CGSSelectionEncodeData([_delegateSource selectionDataForType: type], type);
            if (data != nil)
                for (NSString *mime in _CGSSelectionMimeTypesForType(type))
                    if ([type isEqual: mime] || ![snapshot objectForKey: mime])
                        [snapshot setObject: data forKey: mime];
        }
    } @finally {
        _publishing = NO;
    }
    [deferred removeObjectsForKeys: [snapshot allKeys]];
    union wl_argument args[2] = {{.o = NULL}};
    struct wl_proxy *source = NULL;
    if ([snapshot count] || [deferred count]) {
        source = [_connection createObject: _manager opcode: WP_DATA_MANAGER_CREATE_SOURCE
                                 interface: &wl_data_source_interface arguments: args
                                      kind: CGSWaylandObjectDataSource object: self];
        if (source != NULL) {
            for (NSString *mime in [[snapshot allKeys] arrayByAddingObjectsFromArray: [deferred allKeys]]) {
                args[0].s = [mime UTF8String];
                WaylandMarshal(source, WP_DATA_SOURCE_OFFER, NULL, 0, args);
            }
        }
    }
    args[0].o = (struct wl_object *) source;
    args[1].u = serial;
    WaylandMarshal(_device, WP_DATA_DEVICE_SET_SELECTION, NULL, 0, args);
    destroyProxy(_source, WP_DATA_SOURCE_DESTROY);
    _source = source;
    ++_sourceGeneration;
    [_sourceData release];
    _sourceData = [snapshot copy];
    [_deferredTypes release];
    _deferredTypes = [deferred copy];
    _needsPublish = NO;
    _changeSerial = 0;
    [_connection flush];
}

// The data an offer gives for a MIME type, read from a pipe the offer's owner writes to.
- (NSData *) readFromOffer: (struct wl_proxy *) offer
                      mime: (NSString *) mime
                 whileValid: (BOOL (*)(void *)) valid
                    context: (void *) context {
    if (offer == NULL || mime == nil || _device == NULL)
        return nil;
    int fds[2];
    if (pipe(fds) != 0)
        return nil;
    fcntl(fds[0], F_SETFD, FD_CLOEXEC);
    fcntl(fds[1], F_SETFD, FD_CLOEXEC);
    int flags = fcntl(fds[0], F_GETFL);
    if (flags < 0 || fcntl(fds[0], F_SETFL, flags | O_NONBLOCK) < 0) {
        close(fds[0]);
        close(fds[1]);
        return nil;
    }
    union wl_argument args[2] = {{.s = [mime UTF8String]}, {.h = fds[1]}};
    uint32_t receive = _controlDevice != NULL && offer == _controlSelection ? WP_DATA_CONTROL_OFFER_RECEIVE : WP_DATA_OFFER_RECEIVE;
    WaylandMarshal(offer, receive, NULL, 0, args);
    close(fds[1]);
    [_connection flush];
    NSMutableData *data = [NSMutableData data];
    BOOL complete = NO;
    NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + TransferTimeout;
    @try {
        while ([NSDate timeIntervalSinceReferenceDate] < deadline && valid(context)) {
            char bytes[16384];
            ssize_t count = read(fds[0], bytes, sizeof(bytes));
            if (count == 0) {
                complete = YES;
                break;
            }
            if (count > 0) {
                if ([data length] + count > CGSSelectionTransferLimit) {
                    NSLog(@"Wayland clipboard: incoming transfer exceeds 16 MiB");
                    break;
                }
                [data appendBytes: bytes length: count];
                continue;
            }
            if (errno == EINTR)
                continue;
            if (errno != EAGAIN && errno != EWOULDBLOCK)
                break;
            // Service the compositor while the synchronous call waits.
            [_connection processPendingEvents];
            struct pollfd ready = {.fd = fds[0], .events = POLLIN};
            poll(&ready, 1, 20);
        }
    } @finally {
        close(fds[0]);
    }
    return complete && valid(context) ? data : nil;
}

// The data of a type the selection's owner offers.
- (NSData *) remoteDataForType: (NSString *) type {
    [_connection processPendingEvents];
    if (_owned || _device == NULL)
        return nil;
    NSString *mime = nil;
    struct wl_proxy *offer = [self remoteOffer];
    NSArray *offered = [self remoteMimeTypes];
    for (NSString *candidate in _CGSSelectionMimeTypesForType(type))
        if ([offered containsObject: candidate]) {
            mime = candidate;
            break;
        }
    if (mime == nil || offer == NULL)
        return nil;
    struct SelectionValidity validity = {self, _selectionGeneration};
    NSData *data = [self readFromOffer: offer mime: mime whileValid: selectionUnchanged context: &validity];
    return data != nil ? _CGSSelectionDecodeData(data, type, mime) : nil;
}

- (BOOL) selectionGenerationIs: (NSUInteger) generation {
    return generation == _selectionGeneration;
}

- (void) removeOffer: (struct wl_proxy *) offer {
    if (offer == NULL)
        return;
    [_offers removeObjectForKey: [NSValue valueWithPointer: offer]];
    [_offerActions removeObjectForKey: [NSValue valueWithPointer: offer]];
    destroyProxy(offer, WP_DATA_OFFER_DESTROY);
}

- (void) removeControlOffer: (struct wl_proxy *) offer {
    if (offer == NULL)
        return;
    [_controlOffers removeObjectForKey: [NSValue valueWithPointer: offer]];
    destroyProxy(offer, WP_DATA_CONTROL_OFFER_DESTROY);
}

- (void) handleControlEvent: (uint32_t) opcode proxy: (struct wl_proxy *) proxy arguments: (union wl_argument *) args {
    if (proxy != _controlDevice) {
        if (args[0].s != NULL) {
            NSString *mime = [NSString stringWithUTF8String: args[0].s];
            if (mime != nil)
                [[_controlOffers objectForKey: [NSValue valueWithPointer: proxy]] addObject: mime];
        }
        return;
    }
    switch (opcode) {
        case WP_DATA_CONTROL_EV_OFFER: {
            struct wl_proxy *offer = (struct wl_proxy *) args[0].o;
            [_controlOffers setObject: [NSMutableArray array] forKey: [NSValue valueWithPointer: offer]];
            [_connection attachDispatcherTo: offer kind: CGSWaylandObjectControlOffer object: self];
            break;
        }
        case WP_DATA_CONTROL_EV_SELECTION: {
            struct wl_proxy *offer = (struct wl_proxy *) args[0].o;
            if (offer == _controlSelection)
                break;
            [self removeControlOffer: _controlSelection];
            _controlSelection = offer;
            NSArray *mimes = offer == NULL ? nil : [_controlOffers objectForKey: [NSValue valueWithPointer: offer]];
            if ([mimes count] && ![mimes containsObject: CGSHostClipboardOriginType]) {
                // A later host selection also supersedes a publication that was
                // waiting for an input serial while this process was unfocused.
                _owned = NO;
                _needsPublish = NO;
                _changeSerial = 0;
            }
            ++_selectionGeneration;
            ++_changeCount;
            if (offer != NULL)
                [self queueHostChange];
            break;
        }
        case WP_DATA_CONTROL_EV_PRIMARY:
            if ((struct wl_proxy *) args[0].o != _controlSelection)
                [self removeControlOffer: (struct wl_proxy *) args[0].o];
            break;
        case WP_DATA_CONTROL_EV_FINISHED:
            [self invalidateDataControl];
            ++_selectionGeneration;
            if (_selection != NULL)
                [self queueHostChange];
            break;
    }
}

// Read the derived type after dispatch, when a promised source can service its
// own window-system events. The request keeps the published MIME mapping.
- (void) sendDeferred: (NSArray *) request {
    int fd = [[request objectAtIndex: 0] intValue];
    if ([[request objectAtIndex: 3] unsignedIntegerValue] != _sourceGeneration || _source == NULL) {
        close(fd);
        return;
    }
    NSString *mime = [request objectAtIndex: 1];
    NSString *type = [request objectAtIndex: 2];
    NSData *data = _CGSSelectionEncodeData([_delegateSource selectionDataForType: type], type);
    if (data != nil && [mime isEqual: @"STRING"]) {
        NSString *text = [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
        data = [text dataUsingEncoding: NSISOLatin1StringEncoding];
    }
    _CGSSelectionSendData(data, fd);
}

- (void) handleEvent: (uint32_t) opcode
                kind: (CGSWaylandObjectKind) kind
               proxy: (struct wl_proxy *) proxy
           arguments: (union wl_argument *) args {
    if (kind == CGSWaylandObjectControlDevice || kind == CGSWaylandObjectControlOffer) {
        [self handleControlEvent: opcode proxy: proxy arguments: args];
    } else if (kind == CGSWaylandObjectDataDevice) {
        if (opcode == WP_DATA_DEVICE_EV_OFFER) {
            struct wl_proxy *offer = (struct wl_proxy *) args[0].o;
            [_offers setObject: [NSMutableArray array] forKey: [NSValue valueWithPointer: offer]];
            [_connection attachDispatcherTo: offer kind: CGSWaylandObjectDataOffer object: self];
        } else if (opcode == WP_DATA_DEVICE_EV_SELECTION) {
            struct wl_proxy *offer = (struct wl_proxy *) args[0].o;
            if (_selection != offer)
                [self removeOffer: _selection];
            _selection = offer;
            // Clearing publishes a NULL source, which can never be cancelled.
            // A later external offer must still replace that empty local state.
            if (offer != NULL && _source == NULL && !_needsPublish)
                _owned = NO;
            if (_controlDevice == NULL) {
                _selectionGeneration++;
                _changeCount++;
                if (offer != NULL)
                    [self queueHostChange];
            }
            // A local source may receive its own offer. Cancellation tells us
            // when ownership actually changes; NULL on focus loss is not loss.
        } else if (opcode == WP_DATA_DEVICE_EV_ENTER) {
            // The drag takes the offer, and destroys it when it is over with it: a compositor that tracks one offer
            // per drag source (wlroots does) cancels the drag when the offer goes before the drop is finished.
            struct wl_proxy *offer = (struct wl_proxy *) args[4].o;
            NSValue *key = [NSValue valueWithPointer: offer];
            NSArray *mimes = [[[_offers objectForKey: key] copy] autorelease];
            uint32_t actions = [[_offerActions objectForKey: key] unsignedIntValue];
            [_offers removeObjectForKey: key];
            [_offerActions removeObjectForKey: key];
            CGPoint point = CGPointMake(wl_fixed_to_double(args[2].f), wl_fixed_to_double(args[3].f));
            if (_drag != nil) {
                [(CGSWaylandDrag *) _drag deviceEnteredSurface: (struct wl_proxy *) args[1].o
                                                        serial: args[0].u
                                                         offer: offer
                                                         mimes: mimes
                                                 sourceActions: actions
                                                       atPoint: point];
            } else {
                destroyProxy(offer, WP_DATA_OFFER_DESTROY);
            }
        } else if (opcode == WP_DATA_DEVICE_EV_MOTION) {
            [(CGSWaylandDrag *) _drag deviceMovedToPoint: CGPointMake(wl_fixed_to_double(args[1].f),
                                                                       wl_fixed_to_double(args[2].f))];
        } else if (opcode == WP_DATA_DEVICE_EV_DROP) {
            [(CGSWaylandDrag *) _drag deviceDropped];
        } else if (opcode == WP_DATA_DEVICE_EV_LEAVE) {
            [(CGSWaylandDrag *) _drag deviceLeft];
        }
    } else if (kind == CGSWaylandObjectDataOffer && opcode == WP_DATA_OFFER_EV_SOURCE_ACTIONS) {
        if ([(CGSWaylandDrag *) _drag ownsOffer: proxy])
            [(CGSWaylandDrag *) _drag offer: proxy sourceActions: args[0].u];
        else
            [_offerActions setObject: [NSNumber numberWithUnsignedInt: args[0].u] forKey: [NSValue valueWithPointer: proxy]];
    } else if (kind == CGSWaylandObjectDataOffer && opcode == WP_DATA_OFFER_EV_ACTION) {
        [(CGSWaylandDrag *) _drag offer: proxy action: args[0].u];
    } else if (kind == CGSWaylandObjectDataOffer && opcode == WP_DATA_OFFER_EV_OFFER) {
        if (args[0].s) {
            NSString *mime = [NSString stringWithUTF8String: args[0].s];
            if (mime)
                [[_offers objectForKey: [NSValue valueWithPointer: proxy]] addObject: mime];
        }
    } else if (kind == CGSWaylandObjectDataSource) {
        if (opcode == WP_DATA_SOURCE_EV_SEND) {
            int fd = args[1].h;
            NSString *mime = args[0].s ? [NSString stringWithUTF8String: args[0].s] : nil;
            NSData *data = mime ? [_sourceData objectForKey: mime] : nil;
            NSString *deferred = mime ? [_deferredTypes objectForKey: mime] : nil;
            if (proxy == _source && deferred != nil) {
                NSArray *request = [NSArray arrayWithObjects: [NSNumber numberWithInt: fd], mime, deferred,
                                    [NSNumber numberWithUnsignedInteger: _sourceGeneration], nil];
                [_connection performAfterDispatchTarget: self action: @selector(sendDeferred:) object: request other: nil];
                return;
            }
            _CGSSelectionSendData(proxy == _source ? data : nil, fd);
        } else if (opcode == WP_DATA_SOURCE_EV_CANCELLED && proxy == _source) {
            destroyProxy(_source, WP_DATA_SOURCE_DESTROY);
            _source = NULL;
            [_sourceData release];
            _sourceData = nil;
            [_deferredTypes release];
            _deferredTypes = nil;
            _owned = NO;
            _needsPublish = NO;
            _changeCount++;
            [_types removeAllObjects];
            if (_controlSelection != NULL)
                [self queueHostChange];
#if __BLOCKS__
            [_connection performAfterDispatch: ^{
              [_delegateSource selectionLost];
            }];
#else
            [_connection performAfterDispatchTarget: _delegateSource action: @selector(selectionLost) object: nil other: nil];
#endif
        }
    }
}

@end
