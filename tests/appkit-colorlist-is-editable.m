// Copyright (C) 2027 Darling contributors
//
// Regression test for -[NSColorList isEditable]:
// built-in default color lists (Basic, System, Web) return NO; in-memory lists
// return YES; file-backed lists reflect file writability; nonexistent paths
// return NO.
// Build: clang -fno-objc-arc -framework Foundation -framework AppKit appkit-colorlist-is-editable.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

int main(void) {
    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];

        // Built-in default color lists are not editable.
        NSColorList *systemList = [NSColorList colorListNamed: @"System"];
        NSColorList *basicList = [NSColorList colorListNamed: @"Basic"];
        NSColorList *webList = [NSColorList colorListNamed: @"Web"];
        CHECK(systemList != nil && ![systemList isEditable],
              "System color list should not be editable");
        CHECK(basicList != nil && ![basicList isEditable],
              "Basic color list should not be editable");
        CHECK(webList != nil && ![webList isEditable],
              "Web color list should not be editable");
        NSArray *available = [NSColorList availableColorLists];
        CHECK([available count] >= 3, "availableColorLists should include defaults");
        for (NSColorList *list in available) {
            CHECK(![list isEditable],
                  "default color list %s should not be editable",
                  [[list name] UTF8String]);
        }

        // An in-memory list sharing a built-in name is still editable (instance marker).
        NSColorList *customSystem = [[[NSColorList alloc]
                initWithName: @"System"] autorelease];
        CHECK([customSystem isEditable],
              "in-memory color list named System should be editable");

        // In-memory color list is editable.
        NSColorList *memList = [[[NSColorList alloc]
                initWithName: @"ColorListEditableMem"] autorelease];
        [memList setColor: [NSColor redColor] forKey: @"Red"];
        CHECK([memList isEditable], "in-memory color list should be editable");

        // Nonexistent backing file path is not editable.
        NSString *missingPath = [NSTemporaryDirectory()
                stringByAppendingPathComponent:
                        [NSString stringWithFormat: @"missing-colorlist-%d.clr",
                                                    (int) getpid()]];
        [fm removeItemAtPath: missingPath error: NULL];
        NSColorList *missingList = [[[NSColorList alloc]
                initWithName: @"ColorListEditableMissing"
                    fromFile: missingPath] autorelease];
        CHECK(![missingList isEditable],
              "color list with nonexistent path should not be editable");

        // Writable and read-only file-backed color lists.
        NSString *rwPath = [NSTemporaryDirectory()
                stringByAppendingPathComponent:
                        [NSString stringWithFormat: @"rw-colorlist-%d.clr",
                                                    (int) getpid()]];
        @try {
            CHECK([memList writeToFile: rwPath], "writeToFile: failed for %s",
                  [rwPath UTF8String]);
            CHECK([memList isEditable],
                  "color list written to writable file should stay editable");

            NSColorList *loadedRW = [[[NSColorList alloc]
                    initWithName: @"ColorListEditableRW"
                        fromFile: rwPath] autorelease];
            CHECK([loadedRW isEditable],
                  "color list loaded from writable file should be editable");

            if (geteuid() != 0) {
                NSDictionary *roAttrs = [NSDictionary
                        dictionaryWithObject: [NSNumber numberWithUnsignedLong: 0444]
                                      forKey: NSFilePosixPermissions];
                CHECK([fm setAttributes: roAttrs ofItemAtPath: rwPath error: NULL],
                      "chmod 0444 failed");
                NSColorList *loadedRO = [[[NSColorList alloc]
                        initWithName: @"ColorListEditableRO"
                            fromFile: rwPath] autorelease];
                CHECK(![loadedRO isEditable],
                      "color list loaded from read-only file should not be editable");
                CHECK(![memList isEditable],
                      "written color list should reflect read-only transition on same instance");
            } else {
                printf("SKIP: running as root, skipping 0444 read-only file check\n");
            }
        } @finally {
            NSDictionary *rwAttrs = [NSDictionary
                    dictionaryWithObject: [NSNumber numberWithUnsignedLong: 0644]
                                  forKey: NSFilePosixPermissions];
            [fm setAttributes: rwAttrs ofItemAtPath: rwPath error: NULL];
            [fm removeItemAtPath: rwPath error: NULL];
        }
    }
    if (failures) {
        fprintf(stderr, "%d failure(s)\n", failures);
        return 1;
    }
    puts("PASS");
    return 0;
}
