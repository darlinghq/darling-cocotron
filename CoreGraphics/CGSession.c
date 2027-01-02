/*
 This file is part of Darling.

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#include <CoreGraphics/CGSession.h>
#include <CoreGraphics/CGSHostSession.h>

#include <pwd.h>
#include <stdlib.h>
#include <unistd.h>

// Whether the session has a window server; the X11 and Wayland backends look at the same two
// variables. Asking does not connect to it.
static int inGUISession(void) {
    const char *x11 = _CGSHostSessionVariable("DISPLAY"), *wayland = _CGSHostSessionVariable("WAYLAND_DISPLAY");
    return (x11 != NULL && x11[0] != '\0') || (wayland != NULL && wayland[0] != '\0');
}

static void setNumber(CFMutableDictionaryRef dictionary, CFStringRef key, long long value) {
    CFNumberRef number = CFNumberCreate(NULL, kCFNumberLongLongType, &value);
    CFDictionarySetValue(dictionary, key, number);
    CFRelease(number);
}

CFDictionaryRef CGSessionCopyCurrentDictionary(void) {
    if (!inGUISession())
        return NULL;

    CFMutableDictionaryRef session = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
            &kCFTypeDictionaryValueCallBacks);
    uid_t uid = getuid();
    setNumber(session, kCGSessionUserIDKey, uid);

    // Without a passwd entry the key is left out: there is no name to report.
    struct passwd entry, *found = NULL;
    char buffer[4096];
    if (getpwuid_r(uid, &entry, buffer, sizeof(buffer), &found) == 0 && found != NULL) {
        CFStringRef name = CFStringCreateWithCString(NULL, found->pw_name, kCFStringEncodingUTF8);
        if (name != NULL) {
            CFDictionarySetValue(session, kCGSessionUserNameKey, name);
            CFRelease(name);
        }
    }

    // A container has one console and one logged in user, whose session is the one on it.
    // kCGSessionConsoleSetKey is left out: the dictionary of a GUI session on macOS 26.7.3 does not
    // have it, nor does the one macOS 10.14.4 returns. Test: coregraphics-session-dictionary.c.
    CFDictionarySetValue(session, kCGSessionOnConsoleKey, kCFBooleanTrue);
    CFDictionarySetValue(session, kCGSessionLoginDoneKey, kCFBooleanTrue);
    return session;
}
