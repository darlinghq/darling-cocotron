// Copyright (C) 2026 Lubos Dolezel
//
// A view that lays itself out (-layoutSubtreeIfNeeded sent to it, as a source editor does to its content view
// after changing the constant of the constraint that gives the view its height) is the root of the pass, which
// held it at its bounds as a required constraint. Its own constraint height == 15 then met bounds of another
// height and was logged as "Unable to simultaneously satisfy constraints" although macOS has no conflict
// (seen 14 times in Xcode's source editor, with a height constant that followed the line count).
// Measured on macOS 26.1 (probe X2, tier 2): no conflict is logged, the root's own frame is not changed by the
// pass (100 x 40 stays), and a subview pinned to the root's four edges ends at {{0,0},{100,15}}: the root's own
// height constraint is what the subviews are solved against.
// Case C below (a view of a window's content view, layout run on the window) only checks the frames: whether
// macOS logs a conflict for a view that translates its autoresizing mask is not covered by the probe.
// Build: clang -framework AppKit appkit-layout-root-own-size-constraint.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static int savedStderr = -1;
// Whether a conflict line stopCapture counted names the constraint with the constant 15 (the height == 15 one).
static int namedHeight15;
static char logPath[64];

static void startCapture(void) {
    fflush(stderr);
    strcpy(logPath, "/tmp/layout-root-own-log-XXXXXX");
    int fd = mkstemp(logPath);
    savedStderr = dup(2);
    dup2(fd, 2);
    close(fd);
}

