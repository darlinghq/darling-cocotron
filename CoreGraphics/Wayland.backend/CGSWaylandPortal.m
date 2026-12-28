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

#import "CGSWaylandPortal.h"
#import "DarlingSessionBusAddress.h"
#import <CoreFoundation/CFPreferences.h>
#import <Foundation/NSProcessInfo.h>
#import <Foundation/NSString.h>

#define PORTAL_NAME "org.freedesktop.portal.Desktop"
#define PORTAL_PATH "/org/freedesktop/portal/desktop"
#define REGISTRY_INTERFACE "org.freedesktop.host.portal.Registry"
#define CALL_TIMEOUT_MS 5000

DBusConnection *CGSWaylandPortalConnect(void) {
    NSString *address = DarlingPortalSessionBusAddress();
    DBusConnection *connection = address != nil ? dbus_connection_open_private([address UTF8String], NULL) : NULL;
    if (connection == NULL)
        return NULL;
    if (!dbus_bus_register(connection, NULL)) {
        dbus_connection_close(connection);
        dbus_connection_unref(connection);
        return NULL;
    }
    dbus_connection_set_exit_on_disconnect(connection, FALSE);
    return connection;
}

// The application id is used by newer portals to associate the bindings with the app. A preference
// lets a desktop supply the basename of a .desktop file; otherwise the process name is used. This
// is only an association: it does not change which Carbon APIs the process may call.
static NSString *appID(void) {
    CFStringRef preferred = CFPreferencesCopyAppValue(CFSTR("PortalAppID"),
                                                      CFSTR("org.darlinghq.CoreGraphics"));
    NSString *result = [(NSString *) preferred autorelease];
    if ([result length] > 0)
        return result;

    NSString *processName = [[NSProcessInfo processInfo] processName];
    NSMutableString *name = [NSMutableString string];
    for (NSUInteger i = 0; i < [processName length]; i++) {
        unichar c = [processName characterAtIndex: i];
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
            (c >= '0' && c <= '9') || c == '_' || c == '-')
            [name appendFormat: @"%C", c];
    }
    return [name length] > 0 ? name : @"darling";
}

DBusMessage *CGSWaylandPortalRegister(DBusConnection *bus) {
    DBusMessage *call = dbus_message_new_method_call(PORTAL_NAME, PORTAL_PATH, REGISTRY_INTERFACE, "Register");
    if (call == NULL)
        return NULL;
    DBusMessageIter arguments, options;
    const char *value = [appID() UTF8String];
    dbus_message_iter_init_append(call, &arguments);
    dbus_message_iter_append_basic(&arguments, DBUS_TYPE_STRING, &value);
    dbus_message_iter_open_container(&arguments, DBUS_TYPE_ARRAY, "{sv}", &options);
    dbus_message_iter_close_container(&arguments, &options);
    DBusMessage *reply = dbus_connection_send_with_reply_and_block(bus, call, CALL_TIMEOUT_MS, NULL);
    dbus_message_unref(call);
    return reply;
}
