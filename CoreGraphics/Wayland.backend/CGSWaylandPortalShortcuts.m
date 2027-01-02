/* Copyright (C) 2026 Lubos Dolezel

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

// The portal's D-Bus interface is described by the xdg-desktop-portal documentation:
// org.freedesktop.portal.GlobalShortcuts (CreateSession, BindShortcuts, Activated, Deactivated)
// and org.freedesktop.portal.Request (Response):
// https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html
// Shortcut triggers are keysym names as defined by the XDG Shortcuts Specification.

#import "CGSWaylandPortalShortcuts.h"
#import "CGSConnectionWayland.h"
#import "CGSWaylandPortal.h"
#import "../X11.backend/CarbonKeys.h"
#import <CoreFoundation/CFRunLoop.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSCharacterSet.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSProcessInfo.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

#include <string.h>

#define PORTAL_NAME "org.freedesktop.portal.Desktop"
#define PORTAL_PATH "/org/freedesktop/portal/desktop"
#define SHORTCUTS_INTERFACE "org.freedesktop.portal.GlobalShortcuts"
#define REQUEST_INTERFACE "org.freedesktop.portal.Request"
#define SESSION_INTERFACE "org.freedesktop.portal.Session"
#define BUS_NAME "org.freedesktop.DBus"
#define REQUEST_PATH_PREFIX "/org/freedesktop/portal/desktop/request/"
#define CALL_TIMEOUT_MS 5000
// The portal is left alone after it went away this often in so many seconds.
#define MAX_LOSSES 3
#define LOSSES_PERIOD 60.0

enum {
    RequestNone = 0,
    RequestCreateSession,
    RequestListShortcuts,
    RequestBindShortcuts,
    RequestForgetOldIDs,
};

// libdbus exposes NameHasOwner but not GetNameOwner as a convenience call, so use the bus API.
static void copyNameOwner(DBusConnection *connection, NSString **owner) {
    DBusMessage *call = dbus_message_new_method_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS,
                                                     DBUS_INTERFACE_DBUS, "GetNameOwner");
    if (call == NULL)
        return;
    DBusMessageIter iterator;
    const char *name = PORTAL_NAME;
    dbus_message_iter_init_append(call, &iterator);
    dbus_message_iter_append_basic(&iterator, DBUS_TYPE_STRING, &name);

    DBusError error;
    dbus_error_init(&error);
    DBusMessage *reply = dbus_connection_send_with_reply_and_block(connection, call,
                                                                    CALL_TIMEOUT_MS, &error);
    dbus_message_unref(call);
    if (reply != NULL) {
        DBusMessageIter result;
        const char *uniqueName = NULL;
        if (dbus_message_iter_init(reply, &result) &&
            dbus_message_iter_get_arg_type(&result) == DBUS_TYPE_STRING) {
            dbus_message_iter_get_basic(&result, &uniqueName);
            if (uniqueName != NULL)
                *owner = [NSString stringWithUTF8String: uniqueName];
        }
        dbus_message_unref(reply);
    }
    dbus_error_free(&error);
}

static DBusConnection *connectToPortal(NSString **owner) {
    DBusConnection *connection = CGSWaylandPortalConnect();
    DBusError error;
    dbus_error_init(&error);

    if (connection != NULL && !dbus_bus_name_has_owner(connection, PORTAL_NAME, &error)) {
        dbus_uint32_t result = 0;
        // The portal is normally started on demand.
        dbus_error_free(&error);
        dbus_error_init(&error);
        if (!dbus_bus_start_service_by_name(connection, PORTAL_NAME, 0, &result, &error)) {
            dbus_connection_close(connection);
            dbus_connection_unref(connection);
            connection = NULL;
        }
    }
    if (connection != NULL)
        copyNameOwner(connection, owner);
    dbus_error_free(&error);
    return connection;
}

static void appendStringOption(DBusMessageIter *dictionary, const char *key, const char *value) {
    DBusMessageIter entry, variant;
    if (!dbus_message_iter_open_container(dictionary, DBUS_TYPE_DICT_ENTRY, NULL, &entry))
        return;
    if (!dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key))
        goto closeEntry;
    if (!dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT,
                                          DBUS_TYPE_STRING_AS_STRING, &variant))
        goto closeEntry;
    dbus_message_iter_append_basic(&variant, DBUS_TYPE_STRING, &value);
    dbus_message_iter_close_container(&entry, &variant);
closeEntry:
    dbus_message_iter_close_container(dictionary, &entry);
}

static NSString *copyStringFromDict(DBusMessageIter *dict, const char *wanted) {
    if (dbus_message_iter_get_arg_type(dict) != DBUS_TYPE_ARRAY)
        return nil;
    DBusMessageIter entries;
    dbus_message_iter_recurse(dict, &entries);
    while (dbus_message_iter_get_arg_type(&entries) == DBUS_TYPE_DICT_ENTRY) {
        DBusMessageIter entry, value;
        const char *key = NULL;
        dbus_message_iter_recurse(&entries, &entry);
        if (dbus_message_iter_get_arg_type(&entry) != DBUS_TYPE_STRING)
            break;
        dbus_message_iter_get_basic(&entry, &key);
        if (!dbus_message_iter_next(&entry) ||
            dbus_message_iter_get_arg_type(&entry) != DBUS_TYPE_VARIANT)
            break;
        dbus_message_iter_recurse(&entry, &value);
        if (key != NULL && strcmp(key, wanted) == 0 &&
            dbus_message_iter_get_arg_type(&value) == DBUS_TYPE_STRING) {
            const char *string = NULL;
            dbus_message_iter_get_basic(&value, &string);
            return string != NULL ? [NSString stringWithUTF8String: string] : nil;
        }
        dbus_message_iter_next(&entries);
    }
    return nil;
}

// The descriptions of the array's shortcuts by ID, and the IDs that have a key. A desktop that has none
// for a shortcut, because the user removed it or another shortcut has it, describes the trigger as an
// empty string.
static void collectShortcuts(DBusMessageIter *array, NSMutableDictionary *descriptions, NSMutableSet *withKey) {
    if (dbus_message_iter_get_arg_type(array) != DBUS_TYPE_ARRAY)
        return;
    DBusMessageIter entries;
    dbus_message_iter_recurse(array, &entries);
    while (dbus_message_iter_get_arg_type(&entries) == DBUS_TYPE_STRUCT) {
        DBusMessageIter entry;
        const char *string = NULL;
        dbus_message_iter_recurse(&entries, &entry);
        if (dbus_message_iter_get_arg_type(&entry) == DBUS_TYPE_STRING)
            dbus_message_iter_get_basic(&entry, &string);
        if (string != NULL && dbus_message_iter_next(&entry)) {
            NSString *identifier = [NSString stringWithUTF8String: string];
            NSString *description = copyStringFromDict(&entry, "description");
            NSString *trigger = copyStringFromDict(&entry, "trigger_description");
            [descriptions setObject: description != nil ? description : @"" forKey: identifier];
            if (trigger == nil || [trigger length] > 0)
                [withKey addObject: identifier];
        }
        dbus_message_iter_next(&entries);
    }
}

// BindShortcuts and ListShortcuts return shortcuts inside the Request.Response results vardict, under the
// "shortcuts" key. ShortcutsChanged sends that array directly as its second argument.
static void collectResponseShortcuts(DBusMessageIter *results, NSMutableDictionary *descriptions,
                                     NSMutableSet *withKey) {
    if (dbus_message_iter_get_arg_type(results) != DBUS_TYPE_ARRAY)
        return;
    DBusMessageIter entries;
    dbus_message_iter_recurse(results, &entries);
    while (dbus_message_iter_get_arg_type(&entries) == DBUS_TYPE_DICT_ENTRY) {
        DBusMessageIter entry, value;
        const char *key = NULL;
        dbus_message_iter_recurse(&entries, &entry);
        if (dbus_message_iter_get_arg_type(&entry) != DBUS_TYPE_STRING)
            break;
        dbus_message_iter_get_basic(&entry, &key);
        if (!dbus_message_iter_next(&entry) ||
            dbus_message_iter_get_arg_type(&entry) != DBUS_TYPE_VARIANT)
            break;
        dbus_message_iter_recurse(&entry, &value);
        if (key != NULL && strcmp(key, "shortcuts") == 0)
            collectShortcuts(&value, descriptions, withKey);
        dbus_message_iter_next(&entries);
    }
}

// The desktop may store the user's key for an app id and a shortcut ID, and prefer it to the trigger
// the program asks for. Programs may share the app id (a portal that finds no .desktop file for one
// takes it from what started the program, such as a terminal), so the ID names the program. The rest
// is the hot key's own keys: the uid depends on the order in which the program registers, and would
// give a hot key the stored key of another one.
static NSString *shortcutIDPrefix(void) {
    NSString *program = [[NSBundle mainBundle] bundleIdentifier];
    if ([program length] == 0)
        program = [[NSProcessInfo processInfo] processName];
    return [NSString stringWithFormat: @"darling-%@-", program];
}

static BOOL isFunctionKey(CGKeyCode keyCode) {
    static const CGKeyCode keys[] = {
        kVK_F1,  kVK_F2,  kVK_F3,  kVK_F4,  kVK_F5,  kVK_F6,  kVK_F7,  kVK_F8,  kVK_F9,  kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    };
    for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
        if (keys[i] == keyCode)
            return YES;
    }
    return NO;
}

// The hot keys that may be offered. Hot keys with the same keys are one shortcut, which stands for all
// of them.
//
// A key without a modifier, such as Escape, is left out, unless it is a function key: the desktop would
// take it from every program, and keep it for this one. The program gets it while it has the keyboard.
static NSDictionary *hotKeysByShortcutID(NSArray *hotKeys) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSString *prefix = shortcutIDPrefix();
    for (NSDictionary *hotKey in hotKeys) {
        CGKeyCode keyCode = [[hotKey objectForKey: @"virtualKey"] unsignedShortValue];
        CGEventFlags flags = [[hotKey objectForKey: @"flags"] unsignedLongLongValue];
        if (flags == 0 && !isFunctionKey(keyCode))
            continue;
        NSString *identifier = [prefix stringByAppendingFormat: @"%u-%llx", keyCode, (unsigned long long) flags];
        NSMutableArray *same = [result objectForKey: identifier];
        if (same != nil)
            [same addObject: hotKey];
        else
            [result setObject: [NSMutableArray arrayWithObject: hotKey] forKey: identifier];
    }
    return result;
}

// Whether the ID is one that this program makes: the prefix, the key code and the modifiers.
static BOOL isOwnShortcutID(NSString *identifier) {
    NSString *prefix = shortcutIDPrefix();
    return [identifier hasPrefix: prefix] &&
           [[[identifier substringFromIndex: [prefix length]] componentsSeparatedByString: @"-"] count] == 2;
}

// Not the ID of a hot key: uids start at 1.
#define PLACEHOLDER_ID "darling-0"

// IDs were "darling-<uid>" before they named the program and the keys.
static BOOL isOldShortcutID(NSString *identifier) {
    if (![identifier hasPrefix: @"darling-"] || [identifier length] == 8)
        return NO;
    NSCharacterSet *others = [[NSCharacterSet characterSetWithCharactersInString: @"0123456789"] invertedSet];
    return [[identifier substringFromIndex: 8] rangeOfCharacterFromSet: others].location == NSNotFound;
}

@interface CGSWaylandPortalShortcuts ()
- (void) readMessages;
- (void) readQueuedMessages;
- (void) processMessage: (DBusMessage *) message;
- (void) registerAppID;
- (void) startPortal;
- (void) createSession;
- (void) rebuildSession;
- (BOOL) callWithSession: (const char *) method kind: (int) kind;
- (BOOL) takesPressOfShortcut: (NSString *) identifier;
- (void) closeSession;
- (void) forgetSession;
@end

static void socketCallback(CFSocketRef socket, CFSocketCallBackType type,
                           CFDataRef address, const void *data, void *info) {
    [(CGSWaylandPortalShortcuts *) info readMessages];
}

@implementation CGSWaylandPortalShortcuts

- (instancetype) initWithConnection: (CGSConnectionWayland *) connection {
    self = [super init];
    if (self == nil)
        return nil;

    _connection = connection;
    NSString *owner = nil;
    _bus = connectToPortal(&owner);
    if (_bus == NULL) {
        [self release];
        return nil;
    }
    _portalOwner = [owner retain];

    // Listening before the first call means a fast Response or Activated cannot be missed between
    // the call and the match being installed.
    dbus_bus_add_match(_bus, "type='signal',sender='" PORTAL_NAME
                       "',interface='" REQUEST_INTERFACE "',member='Response'", NULL);
    dbus_bus_add_match(_bus, "type='signal',sender='" PORTAL_NAME
                       "',interface='" SHORTCUTS_INTERFACE "',member='Activated'", NULL);
    dbus_bus_add_match(_bus, "type='signal',sender='" PORTAL_NAME
                       "',interface='" SHORTCUTS_INTERFACE "',member='Deactivated'", NULL);
    dbus_bus_add_match(_bus, "type='signal',sender='" PORTAL_NAME
                       "',interface='" SHORTCUTS_INTERFACE "',member='ShortcutsChanged'", NULL);
    dbus_bus_add_match(_bus, "type='signal',sender='" PORTAL_NAME
                       "',interface='" SESSION_INTERFACE "',member='Closed'", NULL);
    dbus_bus_add_match(_bus, "type='signal',sender='" BUS_NAME
                       "',interface='" BUS_NAME "',member='NameOwnerChanged',arg0='" PORTAL_NAME "'",
                       NULL);

    int descriptor = -1;
    if (!dbus_connection_get_unix_fd(_bus, &descriptor)) {
        [self invalidate];
        [self release];
        return nil;
    }
    CFSocketContext context = {
        .version = 0,
        .info = self,
        .retain = NULL,
        .release = NULL,
        .copyDescription = NULL,
    };
    _socket = CFSocketCreateWithNative(kCFAllocatorDefault, descriptor, kCFSocketReadCallBack,
                                       socketCallback, &context);
    if (_socket == NULL) {
        [self invalidate];
        [self release];
        return nil;
    }
    // The descriptor belongs to libdbus.
    CFSocketSetSocketFlags(_socket, CFSocketGetSocketFlags(_socket) & ~kCFSocketCloseOnInvalidate);
    _source = CFSocketCreateRunLoopSource(kCFAllocatorDefault, _socket, 0);
    if (_source != NULL)
        CFRunLoopAddSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes);

    _boundIDs = [NSMutableSet new];
    _newIDs = [NSMutableSet new];
    _localIDs = [NSMutableSet new];
    _pressedUIDs = [NSMutableSet new];
    [self registerAppID];
    return self;
}

- (void) dealloc {
    [self invalidate];
    [super dealloc];
}

- (void) invalidate {
    if (_source != NULL) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes);
        CFRelease(_source);
        _source = NULL;
    }
    if (_socket != NULL) {
        CFSocketInvalidate(_socket);
        CFRelease(_socket);
        _socket = NULL;
    }
    if (_bus != NULL) {
        dbus_connection_close(_bus);
        dbus_connection_unref(_bus);
        _bus = NULL;
    }
    [_sessionPath release];
    _sessionPath = nil;
    [_requestPath release];
    _requestPath = nil;
    [_portalOwner release];
    _portalOwner = nil;
    [_hotKeysByShortcutID release];
    _hotKeysByShortcutID = nil;
    [_boundIDs release];
    _boundIDs = nil;
    [_newIDs release];
    _newIDs = nil;
    [_localIDs release];
    _localIDs = nil;
    [_listedShortcuts release];
    _listedShortcuts = nil;
    [_pressedUIDs release];
    _pressedUIDs = nil;
    _requestKind = RequestNone;
}

- (BOOL) takesLocalPressOfUID: (int) uid {
    for (NSString *identifier in _hotKeysByShortcutID) {
        for (NSDictionary *hotKey in [_hotKeysByShortcutID objectForKey: identifier]) {
            if ([[hotKey objectForKey: @"uid"] intValue] != uid)
                continue;
            if ([_boundIDs containsObject: identifier])
                return YES;
            [_localIDs addObject: identifier];
            return NO;
        }
    }
    return NO;
}

// Whether a press that the desktop reports is one for the program.
- (BOOL) takesPressOfShortcut: (NSString *) identifier {
    if ([_boundIDs containsObject: identifier])
        return YES;
    if (![_newIDs containsObject: identifier])
        return NO;
    // The desktop leaves the key to the program that has the keyboard, which has reported it.
    if ([_localIDs containsObject: identifier])
        return [_connection keyboardFocus] == NULL;
    // The press shows that a new shortcut has its key.
    [_boundIDs addObject: identifier];
    return YES;
}

// The portal takes Register only as the first call of a connection, so it is the only one that goes to
// the portal's name. The others go to the owner that has it: the name may belong to a portal that was
// started since, or start one.
- (void) registerAppID {
    DBusMessage *reply = CGSWaylandPortalRegister(_bus);
    if (reply != NULL) {
        if (_portalOwner == nil && dbus_message_get_sender(reply) != NULL)
            _portalOwner = [[NSString alloc] initWithUTF8String: dbus_message_get_sender(reply)];
        dbus_message_unref(reply);
    }
    [self readQueuedMessages];
}

// Does not wait: NameOwnerChanged tells when the portal is there.
- (void) startPortal {
    DBusMessage *call = dbus_message_new_method_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS,
                                                     DBUS_INTERFACE_DBUS, "StartServiceByName");
    const char *name = PORTAL_NAME;
    dbus_uint32_t flags = 0;
    DBusMessageIter arguments;
    dbus_message_iter_init_append(call, &arguments);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_STRING, &name);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_UINT32, &flags);
    dbus_message_set_no_reply(call, TRUE);
    dbus_connection_send(_bus, call, NULL);
    dbus_message_unref(call);
}

// A shortcut set is offered in a fresh session: the portal allows BindShortcuts only once per
// session, so a changed set closes the old one first.
- (void) hotKeysDidChange {
    if (_bus == NULL)
        return;
    if (_requestKind != RequestNone) {
        _restartRequested = YES;
        return;
    }
    [self rebuildSession];
}

- (void) rebuildSession {
    if (_bus == NULL)
        return;
    if (_sessionPath != NULL)
        [self closeSession];
    [_hotKeysByShortcutID release];
    _hotKeysByShortcutID = [hotKeysByShortcutID([_connection enabledHotKeysForPortal]) retain];
    if ([_hotKeysByShortcutID count] == 0)
        return;
    [self createSession];
}

- (void) setBoundShortcuts: (NSDictionary *) descriptions withKey: (NSSet *) withKey {
    for (NSString *identifier in descriptions) {
        if ([withKey containsObject: identifier])
            [_boundIDs addObject: identifier];
        else
            [_boundIDs removeObject: identifier];
    }
}

- (void) forgetSession {
    for (NSNumber *uid in _pressedUIDs) {
        [_connection postPortalHotKeyEventForUID: [uid intValue] pressed: NO];
    }
    [_pressedUIDs removeAllObjects];
    [_boundIDs removeAllObjects];
    [_newIDs removeAllObjects];
    [_localIDs removeAllObjects];
    [_sessionPath release];
    _sessionPath = nil;
}

- (void) closeSession {
    if (_sessionPath == NULL)
        return;
    DBusMessage *call = dbus_message_new_method_call([_portalOwner UTF8String], [_sessionPath UTF8String],
                                                     SESSION_INTERFACE, "Close");
    if (call != NULL) {
        dbus_message_set_no_reply(call, TRUE);
        dbus_connection_send(_bus, call, NULL);
        dbus_message_unref(call);
    }
    [self forgetSession];
}

- (NSString *) nextTokenWithPrefix: (NSString *) prefix {
    return [NSString stringWithFormat: @"%@_%d_%llu", prefix, (int) getpid(), ++_counter];
}

// Sets _requestPath to the path the bus will use for the reply. The unique name has its leading
// colon removed and its dots replaced with underscores, as for all portal handles.
- (BOOL) prepareRequestWithToken: (NSString *) token {
    const char *uniqueName = dbus_bus_get_unique_name(_bus);
    if (uniqueName == NULL || uniqueName[0] != ':')
        return NO;
    NSString *sender = [[NSString stringWithUTF8String: uniqueName + 1]
            stringByReplacingOccurrencesOfString: @"." withString: @"_"];
    [_requestPath release];
    _requestPath = [[NSString stringWithFormat: @REQUEST_PATH_PREFIX "%@/%@", sender, token] retain];
    return YES;
}

- (void) createSession {
    if (_portalOwner == nil) {
        [self startPortal];
        return;
    }
    NSString *handle = [self nextTokenWithPrefix: @"darling_request"];
    NSString *session = [self nextTokenWithPrefix: @"darling_session"];
    if (![self prepareRequestWithToken: handle]) {
        _requestKind = RequestNone;
        return;
    }

    DBusMessage *call = dbus_message_new_method_call([_portalOwner UTF8String], PORTAL_PATH,
                                                     SHORTCUTS_INTERFACE, "CreateSession");
    DBusMessageIter arguments, options;
    const char *handleToken = [handle UTF8String];
    const char *sessionToken = [session UTF8String];
    dbus_message_iter_init_append(call, &arguments);
    dbus_message_iter_open_container(&arguments, DBUS_TYPE_ARRAY, "{sv}", &options);
    appendStringOption(&options, "handle_token", handleToken);
    appendStringOption(&options, "session_handle_token", sessionToken);
    dbus_message_iter_close_container(&arguments, &options);

    DBusError error;
    dbus_error_init(&error);
    DBusMessage *reply = dbus_connection_send_with_reply_and_block(_bus, call, CALL_TIMEOUT_MS,
                                                                   &error);
    dbus_message_unref(call);
    BOOL ok = reply != NULL &&
              dbus_message_get_type(reply) == DBUS_MESSAGE_TYPE_METHOD_RETURN &&
              dbus_message_get_sender(reply) != NULL;
    if (ok) {
        // An older portal may ignore the token: listen to the path it picked instead.
        DBusMessageIter iterator;
        const char *path = NULL;
        if (dbus_message_iter_init(reply, &iterator) &&
            dbus_message_iter_get_arg_type(&iterator) == DBUS_TYPE_OBJECT_PATH) {
            dbus_message_iter_get_basic(&iterator, &path);
            if (path != NULL && ![_requestPath isEqualToString: [NSString stringWithUTF8String: path]]) {
                [_requestPath release];
                _requestPath = [[NSString alloc] initWithUTF8String: path];
            }
        }
        _requestKind = RequestCreateSession;
    } else {
        _requestKind = RequestNone;
        [_requestPath release];
        _requestPath = nil;
    }
    if (reply != NULL)
        dbus_message_unref(reply);
    dbus_error_free(&error);
    [self readQueuedMessages];
}

static void appendShortcut(DBusMessageIter *shortcuts, NSString *identifier, NSString *description,
                           NSString *trigger) {
    const char *identifierUTF8 = [identifier UTF8String];
    DBusMessageIter entry, details;
    dbus_message_iter_open_container(shortcuts, DBUS_TYPE_STRUCT, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &identifierUTF8);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_ARRAY, "{sv}", &details);
    appendStringOption(&details, "description", [description UTF8String]);
    if ([trigger length] > 0)
        appendStringOption(&details, "preferred_trigger", [trigger UTF8String]);
    dbus_message_iter_close_container(&entry, &details);
    dbus_message_iter_close_container(shortcuts, &entry);
}

// A desktop may forget the shortcuts of the app id that BindShortcuts does not name. Those of other
// programs are named with it to keep them; their keys are the stored ones.
//
// The list is never empty: xdg-desktop-portal 1.20 aborts on one. A shortcut without a trigger stands in,
// with an ID of the old form, so that the next BindShortcuts has the desktop forget it as well.
- (void) appendShortcuts: (DBusMessageIter *) arguments onlyListed: (BOOL) onlyListed {
    DBusMessageIter shortcuts;
    BOOL empty = YES;
    dbus_message_iter_open_container(arguments, DBUS_TYPE_ARRAY, "(sa{sv})", &shortcuts);
    NSString *name = [[NSProcessInfo processInfo] processName];
    for (NSString *identifier in [[_hotKeysByShortcutID allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        if (onlyListed && [_listedShortcuts objectForKey: identifier] == nil)
            continue;
        NSDictionary *hotKey = [[_hotKeysByShortcutID objectForKey: identifier] objectAtIndex: 0];
        NSString *trigger = [_connection
                portalTriggerForKeyCode: [[hotKey objectForKey: @"virtualKey"] unsignedShortValue]
                                  flags: [[hotKey objectForKey: @"flags"] unsignedLongLongValue]];
        // The keys tell the hot keys of a program apart; the user may give them others later.
        NSString *description = trigger == nil ? [NSString stringWithFormat: @"%@: hot key", name]
                : [NSString stringWithFormat: @"%@: hot key %@", name, [trigger capitalizedString]];
        appendShortcut(&shortcuts, identifier, description, trigger);
        empty = NO;
    }
    for (NSString *identifier in _listedShortcuts) {
        if (isOwnShortcutID(identifier) || isOldShortcutID(identifier))
            continue;
        NSString *description = [_listedShortcuts objectForKey: identifier];
        appendShortcut(&shortcuts, identifier, [description length] > 0 ? description : identifier, nil);
        empty = NO;
    }
    if (empty)
        appendShortcut(&shortcuts, @PLACEHOLDER_ID, name, nil);
    dbus_message_iter_close_container(arguments, &shortcuts);
}

// ListShortcuts or BindShortcuts of the session. Returns whether an answer will come.
- (BOOL) callWithSession: (const char *) method kind: (int) kind {
    NSString *handle = [self nextTokenWithPrefix: @"darling_request"];
    if (![self prepareRequestWithToken: handle])
        return NO;

    if (_portalOwner == nil)
        return NO;
    DBusMessage *call = dbus_message_new_method_call([_portalOwner UTF8String], PORTAL_PATH,
                                                     SHORTCUTS_INTERFACE, method);
    DBusMessageIter arguments, options;
    const char *session = [_sessionPath UTF8String];
    const char *parentWindow = ""; // no window is known to own a global shortcut
    dbus_message_iter_init_append(call, &arguments);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_OBJECT_PATH, &session);
    if (kind != RequestListShortcuts) {
        [self appendShortcuts: &arguments onlyListed: kind == RequestForgetOldIDs];
        dbus_message_iter_append_basic(&arguments, DBUS_TYPE_STRING, &parentWindow);
    }
    dbus_message_iter_open_container(&arguments, DBUS_TYPE_ARRAY, "{sv}", &options);
    appendStringOption(&options, "handle_token", [handle UTF8String]);
    dbus_message_iter_close_container(&arguments, &options);

    DBusError error;
    dbus_error_init(&error);
    DBusMessage *reply = dbus_connection_send_with_reply_and_block(_bus, call, CALL_TIMEOUT_MS,
                                                                   &error);
    dbus_message_unref(call);
    BOOL ok = reply != NULL &&
              dbus_message_get_type(reply) == DBUS_MESSAGE_TYPE_METHOD_RETURN &&
              dbus_message_get_sender(reply) != NULL;
    if (ok) {
        _requestKind = kind;
    } else {
        [_requestPath release];
        _requestPath = nil;
    }
    if (reply != NULL)
        dbus_message_unref(reply);
    dbus_error_free(&error);
    [self readQueuedMessages];
    return ok;
}

- (void) bindShortcuts {
    if (![self callWithSession: "BindShortcuts" kind: RequestBindShortcuts])
        [self closeSession];
}

// A blocking call (send_with_reply_and_block) reads whatever else the bus has sent into libdbus's
// queue, for example the Response of a request whose call it was waiting for. Those messages
// never make the socket readable again, so look at the queue once the call is over.
- (void) readQueuedMessages {
    [self performSelectorOnMainThread: @selector(readMessages) withObject: nil waitUntilDone: NO];
}

- (void) readMessages {
    if (_bus == NULL)
        return;
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    dbus_connection_read_write(_bus, 0);
    dbus_connection_flush(_bus);
    while (_bus != NULL) {
        DBusMessage *message = dbus_connection_pop_message(_bus);
        if (message == NULL)
            break;
        [self processMessage: message];
        dbus_message_unref(message);
    }
    if (_bus != NULL && !dbus_connection_get_is_connected(_bus))
        [self forgetSession];
    [pool release];
}

- (void) processMessage: (DBusMessage *) message {
    const char *sender = dbus_message_get_sender(message);
    BOOL fromPortal = sender != NULL && _portalOwner != NULL &&
                       strcmp(sender, [_portalOwner UTF8String]) == 0;

    if (dbus_message_is_signal(message, REQUEST_INTERFACE, "Response") &&
        fromPortal && _requestPath != NULL &&
        dbus_message_get_path(message) != NULL &&
        strcmp(dbus_message_get_path(message), [_requestPath UTF8String]) == 0) {
        DBusMessageIter iterator;
        dbus_uint32_t response = 2;
        if (dbus_message_iter_init(message, &iterator) &&
            dbus_message_iter_get_arg_type(&iterator) == DBUS_TYPE_UINT32)
            dbus_message_iter_get_basic(&iterator, &response);
        int kind = _requestKind;
        [_requestPath release];
        _requestPath = nil;
        _requestKind = RequestNone;

        if (response == 0 && kind == RequestCreateSession &&
            dbus_message_iter_next(&iterator) &&
            dbus_message_iter_get_arg_type(&iterator) == DBUS_TYPE_ARRAY) {
            NSString *handle = copyStringFromDict(&iterator, "session_handle");
            if ([handle length] > 0) {
                [_sessionPath release];
                _sessionPath = [handle retain];
            }
        }
        NSMutableDictionary *descriptions = [NSMutableDictionary dictionary];
        NSMutableSet *withKey = [NSMutableSet set];
        if (response == 0 && (kind == RequestListShortcuts || kind == RequestBindShortcuts) &&
            dbus_message_iter_next(&iterator))
            collectResponseShortcuts(&iterator, descriptions, withKey);
        if (kind == RequestListShortcuts) {
            [_listedShortcuts release];
            _listedShortcuts = [descriptions retain];
        }
        if (kind == RequestForgetOldIDs)
            _forgotOldIDs = YES;
        if (kind == RequestBindShortcuts) {
            // For a shortcut that it did not have before, the desktop may name the trigger that was asked
            // for, even if another shortcut has the key: xdg-desktop-portal-kde 6.3 does.
            for (NSString *identifier in descriptions) {
                if ([_listedShortcuts objectForKey: identifier] == nil) {
                    [_newIDs addObject: identifier];
                    [withKey removeObject: identifier];
                }
            }
            [self setBoundShortcuts: descriptions withKey: withKey];
        }
        if (response != 0 && (kind == RequestCreateSession || kind == RequestBindShortcuts))
            [self closeSession];
        if (_restartRequested || kind == RequestForgetOldIDs) {
            _restartRequested = NO;
            [self rebuildSession];
        } else if (_sessionPath != nil && kind == RequestCreateSession) {
            if (![self callWithSession: "ListShortcuts" kind: RequestListShortcuts])
                [self bindShortcuts];
        } else if (_sessionPath != nil && kind == RequestListShortcuts) {
            // A shortcut with an old ID may have the key that one with a new ID asks for, and the desktop
            // would store the new one without a key. So it forgets the old ones in a session of their own.
            BOOL forget = NO;
            for (NSString *identifier in _listedShortcuts) {
                if (isOldShortcutID(identifier) && ![identifier isEqualToString: @PLACEHOLDER_ID])
                    forget = !_forgotOldIDs;
            }
            if (!forget || ![self callWithSession: "BindShortcuts" kind: RequestForgetOldIDs])
                [self bindShortcuts];
        }
        return;
    }

    if (fromPortal &&
        (dbus_message_is_signal(message, SHORTCUTS_INTERFACE, "Activated") ||
         dbus_message_is_signal(message, SHORTCUTS_INTERFACE, "Deactivated"))) {
        BOOL pressed = dbus_message_is_signal(message, SHORTCUTS_INTERFACE, "Activated");
        DBusMessageIter iterator;
        const char *session = NULL, *identifier = NULL;
        if (dbus_message_iter_init(message, &iterator) &&
            dbus_message_iter_get_arg_type(&iterator) == DBUS_TYPE_OBJECT_PATH)
            dbus_message_iter_get_basic(&iterator, &session);
        if (dbus_message_iter_next(&iterator) &&
            dbus_message_iter_get_arg_type(&iterator) == DBUS_TYPE_STRING)
            dbus_message_iter_get_basic(&iterator, &identifier);
        if (session == NULL || _sessionPath == NULL ||
            strcmp(session, [_sessionPath UTF8String]) != 0 || identifier == NULL)
            return;
        // The program may change its hot keys when it gets one.
        NSString *shortcut = [NSString stringWithUTF8String: identifier];
        NSArray *hotKeys = [_hotKeysByShortcutID objectForKey: shortcut];
        if (pressed && ![self takesPressOfShortcut: shortcut])
            return;
        for (NSDictionary *hotKey in [[hotKeys retain] autorelease]) {
            NSNumber *uid = [hotKey objectForKey: @"uid"];
            // A press the desktop already reported, or a release without a press.
            if ([_pressedUIDs containsObject: uid] == pressed)
                continue;
            if (pressed)
                [_pressedUIDs addObject: uid];
            else
                [_pressedUIDs removeObject: uid];
            [_connection postPortalHotKeyEventForUID: [uid intValue] pressed: pressed];
        }
        return;
    }

    if (fromPortal && dbus_message_is_signal(message, SHORTCUTS_INTERFACE, "ShortcutsChanged")) {
        DBusMessageIter iterator;
        const char *session = NULL;
        if (dbus_message_iter_init(message, &iterator) &&
            dbus_message_iter_get_arg_type(&iterator) == DBUS_TYPE_OBJECT_PATH)
            dbus_message_iter_get_basic(&iterator, &session);
        if (session == NULL || _sessionPath == NULL ||
            strcmp(session, [_sessionPath UTF8String]) != 0 ||
            !dbus_message_iter_next(&iterator))
            return;
        NSMutableDictionary *descriptions = [NSMutableDictionary dictionary];
        NSMutableSet *withKey = [NSMutableSet set];
        collectShortcuts(&iterator, descriptions, withKey);
        // The signal may describe only the shortcuts that changed; keep every binding already
        // known to be active unless the session itself goes away.
        [self setBoundShortcuts: descriptions withKey: withKey];
        return;
    }

    if (fromPortal && dbus_message_is_signal(message, SESSION_INTERFACE, "Closed") &&
        dbus_message_get_path(message) != NULL && _sessionPath != NULL &&
        strcmp(dbus_message_get_path(message), [_sessionPath UTF8String]) == 0) {
        [self forgetSession];
        return;
    }

    if (dbus_message_is_signal(message, BUS_NAME, "NameOwnerChanged")) {
        DBusMessageIter iterator;
        const char *name = NULL, *oldOwner = NULL, *newOwner = NULL;
        if (dbus_message_iter_init(message, &iterator) &&
            dbus_message_iter_get_arg_type(&iterator) == DBUS_TYPE_STRING)
            dbus_message_iter_get_basic(&iterator, &name);
        if (name == NULL || strcmp(name, PORTAL_NAME) != 0 ||
            !dbus_message_iter_next(&iterator) ||
            dbus_message_iter_get_arg_type(&iterator) != DBUS_TYPE_STRING)
            return;
        dbus_message_iter_get_basic(&iterator, &oldOwner);
        if (!dbus_message_iter_next(&iterator) ||
            dbus_message_iter_get_arg_type(&iterator) != DBUS_TYPE_STRING)
            return;
        dbus_message_iter_get_basic(&iterator, &newOwner);
        if (newOwner == NULL)
            return;
        [_portalOwner release];
        _portalOwner = newOwner[0] == '\0'
                ? nil : [[NSString alloc] initWithUTF8String: newOwner];
        [_requestPath release];
        _requestPath = nil;
        _requestKind = RequestNone;
        _restartRequested = NO;
        [self forgetSession];

        // If this program's calls are what ends the portal, it must not go on with them.
        if (oldOwner[0] != '\0') {
            CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
            if (now - _firstLoss > LOSSES_PERIOD) {
                _firstLoss = now;
                _losses = 0;
            }
            if (++_losses == MAX_LOSSES) {
                [self invalidate];
                return;
            }
        }
        if (_portalOwner == nil && [_hotKeysByShortcutID count] > 0)
            [self startPortal];
        if (_portalOwner != nil) {
            // The portal documents re-registering when its service restarts.
            [self registerAppID];
            [self hotKeysDidChange];
        }
    }
}

@end