// The number of conflicts logged since startCapture.
static int stopCapture(void) {
    fflush(stderr);
    dup2(savedStderr, 2);
    close(savedStderr);
    FILE *file = fopen(logPath, "r");
    char line[2048];
    int count = 0;
    namedHeight15 = 0;
    while (file != NULL && fgets(line, sizeof line, file) != NULL)
        if (strstr(line, "Unable to simultaneously satisfy constraints") != NULL)
            { count++; if (strstr(line, "+ 15") != NULL) namedHeight15 = 1; }
    if (file != NULL)
        fclose(file);
    unlink(logPath);
    return count;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    // A: a root view with its own height == 15 and a frame 40 high, laid out itself.
    NSView *a = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 40)] autorelease];
    NSLayoutConstraint *aHeight = [[a heightAnchor] constraintEqualToConstant: 15];
    [aHeight setActive: YES];
    startCapture();
    [a layoutSubtreeIfNeeded];
    CHECK(stopCapture() == 0);
    CHECK(NSEqualRects([a frame], NSMakeRect(0, 0, 100, 40)));

    // B: the same with a subview pinned to the root's four edges: it follows the root's own constraint.
    NSView *b = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 40)] autorelease];
    NSView *s = [[[NSView alloc] init] autorelease];
    [s setTranslatesAutoresizingMaskIntoConstraints: NO];
    [b addSubview: s];
    [NSLayoutConstraint activateConstraints: @[
        [[s topAnchor] constraintEqualToAnchor: [b topAnchor]], [[s bottomAnchor] constraintEqualToAnchor: [b bottomAnchor]],
        [[s leadingAnchor] constraintEqualToAnchor: [b leadingAnchor]], [[s trailingAnchor] constraintEqualToAnchor: [b trailingAnchor]] ]];
    NSLayoutConstraint *bHeight = [[b heightAnchor] constraintEqualToConstant: 15];
    [bHeight setActive: YES];
    startCapture();
    [b layoutSubtreeIfNeeded];
    CHECK(stopCapture() == 0);
    CHECK(NSEqualRects([b frame], NSMakeRect(0, 0, 100, 40)));
    CHECK(NSEqualRects([s frame], NSMakeRect(0, 0, 100, 15)));

    // The constant follows the content (15, 16, 17) and the root lays itself out each time.
    for (int constant = 16; constant <= 17; constant++) {
        [bHeight setConstant: constant];
        startCapture();
        [b layoutSubtreeIfNeeded];
        CHECK(stopCapture() == 0);
        CHECK([b frame].size.height == 40);
        CHECK([s frame].size.height == constant);
    }

    // C: such a view in a window's content view, layout run on the window. macOS logs one conflict (unified log,
    // subsystem com.apple.AppKit:Layout; probe X3, tier 2): the view's height == 15 against its autoresizing-mask height
    // == 40, it breaks the height == 15 and the frame stays 40.
    NSWindow *w = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200) styleMask: NSWindowStyleMaskTitled
                                                 backing: NSBackingStoreBuffered defer: YES] autorelease];
    NSView *c = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 100, 40)] autorelease];
    [[w contentView] addSubview: c];
    [[c heightAnchor] constraintEqualToConstant: 15].active = YES;
    startCapture();
    [w layoutIfNeeded];
    CHECK(stopCapture() >= 1);
    CHECK(namedHeight15);
    CHECK(NSEqualRects([c frame], NSMakeRect(10, 10, 100, 40)));

    // Only an equality on the root's own width or height, with no other item, frees the root's size. The cases below keep the
    // root at its bounds, so the constraints that disagree with it are a conflict, as before.
    // D: an inequality (height >= 10) on the root, and a child pinned to its edges that wants 500.
    NSView *d = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease];
    NSView *dChild = [[[NSView alloc] init] autorelease];
    [dChild setTranslatesAutoresizingMaskIntoConstraints: NO];
    [d addSubview: dChild];
    [NSLayoutConstraint activateConstraints: @[
        [[d heightAnchor] constraintGreaterThanOrEqualToConstant: 10],
        [[dChild topAnchor] constraintEqualToAnchor: [d topAnchor]], [[dChild bottomAnchor] constraintEqualToAnchor: [d bottomAnchor]],
        [[dChild leadingAnchor] constraintEqualToAnchor: [d leadingAnchor]], [[dChild trailingAnchor] constraintEqualToAnchor: [d trailingAnchor]],
        [[dChild heightAnchor] constraintEqualToConstant: 500] ]];
    startCapture();
    [d layoutSubtreeIfNeeded];
    CHECK(stopCapture() >= 1);
    CHECK(NSEqualRects([d frame], NSMakeRect(0, 0, 100, 300)));
    CHECK([dChild frame].size.height <= 300);

    // E: an equality on the root's edges (leading == trailing - 50, a width in disguise) against bounds 100 wide.
    NSView *e = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease];
    [[[e leadingAnchor] constraintEqualToAnchor: [e trailingAnchor] constant: -50] setActive: YES];
    startCapture();
    [e layoutSubtreeIfNeeded];
    CHECK(stopCapture() >= 1);
    CHECK(NSEqualRects([e frame], NSMakeRect(0, 0, 100, 300)));

    // F: the root's width equal to the width of another item, which is 30, against bounds 100 wide.
    NSView *f = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease];
    NSView *fChild = [[[NSView alloc] init] autorelease];
    [fChild setTranslatesAutoresizingMaskIntoConstraints: NO];
    [f addSubview: fChild];
    [NSLayoutConstraint activateConstraints: @[
        [[f widthAnchor] constraintEqualToAnchor: [fChild widthAnchor]], [[fChild widthAnchor] constraintEqualToConstant: 30],
        [[fChild heightAnchor] constraintEqualToConstant: 5],
        [[fChild leadingAnchor] constraintEqualToAnchor: [f leadingAnchor]], [[fChild topAnchor] constraintEqualToAnchor: [f topAnchor]] ]];
    startCapture();
    [f layoutSubtreeIfNeeded];
    CHECK(stopCapture() >= 1);
    CHECK(NSEqualRects([f frame], NSMakeRect(0, 0, 100, 300)));

    if (failures == 0)
        printf("PASS appkit-layout-root-own-size-constraint\n");
    [pool release];
    return failures != 0;
}
