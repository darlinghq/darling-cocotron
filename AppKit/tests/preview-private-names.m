/*
 Copyright (C) 2027 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <mach-o/getsect.h>
#include <pthread.h>
#include <stdio.h>

// Private AppKit names that stock Preview imports. Creates NSApplication, so it needs a display server.
static int failures;
static NSRecursiveLock *globalLock;

static void expect(BOOL ok, const char *what) {
    if (!ok) ++failures;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
}

// Whether the address is in the code of the image that contains it.
static BOOL isCode(const void *address) {
#ifdef __LP64__
    typedef struct mach_header_64 Header;
#else
    typedef struct mach_header Header;
#endif
    Dl_info image;
    unsigned long size = 0;
    const uint8_t *text;

    if (dladdr(address, &image) == 0)
        return YES;
    text = (const uint8_t *) getsectiondata((const Header *) image.dli_fbase, "__TEXT", "__text", &size);
    return text == NULL || ((const uint8_t *) address >= text && (const uint8_t *) address < text + size);
}

static void *tryFromAnotherThread(void *result) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    *(BOOL *) result = [globalLock tryLock];
    if (*(BOOL *) result)
        [globalLock unlock];
    [pool drain];
    return NULL;
}

static BOOL anotherThreadGetsTheLock(void) {
    pthread_t thread;
    BOOL taken = NO;

    if (pthread_create(&thread, NULL, tryFromAnotherThread, &taken) != 0) {
        expect(NO, "a thread starts");
        return NO;
    }
    pthread_join(thread, NULL);
    return taken;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    Class background = NSClassFromString(@"NSScreenBackgroundView");
    NSRecursiveLock **variable = (NSRecursiveLock **) dlsym(RTLD_DEFAULT, "_NSAppKitGlobalLock");

    expect(background != Nil && [background isSubclassOfClass: [NSView class]], "NSScreenBackgroundView is a view class");
    expect(variable != NULL && !isCode(variable), "_NSAppKitGlobalLock is exported data");
    if (failures == 0) {
        expect(*variable == nil, "it is nil before +sharedApplication");
        [NSApplication sharedApplication];
        globalLock = *variable;
        expect([globalLock isKindOfClass: [NSRecursiveLock class]], "it holds a recursive lock afterwards");
        [NSApplication sharedApplication];
        expect(*variable == globalLock, "a second call leaves the same lock");
        [globalLock lock];
        expect(!anotherThreadGetsTheLock(), "another thread does not get a held lock");
        [globalLock unlock];
        expect(anotherThreadGetsTheLock(), "another thread gets a released lock");
    }
    [pool drain];
    return failures != 0;
}
