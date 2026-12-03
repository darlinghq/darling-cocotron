// Copyright (C) 2026 fr4nck
//
// -[NSToolbar _logicalWindow], a private accessor that applications read by key-value coding (valueForKey:@"_logicalWindow") to find the window
// a toolbar is in. DEVONthink does so while it creates its toolbar items, to hand the window to its search field as the delegate; without the key
// the lookup raised NSUnknownKeyException and the search field had no delegate. GUESS (not confirmed on a Mac): it answers the window the toolbar
// was set on and nil for a toolbar in no window; the test checks both through key-value coding on a toolbar and on an application subclass.
// Build: clang -fobjc-arc -framework AppKit appkit-toolbar-logical-window.m
// Not covered: how the window is chosen while a window is being closed or moved to another screen.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// the application's toolbar: reads the window by key-value coding, as DEVONthink's Toolbar class does
@interface MyToolbar : NSToolbar
- (id)window;
@end
@implementation MyToolbar
- (id)window { return [self valueForKey:@"_logicalWindow"]; }
@end

@interface NSToolbar (TestSPI)
- (void)_setWindow:(NSWindow *)window;
@end

int main(void) {
    @autoreleasepool {
        NSToolbar *plain = [[NSToolbar alloc] initWithIdentifier:@"plain"];
        CHECK([plain respondsToSelector:NSSelectorFromString(@"_logicalWindow")]);
        id none = nil;
        @try { none = [plain valueForKey:@"_logicalWindow"]; } @catch (NSException *e) { fprintf(stderr, "FAIL: raised %s\n", [[e name] UTF8String]); failures++; }
        CHECK(none == nil);

        // an allocated window is enough: nothing here needs a window server
        NSWindow *window = [NSWindow alloc];
        MyToolbar *mine = [[MyToolbar alloc] initWithIdentifier:@"mine"];
        CHECK([mine window] == nil);
        [mine _setWindow:window];
        CHECK([mine window] == window);
        CHECK([mine valueForKey:@"_logicalWindow"] == window);
        [mine _setWindow:nil];
        CHECK([mine window] == nil);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
