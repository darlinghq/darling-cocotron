/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// A minimal check macro for the host tests.

#ifndef CHECK_H
#define CHECK_H

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int check_failures;

#define CHECK(cond)                                                                                                    \
    do {                                                                                                               \
        if (!(cond)) {                                                                                                 \
            fprintf(stderr, "%s:%d: check failed: %s\n", __FILE__, __LINE__, #cond);                                   \
            check_failures++;                                                                                          \
        }                                                                                                              \
    } while (0)

// The exit status of a test that was stopped by its watchdog. run.sh reports it as an ERROR, not a FAIL: a hang says
// nothing about what the test was checking, so a mutation that only hangs is not caught by it.
#define CHECK_EXIT_WATCHDOG 3

// A test that waits for something that never comes ends, after this many seconds.
static void *check_watchdog_main(void *seconds) {
    sleep((unsigned) (size_t) seconds);
    fprintf(stderr, "the test did not finish in time\n");
    fflush(stderr);
    _exit(CHECK_EXIT_WATCHDOG);
}

static inline void check_watchdog(unsigned seconds) {
    pthread_t t;
    if (pthread_create(&t, NULL, check_watchdog_main, (void *) (size_t) seconds) == 0)
        pthread_detach(t);
}

#define CHECK_NEAR(a, b) CHECK(((a) - (b)) < 1e-6 && ((b) - (a)) < 1e-6)

#define CHECK_DONE()                                                                                                   \
    do {                                                                                                               \
        if (check_failures)                                                                                            \
            fprintf(stderr, "%s: %d failure(s)\n", __FILE__, check_failures);                                          \
        return check_failures != 0;                                                                                    \
    } while (0)

#endif
