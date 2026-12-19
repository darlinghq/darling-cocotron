/*
Regression test for NSView zeroing weak _nextKeyView and _previousKeyView references on dealloc.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        failures++;
}

@interface BindingModel : NSObject {
    BOOL _flag;
}
@property(nonatomic, assign) BOOL flag;
@end

@implementation BindingModel
@synthesize flag = _flag;
@end

@interface DeallocTrackedView : NSView {
@public
    BOOL *_deallocFlag;
}
@end

@implementation DeallocTrackedView
- (void) dealloc {
    if (_deallocFlag != NULL)
        *_deallocFlag = YES;
    [super dealloc];
}
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSView *a = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    NSView *b = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    NSView *c = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];

    // Drain objc_loadWeak autoreleases before releasing b so b deallocates immediately.
    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
    [a setNextKeyView: b];
    [b setNextKeyView: c];
    expect([a nextKeyView] == b && [b previousKeyView] == a, "a <-> b linked");
    expect([b nextKeyView] == c && [c previousKeyView] == b, "b <-> c linked");
    [inner release];

    // Clearing nextKeyView with nil detaches the target's back-pointer.
    NSView *x = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    NSView *z = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    inner = [[NSAutoreleasePool alloc] init];
    [x setNextKeyView: z];
    expect([x nextKeyView] == z && [z previousKeyView] == x, "x <-> z linked");
    [x setNextKeyView: nil];
    expect([x nextKeyView] == nil && [z previousKeyView] == nil,
           "setting nextKeyView to nil clears target previousKeyView");
    [inner release];
    [x release];
    [z release];

    // Active constraint and binding on middle view b must not prevent weak zeroing on dealloc.
    BindingModel *model = [[BindingModel alloc] init];
    inner = [[NSAutoreleasePool alloc] init];
    [[[b widthAnchor] constraintEqualToConstant: 10] setActive: YES];
    [b bind: @"hidden" toObject: model withKeyPath: @"flag" options: nil];
    [inner release];
    [b release];
    expect([a nextKeyView] == nil, "dealloc of middle view clears predecessor nextKeyView");
    expect([c previousKeyView] == nil, "dealloc of middle view clears successor previousKeyView");
    [model release];

    NSView *d = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    inner = [[NSAutoreleasePool alloc] init];
    [a setNextKeyView: d];
    expect([a nextKeyView] == d && [d previousKeyView] == a,
           "relinking predecessor after dealloc succeeds");
    [inner release];
    [d release];
    expect([a nextKeyView] == nil, "dealloc of relinked target clears predecessor nextKeyView");

    // Head release and standalone tail release.
    NSView *h = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    NSView *t = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    inner = [[NSAutoreleasePool alloc] init];
    [h setNextKeyView: t];
    expect([h nextKeyView] == t && [t previousKeyView] == h, "h <-> t linked");
    [inner release];
    [h release];
    expect([t previousKeyView] == nil, "dealloc of head clears successor previousKeyView");

    NSView *h2 = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    inner = [[NSAutoreleasePool alloc] init];
    [h2 setNextKeyView: t];
    expect([h2 nextKeyView] == t && [t previousKeyView] == h2, "h2 <-> t linked");
    [inner release];
    [t release];
    expect([h2 nextKeyView] == nil, "dealloc of tail clears predecessor nextKeyView");
    [h2 release];

    // Self-cycle clear and dealloc.
    NSView *s = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    inner = [[NSAutoreleasePool alloc] init];
    [s setNextKeyView: s];
    expect([s nextKeyView] == s && [s previousKeyView] == s, "self-cycle links both pointers");
    [s setNextKeyView: nil];
    expect([s nextKeyView] == nil && [s previousKeyView] == nil,
           "clearing self-cycle clears both pointers");
    [inner release];
    [s release];

    BOOL s2Deallocated = NO;
    DeallocTrackedView *s2 = [[DeallocTrackedView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    s2->_deallocFlag = &s2Deallocated;
    inner = [[NSAutoreleasePool alloc] init];
    [s2 setNextKeyView: s2];
    expect([s2 nextKeyView] == s2 && [s2 previousKeyView] == s2,
           "self-linked view links both pointers before release");
    [inner release];
    [s2 release];
    expect(s2Deallocated, "releasing self-linked view runs dealloc cleanly");

    // 2-node cycle teardown.
    NSView *p = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    NSView *q = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    inner = [[NSAutoreleasePool alloc] init];
    [p setNextKeyView: q];
    [q setNextKeyView: p];
    expect([p nextKeyView] == q && [p previousKeyView] == q &&
                   [q nextKeyView] == p && [q previousKeyView] == p,
           "2-node cycle links all pointers before release");
    [inner release];
    [q release];
    expect([p nextKeyView] == nil && [p previousKeyView] == nil,
           "dealloc of one view in 2-node cycle clears both links on survivor");
    [p release];

    [c release];
    [a release];
    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool release];
    return failures ? 1 : 0;
}
