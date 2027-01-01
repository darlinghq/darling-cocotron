// Copyright (C) 2026 Lubos Dolezel
//
// The setting of the look of the controls, DarlingControlLook: the default look is that of Mojave, "rounded" chooses that
// of macOS 27, the program's own value wins over the one for all programs (domain org.darlinghq.AppKit), and an unknown
// value means the default. A program reads the setting once, so every case runs in a process of its own.
#import <AppKit/AppKit.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

typedef struct {
    const char *own, *all; // NULL: not set, "#": a number
    int rounded;
} Case;

static const Case cases[] = {
    {NULL, NULL, 0},
    {"rounded", NULL, 1},
    {NULL, "rounded", 1},
    {"standard", "rounded", 0},
    {"rounded", "standard", 1},
    {"standard", NULL, 0},
    {"no such look", NULL, 0},
    {NULL, "no such look", 0},
    {"no such look", "rounded", 0},
    {"#", NULL, 0},
    {NULL, "#", 0},
};
enum { CaseCount = sizeof(cases) / sizeof(cases[0]) };

static void set(const char *value, CFStringRef domain) {
    id object = nil;

    if (value != NULL)
        object = value[0] == '#' ? (id) [NSNumber numberWithInt: 1] : (id) [NSString stringWithUTF8String: value];
    CFPreferencesSetAppValue(CFSTR("DarlingControlLook"), (CFPropertyListRef) object, domain);
}

// The bezel of a push button is opaque white in the look of Mojave and translucent black in the other one.
static int runCase(const Case *c) {
    set(c->own, kCFPreferencesCurrentApplication);
    set(c->all, CFSTR("org.darlinghq.AppKit"));
    [NSApplication sharedApplication];

    NSRect frame = NSMakeRect(0, 0, 100, 32);
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: YES];
    [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
    NSButton *button = [[NSButton alloc] initWithFrame: frame];
    [button setBezelStyle: NSBezelStyleRounded];
    [button setTitle: @""];
    [[window contentView] addSubview: button];

    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                    pixelsWide: 100
                                                                    pixelsHigh: 32
                                                                 bitsPerSample: 8
                                                               samplesPerPixel: 4
                                                                      hasAlpha: YES
                                                                      isPlanar: NO
                                                                colorSpaceName: NSDeviceRGBColorSpace
                                                                   bytesPerRow: 0
                                                                  bitsPerPixel: 0];
    [button cacheDisplayInRect: frame toBitmapImageRep: rep];
    double alpha = [[rep colorAtX: 50 y: 14] alphaComponent];
    int rounded = alpha > 0.02 && alpha < 0.5, standard = alpha > 0.98;

    if (c->rounded ? rounded : standard)
        return 0;
    fprintf(stderr, "FAIL: own value %s, value for all %s: expected the %s look, the bezel has alpha %.2f\n",
            c->own ? c->own : "none", c->all ? c->all : "none", c->rounded ? "rounded" : "default", alpha);
    return 1;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1) {
            int status = runCase(&cases[atoi(argv[1])]);

            fflush(NULL);
            _exit(status);
        }

        // AppKit can write the values of a child to disk: what was set before is put back at the end
        CFStringRef key = CFSTR("DarlingControlLook"), all = CFSTR("org.darlinghq.AppKit");
        CFPropertyListRef before = CFPreferencesCopyValue(key, all, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        int failures = 0;

        for (int i = 0; i < CaseCount; i++) {
            char number[8];
            char *arguments[] = {argv[0], number, NULL};
            pid_t pid;
            int status = -1;

            snprintf(number, sizeof(number), "%d", i);
            if (posix_spawn(&pid, argv[0], NULL, NULL, arguments, environ) != 0 || waitpid(pid, &status, 0) != pid || status != 0) {
                fprintf(stderr, "case %d failed (status %d)\n", i, status);
                failures++;
            }
        }
        CFPreferencesSetAppValue(key, NULL, kCFPreferencesCurrentApplication);
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
        CFPreferencesSetAppValue(key, before, all);
        CFPreferencesAppSynchronize(all);

        printf(failures ? "FAILED: %d cases\n" : "OK\n", failures);
        return failures != 0;
    }
}
