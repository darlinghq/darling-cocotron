// Copyright (C) 2026 Lubos Dolezel
// Checks properties of -[NSWindow layoutIfNeeded] observed on macOS 26.1 (Mac probe X39):
// (a) the automatic display cycle routes layout through -[NSWindow layoutIfNeeded], so overrides and swizzles run;
// (b) direct -[NSWindow layoutIfNeeded] lays out views in the window's toolbar (outside contentView), not only contentView;
// (c) direct -[NSWindow layoutIfNeeded] and -[NSWindow updateConstraintsIfNeeded] update constraints across content and toolbar views;
// (d) direct -[NSWindow displayIfNeeded] does not call -[NSWindow layoutIfNeeded], while -[NSWindow display] does;
// (e) a hidden window does not call -[NSWindow layoutIfNeeded] during a display cycle.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(name, cond) do { if (cond) printf("PASS %s\n", name); else { printf("FAIL %s\n", name); ++failures; } fflush(stdout); } while (0)

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

@interface ProbeWindow : NSWindow
@property int layoutIfNeededCalls;
@property BOOL ignoreNextOwnCall;
@end
@implementation ProbeWindow
- (void)layoutIfNeeded {
    if (!self.ignoreNextOwnCall)
        self.layoutIfNeededCalls++;
    [super layoutIfNeeded];
}
@end

@interface CountingView : NSView
@property int layoutCalls, updateCalls;
@end
@implementation CountingView
- (void)layout { self.layoutCalls++; [super layout]; }
- (void)updateConstraints { self.updateCalls++; [super updateConstraints]; }
@end

@interface ToolbarHost : NSObject <NSToolbarDelegate>
@property (retain) CountingView *toolbarView;
@end
@implementation ToolbarHost
- (void)dealloc {
    [_toolbarView release];
    [super dealloc];
}
- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar { return @[ @"T" ]; }
- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar { return @[ @"T" ]; }
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)ident willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:ident] autorelease];
    [item setView:self.toolbarView];
    return item;
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        ProbeWindow *win = [[ProbeWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                                          styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable)
                                                            backing:NSBackingStoreBuffered
                                                              defer:NO];
        [win setReleasedWhenClosed:NO];
        CountingView *contentChild = [[CountingView alloc] initWithFrame:NSMakeRect(10, 10, 100, 100)];
        [[win contentView] addSubview:contentChild];

        CountingView *toolbarChild = [[CountingView alloc] initWithFrame:NSMakeRect(0, 0, 60, 24)];
        ToolbarHost *host = [[ToolbarHost alloc] init];
        host.toolbarView = toolbarChild;
        NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"LayoutIfNeededTest"];
        [tb setDelegate:host];
        [win setToolbar:tb];

        [win orderFront:nil];
        spin(1.0);
        CHECK("window visible", [win isVisible]);
        CHECK("toolbar view is in window and outside contentView",
              [toolbarChild window] == win && ![toolbarChild isDescendantOf:[win contentView]]);

        // (a) automatic display cycle calls -[NSWindow layoutIfNeeded]
        int w0 = win.layoutIfNeededCalls;
        int v0 = contentChild.layoutCalls;
        [contentChild setNeedsLayout:YES];
        spin(0.5);
        CHECK("automatic display cycle calls -[NSWindow layoutIfNeeded]", win.layoutIfNeededCalls > w0);
        CHECK("content view was laid out in automatic cycle", contentChild.layoutCalls > v0 && ![contentChild needsLayout]);

        // (b) direct -[NSWindow layoutIfNeeded] lays out toolbar views outside contentView
        int t0 = toolbarChild.layoutCalls;
        [toolbarChild setNeedsLayout:YES];
        win.ignoreNextOwnCall = YES;
        [win layoutIfNeeded];
        win.ignoreNextOwnCall = NO;
        CHECK("direct -[NSWindow layoutIfNeeded] lays out toolbar item view",
              toolbarChild.layoutCalls > t0 && ![toolbarChild needsLayout]);

        // (c) direct -[NSWindow layoutIfNeeded] and -[NSWindow updateConstraintsIfNeeded] update constraints
        int u0 = contentChild.updateCalls;
        [contentChild setNeedsUpdateConstraints:YES];
        win.ignoreNextOwnCall = YES;
        [win layoutIfNeeded];
        win.ignoreNextOwnCall = NO;
        CHECK("direct -[NSWindow layoutIfNeeded] updates content constraints",
              contentChild.updateCalls > u0 && ![contentChild needsUpdateConstraints]);

        int tu0 = toolbarChild.updateCalls;
        [toolbarChild setNeedsUpdateConstraints:YES];
        [win updateConstraintsIfNeeded];
        CHECK("direct -[NSWindow updateConstraintsIfNeeded] updates toolbar constraints",
              toolbarChild.updateCalls > tu0 && ![toolbarChild needsUpdateConstraints]);

        // (d) direct -[NSWindow displayIfNeeded] does not call -layoutIfNeeded; -[NSWindow display] does
        spin(0.5);
        w0 = win.layoutIfNeededCalls;
        v0 = contentChild.layoutCalls;
        [contentChild setNeedsLayout:YES];
        [win displayIfNeeded];
        CHECK("direct -[NSWindow displayIfNeeded] does not call -layoutIfNeeded",
              win.layoutIfNeededCalls == w0 && contentChild.layoutCalls == v0 && [contentChild needsLayout]);

        w0 = win.layoutIfNeededCalls;
        v0 = contentChild.layoutCalls;
        [contentChild setNeedsLayout:YES];
        [win display];
        CHECK("direct -[NSWindow display] calls -layoutIfNeeded and lays out view",
              win.layoutIfNeededCalls == w0 + 1 && contentChild.layoutCalls > v0 && ![contentChild needsLayout]);

        // (e) hidden window does not call -[NSWindow layoutIfNeeded] during display cycle
        spin(0.5);
        CHECK("visible window cleared viewsNeedDisplay before hiding", ![win viewsNeedDisplay]);
        [win orderOut:nil];
        w0 = win.layoutIfNeededCalls;
        [contentChild setNeedsLayout:YES];
        spin(0.5);
        [NSApp nextEventMatchingMask:NSEventMaskAny
                           untilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]
                              inMode:NSDefaultRunLoopMode
                             dequeue:YES];
        CHECK("hidden window does not call -[NSWindow layoutIfNeeded] on cycle",
              win.layoutIfNeededCalls == w0 && [contentChild needsLayout]);

        [win close];
        [win setToolbar:nil];
        [tb release];
        [host release];
        [toolbarChild release];
        [contentChild release];
        [win release];
    }
    printf(failures ? "FAILED\n" : "ALL-PASS\n");
    return failures ? 1 : 0;
}
