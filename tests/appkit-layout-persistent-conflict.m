// Copyright (C) 2026 Lubos Dolezel
//
// A required constraint that conflicts with the others is broken once: the conflict is logged when it
// arises and the layout that follows leaves the broken constraint out, instead of finding the same
// conflict, logging it and rebuilding every constraint on each later layout. GoPro Player has such
// conflicts in its window (a status bubble and a timeline) and its main thread solved ~3400 constraints
// from scratch every 1.5 seconds, with the same lines logged each time.
// Not yet measured on macOS: the expected values follow from AppKit finding a conflict when the
// constraints are installed and not again at each layout.
// Build: clang -framework AppKit appkit-layout-persistent-conflict.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static int savedStderr = -1;
static char logPath[64];

static void startCapture(void) {
    fflush(stderr);
    strcpy(logPath, "/tmp/layout-conflict-log-XXXXXX");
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
    while (file != NULL && fgets(line, sizeof line, file) != NULL)
        if (strstr(line, "Unable to simultaneously satisfy constraints") != NULL)
            count++;
    if (file != NULL)
        fclose(file);
    unlink(logPath);
    return count;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    NSView *box = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    NSView *other = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [box setTranslatesAutoresizingMaskIntoConstraints: NO];
    [other setTranslatesAutoresizingMaskIntoConstraints: NO];
    [host addSubview: box];
    [host addSubview: other];

    NSLayoutConstraint *wide = [[box widthAnchor] constraintEqualToConstant: 100];
    NSLayoutConstraint *narrow = [[box widthAnchor] constraintEqualToConstant: 50];
    NSLayoutConstraint *otherWidth = [[other widthAnchor] constraintEqualToConstant: 20];
    NSLayoutConstraint *slack = [[other widthAnchor] constraintEqualToConstant: 30];
    [slack setPriority: 500];
    [NSLayoutConstraint activateConstraints: @[
        wide, narrow, otherWidth, slack,
        [[box heightAnchor] constraintEqualToConstant: 40], [[other heightAnchor] constraintEqualToConstant: 40],
        [[box leadingAnchor] constraintEqualToAnchor: [host leadingAnchor]],
        [[other leadingAnchor] constraintEqualToAnchor: [box trailingAnchor]],
        [[box topAnchor] constraintEqualToAnchor: [host topAnchor]], [[other topAnchor] constraintEqualToAnchor: [host topAnchor]] ]];

    // The conflict is logged when it is found, and the first constraint wins.
    startCapture();
    [host layoutSubtreeIfNeeded];
    CHECK(stopCapture() == 1);
    CHECK([box frame].size.width == 100);
    CHECK([other frame].size.width == 20);

    // Layouts that change nothing the conflict depends on do not find it again.
    startCapture();
    for (int i = 0; i < 4; i++) {
        [slack setConstant: 31 + i];
        [host layoutSubtreeIfNeeded];
    }
    CHECK(stopCapture() == 0);
    CHECK([box frame].size.width == 100);
    CHECK([other frame].size.width == 20);

    // A change to the broken constraint is a new conflict.
    startCapture();
    [narrow setConstant: 60];
    [host layoutSubtreeIfNeeded];
    CHECK(stopCapture() == 1);
    CHECK([box frame].size.width == 100);

    // Once the conflict is gone the layout follows the constraints that are left.
    startCapture();
    [narrow setActive: NO];
    [host layoutSubtreeIfNeeded];
    CHECK(stopCapture() == 0);
    CHECK([box frame].size.width == 100);
    [wide setConstant: 120];
    [host layoutSubtreeIfNeeded];
    CHECK([box frame].size.width == 120);

    // A conflict that depends on the root's size is found again when the root is resized back: a
    // required constraint broken at one size is satisfiable at a larger one and takes effect there.
    NSView *resizable = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 60, 300)] autorelease];
    NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [child setTranslatesAutoresizingMaskIntoConstraints: NO];
    [resizable addSubview: child];
    NSLayoutConstraint *atLeast = [[child widthAnchor] constraintGreaterThanOrEqualToConstant: 100];
    NSLayoutConstraint *withinRoot = [[child widthAnchor] constraintLessThanOrEqualToAnchor: [resizable widthAnchor]];
    NSLayoutConstraint *prefers = [[child widthAnchor] constraintEqualToConstant: 500];
    [prefers setPriority: 500];
    [NSLayoutConstraint activateConstraints: @[
        atLeast, withinRoot, prefers,
        [[child heightAnchor] constraintEqualToConstant: 40],
        [[child leadingAnchor] constraintEqualToAnchor: [resizable leadingAnchor]],
        [[child topAnchor] constraintEqualToAnchor: [resizable topAnchor]] ]];

    // In a root 60 wide the child cannot be both 100 wide and within the root.
    startCapture();
    [resizable layoutSubtreeIfNeeded];
    CHECK(stopCapture() > 0);

    // In a root 400 wide there is no conflict, and the child is held within the root.
    startCapture();
    [resizable setFrameSize: NSMakeSize(400, 300)];
    [resizable layoutSubtreeIfNeeded];
    CHECK(stopCapture() == 0);
    CHECK([child frame].size.width == 400);

    // Back at 60 the conflict is found again, not left out because the constraints are the same.
    startCapture();
    [resizable setFrameSize: NSMakeSize(60, 300)];
    [resizable layoutSubtreeIfNeeded];
    CHECK(stopCapture() > 0);

    if (failures == 0)
        printf("PASS appkit-layout-persistent-conflict\n");
    [pool release];
    return failures != 0;
}
