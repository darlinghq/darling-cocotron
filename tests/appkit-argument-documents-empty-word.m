// Copyright (C) 2026 Lubos Dolezel
//
// An empty word in the process arguments names no document: a launch offers it to nothing. A launcher script that
// adds an empty argument (for example from an unset variable in "$@") must not make the application's delegate or
// its document controller open "". Not verified on macOS: an empty path is no valid document location, so it is
// skipped here.
// Usage: appkit-argument-documents-empty-word '' [word ...]; prints PASS or FAIL. The words after the empty one are
// still offered to the delegate, one call each. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int openFileCalls, emptyCalls;

@interface FileDelegate : NSObject <NSApplicationDelegate>
@end
@implementation FileDelegate
- (BOOL) application: (NSApplication *) application openFile: (NSString *) file {
    openFileCalls++;
    if ([file length] == 0)
        emptyCalls++;
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        int words = 0;
        for (int i = 1; i < argc; i++) {
            if (argv[i][0] == '-')
                i++;
            else if (argv[i][0] != '\0')
                words++;
        }
        [NSApp setDelegate: [[FileDelegate alloc] init]];
        [NSApp finishLaunching];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];

        BOOL ok = emptyCalls == 0 && openFileCalls == words;
        printf("%s %d word(s) with content: %d openFile call(s) (want %d), %d for an empty word (want 0)\n",
               ok ? "PASS" : "FAIL", words, openFileCalls, words, emptyCalls);
        return ok ? 0 : 1;
    }
}
