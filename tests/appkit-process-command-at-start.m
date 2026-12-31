/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// A quit request reaches an application that has only just become a running application: -[NSRunningApplication
// terminate] is sent as soon as +runningApplicationWithProcessIdentifier: finds it, while it is still starting. Ten
// applications, one after the other; one that does not get the request ends after 5 seconds with status 3.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n. Needs a window system session (X11 or Wayland, as selected by
// DARLING_APPKIT_BACKEND).
#import <AppKit/AppKit.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static void giveUp(int signal) {
    _exit(3);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "application") == 0) {
            signal(SIGALRM, giveUp);
            alarm(5);
            [NSApplication sharedApplication];
            [NSApp run];
            return 4;
        }

        int failures = 0;
        for (int i = 0; i < 10; i++) {
            pid_t child = fork();
            if (child == 0) {
                execl([[[NSBundle mainBundle] executablePath] fileSystemRepresentation], argv[0], "application", (char *) NULL);
                _exit(127);
            }

            int status = 0;
            BOOL sent = NO, ended = NO;
            while (!sent && !(ended = waitpid(child, &status, WNOHANG) == child)) {
                @autoreleasepool {
                    sent = [[NSRunningApplication runningApplicationWithProcessIdentifier: child] terminate];
                }
                usleep(100);
            }
            if (!ended)
                waitpid(child, &status, 0);
            BOOL passed = sent && WIFEXITED(status) && WEXITSTATUS(status) == 0;
            printf("%s application %d: %s, %s %d\n", passed ? "PASS" : "FAIL", i, sent ? "request sent" : "no request sent",
                   WIFEXITED(status) ? "status" : "signal", WIFEXITED(status) ? WEXITSTATUS(status) : WTERMSIG(status));
            failures += !passed;
        }
        if (failures == 0)
            printf("ALL PASSED\n");
        else
            printf("FAILED %d\n", failures);
        return failures != 0;
    }
}
