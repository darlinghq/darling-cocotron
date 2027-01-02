// Copyright (C) 2027 Lubos Dolezel
// A process reaches the window server of the session that it was started in, whatever its environment holds: on macOS
// the window server is found through the bootstrap port. Programs start helpers with a cleaned environment, and these
// open connections too. The test starts itself with an empty environment, directly, through another such process, and through
// one that ends, so that launchd is the parent. In Darling launchd belongs to the session that the prefix was started in: the
// last part runs only when that is the test's.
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

extern char **environ;

// Whether launchd was started with the same value
static int launchdHas(const char *name) {
    static char environment[65536];
    const char *value = getenv(name);
    FILE *file = fopen("/proc/1/environ", "r");
    size_t length = file != NULL ? fread(environment, 1, sizeof(environment) - 1, file) : 0, nameLength = strlen(name);
    if (file == NULL)
        return value != NULL; // not in Darling
    fclose(file);
    for (const char *entry = environment; entry < environment + length; entry += strlen(entry) + 1)
        if (strncmp(entry, name, nameLength) == 0 && entry[nameLength] == '=')
            return value != NULL && strcmp(entry + nameLength + 1, value) == 0;
    return value == NULL;
}

static int runAdopted(char *program) {
    char *arguments[] = {program, "starter", NULL}, *nothing[] = {NULL};
    int ends[2], status;
    unsigned char result = 255;
    pid_t pid;
    if (pipe(ends) != 0)
        return -1;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, ends[1], 3);
    if (posix_spawn(&pid, program, &actions, NULL, arguments, nothing) != 0)
        return -1;
    waitpid(pid, &status, 0);
    close(ends[1]);
    if (read(ends[0], &result, 1) != 1)
        return -1;
    return result;
}

static int run(char *program, char *mode) {
    char *arguments[] = {program, mode, NULL}, *nothing[] = {NULL};
    pid_t pid;
    int status;
    if (posix_spawn(&pid, program, NULL, NULL, arguments, nothing) != 0 || waitpid(pid, &status, 0) != pid)
        return -1;
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static int check(void);

int main(int argc, char *argv[]) {
    if (argc > 1) {
        if (strcmp(argv[1], "starter") == 0) {
            char *arguments[] = {argv[0], "adopted", NULL};
            pid_t pid;
            return posix_spawn(&pid, argv[0], NULL, NULL, arguments, environ);
        }
        if (strcmp(argv[1], "adopted") == 0) {
            for (int i = 0; i < 1000 && getppid() != 1; i++)
                usleep(10000);
            unsigned char result = getppid() == 1 ? check() : 20;
            return write(3, &result, 1) != 1;
        }
        if (getenv("DISPLAY") != NULL || getenv("WAYLAND_DISPLAY") != NULL)
            return 10;
        if (strcmp(argv[1], "grandchild") == 0)
            return run(argv[0], "child");
        return check();
    }

    int child = run(argv[0], "child"), grandchild = run(argv[0], "grandchild");
    if (CGSMainConnectionID() == 0) {
        printf("SKIP: no window server\n");
        return 77;
    }
    int adopted = launchdHas("DISPLAY") && launchdHas("WAYLAND_DISPLAY") ? runAdopted(argv[0]) : 0;
    if (child != 0 || grandchild != 0 || adopted != 0) {
        printf("FAIL: child %d, grandchild %d, adopted %d\n", child, grandchild, adopted);
        return 1;
    }
    printf("PASS\n");
    return 0;
}

static int check(void) {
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
