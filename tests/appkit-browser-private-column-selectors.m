// Copyright (C) 2026 fr4nck
//
// -[NSBrowser _setClickedColumn:clickedRow:] and -[NSBrowser _viewInColumn:], two selectors that are not in the public NSBrowser
// documentation or headers. DEVONthink's columns view (an NSBrowser subclass) calls both when the user clicks. GUESS: the first records
// the column and row that clickedColumn and clickedRow then answer, and the second answers the view that shows a column (the scroll
// view holding its matrix) or nil for a column that does not exist. The test checks that on a browser and on a subclass. It does not
// check anything on macOS.
// Build: clang -fobjc-arc -framework AppKit appkit-browser-private-column-selectors.m
// Not covered: the display of the view. On master the first call raises an unrecognized selector.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Rows : NSObject
@end
@implementation Rows
- (NSInteger)browser:(NSBrowser *)browser numberOfRowsInColumn:(NSInteger)column { return column == 0 ? 3 : 0; }
- (void)browser:(NSBrowser *)browser willDisplayCell:(id)cell atRow:(NSInteger)row column:(NSInteger)column {
    [cell setStringValue:[NSString stringWithFormat:@"row %ld", (long)row]];
    [cell setLeaf:YES];
}
@end

@interface MyBrowser : NSBrowser
@end
@implementation MyBrowser
@end

static Rows *rows;

static void send2(id target, const char *name, NSInteger a, NSInteger b) {
    ((void (*)(id, SEL, NSInteger, NSInteger))objc_msgSend)(target, sel_registerName(name), a, b);
}

static id viewInColumn(NSBrowser *browser, NSInteger column) {
    return ((id (*)(id, SEL, NSInteger))objc_msgSend)(browser, sel_registerName("_viewInColumn:"), column);
}

static void checkBrowser(NSBrowser *browser) {
    rows = [Rows new];
    [browser setFrame:NSMakeRect(0, 0, 300, 200)];
    [browser setDelegate:(id)rows];
    [browser loadColumnZero];

    CHECK([browser clickedColumn] == -1);
    send2(browser, "_setClickedColumn:clickedRow:", 0, 2);
    CHECK([browser clickedColumn] == 0);
    CHECK([browser clickedRow] == 2);
    send2(browser, "_setClickedColumn:clickedRow:", -1, -1);
    CHECK([browser clickedColumn] == -1);

    id view = viewInColumn(browser, 0);

    CHECK(view != nil);
    CHECK([view isKindOfClass:[NSView class]]);
    CHECK([[browser matrixInColumn:0] isDescendantOf:view]);
    CHECK([view isDescendantOf:browser]);
    CHECK(viewInColumn(browser, 5) == nil);
    CHECK(viewInColumn(browser, -1) == nil);
}

int main(void) {
    @autoreleasepool {
        checkBrowser([[NSBrowser alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)]);
        checkBrowser([[MyBrowser alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)]);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
