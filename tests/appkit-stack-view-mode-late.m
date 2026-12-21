// Copyright (C) 2026 Lubos Dolezel
//
// An NSStackView decides whether to arrange its views by constraints before its subtree's constraint update, which
// can change the answer: an arranged view can make its first constraints in its own update (an NSGridView does), and
// a stack view's update turns off a nested stack view's autoresizing translation after that one was updated. Either
// change must take effect in the same layout pass. On macOS a stack view's arranged views are arranged by
// constraints (black-box Mac probe X43 p09-out:4, macOS 26.1: an NSGridView in a stack view reads
// translatesAutoresizingMaskIntoConstraints 0); the frames below are derived from the stack's spacing.
// Build: clang -framework AppKit appkit-stack-view-mode-late.m (no ARC)
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *format, ...) {
    va_list args;
    va_start(args, format);
    printf("%s: ", ok ? "check" : "FAIL");
    vprintf(format, args);
    printf("\n");
    fflush(stdout);
    va_end(args);
    failures += !ok;
}

@interface FixedBox : NSView {
@public
    NSSize _size;
}
@end
@implementation FixedBox
- (NSSize) intrinsicContentSize {
    return _size;
}
@end

static FixedBox *box(CGFloat width, CGFloat height) {
    FixedBox *view = [[[FixedBox alloc] initWithFrame: NSMakeRect(0, 0, width, height)] autorelease];
    view->_size = NSMakeSize(width, height);
    return view;
}

// A view that makes its own width constraint in its constraint update once asked to, as an NSGridView makes its
// constraints in its first update.
@interface LateBox : FixedBox {
@public
    BOOL _wantsWidth;
    NSLayoutConstraint *_width;
}
@end
@implementation LateBox
- (void) updateConstraints {
    if (_wantsWidth && _width == nil) {
        _width = [[[self widthAnchor] constraintEqualToConstant: 40] retain];
        [_width setActive: YES];
    }
    [super updateConstraints];
}
@end

static NSView *windowRoot(void) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered defer: YES] autorelease];
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];

    [window setContentView: root];
    return root;
}

// A stack view placed by its frame arranges a view by frames until the view makes a constraint of its own in its
// update; that pass must already arrange it by constraints.
static void testViewThatGainsConstraintsInItsUpdate(void) {
    NSView *root = windowRoot();
    LateBox *late = [[[LateBox alloc] initWithFrame: NSMakeRect(0, 0, 30, 20)] autorelease];
    NSStackView *stack;

    late->_size = NSMakeSize(30, 20);
    stack = [NSStackView stackViewWithViews: @[ late, box(50, 10) ]];
    [stack setOrientation: NSUserInterfaceLayoutOrientationVertical];
    [stack setAlignment: NSLayoutAttributeLeading];
    [stack setFrame: NSMakeRect(0, 0, 200, 100)];
    [root addSubview: stack];
    [root layoutSubtreeIfNeeded];
    // Not asserted: whether the view is still arranged by frames at this point. macOS 10.14.4 already arranges it
    // by constraints here (black-box run of this test), so only the state after the view's own update is checked.
    printf("note: before its update the view %s arranged by frames\n",
           [late translatesAutoresizingMaskIntoConstraints] ? "is" : "is not");

    late->_wantsWidth = YES;
    [late setNeedsUpdateConstraints: YES];
    [root layoutSubtreeIfNeeded];
    expect(late->_width != nil && [late->_width isActive], "the view made its constraint in this pass");
    expect(![late translatesAutoresizingMaskIntoConstraints], "the same pass arranges it by constraints");
    expect(fabs(NSWidth([late frame]) - 40) < .01, "its own width applies: %g", NSWidth([late frame]));
}

// A section stack view (header and body) nested in a pane that Auto Layout places is arranged by constraints in the
// first pass: 20 + 8 + 30 high.
static void testNestedStackViewInTheFirstPass(void) {
    NSView *root = windowRoot();
    FixedBox *header = box(80, 20), *body = box(60, 30);
    NSStackView *section = [NSStackView stackViewWithViews: @[ header, body ]];
    NSStackView *pane = [NSStackView stackViewWithViews: @[ section ]];

    [section setOrientation: NSUserInterfaceLayoutOrientationVertical];
    [section setSpacing: 8];
    [pane setOrientation: NSUserInterfaceLayoutOrientationVertical];
    [pane setTranslatesAutoresizingMaskIntoConstraints: NO];
    [root addSubview: pane];
    [[[pane topAnchor] constraintEqualToAnchor: [root topAnchor]] setActive: YES];
    [[[pane leadingAnchor] constraintEqualToAnchor: [root leadingAnchor]] setActive: YES];
    [root layoutSubtreeIfNeeded];
    expect(![section translatesAutoresizingMaskIntoConstraints], "the pane arranges the section by constraints");
    expect(![header translatesAutoresizingMaskIntoConstraints] && ![body translatesAutoresizingMaskIntoConstraints],
           "the section arranges its views by constraints in the same pass");
    expect(fabs(NSHeight([section frame]) - 58) < .01 && fabs(NSHeight([pane frame]) - 58) < .01, "section and pane 58 high: %g, %g",
           NSHeight([section frame]), NSHeight([pane frame]));
}

int main(void) {
    @autoreleasepool {
        testViewThatGainsConstraintsInItsUpdate();
        testNestedStackViewInTheFirstPass();
    }
    printf("%s (%d failures)\nrc=%d\n", failures ? "FAIL" : "PASS", failures, failures ? 1 : 0);
    fflush(stdout);
    return failures ? 1 : 0;
}
