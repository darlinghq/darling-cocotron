// Copyright (C) 2026 fr4nck
//
// -[NSMatrix browser], a private selector that the column views of an NSBrowser answer on macOS with the browser they belong to (the
// column view of an item based browser, NSBrowserTableView, on macOS 26.7.3 and Mac OS X 10.14.4). The columns of a Darling browser
// are NSMatrix objects, so the matrix answers it. The test checks that on a browser with one column, on a browser subclass, on a free
// matrix (nil) and on a matrix in a plain view (nil). On master the first call raises an unrecognized selector.
// Build: clang -fobjc-arc -framework AppKit appkit-matrix-browser.m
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
