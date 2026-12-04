// Copyright (C) 2026 fr4nck
//
// -[NSBrowser _setClickedColumn:clickedRow:] and -[NSBrowser _viewInColumn:], two methods that are not in the public headers. Observed
// on macOS 26.7.3 and Mac OS X 10.14.4 (identical): the first records the column and row that clickedColumn and clickedRow answer
// (initially -1 and -1), the second answers the view of a loaded column, which for a matrix-based browser is the column's matrix (it
// sits inside the browser), and nil for a column that is not loaded (also -1). Both exist with the type encodings
// v32@0:8q16q24 and @24@0:8q16 (64-bit; also checked here).
// Build: clang -fobjc-arc -framework AppKit appkit-browser-private-column-selectors.m
// Not covered: the display of the view. On master the first call raises an unrecognized selector.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Rows : NSObject
@end
@implementation Rows
- (NSInteger)browser:(NSBrowser *)browser numberOfRowsInColumn:(NSInteger)column { return 3; }
- (void)browser:(NSBrowser *)browser willDisplayCell:(id)cell atRow:(NSInteger)row column:(NSInteger)column {
    [cell setStringValue:[NSString stringWithFormat:@"row %ld", (long)row]];
    [cell setLeaf:NO];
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

static void checkBrowser(Class cls) {
    NSBrowser *browser = [[cls alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
    rows = [Rows new];
    [browser setDelegate:(id)rows];
    [browser loadColumnZero];

    Method set = class_getInstanceMethod(cls, sel_registerName("_setClickedColumn:clickedRow:"));
    Method view = class_getInstanceMethod(cls, sel_registerName("_viewInColumn:"));
    CHECK(set != NULL);
    CHECK(view != NULL);
#if __LP64__
    CHECK(strcmp(method_getTypeEncoding(set), "v32@0:8q16q24") == 0);
    CHECK(strcmp(method_getTypeEncoding(view), "@24@0:8q16") == 0);
#endif

    CHECK([browser clickedColumn] == -1);
    send2(browser, "_setClickedColumn:clickedRow:", 0, 2);
    CHECK([browser clickedColumn] == 0);
    CHECK([browser clickedRow] == 2);
    send2(browser, "_setClickedColumn:clickedRow:", -1, -1);
    CHECK([browser clickedColumn] == -1);
    CHECK([browser clickedRow] == -1);

    id column0 = viewInColumn(browser, 0);
    CHECK(column0 != nil);
    CHECK(column0 == [browser matrixInColumn:0]);
    CHECK([column0 isDescendantOf:browser]);
    CHECK(viewInColumn(browser, 1) == nil);   // a column that is not loaded yet
    CHECK(viewInColumn(browser, 5) == nil);
    CHECK(viewInColumn(browser, -1) == nil);

    [browser selectRow:1 inColumn:0];   // a branch row loads the next column
    CHECK(viewInColumn(browser, 1) != nil);
    CHECK(viewInColumn(browser, 1) == [browser matrixInColumn:1]);
}

int main(void) {
    @autoreleasepool {
        checkBrowser([NSBrowser class]);
        checkBrowser([MyBrowser class]);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
