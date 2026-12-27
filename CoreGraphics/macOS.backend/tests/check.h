/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// A minimal check macro for the host tests.

#ifndef CHECK_H
#define CHECK_H

#include <stdio.h>
#include <stdlib.h>

static int check_failures;

#define CHECK(cond)                                                                                                    \
    do {                                                                                                               \
        if (!(cond)) {                                                                                                 \
            fprintf(stderr, "%s:%d: check failed: %s\n", __FILE__, __LINE__, #cond);                                   \
            check_failures++;                                                                                          \
        }                                                                                                              \
    } while (0)

#define CHECK_NEAR(a, b) CHECK(((a) - (b)) < 1e-6 && ((b) - (a)) < 1e-6)

#define CHECK_DONE()                                                                                                   \
    do {                                                                                                               \
        if (check_failures)                                                                                            \
            fprintf(stderr, "%s: %d failure(s)\n", __FILE__, check_failures);                                          \
        return check_failures != 0;                                                                                    \
    } while (0)

#endif
