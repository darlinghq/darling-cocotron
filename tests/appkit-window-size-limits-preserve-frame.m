// Copyright (C) 2026 Lubos Dolezel
// Run on a display with a window manager. Link with AppKit and Foundation.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface ProbeToolbar : NSObject <NSToolbarDelegate>
@end

@implementation ProbeToolbar
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar { return @[@"first"]; }
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar { return @[@"first"]; }
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier
willBeInsertedIntoToolbar:(BOOL)inserted
{
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:identifier] autorelease];
    item.label = @"First item";
    item.image = [NSImage imageNamed:NSImageNameInfo];
    return item;
}
@end

static void pump(void)
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1.0];
    while ([deadline timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:deadline
                                             inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event) [NSApp sendEvent:event];
        [NSApp updateWindows];
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(260, 440, 350, 200)
                                                       styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                                                         backing:NSBackingStoreBuffered defer:YES];
        window.title = @"Toolbar frame probe";
        ProbeToolbar *delegate = [ProbeToolbar new];
        NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"toolbar-frame-probe"];
        toolbar.delegate = delegate;
        window.toolbar = toolbar;
        NSRect desired = [window frameRectForContentRect:NSMakeRect(260, 350, 528, 345)];
        [window setFrame:desired display:YES animate:NO];
        window.contentView = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 528, 345)] autorelease];
        NSSize limit = window.contentView.frame.size;
        window.minSize = limit;
        window.maxSize = limit;
        [window orderFront:nil];
        pump();

        NSSize frame = window.frame.size;
        NSSize content = window.contentView.frame.size;
        BOOL preserved = NSEqualSizes(frame, desired.size) && NSEqualSizes(content, limit);
        BOOL limitsStored = NSEqualSizes(window.minSize, limit) && NSEqualSizes(window.maxSize, limit);
        if (!preserved || !limitsStored) {
            fprintf(stderr, "FAIL: frame %.0f × %.0f, content %.0f × %.0f, limits retained: %d\n",
                    frame.width, frame.height, content.width, content.height, limitsStored);
            return 1;
        }
        NSSize newMaximum = NSMakeSize(limit.width, limit.height + 8);
        window.maxSize = newMaximum;
        pump();
        if (!NSEqualSizes(window.frame.size, desired.size) || !NSEqualSizes(window.maxSize, newMaximum)) {
            fputs("FAIL: changing the maximum resized the mapped window\n", stderr);
            return 1;
        }
        puts("PASS: setting window size limits preserves the current frame");
        return 0;
    }
}
