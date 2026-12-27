// CFLAGS: -framework Foundation -framework AppKit
//
// NSCollectionView has stubs for setAllowsSectionDrop: and _setOpensDropInsertionGaps:. Only those two names were seen
// at run time and their effect is unknown, so only storage is checked. The getters are Darling's own.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSCollectionView (DropOptions)
- (BOOL) allowsSectionDrop;
- (void) setAllowsSectionDrop: (BOOL) value;
- (BOOL) _opensDropInsertionGaps;
- (void) _setOpensDropInsertionGaps: (BOOL) value;
@end

@interface DropOptionsSubclass : NSCollectionView
@end
@implementation DropOptionsSubclass
@end

static void checkDropOptions(Class class) {
    NSCollectionView *view = [[[class alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    if (![view respondsToSelector: @selector(setAllowsSectionDrop:)]
        || ![view respondsToSelector: @selector(_setOpensDropInsertionGaps:)]) {
        fprintf(stderr, "FAIL: %s lacks a drop option setter\n", [NSStringFromClass(class) UTF8String]);
        failures++;
        return;
    }
    BOOL emptySelection = [view allowsEmptySelection];
    CHECK(![view allowsSectionDrop]);
    CHECK(![view _opensDropInsertionGaps]);

    [view setAllowsSectionDrop: YES];
    CHECK([view allowsSectionDrop]);
    CHECK(![view _opensDropInsertionGaps]);
    CHECK([view allowsEmptySelection] == emptySelection);

    [view _setOpensDropInsertionGaps: YES];
    [view setAllowsSectionDrop: NO];
    CHECK(![view allowsSectionDrop]);
    CHECK([view _opensDropInsertionGaps]);

    [view setAllowsEmptySelection: !emptySelection];
    CHECK(![view allowsSectionDrop]);
    CHECK([view _opensDropInsertionGaps]);

    [view setAllowsSectionDrop: YES];
    [view _setOpensDropInsertionGaps: NO];
    CHECK([view allowsSectionDrop]);
    CHECK(![view _opensDropInsertionGaps]);
    CHECK([view allowsEmptySelection] == !emptySelection);
}

int main(void) {
    @autoreleasepool {
        checkDropOptions([NSCollectionView class]);
        checkDropOptions([DropOptionsSubclass class]);

        if (failures) { fprintf(stderr, "%d failure(s)\n", failures); return 1; }
        printf("PASS\n");
    }
    return 0;
}
