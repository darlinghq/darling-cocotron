// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// A stand-in for the desktop's RemoteDesktop portal. It logs every call, and gives the input to the compositor in
// $WAYLAND_DISPLAY with a virtual keyboard and pointer. Usage: portal <log> <mode> <width>x<height> [<stream>...]
// The size is that of the desktop. A stream is <node>,<x>,<y>,<width>,<height>,<whether the portal says where it is>.
// When it is not asked for several and has several, there is one stream of the whole desktop, 99, as some portals have
// it.
//   allow     the user allows it
//   deny      the user refuses
//   silent    the user never answers
//   pointer   there is only a pointer to be had
//   keyboard  there is only a keyboard to be had
//   nokeys    the user gives no keyboard
//   closes    the user allows it, and ends the session at the first key, which is refused
//   picky     as allow, but the key S is not taken
//   leaves    the portal is gone at the first key
//   stale     as allow, and the keys reach the compositor with a time of a second ago
//   user      as allow, and 3.5 seconds after a posted click the user clicks there, moves the pointer away and back
//   slow      as allow, but a movement is answered half a second later, and one to 1000, 100 never
//   one       as allow, with the first stream only when it is not asked for several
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
#include "virtual-pointer-client.h"

#define NAME "org.freedesktop.portal.Desktop"
#define PATH "/org/freedesktop/portal/desktop"

static FILE *log_file;
static const char *mode;
static char session[256];
static struct wl_display *display;
static struct wl_seat *seat;
static struct zwp_virtual_keyboard_manager_v1 *manager;
static struct zwp_virtual_keyboard_v1 *keyboard;
static struct xkb_keymap *keymap;
static struct zwlr_virtual_pointer_manager_v1 *pointer_manager;
static struct zwlr_virtual_pointer_v1 *pointer;

typedef struct {
    int node, x, y, width, height, placed;
} Stream;
static Stream streams[8], whole = {.node = 99};
static int stream_count, several;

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
    else if (!strcmp(name, "zwlr_virtual_pointer_manager_v1"))
        pointer_manager = wl_registry_bind(registry, id, &zwlr_virtual_pointer_manager_v1_interface, 1);
}

static void removed(void *data, struct wl_registry *registry, uint32_t id) {}
static const struct wl_registry_listener listener = {global, removed};

static void openDevices(void) {
    display = wl_display_connect(NULL);
    if (display == NULL)
        exit(2);
    wl_registry_add_listener(wl_display_get_registry(display), &listener, NULL);
    wl_display_roundtrip(display);
    if (seat == NULL || manager == NULL || pointer_manager == NULL)
        exit(2);
    struct xkb_rule_names names = {.layout = "us"};
    keymap = xkb_keymap_new_from_names(xkb_context_new(XKB_CONTEXT_NO_FLAGS), &names, XKB_KEYMAP_COMPILE_NO_FLAGS);
    char *text = xkb_keymap_get_as_string(keymap, XKB_KEYMAP_FORMAT_TEXT_V1);
    size_t size = strlen(text) + 1;
    int fd = memfd_create("keymap", MFD_CLOEXEC);
    if (write(fd, text, size) != (ssize_t) size)
        exit(2);
    keyboard = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(manager, seat);
    zwp_virtual_keyboard_v1_keymap(keyboard, WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1, fd, size);
    pointer = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(pointer_manager, seat);
    wl_display_roundtrip(display);
}

static uint32_t milliseconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

static void frame(void) {
    zwlr_virtual_pointer_v1_frame(pointer);
    wl_display_roundtrip(display);
}

// Whether the place is on the stream, as the portal checks it.
static int move(unsigned node, double x, double y) {
    for (int i = -1; i < stream_count; i++) {
        const Stream *stream = i < 0 ? &whole : &streams[i];
        if ((unsigned) stream->node == node && x >= 0 && y >= 0 && x < stream->width && y < stream->height) {
            zwlr_virtual_pointer_v1_motion_absolute(pointer, milliseconds(), (stream->x + x) * 16, (stream->y + y) * 16,
                                                    whole.width * 16, whole.height * 16);
            frame();
            return 1;
        }
    }
    return 0;
}

static uint32_t user_time; // when the user is to act, 0: not

static void actAsUser(void) {
    zwlr_virtual_pointer_v1_button(pointer, milliseconds(), 0x110, 1);
    frame();
    zwlr_virtual_pointer_v1_button(pointer, milliseconds(), 0x110, 0);
    frame();
    for (int i = 0; i < 2; i++) {
        zwlr_virtual_pointer_v1_motion(pointer, milliseconds(), wl_fixed_from_int(i == 0 ? 30 : -30), 0);
        frame();
        usleep(100000);
    }
}

