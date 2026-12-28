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
// https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Request.html
// https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Session.html

#import "CGSWaylandInput.h"
#import "../X11.backend/CarbonKeys.h"
#import "CGSWaylandPortal.h"
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSString.h>

#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define PORTAL_NAME "org.freedesktop.portal.Desktop"
#define PORTAL_PATH "/org/freedesktop/portal/desktop"
#define REMOTE_DESKTOP_INTERFACE "org.freedesktop.portal.RemoteDesktop"
#define REQUEST_INTERFACE "org.freedesktop.portal.Request"
#define SESSION_INTERFACE "org.freedesktop.portal.Session"

#define DEVICE_KEYBOARD 1u

// How long an answer that needs no user, the user's answer, and the reply to one event may take.
#define CALL_TIMEOUT_MS 5000
#define DIALOG_TIMEOUT_MS 120000
#define EVENT_TIMEOUT_MS 1500
// A key that the desktop kept for itself never comes back. After this time, a key is not taken for its return.
#define ECHO_NANOSECONDS 5000000000ull

// A key the desktop was given that is to come back to a window of this process.
typedef struct Expected {
    struct Expected *next;
    uint32_t key;
    BOOL pressed;
    uint64_t time;
    CGEventRef posted; // retained, NULL for a key pressed for its modifier
} Expected;

typedef enum {
    SessionNone,
    SessionAsking, // the thread that opens the session owns g_bus
    SessionOpen,
    SessionEnded, // refused, not answered, closed, or no portal
} SessionState;

static pthread_mutex_t g_mutex = PTHREAD_MUTEX_INITIALIZER;
static SessionState g_state;
static BOOL g_available; // the portal has been found to take keys
static DBusConnection *g_bus;
static char *g_owner, *g_session;
static uint8_t g_held[32]; // evdev codes that are down in the session

// Its own mutex: the thread that reads from the compositor must not wait for the portal.
static pthread_mutex_t g_echoMutex = PTHREAD_MUTEX_INITIALIZER;
static Expected *g_expected; // oldest first

static uint64_t now(void) {
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    return (uint64_t) time.tv_sec * 1000000000ull + time.tv_nsec;
}

#pragma mark - Echoes

static void freeExpectedUpTo(Expected *last) {
    Expected *expected;
    do {
        expected = g_expected;
        g_expected = expected->next;
        if (expected->posted != NULL)
            CFRelease(expected->posted);
        free(expected);
    } while (expected != last && g_expected != NULL);
}

static void expectEcho(uint32_t key, BOOL pressed, CGEventRef posted) {
    Expected *expected = malloc(sizeof(Expected)), **end = &g_expected;
    *expected = (Expected){NULL, key, pressed, now(), posted != NULL ? (CGEventRef) CFRetain(posted) : NULL};
    pthread_mutex_lock(&g_echoMutex);
    while (*end != NULL)
        end = &(*end)->next;
    *end = expected;
    pthread_mutex_unlock(&g_echoMutex);
}

// The keys come back in the order they were given: one that is here means that those before it do not come any more.
BOOL CGSWaylandInputTakeEcho(uint32_t key, BOOL pressed, CGEventRef *posted) {
    pthread_mutex_lock(&g_echoMutex);
    uint64_t oldest = now() - ECHO_NANOSECONDS;
    Expected *found = g_expected;
    while (found != NULL && (found->key != key || found->pressed != pressed || found->time < oldest))
        found = found->next;
    if (found != NULL) {
        *posted = found->posted;
        found->posted = NULL;
        freeExpectedUpTo(found);
    }
    pthread_mutex_unlock(&g_echoMutex);
    return found != NULL;
}

