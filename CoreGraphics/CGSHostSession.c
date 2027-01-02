/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// On macOS a process reaches the window server of its login session through its bootstrap port, which it inherits from
// the process that started it. The environment plays no part, and programs start helpers with an environment of their
// own making. Here the window server is the host's X server or Wayland compositor, which only the environment names, so
// a helper with a cleaned environment looks it up where macOS has it inherited from: in the processes that started it.

#include <CoreGraphics/CGSHostSession.h>

#include <elfcalls.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern struct elf_calls *_elfcalls;

static const char *const sessionVariables[] = {
    "DISPLAY", "WAYLAND_DISPLAY", "XAUTHORITY", "XDG_RUNTIME_DIR", "DARLING_APPKIT_BACKEND",
};
#define VARIABLE_COUNT (sizeof(sessionVariables) / sizeof(sessionVariables[0]))

static char *inheritedValues[VARIABLE_COUNT];

// The environment that a process was started with, ending in two NULs. NULL if it cannot be read, as for a process of
// another user.
static char *copyInitialEnvironment(pid_t pid, size_t *length) {
    char path[64];
    snprintf(path, sizeof(path), "/proc/%d/environ", (int) pid);
    FILE *file = fopen(path, "r");
    if (file == NULL)
        return NULL;

    size_t size = 0, capacity = 16384;
    char *buffer = malloc(capacity);
    while (buffer != NULL) {
        size_t count = fread(buffer + size, 1, capacity - size - 2, file);
        size += count;
        if (count == 0)
            break;
        if (capacity - size - 2 == 0) {
            char *larger = realloc(buffer, capacity * 2);
            if (larger == NULL)
                free(buffer);
            buffer = larger;
            capacity *= 2;
        }
    }
    fclose(file);
    if (buffer != NULL) {
        buffer[size] = buffer[size + 1] = '\0';
        *length = size;
    }
    return buffer;
}

static const char *findVariable(const char *environment, size_t length, const char *name) {
    size_t nameLength = strlen(name);
    for (const char *entry = environment; entry < environment + length; entry += strlen(entry) + 1)
        if (strncmp(entry, name, nameLength) == 0 && entry[nameLength] == '=')
            return entry + nameLength + 1;
    return NULL;
}

static int namesWindowSystem(const char *environment, size_t length) {
    return findVariable(environment, length, "DISPLAY") != NULL ||
           findVariable(environment, length, "WAYLAND_DISPLAY") != NULL;
}

static pid_t parentOf(pid_t pid) {
    char path[64], line[1024];
    snprintf(path, sizeof(path), "/proc/%d/stat", (int) pid);
    FILE *file = fopen(path, "r");
    if (file == NULL)
        return 0;
    size_t length = fread(line, 1, sizeof(line) - 1, file);
    fclose(file);
    line[length] = '\0';

    // The name in parentheses may contain anything; the state and the parent follow the last one.
    const char *end = strrchr(line, ')');
    char state;
    int parent = 0;
    if (end == NULL || sscanf(end + 1, " %c %d", &state, &parent) != 2)
        return 0;
    return parent;
}

// The host's libraries (Xlib and libwayland find the server and its authorization by themselves) read the host C
// library's environment, which is separate from the guest's.
static void setHostVariable(const char *name, const char *value) {
    static int (*hostSetenv)(const char *name, const char *value, int overwrite);
    if (hostSetenv == NULL) {
        if (_elfcalls == NULL)
            return;
        void *library = ELFCALL(_elfcalls, dlopen)("libc.so.6");
        void *function = library != NULL ? ELFCALL(_elfcalls, dlsym)(library, "setenv") : NULL;
        if (function == NULL)
            return;
        hostSetenv = ELFCALLS_SIGN(function);
    }
    hostSetenv(name, value, 1);
}

static void inheritSession(void) {
    if (getenv("DISPLAY") != NULL || getenv("WAYLAND_DISPLAY") != NULL)
        return;

    // A process that removed the variables itself does not want the window system.
    size_t length;
    char *environment = copyInitialEnvironment(getpid(), &length);
    if (environment == NULL)
        return;
    int removed = namesWindowSystem(environment, length);
    free(environment);
    if (removed)
        return;

    for (pid_t pid = getppid(); pid > 0; pid = parentOf(pid)) {
        environment = copyInitialEnvironment(pid, &length);
        if (environment == NULL)
            return;
        if (namesWindowSystem(environment, length)) {
            for (size_t i = 0; i < VARIABLE_COUNT; i++) {
                const char *value = findVariable(environment, length, sessionVariables[i]);
                if (value == NULL)
                    continue;
                inheritedValues[i] = strdup(value);
                setHostVariable(sessionVariables[i], value);
            }
            free(environment);
            return;
        }
        free(environment);
    }
}

const char *_CGSHostSessionVariable(const char *name) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, inheritSession);

    const char *value = getenv(name);
    for (size_t i = 0; value == NULL && i < VARIABLE_COUNT; i++)
        if (strcmp(name, sessionVariables[i]) == 0)
            value = inheritedValues[i];
    return value;
}
