// CFLAGS: -DDARLING=1 -framework CoreGraphics -framework CoreFoundation
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

extern CFDictionaryRef CGSSessionCopyCurrentSessionProperties(void);

static void compare(const void *key, const void *value, void *context) {
    const void *other = CFDictionaryGetValue(((CFDictionaryRef *) context)[0], key);
    if (other == NULL || !CFEqual(other, value)) ((CFDictionaryRef *) context)[1] = NULL;
}

// The private session dictionary has every entry of the public one, also on macOS 26. On a Mac leave out
// -DDARLING=1; it needs a GUI session.
int main(void) {
#ifdef DARLING
    unsetenv("DISPLAY");
    unsetenv("WAYLAND_DISPLAY");
    EXPECT(CGSSessionCopyCurrentSessionProperties() == NULL, "NULL without a window server");
    setenv("DISPLAY", ":250", 1); // never connected to
#endif
    CFDictionaryRef properties = CGSSessionCopyCurrentSessionProperties(), session = CGSessionCopyCurrentDictionary();
    EXPECT(properties != NULL && session != NULL, "both dictionaries exist");
    EXPECT(CFGetTypeID(properties) == CFDictionaryGetTypeID(), "the properties are a dictionary");
    EXPECT(CFDictionaryGetCount(session) > 0, "the session has entries");
    CFDictionaryRef context[2] = {properties, session};
    CFDictionaryApplyFunction(session, compare, context);
    EXPECT(context[1] != NULL, "the entries of the public dictionary are there with equal values");
    CFRelease(properties);
    CFRelease(session);
    printf("PASS: CGSSessionCopyCurrentSessionProperties\n");
    return 0;
}
