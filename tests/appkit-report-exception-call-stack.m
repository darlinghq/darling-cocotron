// Copyright (C) 2026 Lubos Dolezel
//
// Standalone AppKit test; needs no display connection.
// -[NSApplication reportException:] must log "*** <reason>" and then the exception's
// call stack (the description of -callStackSymbols), as macOS does in its unified log.
// Raises [[NSArray array] objectAtIndex:0], redirects stderr to a file around reportException:,
// and checks the reason line and a "(" line, frame lines and ")" line after it.
// Expected: "report exception checks=3 failures=0".
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>
#include <fcntl.h>
int main(void) {
    @autoreleasepool {
        NSException *caught = nil;
        @try { [[NSArray array] objectAtIndex:0]; } @catch (NSException *e) { caught = e; }
        if (caught == nil) {
            puts("FAIL: no exception"); return 1;
        }
        if ([[caught callStackSymbols] count] == 0) {
            // The i386 slice records no call stack for an exception thrown by CoreFoundation, so there is nothing
            // to log there (-reportException: logs the stack only when there is one).
            puts("SKIP: empty callStackSymbols"); return 0;
        }
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                          [NSString stringWithFormat:@"report-exception-%d.txt", getpid()]];
        int saved = dup(2);
        int fd = open([path fileSystemRepresentation], O_WRONLY | O_CREAT | O_TRUNC, 0600);
        dup2(fd, 2); close(fd);
        [[NSApplication alloc] reportException:caught];
        fflush(stderr);
        dup2(saved, 2); close(saved);
        NSString *log = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        NSString *reasonLine = [@"*** " stringByAppendingString:[caught reason]];
        NSRange reason = [log rangeOfString:reasonLine];
        NSRange open = reason.location == NSNotFound ? reason
            : [log rangeOfString:@"(\n" options:0 range:NSMakeRange(NSMaxRange(reason), [log length] - NSMaxRange(reason))];
        NSRange close = open.location == NSNotFound ? open
            : [log rangeOfString:@"\n)" options:0 range:NSMakeRange(NSMaxRange(open), [log length] - NSMaxRange(open))];
        int checks = 3, failures = 0;
        if (reason.location == NSNotFound) { failures++; puts("FAIL: no '*** <reason>' line"); }
        if (open.location == NSNotFound) { failures++; puts("FAIL: no call stack after the reason"); }
        if (close.location == NSNotFound || NSMaxRange(open) >= close.location) { failures++; puts("FAIL: call stack has no frames"); }
        if (failures) printf("--- captured stderr ---\n%s\n", [log UTF8String]);
        printf("report exception checks=%d failures=%d\n", checks, failures);
        return failures != 0;
    }
}
