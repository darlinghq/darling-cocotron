/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The constraints that a box's content view has with the box itself: Interface Builder puts the constraints that pin
// the views of a box to its edges on the box, and the nib archives the box before the views of its content are
// attached to it (a view with an accessibility description makes the nib decode it before the box that holds it).
// The constraints are in force after the nib is loaded: a view with a minimum width in the content
// of a box on the right of a window makes the box that wide, and the view next to the box gets the rest.
// The nib is compiled from appkit-nib-box-content-constraints.xib (ibtool --minimum-deployment-target 10.13).
// Needs a display. Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

// The owner refers to the box, to the view in it and to a constraint, as a window controller does.
// The nib then decodes them before the views that hold them.
@interface Owner : NSObject {
    NSWindow *window;
    NSBox *sideBox;
    NSView *sideView;
    NSLayoutConstraint *sideViewRightEdgeConstraint;
}
@property (assign) NSWindow *window;
@property (assign) NSBox *sideBox;
@property (assign) NSView *sideView;
@property (assign) NSLayoutConstraint *sideViewRightEdgeConstraint;
@end

@implementation Owner
@synthesize window, sideBox, sideView, sideViewRightEdgeConstraint;
@end

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    NSString *path;
    if (argc > 1) {
        path = [NSString stringWithUTF8String: argv[1]];
    } else {
        // The nib is next to this source, which is visible in the guest below /Volumes/SystemRoot.
        NSString *dir = [[NSString stringWithUTF8String: __FILE__] stringByDeletingLastPathComponent];
        path = [@"/Volumes/SystemRoot" stringByAppendingPathComponent:
                    [dir stringByAppendingPathComponent: @"appkit-nib-box-content-constraints.nib"]];
        if (![[NSFileManager defaultManager] fileExistsAtPath: path])
            path = [dir stringByAppendingPathComponent: @"appkit-nib-box-content-constraints.nib"];
    }

    Owner *owner = [[[Owner alloc] init] autorelease];
    NSNib *nib = [[[NSNib alloc] initWithContentsOfURL: [NSURL fileURLWithPath: path]] autorelease];
    NSArray *objects = nil;
    expect(nib != nil && [nib instantiateWithOwner: owner topLevelObjects: &objects], "the nib loads");
    NSWindow *window = [owner window];
    expect(window != nil, "the window is connected");
    if (window == nil)
        return 1;

    NSView *content = [window contentView];
    [content layoutSubtreeIfNeeded];
    NSView *board = nil;
    NSBox *box = nil;
    for (NSView *view in [content subviews]) {
        if ([view isKindOfClass: [NSBox class]])
            box = (NSBox *) view;
        else
            board = view;
    }
    expect(board != nil && box != nil, "the window has the board and the box");
    NSView *log = [[[box contentView] subviews] firstObject];
    expect(log != nil, "the box has its view");
    if (board == nil || box == nil || log == nil)
        return 1;

    NSLog(@"content %@ board %@ box %@ log %@", NSStringFromRect([content frame]), NSStringFromRect([board frame]),
          NSStringFromRect([box frame]), NSStringFromRect([log frame]));
    CGFloat total = NSWidth([content frame]);
    expect(NSWidth([box frame]) == 230, "the box is 230 wide, as its view needs");
    expect(NSMaxX([box frame]) == total, "the box is at the trailing edge of the window");
    expect(NSWidth([board frame]) == total - 230, "the view next to the box gets the rest of the width");
    expect(NSMaxX([board frame]) == NSMinX([box frame]), "the view and the box are adjacent");
    expect(NSWidth([log frame]) == NSWidth([[box contentView] frame]) &&
           NSWidth([log frame]) == 230, "the view of the box is as wide as the box");
    expect(NSHeight([board frame]) == NSHeight([content frame]) && NSHeight([box frame]) == NSHeight([content frame]),
           "both are as tall as the window");
    [pool release];
    return failures ? 1 : 0;
}
