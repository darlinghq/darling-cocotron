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
#include <pthread.h>

#import "CGSWindowMacOS.h"

// The event codes of CGEventTypes.h that CGSMacOSEvent.h repeats, so that the plain C code needs no CoreGraphics header.
_Static_assert(CGS_CGEVENT_LEFT_MOUSE_DOWN == kCGEventLeftMouseDown && CGS_CGEVENT_LEFT_MOUSE_UP == kCGEventLeftMouseUp &&
                       CGS_CGEVENT_RIGHT_MOUSE_DOWN == kCGEventRightMouseDown &&
                       CGS_CGEVENT_RIGHT_MOUSE_UP == kCGEventRightMouseUp && CGS_CGEVENT_MOUSE_MOVED == kCGEventMouseMoved &&
                       CGS_CGEVENT_LEFT_MOUSE_DRAGGED == kCGEventLeftMouseDragged &&
                       CGS_CGEVENT_RIGHT_MOUSE_DRAGGED == kCGEventRightMouseDragged &&
                       CGS_CGEVENT_OTHER_MOUSE_DOWN == kCGEventOtherMouseDown &&
                       CGS_CGEVENT_OTHER_MOUSE_UP == kCGEventOtherMouseUp &&
                       CGS_CGEVENT_OTHER_MOUSE_DRAGGED == kCGEventOtherMouseDragged,
               "CGEventType");
_Static_assert(CGS_FLAG_CAPS == kCGEventFlagMaskAlphaShift && CGS_FLAG_SHIFT == kCGEventFlagMaskShift &&
                       CGS_FLAG_CONTROL == kCGEventFlagMaskControl && CGS_FLAG_ALTERNATE == kCGEventFlagMaskAlternate &&
                       CGS_FLAG_COMMAND == kCGEventFlagMaskCommand,
               "CGEventFlags");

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
        sHost = cgs_host_connect(CGS_HOST_LIBRARY, retainOwner, releaseOwner, &status);
        if (sHost == NULL && status != CGS_HOST_NO_LIBRARY)
            CGSMacOSLogStatus("dh_connect", status);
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
    return self;
}

- (void) dealloc {
    [self stopWaking];
    if ([CGSConnection nativeObserver] == _defaultObserver)
        [CGSConnection setNativeObserver: nil];
    [_defaultObserver release];
    [_order release];
    if (_eventSource != NULL)
        CFRelease(_eventSource);
    if (_host != NULL)
        cgs_host_disconnect(_host);
    [super dealloc];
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
    return last;
}

#pragma mark - Doorbells

- (CGSMacOSDoorbell *) newDoorbellForChannel: (uint32_t) channel {
#ifndef MACOS_BACKEND_WAKE_TIMER
    uint32_t portName = 0;
    int32_t status = cgs_host_doorbell(_host, channel, &portName);
    if (status == DH_OK) {
        CGSMacOSDoorbell *doorbell = calloc(1, sizeof *doorbell);
        CFMachPortContext context = {0, self, NULL, NULL, NULL};
        doorbell->port = CFMachPortCreateWithPort(NULL, portName, doorbellRang, &context, NULL);
        doorbell->source = CFMachPortCreateRunLoopSource(NULL, doorbell->port, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), doorbell->source, kCFRunLoopCommonModes);
        return doorbell;
    }
    if (status != DH_E_UNSUPPORTED) {
        [self noteStatus: status call: "dh_doorbell_port"];
        return NULL;
    }
#endif
    // An emulated guest has no doorbell: one timer drains every queue.
    if (_wakeTimer == NULL) {
        CFRunLoopTimerContext context = {0, self, NULL, NULL, NULL};
        _wakeTimer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + WAKE_POLL_SECONDS, WAKE_POLL_SECONDS, 0,
                                          0, idleTimerFired, &context);
        CFRunLoopAddTimer(CFRunLoopGetMain(), _wakeTimer, kCFRunLoopCommonModes);
    }
    return NULL;
}

// The source goes, not the port: the library owns it and does not give it to the caller.
- (void) removeDoorbell: (CGSMacOSDoorbell *) doorbell {
    if (doorbell == NULL)
        return;
    CFRunLoopSourceInvalidate(doorbell->source);
    CFRelease(doorbell->source);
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

- (NSArray<CGSScreen *> *) buildScreens {
    NSMutableArray<CGSScreen *> *screens = [NSMutableArray array];
    for (uint32_t i = 0;; i++) {
        dh_screen_info_t info;
        int32_t status = cgs_host_screen_info(_host, i, &info);
        if (status != DH_OK) {
            if (i == 0 && status != DH_E_INVAL)
                [self noteStatus: status call: "dh_screen_info"];
            break;
        }
        if (i == 0) {
            _mainScalePct = info.scale_pct;
            _mainMaxY = info.h;
            // The first look opened the queue of the connection.
            if (_connectionDoorbell == NULL)
                _connectionDoorbell = [self newDoorbellForChannel: 0];
        }
        CGSScreen *screen = [[CGSScreen new] autorelease];
        screen.displayID = (CGDirectDisplayID) (i + 1);
        screen.bounds = CGRectMake(info.x, info.y, info.w, info.h);
        screen.backingScale = cgs_backing_scale(info.scale_pct);
        screen.modes = [NSArray arrayWithObject: modeDictionary(&info)];
        screen.currentMode = 0;
        [screens addObject: screen];
    }
    return [screens count] > 0 ? screens : nil;
}

- (BOOL) getMainScalePct: (uint32_t *) scalePct maxY: (double *) maxY {
    NSArray *screens = [self createScreens];
    BOOL have = [screens count] > 0;
    @synchronized(self) {
        *scalePct = _mainScalePct;
        *maxY = _mainMaxY;
    }
    [screens release];
    return have;
}

- (void) screensChanged {
    [self invalidateScreens];
    [self displayLayoutChanged];
    NSArray *windows = [self copyAllWindows];
    for (CGSWindowMacOS *window in windows)
        [window mainGeometryChanged];
    [windows release];
}

@end
