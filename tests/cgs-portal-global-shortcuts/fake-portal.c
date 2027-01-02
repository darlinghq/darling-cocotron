/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A stand-in for the desktop's GlobalShortcuts portal, for the host side of the
// Carbon hot key portal test. It owns org.freedesktop.portal.Desktop, answers
// Registry.Register and GlobalShortcuts.CreateSession/BindShortcuts, and logs
// every request to the given file. BindShortcuts reports that only the first
// shortcut was bound, then sends a stray Deactivated, an activation for the
// declined second one, an Activated and a duplicate Activated for the first,
// and two Deactivated signals for it.
//
// With "stored" it keeps the user's keys, as xdg-desktop-portal-kde 6.3.5 does, for programs that have
// one app id because Register is refused (no .desktop file):
// - A shortcut ID keeps its first key; preferred_trigger is for new IDs, which get no key if another ID
//   has it.
// - A session takes the keys of all stored IDs, bound or not; the end of any session gives all back.
// - BindShortcuts opens a window of the settings program (SETTINGS) and forgets the IDs it does not name.
// - The answer to BindShortcuts gives a new shortcut the trigger that was asked for, even if it got no key.
// Arguments [APP/]ID=TRIGGER are shortcuts that are stored already. GRABBED lines say which keys are taken
// from the desktop, and when. A line "press TRIGGER" in the pipe LOGFILE.user is the user pressing a key.
//
// In both modes, as xdg-desktop-portal 1.20:
// - The portal aborts when BindShortcuts has an empty list.
// - Register is taken only as the first call of a connection. known=APP is the app id that it knows; a program
//   that did not register has another one.
// With deaths=N it also aborts at BindShortcuts in its first N starts. The log and LOGFILE.keys go on after that.
// The bus starts it without arguments; they are in the file "arguments" next to the program then.
//
//   cc -o fake-portal fake-portal.c $(pkg-config --cflags --libs dbus-1)
//   fake-portal LOGFILE SECONDS [stored [known=APP] [deaths=STARTS] [[APP/]ID=TRIGGER]...]
#include <dbus/dbus.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define NAME "org.freedesktop.portal.Desktop"
#define PATH "/org/freedesktop/portal/desktop"
#define SHORTCUTS_INTERFACE "org.freedesktop.portal.GlobalShortcuts"
#define REQUEST_INTERFACE "org.freedesktop.portal.Request"
#define SESSION_INTERFACE "org.freedesktop.portal.Session"
#define REGISTRY_INTERFACE "org.freedesktop.host.portal.Registry"

#define MAX_PATH 512

static FILE *log_file;
static char session_path[MAX_PATH];
static int stored;

#define MAX_SHORTCUTS 32
#define MAX_CLIENTS 64
typedef struct {
    char app[128], id[256], trigger[128];
    int taken;
} Shortcut;
// What BindShortcuts offered last, and the keys stored for all app ids.
static Shortcut offered[MAX_SHORTCUTS], keys[MAX_SHORTCUTS];
static int offered_count, key_count;
static struct {
    char path[MAX_PATH], sender[128], app[128];
} sessions[MAX_SHORTCUTS];
static int session_count;
// The app id of each connection, from its first call.
static struct {
    char sender[128], app[128];
} clients[MAX_CLIENTS];
static int client_count;
// The one app id with a .desktop file, and the one of programs that did not register.
static char known_app[128];
#define OTHER_APP "terminal"
// The end of the portal at its first BindShortcuts.
static int dies;
static char keys_file[MAX_PATH];

static void log_line(const char *format, ...) {
    va_list args;
    va_start(args, format);
    vfprintf(log_file, format, args);
    va_end(args);
    fputc('\n', log_file);
    fflush(log_file);
}

static void logGrabbed(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    fprintf(log_file, "GRABBED %.3f", now.tv_sec + now.tv_nsec / 1e9);
    for (int i = 0; i < key_count; i++) {
        if (keys[i].taken && keys[i].trigger[0] != '\0')
            fprintf(log_file, " %s", keys[i].trigger);
    }
    log_line("");
}

static void setTaken(const char *app, int taken) {
    for (int i = 0; i < key_count; i++) {
        if (strcmp(keys[i].app, app) == 0)
            keys[i].taken = taken;
    }
    logGrabbed();
}

