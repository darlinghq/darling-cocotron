// Copyright (C) 2026 Lubos Dolezel
// Checks properties of -[NSWindow layoutIfNeeded] observed on macOS 26.1 (Mac probes X39 and X40):
// (a) the automatic display cycle routes layout through -[NSWindow layoutIfNeeded], so overrides and swizzles run;
// (b) direct -[NSWindow layoutIfNeeded] lays out views in the window's toolbar (outside contentView), not only contentView;
// (c) direct -[NSWindow layoutIfNeeded] and -[NSWindow updateConstraintsIfNeeded] update constraints across content and toolbar views,
//     while a settled -[NSWindow layoutIfNeeded] does not re-run constraint updates;
// (d) direct -[NSWindow displayIfNeeded] with viewsNeedDisplay == NO (and no -updateConstraints override) does not call -layoutIfNeeded,
//     while -[NSWindow display] does, guards against reentrancy, and skips drawing if layout hides the window;
// (e) a hidden window does not call -[NSWindow layoutIfNeeded] during a display cycle or -[NSWindow display].
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(name, cond) do { if (cond) printf("PASS %s\n", name); else { printf("FAIL %s\n", name); ++failures; } fflush(stdout); } while (0)

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

@interface ProbeWindow : NSWindow {
    int _layoutIfNeededCalls;
}
@property int layoutIfNeededCalls;
@end
@implementation ProbeWindow
@synthesize layoutIfNeededCalls = _layoutIfNeededCalls;
- (void)layoutIfNeeded {
    _layoutIfNeededCalls++;
    [super layoutIfNeeded];
}
@end

@interface CountingView : NSView {
    int _layoutCalls;
    int _updateCalls;
}
@property int layoutCalls;
@property int updateCalls;
@end
@implementation CountingView
@synthesize layoutCalls = _layoutCalls;
@synthesize updateCalls = _updateCalls;
- (void)layout { _layoutCalls++; [super layout]; }
- (void)updateConstraints { _updateCalls++; [super updateConstraints]; }
@end

// Does not override -updateConstraints: Mac probe X40 showed that overriding -updateConstraints
// makes macOS 26.1 run layout inside -[NSWindow displayIfNeeded] even when viewsNeedDisplay == NO.
@interface LayoutOnlyView : NSView {
    int _layoutCalls;
    int _drawCalls;
    BOOL _reenterDisplayOnLayout;
    BOOL _hideWindowOnLayout;
}
@property int layoutCalls;
@property int drawCalls;
@property BOOL reenterDisplayOnLayout;
@property BOOL hideWindowOnLayout;
@end
@implementation LayoutOnlyView
@synthesize layoutCalls = _layoutCalls;
@synthesize drawCalls = _drawCalls;
@synthesize reenterDisplayOnLayout = _reenterDisplayOnLayout;
@synthesize hideWindowOnLayout = _hideWindowOnLayout;
- (void)layout {
    _layoutCalls++;
    [super layout];
    if (_reenterDisplayOnLayout) {
        _reenterDisplayOnLayout = NO;
        [[self window] display];
    }
    if (_hideWindowOnLayout) {
        _hideWindowOnLayout = NO;
        [[self window] orderOut:nil];
    }
}
- (void)drawRect:(NSRect)dirtyRect {
    _drawCalls++;
    [super drawRect:dirtyRect];
}
@end

