/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Declarations of AppKit that Objective-C++ code uses (compiled as Objective-C++ on purpose):
// - NSWindowController has the properties windowLoaded (getter isWindowLoaded) and document,
//   and -[NSWindow windowController] can be sent .document directly;
// - the NSOpenGLCP* parameter names are of type NSOpenGLContextParameter, so that they can be passed to
//   -setValues:forParameter: and used as case labels;
// - <Cocoa/Cocoa.h> provides gettimeofday() and struct timeval (through the printing headers).
// Results as on macOS 26.7.3. Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;

static void expect(bool ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

static int classify(NSOpenGLContextParameter p) {
    switch (p) {
    case NSOpenGLCPSwapInterval: return 1;
    case NSOpenGLCPSurfaceOpacity: return 2;
    default: return 0;
    }
}

int main() {
    @autoreleasepool {
        NSWindowController *controller = [[[NSWindowController alloc] initWithWindow:nil] autorelease];
        expect(!controller.windowLoaded, "windowLoaded is NO without a window");
        expect([controller isWindowLoaded] == controller.windowLoaded, "windowLoaded is read by -isWindowLoaded");
        expect(controller.document == nil, "document is nil at first");

        NSObject *doc = [[[NSObject alloc] init] autorelease];
        controller.document = doc;
        expect(controller.document == doc, "document property round trip");
        controller.document = nil;

        NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled
            backing:NSBackingStoreBuffered defer:YES] autorelease];
        [controller setWindow:window];
        [window setWindowController:controller];
        id viaWindow = [window windowController].document;
        expect(viaWindow == nil, "dot syntax on [window windowController] reaches document");

        expect(classify(NSOpenGLCPSwapInterval) == 1 && classify(NSOpenGLCPSurfaceOpacity) == 2,
               "NSOpenGLCP constants are usable as case labels");
        NSOpenGLContextParameter p = NSOpenGLCPSurfaceOrder;
        expect(p == NSOpenGLContextParameterSurfaceOrder, "NSOpenGLCP constants have the parameter type");

        struct timeval tv;
        expect(gettimeofday(&tv, NULL) == 0 && tv.tv_sec > 0, "gettimeofday is declared by Cocoa.h");
    }
    return failures ? 1 : 0;
}
