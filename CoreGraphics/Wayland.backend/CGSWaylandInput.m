/* Copyright (C) 2026 Darling contributors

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

// The D-Bus interfaces are described by the xdg-desktop-portal documentation:
// https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.RemoteDesktop.html
// https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.ScreenCast.html
// https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Request.html
// https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Session.html

#import "CGSWaylandInput.h"
#import "../X11.backend/CarbonKeys.h"
#import "CGSWaylandPortal.h"
#include <xkbcommon/xkbcommon-keysyms.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSString.h>

#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define PORTAL_NAME "org.freedesktop.portal.Desktop"
#define PORTAL_PATH "/org/freedesktop/portal/desktop"
#define REMOTE_DESKTOP_INTERFACE "org.freedesktop.portal.RemoteDesktop"
#define SCREEN_CAST_INTERFACE "org.freedesktop.portal.ScreenCast"
#define REQUEST_INTERFACE "org.freedesktop.portal.Request"
#define SESSION_INTERFACE "org.freedesktop.portal.Session"

#define DEVICE_KEYBOARD 1u
#define DEVICE_POINTER 2u
#define SOURCE_MONITOR 1u
// BTN_LEFT of Linux; the right, middle and further buttons follow it.
#define FIRST_BUTTON 0x110
#define BUTTONS 16
#define MAX_STREAMS 16
// Set in the code of a key that was given as a keysym. Keysyms have 29 bits at most.
#define IS_KEYSYM 0x80000000u

// How long an answer that needs no user, the user's answer, and the reply to one event may take.
#define CALL_TIMEOUT_MS 5000
#define DIALOG_TIMEOUT_MS 120000
#define EVENT_TIMEOUT_MS 1500
// What the desktop kept for itself, or gave to another program, never comes back. Something is the return of what was
// given if it happened in this time after it.
#define RETURN_NANOSECONDS 500000000ull
// How long the process may take to read of it, and how much is remembered for that.
#define ECHO_NANOSECONDS 5000000000ull
#define MAX_EXPECTED 1024 // a power of two
// How long a key has to get through an input method before a modifier changes or a button goes down.
#define KEY_NANOSECONDS 30000000ull

// Something the desktop was given that may come back to a window of this process.
typedef struct {
    CGEventType type; // the key down type for all of the keyboard, the moved type for all movements
    // The evdev code of a key or its keysym with IS_KEYSYM, the number of a button, the axis of a scroll event.
    uint32_t code;
    BOOL pressed;
    BOOL typed;       // a character of a string
    CGPoint location; // of a pointer event
    uint64_t time;
    CGEventRef posted; // retained, NULL for what was only done for another event
} Expected;

// A monitor, or the whole desktop, on which the portal takes positions.
typedef struct {
    dbus_uint32_t node;
    BOOL placed; // whether the portal says where it is
    CGRect rect; // in the desktop's global space
} Stream;

typedef enum {
    SessionNone,
    SessionAsking, // the thread that opens the session owns g_bus
    SessionOpen,
    SessionEnded, // refused, not answered, closed, or no portal
} SessionState;

// g_mutex is held while the portal is asked to take an event, which can take long. Its waiters are served in the order
// they came (the fairshare policy): with the default one, a thread that posts without pause takes the lock again before
// a sleeping one runs, and a warp then waits for many of those events.
static pthread_mutex_t g_mutex;

static void makeMutex(void) {
    pthread_mutexattr_t attributes;
    pthread_mutexattr_init(&attributes);
    pthread_mutexattr_setpolicy_np(&attributes, PTHREAD_MUTEX_POLICY_FAIRSHARE_NP);
    pthread_mutex_init(&g_mutex, &attributes);
    pthread_mutexattr_destroy(&attributes);
}

static void lockPortal(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, makeMutex);
    pthread_mutex_lock(&g_mutex);
}

static SessionState g_state;
static BOOL g_available; // the portal has been found to take keys
static dbus_uint32_t g_portalDevices; // the keyboard and the pointer, as far as the portal has them
static DBusConnection *g_bus;
static char *g_owner, *g_session;
static dbus_uint32_t g_devices; // what the user gave
static Stream g_streams[MAX_STREAMS];
static int g_streamCount;
static BOOL g_severalStreams; // whether to ask for one stream for each monitor
static uint8_t g_held[32]; // evdev codes that are down in the session
static uint32_t g_heldButtons;
static uint64_t g_lastKeyDown; // when the desktop was last given a key that is no modifier

// Its own mutex: the thread that reads from the compositor must not wait for the portal.
static pthread_mutex_t g_echoMutex = PTHREAD_MUTEX_INITIALIZER;
static Expected g_expected[MAX_EXPECTED];       // a ring
static unsigned g_firstExpected, g_endExpected; // the oldest, and the one after the newest
static CGPoint g_lastMotion;                    // where the desktop took the last movement to
static uint64_t g_lastMotionTime;               // 0: there was none

// CLOCK_MONOTONIC of Linux, which compositors use. The clock of that name here goes on while the machine sleeps.
static uint64_t now(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

#pragma mark - Echoes

static Expected *expectedAt(unsigned index) {
    return &g_expected[index % MAX_EXPECTED];
}

// The functions down to CGSWaylandInputTakeEcho() are called with g_echoMutex held.

static void dropExpectedBefore(unsigned end) {
    for (; g_firstExpected != end; g_firstExpected++) {
        Expected *expected = expectedAt(g_firstExpected);
        if (expected->posted != NULL)
            CFRelease(expected->posted);
    }
}

// The first one that was given to the desktop between two times, or g_endExpected.
static unsigned findExpected(CGEventType type, uint32_t code, BOOL pressed, CGPoint location, uint64_t earliest,
                             uint64_t latest) {
    unsigned index = g_firstExpected;
    for (; index != g_endExpected; index++) {
        const Expected *expected = expectedAt(index);
        if (expected->type == type && expected->code == code && expected->pressed == pressed &&
            expected->time >= earliest && expected->time <= latest &&
            fabs(expected->location.x - location.x) <= 1 && fabs(expected->location.y - location.y) <= 1)
            break;
    }
    return index;
}

uint64_t CGSWaylandInputTimeOfEvent(uint32_t milliseconds) {
    uint64_t present = now();
    uint32_t age = (uint32_t) (present / 1000000) - milliseconds;
    // The protocol does not say which clock it is. With another one than CLOCK_MONOTONIC, it happened just now.
    if (age > ECHO_NANOSECONDS / 1000000)
        age = 0;
    return present - age * 1000000ull;
}

// The same for something that happened at a time of the compositor. The process may read of it much later, but it
// happened right after it was given: input of the user that is like a posted event is not taken for it.
static unsigned findReturned(CGEventType type, uint32_t code, BOOL pressed, CGPoint location, uint32_t milliseconds) {
    uint64_t happened = CGSWaylandInputTimeOfEvent(milliseconds);
    // Both times are cut to milliseconds. A key that went through an input method can have a time from before it was
    // given: KWin gives it the one of the last input of the pointer.
    return findExpected(type, code, pressed, location, happened - RETURN_NANOSECONDS,
                        type == kCGEventKeyDown ? now() : happened + 1000000);
}

// Input comes back in the order it was given: what is here means that what was before it does not come any more.
static BOOL takeExpected(unsigned index, CGEventRef *posted) {
    if (index == g_endExpected)
        return NO;
    *posted = expectedAt(index)->posted;
    expectedAt(index)->posted = NULL;
    dropExpectedBefore(index + 1);
    return YES;
}

BOOL CGSWaylandInputTakeEcho(uint32_t key, uint32_t keysym, BOOL pressed, uint32_t milliseconds, CGEventRef *posted) {
    pthread_mutex_lock(&g_echoMutex);
    unsigned index = findReturned(kCGEventKeyDown, key, pressed, CGPointZero, milliseconds);
    if (index == g_endExpected) {
        index = findReturned(kCGEventKeyDown, keysym | IS_KEYSYM, pressed, CGPointZero, milliseconds);
        // The key it was typed with is known now. Its release may come when it gives another keysym.
        if (index != g_endExpected && pressed && index + 1 != g_endExpected &&
            expectedAt(index + 1)->code == (keysym | IS_KEYSYM))
            expectedAt(index + 1)->code = key;
    }
    BOOL taken = takeExpected(index, posted);
    pthread_mutex_unlock(&g_echoMutex);
    return taken;
}

static void expectEcho(CGEventType type, uint32_t code, BOOL pressed, CGPoint location, CGEventRef posted) {
    BOOL typed = type == kCGEventKeyDown && (code & IS_KEYSYM);
    Expected expected = {type, code, pressed, typed, location, now(), posted};
    if (posted != NULL)
        CFRetain(posted);
    pthread_mutex_lock(&g_echoMutex);
    // Nothing comes back of what went to other programs, so it is dropped here.
    while (g_firstExpected != g_endExpected && (g_endExpected - g_firstExpected == MAX_EXPECTED ||
                                                expected.time - expectedAt(g_firstExpected)->time > ECHO_NANOSECONDS))
        dropExpectedBefore(g_firstExpected + 1);
    *expectedAt(g_endExpected++) = expected;
    pthread_mutex_unlock(&g_echoMutex);
}

// Takes back what was expected for something that then was not taken. Events are given one at a time, so it is the
// last, unless it is back already.
static void forgetEcho(CGEventType type, uint32_t code) {
    pthread_mutex_lock(&g_echoMutex);
    if (g_firstExpected != g_endExpected) {
        Expected *last = expectedAt(g_endExpected - 1);
        if (last->type == type && last->code == code) {
            if (last->posted != NULL)
                CFRelease(last->posted);
            g_endExpected--;
        }
    }
    pthread_mutex_unlock(&g_echoMutex);
}

// The key up of a string whose last character has been typed: it goes with the release that is still to come back. NO
// when that has been here already.
static BOOL joinRelease(CGEventRef event) {
    pthread_mutex_lock(&g_echoMutex);
    Expected *last = expectedAt(g_endExpected - 1);
    BOOL joined = g_firstExpected != g_endExpected && last->type == kCGEventKeyDown && !last->pressed && last->typed &&
                  last->posted == NULL;
    if (joined)
        last->posted = (CGEventRef) CFRetain(event);
    pthread_mutex_unlock(&g_echoMutex);
    return joined;
}

void CGSWaylandInputForgetKeyEchoes(void) {
    pthread_mutex_lock(&g_echoMutex);
    for (unsigned index = g_firstExpected; index != g_endExpected; index++) {
        Expected *expected = expectedAt(index);
        if (expected->type != kCGEventKeyDown)
            continue;
        if (expected->posted != NULL)
            CFRelease(expected->posted);
        expected->posted = NULL;
        expected->type = kCGEventNull;
    }
    pthread_mutex_unlock(&g_echoMutex);
}

// What a mouse event is in the table above. Whether it is one.
static BOOL describe(CGEventRef event, CGEventType *type, uint32_t *code, BOOL *pressed) {
    *type = CGEventGetType(event);
    *code = 0;
    *pressed = NO;
    switch (*type) {
    case kCGEventMouseMoved:
    case kCGEventLeftMouseDragged: case kCGEventRightMouseDragged: case kCGEventOtherMouseDragged:
        *type = kCGEventMouseMoved;
        return YES;
    case kCGEventLeftMouseDown: case kCGEventRightMouseDown: case kCGEventOtherMouseDown:
        *pressed = YES;
        break;
    case kCGEventLeftMouseUp: case kCGEventRightMouseUp: case kCGEventOtherMouseUp:
        break;
    default:
        return NO;
    }
    if (*type == kCGEventRightMouseDown || *type == kCGEventRightMouseUp)
        *code = 1;
    else if (*type == kCGEventOtherMouseDown || *type == kCGEventOtherMouseUp)
        *code = (uint32_t) CGEventGetIntegerValueField(event, kCGMouseEventButtonNumber);
    *type = kCGEventLeftMouseDown;
    return YES;
}

BOOL CGSWaylandInputTakePointerEcho(CGEventRef event, uint32_t milliseconds, CGEventRef *posted) {
    CGPoint location = CGEventGetLocation(event);
    CGEventType type;
    uint32_t code;
    BOOL pressed;
    if (!describe(event, &type, &code, &pressed)) {
        if (type != kCGEventScrollWheel)
            return NO;
        code = CGEventGetDoubleValueField(event, kCGScrollWheelEventFixedPtDeltaAxis1) == 0;
    }
    pthread_mutex_lock(&g_echoMutex);
    BOOL taken = takeExpected(findReturned(type, code, pressed, location, milliseconds), posted);
    pthread_mutex_unlock(&g_echoMutex);
    return taken;
}

BOOL CGSWaylandInputExpectsMotion(CGPoint location, uint32_t *milliseconds) {
    uint64_t present = now();
    pthread_mutex_lock(&g_echoMutex);
    unsigned index = findExpected(kCGEventMouseMoved, 0, NO, location, present - ECHO_NANOSECONDS, present);
    BOOL expects = index != g_endExpected && expectedAt(index)->posted != NULL;
    if (expects)
        *milliseconds = (uint32_t) (expectedAt(index)->time / 1000000);
    pthread_mutex_unlock(&g_echoMutex);
    return expects;
}

#pragma mark - Session

static void appendOption(DBusMessageIter *options, const char *key, int type, const void *value) {
    const char signature[2] = {(char) type, '\0'};
    DBusMessageIter entry, variant;
    dbus_message_iter_open_container(options, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, signature, &variant);
    dbus_message_iter_append_basic(&variant, type, value);
    dbus_message_iter_close_container(&entry, &variant);
    dbus_message_iter_close_container(options, &entry);
}

// The value of `wanted` in a vardict, with `iterator` at the dictionary.
static BOOL findValue(DBusMessageIter *iterator, const char *wanted, DBusMessageIter *value) {
    DBusMessageIter entries, entry;
    if (dbus_message_iter_get_arg_type(iterator) != DBUS_TYPE_ARRAY)
        return NO;
    dbus_message_iter_recurse(iterator, &entries);
    for (; dbus_message_iter_get_arg_type(&entries) == DBUS_TYPE_DICT_ENTRY; dbus_message_iter_next(&entries)) {
        const char *key;
        dbus_message_iter_recurse(&entries, &entry);
        if (dbus_message_iter_get_arg_type(&entry) != DBUS_TYPE_STRING)
            return NO;
        dbus_message_iter_get_basic(&entry, &key);
        if (strcmp(key, wanted) != 0)
            continue;
        dbus_message_iter_next(&entry);
        if (dbus_message_iter_get_arg_type(&entry) != DBUS_TYPE_VARIANT)
            return NO;
        dbus_message_iter_recurse(&entry, value);
        return YES;
    }
    return NO;
}

static void disconnect(DBusConnection *bus) {
    dbus_connection_close(bus);
    dbus_connection_unref(bus);
}

// Finds the portal and whether it takes input. Called with g_mutex held, before the session is asked for.
static void findPortal(void) {
    static BOOL tried;
    if (tried)
        return;
    tried = YES;

    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    DBusConnection *bus = CGSWaylandPortalConnect();
    [pool drain];
    if (bus == NULL)
        return;

    DBusMessage *call = dbus_message_new_method_call(PORTAL_NAME, PORTAL_PATH, DBUS_INTERFACE_PROPERTIES, "Get");
    const char *interface = REMOTE_DESKTOP_INTERFACE, *property = "AvailableDeviceTypes";
    DBusMessageIter arguments;
    dbus_message_iter_init_append(call, &arguments);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_STRING, &interface);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_STRING, &property);
    DBusMessage *reply = dbus_connection_send_with_reply_and_block(bus, call, CALL_TIMEOUT_MS, NULL);
    dbus_message_unref(call);
    if (reply != NULL) {
        DBusMessageIter iterator, value;
        if (dbus_message_iter_init(reply, &iterator) && dbus_message_iter_get_arg_type(&iterator) == DBUS_TYPE_VARIANT) {
            dbus_message_iter_recurse(&iterator, &value);
            if (dbus_message_iter_get_arg_type(&value) == DBUS_TYPE_UINT32) {
                dbus_uint32_t types;
                dbus_message_iter_get_basic(&value, &types);
                g_portalDevices = types & (DEVICE_KEYBOARD | DEVICE_POINTER);
                g_available = (types & DEVICE_KEYBOARD) != 0;
            }
        }
        if (g_available)
            g_owner = strdup(dbus_message_get_sender(reply));
        dbus_message_unref(reply);
    }
    if (!g_available) {
        disconnect(bus);
        return;
    }
    g_bus = bus;
    dbus_bus_add_match(bus, "type='signal',sender='" PORTAL_NAME "',interface='" REQUEST_INTERFACE "',member='Response'", NULL);
    dbus_bus_add_match(bus, "type='signal',sender='" PORTAL_NAME "',interface='" SESSION_INTERFACE "',member='Closed'", NULL);
    dbus_bus_add_match(bus, "type='signal',sender='" DBUS_SERVICE_DBUS "',interface='" DBUS_INTERFACE_DBUS
                       "',member='NameOwnerChanged',arg0='" PORTAL_NAME "'", NULL);
}

// Whether the message says that the session, or the portal that keeps it, is gone.
static BOOL endsSession(DBusMessage *message) {
    if (dbus_message_is_signal(message, DBUS_INTERFACE_DBUS, "NameOwnerChanged"))
        return dbus_message_has_sender(message, DBUS_SERVICE_DBUS);
    return g_session != NULL && dbus_message_is_signal(message, SESSION_INTERFACE, "Closed") &&
        dbus_message_has_sender(message, g_owner) && dbus_message_has_path(message, g_session);
}

// Makes a call whose answer comes as the Response signal of a request, and waits for that. Returns the signal when the
// answer is a success, with `results` at its dictionary, NULL otherwise.
static DBusMessage *request(DBusMessage *call, DBusMessageIter *arguments, const char *token, const char *sessionToken,
                            dbus_uint32_t types, BOOL multiple, int timeout, DBusMessageIter *results) {
    DBusMessageIter options;
    dbus_message_iter_open_container(arguments, DBUS_TYPE_ARRAY, "{sv}", &options);
    appendOption(&options, "handle_token", DBUS_TYPE_STRING, &token);
    if (sessionToken != NULL)
        appendOption(&options, "session_handle_token", DBUS_TYPE_STRING, &sessionToken);
    if (types != 0)
        appendOption(&options, "types", DBUS_TYPE_UINT32, &types);
    dbus_bool_t yes = TRUE;
    if (multiple)
        appendOption(&options, "multiple", DBUS_TYPE_BOOLEAN, &yes);
    dbus_message_iter_close_container(arguments, &options);

    DBusMessage *reply = dbus_connection_send_with_reply_and_block(g_bus, call, CALL_TIMEOUT_MS, NULL);
    dbus_message_unref(call);
    if (reply == NULL)
        return NULL;
    const char *handle;
    DBusMessageIter iterator;
    if (!dbus_message_iter_init(reply, &iterator) || dbus_message_iter_get_arg_type(&iterator) != DBUS_TYPE_OBJECT_PATH) {
        dbus_message_unref(reply);
        return NULL;
    }
    dbus_message_iter_get_basic(&iterator, &handle);

    DBusMessage *answer = NULL;
    BOOL ended = NO;
    uint64_t deadline = now() + timeout * 1000000ull;
    while (answer == NULL && !ended && now() < deadline && dbus_connection_read_write(g_bus, 200)) {
        DBusMessage *message;
        while (answer == NULL && !ended && (message = dbus_connection_pop_message(g_bus)) != NULL) {
            if (dbus_message_is_signal(message, REQUEST_INTERFACE, "Response") &&
                dbus_message_has_sender(message, g_owner) && dbus_message_has_path(message, handle)) {
                answer = message;
                break;
            }
            ended = endsSession(message);
            dbus_message_unref(message);
        }
    }
    dbus_message_unref(reply);

    dbus_uint32_t response = 1;
    if (answer != NULL && dbus_message_iter_init(answer, results) &&
        dbus_message_iter_get_arg_type(results) == DBUS_TYPE_UINT32) {
        dbus_message_iter_get_basic(results, &response);
        dbus_message_iter_next(results);
    }
    if (response != 0 && answer != NULL) {
        dbus_message_unref(answer);
        answer = NULL;
    }
    return answer;
}

static DBusMessage *portalCall(const char *interface, const char *method, DBusMessageIter *arguments) {
    DBusMessage *call = dbus_message_new_method_call(PORTAL_NAME, PORTAL_PATH, interface, method);
    dbus_message_iter_init_append(call, arguments);
    if (g_session != NULL)
        dbus_message_iter_append_basic(arguments, DBUS_TYPE_OBJECT_PATH, &g_session);
    return call;
}

// Two numbers in a structure, as sizes and positions are given.
static BOOL readPair(DBusMessageIter *properties, const char *key, CGFloat *first, CGFloat *second) {
    DBusMessageIter value, fields;
    if (!findValue(properties, key, &value) || dbus_message_iter_get_arg_type(&value) != DBUS_TYPE_STRUCT)
        return NO;
    CGFloat *numbers[2] = {first, second};
    dbus_message_iter_recurse(&value, &fields);
    for (int i = 0; i < 2; i++, dbus_message_iter_next(&fields)) {
        dbus_int32_t number;
        if (dbus_message_iter_get_arg_type(&fields) != DBUS_TYPE_INT32)
            return NO;
        dbus_message_iter_get_basic(&fields, &number);
        *numbers[i] = number;
    }
    return YES;
}

static void readStreams(DBusMessageIter *value) {
    DBusMessageIter entries, fields;
    if (dbus_message_iter_get_arg_type(value) != DBUS_TYPE_ARRAY)
        return;
    dbus_message_iter_recurse(value, &entries);
    for (; dbus_message_iter_get_arg_type(&entries) == DBUS_TYPE_STRUCT && g_streamCount < MAX_STREAMS;
            dbus_message_iter_next(&entries)) {
        Stream stream = {0};
        dbus_message_iter_recurse(&entries, &fields);
        if (dbus_message_iter_get_arg_type(&fields) != DBUS_TYPE_UINT32)
            return;
        dbus_message_iter_get_basic(&fields, &stream.node);
        dbus_message_iter_next(&fields);
        // Without a size there is no telling what it shows.
        if (!readPair(&fields, "size", &stream.rect.size.width, &stream.rect.size.height))
            continue;
        stream.placed = readPair(&fields, "position", &stream.rect.origin.x, &stream.rect.origin.y);
        g_streams[g_streamCount++] = stream;
    }
}

// CreateSession, SelectDevices, SelectSources and Start, which shows the dialog. Whether the user gave something.
static BOOL openSession(void) {
    DBusMessageIter arguments, results, value;
    DBusMessage *call, *answer;

    // A portal without the registry goes by the process instead.
    DBusMessage *registered = CGSWaylandPortalRegister(g_bus);
    if (registered != NULL)
        dbus_message_unref(registered);

    call = portalCall(REMOTE_DESKTOP_INTERFACE, "CreateSession", &arguments);
    answer = request(call, &arguments, "darling_input_create", "darling_input", 0, NO, CALL_TIMEOUT_MS, &results);
    if (answer == NULL)
        return NO;
    if (findValue(&results, "session_handle", &value) && (dbus_message_iter_get_arg_type(&value) == DBUS_TYPE_STRING ||
            dbus_message_iter_get_arg_type(&value) == DBUS_TYPE_OBJECT_PATH)) {
        const char *session;
        dbus_message_iter_get_basic(&value, &session);
        if (dbus_validate_path(session, NULL))
            g_session = strdup(session);
    }
    dbus_message_unref(answer);
    if (g_session == NULL)
        return NO;

    call = portalCall(REMOTE_DESKTOP_INTERFACE, "SelectDevices", &arguments);
    answer = request(call, &arguments, "darling_input_devices", NULL, g_portalDevices, NO, CALL_TIMEOUT_MS,
                     &results);
    if (answer == NULL)
        return NO;
    dbus_message_unref(answer);

    // Positions are given on the stream of a monitor. Where there are none, the keyboard can still be used.
    if (g_portalDevices & DEVICE_POINTER) {
        call = portalCall(SCREEN_CAST_INTERFACE, "SelectSources", &arguments);
        answer = request(call, &arguments, "darling_input_sources", NULL, SOURCE_MONITOR, g_severalStreams, CALL_TIMEOUT_MS,
                         &results);
        if (answer != NULL)
            dbus_message_unref(answer);
    }

    const char *parentWindow = "";
    call = portalCall(REMOTE_DESKTOP_INTERFACE, "Start", &arguments);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_STRING, &parentWindow);
    answer = request(call, &arguments, "darling_input_start", NULL, 0, NO, DIALOG_TIMEOUT_MS, &results);
    if (answer == NULL)
        return NO;
    if (findValue(&results, "devices", &value) && dbus_message_iter_get_arg_type(&value) == DBUS_TYPE_UINT32)
        dbus_message_iter_get_basic(&value, &g_devices);
    g_devices &= DEVICE_KEYBOARD | DEVICE_POINTER;
    if (findValue(&results, "streams", &value))
        readStreams(&value);
    dbus_message_unref(answer);
    return g_devices != 0;
}

// Called with g_mutex held. Closing the connection also ends the session, and a dialog that is still there.
static void endSession(void) {
    g_state = SessionEnded;
    memset(g_held, 0, sizeof(g_held));
    g_heldButtons = 0;
    if (g_bus != NULL)
        disconnect(g_bus);
    g_bus = NULL;
}

static BOOL giveKey(uint32_t key, BOOL pressed);
static BOOL giveButton(uint32_t button, BOOL pressed);

// The desktop would keep the keys and buttons down when the process ends.
static void releaseHeld(void) {
    lockPortal();
    for (uint32_t key = 0; key < 256 && g_state == SessionOpen; key++) {
        if (g_held[key / 8] & (1 << (key % 8)))
            giveKey(key, NO);
    }
    for (uint32_t button = 0; button < BUTTONS && g_state == SessionOpen; button++) {
        if (g_heldButtons & (1u << button))
            giveButton(button, NO);
    }
    pthread_mutex_unlock(&g_mutex);
}

// A plain thread: the PowerPC build of the backend has neither blocks nor libdispatch.
static void *askForSession(void *context) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    BOOL opened = openSession();
    [pool drain];

    lockPortal();
    if (opened) {
        __atomic_store_n(&g_state, SessionOpen, __ATOMIC_RELEASE);
        atexit(releaseHeld);
    } else {
        endSession();
    }
    pthread_mutex_unlock(&g_mutex);
    return NULL;
}

// The portal and the compositor may round the size of a display with a fractional scale differently.
static BOOL sameSize(CGSize a, CGSize b) {
    return fabs(a.width - b.width) <= 1 && fabs(a.height - b.height) <= 1;
}

// The display in the desktop's global space, in which the portal has its positions. CoreGraphics has the main display's
// corner at zero.
static CGRect desktopRect(CGSScreen *screen) {
    CGRect rect = {[screen desktopOrigin], [screen bounds].size};
    return rect;
}

// Called with g_mutex held.
static void askOnce(NSArray<CGSScreen *> *screens) {
    if (g_state != SessionNone)
        return;
    // A portal need not say where its streams are. Displays of one size can then not be told apart, but there may
    // be one stream for all of the desktop.
    g_severalStreams = YES;
    for (CGSScreen *one in screens) {
        for (CGSScreen *other in screens)
            g_severalStreams &= one == other || !sameSize([one bounds].size, [other bounds].size);
    }
    findPortal();
    pthread_t thread;
    if (g_available && pthread_create(&thread, NULL, askForSession, NULL) == 0) {
        pthread_detach(thread);
        g_state = SessionAsking;
    } else {
        endSession();
    }
}

// Reads what the portal has said since the last call. Called with g_mutex held and the session open.
static void checkSession(void) {
    BOOL ended = !dbus_connection_read_write(g_bus, 0);
    DBusMessage *message;
    while (!ended && (message = dbus_connection_pop_message(g_bus)) != NULL) {
        ended = endsSession(message);
        dbus_message_unref(message);
    }
    if (ended)
        endSession();
}

BOOL CGSWaylandInputAvailable(void) {
    lockPortal();
    if (g_state == SessionNone)
        findPortal();
    else if (g_state == SessionOpen)
        checkSession();
    BOOL available = g_available && g_state != SessionEnded;
    // What the user did give is still taken.
    if (g_state == SessionOpen && g_devices != g_portalDevices)
        available = NO;
    pthread_mutex_unlock(&g_mutex);
    return available;
}

void CGSWaylandInputRequest(NSArray<CGSScreen *> *screens) {
    lockPortal();
    askOnce(screens);
    pthread_mutex_unlock(&g_mutex);
}

#pragma mark - Events

// Starts a call for an input event, up to its options.
static DBusMessage *notifyCall(const char *method, DBusMessageIter *arguments, BOOL finish) {
    DBusMessageIter options;
    DBusMessage *call = portalCall(REMOTE_DESKTOP_INTERFACE, method, arguments);
    dbus_bool_t yes = TRUE;
    dbus_message_iter_open_container(arguments, DBUS_TYPE_ARRAY, "{sv}", &options);
    if (finish)
        appendOption(&options, "finish", DBUS_TYPE_BOOLEAN, &yes);
    dbus_message_iter_close_container(arguments, &options);
    return call;
}

// Waits for the reply: an error is how the portal says that it did not take the event. Called with g_mutex held.
static BOOL notify(DBusMessage *call) {
    DBusError error;
    dbus_error_init(&error);
    DBusMessage *reply = dbus_connection_send_with_reply_and_block(g_bus, call, EVENT_TIMEOUT_MS, &error);
    dbus_message_unref(call);
    if (reply == NULL) {
        // A portal that does not answer would hold up every event that follows.
        if (dbus_error_has_name(&error, DBUS_ERROR_NO_REPLY))
            endSession();
        dbus_error_free(&error);
        return NO;
    }
    dbus_message_unref(reply);
    return YES;
}

// With an input method, KWin hands it the keys and the program gets them when they come back, but modifiers and buttons
// go to the program at once. One that follows a key too closely overtakes it: a capital arrives as a small letter, and a
// click moves the focus away from text that is still to come. Nothing says when a key has arrived, so it is given time.
// The mutex stays locked, which keeps the order of what other threads post.
static void letLastKeyArrive(void) {
    uint64_t passed = now() - g_lastKeyDown;
    if (passed < KEY_NANOSECONDS)
        usleep((useconds_t) ((KEY_NANOSECONDS - passed) / 1000));
}

static BOOL giveCode(const char *method, dbus_int32_t code, BOOL pressed) {
    DBusMessageIter arguments;
    DBusMessage *call = notifyCall(method, &arguments, NO);
    dbus_uint32_t state = pressed;
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_INT32, &code);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_UINT32, &state);
    return notify(call);
}

static BOOL giveKey(uint32_t key, BOOL pressed) {
    if (!giveCode("NotifyKeyboardKeycode", (dbus_int32_t) key, pressed))
        return NO;
    if (pressed)
        g_held[key / 8] |= 1 << (key % 8);
    else
        g_held[key / 8] &= ~(1 << (key % 8));
    return YES;
}

static BOOL giveButton(uint32_t button, BOOL pressed) {
    if (!giveCode("NotifyPointerButton", (dbus_int32_t) (FIRST_BUTTON + button), pressed))
        return NO;
    if (pressed)
        g_heldButtons |= 1u << button;
    else
        g_heldButtons &= ~(1u << button);
    return YES;
}

static uint32_t keyForVirtualKey(int64_t virtualKey) {
    // The table has X keycodes, which are the evdev codes plus 8.
    uint8_t keycode = virtualKey >= 0 && virtualKey < 256 ? carbonToX11[virtualKey] : 0;
    return keycode > 8 ? keycode - 8 : 0;
}

static BOOL isModifier(uint32_t key) {
    static const CGKeyCode keys[] = {kVK_Shift,       kVK_RightShift, kVK_Control,      kVK_RightControl, kVK_Option,
                                     kVK_RightOption, kVK_Command,    kVK_RightCommand, kVK_CapsLock};
    for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
        if (key == keyForVirtualKey(keys[i]))
            return YES;
    }
    return NO;
}

static BOOL sendKey(uint32_t key, BOOL pressed, BOOL echo, CGEventRef posted) {
    if (g_state != SessionOpen)
        return NO;
    BOOL modifier = isModifier(key);
    if (modifier)
        letLastKeyArrive();
    // Before it is sent: it may be back before the reply is.
    if (echo)
        expectEcho(kCGEventKeyDown, key, pressed, CGPointZero, posted);
    if (giveKey(key, pressed)) {
        if (pressed && !modifier)
            g_lastKeyDown = now();
        return YES;
    }
    if (echo)
        forgetEcho(kCGEventKeyDown, key);
    return NO;
}

static BOOL isHeld(CGKeyCode virtualKey) {
    uint32_t key = keyForVirtualKey(virtualKey);
    return (g_held[key / 8] & (1 << (key % 8))) != 0;
}

static const struct {
    CGEventFlags flag;
    CGKeyCode left, right;
} modifiers[] = {
    {kCGEventFlagMaskShift, kVK_Shift, kVK_RightShift},
    {kCGEventFlagMaskControl, kVK_Control, kVK_RightControl},
    {kCGEventFlagMaskAlternate, kVK_Option, kVK_RightOption},
    {kCGEventFlagMaskCommand, kVK_Command, kVK_RightCommand},
};

// The modifiers the flags ask for go down around the event, unless they were posted before it. `pressed` gets the keys.
// Returns how many, or less than zero when one was not taken.
static int pressModifiers(CGEventFlags flags, uint32_t *pressed, BOOL echo) {
    int count = 0;
    for (int i = 0; i < 4; i++) {
        if (!(flags & modifiers[i].flag) || isHeld(modifiers[i].left) || isHeld(modifiers[i].right))
            continue;
        uint32_t modifier = keyForVirtualKey(modifiers[i].left);
        if (!sendKey(modifier, YES, echo, NULL)) {
            while (count > 0)
                sendKey(pressed[--count], NO, echo, NULL);
            return -1;
        }
        pressed[count++] = modifier;
    }
    return count;
}

static void releaseModifiers(const uint32_t *pressed, int count, BOOL echo) {
    while (count > 0)
        sendKey(pressed[--count], NO, echo, NULL);
}

// Called with g_mutex held and the session open.
static BOOL postKey(CGEventRef event, uint32_t key, BOOL echo) {
    CGKeyCode virtualKey = (CGKeyCode) CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
    CGEventType type = CGEventGetType(event);
    CGEventFlags flags = CGEventGetFlags(event);

    // The key toggles: the flag says on or off, the desktop is given one stroke.
    if (virtualKey == kVK_CapsLock) {
        if (type == kCGEventKeyUp)
            return YES;
        return sendKey(key, YES, echo, event) && sendKey(key, NO, echo, NULL);
    }
    for (int i = 0; i < 4; i++) {
        if (virtualKey == modifiers[i].left || virtualKey == modifiers[i].right)
            return sendKey(key, type == kCGEventFlagsChanged ? (flags & modifiers[i].flag) != 0 : type == kCGEventKeyDown,
                           echo, event);
    }
    if (type == kCGEventFlagsChanged)
        return NO;

    uint32_t pressed[4];
    int count = pressModifiers(flags, pressed, echo);
    BOOL sent = count >= 0 && sendKey(key, type == kCGEventKeyDown, echo, event);
    releaseModifiers(pressed, count, echo);
    return sent;
}

// The keysym that types a character.
static uint32_t keysymOfCharacter(uint32_t character) {
    if (character == '\r' || character == '\n')
        return XKB_KEY_Return;
    if (character == '\t')
        return XKB_KEY_Tab;
    if (character == 8 || character == 0x7f)
        return XKB_KEY_BackSpace;
    if (character == 0x1b)
        return XKB_KEY_Escape;
    return character < 0x100 ? character : 0x01000000 | character;
}

// Whether the desktop may have to press a modifier to type a character. The user's layout is not known here: it is no for
// what layouts have without one.
static BOOL mayNeedModifier(uint32_t character) {
    return character > ' ' && character != 0x7f && !(character >= 'a' && character <= 'z');
}

// Whether the event has characters that its key does not type with its flags.
static BOOL hasOwnString(CGEventRef event) {
    UniChar set[4], typed[4];
    if (!_CGSEventHasSetString(event))
        return NO;
    CGKeyCode code = (CGKeyCode) CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
    CGEventRef key = CGEventCreateKeyboardEvent(NULL, code, true);
    CGEventSetFlags(key, CGEventGetFlags(event));
    size_t length = _CGEventGetKeyCharacters(key, false, typed, 4);
    CFRelease(key);
    UniCharCount count = 0;
    CGEventKeyboardGetUnicodeString(event, 0, &count, NULL);
    if (count != length || count > 4)
        return YES;
    CGEventKeyboardGetUnicodeString(event, 4, &count, set);
    return memcmp(set, typed, count * sizeof(UniChar)) != 0;
}

// Each character is pressed and released when the key down is posted: the desktop would repeat a key left down, and a
// key up need not be posted for a string. Called with g_mutex held and the session open.
static BOOL postString(CGEventRef event, BOOL echo) {
    // With no window of ours there, nobody waits for the key up.
    if (CGEventGetType(event) == kCGEventKeyUp)
        return !echo || joinRelease(event);

    UniCharCount length = 0;
    CGEventKeyboardGetUnicodeString(event, 0, &length, NULL);
    UniChar *string = malloc(length * sizeof(UniChar));
    CGEventKeyboardGetUnicodeString(event, length, &length, string);
    CGEventRef posted = event;
    for (UniCharCount i = 0; i < length && g_state == SessionOpen; i++) {
        uint32_t character = string[i];
        if (character >= 0xD800 && character < 0xDC00 && i + 1 < length && string[i + 1] >= 0xDC00 &&
            string[i + 1] < 0xE000)
            character = 0x10000 + ((character - 0xD800) << 10) + (string[++i] - 0xDC00);
        uint32_t keysym = keysymOfCharacter(character);
        BOOL modified = mayNeedModifier(character);
        if (modified)
            letLastKeyArrive();
        // Both before the first: the key may be back before the reply is.
        if (echo) {
            expectEcho(kCGEventKeyDown, keysym | IS_KEYSYM, YES, CGPointZero, posted);
            expectEcho(kCGEventKeyDown, keysym | IS_KEYSYM, NO, CGPointZero, NULL);
        }
        if (giveCode("NotifyKeyboardKeysym", (dbus_int32_t) keysym, YES)) {
            posted = NULL;
            g_lastKeyDown = now();
            if (modified)
                letLastKeyArrive();
            if (g_state == SessionOpen)
                giveCode("NotifyKeyboardKeysym", (dbus_int32_t) keysym, NO);
        } else if (echo) {
            forgetEcho(kCGEventKeyDown, keysym | IS_KEYSYM);
            forgetEcho(kCGEventKeyDown, keysym | IS_KEYSYM);
        }
    }
    free(string);
    return posted == NULL;
}

// The stream that shows the place of a desktop point, and where on it. A stream without a position is found by its
// size: that of one display only, or of all of them together. NO when it is not certain which one it is.
static BOOL findStream(CGPoint point, NSArray<CGSScreen *> *screens, Stream *stream, CGPoint *local) {
    for (int i = 0; i < g_streamCount; i++) {
        *stream = g_streams[i];
        if (stream->placed && CGRectContainsPoint(stream->rect, point)) {
            *local = CGPointMake(point.x - stream->rect.origin.x, point.y - stream->rect.origin.y);
            return YES;
        }
    }

    CGRect all = CGRectNull, under = CGRectNull;
    for (CGSScreen *screen in screens) {
        CGRect rect = desktopRect(screen);
        all = CGRectUnion(all, rect);
        if (CGRectContainsPoint(rect, point))
            under = rect;
    }
    if (CGRectIsNull(under))
        return NO;
    int alike = 0;
    for (CGSScreen *screen in screens)
        alike += sameSize([screen bounds].size, under.size) && !CGRectEqualToRect(desktopRect(screen), under);
    CGRect candidates[2] = {all, under};
    for (int i = 0; i < (alike == 0 ? 2 : 1); i++) {
        int found = 0;
        for (int j = 0; j < g_streamCount; j++) {
            if (!g_streams[j].placed && sameSize(g_streams[j].rect.size, candidates[i].size)) {
                *stream = g_streams[j];
                found++;
            }
        }
        if (found == 1) {
            *local = CGPointMake(point.x - candidates[i].origin.x, point.y - candidates[i].origin.y);
            return YES;
        }
    }
    return NO;
}

// Moves the pointer to where the event is, for the event itself or with a NULL `posted` on the way to a click. It may
// come back or not: a program does not learn whether one of its windows is there.
static BOOL sendMotion(CGPoint location, NSArray<CGSScreen *> *screens, CGEventRef posted) {
    CGSScreen *main = [screens firstObject];
    CGPoint point = location, local;
    Stream stream;
    point.x += [main desktopOrigin].x - [main bounds].origin.x;
    point.y += [main desktopOrigin].y - [main bounds].origin.y;
    if (main == nil || !findStream(point, screens, &stream, &local))
        return NO;

    DBusMessageIter arguments;
    DBusMessage *call = notifyCall("NotifyPointerMotionAbsolute", &arguments, NO);
    double x = local.x, y = local.y;
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_UINT32, &stream.node);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_DOUBLE, &x);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_DOUBLE, &y);
    uint64_t time = now();
    expectEcho(kCGEventMouseMoved, 0, NO, location, posted);
    if (notify(call)) {
        pthread_mutex_lock(&g_echoMutex);
        g_lastMotion = location;
        g_lastMotionTime = time;
        pthread_mutex_unlock(&g_echoMutex);
        return YES;
    }
    forgetEcho(kCGEventMouseMoved, 0);
    return NO;
}

// Called with g_mutex held and the session open.
static BOOL postMouse(CGEventRef event, NSArray<CGSScreen *> *screens, BOOL echo) {
    CGPoint location = CGEventGetLocation(event);
    CGEventType type;
    uint32_t button;
    BOOL down;
    if (!describe(event, &type, &button, &down) || button >= BUTTONS)
        return NO;
    if (type == kCGEventMouseMoved)
        return sendMotion(location, screens, event);

    // A click is made where the event says, or not at all.
    if (!sendMotion(location, screens, NULL))
        return NO;
    uint32_t pressed[4];
    int count = pressModifiers(CGEventGetFlags(event), pressed, echo);
    BOOL sent = NO;
    if (count >= 0 && g_state == SessionOpen) {
        if (down)
            letLastKeyArrive();
        expectEcho(type, button, down, location, event);
        sent = giveButton(button, down);
        if (!sent)
            forgetEcho(type, button);
    }
    releaseModifiers(pressed, count, echo);
    return sent;
}

// One step of a wheel, or a movement in points, on one axis (0 vertical, 1 horizontal). The portal counts down and to
// the right, a scroll event up and to the left.
static BOOL sendScroll(dbus_uint32_t axis, BOOL continuous, double delta, BOOL finish, CGPoint location,
                       CGEventRef posted) {
    DBusMessageIter arguments;
    DBusMessage *call = notifyCall(continuous ? "NotifyPointerAxis" : "NotifyPointerAxisDiscrete", &arguments, finish);
    if (continuous) {
        double x = axis == 1 ? -delta : 0, y = axis == 0 ? -delta : 0;
        dbus_message_iter_append_basic(&arguments, DBUS_TYPE_DOUBLE, &x);
        dbus_message_iter_append_basic(&arguments, DBUS_TYPE_DOUBLE, &y);
    } else {
        dbus_int32_t steps = delta > 0 ? -1 : 1;
        dbus_message_iter_append_basic(&arguments, DBUS_TYPE_UINT32, &axis);
        dbus_message_iter_append_basic(&arguments, DBUS_TYPE_INT32, &steps);
    }
    expectEcho(kCGEventScrollWheel, axis, NO, location, posted);
    if (notify(call))
        return YES;
    forgetEcho(kCGEventScrollWheel, axis);
    return NO;
}

// Scrolls what is under the pointer. The first of the steps that make up the event comes back as the event. Called with
// g_mutex held and the session open.
static BOOL postScroll(CGEventRef event) {
    BOOL continuous = CGEventGetIntegerValueField(event, kCGScrollWheelEventIsContinuous) != 0;
    int64_t phase = CGEventGetIntegerValueField(event, kCGScrollWheelEventScrollPhase);
    BOOL finish = continuous && (phase == kCGScrollPhaseEnded || phase == kCGScrollPhaseCancelled);
    CGPoint location = CGEventGetLocation(event);
    CGEventRef posted = event;

    for (dbus_uint32_t axis = 0; axis < 2; axis++) {
        int64_t delta = CGEventGetIntegerValueField(event, continuous
                ? (axis == 0 ? kCGScrollWheelEventPointDeltaAxis1 : kCGScrollWheelEventPointDeltaAxis2)
                : (axis == 0 ? kCGScrollWheelEventDeltaAxis1 : kCGScrollWheelEventDeltaAxis2));
        int64_t count = continuous ? delta != 0 : MIN(llabs(delta), 100);
        for (int64_t i = 0; i < count && g_state == SessionOpen; i++) {
            if (sendScroll(axis, continuous, delta, finish, location, posted))
                posted = NULL;
        }
    }
    if (finish && posted != NULL && g_state == SessionOpen)
        return sendScroll(0, YES, 0, YES, location, NULL);
    return posted == NULL;
}

BOOL CGSWaylandInputHasPointer(void) {
    return __atomic_load_n(&g_state, __ATOMIC_ACQUIRE) == SessionOpen && (g_devices & DEVICE_POINTER);
}

BOOL CGSWaylandInputMovePointer(CGPoint location, NSArray<CGSScreen *> *screens, const uint32_t *newest, uint32_t number) {
    lockPortal();
    if (__atomic_load_n(newest, __ATOMIC_SEQ_CST) != number) {
        pthread_mutex_unlock(&g_mutex);
        return YES;
    }
    if (g_state == SessionOpen)
        checkSession();
    BOOL moved = g_state == SessionOpen && (g_devices & DEVICE_POINTER) && sendMotion(location, screens, NULL);
    pthread_mutex_unlock(&g_mutex);
    return moved;
}

BOOL CGSWaylandInputGetLastMotion(CGPoint *location, uint64_t *time) {
    pthread_mutex_lock(&g_echoMutex);
    *location = g_lastMotion;
    *time = g_lastMotionTime;
    pthread_mutex_unlock(&g_echoMutex);
    return *time != 0;
}

BOOL CGSWaylandInputPost(CGEventRef event, NSArray<CGSScreen *> *screens, BOOL echo) {
    CGEventType type = CGEventGetType(event), mouseType;
    uint32_t key = 0, button;
    BOOL down, keyboard = NO, string = NO;
    if (type == kCGEventKeyDown || type == kCGEventKeyUp || type == kCGEventFlagsChanged) {
        keyboard = YES;
        string = type != kCGEventFlagsChanged && hasOwnString(event);
        key = keyForVirtualKey(CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode));
        if (key == 0 && !string)
            return NO;
    } else if (type != kCGEventScrollWheel && !describe(event, &mouseType, &button, &down)) {
        return NO;
    }

    BOOL sent = NO;
    lockPortal();
    askOnce(screens);
    if (g_state == SessionOpen)
        checkSession();
    if (g_state == SessionOpen && (g_devices & (keyboard ? DEVICE_KEYBOARD : DEVICE_POINTER)))
        sent = string ? postString(event, echo)
             : keyboard ? postKey(event, key, echo)
             : type != kCGEventScrollWheel ? postMouse(event, screens, echo)
             : (!_CGSEventHasGivenLocation(event) || sendMotion(CGEventGetLocation(event), screens, NULL)) && postScroll(event);
    pthread_mutex_unlock(&g_mutex);
    return sent;
}