static void appendStringOption(DBusMessageIter *dict, const char *key, const char *value) {
    DBusMessageIter entry, variant;

    if (!dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry))
        return;
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, DBUS_TYPE_STRING_AS_STRING, &variant);
    dbus_message_iter_append_basic(&variant, DBUS_TYPE_STRING, &value);
    dbus_message_iter_close_container(&entry, &variant);
    dbus_message_iter_close_container(dict, &entry);
}

static void appendEmptyOptions(DBusMessageIter *arguments) {
    DBusMessageIter options;

    dbus_message_iter_open_container(arguments, DBUS_TYPE_ARRAY, "{sv}", &options);
    dbus_message_iter_close_container(arguments, &options);
}

// The portal's handles use the sender's unique name with its leading colon removed and its dots
// replaced by underscores.
static void senderToken(DBusMessage *message, char *out, size_t size) {
    const char *sender = dbus_message_get_sender(message);
    size_t i = 0, j = 0;

    if (sender == NULL || sender[0] != ':') {
        snprintf(out, size, "unknown");
        return;
    }
    for (i = 1; sender[i] != '\0' && j + 1 < size; i++)
        out[j++] = sender[i] == '.' ? '_' : sender[i];
    out[j] = '\0';
}

static void requestPath(DBusMessage *message, const char *token, char *out, size_t size) {
    char sender[128];

    senderToken(message, sender, sizeof(sender));
    snprintf(out, size, PATH "/request/%s/%s", sender, token);
}

static int findStringOption(DBusMessage *message, int wanted, const char *key,
                            char *out, size_t size) {
    DBusMessageIter iterator, array;
    int index = 0;

    out[0] = '\0';
    if (!dbus_message_iter_init(message, &iterator))
        return 0;
    while (dbus_message_iter_get_arg_type(&iterator) != DBUS_TYPE_INVALID) {
        if (index++ == wanted && dbus_message_iter_get_arg_type(&iterator) == DBUS_TYPE_ARRAY) {
            dbus_message_iter_recurse(&iterator, &array);
            while (dbus_message_iter_get_arg_type(&array) == DBUS_TYPE_DICT_ENTRY) {
                DBusMessageIter entry, variant;
                const char *entry_key = NULL, *value = NULL;

                dbus_message_iter_recurse(&array, &entry);
                if (dbus_message_iter_get_arg_type(&entry) != DBUS_TYPE_STRING)
                    break;
                dbus_message_iter_get_basic(&entry, &entry_key);
                if (!dbus_message_iter_next(&entry))
                    break;
                dbus_message_iter_recurse(&entry, &variant);
                if (strcmp(entry_key, key) == 0 &&
                    dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_STRING) {
                    dbus_message_iter_get_basic(&variant, &value);
                    if (value != NULL) {
                        snprintf(out, size, "%s", value);
                        return 1;
                    }
                }
                dbus_message_iter_next(&array);
            }
        }
        dbus_message_iter_next(&iterator);
    }
    return 0;
}

static void sendResponse(DBusConnection *connection, const char *path, unsigned code,
                         const char *session, const Shortcut *shortcuts, int bound) {
    DBusMessage *signal = dbus_message_new_signal(path, REQUEST_INTERFACE, "Response");
    DBusMessageIter iterator, results, entry, variant;
    dbus_uint32_t response = code;

    dbus_message_iter_init_append(signal, &iterator);
    dbus_message_iter_append_basic(&iterator, DBUS_TYPE_UINT32, &response);
    dbus_message_iter_open_container(&iterator, DBUS_TYPE_ARRAY, "{sv}", &results);
    if (session != NULL)
        appendStringOption(&results, "session_handle", session);
    if (shortcuts != NULL) {
        DBusMessageIter pair, details, list;

        if (dbus_message_iter_open_container(&results, DBUS_TYPE_DICT_ENTRY, NULL, &entry)) {
            const char *key = "shortcuts";
            dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
            dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "a(sa{sv})", &variant);
            dbus_message_iter_open_container(&variant, DBUS_TYPE_ARRAY, "(sa{sv})", &list);
            for (int i = 0; i < bound; i++) {
                const char *id = shortcuts[i].id;
                dbus_message_iter_open_container(&list, DBUS_TYPE_STRUCT, NULL, &pair);
                dbus_message_iter_append_basic(&pair, DBUS_TYPE_STRING, &id);
                dbus_message_iter_open_container(&pair, DBUS_TYPE_ARRAY, "{sv}", &details);
                appendStringOption(&details, "description", "Bound Carbon hot key");
                appendStringOption(&details, "trigger_description", stored ? shortcuts[i].trigger : "Ctrl+A");
                dbus_message_iter_close_container(&pair, &details);
                dbus_message_iter_close_container(&list, &pair);
            }
            dbus_message_iter_close_container(&variant, &list);
            dbus_message_iter_close_container(&entry, &variant);
            dbus_message_iter_close_container(&results, &entry);
        }
    }
    dbus_message_iter_close_container(&iterator, &results);
    dbus_connection_send(connection, signal, NULL);
    dbus_connection_flush(connection);
    dbus_message_unref(signal);
    log_line("RESPONSE %s code=%u", path, code);
}

