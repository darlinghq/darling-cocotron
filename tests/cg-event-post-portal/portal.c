// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// A stand-in for the desktop's RemoteDesktop portal. It logs every call, and types the keys it is given into the
// compositor in $WAYLAND_DISPLAY with a virtual keyboard. Usage: portal <log> <mode>
//   allow     the user allows it
//   deny      the user refuses
//   silent    the user never answers
//   pointer   there is only a pointer to be had
//   nokeys    the user gives no keyboard
//   closes    the user allows it, and ends the session at the first key, which is refused
//   picky     as allow, but the key S is not taken
//   leaves    the portal is gone at the first key
#define _GNU_SOURCE
#include <dbus/dbus.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>

#include "virtual-keyboard-client.h"

#define NAME "org.freedesktop.portal.Desktop"
#define PATH "/org/freedesktop/portal/desktop"

static FILE *log_file;
static const char *mode;
static char session[256];
static struct wl_display *display;
static struct wl_seat *seat;
static struct zwp_virtual_keyboard_manager_v1 *manager;
static struct zwp_virtual_keyboard_v1 *keyboard;

static void say(const char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    vfprintf(log_file, format, arguments);
    va_end(arguments);
    fputc('\n', log_file);
    fflush(log_file);
}

static void global(void *data, struct wl_registry *registry, uint32_t id, const char *name, uint32_t version) {
    if (!strcmp(name, "wl_seat"))
        seat = wl_registry_bind(registry, id, &wl_seat_interface, 1);
    else if (!strcmp(name, "zwp_virtual_keyboard_manager_v1"))
        manager = wl_registry_bind(registry, id, &zwp_virtual_keyboard_manager_v1_interface, 1);
}

static void removed(void *data, struct wl_registry *registry, uint32_t id) {}
static const struct wl_registry_listener listener = {global, removed};

static void openKeyboard(void) {
    display = wl_display_connect(NULL);
    if (display == NULL)
        exit(2);
    wl_registry_add_listener(wl_display_get_registry(display), &listener, NULL);
    wl_display_roundtrip(display);
    if (seat == NULL || manager == NULL)
        exit(2);
    struct xkb_rule_names names = {.layout = "us"};
    struct xkb_keymap *keymap = xkb_keymap_new_from_names(xkb_context_new(XKB_CONTEXT_NO_FLAGS), &names,
                                                          XKB_KEYMAP_COMPILE_NO_FLAGS);
    char *text = xkb_keymap_get_as_string(keymap, XKB_KEYMAP_FORMAT_TEXT_V1);
    size_t size = strlen(text) + 1;
    int fd = memfd_create("keymap", MFD_CLOEXEC);
    if (write(fd, text, size) != (ssize_t) size)
        exit(2);
    keyboard = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(manager, seat);
    zwp_virtual_keyboard_v1_keymap(keyboard, WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1, fd, size);
    wl_display_roundtrip(display);
}

static void type(int code, unsigned state) {
    static uint32_t depressed;
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    zwp_virtual_keyboard_v1_key(keyboard, now.tv_sec * 1000 + now.tv_nsec / 1000000, code, state);
    // The client of the protocol tells the modifiers: bits of the "us" keymap.
    uint32_t bit = code == 42 ? 1 : code == 29 ? 4 : code == 56 ? 8 : code == 125 ? 64 : 0;
    if (bit != 0) {
        depressed = state ? depressed | bit : depressed & ~bit;
        zwp_virtual_keyboard_v1_modifiers(keyboard, depressed, 0, 0, 0);
    }
    wl_display_roundtrip(display);
}

static void appendValue(DBusMessageIter *options, const char *key, int kind, const void *value) {
    const char signature[] = {(char) kind, 0};
    DBusMessageIter entry, variant;
    dbus_message_iter_open_container(options, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, signature, &variant);
    dbus_message_iter_append_basic(&variant, kind, value);
    dbus_message_iter_close_container(&entry, &variant);
    dbus_message_iter_close_container(options, &entry);
}

// Logs the options of a call and copies the tokens.
static void readOptions(DBusMessage *message, char *token, char *session_token) {
    DBusMessageIter iterator, entries, entry, variant;
    dbus_message_iter_init(message, &iterator);
    while (dbus_message_iter_get_arg_type(&iterator) != DBUS_TYPE_ARRAY)
        dbus_message_iter_next(&iterator);
    dbus_message_iter_recurse(&iterator, &entries);
    for (; dbus_message_iter_get_arg_type(&entries) == DBUS_TYPE_DICT_ENTRY; dbus_message_iter_next(&entries)) {
        const char *key, *text;
        dbus_message_iter_recurse(&entries, &entry);
        dbus_message_iter_get_basic(&entry, &key);
        dbus_message_iter_next(&entry);
        dbus_message_iter_recurse(&entry, &variant);
        if (dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_STRING) {
            dbus_message_iter_get_basic(&variant, &text);
            if (!strcmp(key, "handle_token"))
                snprintf(token, 64, "%s", text);
            else if (!strcmp(key, "session_handle_token"))
                snprintf(session_token, 64, "%s", text);
        } else if (dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_UINT32) {
            dbus_uint32_t number;
            dbus_message_iter_get_basic(&variant, &number);
            say("OPTION %s %u", key, number);
        }
    }
}

