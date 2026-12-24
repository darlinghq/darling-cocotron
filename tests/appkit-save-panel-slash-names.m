// Copyright (C) 2026 Lubos Dolezel
//
// The name field of NSSavePanel holds a display name, in which "/" is a character
// like any other: the file of the name "a/b" is "a:b", and a ":" in a name that
// the program gives is shown as "/". Observed on macOS 10.14.4.
// The panel is run modally and confirmed with -ok:. Needs a display. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

static void expectSaved(NSString *directory, NSString *given, NSString *shown, NSString *expected) {
    NSSavePanel *panel = [NSSavePanel savePanel];
    [panel setDirectoryURL: [NSURL fileURLWithPath: directory]];
    [panel setNameFieldStringValue: given];
    NSString *field = [[[panel nameFieldStringValue] copy] autorelease];
    [panel performSelector: @selector(ok:) withObject: nil afterDelay: 0.5
                   inModes: @[NSModalPanelRunLoopMode, NSDefaultRunLoopMode]];
    NSInteger result = [panel runModal];
    NSString *path = [[panel URL] path];
    BOOL ok = result == NSModalResponseOK && [field isEqualToString: shown] &&
              [path isEqualToString: [directory stringByAppendingPathComponent: expected]];
    printf("%s \"%s\": field \"%s\" (expected \"%s\"), saved as \"%s\" (expected \"%s\")\n", ok ? "PASS" : "FAIL",
           [given UTF8String], [field UTF8String], [shown UTF8String], path ? [path UTF8String] : "(none)",
           [expected UTF8String]);
    failures += !ok;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        char temp[] = "/tmp/darling-save-panel-XXXXXX";
        if (!mkdtemp(temp))
            return 2;
        NSString *directory = [NSString stringWithUTF8String: temp];

        expectSaved(directory, @"e/f", @"e/f", @"e:f");
        expectSaved(directory, @"g:h", @"g/h", @"g:h");
        expectSaved(directory, @"Game (1/2)", @"Game (1/2)", @"Game (1:2)");
        expectSaved(directory, @"plain", @"plain", @"plain");

        [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}