static void sendShortcutSignal(DBusConnection *connection, const char *member,
                               const char *id) {
    DBusMessage *signal = dbus_message_new_signal(PATH, SHORTCUTS_INTERFACE, member);
    DBusMessageIter iterator;
    const char *path = session_path, *identifier = id;
    dbus_uint64_t timestamp = 1;

    dbus_message_iter_init_append(signal, &iterator);
    dbus_message_iter_append_basic(&iterator, DBUS_TYPE_OBJECT_PATH, &path);
    dbus_message_iter_append_basic(&iterator, DBUS_TYPE_STRING, &identifier);
    dbus_message_iter_append_basic(&iterator, DBUS_TYPE_UINT64, &timestamp);
    appendEmptyOptions(&iterator);
    dbus_connection_send(connection, signal, NULL);
    dbus_connection_flush(connection);
    dbus_message_unref(signal);
    log_line("SIGNAL %s %s", member, id);
}

static void reply(DBusConnection *connection, DBusMessage *message) {
    DBusMessage *answer = dbus_message_new_method_return(message);

    dbus_connection_send(connection, answer, NULL);
    dbus_connection_flush(connection);
    dbus_message_unref(answer);
}

static void replyWithPath(DBusConnection *connection, DBusMessage *message, const char *path) {
    DBusMessage *answer = dbus_message_new_method_return(message);
    DBusMessageIter iterator;
    const char *value = path;

    dbus_message_iter_init_append(answer, &iterator);
    dbus_message_iter_append_basic(&iterator, DBUS_TYPE_OBJECT_PATH, &value);
    dbus_connection_send(connection, answer, NULL);
    dbus_connection_flush(connection);
    dbus_message_unref(answer);
}

static const char *setClientApp(const char *sender, const char *app) {
    if (client_count == MAX_CLIENTS)
        abort();
    snprintf(clients[client_count].sender, 128, "%s", sender);
    snprintf(clients[client_count].app, 128, "%s", app);
    return clients[client_count++].app;
}

static const char *clientApp(const char *sender) {
    for (int i = 0; i < client_count; i++) {
        if (strcmp(clients[i].sender, sender) == 0)
            return clients[i].app;
    }
    return NULL;
}

// The app id is that of the connection's first call.
static const char *appOfCall(DBusMessage *message) {
    const char *sender = dbus_message_get_sender(message), *app = clientApp(sender);

    return app != NULL ? app : setClientApp(sender, OTHER_APP);
}

static DBusHandlerResult createSession(DBusConnection *connection, DBusMessage *message) {
    char handle[128], session_token[128], sender[128], request[MAX_PATH];

    findStringOption(message, 0, "handle_token", handle, sizeof(handle));
    findStringOption(message, 0, "session_handle_token", session_token, sizeof(session_token));
    if (handle[0] == '\0' || session_token[0] == '\0')
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    requestPath(message, handle, request, sizeof(request));
    senderToken(message, sender, sizeof(sender));
    snprintf(session_path, sizeof(session_path), PATH "/session/%s/%s", sender, session_token);

    log_line("CALL CreateSession handle_token=%s session_handle_token=%s", handle, session_token);
    replyWithPath(connection, message, request);
    sendResponse(connection, request, 0, session_path, NULL, 0);
    if (stored && session_count < MAX_SHORTCUTS) {
        snprintf(sessions[session_count].path, MAX_PATH, "%s", session_path);
        snprintf(sessions[session_count].app, 128, "%s", appOfCall(message));
        snprintf(sessions[session_count++].sender, 128, "%s", dbus_message_get_sender(message));
        setTaken(appOfCall(message), 1);
    }
    return DBUS_HANDLER_RESULT_HANDLED;
}

