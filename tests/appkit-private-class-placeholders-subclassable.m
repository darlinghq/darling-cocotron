// Copyright (C) 2026 fr4nck
//
// NSBrowserTableView, NSTokenTextView and NSTextViewCompletionWindow, three private AppKit classes that an application links against
// as the superclasses of its own classes (DEVONthink does; it does not load without them). The test checks what a subclass needs: the
// classes exist, sit under the superclasses below, and a subclass made by the application is a working instance of its superclass.
// GUESS (not confirmed on a Mac, which this test cannot do): the superclasses are NSTableView, NSTextView and NSWindow.
// Build: clang -fobjc-arc -framework AppKit appkit-private-class-placeholders-subclassable.m
// Not covered: the macOS methods of these classes, which Darling does not have, and creating a window (needs a window server).
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)


int main(void) {
    @autoreleasepool {
        Class table = NSClassFromString(@"NSBrowserTableView");
        Class text = NSClassFromString(@"NSTokenTextView");
        Class window = NSClassFromString(@"NSTextViewCompletionWindow");
        CHECK(table != Nil);
        CHECK(text != Nil);
        CHECK(window != Nil);
        CHECK(class_getSuperclass(table) == [NSTableView class]);
        CHECK(class_getSuperclass(text) == [NSTextView class]);
        CHECK(class_getSuperclass(window) == [NSWindow class]);

        // an application subclass of each, made at run time as a linked superclass reference would be
        Class mine = objc_allocateClassPair(table, "MyBrowserTable", 0);
        objc_registerClassPair(mine);
        CHECK(class_getSuperclass(mine) == table);
        CHECK([mine isSubclassOfClass:[NSTableView class]]);
        id instance = [[mine alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        CHECK(instance != nil);
        CHECK([instance isKindOfClass:[NSTableView class]]);
        CHECK([instance numberOfRows] == 0);

        Class myText = objc_allocateClassPair(text, "MyTokenText", 0);
        objc_registerClassPair(myText);
        id textInstance = [[myText alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        CHECK(textInstance != nil);
        CHECK([textInstance isKindOfClass:[NSTextView class]]);
        [textInstance setString:@"token"];
        CHECK([[textInstance string] isEqualToString:@"token"]);

        Class myWindow = objc_allocateClassPair(window, "MyCompletionWindow", 0);
        objc_registerClassPair(myWindow);
        CHECK([myWindow isSubclassOfClass:[NSWindow class]]);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
