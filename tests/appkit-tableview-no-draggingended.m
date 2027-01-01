// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test: NSView, NSTableView and NSOutlineView do not implement -draggingEnded: (the method is optional in the
// NSDraggingDestination protocol and not defined by those classes), so that a subclass can define it with
// the signature of the protocol. Evidence: black-box observation on macOS 26.7.3 (tier 2):
// +instancesRespondToSelector: is NO for the three classes.
// Build: clang -fno-objc-arc -framework AppKit appkit-tableview-no-draggingended.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>
#include <objc/runtime.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Sub : NSTableView
@end
@implementation Sub
- (void) draggingEnded: (id<NSDraggingInfo>) sender {
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        SEL sel = @selector(draggingEnded:);
        CHECK(![NSView instancesRespondToSelector: sel]);
        CHECK(![NSTableView instancesRespondToSelector: sel]);
        CHECK(![NSOutlineView instancesRespondToSelector: sel]);
        CHECK(class_getInstanceMethod([NSTableView class], sel) == NULL);

        // a subclass defines it with the protocol's types
        struct objc_method_description d = protocol_getMethodDescription(@protocol(NSDraggingDestination), sel, NO, YES);
        Method m = class_getInstanceMethod([Sub class], sel);
        CHECK(d.name != NULL && m != NULL && strcmp(method_getTypeEncoding(m), d.types) == 0);
        Sub *s = [[Sub alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        CHECK([s respondsToSelector: sel]);
        [s release];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
