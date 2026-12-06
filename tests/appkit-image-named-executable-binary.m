// Copyright (C) 2026 Lubos Dolezel
//
// Private system image name "NSExecutableBinary": +[NSImage imageNamed:] answers the icon of an executable file,
// which in Darling is the workspace's icon for the Unix executable type (public.unix-executable), and it
// answers the same image every time (it is kept). The name was seen at run time (an application's own assertion text and
// our imageNamed: log); the behaviour is inferred from the name (inference tier: name only), so the test pins
// our contract, not an observation of Apple's image.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSImage *image = [NSImage imageNamed: @"NSExecutableBinary"];
        CHECK(image != nil);
        CHECK(image == [NSImage imageNamed: @"NSExecutableBinary"]);
        // The workspace may hand out a new object for the type each time, so the image is the workspace's icon
        // when it is the same object or has the same representations.
        NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFileType: @"public.unix-executable"];
        CHECK(icon != nil);
        CHECK(image == icon || [[image TIFFRepresentation] isEqualToData: [icon TIFFRepresentation]]);
        CHECK([image size].width > 0 && [image size].height > 0);
        // Other unknown names stay unknown.
        CHECK([NSImage imageNamed: @"NSExecutableBinaryNoSuchImage"] == nil);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