static void readShortcuts(DBusMessage *message) {
    DBusMessageIter iterator, array;

    offered_count = 0;

    if (!dbus_message_iter_init(message, &iterator))
        return;
    /* BindShortcuts(session_handle, shortcuts, parent_window, options): the shortcuts are the second argument. */
    if (!dbus_message_iter_next(&iterator) || dbus_message_iter_get_arg_type(&iterator) != DBUS_TYPE_ARRAY)
        return;
    dbus_message_iter_recurse(&iterator, &array);
    while (dbus_message_iter_get_arg_type(&array) == DBUS_TYPE_STRUCT && offered_count < MAX_SHORTCUTS) {
        DBusMessageIter entry, details;
        const char *id = NULL;
        Shortcut *shortcut = &offered[offered_count++];

        dbus_message_iter_recurse(&array, &entry);
        if (dbus_message_iter_get_arg_type(&entry) == DBUS_TYPE_STRING)
            dbus_message_iter_get_basic(&entry, &id);
        log_line("SHORTCUT %s", id == NULL ? "?" : id);
        snprintf(shortcut->id, sizeof(shortcut->id), "%s", id == NULL ? "?" : id);
        shortcut->trigger[0] = '\0';
        if (dbus_message_iter_next(&entry) &&
            dbus_message_iter_get_arg_type(&entry) == DBUS_TYPE_ARRAY) {
            dbus_message_iter_recurse(&entry, &details);
            while (dbus_message_iter_get_arg_type(&details) == DBUS_TYPE_DICT_ENTRY) {
                DBusMessageIter value, variant;
                const char *key = NULL, *text = NULL;

                dbus_message_iter_recurse(&details, &value);
                if (dbus_message_iter_get_arg_type(&value) != DBUS_TYPE_STRING)
                    break;
                dbus_message_iter_get_basic(&value, &key);
                if (!dbus_message_iter_next(&value))
                    break;
                dbus_message_iter_recurse(&value, &variant);
                if (dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_STRING)
                    dbus_message_iter_get_basic(&variant, &text);
                log_line("  %s=%s", key, text == NULL ? "" : text);
                if (strcmp(key, "preferred_trigger") == 0 && text != NULL)
                    snprintf(shortcut->trigger, sizeof(shortcut->trigger), "%s", text);
                dbus_message_iter_next(&details);
            }
        }
        dbus_message_iter_next(&array);
    }
}

static Shortcut *findShortcut(Shortcut *shortcuts, int count, const char *app, const char *id) {
    for (int i = 0; i < count; i++) {
        if (strcmp(shortcuts[i].app, app) == 0 && strcmp(shortcuts[i].id, id) == 0)
            return &shortcuts[i];
    }
    return NULL;
}

static int isKeyTaken(const char *trigger) {
    for (int i = 0; i < key_count; i++) {
        if (strcmp(keys[i].trigger, trigger) == 0)
            return 1;
    }
    return 0;
}

static int keysOfApp(const char *app, Shortcut *result) {
    int count = 0;
    for (int i = 0; i < key_count; i++) {
        if (strcmp(keys[i].app, app) == 0)
            result[count++] = keys[i];
    }
    return count;
}

static void addKey(const char *text) {
    Shortcut *key = &keys[key_count];
    const char *slash = strchr(text, '/');

    memset(key, 0, sizeof(*key));
    snprintf(key->app, sizeof(key->app), "%.*s", slash == NULL ? (int) strlen(OTHER_APP) : (int) (slash - text),
             slash == NULL ? OTHER_APP : text);
    if (key_count < MAX_SHORTCUTS &&
        sscanf(slash == NULL ? text : slash + 1, "%255[^=]=%127s", key->id, key->trigger) >= 1)
        key_count++;
}

