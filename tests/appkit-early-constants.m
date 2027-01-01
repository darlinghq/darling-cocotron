/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK_STRING(symbol, expected) do { \
    if (![(symbol) isEqualToString:(expected)]) { \
        fprintf(stderr, "FAIL: %s has value %s\n", #symbol, \
                [(symbol) UTF8String]); \
        failures++; \
    } \
} while (0)

int main(void)
{
    @autoreleasepool {
        CHECK_STRING(NSPlainFileType, @"");
        CHECK_STRING(NSDirectoryFileType, @"NXDirectoryFileType");
        CHECK_STRING(NSApplicationFileType, @"app");
        CHECK_STRING(NSFilesystemFileType, @"NXFilesystemFileType");
        CHECK_STRING(NSShellCommandFileType, @"NXShellCommandFileType");
        CHECK_STRING(NSWorkspaceMoveOperation, @"move");
        CHECK_STRING(NSWorkspaceCopyOperation, @"copy");
        CHECK_STRING(NSWorkspaceRecycleOperation, @"recycle");
        CHECK_STRING(NSWorkspaceDuplicateOperation, @"duplicate");
        CHECK_STRING(NSWorkspaceLinkOperation, @"link");
        CHECK_STRING(NSWorkspaceCompressOperation, @"compress");
        CHECK_STRING(NSWorkspaceDecompressOperation, @"decompress");
        CHECK_STRING(NSWorkspaceEncryptOperation, @"encrypt");
        CHECK_STRING(NSWorkspaceDecryptOperation, @"decrypt");
        CHECK_STRING(NSWorkspaceDestroyOperation, @"destroy");
    }

    if (failures == 0)
        puts("PASS: early workspace constants");
    return failures != 0;
}
