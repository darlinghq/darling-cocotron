// Copyright (C) 2026 Lubos Dolezel
// Link with AppKit and Foundation. Run with no arguments.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

static void expect(BOOL passed, const char *description)
{
    if (!passed) {
        fprintf(stderr, "FAIL: %s\n", description);
        failures++;
    }
}

int main(void)
{
    @autoreleasepool {
        // Resolve the symbols at runtime so the test also runs against older AppKit builds.
        NSString *const *copyOperation = dlsym(RTLD_DEFAULT, "NSWorkspaceCopyOperation");
        NSNotificationName const *notificationName =
            dlsym(RTLD_DEFAULT, "NSWorkspaceDidPerformFileOperationNotification");
        expect(copyOperation != NULL, "AppKit exports NSWorkspaceCopyOperation");
        expect(notificationName != NULL, "AppKit exports the completion notification");
        if (failures != 0)
            return 1;

        NSString *templatePath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"nsworkspace-copy.XXXXXX"];
        char *temporaryPath = strdup([templatePath fileSystemRepresentation]);
        if (temporaryPath == NULL || mkdtemp(temporaryPath) == NULL) {
            perror("temporary test directory");
            free(temporaryPath);
            return 1;
        }
        NSString *root = [NSString stringWithUTF8String:temporaryPath];
        free(temporaryPath);
        NSString *source = [root stringByAppendingPathComponent:@"source"];
        NSString *destination = [root stringByAppendingPathComponent:@"destination"];
        NSString *subdirectory = [source stringByAppendingPathComponent:@"folder"];
        NSString *input = [source stringByAppendingPathComponent:@"file"];
        NSString *nestedInput = [subdirectory stringByAppendingPathComponent:@"nested"];
        NSString *output = [destination stringByAppendingPathComponent:@"file"];
        NSString *nestedOutput = [destination stringByAppendingPathComponent:@"folder/nested"];
        NSFileManager *manager = [NSFileManager defaultManager];
        BOOL created =
            [manager createDirectoryAtPath:subdirectory withIntermediateDirectories:YES
                                attributes:nil error:NULL] &&
            [manager createDirectoryAtPath:destination withIntermediateDirectories:NO
                                attributes:nil error:NULL] &&
            [@"contents" writeToFile:input atomically:NO encoding:NSUTF8StringEncoding error:NULL] &&
            [@"nested" writeToFile:nestedInput atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        expect(created, "created test files");
        if (!created) {
            [manager removeItemAtPath:root error:NULL];
            return 1;
        }

        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        __block NSUInteger notices = 0;
        id observer = [workspace.notificationCenter addObserverForName:*notificationName
            object:nil queue:nil usingBlock:^(NSNotification *notification) {
                notices++;
                expect(notification.object == workspace, "completion identifies the workspace");
                expect([notification.userInfo[@"NSOperationNumber"] isEqual:@1],
                       "copy completion identifies operation number 1");
            }];

        NSInteger tag = 99;
        BOOL copied = [workspace performFileOperation:*copyOperation source:source
            destination:destination files:@[@"file", @"folder"] tag:&tag];
        expect(copied && tag == 0, "copying a file and directory succeeds synchronously");
        expect(notices == 1, "one copy completion arrives before the method returns");
        expect([[NSString stringWithContentsOfFile:output encoding:NSUTF8StringEncoding
                                            error:NULL] isEqualToString:@"contents"], "file was copied");
        expect([[NSString stringWithContentsOfFile:nestedOutput encoding:NSUTF8StringEncoding
                                            error:NULL] isEqualToString:@"nested"], "directory was copied");
        expect([manager fileExistsAtPath:input] && [manager fileExistsAtPath:nestedInput],
               "the source files still exist");

        NSUInteger successfulNotices = notices;
        tag = 99;
        copied = [workspace performFileOperation:*copyOperation source:source
            destination:destination files:@[@"missing"] tag:&tag];
        expect(!copied && tag < 0, "missing source returns a failure tag");

        expect([@"changed" writeToFile:input atomically:NO encoding:NSUTF8StringEncoding error:NULL],
               "changed the source before retrying");
        tag = 99;
        copied = [workspace performFileOperation:*copyOperation source:source
            destination:destination files:@[@"file"] tag:&tag];
        expect(!copied && tag < 0, "an existing destination is a failure");
        expect([[NSString stringWithContentsOfFile:output encoding:NSUTF8StringEncoding
                                            error:NULL] isEqualToString:@"contents"], "destination was preserved");

        copied = [workspace performFileOperation:*copyOperation source:source
            destination:destination files:@[@"folder/nested"] tag:NULL];
        expect(!copied, "file names cannot contain directory components");
        expect(notices == successfulNotices, "failed copies produce no completion notification");

        NSString *emptyDestination = [root stringByAppendingPathComponent:@"second-destination"];
        expect([manager createDirectoryAtPath:emptyDestination withIntermediateDirectories:NO
                                   attributes:nil error:NULL], "created a second destination");
        tag = 99;
        copied = [workspace performFileOperation:*copyOperation source:source
            destination:emptyDestination files:@[@"file", @"missing", @"folder"] tag:&tag];
        expect(!copied && tag < 0, "a partial copy reports failure");
        expect(notices == successfulNotices + 1, "a partial copy produces one completion notification");
        expect([manager fileExistsAtPath:[emptyDestination stringByAppendingPathComponent:@"file"]],
               "a partial copy keeps completed items");
        expect(![manager fileExistsAtPath:[emptyDestination stringByAppendingPathComponent:@"folder"]],
               "copying stops after the first failure");

        copied = [workspace performFileOperation:*copyOperation source:source
            destination:emptyDestination files:@[@"folder"] tag:NULL];
        expect(copied, "the completion tag is optional");

        [workspace.notificationCenter removeObserver:observer];
        [manager removeItemAtPath:root error:NULL];
    }
    if (failures == 0)
        puts("PASS: NSWorkspace copy");
    return failures != 0;
}
