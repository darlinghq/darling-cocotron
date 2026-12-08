// Copyright (C) 2026 Lubos Dolezel
//
// NSViewController receives -viewWillLayout immediately before its view's -layout
// and -viewDidLayout immediately after its view's -layout during a layout pass.
//
// Documented: https://developer.apple.com/documentation/appkit/nsviewcontroller/viewwilllayout()
//             https://developer.apple.com/documentation/appkit/nsviewcontroller/viewdidlayout()
//
// Build: clang -framework AppKit appkit-viewcontroller-view-will-did-layout.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); \
            failures++; \
        } \
    } while (0)

@interface ControlledLayoutView : NSView {
@public
    NSMutableArray *_log;
    NSString *_label;
}
@end

@implementation ControlledLayoutView
- (void) dealloc {
    [_log release];
    [_label release];
    [super dealloc];
}
- (void) layout {
    [_log addObject: [NSString stringWithFormat: @"%@.layout", _label]];
    [super layout];
}
@end

@interface SpyViewController : NSViewController {
@public
    NSMutableArray *_log;
    NSString *_label;
}
@end

@implementation SpyViewController
- (void) dealloc {
    [_log release];
    [_label release];
    [super dealloc];
}
- (void) viewWillLayout {
    [super viewWillLayout];
    [_log addObject: [NSString stringWithFormat: @"%@.will", _label]];
}
- (void) viewDidLayout {
    [super viewDidLayout];
    [_log addObject: [NSString stringWithFormat: @"%@.did", _label]];
}
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSMutableArray *log = [NSMutableArray array];

    NSWindow *window = [[[NSWindow alloc]
            initWithContentRect: NSMakeRect(0, 0, 300, 200)
                      styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                        backing: NSBackingStoreBuffered
                          defer: NO] autorelease];

    ControlledLayoutView *rootView = [[[ControlledLayoutView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    rootView->_log = [log retain];
    rootView->_label = [@"root" retain];

    SpyViewController *rootVC = [[[SpyViewController alloc] init] autorelease];
    rootVC->_log = [log retain];
    rootVC->_label = [@"root" retain];
    [rootVC setView: rootView];

    ControlledLayoutView *childView = [[[ControlledLayoutView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    childView->_log = [log retain];
    childView->_label = [@"child" retain];

    SpyViewController *childVC = [[[SpyViewController alloc] init] autorelease];
    childVC->_log = [log retain];
    childVC->_label = [@"child" retain];
    [childVC setView: childView];
    [rootVC addChildViewController: childVC];
    [rootView addSubview: childView];

    [window setContentView: rootView];
    [window layoutIfNeeded];

    NSArray *expectedInitial = @[
        @"root.will", @"root.layout", @"root.did",
        @"child.will", @"child.layout", @"child.did"
    ];
    CHECK([log isEqualToArray: expectedInitial]);

    // Idle layout pass invokes nothing.
    [log removeAllObjects];
    [window layoutIfNeeded];
    CHECK([log count] == 0);

    // Dirtying only childView invokes only child's pair around childView's layout.
    [childView setNeedsLayout: YES];
    [window layoutIfNeeded];
    NSArray *expectedChildOnly = @[@"child.will", @"child.layout", @"child.did"];
    CHECK([log isEqualToArray: expectedChildOnly]);

    // Default NSViewController responds to both selectors without error.
    NSViewController *plainVC = [[[NSViewController alloc] init] autorelease];
    CHECK([plainVC respondsToSelector: @selector(viewWillLayout)]);
    CHECK([plainVC respondsToSelector: @selector(viewDidLayout)]);
    [plainVC viewWillLayout];
    [plainVC viewDidLayout];

    [pool drain];
    if (failures == 0)
        printf("PASS appkit-viewcontroller-view-will-did-layout\n");
    return failures != 0;
}
