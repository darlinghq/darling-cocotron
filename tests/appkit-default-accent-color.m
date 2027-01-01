// CFLAGS: -framework AppKit
// Copyright (C) 2026 Darling Developers
// NSColorControlAccentIsDefaultColor, which Freeform imports, for each kind of preference value. Values given as arguments
// come before the user's own, so nothing is stored; a space keeps "-1" from being a name. Also passes on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <spawn.h>
#include <sys/wait.h>

BOOL NSColorControlAccentIsDefaultColor(void);
extern char **environ;

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1) {
            NSColor *accent = [[NSColor controlAccentColor] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
            NSColor *ring = [[NSColor keyboardFocusIndicatorColor] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
            BOOL graphite = fabs([accent redComponent] - [accent blueComponent]) < 0.03;
            if (graphite != (fabs([ring redComponent] - [ring blueComponent]) < 0.03))
                return 1;
            return 10 + (NSColorControlAccentIsDefaultColor() ? 1 : 0) + (graphite ? 2 : 0);
        }
        static const struct {
            const char *key, *value;
            int isDefault, isGraphite;
        } rows[] = {
            {"-AppleAccentColor", " -2", 1, 0}, {"-AppleAccentColor", " -1", 0, 1}, {"-AppleAccentColor", "0", 0, 0},
            {"-AppleAccentColor", "4", 0, 0}, {"-AppleAccentColor", "6", 0, 0}, {"-AppleAccentColor", "7", 1, 0},
            {"-AppleAccentColor", "x", 0, 0}, {"-AppleAquaColorVariant", "6", 0, 1}, {"-AppleAquaColorVariant", "1", 1, 0},
        };
        int failures = 0;
        id chosen = [[NSUserDefaults standardUserDefaults] objectForKey: @"AppleAccentColor"];
        for (size_t i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
            if (chosen && !strcmp(rows[i].key, "-AppleAquaColorVariant"))
                continue; // the user's accent comes first
            char *arguments[] = {argv[0], (char *) rows[i].key, (char *) rows[i].value, NULL};
            pid_t child;
            int status = 0;
            if (posix_spawn(&child, argv[0], NULL, NULL, arguments, environ) != 0 || waitpid(child, &status, 0) != child ||
                !WIFEXITED(status) || WEXITSTATUS(status) != 10 + rows[i].isDefault + 2 * rows[i].isGraphite) {
                printf("FAIL %s %s: status 0x%x\n", rows[i].key, rows[i].value, status);
                failures++;
            }
        }
        puts(failures ? "FAILED" : "PASS");
        return failures != 0;
    }
}
