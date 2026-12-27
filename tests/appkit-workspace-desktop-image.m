/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// -[NSWorkspace desktopImageURLForScreen:] answers with a file URL (macOS 26.7.3) or nil, for a screen without a
// desktop image. Needs a window system session. Prints PASS on success.
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSScreen *screen = [NSScreen mainScreen];
    BOOL ok = screen != nil && [[NSWorkspace sharedWorkspace] respondsToSelector: @selector(desktopImageURLForScreen:)];

    if (ok) {
        NSURL *url = [[NSWorkspace sharedWorkspace] desktopImageURLForScreen: screen];
        ok = url == nil || [url isFileURL];
    }
    printf(ok ? "PASS\n" : "FAIL\n");
    [pool drain];
    return ok ? 0 : 1;
}
