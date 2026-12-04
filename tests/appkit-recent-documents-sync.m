/* Copyright (c) 2026 Darling Developers

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
 the Software, and to permit persons to whom the Software is furnished to do so,
 subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
 FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
 COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
 IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
 CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/AppKit.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL runChild(char *prog, char *arg1, char *arg2) {
    pid_t pid = -1;
    char *childArgv[] = { prog, arg1, arg2, NULL };
    int sp = posix_spawn(&pid, prog, NULL, NULL, childArgv, environ);
    if (sp != 0 || pid <= 0)
        return NO;
    int status = 0;
    return waitpid(pid, &status, 0) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

int main(int argc, char **argv) {
    NSString *quitKey = @"PR31QuitSyncTestKey";
    NSString *quitVal = @"persisted-on-terminate";

    if (argc > 1 && strcmp(argv[1], "--child-clear") == 0) {
        @autoreleasepool {
            [NSApplication sharedApplication];
            [[NSDocumentController sharedDocumentController] clearRecentDocuments: nil];
            _exit(0);
        }
    }
    if (argc > 2 && strcmp(argv[1], "--child-note") == 0) {
        @autoreleasepool {
            [NSApplication sharedApplication];
            NSString *path = [NSString stringWithUTF8String: argv[2]];
            [[NSDocumentController sharedDocumentController] noteNewRecentDocumentURL: [NSURL fileURLWithPath: path]];
            _exit(0);
        }
    }
    if (argc > 1 && strcmp(argv[1], "--child-quit") == 0) {
        @autoreleasepool {
            [NSApplication sharedApplication];
            [[NSUserDefaults standardUserDefaults] setObject: quitVal forKey: quitKey];
            [NSApp replyToApplicationShouldTerminate: YES];
            _exit(99);
        }
    }

    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        id saved = [[defaults objectForKey: @"NSRecentDocumentPaths"] retain];

        // Seed an entry on disk first so clearRecentDocuments: has a real change to flush
        [defaults setObject: [NSArray arrayWithObject: @"/tmp/pr31_seed.txt"] forKey: @"NSRecentDocumentPaths"];
        [defaults synchronize];

        // Child clears recent documents and exits via _exit(0); parent verifies disk state
        CHECK(runChild(argv[0], "--child-clear", NULL));
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
        CFPropertyListRef cleared = CFPreferencesCopyAppValue(CFSTR("NSRecentDocumentPaths"), kCFPreferencesCurrentApplication);
        CHECK(cleared != NULL && CFGetTypeID(cleared) == CFArrayGetTypeID() && CFArrayGetCount((CFArrayRef) cleared) == 0);
        if (cleared)
            CFRelease(cleared);

        // Child notes a recent document URL and exits via _exit(0); parent verifies disk state
        char docPathCStr[] = "/tmp/pr31_recent_sync_doc.txt";
        NSString *docPath = [NSString stringWithUTF8String: docPathCStr];
        CHECK(runChild(argv[0], "--child-note", docPathCStr));
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
        CFPropertyListRef noted = CFPreferencesCopyAppValue(CFSTR("NSRecentDocumentPaths"), kCFPreferencesCurrentApplication);
        CHECK(noted != NULL && CFGetTypeID(noted) == CFArrayGetTypeID() && CFArrayGetCount((CFArrayRef) noted) >= 1);
        if (noted && CFGetTypeID(noted) == CFArrayGetTypeID() && CFArrayGetCount((CFArrayRef) noted) >= 1) {
            NSString *first = (NSString *) CFArrayGetValueAtIndex((CFArrayRef) noted, 0);
            CHECK([first isEqualToString: docPath]);
        }
        if (noted)
            CFRelease(noted);

        // Child sets a default and calls replyToApplicationShouldTerminate:YES; parent verifies disk state
        [defaults removeObjectForKey: quitKey];
        [defaults synchronize];

        CHECK(runChild(argv[0], "--child-quit", NULL));
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
        CFPropertyListRef persisted = CFPreferencesCopyAppValue((CFStringRef) quitKey, kCFPreferencesCurrentApplication);
        CHECK(persisted != NULL && [(id) persisted isEqual: quitVal]);
        if (persisted)
            CFRelease(persisted);
        [defaults removeObjectForKey: quitKey];

        if (saved != nil)
            [defaults setObject: saved forKey: @"NSRecentDocumentPaths"];
        else
            [defaults removeObjectForKey: @"NSRecentDocumentPaths"];
        [defaults synchronize];
        [saved release];
    }
    if (failures == 0)
        printf("PASS: appkit-recent-documents-sync\n");
    return failures ? 1 : 0;
}