// The desktop keeps the keys when the portal ends.
static void writeKeys(void) {
    FILE *file = fopen(keys_file, "w");
    for (int i = 0; file != NULL && i < key_count; i++) {
        fprintf(file, "%s/%s=%s\n", keys[i].app, keys[i].id, keys[i].trigger);
        log_line("STORED %s/%s=%s", keys[i].app, keys[i].id, keys[i].trigger);
    }
    if (file != NULL)
        fclose(file);
}

static void storeOffered(const char *app) {
    int kept = 0;
    log_line("SETTINGS");
    for (int i = 0; i < offered_count; i++) {
        Shortcut key = offered[i], *known = findShortcut(keys, key_count, app, offered[i].id);
        if (known != NULL)
            known->taken = 1;
        if (known != NULL || key_count == MAX_SHORTCUTS)
            continue;
        key.taken = 1;
        if (isKeyTaken(key.trigger))
            key.trigger[0] = '\0';
        keys[key_count++] = key;
    }
    for (int i = 0; i < key_count; i++) {
        if (strcmp(keys[i].app, app) != 0 || findShortcut(offered, offered_count, app, keys[i].id) != NULL)
            keys[kept++] = keys[i];
    }
    key_count = kept;
    writeKeys();
    logGrabbed();
}

static void pressKey(DBusConnection *connection, const char *trigger) {
    log_line("KEY %s", trigger);
    for (int i = 0; i < key_count; i++) {
        if (!keys[i].taken || strcmp(keys[i].trigger, trigger) != 0)
            continue;
        for (int j = 0; j < session_count; j++) {
            if (strcmp(sessions[j].app, keys[i].app) != 0)
                continue;
            snprintf(session_path, sizeof(session_path), "%s", sessions[j].path);
            sendShortcutSignal(connection, "Activated", keys[i].id);
            sendShortcutSignal(connection, "Deactivated", keys[i].id);
        }
    }
}

// Close, or the end of the program that has the session.
static void endSessions(const char *path, const char *sender) {
    for (int i = session_count - 1; i >= 0; i--) {
        if ((path != NULL && strcmp(sessions[i].path, path) == 0) ||
            (sender != NULL && strcmp(sessions[i].sender, sender) == 0)) {
            char app[128];
            snprintf(app, sizeof(app), "%s", sessions[i].app);
            sessions[i] = sessions[--session_count];
            setTaken(app, 0);
        }
    }
}

static DBusHandlerResult listShortcuts(DBusConnection *connection, DBusMessage *message) {
    char handle[128], request[MAX_PATH];
    Shortcut listed[MAX_SHORTCUTS];

    findStringOption(message, 1, "handle_token", handle, sizeof(handle));
    if (handle[0] == '\0')
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    requestPath(message, handle, request, sizeof(request));
    log_line("CALL ListShortcuts");
    replyWithPath(connection, message, request);
    sendResponse(connection, request, 0, NULL, listed, keysOfApp(appOfCall(message), listed));
    return DBUS_HANDLER_RESULT_HANDLED;
}

