/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// The event port of a connection (CGSGetEventPort) and the events read with CGEventCreateNextEvent. Both are private; see
// CoreGraphics/CGSServerSPI.h for where the declarations and the behaviour come from.
//
// Without an argument the test only asks: the port, its rights, an empty queue, connections that do not exist. Those values
// were observed on macOS 26.7.3 (arm64), where this part passes.
// With "post" it also posts events, at the annotated session location, where they stay in this process, and reads them
// back. That part was not run on macOS, where it would be real input.
// With "input" it opens a window, prints READY and reads the key A, which a person or a tool presses (X11: xdotool key a),
// first on a thread that waits for the port, then on the main thread without a run loop.
// Needs a window system connection (X11 or Wayland). Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
//
// CFLAGS: -framework Foundation -framework CoreGraphics -framework CoreFoundation
#import <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef uint32_t ConnectionID, WindowID;

// Darling's own, for the "input" part (CGSConnection.h, CGSWindow.h)
@protocol Connection
- (id) windowForId: (WindowID) wid;
@end
@protocol Window
- (CGError) drawImage: (CGImageRef) image atPoint: (CGPoint) point;
@end

// The headers of Darling declare two of these with types of their own, so those have names of the test here.
extern ConnectionID CGSMainConnectionID(void);
extern CGError newConnection(void *attributes, ConnectionID *cid) __asm__("_CGSNewConnection");
extern CGError CGSReleaseConnection(ConnectionID cid);
extern CGError CGSGetEventPort(ConnectionID cid, mach_port_t *port);
extern CGEventRef CGEventCreateNextEvent(ConnectionID cid);
extern CGError CGSNewRegionWithRect(const CGRect *rect, CFTypeRef *region);
extern CGError CGSNewWindow(ConnectionID cid, CFIndex flags, float x, float y, CFTypeRef region, WindowID *wid);
extern CGError orderWindow(ConnectionID cid, WindowID wid, int place, WindowID relativeTo) __asm__("_CGSOrderWindow");

static int failures;

static void report(const char *name, int ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

static struct {
    mach_msg_header_t header;
    mach_msg_max_trailer_t trailer;
} message;

static mach_msg_return_t receive(mach_port_t port, mach_msg_timeout_t milliseconds)
{
    return mach_msg(&message.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof(message), port, milliseconds, MACH_PORT_NULL);
}

static void testUnknownConnection(const char *name, ConnectionID cid)
{
    mach_port_t port = 0xdead;

    report(name, CGSGetEventPort(cid, &port) == kCGErrorFailure && port == 0xdead && CGEventCreateNextEvent(cid) == NULL);
}

static void testPort(ConnectionID cid, mach_port_t port)
{
    mach_port_t again = MACH_PORT_NULL;
    mach_port_type_t type = 0;
    mach_port_status_t status = { 0 };
    mach_msg_type_number_t count = MACH_PORT_RECEIVE_STATUS_COUNT;

    report("the port stays the same", CGSGetEventPort(cid, &again) == kCGErrorSuccess && again == port);
    mach_port_type(mach_task_self(), port, &type);
    report("the task has the receive and a send right", type == MACH_PORT_TYPE_SEND_RECEIVE);
    mach_port_get_attributes(mach_task_self(), port, MACH_PORT_RECEIVE_STATUS, (mach_port_info_t) &status, &count);
    report("the queue limit is 1", status.mps_qlimit == 1);
    report("no event waits", CGEventCreateNextEvent(cid) == NULL);
    report("no message waits", receive(port, 100) == MACH_RCV_TIMED_OUT);

    testUnknownConnection("connection 0", 0);
    testUnknownConnection("connection that does not exist", 0x7ffffff0);

    // macOS gives a second connection a port of its own; an implementation without one must say so
    ConnectionID second = 0;
    mach_port_t secondPort = MACH_PORT_NULL;
    if (newConnection(NULL, &second) == kCGErrorSuccess) {
        report("a second connection does not get the port of the first",
               CGSGetEventPort(second, &secondPort) != kCGErrorSuccess || secondPort != port);
        CGSReleaseConnection(second);
        testUnknownConnection("released connection", second);
    }
}

static void postMove(int x)
{
    CGEventRef event = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, CGPointMake(x, 5), kCGMouseButtonLeft);

    CGEventPost(kCGAnnotatedSessionEventTap, event);
    CFRelease(event);
}

static int nextIsMove(ConnectionID cid, int x)
{
    CGEventRef event = CGEventCreateNextEvent(cid);
    int ok = event != NULL && CGEventGetType(event) == kCGEventMouseMoved && CGEventGetLocation(event).x == x &&
             CFGetRetainCount(event) == 1;

    if (event != NULL)
        CFRelease(event);
    return ok;
}

