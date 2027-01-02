/* CoreGraphics Wayland backend: the window-server connection.

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#import "CGSConnectionWayland.h"
#import "CGSWaylandKeyboard.h"
#import "CGSWaylandPointer.h"
#import "CGSWaylandCursor.h"
#import "CGSWaylandTouch.h"
#import "CGSWaylandForeignToplevels.h"
#import "CGSWaylandFreeArea.h"
#import "CGSWaylandFocusHolder.h"
#import "CGSWaylandInputMethod.h"
#import "CGSWaylandTablet.h"
#import "CGSWaylandKeymap.h"
#import <CoreGraphics/CGSHostSession.h>
#import "CGSWaylandClipboard.h"
#import "CGSWaylandDrag.h"
#import "CGSWaylandInput.h"
#import "CGSWaylandPortalShortcuts.h"
#import "CGSWaylandOutputManager.h"
#import "CGSWindowWayland.h"
#import "../CGEventObjC.h"
#import "WaylandColor.h"
#if __BLOCKS__
#import <IOKit/pwr_mgt/IOPMLib.h>
#import <IOKit/pwr_mgt/IOPMLibPrivate.h>
#endif
#import "WaylandLibrary.h"
#import "WaylandProtocol.h"
#import "WaylandRender.h"
#import <CoreGraphics/CGSNativeConnection.h>
#import <CoreGraphics/CGWindow.h>
#import <CoreGraphics/CGWindowLevel.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>

#import <CoreGraphics/CGSKeyboardLayout.h>
#import <CoreGraphics/CGSScreen.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSString.h>

#include <dispatch/dispatch.h>
#include <elfcalls.h>
#include <math.h>
#include <notify.h>
#include <poll.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

// Mode pixels are untransformed. The properties of a wl_output (version 2 and later) take effect
// together at wl_output.done.
// x, y: the output's position in the compositor's layout (wl_output.geometry).
typedef struct { int32_t width, height, refresh, scale, transform, x, y; } CGSWaylandOutputState;

typedef struct {
    int32_t x, y, width, height;
    BOOL hasPosition, hasSize;
} CGSWaylandLogicalOutputState;

// One wl_output and the state its events accumulate until wl_output.done.
@interface CGSWaylandOutput : NSObject {
@public
    CGSConnectionWayland *_connection; // Not retained; it outlives its outputs.
    struct wl_proxy *_proxy, *_logicalProxy;
    uint32_t _name, _version, _logicalVersion;
    CGSWaylandOutputState _current, _pending;
    CGSWaylandLogicalOutputState _logicalCurrent, _logicalPending;
    NSArray *_modes;
    NSMutableArray *_pendingModes;
    // wl_output version 4: the connector name and the human readable description, published at done.
    NSString *_outputName, *_pendingName, *_outputDescription, *_pendingDescription;
    // What the desktop's panels leave free; nil where the compositor has no layer shell.
    CGSWaylandFreeArea *_freeArea;
}
@end

@implementation CGSWaylandOutput
- (void) dealloc {
    [_outputName release];
    [_pendingName release];
    [_outputDescription release];
    [_pendingDescription release];
    [_modes release];
    [_pendingModes release];
    [_freeArea stop];
    [_freeArea release];
    [super dealloc];
}
@end

static int CGSWaylandDispatchEvent(const void *kind, void *proxy, uint32_t opcode,
                                   const struct wl_message *message,
                                   union wl_argument *args)
{
    id object = (id) WL.wl_proxy_get_user_data(proxy);
    CGSWaylandObjectKind objectKind = (CGSWaylandObjectKind) (uintptr_t) kind;

    // An exception can't unwind through libwayland's native frames.
    {
        @try {
            WaylandColorObjectKind colorKind = (WaylandColorObjectKind) objectKind;
            if (colorKind >= WaylandColorObjectManager &&
                colorKind <= WaylandColorObjectLast) {
                [(WaylandColorManager *) object handleEvent: opcode
                                                       kind: colorKind
                                                      proxy: (struct wl_proxy *) proxy
                                                  arguments: args];
                return 0;
            }
            WaylandRenderObjectKind renderKind = (WaylandRenderObjectKind) objectKind;
            if (renderKind >= WaylandRenderObjectManager &&
                renderKind <= WaylandRenderObjectLast) {
                [(WaylandRenderManager *) object handleEvent: opcode
                                                        kind: renderKind
                                                       proxy: (struct wl_proxy *) proxy
                                                   arguments: args];
                return 0;
            }
            switch (objectKind) {
            case CGSWaylandObjectXdgSurface:
            case CGSWaylandObjectToplevel:
            case CGSWaylandObjectLayerSurface:
            case CGSWaylandObjectPopup:
            case CGSWaylandObjectDecoration:
                [(CGSWindowWayland *) object handleEvent: opcode
                                                    kind: objectKind
                                               arguments: args];
                break;
            case CGSWaylandObjectFocusHolder:
                [(CGSWaylandFocusHolder *) object handleEvent: opcode arguments: args];
                break;
            case CGSWaylandObjectBuffer:
                [(CGSWindowWayland *) object bufferReleased: (struct wl_proxy *) proxy opcode: opcode];
                break;
            case CGSWaylandObjectPresentBuffer:
                [(CGSWindowWayland *) object presentBufferEvent: opcode proxy: (struct wl_proxy *) proxy];
                break;
            case CGSWaylandObjectFrameCallback:
                [(CGSWindowWayland *) object frameCallbackDone: (struct wl_proxy *) proxy];
                break;
            case CGSWaylandObjectSizeSync:
                [(CGSWindowWayland *) object sizeSyncDone: (struct wl_proxy *) proxy];
                break;
            case CGSWaylandObjectWarpSync:
                [(CGSWaylandPointer *) object warpAnswered];
                break;
            case CGSWaylandObjectLayerPlaceSync:
                [(CGSWindowWayland *) object layerPlaceTaken: (struct wl_proxy *) proxy];
                break;
            case CGSWaylandObjectFractionalScale:
                if (opcode == WP_FRACTIONAL_EV_PREFERRED)
                    [(CGSWindowWayland *) object preferredScaleChanged: args[0].u];
                break;
            case CGSWaylandObjectOutput:
            case CGSWaylandObjectLogicalOutput:
                [((CGSWaylandOutput *) object)->_connection handleEvent: opcode
                                                                   kind: objectKind
                                                                 object: object
                                                              arguments: args];
                break;
            case CGSWaylandObjectOutputManager:
            case CGSWaylandObjectOutputHead:
            case CGSWaylandObjectOutputHeadMode:
            case CGSWaylandObjectOutputConfiguration:
                [(id<CGSWaylandOutputManagementEvents>) object handleEvent: opcode
                                                                      kind: objectKind
                                                                     proxy: proxy
                                                                 arguments: args];
                break;
            case CGSWaylandObjectPointer:
                [(CGSWaylandPointer *) object pointerEvent: opcode arguments: args];
                break;
            case CGSWaylandObjectPinchGesture:
                [(CGSWaylandPointer *) object pinchEvent: opcode arguments: args];
                break;
            case CGSWaylandObjectCursorScale:
                if (opcode == WP_FRACTIONAL_EV_PREFERRED)
                    [(CGSWaylandCursor *) object preferredScaleChanged: args[0].u];
                break;
            case CGSWaylandObjectHoldGesture:
                [(CGSWaylandPointer *) object holdEvent: opcode arguments: args];
                break;
            case CGSWaylandObjectInputTimestamp: {
                // The compositor's clock is CLOCK_MONOTONIC; CGEvent time is CLOCK_UPTIME_RAW.
                // Convert using their relation at arrival. A timestamp generated before a suspend
                // and delivered after it is shifted by that suspend: the protocol gives no sleep
                // boundary with which to translate it exactly.
                uint64_t protocol = ((uint64_t) args[0].u << 32) | (uint32_t) args[1].u;
                protocol += (uint32_t) args[2].u;
                int64_t offset = (int64_t) clock_gettime_nsec_np(CLOCK_UPTIME_RAW) -
                                 (int64_t) clock_gettime_nsec_np(CLOCK_MONOTONIC);
                uint64_t time = (uint64_t) ((int64_t) protocol + offset);
                [object setPendingTimestamp: time];
                break;
            }
            case CGSWaylandObjectTouch:
                [(CGSWaylandTouch *) object touchEvent: opcode arguments: args];
                break;
            case CGSWaylandObjectTextInput:
                [(CGSWaylandInputMethod *) object textInputEvent: opcode arguments: args];
                break;
            case CGSWaylandObjectTabletSeat:
                [(CGSWaylandTablet *) object tabletSeatEvent: opcode arguments: args];
                break;
            case CGSWaylandObjectTablet:
                [(CGSWaylandTablet *) object tabletEvent: (struct wl_proxy *) proxy
                                                 opcode: opcode arguments: args];
                break;
            case CGSWaylandObjectTabletTool:
                [(CGSWaylandTablet *) object toolEvent: (struct wl_proxy *) proxy
                                                opcode: opcode arguments: args];
                break;
            case CGSWaylandObjectTabletPad:
                [(CGSWaylandTablet *) object padEvent: (struct wl_proxy *) proxy
                                                opcode: opcode arguments: args];
                break;
            case CGSWaylandObjectLockedPointer:
            case CGSWaylandObjectRelativePointer:
                [(CGSWaylandPointer *) object lockEvent: opcode kind: objectKind proxy: (struct wl_proxy *) proxy arguments: args];
                break;
            case CGSWaylandObjectDragSource:
                [(CGSWaylandDrag *) object sourceEvent: opcode proxy: (struct wl_proxy *) proxy arguments: args];
                break;
            case CGSWaylandObjectForeignToplevelManager:
            case CGSWaylandObjectForeignToplevelHandle:
                [(CGSWaylandForeignToplevels *) object handleEvent: opcode
                                                              kind: objectKind
                                                             proxy: (struct wl_proxy *) proxy
                                                         arguments: args];
                break;
            case CGSWaylandObjectFreeArea:
                [(CGSWaylandFreeArea *) object handleEvent: opcode proxy: (struct wl_proxy *) proxy arguments: args];
                break;
            case CGSWaylandObjectDataDevice:
            case CGSWaylandObjectDataOffer:
            case CGSWaylandObjectDataSource:
            case CGSWaylandObjectControlDevice:
            case CGSWaylandObjectControlOffer:
                [(CGSWaylandClipboard *) object handleEvent: opcode
                                                       kind: objectKind
                                                      proxy: (struct wl_proxy *) proxy
                                                  arguments: args];
                break;
            case CGSWaylandObjectKeyboardSync:
                if (opcode == WP_CALLBACK_EV_DONE)
                    [(CGSWaylandKeyboard *) object modifierSyncDone: (struct wl_proxy *) proxy];
                break;
            case CGSWaylandObjectSeat:
            case CGSWaylandObjectKeyboard:
            default:
                [(CGSConnectionWayland *) object handleEvent: opcode
                                                        kind: objectKind
                                                      object: object
                                                   arguments: args];
                break;
            }
        } @catch (NSException *exception) {
            NSLog(@"CoreGraphics Wayland backend: exception while handling an "
                  @"event: %@", exception);
        }
    }
    return 0;
}

// The windows by the order rank, the front one first (-[CGSWindowWayland orderRank]).
static NSInteger compareOrderRankFrontFirst(id a, id b, void *context) {
    uint64_t rankA = [(CGSWindowWayland *) a orderRank], rankB = [(CGSWindowWayland *) b orderRank];
    return rankA > rankB ? NSOrderedAscending : rankA < rankB ? NSOrderedDescending : NSOrderedSame;
}

// The listener of every Wayland object of the connection: the event is handled in a pool of its own.
static int CGSWaylandDispatch(const void *kind, void *proxy, uint32_t opcode,
                              const struct wl_message *message,
                              union wl_argument *args)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    int result = CGSWaylandDispatchEvent(kind, proxy, opcode, message, args);
    [pool drain];
    return result;
}

@interface CGSConnectionWayland ()
- (void) processPendingEvents;
- (void) refreshHardwareState;
- (void) processPendingEventsLater;
- (void) scheduleAfterDispatchRun;
- (void) runAfterDispatchBlocks;
- (void) reportFocusMovedToAnotherClientIfNoToplevelIsShown;
#if !__BLOCKS__
- (void) refreshFinished;
- (void) afterDispatchRunFired;
- (BOOL) observeActivationRequests: (const char *) name;
#endif
- (void) seatCapabilities: (uint32_t) capabilities;
- (void) keyboardEvent: (uint32_t) opcode arguments: (union wl_argument *) args;
- (void) releaseKeyboard;
- (CGSWaylandPortalShortcuts *) portalShortcuts;
- (void) removeHotKeyWithUID: (int) uid notifyPortal: (BOOL) notify;
- (void) runQueuedPass;
- (CGSWaylandOutputManager *) newOutputManagerOnQueue: (struct wl_event_queue *) queue;
@end

static void socketCallback(CFSocketRef socket, CFSocketCallBackType type,
                           CFDataRef address, const void *data, void *info)
{
    @try {
        [(CGSConnectionWayland *) info processPendingEvents];
    } @catch (id exception) {
        // The exception goes on to the caller of the run loop. The socket enables its callback again only after a return.
        CFSocketEnableCallBacks(socket, kCFSocketReadCallBack);
        @throw;
    }
}

static void queuedPassCallback(void *info) {
    [(CGSConnectionWayland *) info runQueuedPass];
}

// One registered global hot key
@interface CGSWaylandHotKeyEntry : NSObject {
@public
    int uid;
    CGKeyCode virtualKey;
    CGEventFlags flags;
    BOOL enabled;
}
@end

@implementation CGSWaylandHotKeyEntry
@end

// The modifier flags a hot key is matched on.
static const CGEventFlags kHotKeyModifierMask =
    kCGEventFlagMaskShift | kCGEventFlagMaskControl | kCGEventFlagMaskAlternate | kCGEventFlagMaskCommand;

// A call to make once the events are dispatched, for code without Blocks.
@interface CGSWaylandDeferredCall : NSObject {
    id _target;
    SEL _action;
    id _object, _other;
}
- (id) initWithTarget: (id) target action: (SEL) action object: (id) object other: (id) other;
- (void) run;
@end

@implementation CGSWaylandDeferredCall
- (id) initWithTarget: (id) target action: (SEL) action object: (id) object other: (id) other {
    if ((self = [super init]) != nil) {
        _target = [target retain];
        _action = action;
        _object = [object retain];
        _other = [other retain];
    }
    return self;
}

- (void) dealloc {
    [_target release];
    [_object release];
    [_other release];
    [super dealloc];
}

- (void) run {
    // Two colons: the action takes the other argument as well.
    const char *name = sel_getName(_action);
    const char *colon = strchr(name, ':');
    if (colon != NULL && strchr(colon + 1, ':') != NULL)
        [_target performSelector: _action withObject: _object withObject: _other];
    else if (colon != NULL)
        [_target performSelector: _action withObject: _object];
    else
        [_target performSelector: _action];
}
@end

@implementation CGSConnectionWayland

- (void) getKeyRepeatDelay: (CFTimeInterval *) delay interval: (CFTimeInterval *) interval {
    if (_keyboard != NULL)
        [_keyboardDecoder getKeyRepeatDelay: delay interval: interval];
    else
        [super getKeyRepeatDelay: delay interval: interval];
}


+ (BOOL) isAvailable {
    // WaylandBackendSelected() is the decision AppKit's Wayland backend makes too (see
    // WaylandLibrary.h); CGS.m selects by NSPriority alone, so asking the same question keeps
    // both frameworks on the same display server.
    if (!WaylandBackendSelected())
        return NO;
    if (_CGSHostSessionVariable("WAYLAND_DISPLAY") == NULL) {
        NSLog(@"CoreGraphics Wayland backend: the Wayland backend was selected "
              @"but WAYLAND_DISPLAY is unset");
        return NO;
    }
    return YES;
}

- (instancetype) initWithConnectionID: (CGSConnectionID) connId {
    if (!WaylandLibraryLoad() || !WaylandCheckOpcodes()) {
        NSLog(@"CoreGraphics Wayland backend: unavailable, trying the next "
              @"backend");
        [self release];
        return nil;
    }

    self = [super initWithConnectionID: connId];
    if (self == nil)
        return nil;

    _outputs = [NSMutableArray new];
    // Before the first event: the seat gives the pointer, and with it work to do after the dispatch, during the setup.
    _afterDispatch = [NSMutableArray new];
    _warpLock = [NSLock new];
    _color = [[WaylandColorManager alloc] initWithDispatcher: CGSWaylandDispatch owner: self];
    _render = [[WaylandRenderManager alloc] initWithDispatcher: CGSWaylandDispatch];
    // The keyboard layout is described from the system default until the compositor's keymap arrives.
    _keymap = [[CGSWaylandKeymap alloc] init];
    if (_keymap != nil)
        _keyboardDecoder = [[CGSWaylandKeyboard alloc] initWithConnection: self keymap: _keymap];
    _pointerDecoder = [[CGSWaylandPointer alloc] initWithConnection: self];
    _touchDecoder = [[CGSWaylandTouch alloc] initWithConnection: self];
    _foreignToplevels = [[CGSWaylandForeignToplevels alloc] initWithConnection: self];
    _tabletDecoder = [[CGSWaylandTablet alloc] initWithConnection: self];
    _inputMethodDecoder = [[CGSWaylandInputMethod alloc] initWithConnection: self];

    _wlDisplay = WL.wl_display_connect(NULL);
    if (_wlDisplay == NULL) {
        const char *name = _CGSHostSessionVariable("WAYLAND_DISPLAY");
        NSLog(@"CoreGraphics Wayland backend: cannot connect to the compositor "
              @"(WAYLAND_DISPLAY=%s)", name ? name : "unset");
        [self release];
        return nil;
    }
    [_render setDisplay: _wlDisplay];

    union wl_argument args[1] = {{.o = NULL}};
    _registry = [self createObject: (struct wl_proxy *) _wlDisplay
                            opcode: WP_DISPLAY_GET_REGISTRY
                         interface: &wl_registry_interface
                         arguments: args
                              kind: CGSWaylandObjectRegistry
                            object: self];
    if (_registry == NULL) {
        [self release];
        return nil;
    }

    // The first roundtrip delivers the globals, the second the initial events
    // of the objects bound meanwhile (output geometry and modes).
    if (WL.wl_display_roundtrip(_wlDisplay) < 0 ||
        WL.wl_display_roundtrip(_wlDisplay) < 0)
    {
        NSLog(@"CoreGraphics Wayland backend: the compositor connection failed "
              @"during setup (error %d)", WL.wl_display_get_error(_wlDisplay));
        [self release];
        return nil;
    }

    if (_compositor == NULL || _wmBase == NULL) {
        NSLog(@"CoreGraphics Wayland backend: the compositor lacks%s%s",
              _compositor ? "" : " wl_compositor", _wmBase ? "" : " xdg_wm_base");
        [self release];
        return nil;
    }

    CFSocketContext context = {.version = 0, .info = self};
    _cfSocket = CFSocketCreateWithNative(kCFAllocatorDefault,
                                         WL.wl_display_get_fd(_wlDisplay),
                                         kCFSocketReadCallBack, socketCallback,
                                         &context);
    if (_cfSocket != NULL) {
        // The descriptor belongs to libwayland.
        CFSocketSetSocketFlags(_cfSocket, CFSocketGetSocketFlags(_cfSocket) &
                                                  ~kCFSocketCloseOnInvalidate);
        _source = CFSocketCreateRunLoopSource(kCFAllocatorDefault, _cfSocket, 0);
    }
    if (_source == NULL) {
        NSLog(@"CoreGraphics Wayland backend: cannot watch the compositor "
              @"connection");
        [self release];
        return nil;
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes);
    CFRunLoopSourceContext queuedContext = {.version = 0, .info = self, .perform = queuedPassCallback};
    // After the connection's own source, when both are due.
    _queuedSource = CFRunLoopSourceCreate(kCFAllocatorDefault, 1, &queuedContext);
    CFRunLoopAddSource(CFRunLoopGetMain(), _queuedSource, kCFRunLoopCommonModes);
    // The setup above may have queued work already.
    if (_afterDispatchRunQueued)
        [self signalQueuedPass];

    // Another process asks for the activation of this one's windows with a libnotify notification named
    // after this process (see _CGSActivateProcess). Only the process can ask the compositor for it, with
    // a token its windows' input gives it, so the observer that owns the windows is told, on the main
    // queue, which the run loop serves.
    char notificationName[64];
    snprintf(notificationName, sizeof(notificationName),
             kCGSProcessActivationNotificationPrefix "%d", (int) getpid());
#if __BLOCKS__
    // The block does not keep the connection alive (a __block variable is not retained); the token is
    // cancelled before the connection goes.
    __block CGSConnectionWayland *connection = self;
    _activationRegistered = notify_register_dispatch(notificationName, &_activationNotifyToken,
                                                     dispatch_get_main_queue(),
                                                     ^(int ignored) {
                                                         [connection performAfterDispatchTarget: connection
                                                                                         action: @selector(activationRequested)
                                                                                         object: nil
                                                                                          other: nil];
                                                     }) ==
                            NOTIFY_STATUS_OK;
#else
    _activationRegistered = [self observeActivationRequests: notificationName];
#endif

    // The clipboard: the general pasteboard shows the compositor's selection. This goes before the process makes its
    // first pasteboard, which is why the connection does it, not the framework with the windows.
    if (_dataDeviceManager != NULL && _seat != NULL) {
        _clipboard = [[CGSWaylandClipboard alloc] initWithConnection: self manager: _dataDeviceManager seat: _seat];
        if (_clipboard != nil) {
            _CGSHostClipboardStart(_clipboard);
            if (_extDataControlManager != NULL)
                [(CGSWaylandClipboard *) _clipboard observeDataControl: _extDataControlManager
                    deviceInterface: &ext_data_control_device_v1_interface seat: _seat];
            else if (_wlrDataControlManager != NULL)
                [(CGSWaylandClipboard *) _clipboard observeDataControl: _wlrDataControlManager
                    deviceInterface: &zwlr_data_control_device_v1_interface seat: _seat];
            _drag = [[CGSWaylandDrag alloc] initWithConnection: self clipboard: (CGSWaylandClipboard *) _clipboard];
            [(CGSWaylandClipboard *) _clipboard setDrag: _drag];
        }
    }
    [self observeDisplaySleepAssertions];

    _setupDone = YES;
    [self flush];
    return self;
}

- (void) dealloc {
    // Windows destroy wl_proxies and flush, so they have to go while the
    // display is still connected; -[CGSConnection dealloc] releases _windows
    // only after this body runs.
    @synchronized (_windows) {
        [_windows removeAllObjects];
    }

    [(CGSWaylandDrag *) _drag invalidate];
    [_drag release];
    [_clipboard invalidate];
    [_clipboard release];
    [(CGSWaylandPortalShortcuts *) _portalShortcuts invalidate];
    [_portalShortcuts release];
    if (_pointerTimestamps != NULL)
        WaylandMarshal(_pointerTimestamps, WP_INPUT_TIMESTAMPS_DESTROY, NULL,
                       WL_MARSHAL_FLAG_DESTROY, NULL);
    if (_keyboardTimestamps != NULL)
        WaylandMarshal(_keyboardTimestamps, WP_INPUT_TIMESTAMPS_DESTROY, NULL,
                       WL_MARSHAL_FLAG_DESTROY, NULL);
    if (_touchTimestamps != NULL)
        WaylandMarshal(_touchTimestamps, WP_INPUT_TIMESTAMPS_DESTROY, NULL,
                       WL_MARSHAL_FLAG_DESTROY, NULL);
    if (_inputTimestampsManager != NULL)
        WaylandMarshal(_inputTimestampsManager, WP_INPUT_TIMESTAMPS_MANAGER_DESTROY, NULL,
                       WL_MARSHAL_FLAG_DESTROY, NULL);
    if (_extDataControlManager != NULL)
        WaylandMarshal(_extDataControlManager, WP_DATA_CONTROL_DESTROY_MANAGER, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
    if (_wlrDataControlManager != NULL)
        WaylandMarshal(_wlrDataControlManager, WP_DATA_CONTROL_DESTROY_MANAGER, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
    if (_dataDeviceManager != NULL)
        WL.wl_proxy_destroy(_dataDeviceManager);
    [_afterDispatch release];

    if (_activationRegistered)
        notify_cancel(_activationNotifyToken);
#if !__BLOCKS__
    if (_activationSource != NULL) {
        CFRunLoopSourceInvalidate(_activationSource);
        CFRelease(_activationSource);
    }
    if (_activationPort != NULL) {
        CFMachPortInvalidate(_activationPort);
        CFRelease(_activationPort);
    }
#endif
    if (_assertionsNotifyRegistered)
        notify_cancel(_assertionsNotifyToken);
    if (_source != NULL) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes);
        CFRelease(_source);
    }
    if (_queuedSource != NULL) {
        CFRunLoopSourceInvalidate(_queuedSource);
        CFRelease(_queuedSource);
    }
    if (_cfSocket != NULL) {
        CFSocketInvalidate(_cfSocket);
        CFRelease(_cfSocket);
    }

    [_outputManager release];
    [_kdeOutputManager release];
    [(WaylandColorManager *) _color shutdown];
    [_color release];
    WaylandRenderManager *render = (WaylandRenderManager *) _render;
    [render shutdown];
    [self releaseKeyboard];
    [self endFocusHolder];
    [_keyboardDecoder release];
    [(CGSWaylandPointer *) _pointerDecoder stop];
    [_pointerDecoder release];
    [_warpLock release];
    [(CGSWaylandTouch *) _touchDecoder stop];
    [_touchDecoder release];
    [(CGSWaylandForeignToplevels *) _foreignToplevels stop];
    [_foreignToplevels release];
    [(CGSWaylandTablet *) _tabletDecoder stop];
    [_tabletDecoder release];
    [(CGSWaylandInputMethod *) _inputMethodDecoder stop];
    [_inputMethodDecoder release];
    if (_pointerGestures != NULL)
        WL.wl_proxy_destroy(_pointerGestures);
    [_hotKeys release];
    if (_seat != NULL)
        WL.wl_proxy_destroy(_seat);
    [_keymap release];
    if (_legacyLogicalOutputManager != NULL)
        WL.wl_proxy_destroy(_legacyLogicalOutputManager);
    if (_logicalOutputManager != NULL)
        WL.wl_proxy_destroy(_logicalOutputManager);
    for (CGSWaylandOutput *output in _outputs) {
        if (output->_logicalProxy != NULL)
            WaylandMarshal(output->_logicalProxy, WP_LOGICAL_OUTPUT_DESTROY, NULL,
                           WL_MARSHAL_FLAG_DESTROY, NULL);
        WL.wl_proxy_destroy(output->_proxy);
    }
    [_outputs release];

    if (render->_dmabuf != NULL)
        WL.wl_proxy_destroy(render->_dmabuf);
    if (render->_syncobjManager != NULL)
        WL.wl_proxy_destroy(render->_syncobjManager);
    if (render->_fifoManager != NULL)
        WL.wl_proxy_destroy(render->_fifoManager);
    [render release];
    _render = nil;

    if (_wlDisplay != NULL) {
        WL.wl_display_disconnect(_wlDisplay);
        _wlDisplay = NULL;
    }

    [super dealloc];
}

#pragma mark - Wayland plumbing

- (struct wl_proxy *) createObject: (struct wl_proxy *) proxy
                            opcode: (uint32_t) opcode
                         interface: (const struct wl_interface *) interface
                         arguments: (union wl_argument *) args
                              kind: (CGSWaylandObjectKind) kind
                            object: (id) object
{
    struct wl_proxy *created = WaylandMarshal(proxy, opcode, interface, 0, args);
    if (created == NULL) {
        NSLog(@"CoreGraphics Wayland backend: cannot create a %s",
              interface->name);
        return NULL;
    }
    if (kind != 0)
        WL.wl_proxy_add_dispatcher(created, ELFCALLS_STRIP(CGSWaylandDispatch),
                                   (void *) (uintptr_t) kind, object);
    return created;
}

- (struct wl_proxy *) bindGlobal: (uint32_t) name
                       interface: (const struct wl_interface *) interface
                         version: (uint32_t) version
                            kind: (CGSWaylandObjectKind) kind
                          object: (id) object
{
    union wl_argument args[4] = {
            {.u = name}, {.s = interface->name}, {.u = version}, {.o = NULL}};
    struct wl_proxy *proxy = WL.wl_proxy_marshal_array_flags(
            _registry, WP_REGISTRY_BIND, interface, version, 0, args);
    if (proxy == NULL) {
        NSLog(@"CoreGraphics Wayland backend: cannot bind %s", interface->name);
        return NULL;
    }
    if (kind != 0)
        WL.wl_proxy_add_dispatcher(proxy, ELFCALLS_STRIP(CGSWaylandDispatch),
                                   (void *) (uintptr_t) kind, object);
    return proxy;
}

- (void) attachDispatcherTo: (struct wl_proxy *) proxy
                       kind: (CGSWaylandObjectKind) kind
                     object: (id) object
{
    WL.wl_proxy_add_dispatcher(proxy, ELFCALLS_STRIP(CGSWaylandDispatch), (void *) (uintptr_t) kind, object);
}

- (void) flush {
    if (_wlDisplay != NULL)
        WL.wl_display_flush(_wlDisplay);
}

- (WaylandColorManager *) colorManager {
    return _color;
}

- (id) waylandColorManager {
    return _color;
}

- (BOOL) extendedDynamicRangeAvailable {
    return [[self colorManager] hasExtendedDynamicRange];
}

- (NSArray *) waylandWindows {
    NSMutableArray *windows = [NSMutableArray array];

    @synchronized (_windows) {
        for (NSNumber *key in _windows) {
            CGSWindow *window = [_windows objectForKey: key];
            if ([window isKindOfClass: [CGSWindowWayland class]])
                [windows addObject: window];
        }
    }
    return windows;
}

// The appmenu manager came or went: every window gives the compositor the address of its menu, or releases it.
- (void) notifyWindowsApplicationMenuManagerChanged {
    for (CGSWindowWayland *window in [self waylandWindows])
        [window applyApplicationMenu];
}

// The palette manager came or went: every dark window asks for its dark frame, or releases the request.
- (void) notifyWindowsPaletteManagerChanged {
    for (CGSWindowWayland *window in [self waylandWindows])
        [window applyDarkFrame];
}

- (BOOL) carriesApplicationMenuAddress {
    return _appMenuManager != NULL;
}

// The menu bar window is a layer surface along the top of the screen.
- (BOOL) placesMenuBar {
    return _layerShell != NULL;
}

- (void) notifyWindowsColorManagerAvailable {
    // The windows of the framework above share this manager (see -waylandColorManager).
    id observer = [CGSConnection nativeObserver];
    if ([observer respondsToSelector: @selector(nativeConnectionColorManagerAvailable)])
        [observer nativeConnectionColorManagerAvailable];
    @synchronized (_windows) {
        for (NSNumber *key in _windows) {
            CGSWindow *window = [_windows objectForKey: key];
            if ([window isKindOfClass: [CGSWindowWayland class]])
                [(CGSWindowWayland *) window colorManagerAvailable];
        }
    }
}

- (void) notifyWindowsRenderManagerAvailable {
    // The windows of the framework above share this manager (see -waylandRenderManager).
    id observer = [CGSConnection nativeObserver];
    if ([observer respondsToSelector: @selector(nativeConnectionRenderManagerAvailable)])
        [observer nativeConnectionRenderManagerAvailable];
    @synchronized (_windows) {
        for (NSNumber *key in _windows) {
            CGSWindow *window = [_windows objectForKey: key];
            if ([window isKindOfClass: [CGSWindowWayland class]])
                [(CGSWindowWayland *) window renderManagerAvailable];
        }
    }
}

- (WaylandRenderManager *) renderManager {
    return (WaylandRenderManager *) _render;
}

- (id) waylandRenderManager {
    return _render;
}

- (void) connectionFailed {
    // Matches AppKit's backend: a lost compositor connection leaves every proxy
    // unusable, and there is nothing to fall back to at this point.
    NSLog(@"CoreGraphics Wayland backend: lost the connection to the compositor "
          @"(error %d)", WL.wl_display_get_error(_wlDisplay));
    exit(1);
}

- (void) processPendingEvents {
    // The handlers autorelease the windows they look at. A program that has no pool of its own around its event loop (a
    // Carbon program) would keep them, and with them the pictures of the windows it disposes of.
    // Test: darling tests/src/carbon_window_dispose_events.c
    CGS_SCOPED_POOL;
    if (_wlDisplay == NULL)
        return;
    // Another thread (one that reads the pasteboard, say) sees what the main thread has taken so far: see -newQueueOfThread.
    if (!pthread_main_np()) {
        WL.wl_display_flush(_wlDisplay);
        return;
    }

    // The handlers that run below query the state of the keys and buttons; they see what the dispatch has delivered so far
    // and do not take events themselves (see -refreshHardwareState).
    _refreshingInput = YES;
    _dispatching = YES;
    while (WL.wl_display_prepare_read(_wlDisplay) != 0) {
        if (WL.wl_display_dispatch_pending(_wlDisplay) < 0)
            [self connectionFailed];
    }
    WL.wl_display_flush(_wlDisplay);

    struct pollfd pfd = {.fd = WL.wl_display_get_fd(_wlDisplay), .events = POLLIN};
    if (poll(&pfd, 1, 0) > 0) {
        if (WL.wl_display_read_events(_wlDisplay) < 0)
            [self connectionFailed];
    } else {
        WL.wl_display_cancel_read(_wlDisplay);
    }

    if (WL.wl_display_dispatch_pending(_wlDisplay) < 0)
        [self connectionFailed];
    _dispatching = NO;
    // What runs from here is allowed to raise; the hardware state must still be read afterwards.
    @try {
        if (_layoutChanged) {
            _layoutChanged = NO;
            [self displayLayoutChanged];
        }
        [self runAfterDispatchBlocks];

        // What the framework with the windows lives on the same connection: every listener of every
        // object on it has run, so the observer sends what it queued meanwhile. A change of the displays
        // is reported once the objects of both have seen it (a client's wl_output objects all get their
        // events from the same read).
        id observer = [CGSConnection nativeObserver];
        if (_layoutChangedForObserver) {
            _layoutChangedForObserver = NO;
            if ([observer respondsToSelector: @selector(nativeConnectionDisplayLayoutChanged)])
                [observer nativeConnectionDisplayLayoutChanged];
        }
        if ([observer respondsToSelector: @selector(nativeConnectionDidProcessEvents)])
            [observer nativeConnectionDidProcessEvents];

        WL.wl_display_flush(_wlDisplay);
    } @finally {
        _refreshingInput = NO;
    }
}

// The state of the keys, the buttons and the pointer is what the compositor has told the process, which the process only
// hears while it takes the compositor's events. A program that polls the state in a loop of its own, never turning the run
// loop (a wait for a key to be released, say), would never see a change, where on macOS the window server keeps the state
// up to date. A query on the main thread therefore takes what the compositor has sent so far, as a turn of the run loop
// would. The part of the pass that tells the framework above, which a program in the middle of an event must not run into,
// is left to the run loop; the next turn of it does that, since nothing is left on the connection to wake it.
- (void) refreshHardwareState {
    CGS_SCOPED_POOL; // for the handlers, as in -processPendingEvents
    if (_wlDisplay == NULL || _dispatching || _refreshingInput || !pthread_main_np())
        return;

    _refreshingInput = YES;
    _dispatching = YES;
    while (WL.wl_display_prepare_read(_wlDisplay) != 0) {
        if (WL.wl_display_dispatch_pending(_wlDisplay) < 0)
            [self connectionFailed];
    }
    WL.wl_display_flush(_wlDisplay);

    BOOL received = NO;
    struct pollfd pfd = {.fd = WL.wl_display_get_fd(_wlDisplay), .events = POLLIN};
    if (poll(&pfd, 1, 0) > 0) {
        received = YES;
        if (WL.wl_display_read_events(_wlDisplay) < 0)
            [self connectionFailed];
    } else {
        WL.wl_display_cancel_read(_wlDisplay);
    }

    if (WL.wl_display_dispatch_pending(_wlDisplay) < 0)
        [self connectionFailed];
    _dispatching = NO;
    _refreshingInput = NO;

    if (received)
        [self processPendingEventsLater];
}

// For events that were read outside of the run loop, which nothing on the connection announces to it any more.
- (void) processPendingEventsLater {
    if (__atomic_exchange_n(&_refreshFinishQueued, YES, __ATOMIC_ACQ_REL))
        return;
    [self signalQueuedPass];
}

- (struct wl_event_queue *) newQueueOfThread {
    return pthread_main_np() ? NULL : WL.wl_display_create_queue(_wlDisplay);
}

- (struct wl_event_queue *) holdEventReading {
    struct wl_event_queue *queue = [self newQueueOfThread];
    // A reader of a queue that stays empty: the others do not get to read before it gives up its turn.
    if (queue != NULL && WL.wl_display_prepare_read_queue(_wlDisplay, queue) != 0) {
        WL.wl_event_queue_destroy(queue);
        return NULL;
    }
    return queue;
}

- (void) letEventsBeRead: (struct wl_event_queue *) held {
    if (held == NULL)
        return;
    WL.wl_display_cancel_read(_wlDisplay);
    WL.wl_event_queue_destroy(held);
}

- (int) roundtripOnQueue: (struct wl_event_queue *) queue {
    if (queue == NULL)
        return pthread_main_np() ? WL.wl_display_roundtrip(_wlDisplay) : -1;
    int result = WL.wl_display_roundtrip_queue(_wlDisplay, queue);
    [self processPendingEventsLater];
    return result;
}

- (void) handOverObjects: (struct wl_proxy *const *) objects count: (unsigned) count ofQueue: (struct wl_event_queue *) queue {
    if (queue == NULL)
        return;
    // Between a successful prepare_read and the cancel no thread reads events, and the queue is empty: the main thread
    // gets what comes later, and nothing of it before what was dispatched here.
    int prepared;
    while ((prepared = WL.wl_display_prepare_read_queue(_wlDisplay, queue)) != 0)
        if (WL.wl_display_dispatch_queue_pending(_wlDisplay, queue) < 0)
            break;
    for (unsigned i = 0; i < count; i++)
        if (objects[i] != NULL)
            WL.wl_proxy_set_queue(objects[i], NULL);
    if (prepared == 0)
        WL.wl_display_cancel_read(_wlDisplay);
    WL.wl_event_queue_destroy(queue);
}

// What was queued runs in the framework above and in the program, which may raise. The run loop runs it, as it does for the
// events that arrive on the connection, so that an exception reaches the caller of the run loop (NSApplication reports it and
// goes on). libdispatch ends the process for one that leaves a block of the main queue.
- (void) signalQueuedPass {
    if (_queuedSource == NULL)
        return;
    CFRunLoopSourceSignal(_queuedSource);
    CFRunLoopWakeUp(CFRunLoopGetMain());
}

- (void) runQueuedPass {
    CGS_SCOPED_POOL; // as in -processPendingEvents
    BOOL events = __atomic_exchange_n(&_refreshFinishQueued, NO, __ATOMIC_ACQ_REL);

    __atomic_store_n(&_afterDispatchRunQueued, NO, __ATOMIC_RELEASE);
    if (events)
        [self processPendingEvents];
    else
        [self runAfterDispatchBlocks];
}

+ (int) nativeConnectionKind {
    return CGSNativeConnectionKindWayland;
}

#pragma mark - After the dispatch

// Protects _afterDispatch, which any thread may add to and the main thread empties. Held for the change of the array only,
// never while a queued call runs or is released.
static pthread_mutex_t afterDispatchLock = PTHREAD_MUTEX_INITIALIZER;

#if __BLOCKS__
- (void) performAfterDispatch: (void (^)(void)) block {
    block = [block copy];
    pthread_mutex_lock(&afterDispatchLock);
    [_afterDispatch addObject: block];
    pthread_mutex_unlock(&afterDispatchLock);
    [block release];
    // Outside a dispatch nothing would run the block before the compositor sends something. The main thread dispatches; it
    // may already be past its queue when another thread adds to it.
    if (!_dispatching || !pthread_main_np())
        [self scheduleAfterDispatchRun];
}
#endif

- (void) performAfterDispatchTarget: (id) target action: (SEL) action object: (id) object other: (id) other {
    CGSWaylandDeferredCall *call = [[CGSWaylandDeferredCall alloc] initWithTarget: target
                                                                           action: action
                                                                           object: object
                                                                            other: other];
    pthread_mutex_lock(&afterDispatchLock);
    [_afterDispatch addObject: call];
    pthread_mutex_unlock(&afterDispatchLock);
    [call release];
    if (!_dispatching || !pthread_main_np())
        [self scheduleAfterDispatchRun];
}

- (void) scheduleAfterDispatchRun {
    if (__atomic_exchange_n(&_afterDispatchRunQueued, YES, __ATOMIC_ACQ_REL))
        return;
    [self signalQueuedPass];
}

// Runs the blocks that were queued before this pass. Blocks queued by those blocks wait for the next run loop
// iteration, so that work which keeps queueing more work cannot keep the main thread here and starve the run loop.
- (void) runAfterDispatchBlocks {
    pthread_mutex_lock(&afterDispatchLock);
    NSArray *blocks = [_afterDispatch count] > 0 ? [_afterDispatch copy] : nil;
    [_afterDispatch removeAllObjects]; // the copy keeps them
    pthread_mutex_unlock(&afterDispatchLock);
    if (blocks == nil)
        return;
    NSUInteger next = 0, count = [blocks count];
    @try {
        while (next < count) {
            id entry = [blocks objectAtIndex: next++];
#if __BLOCKS__
            if (![entry isKindOfClass: [CGSWaylandDeferredCall class]]) {
                ((void (^)(void)) entry)();
                continue;
            }
#endif
            [(CGSWaylandDeferredCall *) entry run];
        }
    } @finally {
        // After a call that raised, the ones behind it still have to run: a window's configure may be among them.
        pthread_mutex_lock(&afterDispatchLock);
        if (next < count)
            [_afterDispatch replaceObjectsInRange: NSMakeRange(0, 0)
                             withObjectsFromArray: blocks
                                            range: NSMakeRange(next, count - next)];
        BOOL more = [_afterDispatch count] > 0;
        pthread_mutex_unlock(&afterDispatchLock);
        [blocks release];
        if (more)
            [self scheduleAfterDispatchRun];
    }
}


#pragma mark - Activation and order of the toplevel windows

// The toplevel windows of the UI layer that are ordered in, front to back as far as the process knows (see
// -[CGSWindowWayland orderRank]).
- (NSArray<NSNumber *> *) orderedToplevelWindowIDs {
    NSArray *windows = [self copyAllWindows];
    NSMutableArray<CGSWindowWayland *> *ordered = [NSMutableArray array];
    for (CGSWindow *candidate in windows)
        if ([candidate isKindOfClass: [CGSWindowWayland class]] && [(CGSWindowWayland *) candidate isOrderedIn] &&
            [(CGSWindowWayland *) candidate isUIToplevel])
            [ordered addObject: (CGSWindowWayland *) candidate];
    [windows release];
    [ordered sortUsingFunction: compareOrderRankFrontFirst context: NULL];
    NSMutableArray<NSNumber *> *result = [NSMutableArray arrayWithCapacity: [ordered count]];
    for (CGSWindowWayland *window in ordered)
        [result addObject: [NSNumber numberWithUnsignedInt: window.windowId]];
    return result;
}

// Puts a window directly above or directly below another in the order the process keeps of its windows. The windows
// that are ordered in are given new places from the back to the front, so every other window keeps its place relative
// to the rest. Nothing is asked of the compositor.
- (CGError) orderToplevel: (CGSWindowWayland *) window nextTo: (CGSWindowWayland *) sibling above: (BOOL) above {
    NSArray<NSNumber *> *ids = [self orderedToplevelWindowIDs];
    NSMutableArray<CGSWindowWayland *> *frontToBack = [NSMutableArray array];
    for (NSNumber *number in ids) {
        CGSWindow *other = [self windowForId: (CGSWindowID) [number unsignedIntValue]];
        if ([other isKindOfClass: [CGSWindowWayland class]] && other != window)
            [frontToBack addObject: (CGSWindowWayland *) other];
    }
    NSUInteger index = [frontToBack indexOfObjectIdenticalTo: sibling];
    if (index == NSNotFound || window == sibling)
        return kCGErrorIllegalArgument;
    [frontToBack insertObject: window atIndex: above ? index : index + 1];
    for (CGSWindowWayland *ordered in [frontToBack reverseObjectEnumerator])
        [ordered bumpOrder];
    return kCGSErrorSuccess;
}

// Another process asked for the windows of this one to be activated (see _CGSActivateProcess): the UI layer is told first,
// as it may be holding windows back until the application is activated, then the compositor is asked to focus the window
// that was active last.
#if !__BLOCKS__
static void activationMessageReceived(CFMachPortRef port, void *message, CFIndex size, void *info) {
    [(CGSConnectionWayland *) info activationRequested];
}

// The registration for the notification of the activation requests without libdispatch: notify(3) posts it as a message
// to a Mach port, which the main run loop serves. The connection is not retained; the token is cancelled before it goes.
- (BOOL) observeActivationRequests: (const char *) name {
    mach_port_t port = MACH_PORT_NULL;
    if (notify_register_mach_port(name, &port, 0, &_activationNotifyToken) != NOTIFY_STATUS_OK)
        return NO;
    CFMachPortContext context = {0, self, NULL, NULL, NULL};
    _activationPort = CFMachPortCreateWithPort(NULL, port, activationMessageReceived, &context, NULL);
    _activationSource = _activationPort != NULL ? CFMachPortCreateRunLoopSource(NULL, _activationPort, 0) : NULL;
    if (_activationSource != NULL)
        CFRunLoopAddSource(CFRunLoopGetMain(), _activationSource, kCFRunLoopCommonModes);
    return YES;
}
#endif

- (void) activationRequested {
    [self activationRequestedWithToken: nil];
}

- (void) activationRequestedWithToken: (NSString *) token {
    // The compositor reports the changes of the keyboard focus. When this process has it already, none will come: another
    // process became the front process without it. This posts the request again, for the windows.
    pid_t front = 0;
    if (_CGSNativeConnectionKeyboardFocus() != NULL &&
        (_CGSGetFrontProcess(&front) != kCGErrorSuccess || front != getpid()) &&
        _CGSRequestFrontApplication(getpid(), kCGSRequestFrontProcessFrontWindowOnly) == kCGErrorSuccess)
        return;
    [super activationRequested];
    CGSWindowWayland *window = [self windowForActivation];
    if (token != nil)
        [self activateWindow: window withToken: [token UTF8String]];
    else
        [self requestActivationOfWindow: window from: window];
}

// How long the compositor may take to answer with a token. It takes a fraction of a millisecond when it is idle.
static const int kActivationTokenTimeoutMs = 100;

// Compositors give a token only to the client whose surface has the focus, and only the holder of a token can move the
// focus. The answer comes to a queue of its own, so that nothing else is handled while it is waited for, which may be in the
// middle of an event. A token that comes later than that belongs to a destroyed object and is dropped by libwayland.
- (NSString *) copyActivationToken {
    struct wl_proxy *focus = [self keyboardFocus];
    if (_activation == NULL || focus == NULL)
        return nil;
    struct wl_event_queue *queue = WL.wl_display_create_queue(_wlDisplay);
    if (queue == NULL)
        return nil;
    union wl_argument none[1] = {{.o = NULL}};
    struct wl_proxy *request = [self createObject: _activation
                                           opcode: WP_ACTIVATION_GET_TOKEN
                                        interface: &xdg_activation_token_v1_interface
                                        arguments: none
                                             kind: CGSWaylandObjectGivenActivationToken
                                           object: self];
    if (request != NULL) {
        WL.wl_proxy_set_queue(request, queue);
        [self commitActivationToken: request forSurface: focus];

        const uint64_t end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + kActivationTokenTimeoutMs * 1000000ull;
        int result = 0;
        while (_givenActivationToken == nil && result >= 0) {
            const uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
            if (now >= end)
                break;
            if (WL.wl_display_prepare_read_queue(_wlDisplay, queue) == 0) {
                WL.wl_display_flush(_wlDisplay);
                struct pollfd pfd = {.fd = WL.wl_display_get_fd(_wlDisplay), .events = POLLIN};
                if (poll(&pfd, 1, (int) ((end - now) / 1000000) + 1) > 0)
                    result = WL.wl_display_read_events(_wlDisplay);
                else
                    WL.wl_display_cancel_read(_wlDisplay);
            }
            if (result >= 0)
                result = WL.wl_display_dispatch_queue_pending(_wlDisplay, queue);
        }
        WaylandMarshal(request, WP_ACTIVATION_TOKEN_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
        [self flush];
        [self processPendingEventsLater];
    }
    WL.wl_event_queue_destroy(queue);
    NSString *token = _givenActivationToken;
    _givenActivationToken = nil;
    return token;
}

- (CGSWindowWayland *) windowForActivation {
    CGSWindowWayland *best = nil;
    NSArray *windows = [self copyAllWindows];
    for (CGSWindow *candidate in windows) {
        if (![candidate isKindOfClass: [CGSWindowWayland class]])
            continue;
        CGSWindowWayland *window = (CGSWindowWayland *) candidate;
        if (![window isShown] || [window role] != CGSWaylandRoleToplevel)
            continue;
        if (best == nil || [window orderRank] > [best orderRank])
            best = window;
    }
    [best retain];
    [windows release];
    return [best autorelease];
}

- (BOOL) requestActivationOfWindow: (CGSWindowWayland *) window {
    CGSWindowWayland *requester = nil;
    NSArray *windows = [self copyAllWindows];
    for (CGSWindow *candidate in windows) {
        if (![candidate isKindOfClass: [CGSWindowWayland class]])
            continue;
        CGSWindowWayland *other = (CGSWindowWayland *) candidate;
        if (other == window || ![other isShown] || [other role] != CGSWaylandRoleToplevel || [other isMinimizedByRequest])
            continue;
        if (requester == nil || [other orderRank] > [requester orderRank])
            requester = other;
    }
    [requester retain];
    [windows release];
    BOOL requested = [self requestActivationOfWindow: window from: requester];
    [requester release];
    return requested;
}

- (BOOL) requestRestoreOfWindow: (CGSWindowWayland *) window {
    if (_activationToken != NULL || ![self requestActivationOfWindow: window])
        return NO;
    _activationRestores = YES;
    return YES;
}

- (BOOL) requestActivationOfWindow: (CGSWindowWayland *) window from: (CGSWindowWayland *) requester {
    if (_activation == NULL || window == nil || window->_surface == NULL)
        return NO;
    // A token is not made for a certain window. The window that is asked for last gets the one that is on its way.
    if (_activationToken != NULL) {
        if (_activationRestores)
            return NO;
        [window retain];
        [_activationWindow release];
        _activationWindow = window;
        return YES;
    }
    union wl_argument none[1] = {{.o = NULL}};
    _activationToken = [self createObject: _activation
                                   opcode: WP_ACTIVATION_GET_TOKEN
                                interface: &xdg_activation_token_v1_interface
                                arguments: none
                                     kind: CGSWaylandObjectActivationToken
                                   object: self];
    if (_activationToken == NULL)
        return NO;
    [self commitActivationToken: _activationToken forSurface: requester != nil ? requester->_surface : NULL];
    _activationWindow = [window retain];
    [self flush];
    return YES;
}

// Asks for the token on behalf of the surface, NULL for none, with the last input of the process.
- (void) commitActivationToken: (struct wl_proxy *) token forSurface: (struct wl_proxy *) surface {
    if (_inputSerial != 0 && _seat != NULL) {
        union wl_argument serial[2] = {{.u = _inputSerial}, {.o = (struct wl_object *) _seat}};
        WaylandMarshal(token, WP_ACTIVATION_TOKEN_SET_SERIAL, NULL, 0, serial);
    }
    if (surface != NULL) {
        union wl_argument forSurface[1] = {{.o = (struct wl_object *) surface}};
        WaylandMarshal(token, WP_ACTIVATION_TOKEN_SET_SURFACE, NULL, 0, forSurface);
    }
    WaylandMarshal(token, WP_ACTIVATION_TOKEN_COMMIT, NULL, 0, NULL);
}

- (void) cancelActivationRequest {
    if (_activationToken != NULL) {
        WaylandMarshal(_activationToken, WP_ACTIVATION_TOKEN_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
        _activationToken = NULL;
    }
    [_activationWindow release];
    _activationWindow = nil;
    _activationRestores = NO;
}

- (void) activationTokenDone: (const char *) token {
    [self activateWindow: _activationWindow withToken: token];
    [self cancelActivationRequest];
    [self flush];
}

- (void) activateWindow: (CGSWindowWayland *) window withToken: (const char *) token {
    if (_activation == NULL || window == nil || window->_surface == NULL)
        return;
    union wl_argument args[2] = {{.s = token}, {.o = (struct wl_object *) window->_surface}};
    WaylandMarshal(_activation, WP_ACTIVATION_ACTIVATE, NULL, 0, args);
    [self flush];
}

#pragma mark - Clipboard

// How long the serial of a press stays good for the clipboard after the keyboard focus left.
static const CFTimeInterval kInputSerialGrace = 1.0;

- (void) inputPressedWithSerial: (uint32_t) serial {
    _inputSerial = serial;
    _inputSerialTime = CFAbsoluteTimeGetCurrent();
    [(CGSWaylandClipboard *) _clipboard inputAvailable];
}

- (uint32_t) pressSerial {
    return _inputSerial;
}

- (uint32_t) clipboardSerial {
    if (_inputSerial == 0)
        return 0;
    if ([self keyboardFocus] != NULL)
        return _inputSerial;
    // A key or click still being handled entitles its writes to the selection even when the focus left right
    // after it, as when a virtual keyboard is removed a few milliseconds after its key.
    return CFAbsoluteTimeGetCurrent() - _inputSerialTime < kInputSerialGrace ? _inputSerial : 0;
}

#pragma mark - Events

- (void) registryGlobal: (uint32_t) name
              interface: (const char *) interface
                version: (uint32_t) version
{
    if (strcmp(interface, "wl_compositor") == 0 && _compositor == NULL) {
        _compositor = [self bindGlobal: name interface: &wl_compositor_interface
                               version: MIN(version, 4u)
                                   kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "wl_subcompositor") == 0 && _subcompositor == NULL) {
        _subcompositor = [self bindGlobal: name interface: &wl_subcompositor_interface
                                  version: 1
                                     kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "wl_shm") == 0 && _shm == NULL) {
        _shm = [self bindGlobal: name interface: &wl_shm_interface
                        version: 1
                           kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "xdg_wm_base") == 0 && _wmBase == NULL) {
        _wmBase = [self bindGlobal: name interface: &xdg_wm_base_interface
                           version: MIN(version, 7u)
                              kind: CGSWaylandObjectWmBase object: self];
    } else if (strcmp(interface, "zwlr_layer_shell_v1") == 0 && _layerShell == NULL) {
        _layerShell = [self bindGlobal: name interface: &zwlr_layer_shell_v1_interface
                               version: MIN(version, 4u)
                                  kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "org_kde_plasma_shell") == 0 && _plasmaShell == NULL) {
        // Version 2 adds set_skip_taskbar, version 5 set_skip_switcher.
        _plasmaShellVersion = MIN(version, 5u);
        _plasmaShell = [self bindGlobal: name interface: &org_kde_plasma_shell_interface
                                version: _plasmaShellVersion
                                   kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "org_kde_kwin_appmenu_manager") == 0 && _appMenuManager == NULL) {
        // Version 2 adds the manager's release request.
        _appMenuManagerName = name;
        _appMenuManagerVersion = MIN(version, 2u);
        _appMenuManager = [self bindGlobal: name interface: &org_kde_kwin_appmenu_manager_interface
                                   version: _appMenuManagerVersion
                                      kind: CGSWaylandObjectNone object: nil];
        [self notifyWindowsApplicationMenuManagerChanged];
    } else if (strcmp(interface, "org_kde_kwin_server_decoration_palette_manager") == 0 && _paletteManager == NULL) {
        _paletteManagerName = name;
        _paletteManager = [self bindGlobal: name interface: &org_kde_kwin_server_decoration_palette_manager_interface
                                   version: 1
                                      kind: CGSWaylandObjectNone object: nil];
        [self notifyWindowsPaletteManagerChanged];
    } else if (strcmp(interface, "zxdg_decoration_manager_v1") == 0 && _decorationManager == NULL) {
        _decorationManager = [self bindGlobal: name interface: &zxdg_decoration_manager_v1_interface
                                      version: MIN(version, 2u)
                                         kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "wp_color_manager_v1") == 0 &&
               ((WaylandColorManager *) _color)->_colorManager == NULL) {
        uint32_t managerVersion = MIN(version, (uint32_t) wp_color_manager_v1_interface.version);
        struct wl_proxy *proxy = [self bindGlobal: name interface: &wp_color_manager_v1_interface
                                          version: managerVersion
                                             kind: (CGSWaylandObjectKind) WaylandColorObjectManager
                                           object: _color];
        [(WaylandColorManager *) _color bindColorManager: proxy
                                                 version: managerVersion name: name];
        [self notifyWindowsColorManagerAvailable];
    } else if (strcmp(interface, "wp_color_representation_manager_v1") == 0 &&
               ((WaylandColorManager *) _color)->_representationManager == NULL) {
        struct wl_proxy *proxy = [self bindGlobal: name
                                         interface: &wp_color_representation_manager_v1_interface
                                          version: 1
                                             kind: (CGSWaylandObjectKind) WaylandColorObjectRepresentationManager
                                           object: _color];
        [(WaylandColorManager *) _color bindRepresentationManager: proxy version: 1 name: name];
        [self notifyWindowsColorManagerAvailable];
    } else if (strcmp(interface, "zwp_linux_dmabuf_v1") == 0 &&
               ((WaylandRenderManager *) _render)->_dmabuf == NULL) {
        uint32_t renderVersion = MIN(version, (uint32_t) zwp_linux_dmabuf_v1_interface.version);
        struct wl_proxy *proxy = [self bindGlobal: name
                                         interface: &zwp_linux_dmabuf_v1_interface
                                          version: renderVersion
                                             kind: CGSWaylandObjectNone object: nil];
        [(WaylandRenderManager *) _render bindDMABuf: proxy version: renderVersion name: name];
        [self notifyWindowsRenderManagerAvailable];
    } else if (strcmp(interface, "wp_linux_drm_syncobj_manager_v1") == 0 &&
               ((WaylandRenderManager *) _render)->_syncobjManager == NULL) {
        struct wl_proxy *proxy = [self bindGlobal: name
                                         interface: &wp_linux_drm_syncobj_manager_v1_interface
                                          version: 1
                                             kind: CGSWaylandObjectNone object: nil];
        [(WaylandRenderManager *) _render bindSyncobjManager: proxy name: name];
        [self notifyWindowsRenderManagerAvailable];
    } else if (strcmp(interface, "wp_fifo_manager_v1") == 0 &&
               ((WaylandRenderManager *) _render)->_fifoManager == NULL) {
        struct wl_proxy *proxy = [self bindGlobal: name
                                         interface: &wp_fifo_manager_v1_interface
                                          version: 1
                                             kind: CGSWaylandObjectNone object: nil];
        [(WaylandRenderManager *) _render bindFifoManager: proxy name: name];
        [self notifyWindowsRenderManagerAvailable];
    } else if (strcmp(interface, "wl_seat") == 0 && _seat == NULL) {
        // Version 4 adds wl_keyboard.repeat_info, 5 wl_pointer.frame and 8 wl_pointer.axis_value120. A
        // protocol table older than that offers less.
        _seat = [self bindGlobal: name interface: &wl_seat_interface
                         version: MIN(MIN(version, 8u), (uint32_t) wl_seat_interface.version)
                            kind: CGSWaylandObjectSeat object: self];
        [(CGSWaylandTablet *) _tabletDecoder seatBound: _seat name: name];
        [(CGSWaylandInputMethod *) _inputMethodDecoder seatBound: _seat name: name];
    } else if (strcmp(interface, "zwp_text_input_manager_v3") == 0 &&
               [(CGSWaylandInputMethod *) _inputMethodDecoder managerName] == 0) {
        struct wl_proxy *manager = [self bindGlobal: name
                                          interface: &zwp_text_input_manager_v3_interface
                                            version: 1
                                               kind: CGSWaylandObjectNone object: nil];
        [(CGSWaylandInputMethod *) _inputMethodDecoder managerBound: manager name: name seat: _seat];
    } else if (strcmp(interface, "zwp_tablet_manager_v2") == 0 &&
               [(CGSWaylandTablet *) _tabletDecoder manager] == NULL) {
        // Tablet seats are made from the wl_seat, whether or not it has pointer or keyboard
        // capability: wl_seat.capabilities says nothing about tablets.
        uint32_t managerName = name;
        struct wl_proxy *manager = [self bindGlobal: name
                                          interface: &zwp_tablet_manager_v2_interface
                                            version: 1
                                               kind: CGSWaylandObjectNone object: nil];
        [(CGSWaylandTablet *) _tabletDecoder managerBound: manager name: managerName seat: _seat];
    } else if (strcmp(interface, "ext_data_control_manager_v1") == 0 && _extDataControlManager == NULL) {
        _extDataControlManager = [self bindGlobal: name interface: &ext_data_control_manager_v1_interface
                                         version: 1 kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "zwlr_data_control_manager_v1") == 0 && _wlrDataControlManager == NULL) {
        _wlrDataControlManager = [self bindGlobal: name interface: &zwlr_data_control_manager_v1_interface
                                         version: 1 kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "wl_data_device_manager") == 0 && _dataDeviceManager == NULL) {
        _dataDeviceManager = [self bindGlobal: name interface: &wl_data_device_manager_interface
                                      version: MIN(version, 3u)
                                         kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "zwp_pointer_constraints_v1") == 0 && _pointerConstraints == NULL) {
        _pointerConstraintsName = name;
        _pointerConstraints = [self bindGlobal: name interface: &zwp_pointer_constraints_v1_interface
                                       version: 1 kind: CGSWaylandObjectNone object: nil];
        [(CGSWaylandPointer *) _pointerDecoder pointerLockGlobalsChanged];
    } else if (strcmp(interface, "zwp_relative_pointer_manager_v1") == 0 && _relativePointerManager == NULL) {
        _relativePointerManagerName = name;
        _relativePointerManager = [self bindGlobal: name interface: &zwp_relative_pointer_manager_v1_interface
                                           version: 1 kind: CGSWaylandObjectNone object: nil];
        [(CGSWaylandPointer *) _pointerDecoder pointerLockGlobalsChanged];
    } else if (strcmp(interface, "wp_pointer_warp_v1") == 0 && _pointerWarp == NULL) {
        _pointerWarpName = name;
        _pointerWarp = [self bindGlobal: name interface: &wp_pointer_warp_v1_interface
                                version: 1 kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "wp_cursor_shape_manager_v1") == 0 && _cursorShapeManager == NULL) {
        _cursorShapeManagerName = name;
        _cursorShapeManager = [self bindGlobal: name interface: &wp_cursor_shape_manager_v1_interface
                                       version: MIN(version, (uint32_t) wp_cursor_shape_manager_v1_interface.version)
                                          kind: CGSWaylandObjectNone object: nil];
        [(CGSWaylandPointer *) _pointerDecoder cursorGlobalsChanged];
    } else if (strcmp(interface, "zwlr_foreign_toplevel_manager_v1") == 0 && _foreignToplevelManager == NULL) {
        _foreignToplevelManagerName = name;
        _foreignToplevelManager = [self bindGlobal: name interface: &zwlr_foreign_toplevel_manager_v1_interface
                                           version: 1 kind: CGSWaylandObjectForeignToplevelManager
                                            object: _foreignToplevels];
        [(CGSWaylandForeignToplevels *) _foreignToplevels setManager: _foreignToplevelManager];
    } else if (strcmp(interface, "xdg_activation_v1") == 0 && _activation == NULL) {
        _activationName = name;
        _activation = [self bindGlobal: name interface: &xdg_activation_v1_interface
                               version: 1 kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "wp_alpha_modifier_v1") == 0 && _alphaModifierManager == NULL) {
        _alphaModifierManagerName = name;
        _alphaModifierManager = [self bindGlobal: name interface: &wp_alpha_modifier_v1_interface
                                         version: 1 kind: CGSWaylandObjectNone object: nil];
        // A window made before the global arrived gets its opacity now.
        @synchronized (_windows) {
            for (NSNumber *key in _windows) {
                CGSWindow *window = [_windows objectForKey: key];
                if ([window isKindOfClass: [CGSWindowWayland class]])
                    [(CGSWindowWayland *) window alphaModifierAvailable];
            }
        }
    } else if (strcmp(interface, "wp_fractional_scale_manager_v1") == 0 && _fractionalScaleManager == NULL) {
        _fractionalScaleManagerName = name;
        _fractionalScaleManager = [self bindGlobal: name interface: &wp_fractional_scale_manager_v1_interface
                                           version: 1 kind: CGSWaylandObjectNone object: nil];
        [(CGSWaylandPointer *) _pointerDecoder cursorGlobalsChanged];
    } else if (strcmp(interface, "wp_viewporter") == 0 && _viewporter == NULL) {
        _viewporterName = name;
        _viewporter = [self bindGlobal: name interface: &wp_viewporter_interface
                               version: 1 kind: CGSWaylandObjectNone object: nil];
    } else if (strcmp(interface, "zwp_pointer_gestures_v1") == 0 && _pointerGestures == NULL) {
        // Version 2 adds release, version 3 the hold gesture.
        _pointerGesturesName = name;
        _pointerGestures = [self bindGlobal: name interface: &zwp_pointer_gestures_v1_interface
                                    version: MIN(version, 3u) kind: CGSWaylandObjectNone object: nil];
        [(CGSWaylandPointer *) _pointerDecoder pointerGesturesChanged];
    } else if (strcmp(interface, "zwp_input_timestamps_manager_v1") == 0 && _inputTimestampsManager == NULL) {
        _inputTimestampsName = name;
        _inputTimestampsManager = [self bindGlobal: name
                                         interface: &zwp_input_timestamps_manager_v1_interface
                                           version: 1
                                              kind: CGSWaylandObjectNone object: nil];
        [self updateInputTimestamps];
    } else if (strcmp(interface, "zxdg_output_manager_v1") == 0 && _logicalOutputManager == NULL) {
        _logicalOutputManagerName = name;
        _logicalOutputManager = [self bindGlobal: name interface: &zxdg_output_manager_v1_interface
                                         version: MIN(version, 3u)
                                            kind: CGSWaylandObjectNone object: nil];
        @synchronized (self) {
            for (CGSWaylandOutput *output in _outputs)
                [self attachLogicalOutput: output];
        }
    } else if (strcmp(interface, "zwlr_output_manager_v1") == 0 && _outputManager == nil) {
        _outputManagerName = name;
        _outputManager = [CGSWaylandOutputManager alloc];
        struct wl_proxy *proxy = [self bindGlobal: name interface: &zwlr_output_manager_v1_interface
                                          version: 1 kind: CGSWaylandObjectOutputManager
                                           object: _outputManager];
        _outputManager = [_outputManager initWithConnection: self manager: proxy queue: NULL];
    } else if (strncmp(interface, "kde_output_", strlen("kde_output_")) == 0) {
        if (_kdeOutputManager == nil)
            _kdeOutputManager = [[CGSWaylandKDEOutputManager alloc] initWithConnection: self];
        [(CGSWaylandKDEOutputManager *) _kdeOutputManager globalAdded: name interface: interface version: version];
    } else if (strcmp(interface, "wl_output") == 0) {
        CGSWaylandOutput *output = [CGSWaylandOutput new];
        output->_connection = self;
        output->_name = name;
        output->_current.scale = output->_pending.scale = 1;
        // Version 2 has scale and done, version 4 the name and the description.
        output->_version = MIN(version, MIN(4u, wl_output_interface.version));
        output->_pendingModes = [NSMutableArray new];
        output->_modes = [NSArray new];
        output->_proxy = [self bindGlobal: name interface: &wl_output_interface
                                  version: output->_version
                                     kind: CGSWaylandObjectOutput object: output];
        if (output->_proxy == NULL) {
            [output release];
            return;
        }
        @synchronized (self) {
            [_outputs addObject: output];
            [self attachLogicalOutput: output];
            [(WaylandColorManager *) _color observeOutput: output->_proxy];
        }
        [output release];
    }
}

// The compositor's logical description of an output (its place in the layout and its size in
// logical units), where it offers xdg-output.
- (void) attachLogicalOutput: (CGSWaylandOutput *) output {
    if (_logicalOutputManager == NULL || output->_logicalProxy != NULL)
        return;
    struct wl_proxy *manager = _logicalOutputManager;
    // A typed new_id inherits the server-side manager version. A core v1 output cannot receive
    // wl_output.done, so it needs a genuinely v2 factory binding.
    if (output->_version < 2 && WL.wl_proxy_get_version(manager) >= 3) {
        if (_legacyLogicalOutputManager == NULL)
            _legacyLogicalOutputManager = [self bindGlobal: _logicalOutputManagerName
                    interface: &zxdg_output_manager_v1_interface version: 2
                         kind: CGSWaylandObjectNone object: nil];
        manager = _legacyLogicalOutputManager;
    }
    if (manager == NULL)
        return;
    output->_logicalVersion = WL.wl_proxy_get_version(manager);
    union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) output->_proxy}};
    output->_logicalProxy = [self createObject: manager
                                        opcode: WP_LOGICAL_MANAGER_GET_OUTPUT
                                     interface: &zxdg_output_v1_interface
                                     arguments: args
                                          kind: CGSWaylandObjectLogicalOutput
                                        object: output];
}

- (void) registryGlobalRemove: (uint32_t) name {
    WaylandRenderManager *render = (WaylandRenderManager *) _render;
    struct wl_proxy *renderManagerProxy = NULL;
    if (name != 0)
        renderManagerProxy =
            name == render->_dmabufName ? render->_dmabuf :
            name == render->_syncobjManagerName ? render->_syncobjManager :
            name == render->_fifoManagerName ? render->_fifoManager : NULL;
    [render globalRemoved: name];
    if (renderManagerProxy != NULL)
        WL.wl_proxy_destroy(renderManagerProxy);

    [(WaylandColorManager *) _color globalRemoved: name];
    if (_appMenuManager != NULL && name == _appMenuManagerName) {
        struct wl_proxy *manager = _appMenuManager;
        uint32_t version = _appMenuManagerVersion;
        _appMenuManager = NULL;
        _appMenuManagerName = 0;
        // The windows release their appmenu objects while the manager is gone.
        [self notifyWindowsApplicationMenuManagerChanged];
        if (version >= 2)
            WaylandMarshal(manager, WP_APPMENU_MANAGER_RELEASE, NULL, WL_MARSHAL_FLAG_DESTROY,
                           (union wl_argument[1]) {{.o = NULL}});
        else
            WL.wl_proxy_destroy(manager);
        return;
    }
    if (_paletteManager != NULL && name == _paletteManagerName) {
        struct wl_proxy *manager = _paletteManager;
        _paletteManager = NULL;
        _paletteManagerName = 0;
        [self notifyWindowsPaletteManagerChanged];
        WL.wl_proxy_destroy(manager); // version 1 has no request for it
        return;
    }
    if (name == [(CGSWaylandInputMethod *) _inputMethodDecoder managerName]) {
        [(CGSWaylandInputMethod *) _inputMethodDecoder managerRemoved];
        return;
    }
    if ([(CGSWaylandTablet *) _tabletDecoder manager] != NULL &&
        name == [(CGSWaylandTablet *) _tabletDecoder managerName]) {
        [(CGSWaylandTablet *) _tabletDecoder managerRemoved];
        return;
    }
    if (_seat != NULL && name == [(CGSWaylandTablet *) _tabletDecoder seatName]) {
        // The wl_seat proxy is invalid once its global is gone; a later tablet manager must not
        // be given it. Pointer, touch and keyboard end as when the seat drops them.
        [self seatCapabilities: 0];
        _seat = NULL;
        [(CGSWaylandInputMethod *) _inputMethodDecoder seatRemoved];
        [(CGSWaylandTablet *) _tabletDecoder seatRemoved];
        return;
    }
    if ((_pointerConstraints != NULL && name == _pointerConstraintsName) ||
        (_relativePointerManager != NULL && name == _relativePointerManagerName)) {
        // The lock objects go before the global that made them.
        [(CGSWaylandPointer *) _pointerDecoder releasePointerLockObjects];
        struct wl_proxy **global = name == _pointerConstraintsName ? &_pointerConstraints : &_relativePointerManager;
        WL.wl_proxy_destroy(*global);
        *global = NULL;
        if (name == _pointerConstraintsName)
            _pointerConstraintsName = 0;
        else
            _relativePointerManagerName = 0;
        [(CGSWaylandPointer *) _pointerDecoder pointerLockGlobalsChanged];
        return;
    }
    if (_foreignToplevelManager != NULL && name == _foreignToplevelManagerName) {
        [(CGSWaylandForeignToplevels *) _foreignToplevels stop];
        WaylandMarshal(_foreignToplevelManager, WP_FOREIGN_TOPLEVEL_MANAGER_STOP, NULL, 0, NULL);
        [self flush];
        _foreignToplevelManager = NULL;
        _foreignToplevelManagerName = 0;
        return;
    }
    if (_activation != NULL && name == _activationName) {
        [self cancelActivationRequest];
        WaylandMarshal(_activation, WP_ACTIVATION_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
        _activation = NULL;
        _activationName = 0;
        return;
    }
    if (_alphaModifierManager != NULL && name == _alphaModifierManagerName) {
        // The protocol says objects created with the manager survive its destruction.
        WaylandMarshal(_alphaModifierManager, WP_ALPHA_MODIFIER_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
        _alphaModifierManager = NULL;
        _alphaModifierManagerName = 0;
        return;
    }
    if (_pointerWarp != NULL && name == _pointerWarpName) {
        WaylandMarshal(_pointerWarp, WP_POINTER_WARP_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
        _pointerWarp = NULL;
        _pointerWarpName = 0;
        return;
    }
    if (_cursorShapeManager != NULL && name == _cursorShapeManagerName) {
        struct wl_proxy *manager = _cursorShapeManager;
        _cursorShapeManager = NULL;
        _cursorShapeManagerName = 0;
        [(CGSWaylandPointer *) _pointerDecoder cursorGlobalsChanged];
        WaylandMarshal(manager, WP_CURSOR_SHAPE_MANAGER_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
        return;
    }
    if (_fractionalScaleManager != NULL && name == _fractionalScaleManagerName) {
        struct wl_proxy *manager = _fractionalScaleManager;
        _fractionalScaleManager = NULL;
        _fractionalScaleManagerName = 0;
        [(CGSWaylandPointer *) _pointerDecoder cursorGlobalsChanged];
        WaylandMarshal(manager, WP_FRACTIONAL_MANAGER_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
        return;
    }
    if (_viewporter != NULL && name == _viewporterName) {
        struct wl_proxy *viewporter = _viewporter;
        _viewporter = NULL;
        _viewporterName = 0;
        WaylandMarshal(viewporter, WP_VIEWPORTER_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
        return;
    }
    if (_pointerGestures != NULL && name == _pointerGesturesName) {
        struct wl_proxy *gestures = _pointerGestures;
        _pointerGestures = NULL;
        _pointerGesturesName = 0;
        [(CGSWaylandPointer *) _pointerDecoder pointerGesturesChanged];
        // wl_pointer_gestures.release exists from version 2.
        if (WL.wl_proxy_get_version(gestures) >= 2)
            WaylandMarshal(gestures, WP_GESTURES_RELEASE, NULL, WL_MARSHAL_FLAG_DESTROY, NULL);
        else
            WL.wl_proxy_destroy(gestures);
        return;
    }
    if (_inputTimestampsManager != NULL && name == _inputTimestampsName) {
        // Timestamp objects made from a manager stay valid after it goes away.
        WaylandMarshal(_inputTimestampsManager, WP_INPUT_TIMESTAMPS_MANAGER_DESTROY, NULL,
                       WL_MARSHAL_FLAG_DESTROY, NULL);
        _inputTimestampsManager = NULL;
        _inputTimestampsName = 0;
        return;
    }
    [(CGSWaylandKDEOutputManager *) _kdeOutputManager globalRemoved: name];
    if (_outputManager != nil && name == _outputManagerName) {
        [_outputManager release];
        _outputManager = nil;
        _outputManagerName = 0;
        return;
    }
    if (_logicalOutputManager != NULL && name == _logicalOutputManagerName) {
        if (_legacyLogicalOutputManager != NULL)
            WaylandMarshal(_legacyLogicalOutputManager, WP_LOGICAL_MANAGER_DESTROY, NULL,
                           WL_MARSHAL_FLAG_DESTROY, NULL);
        WaylandMarshal(_logicalOutputManager, WP_LOGICAL_MANAGER_DESTROY, NULL,
                       WL_MARSHAL_FLAG_DESTROY, NULL);
        _logicalOutputManager = _legacyLogicalOutputManager = NULL;
        _logicalOutputManagerName = 0;
        // Existing logical-output children survive the removal of their factory.
        return;
    }

    BOOL removed = NO;
    @synchronized (self) {
        for (NSUInteger i = 0; i < [_outputs count]; i++) {
            CGSWaylandOutput *output = [_outputs objectAtIndex: i];
            if (output->_name != name)
                continue;
            if (output->_logicalProxy != NULL)
                WaylandMarshal(output->_logicalProxy, WP_LOGICAL_OUTPUT_DESTROY, NULL,
                               WL_MARSHAL_FLAG_DESTROY, NULL);
            WL.wl_proxy_destroy(output->_proxy);
            [_outputs removeObjectAtIndex: i];
            removed = YES;
            break;
        }
    }
    if (removed)
        [self outputsChanged];
}

// An output's image description (primaries, transfer function, luminances) changed. The screens are
// rebuilt with the new values; the observer is told separately so it can post
// NSScreenColorSpaceDidChangeNotification.
- (void) waylandColorManagerOutputInfoChanged: (WaylandColorManager *) manager {
    (void) manager;
    [self invalidateScreens];
    _layoutChanged = YES; // the program's callbacks are told after the dispatch
    id observer = [CGSConnection nativeObserver];
    if ([observer respondsToSelector: @selector(nativeConnectionDisplayColorSpaceChanged)])
        [observer nativeConnectionDisplayColorSpaceChanged];
}

// A color manager global went away: the cached descriptions are gone, so rebuild the screens
// the same way as when an output's description changes.
- (void) waylandColorManagerDidLoseGlobal: (WaylandColorManager *) manager {
    [self waylandColorManagerOutputInfoChanged: manager];
}

// A window's preferred content description changed. CoreGraphics owns the feedback proxy, but only
// the framework above knows which window it belongs to, so hand the change to its observer.
- (void) waylandColorManagerPreferredInfoChanged: (WaylandColorManager *) manager
                                     forFeedback: (struct wl_proxy *) feedback
{
    (void) manager;
    id observer = [CGSConnection nativeObserver];
    if ([observer respondsToSelector: @selector(nativeConnectionSurfaceColorPreferenceChanged:)])
        [observer nativeConnectionSurfaceColorPreferenceChanged: feedback];
}

// What changed in the outputs is a change of the displays, for the callbacks once the setup is over.
- (void) outputsChanged {
    [self invalidateScreens];
    // The program's callbacks are told after the dispatch (see -processPendingEvents).
    if (_setupDone)
        _layoutChanged = _layoutChangedForObserver = YES;
}

- (void) publishOutput: (CGSWaylandOutput *) output {
    @synchronized (self) {
        output->_current = output->_pending;
        [output->_outputName release];
        output->_outputName = [output->_pendingName copy];
        [output->_outputDescription release];
        output->_outputDescription = [output->_pendingDescription copy];
        if (output->_logicalVersion >= 3)
            output->_logicalCurrent = output->_logicalPending;
        [output->_modes release];
        output->_modes = [output->_pendingModes copy];
    }
    if (output->_freeArea == nil && _layerShell != NULL)
        output->_freeArea = [[CGSWaylandFreeArea alloc] initWithConnection: self output: output->_proxy];
    [self outputsChanged];
}

- (void) outputEvent: (uint32_t) opcode
              output: (CGSWaylandOutput *) output
           arguments: (union wl_argument *) args
{
    switch (opcode) {
    case WP_OUTPUT_EV_GEOMETRY:
        // The transform is the eighth argument. Ignore unknown enum values.
        if (args[7].i >= 0 && args[7].i <= 7)
            output->_pending.transform = args[7].i;
        output->_pending.x = args[0].i;
        output->_pending.y = args[1].i;
        break;
    case WP_OUTPUT_EV_MODE: {
        if (args[1].i <= 0 || args[2].i <= 0 || args[3].i < 0)
            return;
        if (args[0].u & WP_OUTPUT_MODE_CURRENT) {
            output->_pending.width = args[1].i;
            output->_pending.height = args[2].i;
            output->_pending.refresh = args[3].i;
        }
        // Kept in device pixels; the scale of the output turns them into points when the
        // displays are described.
        NSDictionary *mode = [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithInt: args[1].i], @"Width",
            [NSNumber numberWithInt: args[2].i], @"Height",
            [NSNumber numberWithInt: 24], @"Depth",
            [NSNumber numberWithDouble: args[3].i / 1000.0], @"RefreshRate",
            nil];
        if (![output->_pendingModes containsObject: mode])
            [output->_pendingModes addObject: mode];
        break;
    }
    case WP_OUTPUT_EV_SCALE:
        output->_pending.scale = MAX(args[0].i, 1);
        break;
    case WP_OUTPUT_EV_NAME:
    case WP_OUTPUT_EV_DESCRIPTION: {
        NSString *text = args[0].s != NULL ? [NSString stringWithUTF8String: args[0].s] : nil;
        if (opcode == WP_OUTPUT_EV_NAME) {
            [output->_pendingName release];
            output->_pendingName = [text copy];
        } else {
            [output->_pendingDescription release];
            output->_pendingDescription = [text copy];
        }
        return; // Published with the next done event.
    }
    case WP_OUTPUT_EV_DONE:
        [self publishOutput: output];
        return;
    default:
        return;
    }
    // Version 1 has no done event.
    if (output->_version < 2)
        [self publishOutput: output];
}

- (void) logicalOutputEvent: (uint32_t) opcode
                     output: (CGSWaylandOutput *) output
                  arguments: (union wl_argument *) args
{
    switch (opcode) {
    case WP_LOGICAL_OUTPUT_EV_POSITION:
        output->_logicalPending.x = args[0].i;
        output->_logicalPending.y = args[1].i;
        output->_logicalPending.hasPosition = YES;
        break;
    case WP_LOGICAL_OUTPUT_EV_SIZE:
        if (args[0].i > 0 && args[1].i > 0) {
            output->_logicalPending.width = args[0].i;
            output->_logicalPending.height = args[1].i;
            output->_logicalPending.hasSize = YES;
        }
        break;
    case WP_LOGICAL_OUTPUT_EV_DONE:
        // From version 3 the logical state is published with wl_output.done.
        if (output->_logicalVersion < 3) {
            @synchronized (self) {
                output->_logicalCurrent = output->_logicalPending;
            }
            [self outputsChanged];
        }
        break;
    }
}

- (BOOL) anotherClientIsActivated {
    return [(CGSWaylandForeignToplevels *) _foreignToplevels listsActivatedToplevel] && ![self hasActivatedToplevel];
}

- (void) foreignToplevelActivated {
#if __BLOCKS__
    [self performAfterDispatch: ^{
        [self reportFocusMovedToAnotherClientIfNoToplevelIsShown];
    }];
#else
    [self performAfterDispatchTarget: self
                              action: @selector(reportFocusMovedToAnotherClientIfNoToplevelIsShown)
                              object: nil
                               other: nil];
#endif
}

// The focus is on a toplevel that is not this process' own when the process has the keyboard focus nowhere and
// none of its toplevels is shown; one that is shown would have been given the focus with this event, and the
// keyboard leave that ends its focus tells the same otherwise.
- (void) reportFocusMovedToAnotherClientIfNoToplevelIsShown {
    if (_CGSNativeConnectionKeyboardFocus() != NULL)
        return;
    @synchronized (_windows) {
        for (NSNumber *key in _windows) {
            CGSWindow *window = [_windows objectForKey: key];
            if ([window isKindOfClass: [CGSWindowWayland class]] && [(CGSWindowWayland *) window isShown] &&
                [(CGSWindowWayland *) window role] == CGSWaylandRoleToplevel)
                return;
        }
    }
    _CGSNativeFocusReport(NO);
    id observer = [CGSConnection nativeObserver];
    if ([observer respondsToSelector: @selector(nativeConnectionFocusMovedToAnotherClient)])
        [observer nativeConnectionFocusMovedToAnotherClient];
}

- (void) handleEvent: (uint32_t) opcode
                kind: (CGSWaylandObjectKind) kind
              object: (id) object
           arguments: (union wl_argument *) args
{
    switch (kind) {
    case CGSWaylandObjectRegistry:
        if (opcode == WP_REGISTRY_EV_GLOBAL)
            [self registryGlobal: args[0].u interface: args[1].s version: args[2].u];
        else if (opcode == WP_REGISTRY_EV_GLOBAL_REMOVE)
            [self registryGlobalRemove: args[0].u];
        break;

    case CGSWaylandObjectWmBase:
        if (opcode == WP_WM_BASE_EV_PING) {
            union wl_argument pong[1] = {{.u = args[0].u}};
            WaylandMarshal(_wmBase, WP_WM_BASE_PONG, NULL, 0, pong);
            [self flush];
        }
        break;

    case CGSWaylandObjectActivationToken:
        if (opcode == WP_ACTIVATION_TOKEN_EV_DONE)
            [self activationTokenDone: args[0].s];
        break;

    case CGSWaylandObjectGivenActivationToken:
        if (opcode == WP_ACTIVATION_TOKEN_EV_DONE)
            _givenActivationToken = [[NSString alloc] initWithUTF8String: args[0].s];
        break;

    case CGSWaylandObjectOutput:
        [self outputEvent: opcode output: (CGSWaylandOutput *) object arguments: args];
        break;

    case CGSWaylandObjectSeat:
        if (opcode == WP_SEAT_EV_CAPABILITIES)
            [self seatCapabilities: args[0].u];
        break;

    case CGSWaylandObjectKeyboard:
        [self keyboardEvent: opcode arguments: args];
        break;

    case CGSWaylandObjectLogicalOutput:
        [self logicalOutputEvent: opcode output: (CGSWaylandOutput *) object arguments: args];
        break;

    default:
        break;
    }
}

#pragma mark - Keyboard

- (BOOL) hasKeyboard {
    return _keyboard != NULL;
}

- (BOOL) hasActivatedToplevel {
    @synchronized (_windows) {
        for (NSNumber *key in _windows) {
            CGSWindow *window = [_windows objectForKey: key];
            if (![window isKindOfClass: [CGSWindowWayland class]])
                continue;
            CGSWindowWayland *wlWindow = (CGSWindowWayland *) window;
            CGSWaylandRole role = [wlWindow role];
            if ([wlWindow isShown] &&
                ((role == CGSWaylandRoleToplevel &&
                  ([wlWindow toplevelHoldsKeyboardFocus] || [wlWindow isActivated])) ||
                 (role == CGSWaylandRoleSubsurface && [wlWindow toplevelHoldsKeyboardFocus])))
                return YES;
        }
    }
    return NO;
}

- (void) seatCapabilities: (uint32_t) capabilities {
    [(CGSWaylandPointer *) _pointerDecoder seatCapabilities: capabilities seat: _seat];
    [(CGSWaylandTouch *) _touchDecoder seatCapabilities: capabilities seat: _seat];
    if ((capabilities & WP_SEAT_CAPABILITY_KEYBOARD) && _keyboard == NULL) {
        union wl_argument args[1] = {{.o = NULL}};
        _keyboard = [self createObject: _seat
                                opcode: WP_SEAT_GET_KEYBOARD
                             interface: &wl_keyboard_interface
                             arguments: args
                                  kind: CGSWaylandObjectKeyboard
                                object: self];
    } else if (!(capabilities & WP_SEAT_CAPABILITY_KEYBOARD)) {
        // Also with no wl_keyboard object: the decoder may still hold state (a pending modifier key).
        BOOL hadKeyboard = _keyboard != NULL;
        [self releaseKeyboard];
        // Virtual keyboards (or unplugged devices) can send wl_keyboard.leave before wl_seat drops the capability.
        if (hadKeyboard &&
            [(CGSWaylandKeyboard *) _keyboardDecoder consumeRecentLeaveResign] &&
            [self hasActivatedToplevel])
            _CGSNativeFocusReport(YES);
    }
    [self updateInputTimestamps];
}

- (void) releaseKeyboard {
    [(CGSWaylandKeyboard *) _keyboardDecoder stop];
    if (_keyboard == NULL)
        return;
    // wl_keyboard.release exists from version 3.
    if (WL.wl_proxy_get_version(_keyboard) >= 3) {
        union wl_argument args[1] = {{.o = NULL}};
        WaylandMarshal(_keyboard, WP_KEYBOARD_RELEASE, NULL, WL_MARSHAL_FLAG_DESTROY, args);
    } else {
        WL.wl_proxy_destroy(_keyboard);
    }
    _keyboard = NULL;
}

// The events of the wl_keyboard: the keymap and the modifier state are the keymap's, the keys become
// CGEvents (CGSWaylandKeyboard).
- (void) keyboardEvent: (uint32_t) opcode arguments: (union wl_argument *) args {
    if (_keyboardDecoder != nil) {
        [(CGSWaylandKeyboard *) _keyboardDecoder keyboardEvent: opcode arguments: args];
        return;
    }
    // Without xkbcommon there is no keymap object. The descriptor is the connection's to close.
    if (opcode == WP_KEYBOARD_EV_KEYMAP)
        close(args[1].h);
}

- (void *) keyboardFocus {
    return [(CGSWaylandKeyboard *) _keyboardDecoder focusSurface];
}

- (uint64_t) modifierFlags {
    return [(CGSWaylandKeyboard *) _keyboardDecoder modifierFlags];
}

#pragma mark - Input method

- (BOOL) _inputMethodAvailable {
    return [(CGSWaylandInputMethod *) _inputMethodDecoder available];
}

- (void) inputMethodWindowChanged: (CGSWindow *) window {
    [(CGSWaylandInputMethod *) _inputMethodDecoder windowChanged: window];
}

- (void) surfaceUnmapped: (struct wl_proxy *) surface {
    [(CGSWaylandKeyboard *) _keyboardDecoder surfaceUnmapped: surface];
}

// The window is about to go. If it has the keyboard and the application keeps it (it stays the front one and shows its
// menu bar at the top of the screen), the focus moves to a holder first; otherwise the compositor decides who gets it.
- (BOOL) holdKeyboardFocusOfWindow: (CGSWindowWayland *) window {
    struct wl_proxy *focus = [self keyboardFocus];

    if (focus == NULL || [self toplevelForSurface: focus] != window || !_CGSApplicationHasTopMenuBar() ||
        !_CGSKeepsFocusWithoutWindow())
        return NO;
    // For the last window: with another one shown, the compositor passes the focus on as it does.
    NSArray *windows = [self copyAllWindows];
    BOOL last = YES;
    for (CGSWindow *other in windows)
        if (other != window && [other isKindOfClass: [CGSWindowWayland class]] && [(CGSWindowWayland *) other isShown] &&
            [(CGSWindowWayland *) other role] == CGSWaylandRoleToplevel)
            last = NO;
    [windows release];
    if (!last)
        return NO;
    [self endFocusHolder];
    _focusHolder = [[CGSWaylandFocusHolder alloc] initWithConnection: self];
    return _focusHolder != nil;
}

- (void) letHeldKeyboardFocusGo {
    [(CGSWaylandFocusHolder *) _focusHolder letFocusGo];
}

// The holder ends when another surface of the process has the keyboard, or when the keyboard leaves it.
- (void) keyboardEnteredSurface: (struct wl_proxy *) surface {
    if (_focusHolder != nil && surface != [(CGSWaylandFocusHolder *) _focusHolder surface])
        [self endFocusHolder];
}

- (void) keyboardLeftSurface: (struct wl_proxy *) surface {
    if (_focusHolder != nil && surface == [(CGSWaylandFocusHolder *) _focusHolder surface])
        [self endFocusHolder];
}

- (void) endFocusHolder {
    [_focusHolder release];
    _focusHolder = nil;
}

- (void) inputMethodWindowUnmapped: (CGSWindow *) window {
    [(CGSWaylandInputMethod *) _inputMethodDecoder windowUnmapped: window];
    // The same two places tell a drag that started in the window that it is gone.
    [(CGSWaylandDrag *) _drag windowUnmapped: [window windowId]];
}

- (void) inputMethodWindowDestroyed: (uint32_t) windowID {
    [(CGSWaylandInputMethod *) _inputMethodDecoder windowDestroyed: windowID];
}

- (void) nativeObjectDestroyed: (void *) object {
    [(CGSWaylandPointer *) _pointerDecoder surfaceDestroyed: (struct wl_proxy *) object];
    [(CGSWaylandTouch *) _touchDecoder surfaceDestroyed: (struct wl_proxy *) object];
    [(CGSWaylandTablet *) _tabletDecoder surfaceDestroyed: (struct wl_proxy *) object];
    [(CGSWaylandKeyboard *) _keyboardDecoder surfaceDestroyed: (struct wl_proxy *) object];
}

- (void *) nativePointer {
    return [(CGSWaylandPointer *) _pointerDecoder pointerProxy];
}

- (void) setPointerSurfacePointX: (double) x y: (double) y {
    [(CGSWaylandPointer *) _pointerDecoder setSurfacePointX: x y: y];
}

- (void) flushPendingPointerEvents {
    [(CGSWaylandPointer *) _pointerDecoder flushPending];
}

- (struct wl_proxy *) pointerGestures {
    return _pointerGestures;
}

// One timestamp object follows one device: the event it sends belongs to the next event of that
// device, so the decoder of that device is the proxy's user data.
- (void) updateTimestamp: (struct wl_proxy **) slot
               forDevice: (struct wl_proxy *) device
                 decoder: (id) decoder
                  opcode: (uint32_t) opcode
{
    if (device == NULL || _inputTimestampsManager == NULL) {
        if (*slot != NULL) {
            WaylandMarshal(*slot, WP_INPUT_TIMESTAMPS_DESTROY, NULL,
                           WL_MARSHAL_FLAG_DESTROY, NULL);
            *slot = NULL;
        }
        return;
    }
    if (*slot != NULL)
        return;
    union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) device}};
    *slot = [self createObject: _inputTimestampsManager
                       opcode: opcode
                    interface: &zwp_input_timestamps_v1_interface
                    arguments: args
                         kind: CGSWaylandObjectInputTimestamp
                       object: decoder];
}

- (void) updateInputTimestamps {
    [self updateTimestamp: &_pointerTimestamps
               forDevice: [(CGSWaylandPointer *) _pointerDecoder pointerProxy]
                 decoder: _pointerDecoder
                  opcode: WP_INPUT_TIMESTAMPS_MANAGER_GET_POINTER_TIMESTAMPS];
    [self updateTimestamp: &_keyboardTimestamps
               forDevice: _keyboard
                 decoder: _keyboardDecoder
                  opcode: WP_INPUT_TIMESTAMPS_MANAGER_GET_KEYBOARD_TIMESTAMPS];
    [self updateTimestamp: &_touchTimestamps
               forDevice: [(CGSWaylandTouch *) _touchDecoder touchProxy]
                 decoder: _touchDecoder
                  opcode: WP_INPUT_TIMESTAMPS_MANAGER_GET_TOUCH_TIMESTAMPS];
}

- (struct wl_proxy *) pointerConstraints {
    return _pointerConstraints;
}

- (struct wl_proxy *) relativePointerManager {
    return _relativePointerManager;
}

- (struct wl_proxy *) pointerWarp {
    return _pointerWarp;
}

#pragma mark - Power assertions

#if !__BLOCKS__
// IOKit's power assertions (and their change notification, which needs libdispatch) are of Mac OS X 10.6 and later: on a
// ppc process nothing holds the display awake through them.
- (void) observeDisplaySleepAssertions {
}
#else
// Whether this process holds an assertion that keeps the display from sleeping on idle: the current
// kIOPMAssertPreventUserIdleDisplaySleep, or the older kIOPMAssertionTypeNoDisplaySleep which names the
// same thing. The assertions are listed by power management (iokitd), which keeps them for every process.
static BOOL ProcessHoldsDisplaySleepAssertion(void) {
    CFDictionaryRef byProcess = NULL;
    BOOL held = NO;

    if (IOPMCopyAssertionsByProcess(&byProcess) != kIOReturnSuccess || byProcess == NULL)
        return NO;

    int pid = (int) getpid();
    CFNumberRef key = CFNumberCreate(NULL, kCFNumberIntType, &pid);
    CFArrayRef assertions = key != NULL ? CFDictionaryGetValue(byProcess, key) : NULL;
    if (key != NULL)
        CFRelease(key);

    if (assertions != NULL && CFGetTypeID(assertions) == CFArrayGetTypeID()) {
        for (CFIndex i = 0; i < CFArrayGetCount(assertions) && !held; i++) {
            CFDictionaryRef assertion = CFArrayGetValueAtIndex(assertions, i);
            if (CFGetTypeID(assertion) != CFDictionaryGetTypeID())
                continue;
            CFTypeRef type = CFDictionaryGetValue(assertion, kIOPMAssertionTypeKey);
            CFTypeRef level = CFDictionaryGetValue(assertion, kIOPMAssertionLevelKey);
            int levelValue = 0;
            if (type == NULL || CFGetTypeID(type) != CFStringGetTypeID() || level == NULL ||
                CFGetTypeID(level) != CFNumberGetTypeID() ||
                !CFNumberGetValue(level, kCFNumberIntType, &levelValue) || levelValue == kIOPMAssertionLevelOff)
                continue;
            held = CFEqual(type, kIOPMAssertPreventUserIdleDisplaySleep) ||
                   CFEqual(type, kIOPMAssertionTypeNoDisplaySleep);
        }
    }
    CFRelease(byProcess);
    return held;
}

// The window system has to be told that the display should stay awake, and power management does not
// reach the compositor, so the connection watches this process' assertions. Power management is asked
// on a queue of its own (it may be slow to answer), and the answer is applied on the main queue,
// where the observer that owns the windows runs.
- (void) observeDisplaySleepAssertions {
    _assertionsQueue = dispatch_queue_create("CoreGraphics.Wayland.assertions", DISPATCH_QUEUE_SERIAL);
    // The blocks do not keep the connection alive; the token is cancelled before it goes.
    __block CGSConnectionWayland *connection = self;
    dispatch_async(_assertionsQueue, ^{
        // Power management posts the change notification to clients that registered for it, so register
        // before the first listing: a change in between is then seen by the notification.
        if (IOPMAssertionNotify((char *) kIOPMAssertionsAnyChangedNotifyString, kIOPMNotifyRegister) ==
                    kIOReturnSuccess &&
            notify_register_dispatch(kIOPMAssertionsAnyChangedNotifyString, &connection->_assertionsNotifyToken,
                                     connection->_assertionsQueue,
                                     ^(int ignored) { [connection refreshDisplaySleepPrevented]; }) ==
                    NOTIFY_STATUS_OK)
            connection->_assertionsNotifyRegistered = YES;
        [connection refreshDisplaySleepPrevented];
    });
}

- (void) refreshDisplaySleepPrevented {
    BOOL held = ProcessHoldsDisplaySleepAssertion();
    __block CGSConnectionWayland *connection = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [connection setDisplaySleepPrevented: held];
    });
}
#endif

- (void) setDisplaySleepPrevented: (BOOL) prevented {
    if (_displaySleepPrevented == prevented)
        return;
    _displaySleepPrevented = prevented;
    id observer = [CGSConnection nativeObserver];
    if ([observer respondsToSelector: @selector(nativeConnectionDisplaySleepPreventionChanged)])
        [observer nativeConnectionDisplaySleepPreventionChanged];
}

- (BOOL) displaySleepPrevented {
    return _displaySleepPrevented;
}

#pragma mark - Pointer state

- (BOOL) managesPointer {
    return YES;
}

- (struct wl_proxy *) cursorShapeManager {
    return _cursorShapeManager;
}

- (struct wl_proxy *) fractionalScaleManager {
    return _fractionalScaleManager;
}

- (struct wl_proxy *) viewporter {
    return _viewporter;
}

- (uint32_t) maximumOutputScale120 {
    uint32_t scale = 1;
    @synchronized (self) {
        for (CGSWaylandOutput *output in _outputs)
            if (output->_current.scale > 0 && (uint32_t) output->_current.scale > scale)
                scale = (uint32_t) output->_current.scale;
    }
    return scale * 120;
}

- (BOOL) cancelsHiddenUntilMouseMoves {
    return YES;
}

// Wayland requests are made on the main thread, where the connection is read.
- (void) cursorHiddenStateChanged: (BOOL) hidden {
    if ([NSThread isMainThread])
        [(CGSWaylandPointer *) _pointerDecoder cursorHiddenChanged];
    else
        [_pointerDecoder performSelectorOnMainThread: @selector(cursorHiddenChanged) withObject: nil waitUntilDone: NO];
}

// The cursor the process selected changed.
- (void) cursorChanged {
    if ([NSThread isMainThread])
        [(CGSWaylandPointer *) _pointerDecoder cursorChanged];
    else
        [_pointerDecoder performSelectorOnMainThread: @selector(cursorChanged) withObject: nil waitUntilDone: NO];
}

- (void) mouseAssociationChanged: (BOOL) associated {
    if ([NSThread isMainThread])
        [(CGSWaylandPointer *) _pointerDecoder updatePointerLock];
    else
        [_pointerDecoder performSelectorOnMainThread: @selector(updatePointerLock) withObject: nil waitUntilDone: NO];
}

- (void) frameChangedOfSurface: (struct wl_proxy *) surface {
    if ([NSThread isMainThread])
        [(CGSWaylandPointer *) _pointerDecoder frameChangedOfSurface: surface];
    else
        [_pointerDecoder performSelectorOnMainThread: @selector(noteWarpReach) withObject: nil waitUntilDone: NO];
}

// Where no window of the process has the pointer, only the desktop can move it, once the user has allowed that to the
// process. A warp does not ask the user: many programs warp and never post an event.
- (BOOL) desktopWarpsToPoint: (CGPoint) point {
    return CGSWaylandInputHasPointer() && [(CGSWaylandPointer *) _pointerDecoder warpIsOutOfReach: point];
}

// Waits for the desktop. Returns YES also when a later warp has taken the place of this one.
- (BOOL) moveDesktopPointerToPoint: (CGPoint) point warpNumber: (uint32_t) number {
    NSArray<CGSScreen *> *screens = [self createScreens];
    BOOL moved = CGSWaylandInputMovePointer(point, screens, &_warpNumber, number);
    [screens release];
    return moved;
}

- (CGError) warpPointerToPoint: (CGPoint) point {
    BOOL desktop = [self desktopWarpsToPoint: point], main = [NSThread isMainThread];
    [_warpLock lock];
    uint32_t number = __atomic_add_fetch(&_warpNumber, 1, __ATOMIC_SEQ_CST);
    _pendingWarp = point;
    __atomic_store_n(&_warpPending, !desktop && !main, __ATOMIC_RELEASE);
    [_warpLock unlock];
    if (desktop)
        return [self moveDesktopPointerToPoint: point warpNumber: number] ? kCGErrorSuccess : kCGErrorCannotComplete;
    if (main)
        return [(CGSWaylandPointer *) _pointerDecoder warpToGlobalPoint: point];
    // The main thread carries out a warp of another one. It may be waiting for that one, so it is not waited for:
    // success says that the warp was taken, not that the pointer could be moved. Of several, the last one counts.
    // GUESS: what macOS returns for a warp of another thread that cannot be carried out.
    [self performSelectorOnMainThread: @selector(carryOutPendingWarp) withObject: nil waitUntilDone: NO];
    return kCGErrorSuccess;
}

- (BOOL) getPendingWarp: (CGPoint *) point number: (uint32_t *) number {
    if (!__atomic_load_n(&_warpPending, __ATOMIC_ACQUIRE))
        return NO;
    [_warpLock lock];
    BOOL pending = _warpPending;
    *point = _pendingWarp;
    *number = _warpNumber;
    [_warpLock unlock];
    return pending;
}

// The warp waits until it is done, so that what another thread posts or reads meanwhile comes after it.
- (void) carryOutPendingWarpWithDesktop: (BOOL) withDesktop {
    CGPoint point;
    uint32_t number;
    if (_carryingOutWarp || ![self getPendingWarp: &point number: &number])
        return;
    BOOL desktop = [self desktopWarpsToPoint: point];
    if (desktop && !withDesktop)
        return;
    _carryingOutWarp = YES;
    if (desktop)
        [self moveDesktopPointerToPoint: point warpNumber: number];
    else
        [(CGSWaylandPointer *) _pointerDecoder warpToGlobalPoint: point];
    _carryingOutWarp = NO;
    [_warpLock lock];
    if (_warpNumber == number)
        __atomic_store_n(&_warpPending, NO, __ATOMIC_RELEASE);
    [_warpLock unlock];
}

- (void) carryOutPendingWarp {
    [self carryOutPendingWarpWithDesktop: YES];
}

// The windows are ordered from any thread; the lock is made on the one that reads the connection.
- (void) pointerLockTargetMayHaveChanged {
    if ([NSThread isMainThread])
        [(CGSWaylandPointer *) _pointerDecoder updatePointerLock];
    else
        [_pointerDecoder performSelectorOnMainThread: @selector(updatePointerLock) withObject: nil waitUntilDone: NO];
}

- (BOOL) pointerLocked {
    return [(CGSWaylandPointer *) _pointerDecoder pointerLocked];
}

// The point of a window of this connection that is at a global location, when that is one of its own.
- (BOOL) surfacePoint: (CGPoint *) point forGlobalLocation: (CGPoint) location ofSurface: (struct wl_proxy *) surface {
    uint32_t windowID = [self windowIDForSurface: surface];
    CGSWindowWayland *window = windowID != 0 ? (CGSWindowWayland *) [self windowForId: (CGSWindowID) windowID] : nil;

    if (window == nil)
        return NO;
    *point = CGPointMake(location.x - [window frameOrigin].x, location.y - [window frameOrigin].y);
    return YES;
}

- (uint32_t) windowIDForSurface: (struct wl_proxy *) surface {
    if (surface == NULL)
        return 0;
    @synchronized (_windows) {
        for (NSNumber *key in _windows) {
            CGSWindow *window = [_windows objectForKey: key];

            if ([window isKindOfClass: [CGSWindowWayland class]] && ((CGSWindowWayland *) window)->_surface == surface)
                return (uint32_t) [key intValue];
        }
    }
    return 0;
}

- (uint32_t) heldLeftPressSerialForSurface: (struct wl_proxy *) surface {
    return [(CGSWaylandPointer *) _pointerDecoder heldLeftPressSerialForSurface: surface];
}

- (void) pointerGrabGivenToCompositor {
    [(CGSWaylandPointer *) _pointerDecoder grabGivenToCompositor];
}

- (CGSWindowWayland *) toplevelForSurface: (struct wl_proxy *) surface {
    uint32_t windowID = [self windowIDForSurface: surface];
    CGSWindow *window = windowID != 0 ? [self windowForId: (CGSWindowID) windowID] : nil;

    return [window isKindOfClass: [CGSWindowWayland class]] ? (CGSWindowWayland *) window : nil;
}

- (BOOL) isDisplayOverlaySurface: (struct wl_proxy *) surface {
    uint32_t windowID = [self windowIDForSurface: surface];
    CGSWindow *window = windowID != 0 ? [self windowForId: (CGSWindowID) windowID] : nil;

    return [window isKindOfClass: [CGSWindowWayland class]] && [(CGSWindowWayland *) window isDisplayOverlay];
}

// Window ids grow with creation: the overlay made last is the one on top.
- (struct wl_proxy *) displayOverlaySurface {
    struct wl_proxy *found = NULL;
    int foundID = 0;

    @synchronized (_windows) {
        for (NSNumber *key in _windows) {
            CGSWindow *window = [_windows objectForKey: key];

            if ([window isKindOfClass: [CGSWindowWayland class]] && [(CGSWindowWayland *) window isDisplayOverlay] &&
                [(CGSWindowWayland *) window isShown] && [key intValue] > foundID) {
                found = ((CGSWindowWayland *) window)->_surface;
                foundID = [key intValue];
            }
        }
    }
    return found;
}

- (struct wl_proxy *) outputProxyForDisplayRect: (CGRect) rect {
    // A display's ID is its place among the outputs with a mode (see -buildScreens).
    NSArray *outputs = [self _outputsWithModes];
    NSArray<CGSScreen *> *screens = [self buildScreens];
    CGPoint center = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));

    for (NSUInteger i = 0; i < [screens count] && i < [outputs count]; i++) {
        if (CGRectContainsPoint([[screens objectAtIndex: i] bounds], center))
            return ((CGSWaylandOutput *) [outputs objectAtIndex: i])->_proxy;
    }
    return NULL;
}

// The output most of a rectangle in the displays' global space lies on, the main one for a rectangle outside all of them,
// and the bounds of its display.
- (struct wl_proxy *) outputProxyForPlacingRect: (CGRect) rect displayBounds: (CGRect *) bounds {
    NSArray *outputs = [self _outputsWithModes];
    NSArray<CGSScreen *> *screens = [self buildScreens];
    struct wl_proxy *best = NULL;
    CGFloat bestArea = -1;

    *bounds = CGRectZero;
    for (NSUInteger i = 0; i < [screens count] && i < [outputs count]; i++) {
        CGRect display = [[screens objectAtIndex: i] bounds];
        CGRect common = CGRectIntersection(display, rect);
        CGFloat area = CGRectIsNull(common) ? 0 : common.size.width * common.size.height;
        if (area > bestArea) {
            bestArea = area;
            best = ((CGSWaylandOutput *) [outputs objectAtIndex: i])->_proxy;
            *bounds = display;
        }
    }
    return best;
}

// A point in the displays' global space (y down, the main display's top-left corner at the origin) in the
// compositor's own layout, which is what a compositor protocol that places windows speaks. Each display is
// offset by where its output lies in that layout; a point outside every display is taken relative to the main one.
- (CGPoint) compositorPointForDisplayPoint: (CGPoint) point {
    NSArray *outputs = [self _outputsWithModes];
    NSArray<CGSScreen *> *screens = [self buildScreens];
    NSUInteger count = MIN([outputs count], [screens count]);
    if (count == 0)
        return point;

    NSUInteger index = 0;
    for (NSUInteger i = 0; i < count; i++) {
        if (CGRectContainsPoint([[screens objectAtIndex: i] bounds], point)) {
            index = i;
            break;
        }
    }
    CGSWaylandOutput *output = [outputs objectAtIndex: index];
    CGRect bounds = [[screens objectAtIndex: index] bounds];
    CGPoint origin = output->_logicalCurrent.hasPosition
        ? CGPointMake(output->_logicalCurrent.x, output->_logicalCurrent.y)
        : CGPointMake(output->_current.x, output->_current.y);
    return CGPointMake(origin.x + point.x - bounds.origin.x, origin.y + point.y - bounds.origin.y);
}

- (void) setSubsurfaceDragWindow: (CGSWindowWayland *) window {
    _subsurfaceDragWindow = window;
}

- (BOOL) endSubsurfaceDrag {
    CGSWindowWayland *window = _subsurfaceDragWindow;
    if (window == nil)
        return NO;
    [window endSubsurfaceDrag];
    return YES;
}

- (BOOL) subsurfaceDragMotionToPoint: (CGPoint) point onSurface: (struct wl_proxy *) surface {
    return _subsurfaceDragWindow != nil && [_subsurfaceDragWindow continueSubsurfaceDragToPoint: point onSurface: surface];
}

- (CGSWindowWayland *) titleStripWindowForSurface: (struct wl_proxy *) surface {
    if (surface == NULL)
        return nil;
    CGSWindowWayland *found = nil;
    @synchronized (_windows) {
        for (NSNumber *key in _windows) {
            CGSWindow *window = [_windows objectForKey: key];

            if ([window isKindOfClass: [CGSWindowWayland class]] && [(CGSWindowWayland *) window isTitleStripSurface: surface]) {
                found = (CGSWindowWayland *) window;
                break;
            }
        }
    }
    return found;
}

// The window of a surface, and where the surface's origin is in the window's surface.
- (CGSWindowWayland *) windowOfPointerSurface: (struct wl_proxy *) surface origin: (CGPoint *) origin {
    *origin = CGPointZero;
    CGSWindowWayland *window = [self toplevelForSurface: surface];
    if (window == nil) {
        window = [self titleStripWindowForSurface: surface];
        if (window != nil)
            origin->y = -[window titleStripHeight];
    }
    return window;
}

- (void) pointerEnteredSurface: (struct wl_proxy *) surface pressed: (BOOL) pressed {
    // KWin (6.3.6), which has the plasma shell, activates a surface that starts to accept the keyboard: at the press, or
    // the pointer moving over the window would take the keyboard. The wlroots compositors give it only to one that accepts
    // it before the press.
    if (_plasmaShell != NULL && !pressed)
        return;
    CGPoint origin;
    [[[self windowOfPointerSurface: surface origin: &origin] subsurfaceRoot] pointerEnteredSurfaceTree];
}

- (struct wl_proxy *) pointerTargetForSurface: (struct wl_proxy *) surface point: (CGPoint) point local: (CGPoint *) local {
    CGPoint origin;
    CGSWindowWayland *window = [self windowOfPointerSurface: surface origin: &origin];
    *local = point;
    if (window == nil)
        return surface;
    CGPoint offset = [window offsetInSubsurfaceRoot];
    CGPoint inRoot = CGPointMake(point.x + origin.x + offset.x, point.y + origin.y + offset.y);
    CGPoint found;
    struct wl_proxy *target = [[window subsurfaceRoot] surfaceAtPoint: inRoot localPoint: &found depth: 0];
    if (target == NULL || target == surface)
        return surface;
    *local = found;
    return target;
}

- (CGPoint) convertPoint: (CGPoint) point fromSurface: (struct wl_proxy *) from toSurface: (struct wl_proxy *) to {
    CGPoint fromOrigin, toOrigin;
    CGSWindowWayland *source = [self windowOfPointerSurface: from origin: &fromOrigin];
    CGSWindowWayland *destination = [self windowOfPointerSurface: to origin: &toOrigin];
    if (from == to || source == nil || destination == nil)
        return point;
    CGPoint a = [source offsetInSubsurfaceRoot], b = [destination offsetInSubsurfaceRoot];
    return CGPointMake(point.x + fromOrigin.x + a.x - toOrigin.x - b.x, point.y + fromOrigin.y + a.y - toOrigin.y - b.y);
}

- (void) pointerSurface: (struct wl_proxy *) surface detachedFrom: (struct wl_proxy *) root offset: (CGPoint) offset {
    [(CGSWaylandPointer *) _pointerDecoder surface: surface detachedFrom: root offset: offset];
}

- (void) pointerSurface: (struct wl_proxy *) surface attachedTo: (struct wl_proxy *) root offset: (CGPoint) offset {
    [(CGSWaylandPointer *) _pointerDecoder surface: surface attachedTo: root offset: offset];
}

- (void) forgetDetachedPointerSurface: (struct wl_proxy *) surface {
    [(CGSWaylandPointer *) _pointerDecoder forgetDetachedSurface: surface];
}

- (void) pointerTargetsChanged {
    [(CGSWaylandPointer *) _pointerDecoder targetsChanged];
}

- (struct wl_proxy *) keyboardTargetSurfaceForFocus: (struct wl_proxy *) focus {
    return [[self toplevelForSurface: focus] keyboardTargetSurfaceForFocus: focus] ?: focus;
}

- (BOOL) isDisplayOverlayNativeWindow: (void *) nativeWindow {
    return [self isDisplayOverlaySurface: (struct wl_proxy *) nativeWindow];
}

- (BOOL) globalLocation: (CGPoint *) location ofSurface: (struct wl_proxy *) surface point: (CGPoint) point {
    // The answer is a point, and a program that asks where the mouse is all the time need not have a pool: without this one it
    // would keep the window, with its picture, after disposing of it.
    CGS_SCOPED_POOL;
    uint32_t windowID = [self windowIDForSurface: surface];
    CGSWindowWayland *window = windowID != 0 ? (CGSWindowWayland *) [self windowForId: (CGSWindowID) windowID] : nil;

    if (window == nil)
        return NO;
    *location = CGPointMake([window frameOrigin].x + point.x, [window frameOrigin].y + point.y);
    return YES;
}

- (void) flushPendingKeyboardEvents {
    [(CGSWaylandKeyboard *) _keyboardDecoder flushPendingModifier];
}

- (int) keyboardLayoutGroup {
    return [(CGSWaylandKeymap *) _keymap layoutGroup];
}

- (NSString *) keyboardLayoutName {
    return [(CGSWaylandKeymap *) _keymap layoutName];
}

// The layout of the keymap in force, which this connection's keyboard received from the compositor.
// Nil without xkbcommon.
- (CGSKeyboardLayout *) createKeyboardLayout {
    return [(CGSWaylandKeymap *) _keymap copyLayout];
}

#pragma mark - CGSConnection

- (void *) nativeDisplay {
    // EGLNativeDisplayType on Wayland is the wl_display.
    return _wlDisplay;
}

- (CGPoint) mouseLocation {
    // Every thread sees where a warp took the pointer, also if the main thread has not turned its run loop since. Nothing
    // here waits for the desktop.
    CGPoint target;
    uint32_t number;
    if ([NSThread isMainThread])
        [self carryOutPendingWarpWithDesktop: NO];
    else if ([self getPendingWarp: &target number: &number] && ![(CGSWaylandPointer *) _pointerDecoder warpIsOutOfReach: target])
        return target;
    [self refreshHardwareState];
    // Wayland reports the pointer only through wl_pointer events over a client's
    // own surfaces: where it was last over one is all there is to report (its
    // position outside them is not known).
    CGPoint last;
    if ([(CGSWaylandPointer *) _pointerDecoder getLastGlobalLocation: &last])
        return last;
    // A made-up origin would be indistinguishable from a real one, so this is
    // CGEventObjC.m's sentinel.
    static BOOL warned;
    if (!warned) {
        warned = YES;
        NSLog(@"CoreGraphics Wayland backend: the pointer position is not "
              @"available to Wayland clients; CGEventGetLocation() has no value "
              @"to report");
    }
    return CGPointMake(CGFLOAT_MAX, CGFLOAT_MAX);
}

- (BOOL) isKeyDown: (CGKeyCode) keyCode {
    return [(CGSWaylandKeyboard *) _keyboardDecoder isKeyDown: keyCode];
}

- (BOOL) isMouseButtonDown: (CGMouseButton) button {
    return [(CGSWaylandPointer *) _pointerDecoder isButtonDown: button];
}

#pragma mark - Hot keys

// Wayland has no request to grab a key for the whole session. Each registered hot key is therefore
// offered to the xdg-desktop-portal GlobalShortcuts interface (CGSWaylandPortalShortcuts), which lets
// the desktop bind it globally after the user confirms it. While a portal session has not bound a
// shortcut, the key is still matched against the compositor's wl_keyboard events, so the process gets
// the same event when one of its surfaces has the focus (CGSWaylandKeyboard asks
// -activeHotKeyUIDsForKeyCode:flags:). Registration always succeeds: no other Wayland client grabs a
// combination, and a portal that declines one only leaves that hot key focused-only.
- (CGSWaylandHotKeyEntry *) _hotKeyWithUID: (int) uid {
    for (CGSWaylandHotKeyEntry *entry in _hotKeys) {
        if (entry->uid == uid)
            return entry;
    }
    return nil;
}

- (void) setHotKeyWithUID: (int) uid keyCode: (CGKeyCode) keyCode flags: (CGEventFlags) flags exclusion: (int) exclusion {
    [self removeHotKeyWithUID: uid notifyPortal: NO];
    CGSWaylandHotKeyEntry *entry = [[CGSWaylandHotKeyEntry alloc] init];
    entry->uid = uid;
    entry->virtualKey = keyCode;
    entry->flags = flags & kHotKeyModifierMask;
    entry->enabled = YES;
    @synchronized(self) {
        if (_hotKeys == nil)
            _hotKeys = [[NSMutableArray alloc] init];
        [_hotKeys addObject: entry];
    }
    [entry release];
    [[self portalShortcuts] hotKeysDidChange];
}

- (BOOL) getHotKeyWithUID: (int) uid keyCode: (CGKeyCode *) outKeyCode flags: (CGEventFlags *) outFlags {
    @synchronized(self) {
        CGSWaylandHotKeyEntry *entry = [self _hotKeyWithUID: uid];
        if (entry == nil)
            return NO;
        if (outKeyCode)
            *outKeyCode = entry->virtualKey;
        if (outFlags)
            *outFlags = entry->flags;
        return YES;
    }
}

- (void) removeHotKeyWithUID: (int) uid {
    [self removeHotKeyWithUID: uid notifyPortal: YES];
}

- (void) removeHotKeyWithUID: (int) uid notifyPortal: (BOOL) notify {
    @synchronized(self) {
        CGSWaylandHotKeyEntry *entry = [self _hotKeyWithUID: uid];
        if (entry != nil)
            [_hotKeys removeObject: entry];
    }
    if (notify)
        [[self portalShortcuts] hotKeysDidChange];
}

- (BOOL) isHotKeyEnabledWithUID: (int) uid {
    @synchronized(self) {
        CGSWaylandHotKeyEntry *entry = [self _hotKeyWithUID: uid];
        return entry != nil && entry->enabled;
    }
}

- (void) setHotKeyWithUID: (int) uid enabled: (BOOL) enabled {
    @synchronized(self) {
        CGSWaylandHotKeyEntry *entry = [self _hotKeyWithUID: uid];
        if (entry != nil)
            entry->enabled = enabled;
    }
    [[self portalShortcuts] hotKeysDidChange];
}

- (NSArray *) activeHotKeyUIDsForKeyCode: (CGKeyCode) keyCode flags: (uint64_t) flags {
    NSMutableArray *uids = nil;
    if (_hotKeyOperatingMode != 0)
        return nil;
    @synchronized(self) {
        for (CGSWaylandHotKeyEntry *entry in _hotKeys) {
            if (entry->enabled && entry->virtualKey == keyCode && entry->flags == (flags & kHotKeyModifierMask)
                    && ![self isHotKeyBoundToPortalWithUID: entry->uid]) {
                if (uids == nil)
                    uids = [NSMutableArray array];
                [uids addObject: [NSNumber numberWithInt: entry->uid]];
            }
        }
    }
    return uids;
}

- (BOOL) canPostEvents {
    return CGSWaylandInputAvailable();
}

- (void) requestPostEvents {
    NSArray<CGSScreen *> *screens = [self createScreens];
    CGSWaylandInputRequest(screens);
    [screens release];
}

- (BOOL) postEventToWindowSystem: (CGEventRef) event {
    // The thread that posts need not have an autorelease pool.
    NSArray<CGSScreen *> *screens = [self createScreens];
    // A warp that the main thread has not carried out yet comes before the event. A mouse event moves the pointer to its
    // own place, so that the warp is over.
    CGPoint target;
    uint32_t number;
    if (CGSWaylandInputHasPointer() && [self getPendingWarp: &target number: &number] && [self mouseAssociated]) {
        if (_CGEventClassOfType(CGEventGetType(event)) != CGEventClassMouse)
            CGSWaylandInputMovePointer(target, screens, &_warpNumber, number);
        [_warpLock lock];
        if (_warpNumber == number) {
            __atomic_add_fetch(&_warpNumber, 1, __ATOMIC_SEQ_CST);
            __atomic_store_n(&_warpPending, NO, __ATOMIC_RELEASE);
        }
        [_warpLock unlock];
    }
    BOOL taken = CGSWaylandInputPost(event, screens, [self keyboardFocus] != NULL);
    [screens release];
    return taken;
}

- (CGSWaylandPortalShortcuts *) portalShortcuts {
    if (_portalShortcuts == nil)
        _portalShortcuts = [[CGSWaylandPortalShortcuts alloc] initWithConnection: self];
    return _portalShortcuts;
}

- (NSArray<NSDictionary *> *) enabledHotKeysForPortal {
    NSMutableArray *result = [NSMutableArray array];
    @synchronized(self) {
        for (CGSWaylandHotKeyEntry *entry in _hotKeys) {
            if (!entry->enabled)
                continue;
            [result addObject: [NSDictionary dictionaryWithObjectsAndKeys:
                                [NSNumber numberWithInt: entry->uid], @"uid",
                                [NSNumber numberWithUnsignedShort: entry->virtualKey], @"virtualKey",
                                [NSNumber numberWithUnsignedLongLong: entry->flags], @"flags",
                                nil]];
        }
    }
    return result;
}

- (BOOL) isHotKeyBoundToPortalWithUID: (int) uid {
    return [(CGSWaylandPortalShortcuts *) _portalShortcuts isUIDBound: uid];
}

- (void) postPortalHotKeyEventForUID: (int) uid pressed: (BOOL) pressed {
    if (_hotKeyOperatingMode != 0)
        return;
    CGEventFlags flags = 0;
    @synchronized(self) {
        CGSWaylandHotKeyEntry *entry = [self _hotKeyWithUID: uid];
        if (entry == nil || !entry->enabled)
            return;
        flags = entry->flags;
    }
    [self postHotKeyEventForUID: uid pressed: pressed flags: flags location: CGPointZero
                           time: clock_gettime_nsec_np(CLOCK_UPTIME_RAW)];
}

- (NSString *) portalTriggerForKeyCode: (CGKeyCode) keyCode flags: (CGEventFlags) flags {
    NSString *name = [_keymap portalKeysymNameForKeyCode: keyCode];
    if (name == nil)
        return nil;
    NSMutableArray *parts = [NSMutableArray array];
    if (flags & kCGEventFlagMaskControl)
        [parts addObject: @"CTRL"];
    if (flags & kCGEventFlagMaskAlternate)
        [parts addObject: @"ALT"];
    if (flags & kCGEventFlagMaskShift)
        [parts addObject: @"SHIFT"];
    if (flags & kCGEventFlagMaskCommand)
        [parts addObject: @"LOGO"];
    [parts addObject: name];
    return [parts componentsJoinedByString: @"+"];
}

// The outputs that have reported a mode, in the order the compositor announced them. The first is
// the main display, and a display's ID is its place in this list plus one.
- (NSArray *) _outputsWithModes {
    NSMutableArray *result = [NSMutableArray array];
    for (CGSWaylandOutput *output in _outputs) {
        if (output->_current.width > 0 && output->_current.height > 0)
            [result addObject: output];
    }
    return result;
}

static NSDictionary *modeDictionary(int32_t width, int32_t height, double refresh, CGFloat scale) {
    return [NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithUnsignedInt: (unsigned) lround(width / scale)], @"Width",
        [NSNumber numberWithUnsignedInt: (unsigned) lround(height / scale)], @"Height",
        [NSNumber numberWithInt: 24], @"Depth",
        [NSNumber numberWithDouble: refresh], @"RefreshRate",
        [NSNumber numberWithInt: width], @"PixelWidth",
        [NSNumber numberWithInt: height], @"PixelHeight",
        nil];
}

// The compositor's logical layout when every output has described itself (xdg-output); otherwise,
// with the core protocol alone, the outputs side by side in announcement order.
- (NSArray<CGSScreen *> *) buildScreens {
    NSArray *outputs = [self _outputsWithModes];
    if ([outputs count] == 0)
        return nil;

    BOOL logical = YES;
    for (CGSWaylandOutput *output in outputs) {
        if (!output->_logicalCurrent.hasPosition || !output->_logicalCurrent.hasSize)
            logical = NO;
    }
    CGSWaylandOutput *first = [outputs objectAtIndex: 0];
    CGFloat mainHeight = 0;
    if (!logical) {
        BOOL rotated = (first->_current.transform & 1) != 0;
        mainHeight = (rotated ? first->_current.width : first->_current.height) / (CGFloat) first->_current.scale;
    }

    NSMutableArray<CGSScreen *> *screens = [NSMutableArray array];
    CGFloat x = 0;
    for (CGSWaylandOutput *output in outputs) {
        BOOL rotated = (output->_current.transform & 1) != 0;
        CGFloat width = rotated ? output->_current.height : output->_current.width;
        CGFloat height = rotated ? output->_current.width : output->_current.height;
        CGRect bounds;
        if (logical) {
            // The origin is the main display's top-left corner.
            bounds = CGRectMake((CGFloat) output->_logicalCurrent.x - first->_logicalCurrent.x,
                                (CGFloat) output->_logicalCurrent.y - first->_logicalCurrent.y,
                                output->_logicalCurrent.width, output->_logicalCurrent.height);
        } else {
            CGFloat w = width / output->_current.scale, h = height / output->_current.scale;
            // Side by side, bottom edges aligned with the main display's.
            bounds = CGRectMake(x, mainHeight - h, w, h);
        }

        // Whole scale factors only: a compositor that scales an output by 1.5 reports 2, and the
        // logical size says so even when wl_output rounds down.
        CGFloat scale = output->_current.scale;
        if (logical && output->_logicalCurrent.width > 0)
            scale = MAX(scale, ceil(width / output->_logicalCurrent.width - 0.01));

        CGSScreen *screen = [[CGSScreen new] autorelease];
        screen.displayID = (CGDirectDisplayID) ([screens count] + 1);
        screen.bounds = bounds;
        screen.desktopOrigin = logical ? CGPointMake(output->_logicalCurrent.x, output->_logicalCurrent.y) : bounds.origin;
        screen.backingScale = scale;
        if (output->_freeArea != nil)
            screen.freeArea = [output->_freeArea areaInBounds: bounds withMenuBars: output == first];
        NSString *outputName = [output->_outputDescription length] > 0 ? output->_outputDescription : output->_outputName;
        screen.name = [outputName length] > 0 ? outputName : nil;
        screen.connectorName = [output->_outputName length] > 0 ? output->_outputName : nil;
        screen.colorInfo = [(WaylandColorManager *) _color infoForOutput: output->_proxy];

        // The output-management heads list every mode the output can be set to; wl_output lists only what the
        // compositor chooses to announce.
        NSMutableArray *modes = [NSMutableArray array];
        NSArray *listed = [[self _outputModes] modesForOutputAtX: output->_current.x y: output->_current.y
                                                      width: output->_current.width
                                                     height: output->_current.height];
        if ([listed count] == 0)
            listed = output->_modes;
        for (NSDictionary *mode in listed) {
            [modes addObject: modeDictionary([[mode objectForKey: @"Width"] intValue],
                                             [[mode objectForKey: @"Height"] intValue],
                                             [[mode objectForKey: @"RefreshRate"] doubleValue], scale)];
        }
        NSDictionary *current = modeDictionary(output->_current.width, output->_current.height,
                                               output->_current.refresh / 1000.0, scale);
        CFIndex currentIndex = -1;
        for (NSUInteger i = 0; i < [modes count]; i++) {
            NSDictionary *mode = [modes objectAtIndex: i];
            if ([[mode objectForKey: @"PixelWidth"] isEqual: [current objectForKey: @"PixelWidth"]] &&
                [[mode objectForKey: @"PixelHeight"] isEqual: [current objectForKey: @"PixelHeight"]] &&
                fabs([[mode objectForKey: @"RefreshRate"] doubleValue] -
                     [[current objectForKey: @"RefreshRate"] doubleValue]) < 0.01) {
                currentIndex = (CFIndex) i;
                break;
            }
        }
        if (currentIndex < 0) {
            [modes addObject: current];
            currentIndex = (CFIndex) [modes count] - 1;
        }
        screen.modes = modes;
        screen.currentMode = currentIndex;

        [screens addObject: screen];
        x += bounds.size.width;
    }
    return [[screens copy] autorelease];
}

- (CGSWaylandOutputManager *) _outputModes {
    return _outputManager ?: _kdeOutputManager;
}

// Modes can be changed only through wlr-output-management or KDE's output management; a compositor
// without either keeps its output modes (NO).
- (BOOL) setMode: (NSDictionary *) mode forScreen: (int) screenIndex {
    NSArray *outputs;
    @synchronized (self) {
        outputs = [[self _outputsWithModes] retain];
    }
    [outputs autorelease];
    if ([self _outputModes] == nil || mode == nil || screenIndex < 0 || screenIndex >= (int) [outputs count])
        return NO;

    CGSWaylandOutput *output = [outputs objectAtIndex: screenIndex];
    int width = [[mode objectForKey: @"PixelWidth"] intValue];
    int height = [[mode objectForKey: @"PixelHeight"] intValue];
    int refresh = (int) lround([[mode objectForKey: @"RefreshRate"] doubleValue] * 1000.0);
    // The manager of the connection has its events on the main thread. Another thread gets a manager of its own.
    CGSWaylandOutputManager *manager = [self _outputModes];
    struct wl_event_queue *queue = [self newQueueOfThread];
    if (queue != NULL && (manager = [self newOutputManagerOnQueue: queue]) == nil) {
        WL.wl_event_queue_destroy(queue);
        return NO;
    }
    BOOL changed = [manager
            setModeWidth: width
                  height: height
                 refresh: refresh
            forOutputAtX: output->_current.x y: output->_current.y
            currentWidth: output->_current.width currentHeight: output->_current.height];
    if (changed) {
        // wl_output.done for the new mode normally came with the round trips; if it is still on its way, wait
        // for it so that the displays are up to date. It is the main thread that takes it, which may be waiting for this one.
        const int limit = queue != NULL ? 40 : 200;
        for (int i = 0; i < limit && (output->_current.width != width || output->_current.height != height); i++) {
            if ([self roundtripOnQueue: queue] < 0)
                break;
            usleep(5000);
        }
        // The compositor has confirmed the mode, so it is the one the next question gets, whether the main thread has heard
        // of it or not.
        if (queue != NULL) {
            @synchronized (self) {
                if (output->_current.width != width || output->_current.height != height) {
                    output->_current.width = width;
                    output->_current.height = height;
                    output->_current.refresh = refresh;
                }
            }
        }
        [self invalidateScreens];
    }
    if (queue != NULL) {
        [manager release];
        WL.wl_event_queue_destroy(queue);
    }
    return changed;
}

- (CGSWaylandOutputManager *) newOutputManagerOnQueue: (struct wl_event_queue *) queue {
    if (_outputManager == nil)
        return [(CGSWaylandKDEOutputManager *) _kdeOutputManager newManagerOnQueue: queue];
    CGSWaylandOutputManager *manager = [CGSWaylandOutputManager alloc];
    // No thread reads events before the queue is set. What the manager announces (its heads and modes) inherits the queue.
    if (WL.wl_display_prepare_read_queue(_wlDisplay, queue) != 0) {
        [manager release];
        return nil;
    }
    struct wl_proxy *proxy = [self bindGlobal: _outputManagerName interface: &zwlr_output_manager_v1_interface version: 1
                                         kind: CGSWaylandObjectOutputManager object: manager];
    if (proxy != NULL)
        WL.wl_proxy_set_queue(proxy, queue);
    WL.wl_display_cancel_read(_wlDisplay);
    if (proxy == NULL) {
        [manager release];
        return nil;
    }
    return [manager initWithConnection: self manager: proxy queue: queue];
}

- (struct wl_proxy *) seat {
    return _seat;
}

// The windows of a window list: the order of the array of the context (window ids, front first) first, then the newer
// windows first.
static NSInteger compareWindowListOrder(id a, id b, void *context) {
    NSArray *ordered = (NSArray *) context;
    CGSWindowID idA = [(CGSWindow *) a windowId], idB = [(CGSWindow *) b windowId];
    NSUInteger indexA = [ordered indexOfObject: [NSNumber numberWithUnsignedInt: idA]];
    NSUInteger indexB = [ordered indexOfObject: [NSNumber numberWithUnsignedInt: idB]];
    if (indexA != indexB)
        return indexA < indexB ? NSOrderedAscending : NSOrderedDescending;
    return idA < idB ? NSOrderedDescending : idA > idB ? NSOrderedAscending : NSOrderedSame;
}

- (NSArray<NSDictionary *> *) copyWindowDescriptions {
    NSMutableArray<NSDictionary *> *result = [[NSMutableArray alloc] init];
    NSArray *windows = [self copyAllWindows];
    // The windows of the UI layer first, in the order of -orderedToplevelWindowIDs, then the others, the newer first.
    NSArray<NSNumber *> *ordered = [self orderedToplevelWindowIDs];
    NSArray *sorted = [windows sortedArrayUsingFunction: compareWindowListOrder context: ordered];
    NSString *process = [[NSProcessInfo processInfo] processName];
    for (CGSWindow *candidate in sorted) {
        if (![candidate isKindOfClass: [CGSWindowWayland class]])
            continue;
        CGSWindowListing listing = [(CGSWindowWayland *) candidate listing];
        CFTypeRef title = NULL;
        [candidate getProperty: kCGSWindowTitle value: &title];
        [result addObject: [self descriptionOfWindow: candidate.windowId listing: &listing title: (NSString *) title
                                               owner: getpid() name: process]];
        if (title != NULL)
            CFRelease(title);
    }
    [windows release];
    // Where another process's window is, and whether it is in front of one of this process, no client is told: this
    // process's windows come first, and a lookup by location finds them first.
    [self addSharedWindowDescriptionsTo: result];
    return result;
}

- (BOOL) windowIgnoresMouse: (CGSWindowID) winId {
    return [super windowIgnoresMouse: winId] || [self sharedWindowIgnoresMouse: winId];
}

- (CGSWindow *) newToplevelWindowWithAttributes: (const CGSToplevelAttributes *) attributes {
    CGSWindowID windowID = [self _allocateWindowID];
    CGSWindowWayland *window =
            [[CGSWindowWayland alloc] initToplevelWithAttributes: attributes
                                                      connection: self
                                                        windowID: windowID];
    if (window == nil)
        return nil;

    @synchronized (_windows) {
        [_windows setObject: window forKey: [NSNumber numberWithInt: windowID]];
    }
    [window release];
    return window;
}

// The windows are shm buffers with an alpha channel, so what is behind them shows through.
- (BOOL) supportsTranslucentToplevels {
    return YES;
}

- (CGSWindow *) newWindow: (CGSRegionRef) region {
    CGSWindowID windowID = [self _allocateWindowID];
    CGSWindowWayland *window =
            [[CGSWindowWayland alloc] initWithRegion: region
                                          connection: self
                                            windowID: windowID];
    if (window == nil)
        return nil;

    @synchronized (_windows) {
        [_windows setObject: window forKey: [NSNumber numberWithInt: windowID]];
    }
    [window release];
    return window;
}

@end