static DBusHandlerResult bindShortcuts(DBusConnection *connection, DBusMessage *message) {
    char handle[128], request[MAX_PATH];
    const char *app = appOfCall(message);

    findStringOption(message, 3, "handle_token", handle, sizeof(handle));
    if (handle[0] == '\0')
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    requestPath(message, handle, request, sizeof(request));
    {
        DBusMessageIter first;
        const char *session = "?";
        if (dbus_message_iter_init(message, &first) &&
            dbus_message_iter_get_arg_type(&first) == DBUS_TYPE_OBJECT_PATH)
            dbus_message_iter_get_basic(&first, &session);
        log_line("CALL BindShortcuts session=%s parent=''", session);
    }
    readShortcuts(message);
    // xdg-desktop-portal 1.20 aborts when it hands an empty list on.
    if (offered_count == 0 || dies) {
        log_line("ABORT %s", offered_count == 0 ? "empty list" : "as asked");
        abort();
    }

    replyWithPath(connection, message, request);
    if (stored) {
        Shortcut before[MAX_SHORTCUTS], answer[MAX_SHORTCUTS];
        int count, before_count = keysOfApp(app, before);

        for (int i = 0; i < offered_count; i++)
            snprintf(offered[i].app, sizeof(offered[i].app), "%s", app);
        storeOffered(app);
        // As xdg-desktop-portal-kde 6.3: a new shortcut is described with the trigger that was asked for, even
        // if another one has the key.
        count = keysOfApp(app, answer);
        for (int i = 0; i < count; i++) {
            if (findShortcut(before, before_count, app, answer[i].id) == NULL)
                answer[i] = *findShortcut(offered, offered_count, app, answer[i].id);
        }
        sendResponse(connection, request, 0, NULL, answer, count);
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    sendResponse(connection, request, 0, NULL, offered, 1);

    sendShortcutSignal(connection, "Deactivated", offered[0].id);
    if (offered_count > 1)
        sendShortcutSignal(connection, "Activated", offered[1].id);
    sendShortcutSignal(connection, "Activated", offered[0].id);
    sendShortcutSignal(connection, "Activated", offered[0].id);
    sendShortcutSignal(connection, "Deactivated", offered[0].id);
    sendShortcutSignal(connection, "Deactivated", offered[0].id);
    return DBUS_HANDLER_RESULT_HANDLED;
}

static DBusHandlerResult shortcutsMessage(DBusConnection *connection, DBusMessage *message,
                                          void *user_data) {
    (void) user_data;

    if (dbus_message_is_method_call(message, REGISTRY_INTERFACE, "Register")) {
        const char *app = "", *refused = NULL, *sender = dbus_message_get_sender(message);

        dbus_message_get_args(message, NULL, DBUS_TYPE_STRING, &app, DBUS_TYPE_INVALID);
        if (clientApp(sender) != NULL)
            refused = "Could not register app ID: Connection already associated with an application ID";
        else if (stored && strcmp(app, known_app) != 0)
            refused = "Could not register app ID: App info not found";
        log_line("CALL Register %s: %s", app, refused == NULL ? "done" : refused);
        if (refused != NULL) {
            DBusMessage *refusal = dbus_message_new_error(message, DBUS_ERROR_FAILED, refused);
            dbus_connection_send(connection, refusal, NULL);
            dbus_message_unref(refusal);
        } else {
            setClientApp(sender, app);
            reply(connection, message);
        }
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    if (dbus_message_is_method_call(message, SHORTCUTS_INTERFACE, "CreateSession"))
        return createSession(connection, message);
    if (dbus_message_is_method_call(message, SHORTCUTS_INTERFACE, "BindShortcuts"))
        return bindShortcuts(connection, message);
    if (stored && dbus_message_is_method_call(message, SHORTCUTS_INTERFACE, "ListShortcuts"))
        return listShortcuts(connection, message);
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

static DBusHandlerResult sessionMessage(DBusConnection *connection, DBusMessage *message,
                                        void *user_data) {
    (void) user_data;

    if (dbus_message_is_method_call(message, SESSION_INTERFACE, "Close")) {
        log_line("CALL Close %s", dbus_message_get_path(message));
        endSessions(dbus_message_get_path(message), NULL);
        reply(connection, message);
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

static DBusHandlerResult clientGone(DBusConnection *connection, DBusMessage *message, void *user_data) {
    const char *name = NULL, *old_owner = NULL, *new_owner = NULL;
    (void) connection;
    (void) user_data;

    if (dbus_message_is_signal(message, DBUS_INTERFACE_DBUS, "NameOwnerChanged") &&
        dbus_message_get_args(message, NULL, DBUS_TYPE_STRING, &name, DBUS_TYPE_STRING, &old_owner,
                              DBUS_TYPE_STRING, &new_owner, DBUS_TYPE_INVALID) &&
        new_owner[0] == '\0')
        endSessions(NULL, name);
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

// The bus starts the portal without arguments: they are in a file next to the program then, one in each line.
static int readArguments(char *program, char **arguments) {
    static char lines[MAX_SHORTCUTS][MAX_PATH];
    char *slash = strrchr(program, '/');
    int count = 1;
    FILE *file;

    snprintf(lines[0], MAX_PATH, "%.*s/arguments", slash == NULL ? 1 : (int) (slash - program), slash == NULL ? "." : program);
    file = fopen(lines[0], "r");
    arguments[0] = program;
    while (file != NULL && count < MAX_SHORTCUTS && fgets(lines[count], MAX_PATH, file) != NULL) {
        lines[count][strcspn(lines[count], "\n")] = '\0';
        arguments[count] = lines[count];
        count++;
    }
    if (file != NULL)
        fclose(file);
    return count;
}

int main(int argc, char **argv) {
    char *arguments[MAX_SHORTCUTS];
    DBusConnection *connection;
    DBusError error;
    DBusObjectPathVTable shortcuts = {NULL, shortcutsMessage, NULL, NULL, NULL, NULL};
    DBusObjectPathVTable session = {NULL, sessionMessage, NULL, NULL, NULL, NULL};
    time_t end;
    char line[MAX_PATH];
    size_t length = 0;
    int commands = -1, starts = 1;
    FILE *file;

    if (argc == 1) {
        argc = readArguments(argv[0], arguments);
        argv = arguments;
    }
    if (argc < 3) {
        fprintf(stderr, "usage: %s LOGFILE SECONDS [stored [known=APP] [deaths=STARTS] [[APP/]ID=TRIGGER]...]\n",
                argv[0]);
        return 2;
    }
    stored = argc > 3;
    end = time(NULL) + atoi(argv[2]);
    // The keys and the log of an earlier start, which the bus started this portal after.
    snprintf(keys_file, sizeof(keys_file), "%s.keys", argv[1]);
    file = fopen(argv[1], "r");
    while (file != NULL && fgets(line, sizeof(line), file) != NULL)
        starts += strncmp(line, "READY", 5) == 0;
    if (file != NULL)
        fclose(file);
    file = fopen(keys_file, "r");
    while (file != NULL && fgets(line, sizeof(line), file) != NULL)
        addKey(line);
    for (int i = 4; i < argc; i++) {
        if (strncmp(argv[i], "known=", 6) == 0)
            snprintf(known_app, sizeof(known_app), "%s", argv[i] + 6);
        else if (strncmp(argv[i], "deaths=", 7) == 0)
            dies = starts <= atoi(argv[i] + 7);
        else if (file == NULL)
            addKey(argv[i]);
    }
    if (file != NULL)
        fclose(file);
    log_file = fopen(argv[1], "a");
    if (log_file == NULL) {
        perror(argv[1]);
        return 2;
    }

    dbus_error_init(&error);
    connection = dbus_bus_get_private(DBUS_BUS_SESSION, &error);
    if (connection == NULL) {
        fprintf(stderr, "dbus_bus_get_private: %s\n", error.message);
        return 2;
    }
    dbus_connection_set_exit_on_disconnect(connection, FALSE);
    dbus_bus_request_name(connection, NAME, 0, &error);
    if (dbus_error_is_set(&error)) {
        fprintf(stderr, "request_name: %s\n", error.message);
        return 2;
    }
    dbus_bus_add_match(connection, "type='signal',interface='org.freedesktop.DBus',member='NameOwnerChanged'", NULL);
    dbus_connection_add_filter(connection, clientGone, NULL, NULL);
    // What the user does comes through a pipe next to the log.
    snprintf(line, sizeof(line), "%s.user", argv[1]);
    if (stored)
        commands = open(line, O_RDWR | O_NONBLOCK);
    dbus_connection_register_object_path(connection, PATH, &shortcuts, NULL);
    dbus_connection_register_fallback(connection, PATH "/session", &session, NULL);
    log_line("READY %d", (int) getpid());
    if (stored)
        logGrabbed();

    while (time(NULL) < end && dbus_connection_read_write_dispatch(connection, 50)) {
        while (stored && read(commands, &line[length], 1) == 1) {
            if (line[length] != '\n') {
                length += length < sizeof(line) - 1;
                continue;
            }
            line[length] = '\0';
            length = 0;
            if (strncmp(line, "press ", 6) == 0)
                pressKey(connection, line + 6);
        }
    }
    dbus_connection_close(connection);
    dbus_connection_unref(connection);
    fclose(log_file);
    return 0;
}
