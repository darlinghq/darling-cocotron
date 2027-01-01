#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

@interface TestPopUpButtonCell : NSPopUpButtonCell
@end

@implementation TestPopUpButtonCell
@end

static BOOL getFlag(id cell, SEL sel) {
    return ((BOOL (*)(id, SEL)) objc_msgSend)(cell, sel);
}

static void setFlag(id cell, SEL sel, BOOL flag) {
    ((void (*)(id, SEL, BOOL)) objc_msgSend)(cell, sel, flag);
}

static int verifyCell(NSPopUpButtonCell *cell, const char *label) {
    SEL getter = NSSelectorFromString(@"matchMenuItemImageSizeToPopUp");
    SEL setter = NSSelectorFromString(@"setMatchMenuItemImageSizeToPopUp:");

    EXPECT([cell respondsToSelector: getter], "responds to matchMenuItemImageSizeToPopUp");
    EXPECT([cell respondsToSelector: setter], "responds to setMatchMenuItemImageSizeToPopUp:");

    @try {
        EXPECT(!getFlag(cell, getter), "default matchMenuItemImageSizeToPopUp is NO");
        setFlag(cell, setter, YES);
        EXPECT(getFlag(cell, getter), "matchMenuItemImageSizeToPopUp reads back YES after setting YES");
        setFlag(cell, setter, NO);
        EXPECT(!getFlag(cell, getter), "matchMenuItemImageSizeToPopUp reads back NO after setting NO");

        setFlag(cell, setter, YES);
        id kvcRead = [cell valueForKey: @"matchMenuItemImageSizeToPopUp"];
        EXPECT([kvcRead isEqual: @YES], "KVC valueForKey reads back YES");

        [cell setValue: @NO forKey: @"matchMenuItemImageSizeToPopUp"];
        EXPECT(!getFlag(cell, getter), "KVC setValue:NO updates property to NO");
        [cell setValue: @YES forKey: @"matchMenuItemImageSizeToPopUp"];

        NSPopUpButtonCell *copy = [cell copy];
        setFlag(cell, setter, NO);
        EXPECT(getFlag(copy, getter), "copy preserves YES independently of original");
        [copy release];
    } @catch (NSException *exception) {
        printf("FAIL (%s): raised %s\n", label, [[exception reason] UTF8String]);
        return 1;
    }

    printf("OK: %s\n", label);
    return 0;
}

int main(void) {
    @autoreleasepool {
        NSPopUpButtonCell *baseInit = [[NSPopUpButtonCell alloc] init];
        int rc = verifyCell(baseInit, "NSPopUpButtonCell init");
        [baseInit release];
        if (rc != 0)
            return rc;

        NSPopUpButtonCell *baseText = [[NSPopUpButtonCell alloc] initTextCell: @"Item" pullsDown: NO];
        rc = verifyCell(baseText, "NSPopUpButtonCell initTextCell");
        [baseText release];
        if (rc != 0)
            return rc;

        TestPopUpButtonCell *sub = [[TestPopUpButtonCell alloc] initTextCell: @"Sub" pullsDown: NO];
        rc = verifyCell(sub, "TestPopUpButtonCell subclass");
        [sub release];
        if (rc != 0)
            return rc;

        printf("PASS: popup cell matchMenuItemImageSizeToPopUp\n");
        return 0;
    }
}
