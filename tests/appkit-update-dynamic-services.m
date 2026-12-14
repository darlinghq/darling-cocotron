// Standalone AppKit regression for darlinghq/darling#3447. NSUpdateDynamicServices() rescans the Services
// menu providers and returns nothing; with no Services registry it must be a quiet no-op, not log
// "unimplemented" on every application start.
//   clang -fno-objc-arc -framework AppKit -o /tmp/appkit-update-dynamic-services tests/appkit-update-dynamic-services.m
//   (run inside Darling; no display needed)
// Exits non-zero on failure.
#import <AppKit/AppKit.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(void) {
    @autoreleasepool {
        char path[] = "/tmp/appkit-update-dynamic-services.XXXXXX";
        int logFd = mkstemp(path);
        if (logFd < 0) {
            puts("FAIL: mkstemp");
            return 1;
        }
        unlink(path);
        fflush(stderr);
        int savedErr = dup(STDERR_FILENO);
        dup2(logFd, STDERR_FILENO);

        NSUpdateDynamicServices();

        fflush(stderr);
        dup2(savedErr, STDERR_FILENO);
        close(savedErr);

        char buf[4096] = {0};
        ssize_t n = pread(logFd, buf, sizeof(buf) - 1, 0);
        close(logFd);
        for (ssize_t i = 0; i < n; i++)
            if (buf[i] >= 'A' && buf[i] <= 'Z')
                buf[i] += 'a' - 'A';
        if (n > 0 && strstr(buf, "unimplemented") != NULL) {
            printf("FAIL: NSUpdateDynamicServices logged: %s\n", buf);
            return 1;
        }
        puts("PASS");
        return 0;
    }
}