// With an input method, the compositor gives modifiers and buttons to programs at once and keys later: logs one that
// follows a key too closely.
static uint32_t last_key;

static void checkOrder(void) {
    if (milliseconds() - last_key < 20)
        say("OVERTAKES A KEY");
}

static void type(int code, unsigned state) {
    static uint32_t depressed;
    zwp_virtual_keyboard_v1_key(keyboard, milliseconds() - (!strcmp(mode, "stale") ? 1000 : 0), code, state);
    // The client of the protocol tells the modifiers: bits of the "us" keymap.
    uint32_t bit = code == 42 ? 1 : code == 29 ? 4 : code == 56 ? 8 : code == 125 ? 64 : 0;
    if (bit == 0 && state)
        last_key = milliseconds();
    if (bit != 0) {
        checkOrder();
        depressed = state ? depressed | bit : depressed & ~bit;
        zwp_virtual_keyboard_v1_modifiers(keyboard, depressed, 0, 0, 0);
    }
    wl_display_roundtrip(display);
}

// Types a keysym with the key that has it, and shift where it needs that. One that no key has is not typed, and nobody is
// told, as portals do it.
static void typeSymbol(xkb_keysym_t symbol, unsigned state) {
    for (xkb_keycode_t code = 9; code < 128; code++) {
        for (int level = 0; level < 2 && level < (int) xkb_keymap_num_levels_for_key(keymap, code, 0); level++) {
            const xkb_keysym_t *found;
            if (xkb_keymap_key_get_syms_by_level(keymap, code, 0, level, &found) != 1 || found[0] != symbol)
                continue;
            if (level == 1 && state)
                type(42, 1);
            type(code - 8, state);
            if (level == 1 && !state)
                type(42, 0);
            return;
        }
    }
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

static void appendPair(DBusMessageIter *properties, const char *key, dbus_int32_t first, dbus_int32_t second) {
    DBusMessageIter entry, variant, pair;
    dbus_message_iter_open_container(properties, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "(ii)", &variant);
    dbus_message_iter_open_container(&variant, DBUS_TYPE_STRUCT, NULL, &pair);
    dbus_message_iter_append_basic(&pair, DBUS_TYPE_INT32, &first);
    dbus_message_iter_append_basic(&pair, DBUS_TYPE_INT32, &second);
    dbus_message_iter_close_container(&variant, &pair);
    dbus_message_iter_close_container(&entry, &variant);
    dbus_message_iter_close_container(properties, &entry);
}

static void appendStreams(DBusMessageIter *results) {
    DBusMessageIter entry, variant, list, item, properties;
    const char *key = "streams";
    int all = several || stream_count == 1, first = all || !strcmp(mode, "one") ? 0 : -1;
    dbus_message_iter_open_container(results, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "a(ua{sv})", &variant);
    dbus_message_iter_open_container(&variant, DBUS_TYPE_ARRAY, "(ua{sv})", &list);
    for (int i = first; i < (all ? stream_count : first + 1); i++) {
        const Stream *stream = i < 0 ? &whole : &streams[i];
        dbus_uint32_t node = stream->node;
        dbus_message_iter_open_container(&list, DBUS_TYPE_STRUCT, NULL, &item);
        dbus_message_iter_append_basic(&item, DBUS_TYPE_UINT32, &node);
        dbus_message_iter_open_container(&item, DBUS_TYPE_ARRAY, "{sv}", &properties);
        appendPair(&properties, "size", stream->width, stream->height);
        if (stream->placed)
            appendPair(&properties, "position", stream->x, stream->y);
        dbus_message_iter_close_container(&item, &properties);
        dbus_message_iter_close_container(&list, &item);
    }
    dbus_message_iter_close_container(&variant, &list);
    dbus_message_iter_close_container(&entry, &variant);
    dbus_message_iter_close_container(results, &entry);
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
        } else if (dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_BOOLEAN) {
            dbus_bool_t set;
            dbus_message_iter_get_basic(&variant, &set);
            say("OPTION %s %u", key, set);
            several = set && !strcmp(key, "multiple");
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
        dbus_uint32_t types = !strcmp(mode, "pointer") ? 2 : !strcmp(mode, "keyboard") ? 1 : 3;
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
    } else if (!strcmp(member, "NotifyKeyboardKeysym")) {
        DBusMessageIter arguments;
        dbus_int32_t symbol;
        dbus_uint32_t state;
        dbus_message_iter_init(message, &arguments);
        dbus_message_iter_next(&arguments);
        dbus_message_iter_next(&arguments);
        dbus_message_iter_get_basic(&arguments, &symbol);
        dbus_message_iter_next(&arguments);
        dbus_message_iter_get_basic(&arguments, &state);
        say("SYMBOL %#x %u", symbol, state);
        typeSymbol(symbol, state);
        dbus_connection_send(bus, reply, NULL);
    } else if (!strncmp(member, "NotifyPointer", 13)) {
        DBusMessageIter arguments;
        dbus_uint32_t node = 0, state = 0;
        dbus_int32_t code = 0;
        double x = 0, y = 0;
        int taken = 1;
        dbus_message_iter_init(message, &arguments);
        dbus_message_iter_next(&arguments);
        dbus_message_iter_next(&arguments);
        if (!strcmp(member, "NotifyPointerMotionAbsolute")) {
            dbus_message_iter_get_basic(&arguments, &node);
            dbus_message_iter_next(&arguments);
            dbus_message_iter_get_basic(&arguments, &x);
            dbus_message_iter_next(&arguments);
            dbus_message_iter_get_basic(&arguments, &y);
            say("MOVE %u %g %g", node, x, y);
            taken = move(node, x, y);
            if (!strcmp(mode, "slow")) {
                usleep(500000);
                if (x == 1000 && y == 100)
                    return DBUS_HANDLER_RESULT_HANDLED;
            }
        } else if (!strcmp(member, "NotifyPointerButton")) {
            dbus_message_iter_get_basic(&arguments, &code);
            dbus_message_iter_next(&arguments);
            dbus_message_iter_get_basic(&arguments, &state);
            say("BUTTON %#x %u", code, state);
            if (state)
                checkOrder();
            zwlr_virtual_pointer_v1_button(pointer, milliseconds(), code, state);
            frame();
            if (!strcmp(mode, "user") && state == 0)
                user_time = milliseconds() + 3500;
        } else if (!strcmp(member, "NotifyPointerAxisDiscrete")) {
            dbus_message_iter_get_basic(&arguments, &state);
            dbus_message_iter_next(&arguments);
            dbus_message_iter_get_basic(&arguments, &code);
            say("WHEEL %u %d", state, code);
            zwlr_virtual_pointer_v1_axis_source(pointer, WL_POINTER_AXIS_SOURCE_WHEEL);
            zwlr_virtual_pointer_v1_axis_discrete(pointer, milliseconds(), state, wl_fixed_from_int(code * 15), code);
            frame();
        } else {
            dbus_message_iter_get_basic(&arguments, &x);
            dbus_message_iter_next(&arguments);
            dbus_message_iter_get_basic(&arguments, &y);
            say("AXIS %g %g", x, y);
            zwlr_virtual_pointer_v1_axis_source(pointer, WL_POINTER_AXIS_SOURCE_CONTINUOUS);
            if (x != 0)
                zwlr_virtual_pointer_v1_axis(pointer, milliseconds(), 1, wl_fixed_from_double(x));
            if (y != 0)
                zwlr_virtual_pointer_v1_axis(pointer, milliseconds(), 0, wl_fixed_from_double(y));
            frame();
        }
        DBusMessage *error = dbus_message_new_error(message, DBUS_ERROR_FAILED, "Invalid position");
        dbus_connection_send(bus, taken ? reply : error, NULL);
    } else if (!strcmp(member, "CreateSession") || !strcmp(member, "SelectDevices") || !strcmp(member, "SelectSources") ||
               !strcmp(member, "Start")) {
        char token[64] = "", session_token[64] = "", sender[64], request[256];
        const char *path = request, *handle = session;
        dbus_uint32_t response = 0, devices = !strcmp(mode, "nokeys") ? 2 : !strcmp(mode, "keyboard") ? 1 : 3;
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
            appendStreams(&results);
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
    if (argc < 4 || (log_file = fopen(argv[1], "w")) == NULL)
        return 2;
    mode = argv[2];
    sscanf(argv[3], "%dx%d", &whole.width, &whole.height);
    for (int i = 4; i < argc && stream_count < 8; i++) {
        Stream *stream = &streams[stream_count++];
        sscanf(argv[i], "%d,%d,%d,%d,%d,%d", &stream->node, &stream->x, &stream->y, &stream->width, &stream->height,
               &stream->placed);
    }
    openDevices();
    DBusConnection *bus = dbus_bus_get(DBUS_BUS_SESSION, NULL);
    if (bus == NULL || dbus_bus_request_name(bus, NAME, 0, NULL) != DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER)
        return 2;
    dbus_connection_register_object_path(bus, PATH, &table, NULL);
    say("READY");
    while (dbus_connection_read_write_dispatch(bus, 100)) {
        if (user_time != 0 && milliseconds() >= user_time) {
            user_time = 0;
            actAsUser();
        }
    }
    return 0;
}
