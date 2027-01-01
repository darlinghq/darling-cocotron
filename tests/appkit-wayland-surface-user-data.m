// Copyright (C) 2026 Darling Developers
//
// Hardening test related to darlinghq/darling#4000: a Wayland window that lets go of its wl_surface must stop being the
// surface's listener. -[WaylandWindow ensureSurface] makes the window the user data of CoreGraphics' wl_surface, and
// WaylandDispatch (AppKit/Wayland.backend/WaylandDisplay.m) sends each wl_surface.enter and .leave to that user data.
// The window lets go of the surface in -destroySurface (from -dealloc and from -prepareSurfaceForRole:). On -dealloc the
// surface is normally destroyed in the same call, with the window system window; if anything kept that window alive
// across a dispatch, a user data still naming the window would send a later leave to the freed window.
//
// The test reads the state instead of waiting for a compositor event and a reused allocation: the window stays alive,
// and the test sends a wl_surface.leave for the surface through WaylandDispatch itself, recording which window's
// -handleEvent:kind:proxy:arguments: it reaches.
//   (a) while the window has the surface, the leave reaches the window (the probe works);
//   (b) after -destroySurface, the leave reaches no window (it used to reach the window);
//   (c) after -ensureSurface takes the same surface back (CoreGraphics kept it), the leave reaches the window again.
// Needs the Wayland backend (DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY); otherwise it prints SKIP and exits 0.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <strings.h>

@interface NSWindow (DarlingTest)
- (id) platformWindow;
@end

// WaylandWindow (AppKit/Wayland.backend/WaylandWindow.h)
@interface NSObject (WaylandSurfaceUserDataTest)
- (void *) ensureSurface;
- (void) destroySurface;
@end

// WaylandObjectSurface (AppKit/Wayland.backend/WaylandDisplay.h) and WP_SURFACE_EV_LEAVE (WaylandProtocol.h).
enum { kWaylandObjectSurface = 4, kSurfaceLeave = 1 };

// The layouts of libwayland's struct wl_message and union wl_argument.
struct TestMessage {
    const char *name;
    const char *signature;
    const void **types;
};
union TestArgument {
    int32_t i;
    uint32_t u;
    int32_t f;
    const char *s;
    void *o;
    uint32_t n;
    void *a;
    int32_t h;
};
typedef int (*DispatchFunction)(const void *kind, void *proxy, uint32_t opcode, const struct TestMessage *message,
                                union TestArgument *args);

static void *probeSurface;
static id reached;
static IMP handleEventIMP;
static int failures;

// Records the window a probe leave reaches; every other event goes to the backend's handler.
static void recordHandleEvent(id self, SEL _cmd, uint32_t opcode, int kind, void *proxy, union TestArgument *args) {
    if (probeSurface != NULL && proxy == probeSurface) {
        reached = self;
        return;
    }
    ((void (*)(id, SEL, uint32_t, int, void *, union TestArgument *)) handleEventIMP)(self, _cmd, opcode, kind, proxy, args);
}

static id leaveReaches(DispatchFunction dispatch, void *surface) {
    struct TestMessage message = {"leave", "o", NULL};
    union TestArgument args[1] = {{.o = NULL}};
    reached = nil;
    probeSurface = surface;
    dispatch((const void *) (uintptr_t) kWaylandObjectSurface, surface, kSurfaceLeave, &message, args);
    probeSurface = NULL;
    return reached;
}

static void expect(BOOL ok, const char *what) {
    if (!ok)
        failures++;
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
}

static void pump(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
    }
}

int main(void) {
    const char *backend = getenv("DARLING_APPKIT_BACKEND");
    if (getenv("WAYLAND_DISPLAY") == NULL || backend == NULL || strcasecmp(backend, "wayland") != 0) {
        printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
        return 0;
    }
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setReleasedWhenClosed: NO];
        [window makeKeyAndOrderFront: nil];
        pump(1);

        id platform = [window platformWindow];
        DispatchFunction dispatch = (DispatchFunction) dlsym(RTLD_DEFAULT, "WaylandDispatch");
        SEL handleEvent = sel_registerName("handleEvent:kind:proxy:arguments:");
        Method method = platform ? class_getInstanceMethod([platform class], handleEvent) : NULL;
        if (dispatch == NULL || method == NULL || ![platform respondsToSelector: @selector(ensureSurface)] ||
            ![platform respondsToSelector: @selector(destroySurface)]) {
            printf("FAIL: not a Wayland backend window (%s, WaylandDispatch %s)\n",
                   platform ? [NSStringFromClass([platform class]) UTF8String] : "no platform window",
                   dispatch ? "found" : "missing");
            return 1;
        }
        void *surface = [platform ensureSurface];
        if (surface == NULL) {
            printf("FAIL: setup: the shown window has no wl_surface\n");
            return 1;
        }
        handleEventIMP = method_setImplementation(method, (IMP) recordHandleEvent);

        expect(leaveReaches(dispatch, surface) == platform, "(a) a leave for the window's surface reaches the window");

        [platform destroySurface];
        expect(leaveReaches(dispatch, surface) == nil,
               "(b) once the window let go of the surface, a leave for it reaches no window");

        void *again = [platform ensureSurface];
        if (again != surface) {
            failures++;
            printf("FAIL: setup: -ensureSurface did not take the kept surface back (%p, was %p)\n", again, surface);
        } else {
            expect(leaveReaches(dispatch, surface) == platform,
                   "(c) the window that takes the kept surface back gets its leave again");
        }

        method_setImplementation(method, handleEventIMP);
        [window close];
        [window release];
    }
    printf("%s: %d failure(s)\n", failures == 0 ? "PASS" : "FAIL", failures);
    fflush(stdout);
    return failures == 0 ? 0 : 1;
}
