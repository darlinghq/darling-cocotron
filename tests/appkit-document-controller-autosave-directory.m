// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -lobjc
// Regression test for -[NSDocumentController _autosaveDirectoryURLCreateIfNecessary:].
// Verifies selector availability, ABI encoding, base and subclass dispatch,
// absent-directory create:NO / create:YES behavior, trailing slash, and
// regular-file rejection inside an isolated temporary HOME directory.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <unistd.h>

@interface TestAutosaveDocumentController : NSDocumentController
@end

@implementation TestAutosaveDocumentController
@end

@interface NSDocumentController (AutosaveDirectoryPrivate)
- (NSURL *) _autosaveDirectoryURLCreateIfNecessary: (BOOL) createIfNecessary;
@end

static int fail(const char *msg) {
    printf("FAIL: %s\n", msg);
    return 1;
}

int main(void) {
    struct rlimit rl = {0, 0};
    setrlimit(RLIMIT_CORE, &rl);

    char homeTemplate[] = "/tmp/autosave-dir-test-XXXXXX";
    char *tmpHome = mkdtemp(homeTemplate);
    if (tmpHome == NULL) {
        return fail("mkdtemp failed");
    }
    setenv("HOME", tmpHome, 1);
    setenv("CFFIXED_USER_HOME", tmpHome, 1);

    int rc = 0;
    @autoreleasepool {
        NSString *homeStr = [NSString stringWithUTF8String: tmpHome];
        NSString *homePrefix = [homeStr stringByAppendingString: @"/"];
        NSFileManager *fm = [NSFileManager defaultManager];
        TestAutosaveDocumentController *sub = nil;

        SEL sel = @selector(_autosaveDirectoryURLCreateIfNecessary:);
        if (![NSDocumentController instancesRespondToSelector: sel]) {
            rc = fail("NSDocumentController does not respond to -_autosaveDirectoryURLCreateIfNecessary:");
            goto cleanup;
        }
        if ([NSDocumentController respondsToSelector: sel]) {
            rc = fail("NSDocumentController unexpectedly exposes class method +_autosaveDirectoryURLCreateIfNecessary:");
            goto cleanup;
        }

        Method m = class_getInstanceMethod([NSDocumentController class], sel);
        if (m == NULL) {
            rc = fail("class_getInstanceMethod returned NULL");
            goto cleanup;
        }
        if (method_getNumberOfArguments(m) != 3) {
            rc = fail("expected 3 arguments (self, _cmd, BOOL)");
            goto cleanup;
        }
        char *retType = method_copyReturnType(m);
        char *argType = method_copyArgumentType(m, 2);
        int sigOk = (retType != NULL && retType[0] == '@' &&
                     argType != NULL && (argType[0] == 'B' || argType[0] == 'c'));
        free(retType);
        free(argType);
        if (!sigOk) {
            rc = fail("unexpected method signature encoding");
            goto cleanup;
        }

        NSArray *paths = NSSearchPathForDirectoriesInDomains(
            NSAutosavedInformationDirectory, NSUserDomainMask, YES);
        if (paths == nil || [paths count] == 0) {
            rc = fail("NSSearchPathForDirectoriesInDomains returned no autosave path");
            goto cleanup;
        }
        NSString *expectedPath = [paths objectAtIndex: 0];
        if (![expectedPath hasPrefix: homePrefix]) {
            rc = fail("expected autosave path is not under temporary HOME");
            goto cleanup;
        }

        // NSFileManager -defaultManager eagerly creates NSAutosavedInformationDirectory
        // on first access; remove the isolated temp copy so create:NO/YES start absent.
        if ([fm fileExistsAtPath: expectedPath] &&
            ![fm removeItemAtPath: expectedPath error: NULL]) {
            rc = fail("failed to remove pre-created temp autosave directory");
            goto cleanup;
        }

        // Exercise base NSDocumentController as shared before allocating a subclass.
        NSDocumentController *shared = [NSDocumentController sharedDocumentController];
        sub = [[TestAutosaveDocumentController alloc] init];
        if (shared == nil || sub == nil || shared == sub) {
            rc = fail("expected distinct shared NSDocumentController and subclass instance");
            goto cleanup;
        }

        // 1. create:NO on absent directory returns a directory file URL and does not create it.
        NSURL *absentURL = [shared _autosaveDirectoryURLCreateIfNecessary: NO];
        if (absentURL == nil || ![absentURL isFileURL]) {
            rc = fail("create:NO on absent directory did not return a file NSURL");
            goto cleanup;
        }
        NSString *absentPath = [absentURL path];
        if (absentPath == nil || ![absentPath isEqualToString: expectedPath]) {
            printf("FAIL: absent path '%s' != expected '%s'\n",
                   absentPath ? [absentPath UTF8String] : "(nil)",
                   [expectedPath UTF8String]);
            rc = 1;
            goto cleanup;
        }
        if (![[absentURL absoluteString] hasSuffix: @"/"]) {
            rc = fail("create:NO on absent directory did not return a directory URL (missing trailing '/')");
            goto cleanup;
        }
        if ([fm fileExistsAtPath: expectedPath]) {
            rc = fail("create:NO unexpectedly created the autosave directory");
            goto cleanup;
        }

        // 2. create:YES via subclass creates the directory and returns an equal URL.
        NSURL *created = [sub _autosaveDirectoryURLCreateIfNecessary: YES];
        if (created == nil || ![created isFileURL] || ![created isEqual: absentURL]) {
            rc = fail("subclass create:YES URL does not match create:NO URL");
            goto cleanup;
        }
        BOOL isDir = NO;
        if (![fm fileExistsAtPath: expectedPath isDirectory: &isDir] || !isDir) {
            rc = fail("create:YES did not create a directory at autosave path");
            goto cleanup;
        }

        // 3. create:NO on existing directory returns an equal URL.
        NSURL *existingURL = [shared _autosaveDirectoryURLCreateIfNecessary: NO];
        if (existingURL == nil || ![existingURL isFileURL] || ![existingURL isEqual: created]) {
            rc = fail("shared create:NO URL on existing dir does not match create:YES URL");
            goto cleanup;
        }

        // 4. create:YES returns nil if a regular file occupies the autosave path.
        if (![fm removeItemAtPath: expectedPath error: NULL]) {
            rc = fail("failed to remove temp autosave directory for file-collision test");
            goto cleanup;
        }
        NSData *empty = [NSData data];
        if (![fm createFileAtPath: expectedPath contents: empty attributes: nil]) {
            rc = fail("failed to create regular file at temp autosave path");
            goto cleanup;
        }
        NSURL *blockedURL = [sub _autosaveDirectoryURLCreateIfNecessary: YES];
        if (blockedURL != nil) {
            rc = fail("create:YES returned non-nil URL when a regular file occupied the path");
            goto cleanup;
        }

        printf("PASS: appkit-document-controller-autosave-directory\n");

cleanup:
        [sub release];
        [fm removeItemAtPath: homeStr error: NULL];
    }
    return rc;
}