void CGSWaylandInputForgetEchoes(void) {
    pthread_mutex_lock(&g_echoMutex);
    if (g_expected != NULL)
        freeExpectedUpTo(NULL);
    pthread_mutex_unlock(&g_echoMutex);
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

// Finds the portal and whether it takes keys. Called with g_mutex held, before the session is asked for.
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
                            dbus_uint32_t types, int timeout, DBusMessageIter *results) {
    DBusMessageIter options;
    dbus_message_iter_open_container(arguments, DBUS_TYPE_ARRAY, "{sv}", &options);
    appendOption(&options, "handle_token", DBUS_TYPE_STRING, &token);
    if (sessionToken != NULL)
        appendOption(&options, "session_handle_token", DBUS_TYPE_STRING, &sessionToken);
    if (types != 0)
        appendOption(&options, "types", DBUS_TYPE_UINT32, &types);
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

static DBusMessage *remoteDesktopCall(const char *method, DBusMessageIter *arguments) {
    DBusMessage *call = dbus_message_new_method_call(PORTAL_NAME, PORTAL_PATH, REMOTE_DESKTOP_INTERFACE, method);
    dbus_message_iter_init_append(call, arguments);
    if (g_session != NULL)
        dbus_message_iter_append_basic(arguments, DBUS_TYPE_OBJECT_PATH, &g_session);
    return call;
}

// CreateSession, SelectDevices and Start, which shows the dialog. Whether the user gave the keyboard.
static BOOL openSession(void) {
    DBusMessageIter arguments, results, value;
    DBusMessage *call, *answer;

    // A portal without the registry goes by the process instead.
    DBusMessage *registered = CGSWaylandPortalRegister(g_bus);
    if (registered != NULL)
        dbus_message_unref(registered);

    call = remoteDesktopCall("CreateSession", &arguments);
    answer = request(call, &arguments, "darling_input_create", "darling_input", 0, CALL_TIMEOUT_MS, &results);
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

    call = remoteDesktopCall("SelectDevices", &arguments);
    answer = request(call, &arguments, "darling_input_devices", NULL, DEVICE_KEYBOARD, CALL_TIMEOUT_MS, &results);
    if (answer == NULL)
        return NO;
    dbus_message_unref(answer);

    const char *parentWindow = "";
    call = remoteDesktopCall("Start", &arguments);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_STRING, &parentWindow);
    answer = request(call, &arguments, "darling_input_start", NULL, 0, DIALOG_TIMEOUT_MS, &results);
    if (answer == NULL)
        return NO;
    dbus_uint32_t devices = 0;
    if (findValue(&results, "devices", &value) && dbus_message_iter_get_arg_type(&value) == DBUS_TYPE_UINT32)
        dbus_message_iter_get_basic(&value, &devices);
    dbus_message_unref(answer);
    return (devices & DEVICE_KEYBOARD) != 0;
}

// Called with g_mutex held. Closing the connection also ends the session, and a dialog that is still there.
static void endSession(void) {
    g_state = SessionEnded;
    memset(g_held, 0, sizeof(g_held));
    if (g_bus != NULL)
        disconnect(g_bus);
    g_bus = NULL;
}

static BOOL giveKey(uint32_t key, BOOL pressed);

// The desktop would keep the keys down when the process ends.
static void releaseKeys(void) {
    pthread_mutex_lock(&g_mutex);
    for (uint32_t key = 0; key < 256 && g_state == SessionOpen; key++) {
        if (g_held[key / 8] & (1 << (key % 8)))
            giveKey(key, NO);
    }
    pthread_mutex_unlock(&g_mutex);
}

// A plain thread: the PowerPC build of the backend has neither blocks nor libdispatch.
static void *askForSession(void *context) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    BOOL opened = openSession();
    [pool drain];

    pthread_mutex_lock(&g_mutex);
    if (opened) {
        g_state = SessionOpen;
        atexit(releaseKeys);
    } else {
        endSession();
    }
    pthread_mutex_unlock(&g_mutex);
    return NULL;
}

// Called with g_mutex held.
static void askOnce(void) {
    if (g_state != SessionNone)
        return;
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
    pthread_mutex_lock(&g_mutex);
    if (g_state == SessionNone)
        findPortal();
    else if (g_state == SessionOpen)
        checkSession();
    BOOL available = g_available && g_state != SessionEnded;
    pthread_mutex_unlock(&g_mutex);
    return available;
}

void CGSWaylandInputRequest(void) {
    pthread_mutex_lock(&g_mutex);
    askOnce();
    pthread_mutex_unlock(&g_mutex);
}

#pragma mark - Events

