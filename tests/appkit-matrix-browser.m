// Copyright (C) 2026 fr4nck
//
// -[NSMatrix browser], a selector that is not in the public NSMatrix or NSBrowser documentation or headers. DEVONthink's columns
// view sends it to the matrices of its browser columns; with it missing, an exception is raised again on every tick of the
// application. GUESS: it answers the NSBrowser the matrix is a column of, and nil for a matrix that is in no browser. The test
// checks that on a browser with one column, on a browser subclass, and on a free matrix. It does not check anything on macOS.
// Build: clang -fobjc-arc -framework AppKit appkit-matrix-browser.m
// Not covered: matrices of an application's own browser cell classes. On master the first call raises an unrecognized selector.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static id browserOf(NSMatrix *matrix) {
    return ((id (*)(id, SEL))objc_msgSend)(matrix, NSSelectorFromString(@"browser"));
}

@interface MyBrowser : NSBrowser
@end
@implementation MyBrowser
@end

static void checkBrowser(NSBrowser *browser) {
    [browser setFrame:NSMakeRect(0, 0, 400, 200)];
    [browser loadColumnZero];

    NSMatrix *matrix = [browser matrixInColumn:0];

    CHECK(matrix != nil);
    CHECK([matrix respondsToSelector:NSSelectorFromString(@"browser")]);
    CHECK(browserOf(matrix) == browser);
}

int main(void) {
    @autoreleasepool {
        checkBrowser([[NSBrowser alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)]);
        checkBrowser([[MyBrowser alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)]);

        NSMatrix *free = [[NSMatrix alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        CHECK(browserOf(free) == nil);

        NSView *container = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        NSMatrix *inView = [[NSMatrix alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
        [container addSubview:inView];
        CHECK(browserOf(inView) == nil);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
