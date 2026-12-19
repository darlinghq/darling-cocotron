// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test: NSWindow answers -document with the document of its window controller (nil when there is none).
// Observed on Mac OS X 10.14.4. Build: clang -fno-objc-arc -framework AppKit appkit-window-document.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered
                                                      defer: YES];
        CHECK([NSWindow instancesRespondToSelector: @selector(document)]);
        CHECK([w respondsToSelector: @selector(document)]);
        CHECK([w performSelector: @selector(document)] == nil);

        NSDocument *doc = [[NSDocument alloc] init];
        NSWindowController *wc = [[NSWindowController alloc] initWithWindow: w];
        [doc addWindowController: wc];
        CHECK([w performSelector: @selector(document)] == doc);
        [wc setDocument: nil];
        CHECK([w performSelector: @selector(document)] == nil);
        [wc release];
        [doc release];
        [w release];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
