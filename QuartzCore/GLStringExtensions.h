#ifndef DARLING_GL_STRING_EXTENSIONS_H
#define DARLING_GL_STRING_EXTENSIONS_H

#include <stdbool.h>
#include <string.h>

static inline bool darlingGLExtensionNameMatches(const char *actual,
                                                const char *expected) {
    return actual != NULL && expected != NULL && expected[0] != '\0' &&
           strcmp(actual, expected) == 0;
}

#endif
