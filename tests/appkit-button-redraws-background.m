// Copyright (C) 2026 Lubos Dolezel
//
// A button does not fill its bounds, so it is not opaque, and redrawing it redraws what is behind it. Without that the
// half transparent bezel of a button that becomes disabled is drawn over its old pixels: a button that disabled itself
// in its own action stayed blue. -isOpaque is NO for every bezel style on macOS 10.14.4 and 26.7.3.
//
// Build: clang -fobjc-arc -framework AppKit appkit-button-redraws-background.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The content view remembers what it was asked to redraw.
@interface Behind : NSView {
  @public
    NSRect redrawn;
}
@end
@implementation Behind
- (void) drawRect: (NSRect) rect {
    redrawn = NSUnionRect(redrawn, rect);
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(20, 20, 86, 32)];
        [b setTitle: @"Button"];
        for (int style = 0; style <= 15; style++) {
            [b setBezelStyle: (NSBezelStyle) style];
            if ([b isOpaque] || [[b cell] isOpaque]) {
                fprintf(stderr, "FAIL: a button of bezel style %d is opaque\n", style);
                failures++;
            }
        }
        NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 26) pullsDown: NO];
        CHECK(![popup isOpaque]);

        [b setBezelStyle: NSBezelStyleRounded];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        Behind *content = [[Behind alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
        [window setContentView: content];
        [content addSubview: b];
        [window orderFront: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
        [window displayIfNeeded];
        content->redrawn = NSZeroRect;

        [b setEnabled: NO];
        [window displayIfNeeded];
        // Where the views have layers, as on macOS, the background keeps its pixels and is not drawn again.
        if ([content layer] == nil && [[content superview] layer] == nil)
            CHECK(NSContainsRect(content->redrawn, [b frame]));
        else
            printf("layer backed: the redraw of the background is not checked\n");

        printf("%s (%d failures)\n", failures ? "FAILED" : "PASS", failures);
        fflush(stdout);
        _exit(failures ? 1 : 0);
    }
}
