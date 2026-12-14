// Copyright (C) 2026 Lubos Dolezel
//
// test_quirk_button_content_view: SwiftUI's button, an NSButton subclass, sends -setContentView: to the
// button, which the public headers do not declare. The view becomes a subview that keeps the frame it had (macOS
// 26.7.3 neither fills the button nor follows its size); nil removes it; the getter returns it.
//
// Build: clang -fobjc-arc -framework AppKit appkit-button-content-view.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSButton (ContentViewProbe)
- (NSView *)contentView;
- (void)setContentView:(NSView *)view;
@end

@interface ClickTarget : NSObject {
    int _clicks;
}
@property int clicks;
- (void)fire:(id)sender;
@end
@implementation ClickTarget
@synthesize clicks = _clicks;
- (void)fire:(id)sender { self.clicks++; }
@end

@interface HostButton : NSButton
@end
@implementation HostButton
@end

static void test_quirk_button_content_view(void) {
    HostButton *button = [[HostButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)];
    CHECK([button respondsToSelector:@selector(setContentView:)]);
    CHECK([button isKindOfClass:[NSButton class]]);
    CHECK([button contentView] == nil);
    NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(5, 5, 10, 10)];
    [button setContentView:content];
    CHECK([button contentView] == content);
    CHECK([content superview] == button);
    CHECK(NSEqualRects([content frame], NSMakeRect(5, 5, 10, 10)));
    CHECK([content autoresizingMask] == NSViewNotSizable);
    [button setFrameSize:NSMakeSize(140, 40)];
    CHECK(NSEqualRects([content frame], NSMakeRect(5, 5, 10, 10)));
    NSView *second = [[NSView alloc] initWithFrame:NSZeroRect];
    [button setContentView:second];
    CHECK([content superview] == nil);
    CHECK([second superview] == button);
    [button setContentView:nil];
    CHECK([button contentView] == nil);
    CHECK([second superview] == nil);
}

// A content view that covers the button gets the click; it passes it up the responder chain to the button, which
// sends its action.
static void test_button_content_view_click(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100)
                                                   styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    HostButton *button = [[HostButton alloc] initWithFrame:NSMakeRect(20, 20, 100, 30)];
    ClickTarget *target = [[ClickTarget alloc] init];
    [button setTarget:target];
    [button setAction:@selector(fire:)];
    [button setContentView:[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)]];
    [[window contentView] addSubview:button];
    NSPoint centre = [button convertPoint:NSMakePoint(50, 15) toView:nil];
    NSEvent *(^event)(NSEventType) = ^NSEvent *(NSEventType type) {
        return [NSEvent mouseEventWithType:type location:centre modifierFlags:0 timestamp:0
                              windowNumber:[window windowNumber] context:nil eventNumber:0 clickCount:1 pressure:1];
    };
    NSView *hit = [[window contentView] hitTest:[[window contentView] convertPoint:centre fromView:nil]];
    CHECK(hit == [button contentView]);
    // the button tracks the mouse until the button goes up, so the mouse-up is queued first
    [NSApp postEvent:event(NSEventTypeLeftMouseUp) atStart:NO];
    [hit mouseDown:event(NSEventTypeLeftMouseDown)];
    CHECK(target.clicks == 1);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_quirk_button_content_view();
        test_button_content_view_click();
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
