// CFLAGS: -framework CoreGraphics -framework CoreFoundation
#include <CoreGraphics/CoreGraphics.h>
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

static long long number(CFDictionaryRef session, CFStringRef key) {
    CFTypeRef value = CFDictionaryGetValue(session, key);
    long long result = -1;
    if (value == NULL || CFGetTypeID(value) != CFNumberGetTypeID()
            || !CFNumberGetValue((CFNumberRef) value, kCFNumberLongLongType, &result))
        return -1;
    return result;
}

// CGSessionCopyCurrentDictionary and its keys, as CGSession.h of the public SDK declares them. The
// display named here does not exist: the call has to answer from the environment without connecting.
int main(void) {
    EXPECT(CFEqual(kCGSessionUserIDKey, CFSTR("kCGSSessionUserIDKey")), "user id key");
    EXPECT(CFEqual(kCGSessionUserNameKey, CFSTR("kCGSSessionUserNameKey")), "user name key");
    EXPECT(CFEqual(kCGSessionConsoleSetKey, CFSTR("kCGSSessionConsoleSetKey")), "console set key");
    EXPECT(CFEqual(kCGSessionOnConsoleKey, CFSTR("kCGSSessionOnConsoleKey")), "on console key");
    EXPECT(CFEqual(kCGSessionLoginDoneKey, CFSTR("kCGSessionLoginDoneKey")), "login done key");

    unsetenv("DISPLAY");
    unsetenv("WAYLAND_DISPLAY");
    EXPECT(CGSessionCopyCurrentDictionary() == NULL, "NULL without a window server");
    setenv("DISPLAY", "", 1);
    EXPECT(CGSessionCopyCurrentDictionary() == NULL, "NULL with an empty DISPLAY");

    const char *variables[] = {"DISPLAY", "WAYLAND_DISPLAY"};
    for (int i = 0; i < 2; i++) {
        unsetenv("DISPLAY");
        unsetenv("WAYLAND_DISPLAY");
        setenv(variables[i], i == 0 ? ":250" : "no-such-socket", 1);

        CFDictionaryRef session = CGSessionCopyCurrentDictionary();
        EXPECT(session != NULL, "a session when a window server is named");
        EXPECT(number(session, kCGSessionUserIDKey) == (long long) getuid(), "the user id is the caller's");
        EXPECT(!CFDictionaryContainsKey(session, kCGSessionConsoleSetKey), "no console set, as on macOS");
        EXPECT(CFDictionaryGetValue(session, kCGSessionOnConsoleKey) == kCFBooleanTrue, "on console");
        EXPECT(CFDictionaryGetValue(session, kCGSessionLoginDoneKey) == kCFBooleanTrue, "login done");

        struct passwd *user = getpwuid(getuid());
        EXPECT(user != NULL, "the guest's user has a passwd entry");
        CFTypeRef name = CFDictionaryGetValue(session, kCGSessionUserNameKey);
        char buffer[256];
        EXPECT(name != NULL && CFGetTypeID(name) == CFStringGetTypeID()
                && CFStringGetCString((CFStringRef) name, buffer, sizeof(buffer), kCFStringEncodingUTF8)
                && strcmp(buffer, user->pw_name) == 0, "the user name is the caller's");
        CFRelease(session);
    }
    printf("PASS: CGSessionCopyCurrentDictionary\n");
    return 0;
}