static void testPosted(ConnectionID cid, mach_port_t port)
{
    mach_port_urefs_t before = 0, after = 0;

    postMove(1);
    postMove(2);
    report("events make the port readable", receive(port, 2000) == MACH_MSG_SUCCESS);
    report("the message is a header alone", message.header.msgh_size == sizeof(mach_msg_header_t) &&
           message.header.msgh_bits == MACH_MSGH_BITS(0, MACH_MSG_TYPE_PORT_SEND) && message.header.msgh_id == 0 &&
           message.header.msgh_remote_port == MACH_PORT_NULL && message.header.msgh_local_port == port);
    report("one message for both events", receive(port, 100) == MACH_RCV_TIMED_OUT);
    report("the events come in order, owned by the caller", nextIsMove(cid, 1) && nextIsMove(cid, 2));
    report("then there is none", CGEventCreateNextEvent(cid) == NULL);

    // Events read without the port leave its message unread, which must not cost a right each time
    mach_port_get_refs(mach_task_self(), port, MACH_PORT_RIGHT_SEND, &before);
    int read = 1;
    for (int i = 0; i < 100; i++) {
        postMove(i);
        read = read && nextIsMove(cid, i) && CGEventCreateNextEvent(cid) == NULL;
    }
    mach_port_get_refs(mach_task_self(), port, MACH_PORT_RIGHT_SEND, &after);
    report("events are read without the port", read);
    report("no send right is left behind", before == after);
    report("the port was readable once", receive(port, 2000) == MACH_MSG_SUCCESS && receive(port, 100) == MACH_RCV_TIMED_OUT);
    postMove(3);
    report("a later event makes it readable again", receive(port, 2000) == MACH_MSG_SUCCESS && nextIsMove(cid, 3));
    CGEventCreateNextEvent(cid);
}

// Reads what there is; whether the key A came up is among it
static bool readKey(ConnectionID cid)
{
    bool up = false;
    CGEventRef event;

    while ((event = CGEventCreateNextEvent(cid)) != NULL) {
        up = up || (CGEventGetType(event) == kCGEventKeyUp && CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode) == 0);
        CFRelease(event);
    }
    return up;
}

static ConnectionID readerConnection;
static bool readerDone;

static void *readerThread(void *argument)
{
    mach_port_t port;

    CGSGetEventPort(readerConnection, &port);
    while (receive(port, 20000) == MACH_MSG_SUCCESS) {
        if (readKey(readerConnection)) {
            __atomic_store_n(&readerDone, true, __ATOMIC_RELEASE);
            break;
        }
    }
    return NULL;
}

static void testInput(ConnectionID cid)
{
    id<Connection> (*connectionForID)(ConnectionID) = dlsym(RTLD_DEFAULT, "_CGSConnectionForID");
    CGRect frame = CGRectMake(100, 100, 300, 200);
    CFTypeRef region = NULL;
    WindowID wid = 0;
    pthread_t thread;

    if (connectionForID == NULL) {
        report("a window for the input (Darling only)", 0);
        return;
    }
    CGSNewRegionWithRect(&frame, &region);
    CGSNewWindow(cid, 0, 0, 0, region, &wid);
    orderWindow(cid, wid, 1, 0);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1, false);
    // A Wayland compositor shows a window once it has something in it
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 300, 200, 8, 0, space, kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGContextFillRect(context, CGRectMake(0, 0, 300, 200));
    [(id<Window>) [connectionForID(cid) windowForId: wid] drawImage: CGBitmapContextCreateImage(context) atPoint: CGPointZero];
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.5, false);
    readerConnection = cid;
    pthread_create(&thread, NULL, readerThread, NULL);
    printf("READY: press A\n");
    for (int i = 0; i < 100 && !__atomic_load_n(&readerDone, __ATOMIC_ACQUIRE); i++)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.2, false);
    report("a thread that waits for the port reads the key", __atomic_load_n(&readerDone, __ATOMIC_ACQUIRE));

    bool up = false;
    printf("READY: press A again\n");
    for (int i = 0; i < 1000 && !(up = readKey(cid)); i++)
        usleep(20000);
    report("the main thread reads the key without a run loop", up);
}

int main(int argc, char **argv)
{
    ConnectionID cid = CGSMainConnectionID();
    mach_port_t port = MACH_PORT_NULL;

    setbuf(stdout, NULL);
    if (cid == 0) {
        printf("FAIL: no window system connection\n");
        return 1;
    }
    report("the connection has a port", CGSGetEventPort(cid, &port) == kCGErrorSuccess && port != MACH_PORT_NULL);
    if (argc > 1 && strcmp(argv[1], "input") == 0)
        testInput(cid);
    else
        testPort(cid, port);
    if (argc > 1 && strcmp(argv[1], "post") == 0)
        testPosted(cid, port);

    if (failures == 0)
        printf("ALL PASSED\n");
    else
        printf("FAILED %d\n", failures);
    return failures != 0;
}
