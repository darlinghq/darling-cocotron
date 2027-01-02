/* CoreGraphics macOS backend: the window system connection.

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

#import "CGSConnectionMacOS.h"

#import <CoreGraphics/CGEvent.h>
#import <CoreGraphics/CGEventSource.h>
#import <CoreGraphics/CGSNativeConnection.h>
#import <CoreGraphics/CGSScreen.h>
#import <IOKit/hidsystem/IOLLEvent.h>
#include <dlfcn.h>
#include <pthread.h>
#include <string.h>

#import "CGSMacOSOrder.h"
#import "CGSWindowMacOS.h"

// The event codes of CGEventTypes.h that CGSMacOSEvent.h repeats, so that the plain C code needs no CoreGraphics header.
_Static_assert(CGS_CGEVENT_LEFT_MOUSE_DOWN == kCGEventLeftMouseDown && CGS_CGEVENT_LEFT_MOUSE_UP == kCGEventLeftMouseUp &&
                       CGS_CGEVENT_RIGHT_MOUSE_DOWN == kCGEventRightMouseDown &&
                       CGS_CGEVENT_RIGHT_MOUSE_UP == kCGEventRightMouseUp && CGS_CGEVENT_MOUSE_MOVED == kCGEventMouseMoved &&
                       CGS_CGEVENT_LEFT_MOUSE_DRAGGED == kCGEventLeftMouseDragged &&
                       CGS_CGEVENT_RIGHT_MOUSE_DRAGGED == kCGEventRightMouseDragged &&
                       CGS_CGEVENT_OTHER_MOUSE_DOWN == kCGEventOtherMouseDown &&
                       CGS_CGEVENT_OTHER_MOUSE_UP == kCGEventOtherMouseUp &&
                       CGS_CGEVENT_OTHER_MOUSE_DRAGGED == kCGEventOtherMouseDragged &&
                       CGS_CGEVENT_KEY_DOWN == kCGEventKeyDown && CGS_CGEVENT_KEY_UP == kCGEventKeyUp &&
                       CGS_CGEVENT_FLAGS_CHANGED == kCGEventFlagsChanged &&
                       CGS_CGEVENT_SCROLL_WHEEL == kCGEventScrollWheel,
               "CGEventType");
_Static_assert(CGS_FLAG_CAPS == kCGEventFlagMaskAlphaShift && CGS_FLAG_SHIFT == kCGEventFlagMaskShift &&
                       CGS_FLAG_CONTROL == kCGEventFlagMaskControl && CGS_FLAG_ALTERNATE == kCGEventFlagMaskAlternate &&
                       CGS_FLAG_COMMAND == kCGEventFlagMaskCommand,
               "CGEventFlags");
_Static_assert(CGS_DEVICE_LCTL == NX_DEVICELCTLKEYMASK && CGS_DEVICE_LSHIFT == NX_DEVICELSHIFTKEYMASK &&
                       CGS_DEVICE_RSHIFT == NX_DEVICERSHIFTKEYMASK && CGS_DEVICE_LCMD == NX_DEVICELCMDKEYMASK &&
                       CGS_DEVICE_RCMD == NX_DEVICERCMDKEYMASK && CGS_DEVICE_LALT == NX_DEVICELALTKEYMASK &&
                       CGS_DEVICE_RALT == NX_DEVICERALTKEYMASK && CGS_DEVICE_RCTL == NX_DEVICERCTLKEYMASK &&
                       CGS_FLAG_SECONDARY_FN == kCGEventFlagMaskSecondaryFn,
               "NX_DEVICE*KEYMASK");
_Static_assert((int) CGS_ORDER_BELOW == (int) kCGSOrderBelow && (int) CGS_ORDER_OUT == (int) kCGSOrderOut &&
                       (int) CGS_ORDER_ABOVE == (int) kCGSOrderAbove && (int) CGS_ORDER_IN == (int) kCGSOrderIn,
               "CGSWindowOrderingMode");

// How long the connection waits between looks at the host's connection queue when no doorbell rings: a provider that
// died rings none.
#define IDLE_POLL_SECONDS 1.0
// The poll of an emulated guest, which has no doorbell.
#define WAKE_POLL_SECONDS 0.004

#define LOG_STATUS_MAX 64

static const char *statusName(int32_t status) {
    switch (status) {
    case DH_E_INVAL: return "DH_E_INVAL";
    case DH_E_HANDLE: return "DH_E_HANDLE";
    case DH_E_VERSION: return "DH_E_VERSION";
    case DH_E_LIMIT: return "DH_E_LIMIT";
    case DH_E_TOO_BIG: return "DH_E_TOO_BIG";
    case DH_E_TIMEOUT: return "DH_E_TIMEOUT";
    case DH_E_DISCONNECTED: return "DH_E_DISCONNECTED";
    case DH_E_FAULT: return "DH_E_FAULT";
    case DH_E_PROVIDER: return "DH_E_PROVIDER";
    case DH_E_UNSUPPORTED: return "DH_E_UNSUPPORTED";
    case DH_E_PROVIDER_GONE: return "DH_E_PROVIDER_GONE";
    default: return "an unknown status";
    }
}

void CGSMacOSLogStatus(const char *call, int32_t status) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static struct {
        const char *call;
        int32_t status;
    } seen[LOG_STATUS_MAX];
    static int count;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < count; i++) {
        if (seen[i].call == call && seen[i].status == status) {
            pthread_mutex_unlock(&lock);
            return;
        }
    }
    if (count < LOG_STATUS_MAX) {
        seen[count].call = call;
        seen[count++].status = status;
    }
    pthread_mutex_unlock(&lock);
    NSLog(@"macOS.backend: %s failed: %s", call, statusName(status));
}

static void *retainOwner(void *owner) {
    return [(id) owner retain];
}

static void releaseOwner(void *owner) {
    [(id) owner release];
}

// The host connection that +isAvailable made, for the one -initWithConnectionID: that follows.
static cgs_host *sHost;

static void doorbellRang(CFMachPortRef port, void *message, CFIndex size, void *info) {
    [(CGSConnectionMacOS *) info processPendingEvents];
}

static void idleTimerFired(CFRunLoopTimerRef timer, void *info) {
    [(CGSConnectionMacOS *) info pingProvider];
}

// The poll of an emulated guest has no doorbell to say which queue has something: it drains all of them.
static void wakeTimerFired(CFRunLoopTimerRef timer, void *info) {
    [(CGSConnectionMacOS *) info processPendingEvents];
}

static int connectionEvent(const dh_event *event, void *context);

// A connection that has no observer yet gets this one, so that the connection is never freed under a window at
// shutdown (CGSShutdownServerConnections() returns early while an observer is set). It implements no method.
@interface CGSMacOSDefaultObserver : NSObject <CGSNativeConnectionObserver>
@end
@implementation CGSMacOSDefaultObserver
@end

@implementation CGSConnectionMacOS

+ (BOOL) isAvailable {
    @synchronized([CGSConnectionMacOS class]) {
        if (sHost != NULL)
            return YES;
        int32_t status;
        const char *missing = NULL;
        sHost = cgs_host_connect(CGS_HOST_LIBRARY, retainOwner, releaseOwner, &status, &missing);
        if (sHost == NULL && status != CGS_HOST_NO_LIBRARY)
            CGSMacOSLogStatus("dh_connect", status);
        // A library that is not there is the normal case on a guest without the host; one that lacks a call is not.
        else if (sHost == NULL && missing != NULL && strcmp(missing, CGS_HOST_LIBRARY) != 0)
            NSLog(@"macOS.backend: %s lacks %s", CGS_HOST_LIBRARY, missing);
        return sHost != NULL;
    }
}

- (instancetype) initWithConnectionID: (CGSConnectionID) connId {
    self = [super initWithConnectionID: connId];
    if (self == nil)
        return nil;
    if (![CGSConnectionMacOS isAvailable]) {
        [self release];
        return nil;
    }
    @synchronized([CGSConnectionMacOS class]) {
        _host = sHost;
        sHost = NULL;
    }
    _order = [NSMutableArray new];
    _screenLock = [NSObject new];
    _mainScalePct = 100;
    _eventSource = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    if ([CGSConnection nativeObserver] == nil) {
        _defaultObserver = [CGSMacOSDefaultObserver new];
        [CGSConnection setNativeObserver: _defaultObserver];
    }
    CFRunLoopTimerContext context = {0, self, NULL, NULL, NULL};
    _idleTimer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + IDLE_POLL_SECONDS, IDLE_POLL_SECONDS, 0, 0,
                                      idleTimerFired, &context);
    CFRunLoopAddTimer(CFRunLoopGetMain(), _idleTimer, kCFRunLoopCommonModes);
    [self readScreens];
    return self;
}

- (void) dealloc {
    [self stopWaking];
    if ([CGSConnection nativeObserver] == _defaultObserver)
        [CGSConnection setNativeObserver: nil];
    [_defaultObserver release];
    [_order release];
    [_screenData release];
    [_screenLock release];
    if (_eventSource != NULL)
        CFRelease(_eventSource);
    // The windows go with the base class, and their destroy calls need the connection.
    cgs_host *host = _host;
    _dying = YES; // a loss that a window's destroy finds now is not acted on: the table of windows is being released
    [super dealloc];
    if (host != NULL)
        cgs_host_disconnect(host);
}

// The timers and the connection's doorbell: the ones that wake the main run loop for the host.
- (void) stopWaking {
    if (_idleTimer != NULL) {
        CFRunLoopTimerInvalidate(_idleTimer);
        CFRelease(_idleTimer);
        _idleTimer = NULL;
    }
    if (_wakeTimer != NULL) {
        CFRunLoopTimerInvalidate(_wakeTimer);
        CFRelease(_wakeTimer);
        _wakeTimer = NULL;
    }
    [self removeDoorbell: _connectionDoorbell];
    _connectionDoorbell = NULL;
}

- (CGSWindowID) _allocateWindowID {
    // 1 to INT32_MAX, so that an id stays positive as a signed number. The file the base keeps in /var/run to make ids
    // unique across the processes of a container is not touched: the host separates connections.
    uint32_t last = atomic_load(&_nextWindowId), next;
    do
        next = last >= INT32_MAX || last == 0 ? 1 : last + 1;
    while (!atomic_compare_exchange_strong(&_nextWindowId, &last, next));
    return next;
}

#pragma mark - Doorbells

- (BOOL) newDoorbellForChannel: (uint32_t) channel doorbell: (CGSMacOSDoorbell **) doorbell {
    *doorbell = NULL;
#ifndef MACOS_BACKEND_WAKE_TIMER
    uint32_t portName = 0;
    int32_t status = cgs_host_doorbell(_host, channel, &portName);
    if (status == DH_OK) {
        CGSMacOSDoorbell *bell = calloc(1, sizeof *bell);
        CFMachPortContext context = {0, self, NULL, NULL, NULL};
        bell->port = CFMachPortCreateWithPort(NULL, portName, doorbellRang, &context, NULL);
        bell->source = CFMachPortCreateRunLoopSource(NULL, bell->port, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), bell->source, kCFRunLoopCommonModes);
        *doorbell = bell;
        return YES;
    }
    if (status != DH_E_UNSUPPORTED) {
        [self noteStatus: status call: "dh_doorbell_port"];
        return NO;
    }
#endif
    // An emulated guest has no doorbell: one timer drains every queue.
    if (_wakeTimer == NULL) {
        CFRunLoopTimerContext context = {0, self, NULL, NULL, NULL};
        _wakeTimer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + WAKE_POLL_SECONDS, WAKE_POLL_SECONDS, 0,
                                          0, wakeTimerFired, &context);
        CFRunLoopAddTimer(CFRunLoopGetMain(), _wakeTimer, kCFRunLoopCommonModes);
    }
    return YES;
}

// The port is the library's, which does not give it to the caller. CFMachPortCreateWithPort() sets neither HasSend nor
// HasReceive (only CFMachPortCreate() does), so invalidating the object drops no right on the port. Releasing it alone
// would leave it in CoreFoundation's table of ports, and a reused port name would find it again with its old callback.
- (void) removeDoorbell: (CGSMacOSDoorbell *) doorbell {
    if (doorbell == NULL)
        return;
    CFRunLoopSourceInvalidate(doorbell->source);
    CFRelease(doorbell->source);
    CFMachPortInvalidate(doorbell->port);
    CFRelease(doorbell->port);
    free(doorbell);
}

#pragma mark - Displays

static NSDictionary *modeDictionary(const dh_screen_info_t *info) {
    return [NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithUnsignedInt: info->w], @"Width",
        [NSNumber numberWithUnsignedInt: info->h], @"Height",
        [NSNumber numberWithInt: 24], @"Depth",
        [NSNumber numberWithDouble: info->refresh_mhz / 1000.0], @"RefreshRate",
        [NSNumber numberWithUnsignedInt: cgs_px_ceil(info->w, info->scale_pct)], @"PixelWidth",
        [NSNumber numberWithUnsignedInt: cgs_px_ceil(info->h, info->scale_pct)], @"PixelHeight",
        nil];
}

// What the host says about its screens, read with no lock held: createScreens of the base class calls buildScreens with
// the connection locked, where no dh_* call may be made. So it is read here, when the connection is made and when the
// host says the screens changed, and buildScreens only turns the answer into CGSScreen objects.
- (void) readScreens {
    NSMutableData *infos = [NSMutableData data];
    for (uint32_t i = 0;; i++) {
        dh_screen_info_t info;
        int32_t status = cgs_host_screen_info(_host, i, &info);
        if (status != DH_OK) {
            if (status != DH_E_INVAL)
                [self noteStatus: status call: "dh_screen_info"];
            break;
        }
        [infos appendBytes: &info length: sizeof info];
    }
    if ([infos length] == 0)
        return;
    const dh_screen_info_t *first = [infos bytes];
    @synchronized(_screenLock) {
        [_screenData release];
        _screenData = [infos copy];
        _mainScalePct = first->scale_pct;
        _mainMaxY = first->h;
    }
    // The first look opened the queue of the connection.
    if (_connectionDoorbell == NULL && !cgs_host_lost(_host))
        [self newDoorbellForChannel: 0 doorbell: &_connectionDoorbell];
}

- (NSArray<CGSScreen *> *) buildScreens {
    NSData *infos;
    @synchronized(_screenLock) {
        infos = [[_screenData retain] autorelease];
    }
    const dh_screen_info_t *list = [infos bytes];
    NSMutableArray<CGSScreen *> *screens = [NSMutableArray array];
    for (NSUInteger i = 0; i < [infos length] / sizeof *list; i++) {
        CGSScreen *screen = [[CGSScreen new] autorelease];
        screen.displayID = (CGDirectDisplayID) (i + 1);
        screen.bounds = CGRectMake(list[i].x, list[i].y, list[i].w, list[i].h);
        screen.backingScale = cgs_backing_scale(list[i].scale_pct);
        screen.modes = [NSArray arrayWithObject: modeDictionary(&list[i])];
        screen.currentMode = 0;
        [screens addObject: screen];
    }
    return [screens count] > 0 ? screens : nil;
}

- (BOOL) getMainScalePct: (uint32_t *) scalePct maxY: (double *) maxY {
    BOOL read;
    @synchronized(_screenLock) {
        read = _screenData != nil;
    }
    if (!read) {
        // The first look found no screen: ask again.
        [self readScreens];
        [self invalidateScreens];
    }
    NSArray *screens = [self createScreens];
    BOOL have = [screens count] > 0;
    @synchronized(_screenLock) {
        *scalePct = _mainScalePct;
        *maxY = _mainMaxY;
    }
    [screens release];
    return have;
}

// The new main height goes to the windows before the reconfiguration callbacks run: a callback that looks at a window
// finds it where the new layout puts it, and the host is told (FRAME again, the y flip depends on the height).
- (void) screensChanged {
    [self readScreens];
    [self invalidateScreens];
    NSArray *windows = [self copyAllWindows];
    for (CGSWindowMacOS *window in windows)
        [window mainGeometryChanged];
    [windows release];
    [self displayLayoutChanged];
}

#pragma mark - Windows

- (CGSWindow *) newToplevelWindowWithAttributes: (const CGSToplevelAttributes *) attributes {
    CGSWindowID windowID = [self _allocateWindowID];
    CGSWindowMacOS *window = [[CGSWindowMacOS alloc] initToplevelWithAttributes: attributes
                                                                     connection: self
                                                                       windowID: windowID];
    if (window == nil)
        return nil;
    @synchronized(_windows) {
        [_windows setObject: window forKey: [NSNumber numberWithInt: windowID]];
    }
    [window release];
    return window;
}

- (CGSWindow *) newWindow: (CGSRegionRef) region {
    CGSWindowID windowID = [self _allocateWindowID];
    CGSWindowMacOS *window = [[CGSWindowMacOS alloc] initWithRegion: region
                                                         connection: self
                                                           windowID: windowID];
    if (window == nil)
        return nil;
    @synchronized(_windows) {
        [_windows setObject: window forKey: [NSNumber numberWithInt: windowID]];
    }
    [window release];
    return window;
}

- (void) orderWindowID: (CGSWindowID) windowID mode: (CGSWindowOrderingMode) mode relativeTo: (CGSWindowID) relativeID {
    @synchronized(_order) {
        NSUInteger count = [_order count];
        int32_t *ids = calloc(count + 1, sizeof *ids);
        for (NSUInteger i = 0; i < count; i++)
            ids[i] = [[_order objectAtIndex: i] intValue];
        count = cgs_order_place(ids, count, windowID, (cgs_order_mode) mode, relativeID);
        [_order removeAllObjects];
        for (NSUInteger i = 0; i < count; i++)
            [_order addObject: [NSNumber numberWithInt: ids[i]]];
        free(ids);
    }
}

- (NSArray<NSNumber *> *) orderedToplevelWindowIDs {
    @synchronized(_order) {
        return [[_order copy] autorelease];
    }
}

#pragma mark - Events

- (void) postMouseAction: (const cgs_action *) action forWindow: (CGSWindowMacOS *) window {
    CGPoint global = CGPointMake(action->x, action->y);
    CGEventRef event = CGEventCreateMouseEvent(_eventSource, (CGEventType) action->cg_type, global,
                                               (CGMouseButton) action->button);
    if (event == NULL)
        return;
    CGEventSetFlags(event, (CGEventFlags) action->flags);
    // A move names no window: AppKit picks the one under the pointer. The others carry the routing fields.
    if (action->route_to_window) {
        CGEventSetIntegerValueField(event, kCGMouseEventWindowUnderMousePointer, [window windowId]);
        CGEventSetIntegerValueField(event, kCGMouseEventWindowUnderMousePointerThatCanHandleThisEvent, [window windowId]);
    }
    CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, action->button);
    CGEventSetIntegerValueField(event, kCGMouseEventClickState, action->click_state);
    if (action->time_ns != 0)
        CGEventSetTimestamp(event, action->time_ns);
    double dx = _hasMouseLocation ? global.x - _mouseLocation.x : 0, dy = _hasMouseLocation ? global.y - _mouseLocation.y : 0;
    CGEventSetIntegerValueField(event, kCGMouseEventDeltaX, (int64_t) dx);
    CGEventSetIntegerValueField(event, kCGMouseEventDeltaY, (int64_t) dy);
    _mouseLocation = global;
    _hasMouseLocation = YES;
    _modifierFlagsValue = action->flags;
    [self accumulateMouseDeltaX: dx y: dy];
    _CGSEventStreamPost(event);
    CFRelease(event);
}

// Optional in older CoreGraphics builds (such as nightly PPC); present when CoreGraphics is built from this tree.
static void (*sSetNoCharacters)(CGEventRef);
static void resolveSetNoCharacters(void) {
    sSetNoCharacters = (void (*)(CGEventRef)) dlsym(RTLD_DEFAULT, "_CGEventKeyboardSetNoCharacters");
}
static void setEventNoCharacters(CGEventRef event) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, resolveSetNoCharacters);
    if (sSetNoCharacters != NULL)
        sSetNoCharacters(event);
}

// A scroll wheel event names its window in kCGSTouchWindowNumber: the mouse fields do not belong to it
// (NSEventQueue.m), and the event carries no native window.
- (void) postScrollAction: (const cgs_action *) action forWindow: (CGSWindowMacOS *) window {
    CGEventRef event = CGEventCreateScrollWheelEvent2(_eventSource, kCGScrollEventUnitLine, 2, action->scroll_dy,
                                                      action->scroll_dx, 0);
    if (event == NULL)
        return;
    CGPoint global = CGPointMake(action->x, action->y);
    CGEventSetLocation(event, global);
    CGEventSetFlags(event, (CGEventFlags) action->flags);
    CGEventSetIntegerValueField(event, kCGSTouchWindowNumber, [window windowId]);
    if (action->time_ns != 0)
        CGEventSetTimestamp(event, action->time_ns);
    // The pointer is where the wheel turned: the next mouse event's delta starts from here, and a move first seen here
    // counts in the deltas.
    if (_hasMouseLocation)
        [self accumulateMouseDeltaX: global.x - _mouseLocation.x y: global.y - _mouseLocation.y];
    _mouseLocation = global;
    _hasMouseLocation = YES;
    _modifierFlagsValue = action->flags;
    _CGSEventStreamPost(event);
    CFRelease(event);
}

// The key code of a modifier key makes CGEventCreateKeyboardEvent return a flags changed event. Without text the event
// keeps the characters CoreGraphics derives from the key code (right for arrows and function keys). The numeric pad
// and function flags belong to the key and are kept; the modifiers are the host's. The event names its window in
// kCGSTouchWindowNumber, as a scroll does, and has no native window: AppKit sends it to the key window, or to the named
// window when the host's focus is there (MacOSDisplay -windowNumber:location:forKeyEvent:).
- (void) postKeyAction: (const cgs_action *) action forWindow: (CGSWindowMacOS *) window {
    CGEventRef event = CGEventCreateKeyboardEvent(_eventSource, (CGKeyCode) action->key_code, action->down != 0);
    if (event == NULL)
        return;
    uint64_t flags = action->flags;
    if (action->cg_type != CGS_CGEVENT_FLAGS_CHANGED)
        flags |= CGEventGetFlags(event) & (kCGEventFlagMaskNumericPad | kCGEventFlagMaskSecondaryFn);
    CGEventSetFlags(event, (CGEventFlags) flags);
    if (action->cg_type != CGS_CGEVENT_FLAGS_CHANGED) {
        // A dead key, or a key whose TEXT comes apart, has no characters; CGEventKeyboardSetUnicodeString() with no string
        // would give back the ones of the key code.
        if (action->chars_len > 0)
            CGEventKeyboardSetUnicodeString(event, action->chars_len, action->chars);
        else if (action->no_chars)
            setEventNoCharacters(event);
        CGEventSetIntegerValueField(event, kCGKeyboardEventAutorepeat, action->repeat);
        if (action->unmod_len > 0) {
            int64_t packed = 0;
            for (unsigned i = 0; i < action->unmod_len; i++)
                packed |= (int64_t) action->unmod[i] << (16 * i);
            CGEventSetIntegerValueField(event, kCGSKeyboardEventUnmodifiedUnicode, packed);
            CGEventSetIntegerValueField(event, kCGSKeyboardEventUnmodifiedLength, action->unmod_len);
            CGEventSetIntegerValueField(event, kCGSKeyboardEventUnmodifiedKeyCode, action->key_code);
        }
    }
    if (action->time_ns != 0)
        CGEventSetTimestamp(event, action->time_ns);
    // The window the key is for: AppKit sends the event to the key window, which is not that of the host's focus while its
    // report is still to come (MacOSDisplay -windowNumber:location:forKeyEvent:). The field of the scroll events.
    CGEventSetIntegerValueField(event, kCGSTouchWindowNumber, [window windowId]);
    _modifierFlagsValue = action->flags;
    _CGSEventStreamPost(event);
    if (action->sync_keys) {
        // A modifier key is down while its flag is set, and the flag of the other side can still be: the keys the host has
        // down are the truth (a bitmap of key codes, as X11 and Wayland make it).
        uint8_t bitmap[32] = {0};
        for (unsigned code = 0; code <= CGS_KEY_CODE_MAX; code++)
            if ((action->held[code >> 5] >> (code & 31)) & 1)
                bitmap[code >> 3] |= (uint8_t) (1u << (code & 7));
        _CGSEventStreamSyncKeys(bitmap);
    }
    // A text with no key is a key down of a key code that no key has, so that AppKit inserts its characters as typed text,
    // and the key up that ends it.
    if (action->text_only) {
        CGEventSetType(event, kCGEventKeyUp);
        CGEventSetIntegerValueField(event, kCGKeyboardEventAutorepeat, 0);
        _CGSEventStreamPost(event);
    }
    CFRelease(event);
}

- (void) hostEvent: (const dh_event *) event {
    cgs_action action;
    cgs_event_decode(NULL, event, &action);
    if (action.kind == CGS_ACTION_SCREENS) {
        [self screensChanged];
    } else if (action.kind == CGS_ACTION_MENU) {
        // A choice from a menu that was replaced meanwhile names an item that may be another one now.
        id observer = [CGSConnection nativeObserver];
        if (action.menu_serial == _menuSerial && _menuSerial != 0 &&
            [observer respondsToSelector: @selector(nativeConnectionHostMenuItemChosen:)])
            [observer nativeConnectionHostMenuItemChosen: action.menu_number];
    } else if (action.kind == CGS_ACTION_QUIT) {
        id observer = [CGSConnection nativeObserver];
        if ([observer respondsToSelector: @selector(nativeConnectionQuitRequested)])
            [observer nativeConnectionQuitRequested];
    } else if (action.kind == CGS_ACTION_LOG && cgs_event_first_of_type(&_loggedEventTypes, action.log_type)) {
        NSLog(@"macOS.backend: the host's event type %u of the connection is ignored", action.log_type);
    }
}

static int connectionEvent(const dh_event *event, void *context) {
    [(CGSConnectionMacOS *) context hostEvent: event];
    return 0;
}

// What a queue holds is drained until it is empty (doorbells coalesce, so one event per wake-up would strand the rest).
- (void) processPendingEvents {
    [self handleLoss];
    if (_host == NULL || cgs_host_lost(_host))
        return;
    [self pingProvider];
    NSArray *windows = [self copyAllWindows];
    for (CGSWindowMacOS *window in windows)
        [window drainEvents];
    [windows release];
}

// The connection queue only. Its call is also what finds a provider that died while nothing was happening.
- (void) pingProvider {
    [self handleLoss];
    if (_host == NULL || cgs_host_lost(_host))
        return;
    int32_t status = cgs_host_drain(_host, 0, connectionEvent, self);
    // The queue of the connection exists once the displays were read; before that the host says so.
    if (status != DH_E_TIMEOUT && status != DH_E_HANDLE && status != DH_E_INVAL)
        [self noteStatus: status call: "dh_next_event"];
}

- (void) noteStatus: (int32_t) status call: (const char *) call {
    if (status != DH_OK && status != DH_E_TIMEOUT && status != DH_E_HANDLE)
        CGSMacOSLogStatus(call, status);
    [self handleLoss];
}

// A loss that any call found (a window's destroy, the second screen) is acted on here, once.
- (void) handleLoss {
    if (_host == NULL || _dying || !cgs_host_take_loss(_host))
        return;
    // A loss found off the main thread is handled there, later, and never under a lock.
    if ([NSThread isMainThread])
        [self connectionLostOnMain];
    else
        [self performSelectorOnMainThread: @selector(connectionLostOnMain)
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}

- (BOOL) setHostMenuItems: (const dh_menu_item *) items
                    count: (uint32_t) count
                     text: (const void *) text
                   length: (uint32_t) length
{
    uint32_t serial = 0;
    if (_host == NULL)
        return NO;
    int32_t status = cgs_host_menu(_host, items, count, text, length, &serial);
    if (status == DH_OK)
        _menuSerial = serial;
    else if (status != DH_E_UNSUPPORTED && status != DH_E_LIMIT) // no menu bar for us, or another process of the program has it
        [self noteStatus: status call: "dh_menu_set"];
    return status == DH_OK;
}

- (void) answerQuitAsking: (BOOL) asking {
    if (_host != NULL)
        [self noteStatus: cgs_host_quit_answer(_host, asking) call: "dh_quit_answer"];
}

- (BOOL) lost {
    return _host == NULL || cgs_host_lost(_host);
}

// Section 8: once, on the main thread.
- (void) connectionLostOnMain {
    if (_lostHandled)
        return;
    _lostHandled = YES;
    [self stopWaking];
    NSArray *windows = [self copyAllWindows];
    for (CGSWindowMacOS *window in windows)
        [window connectionLost];
    [windows release];
}

#pragma mark - State

- (CGPoint) mouseLocation {
    return _mouseLocation;
}

- (uint64_t) modifierFlags {
    return _modifierFlagsValue;
}

- (void *) nativeDisplay {
    return NULL;
}

@end