// Waits for the reply: an error is how the portal says that it did not take the key. Called with g_mutex held.
static BOOL giveKey(uint32_t key, BOOL pressed) {
    DBusMessageIter arguments, options;
    DBusMessage *call = remoteDesktopCall("NotifyKeyboardKeycode", &arguments);
    dbus_int32_t code = (dbus_int32_t) key;
    dbus_uint32_t state = pressed;
    dbus_message_iter_open_container(&arguments, DBUS_TYPE_ARRAY, "{sv}", &options);
    dbus_message_iter_close_container(&arguments, &options);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_INT32, &code);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_UINT32, &state);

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
    if (pressed)
        g_held[key / 8] |= 1 << (key % 8);
    else
        g_held[key / 8] &= ~(1 << (key % 8));
    return YES;
}

// Takes back what was expected for something that then was not taken. Events are given one at a time, so it is the last,
// unless it is back already.
static void forgetEcho(uint32_t key, BOOL pressed) {
    pthread_mutex_lock(&g_echoMutex);
    Expected **last = &g_expected;
    while (*last != NULL && (*last)->next != NULL)
        last = &(*last)->next;
    if (*last != NULL && (*last)->key == key && (*last)->pressed == pressed) {
        if ((*last)->posted != NULL)
            CFRelease((*last)->posted);
        free(*last);
        *last = NULL;
    }
    pthread_mutex_unlock(&g_echoMutex);
}

static BOOL sendKey(uint32_t key, BOOL pressed, BOOL echo, CGEventRef posted) {
    if (g_state != SessionOpen)
        return NO;
    // Before it is sent: it may be back before the reply is.
    if (echo)
        expectEcho(key, pressed, posted);
    if (giveKey(key, pressed))
        return YES;
    if (echo)
        forgetEcho(key, pressed);
    return NO;
}

static uint32_t keyForVirtualKey(int64_t virtualKey) {
    // The table has X keycodes, which are the evdev codes plus 8.
    uint8_t keycode = virtualKey >= 0 && virtualKey < 256 ? carbonToX11[virtualKey] : 0;
    return keycode > 8 ? keycode - 8 : 0;
}

static BOOL isHeld(CGKeyCode virtualKey) {
    uint32_t key = keyForVirtualKey(virtualKey);
    return (g_held[key / 8] & (1 << (key % 8))) != 0;
}

// Called with g_mutex held and the session open.
static BOOL postKey(CGEventRef event, uint32_t key, BOOL echo) {
    static const struct {
        CGEventFlags flag;
        CGKeyCode left, right;
    } modifiers[] = {
        {kCGEventFlagMaskShift, kVK_Shift, kVK_RightShift},
        {kCGEventFlagMaskControl, kVK_Control, kVK_RightControl},
        {kCGEventFlagMaskAlternate, kVK_Option, kVK_RightOption},
        {kCGEventFlagMaskCommand, kVK_Command, kVK_RightCommand},
    };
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

    // The modifiers the flags ask for go down around the key, unless they were posted before it.
    uint32_t pressed[4];
    int count = 0;
    BOOL sent = YES;
    for (int i = 0; i < 4 && sent; i++) {
        if (!(flags & modifiers[i].flag) || isHeld(modifiers[i].left) || isHeld(modifiers[i].right))
            continue;
        uint32_t modifier = keyForVirtualKey(modifiers[i].left);
        sent = sendKey(modifier, YES, echo, NULL);
        if (sent)
            pressed[count++] = modifier;
    }
    sent = sent && sendKey(key, type == kCGEventKeyDown, echo, event);
    while (count > 0)
        sendKey(pressed[--count], NO, echo, NULL);
    return sent;
}

BOOL CGSWaylandInputPost(CGEventRef event, BOOL echo) {
    CGEventType type = CGEventGetType(event);
    if (type != kCGEventKeyDown && type != kCGEventKeyUp && type != kCGEventFlagsChanged)
        return NO;
    uint32_t key = keyForVirtualKey(CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode));
    // The key alone would type something else than the characters that were set.
    if (key == 0 || _CGSEventHasSetString(event))
        return NO;

    BOOL sent = NO;
    pthread_mutex_lock(&g_mutex);
    askOnce();
    if (g_state == SessionOpen)
        checkSession();
    if (g_state == SessionOpen)
        sent = postKey(event, key, echo);
    pthread_mutex_unlock(&g_mutex);
    return sent;
}
