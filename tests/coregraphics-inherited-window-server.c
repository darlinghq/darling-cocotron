// Copyright (C) 2027 Lubos Dolezel
// A process reaches the window server of the session that it was started in, whatever its environment holds: on macOS
// the window server is found through the bootstrap port. Programs start helpers with a cleaned environment, and these
// open connections too. The test starts itself with an empty environment, directly and through another such process.
// Seen on macOS 26.7.3.
#include <ApplicationServices/ApplicationServices.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#if __has_include(<CoreGraphics/CGSServerSPI.h>)
#include <CoreGraphics/CGSServerSPI.h>
#else
extern int CGSMainConnectionID(void);
#endif

static int run(char *program, char *mode) {
    char *arguments[] = {program, mode, NULL}, *nothing[] = {NULL};
    pid_t pid;
    int status;
    if (posix_spawn(&pid, program, NULL, NULL, arguments, nothing) != 0 || waitpid(pid, &status, 0) != pid)
        return -1;
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

int main(int argc, char *argv[]) {
    if (argc > 1) {
        if (getenv("DISPLAY") != NULL || getenv("WAYLAND_DISPLAY") != NULL)
            return 10;
        if (strcmp(argv[1], "grandchild") == 0)
            return run(argv[0], "child");
        CFDictionaryRef session = CGSessionCopyCurrentDictionary();
        if (session == NULL)
            return 11;
        CFRelease(session);
        if (CGSMainConnectionID() == 0)
            return 12;
        if (CGMainDisplayID() == 0 || CGDisplayPixelsWide(CGMainDisplayID()) == 0)
            return 13;
        // the lookup leaves the environment as it was
        return getenv("DISPLAY") != NULL || getenv("WAYLAND_DISPLAY") != NULL ? 14 : 0;
    }

    int child = run(argv[0], "child"), grandchild = run(argv[0], "grandchild");
    if (CGSMainConnectionID() == 0) {
        printf("SKIP: no window server\n");
        return 77;
    }
    if (child != 0 || grandchild != 0) {
        printf("FAIL: child %d, grandchild %d\n", child, grandchild);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