static DBusHandlerResult answer(DBusConnection *bus, DBusMessage *message, void *data) {
    const char *member = dbus_message_get_member(message), *interface = dbus_message_get_interface(message);
    DBusMessage *reply = dbus_message_new_method_return(message);
    DBusMessageIter iterator, variant;

    if (interface == NULL || dbus_message_get_type(message) != DBUS_MESSAGE_TYPE_METHOD_CALL)
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    if (!strcmp(interface, DBUS_INTERFACE_PROPERTIES)) {
        dbus_uint32_t types = strcmp(mode, "pointer") ? 3 : 2;
        say("Get");
        dbus_message_iter_init_append(reply, &iterator);
        dbus_message_iter_open_container(&iterator, DBUS_TYPE_VARIANT, "u", &variant);
        dbus_message_iter_append_basic(&variant, DBUS_TYPE_UINT32, &types);
        dbus_message_iter_close_container(&iterator, &variant);
        dbus_connection_send(bus, reply, NULL);
    } else if (!strcmp(member, "NotifyKeyboardKeycode")) {
        DBusMessageIter arguments;
        dbus_int32_t code;
        dbus_uint32_t state;
        dbus_message_iter_init(message, &arguments);
        dbus_message_iter_next(&arguments);
        dbus_message_iter_next(&arguments);
        dbus_message_iter_get_basic(&arguments, &code);
        dbus_message_iter_next(&arguments);
        dbus_message_iter_get_basic(&arguments, &state);
        say("KEY %d %u", code, state);
        if (!strcmp(mode, "leaves"))
            exit(0);
        if (!strcmp(mode, "picky") && code == 31) {
            dbus_connection_send(bus, dbus_message_new_error(message, DBUS_ERROR_FAILED, "Not this one"), NULL);
            return DBUS_HANDLER_RESULT_HANDLED;
        }
        if (!strcmp(mode, "closes")) {
            DBusMessage *closed = dbus_message_new_signal(session, "org.freedesktop.portal.Session", "Closed");
            DBusMessage *error = dbus_message_new_error(message, DBUS_ERROR_ACCESS_DENIED, "Session closed");
            dbus_connection_send(bus, error, NULL);
            dbus_connection_send(bus, closed, NULL);
            return DBUS_HANDLER_RESULT_HANDLED;
        }
        type(code, state);
        dbus_connection_send(bus, reply, NULL);
    } else if (!strcmp(member, "CreateSession") || !strcmp(member, "SelectDevices") || !strcmp(member, "Start")) {
        char token[64] = "", session_token[64] = "", sender[64], request[256];
        const char *path = request, *handle = session;
        dbus_uint32_t response = 0, devices = strcmp(mode, "nokeys") ? 3 : 2;
        DBusMessageIter results;

        say("%s", member);
        readOptions(message, token, session_token);
        snprintf(sender, sizeof(sender), "%s", dbus_message_get_sender(message) + 1);
        for (char *dot = sender; (dot = strchr(dot, '.')) != NULL;)
            *dot = '_';
        snprintf(request, sizeof(request), PATH "/request/%s/%s", sender, token);
        dbus_message_append_args(reply, DBUS_TYPE_OBJECT_PATH, &path, DBUS_TYPE_INVALID);
        dbus_connection_send(bus, reply, NULL);
        if (!strcmp(member, "Start")) {
            if (!strcmp(mode, "silent"))
                return DBUS_HANDLER_RESULT_HANDLED;
            // The user needs a moment.
            dbus_connection_flush(bus);
            usleep(1000000);
            response = !strcmp(mode, "deny");
        }

        DBusMessage *signal = dbus_message_new_signal(request, "org.freedesktop.portal.Request", "Response");
        dbus_message_iter_init_append(signal, &iterator);
        dbus_message_iter_append_basic(&iterator, DBUS_TYPE_UINT32, &response);
        dbus_message_iter_open_container(&iterator, DBUS_TYPE_ARRAY, "{sv}", &results);
        if (!strcmp(member, "CreateSession")) {
            snprintf(session, sizeof(session), PATH "/session/%s/%s", sender, session_token);
            appendValue(&results, "session_handle", DBUS_TYPE_STRING, &handle);
        } else if (!strcmp(member, "Start") && response == 0) {
            appendValue(&results, "devices", DBUS_TYPE_UINT32, &devices);
        }
        dbus_message_iter_close_container(&iterator, &results);
        dbus_connection_send(bus, signal, NULL);
    } else if (!strcmp(member, "Register")) {
        dbus_connection_send(bus, reply, NULL);
    } else {
        say("unexpected %s.%s", interface, member);
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    return DBUS_HANDLER_RESULT_HANDLED;
}

int main(int argc, char **argv) {
    DBusObjectPathVTable table = {NULL, answer, NULL, NULL, NULL, NULL};
    if (argc != 3 || (log_file = fopen(argv[1], "w")) == NULL)
        return 2;
    mode = argv[2];
    openKeyboard();
    DBusConnection *bus = dbus_bus_get(DBUS_BUS_SESSION, NULL);
    if (bus == NULL || dbus_bus_request_name(bus, NAME, 0, NULL) != DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER)
        return 2;
    dbus_connection_register_object_path(bus, PATH, &table, NULL);
    say("READY");
    while (dbus_connection_read_write_dispatch(bus, 1000))
        ;
    return 0;
}
