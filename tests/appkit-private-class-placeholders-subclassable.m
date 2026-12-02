// Copyright (C) 2026 fr4nck
//
// NSBrowserTableView, NSTokenTextView and NSTextViewCompletionWindow, three private AppKit classes that an application links against
// as the superclasses of its own classes. Observed on macOS 26.7.3 and Mac OS X 10.14.4 through the Objective-C runtime and on
// instances: the superclasses are NSTableView, NSTextView and NSWindow; an NSBrowserTableView answers nil for -browser unless its
// column controller answers one (also when it is a subview of a browser), has the drop highlight and primary-colour selection flags
// (default NO, settable), and is not a first responder candidate by default; an NSTokenTextView is a field editor, selectable,
// editable and rich text, and does not accept the first mouse; an NSTextViewCompletionWindow ignores accessibility, is not a child
// of the application, has no accessibility parent, and can become visible without login. A subclass made by the application
// behaves as the class it extends.
// Build: clang -fobjc-arc -framework AppKit appkit-private-class-placeholders-subclassable.m
// Not covered: the other macOS methods of these classes, which Darling does not have.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

#define SEND0(T, o, s) ((T (*)(id, SEL))objc_msgSend)((o), sel_registerName(s))
#define SEND1(T, A, o, s, a) ((T (*)(id, SEL, A))objc_msgSend)((o), sel_registerName(s), (a))

@interface FakeController : NSObject {
    NSBrowser *_browser;   // declared, not synthesized: the 32-bit runtime has no synthesized instance variables
}
- (NSBrowser *)browser;
- (void)setBrowser:(NSBrowser *)browser;
@end
@implementation FakeController
- (NSBrowser *)browser { return _browser; }
- (void)setBrowser:(NSBrowser *)browser { _browser = browser; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Class table = NSClassFromString(@"NSBrowserTableView");
        Class text = NSClassFromString(@"NSTokenTextView");
        Class window = NSClassFromString(@"NSTextViewCompletionWindow");
        CHECK(table != Nil);
        CHECK(text != Nil);
        CHECK(window != Nil);
        CHECK(class_getSuperclass(table) == [NSTableView class]);
        CHECK(class_getSuperclass(text) == [NSTextView class]);
        CHECK(class_getSuperclass(window) == [NSWindow class]);

        // the table: the state of a column table of a browser
        id instance = [[table alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        CHECK(instance != nil);
        CHECK([instance isKindOfClass:[NSTableView class]]);
        CHECK([instance numberOfRows] == 0);
        CHECK(SEND0(id, instance, "browser") == nil);
        CHECK(SEND0(id, instance, "columnController") == nil);
        CHECK(!SEND0(BOOL, instance, "shouldSuppressDropHighlight"));
        CHECK(!SEND0(BOOL, instance, "selectionShouldUsePrimaryColor"));
        SEND1(void, BOOL, instance, "setShouldSuppressDropHighlight:", YES);
        SEND1(void, BOOL, instance, "_setUsePrimaryColorForSelection:", YES);
        CHECK(SEND0(BOOL, instance, "shouldSuppressDropHighlight"));
        CHECK(SEND0(BOOL, instance, "selectionShouldUsePrimaryColor"));

        NSBrowser *browser = [[NSBrowser alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        [browser addSubview:instance];
        CHECK(SEND0(id, instance, "browser") == nil);   // a plain subview of a browser does not make it the browser's table
        FakeController *controller = [FakeController new];
        controller.browser = browser;
        SEND1(void, id, instance, "setColumnController:", controller);
        CHECK(SEND0(id, instance, "columnController") == controller);
        CHECK(SEND0(id, instance, "browser") == browser);
        SEND1(void, id, instance, "setColumnController:", nil);

        // a subclass made at run time, as a linked superclass reference is used
        Class mine = objc_allocateClassPair(table, "MyBrowserTable", 0);
        objc_registerClassPair(mine);
        CHECK(class_getSuperclass(mine) == table);
        id mineInstance = [[mine alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        CHECK([mineInstance numberOfRows] == 0);

        // the token text view
        id textInstance = [[text alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        CHECK(textInstance != nil);
        CHECK([textInstance isFieldEditor]);
        CHECK([textInstance isSelectable] && [textInstance isEditable] && [textInstance isRichText]);
        CHECK(![textInstance acceptsFirstMouse:nil]);
        [textInstance setString:@"token"];
        CHECK([[textInstance string] isEqualToString:@"token"]);
        Class myText = objc_allocateClassPair(text, "MyTokenText", 0);
        objc_registerClassPair(myText);
        id myTextInstance = [[myText alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        CHECK([myTextInstance isFieldEditor]);

        // the completion window
        NSWindow *completion = [[window alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
                                                         styleMask:NSWindowStyleMaskBorderless
                                                           backing:NSBackingStoreBuffered
                                                             defer:YES];
        CHECK(completion != nil);
        CHECK(SEND0(BOOL, completion, "accessibilityIsIgnored"));
        CHECK(!SEND0(BOOL, completion, "accessibilityIsChildOfApp"));
        CHECK(SEND0(id, completion, "accessibilityParentAttribute") == nil);
        CHECK([completion canBecomeVisibleWithoutLogin]);
        CHECK(![completion canBecomeKeyWindow] && ![completion canBecomeMainWindow]);
        Class myWindow = objc_allocateClassPair(window, "MyCompletionWindow", 0);
        objc_registerClassPair(myWindow);
        CHECK([myWindow isSubclassOfClass:[NSWindow class]]);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