@interface ToolbarHost : NSObject <NSToolbarDelegate> {
    CountingView *_toolbarView;
}
@property (retain) CountingView *toolbarView;
@end
@implementation ToolbarHost
@synthesize toolbarView = _toolbarView;
- (void)dealloc {
    [_toolbarView release];
    [super dealloc];
}
- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar { return @[ @"T" ]; }
- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar { return @[ @"T" ]; }
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)ident willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:ident] autorelease];
    [item setView:_toolbarView];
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
        [win layoutIfNeeded];
        CHECK("direct -[NSWindow layoutIfNeeded] lays out toolbar item view",
              toolbarChild.layoutCalls > t0 && ![toolbarChild needsLayout]);

        // (c) direct -[NSWindow layoutIfNeeded] and -[NSWindow updateConstraintsIfNeeded] update constraints;
        //     a settled -[NSWindow layoutIfNeeded] does not re-run constraint updates
        int u0 = contentChild.updateCalls;
        [contentChild setNeedsUpdateConstraints:YES];
        [win layoutIfNeeded];
        CHECK("direct -[NSWindow layoutIfNeeded] updates content constraints",
              contentChild.updateCalls > u0 && ![contentChild needsUpdateConstraints]);

        int tu0 = toolbarChild.updateCalls;
        [toolbarChild setNeedsUpdateConstraints:YES];
        [win updateConstraintsIfNeeded];
        CHECK("direct -[NSWindow updateConstraintsIfNeeded] updates toolbar constraints",
              toolbarChild.updateCalls > tu0 && ![toolbarChild needsUpdateConstraints]);

        [win layoutIfNeeded];
        u0 = contentChild.updateCalls;
        v0 = contentChild.layoutCalls;
        [win layoutIfNeeded];
        CHECK("settled -[NSWindow layoutIfNeeded] skips redundant updates and layout",
              contentChild.updateCalls == u0 && contentChild.layoutCalls == v0);

        // (d) direct -[NSWindow displayIfNeeded] with viewsNeedDisplay == NO does not call -layoutIfNeeded
        //     (X40: view without -updateConstraints override); -[NSWindow display] does, guards reentrancy,
        //     clears viewsNeedDisplay, and skips drawing if layout hides the window
        LayoutOnlyView *plainChild = [[LayoutOnlyView alloc] initWithFrame:NSMakeRect(120, 10, 80, 80)];
        [[win contentView] addSubview:plainChild];
        spin(0.5);

        w0 = win.layoutIfNeededCalls;
        v0 = plainChild.layoutCalls;
        [plainChild setNeedsLayout:YES];
        [win setViewsNeedDisplay:NO];
        [win displayIfNeeded];
        CHECK("direct -[NSWindow displayIfNeeded] with viewsNeedDisplay NO skips -layoutIfNeeded",
              win.layoutIfNeededCalls == w0 && plainChild.layoutCalls == v0 && [plainChild needsLayout]);

        w0 = win.layoutIfNeededCalls;
        v0 = plainChild.layoutCalls;
        plainChild.reenterDisplayOnLayout = YES;
        [plainChild setNeedsLayout:YES];
        [win display];
        CHECK("direct -[NSWindow display] calls -layoutIfNeeded once even on reentrant display",
              win.layoutIfNeededCalls == w0 + 1 && plainChild.layoutCalls == v0 + 1 &&
              ![plainChild needsLayout] && ![win viewsNeedDisplay]);

        int d0 = plainChild.drawCalls;
        w0 = win.layoutIfNeededCalls;
        plainChild.hideWindowOnLayout = YES;
        [plainChild setNeedsLayout:YES];
        [win display];
        CHECK("-[NSWindow display] skips drawing when -layout hides the window",
              win.layoutIfNeededCalls == w0 + 1 && plainChild.drawCalls == d0 &&
              ![win isVisible] && [win viewsNeedDisplay]);

        // (e) hidden window does not call -[NSWindow layoutIfNeeded] on display or display cycle
        [win orderFront:nil];
        spin(0.5);
        CHECK("visible window cleared viewsNeedDisplay before hiding", ![win viewsNeedDisplay]);
        [win orderOut:nil];
        w0 = win.layoutIfNeededCalls;
        [plainChild setNeedsLayout:YES];
        [win setViewsNeedDisplay:NO];
        [win display];
        CHECK("hidden -[NSWindow display] skips -layoutIfNeeded and marks viewsNeedDisplay",
              win.layoutIfNeededCalls == w0 && [plainChild needsLayout] && [win viewsNeedDisplay]);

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
        [plainChild release];
        [toolbarChild release];
        [contentChild release];
        [win release];
    }
    printf(failures ? "FAILED\n" : "ALL-PASS\n");
    return failures ? 1 : 0;
}
