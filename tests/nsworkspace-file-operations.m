// Link with AppKit and Foundation. Run with no arguments.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

static int failures;

static void expect(BOOL passed, const char *description)
{
    if (!passed) {
        fprintf(stderr, "FAIL: %s\n", description);
        failures++;
    } else {
        printf("PASS: %s\n", description);
    }
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        NSString *const *moveOp = dlsym(RTLD_DEFAULT, "NSWorkspaceMoveOperation");
        NSString *const *linkOp = dlsym(RTLD_DEFAULT, "NSWorkspaceLinkOperation");
        NSString *const *recycleOp = dlsym(RTLD_DEFAULT, "NSWorkspaceRecycleOperation");
        NSString *const *destroyOp = dlsym(RTLD_DEFAULT, "NSWorkspaceDestroyOperation");
        NSString *const *copyOp = dlsym(RTLD_DEFAULT, "NSWorkspaceCopyOperation");
        NSString *const *duplicateOp = dlsym(RTLD_DEFAULT, "NSWorkspaceDuplicateOperation");
        NSNotificationName const *notificationName =
            dlsym(RTLD_DEFAULT, "NSWorkspaceDidPerformFileOperationNotification");

        expect(moveOp != NULL && linkOp != NULL && recycleOp != NULL &&
               destroyOp != NULL && copyOp != NULL && duplicateOp != NULL &&
               notificationName != NULL,
               "AppKit exports file operation constants and completion notification");
        if (failures != 0)
            return 1;

        NSString *templatePath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"nsworkspace-ops.XXXXXX"];
        char *temporaryPath = strdup([templatePath fileSystemRepresentation]);
        if (temporaryPath == NULL || mkdtemp(temporaryPath) == NULL) {
            perror("temporary test directory");
            free(temporaryPath);
            return 1;
        }
        NSString *root = [NSString stringWithUTF8String:temporaryPath];
        free(temporaryPath);
        NSString *uniquePrefix = [root lastPathComponent];

        NSFileManager *manager = [NSFileManager defaultManager];
        NSString *src = [root stringByAppendingPathComponent:@"src"];
        NSString *dst = [root stringByAppendingPathComponent:@"dst"];
        BOOL setupOK =
            [manager createDirectoryAtPath:src withIntermediateDirectories:YES attributes:nil error:NULL] &&
            [manager createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:NULL];
        expect(setupOK, "created test directories");
        if (!setupOK) {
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
                       "completion carries operation number 1");
            }];

        NSString *nilStr = nil;
        NSArray *nilFiles = nil;

        // 0. Unsupported / nil operation sets negative tag
        NSInteger tag = 99;
        BOOL ok = [workspace performFileOperation:nilStr source:src destination:dst
                                            files:@[] tag:&tag];
        expect(!ok && tag < 0, "nil operation returns NO and sets negative tag");
        tag = 99;
        ok = [workspace performFileOperation:*duplicateOp source:src destination:dst
                                       files:@[] tag:&tag];
        expect(!ok && tag < 0, "unsupported operation returns NO and sets negative tag");

        // 1. Move operation
        NSString *moveFile = [src stringByAppendingPathComponent:@"move-me.txt"];
        NSString *moveDir = [src stringByAppendingPathComponent:@"move-dir"];
        NSString *moveNested = [moveDir stringByAppendingPathComponent:@"inner.txt"];
        expect([@"move-data" writeToFile:moveFile atomically:NO encoding:NSUTF8StringEncoding error:NULL] &&
               [manager createDirectoryAtPath:moveDir withIntermediateDirectories:YES attributes:nil error:NULL] &&
               [@"nested-data" writeToFile:moveNested atomically:NO encoding:NSUTF8StringEncoding error:NULL],
               "created move fixtures");

        tag = 99;
        ok = [workspace performFileOperation:*moveOp source:src destination:dst
                                       files:@[@"move-me.txt", @"move-dir"] tag:&tag];
        expect(ok && tag == 0, "move operation succeeds with tag 0");
        expect(notices == 1, "move posts one completion notification");
        expect(![manager fileExistsAtPath:moveFile] && ![manager fileExistsAtPath:moveDir],
               "move removes items from source");
        expect([[NSString stringWithContentsOfFile:[dst stringByAppendingPathComponent:@"move-me.txt"]
                                          encoding:NSUTF8StringEncoding error:NULL] isEqualToString:@"move-data"],
               "moved file contents preserved");
        expect([[NSString stringWithContentsOfFile:[dst stringByAppendingPathComponent:@"move-dir/inner.txt"]
                                          encoding:NSUTF8StringEncoding error:NULL] isEqualToString:@"nested-data"],
               "moved directory contents preserved");

        // Move failure: existing destination preserves both source and destination
        expect([@"new-move-data" writeToFile:moveFile atomically:NO encoding:NSUTF8StringEncoding error:NULL],
               "recreated source file for collision check");
        tag = 99;
        ok = [workspace performFileOperation:*moveOp source:src destination:dst
                                       files:@[@"move-me.txt"] tag:&tag];
        expect(!ok && tag < 0, "move to existing destination fails with negative tag");
        expect([manager fileExistsAtPath:moveFile] &&
               [[NSString stringWithContentsOfFile:[dst stringByAppendingPathComponent:@"move-me.txt"]
                                          encoding:NSUTF8StringEncoding error:NULL] isEqualToString:@"move-data"],
               "failed move preserves both source and destination");

        // Validation edge cases: missing file, invalid names, relative/nil source & destination, nil/empty files
        tag = 99;
        ok = [workspace performFileOperation:*moveOp source:src destination:dst
                                       files:@[@"does-not-exist"] tag:&tag];
        expect(!ok && tag < 0, "move of missing file fails with negative tag");

        for (NSString *badName in @[@"", @".", @"..", @"a/b"]) {
            tag = 99;
            ok = [workspace performFileOperation:*moveOp source:src destination:dst
                                           files:@[badName] tag:&tag];
            expect(!ok && tag < 0, "move rejects invalid file name");
        }

        tag = 99;
        ok = [workspace performFileOperation:*moveOp source:src destination:@"relative/dst"
                                       files:@[@"move-me.txt"] tag:&tag];
        expect(!ok && tag < 0, "move rejects relative destination");

        tag = 99;
        ok = [workspace performFileOperation:*moveOp source:@"relative/src" destination:dst
                                       files:@[@"move-me.txt"] tag:&tag];
        expect(!ok && tag < 0, "move rejects relative source");

        tag = 99;
        ok = [workspace performFileOperation:*moveOp source:nilStr destination:dst
                                       files:@[@"move-me.txt"] tag:&tag];
        expect(!ok && tag < 0, "move rejects nil source");

        tag = 99;
        ok = [workspace performFileOperation:*moveOp source:src destination:dst
                                       files:nilFiles tag:&tag];
        expect(!ok && tag < 0, "move rejects nil files array");

        tag = 99;
        ok = [workspace performFileOperation:*moveOp source:src destination:dst
                                       files:@[] tag:&tag];
        expect(ok && tag == 0, "empty files array succeeds with tag 0");
        expect(notices == 1, "failed or empty operations post no completion notification");

        // 2. Link operation (hard link)
        NSString *linkSrc = [src stringByAppendingPathComponent:@"link-me.txt"];
        NSString *linkDst = [dst stringByAppendingPathComponent:@"link-me.txt"];
        expect([@"link-data" writeToFile:linkSrc atomically:NO encoding:NSUTF8StringEncoding error:NULL],
               "created link fixture");

        tag = 99;
        ok = [workspace performFileOperation:*linkOp source:src destination:dst
                                       files:@[@"link-me.txt"] tag:&tag];
        expect(ok && tag == 0, "link operation succeeds with tag 0");
        expect(notices == 2, "link posts completion notification");
        struct stat stSrc, stDst;
        expect(stat([linkSrc fileSystemRepresentation], &stSrc) == 0 &&
               stat([linkDst fileSystemRepresentation], &stDst) == 0 &&
               stSrc.st_ino == stDst.st_ino && stSrc.st_dev == stDst.st_dev,
               "linked file shares inode with source");

        tag = 99;
        ok = [workspace performFileOperation:*linkOp source:src destination:dst
                                       files:@[@"link-me.txt"] tag:&tag];
        expect(!ok && tag < 0, "link to existing destination fails with negative tag");

        // 3. Recycle operation (destination ignored: empty string and nil; verify file lands in Trash)
        NSString *rec1Name = [uniquePrefix stringByAppendingString:@"-recycle-1.txt"];
        NSString *rec2Name = [uniquePrefix stringByAppendingString:@"-recycle-2.txt"];
        NSString *rec1 = [src stringByAppendingPathComponent:rec1Name];
        NSString *rec2 = [src stringByAppendingPathComponent:rec2Name];
        expect([@"r1" writeToFile:rec1 atomically:NO encoding:NSUTF8StringEncoding error:NULL] &&
               [@"r2" writeToFile:rec2 atomically:NO encoding:NSUTF8StringEncoding error:NULL],
               "created recycle fixtures");

        tag = 99;
        ok = [workspace performFileOperation:*recycleOp source:src destination:@""
                                       files:@[rec1Name] tag:&tag];
        expect(ok && tag == 0, "recycle with empty destination succeeds with tag 0");
        expect(![manager fileExistsAtPath:rec1], "recycled file removed from source");
        expect(notices == 3, "recycle posts completion notification");

        ok = [workspace performFileOperation:*recycleOp source:src destination:nilStr
                                       files:@[rec2Name] tag:NULL];
        expect(ok, "recycle with nil destination and NULL tag succeeds");
        expect(![manager fileExistsAtPath:rec2], "second recycled file removed from source");
        expect(notices == 4, "second recycle posts completion notification");

        NSURL *trashURL = [manager URLForDirectory:NSTrashDirectory
                                          inDomain:NSUserDomainMask
                                 appropriateForURL:[NSURL fileURLWithPath:src]
                                            create:NO
                                             error:NULL];
        expect(trashURL != nil, "resolved Trash directory URL");
        if (trashURL != nil) {
            NSString *trashed1 = [[trashURL URLByAppendingPathComponent:rec1Name] path];
            NSString *trashed2 = [[trashURL URLByAppendingPathComponent:rec2Name] path];
            expect([[NSString stringWithContentsOfFile:trashed1 encoding:NSUTF8StringEncoding error:NULL]
                       isEqualToString:@"r1"],
                   "first recycled file moved into Trash with contents preserved");
            expect([[NSString stringWithContentsOfFile:trashed2 encoding:NSUTF8StringEncoding error:NULL]
                       isEqualToString:@"r2"],
                   "second recycled file moved into Trash with contents preserved");
            [manager removeItemAtPath:trashed1 error:NULL];
            [manager removeItemAtPath:trashed2 error:NULL];
        }

        // 4. Destroy operation (destination ignored: empty string and nil)
        NSString *destFile = [src stringByAppendingPathComponent:@"destroy-me.txt"];
        NSString *destDir = [src stringByAppendingPathComponent:@"destroy-dir"];
        expect([@"bye" writeToFile:destFile atomically:NO encoding:NSUTF8StringEncoding error:NULL] &&
               [manager createDirectoryAtPath:destDir withIntermediateDirectories:YES attributes:nil error:NULL],
               "created destroy fixtures");

        tag = 99;
        ok = [workspace performFileOperation:*destroyOp source:src destination:@""
                                       files:@[@"destroy-me.txt", @"destroy-dir"] tag:&tag];
        expect(ok && tag == 0, "destroy succeeds with tag 0");
        expect(![manager fileExistsAtPath:destFile] && ![manager fileExistsAtPath:destDir],
               "destroyed items removed from source");
        expect(notices == 5, "destroy posts completion notification");

        tag = 99;
        ok = [workspace performFileOperation:*destroyOp source:src destination:nilStr
                                       files:@[@"no-such-file"] tag:&tag];
        expect(!ok && tag < 0, "destroy of missing file fails with negative tag");
        expect(notices == 5, "failed destroy posts no notification");

        // 5. Partial move stops on first failure and still posts one notification
        NSString *partA = [src stringByAppendingPathComponent:@"part-a.txt"];
        NSString *partB = [src stringByAppendingPathComponent:@"part-b.txt"];
        expect([@"a" writeToFile:partA atomically:NO encoding:NSUTF8StringEncoding error:NULL] &&
               [@"b" writeToFile:partB atomically:NO encoding:NSUTF8StringEncoding error:NULL],
               "created partial move fixtures");
        tag = 99;
        ok = [workspace performFileOperation:*moveOp source:src destination:dst
                                       files:@[@"part-a.txt", @"missing-mid", @"part-b.txt"] tag:&tag];
        expect(!ok && tag < 0, "partial move reports failure and negative tag");
        expect(notices == 6, "partial move posts one notification for completed item");
        expect([manager fileExistsAtPath:[dst stringByAppendingPathComponent:@"part-a.txt"]],
               "partial move keeps completed item");
        expect([manager fileExistsAtPath:partB],
               "partial move stops after first failure");

        // 6. Copy regression check
        tag = 99;
        ok = [workspace performFileOperation:*copyOp source:src destination:dst
                                       files:@[@"part-b.txt"] tag:&tag];
        expect(ok && tag == 0, "copy operation still succeeds");
        expect([manager fileExistsAtPath:partB] &&
               [manager fileExistsAtPath:[dst stringByAppendingPathComponent:@"part-b.txt"]],
               "copy preserves source and creates destination");

        [workspace.notificationCenter removeObserver:observer];
        [manager removeItemAtPath:root error:NULL];
    }

    if (failures == 0) {
        puts("ALL PASSED");
        return 0;
    }
    return 1;
}
