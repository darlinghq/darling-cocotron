// Copyright (C) 2027 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// A window asks the window system for a dark title bar while its effective appearance is dark, and takes the request back
// when it is light again. On X11 the request is two properties of the window, which the program reads back itself:
// _GTK_THEME_VARIANT ("dark") and _KDE_NET_WM_COLOR_SCHEME (the path of a colour scheme of KDE, when the host has it). On Wayland it goes to a compositor
// that has KDE's server-decoration-palette protocol; AppKit/Wayland.backend/tests/wayland-window-placement.sh
// runs the program against one that reports it (scenario dark-frame). On any other compositor the program only checks that nothing breaks.
// The title of the window tells the stage: dark-frame-<stage>.
// Usage: appkit-window-dark-frame [seconds per stage]
#import <AppKit/AppKit.h>
#include <dlfcn.h>

static int failures;
static double seconds = 0.3;
static NSWindow *window;

static NSString *property(const char *name) {
    void *(*nativeDisplay)(void) = dlsym(RTLD_DEFAULT, "_CGSNativeConnectionDisplay");
    unsigned long (*internAtom)(void *, const char *, int) = dlsym(RTLD_DEFAULT, "XInternAtom");
    int (*getProperty)(void *, unsigned long, unsigned long, long, long, int, unsigned long, unsigned long *, int *,
                       unsigned long *, unsigned long *, unsigned char **) = dlsym(RTLD_DEFAULT, "XGetWindowProperty");
    unsigned long type, count, rest;
    int format;
    unsigned char *data = NULL;

    void *(*nativeWindow)(int, unsigned) = dlsym(RTLD_DEFAULT, "_CGSNativeWindowForID");
    int (*connection)(void) = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
    unsigned long id = (unsigned long) nativeWindow(connection(), (unsigned) [window windowNumber]);

    if (getProperty(nativeDisplay(), id, internAtom(nativeDisplay(), name, 0), 0, 64, 0, 0,
                    &type, &format, &count, &rest, &data) != 0 || data == NULL || format != 8)
        return nil;
    return [[[NSString alloc] initWithBytes: data length: count encoding: NSUTF8StringEncoding] autorelease];
}

static void stage(const char *name, BOOL x11, BOOL dark) {
    [window setTitle: [NSString stringWithFormat: @"dark-frame-%s", name]];
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: until inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
    if (x11) {
        NSString *variant = property("_GTK_THEME_VARIANT"), *scheme = property("_KDE_NET_WM_COLOR_SCHEME");
        BOOL ok = dark ? [variant isEqualToString: @"dark"] : variant == nil && scheme == nil;
        if (dark && scheme != nil)
            ok = ok && [scheme hasSuffix: @"/color-schemes/BreezeDark.colors"] &&
                 [[NSFileManager defaultManager] fileExistsAtPath: [@"/Volumes/SystemRoot" stringByAppendingString: scheme]];
        else if (dark)
            ok = ok && ![[NSFileManager defaultManager]
                fileExistsAtPath: @"/Volumes/SystemRoot/usr/share/color-schemes/BreezeDark.colors"];
        if (!ok)
            failures++;
        printf("%s: %s: variant %s, scheme %s\n", ok ? "PASS" : "FAIL", name, variant ? [variant UTF8String] : "none",
               scheme ? [scheme UTF8String] : "none");
    } else
        printf("STAGE %s\n", name);
    fflush(stdout);
}

static NSWindow *makeWindow(void) {
    return [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 320, 160)
                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                         backing: NSBackingStoreBuffered defer: NO];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1)
            seconds = atof(argv[1]);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSAppearance *aqua = [NSAppearance appearanceNamed: NSAppearanceNameAqua];
        NSAppearance *dark = [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua];
        BOOL x11 = [NSStringFromClass([[NSClassFromString(@"NSDisplay") performSelector: @selector(currentDisplay)] class])
            isEqualToString: @"X11Display"];

        [NSApp setAppearance: aqua];
        window = makeWindow();
        [window setTitle: @"dark-frame-light"];
        [window makeKeyAndOrderFront: nil];
        stage("light", x11, NO);
        [window setAppearance: dark];
        stage("dark", x11, YES);
        [window setAppearance: nil];
        stage("light-again", x11, NO);
        [NSApp setAppearance: dark];
        stage("application-dark", x11, YES);
        // An appearance of the window's own counts, not the application's.
        [window setAppearance: aqua];
        stage("own-light", x11, NO);
        [window setAppearance: nil];
        [window orderOut: nil];
        stage("hidden", x11, YES);
        [window makeKeyAndOrderFront: nil];
        stage("shown-again", x11, YES);
        [window close];

        window = makeWindow();
        [window setTitle: @"dark-frame-new"];
        [window makeKeyAndOrderFront: nil];
        stage("new", x11, YES);
        printf("RESULT failures=%d\n", failures);
    }
    return failures != 0;
}
