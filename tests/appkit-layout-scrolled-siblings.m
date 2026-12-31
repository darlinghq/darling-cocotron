// Copyright (C) 2026 Lubos Dolezel
//
// A view in a clip view that constraints tie to one placed by its frame stays next to it, wherever the clip view is scrolled to
// when the layout is solved. The values are those of macOS 27.3. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void check(const char *when, NSView *view, CGFloat x, CGFloat y, CGFloat side) {
    NSRect f = [view frame];
    BOOL good = f.origin.x == x && f.origin.y == y && f.size.width == side && f.size.height == side;
    printf("%s %s: %g %g %g %g\n", good ? "ok  " : "FAIL", when, f.origin.x, f.origin.y, f.size.width, f.size.height);
    failures += !good;
}

@interface Flipped : NSView
@end
@implementation Flipped
- (BOOL) isFlipped { return YES; }
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 400) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: YES];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 250, 100, 100)] autorelease];
    [[window contentView] addSubview: scroll];
    [scroll setDocumentView: [[[Flipped alloc] initWithFrame: NSMakeRect(0, 0, 100, 1000)] autorelease]];
    NSClipView *clip = [scroll contentView];
    NSView *fixed = [[[NSView alloc] initWithFrame: NSMakeRect(5, 300, 30, 30)] autorelease], *tied = [[[NSView alloc] init] autorelease];
    [clip addSubview: fixed];
    [clip addSubview: tied];
    [tied setTranslatesAutoresizingMaskIntoConstraints: NO];
    NSLayoutConstraint *side = [[tied widthAnchor] constraintEqualToConstant: 20];
    [NSLayoutConstraint activateConstraints: [NSArray arrayWithObjects: side, [[tied heightAnchor] constraintEqualToAnchor: [tied widthAnchor]],
            [[tied leadingAnchor] constraintEqualToAnchor: [fixed trailingAnchor] constant: 5],
            [[tied topAnchor] constraintEqualToAnchor: [fixed topAnchor] constant: 3], nil]];
    [window layoutIfNeeded];
    check("not scrolled", tied, 40, 303, 20);
    [clip scrollToPoint: NSMakePoint(0, 100)];
    [window layoutIfNeeded];
    check("scrolled", tied, 40, 303, 20);
    [side setConstant: 22];
    [window layoutIfNeeded];
    check("solved while scrolled", tied, 40, 303, 22);
    check("the one with a frame", fixed, 5, 300, 30);
    printf(failures ? "FAIL\n" : "PASS\n");
    [pool release];
    return failures != 0;
}
