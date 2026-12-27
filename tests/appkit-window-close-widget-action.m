// Copyright (C) 2026 Lubos Dolezel
//
// The action of a window's close button is -_close:. It asks the delegate and closes the window also without the
// closable style, without going through -performClose: (black-box observation, macOS 26.7.3).
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Panel : NSPanel {
@public
    int performed;
}
@end
@implementation Panel
- (void) performClose: (id) sender {
    performed++;
    [super performClose: sender];
}
@end

@interface Delegate : NSObject <NSWindowDelegate> {
@public
    BOOL allow;
    int asked, closed;
}
@end
@implementation Delegate
- (BOOL) windowShouldClose: (NSWindow *) window {
    asked++;
    return allow;
}
- (void) windowWillClose: (NSNotification *) note {
    closed++;
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (int closable = 0; closable <= 1; closable++) {
            Panel *window = [[Panel alloc] initWithContentRect: NSMakeRect(50, 50, 100, 80)
                                                     styleMask: NSTitledWindowMask | (closable ? NSClosableWindowMask : 0)
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO];
            [window setReleasedWhenClosed: NO];
            Delegate *delegate = [Delegate new];
            [window setDelegate: delegate];
            [window orderFront: nil];

            CHECK([window respondsToSelector: NSSelectorFromString(@"_close:")]);
            if (closable)
                CHECK(sel_isEqual([[window standardWindowButton: NSWindowCloseButton] action],
                                  NSSelectorFromString(@"_close:")));

            if ([window respondsToSelector: NSSelectorFromString(@"_close:")]) {
                [window performSelector: NSSelectorFromString(@"_close:") withObject: nil];
                CHECK(delegate->asked == 1 && delegate->closed == 0 && [window isVisible]);
                delegate->allow = YES;
                [window performSelector: NSSelectorFromString(@"_close:") withObject: nil];
                CHECK(delegate->asked == 2 && delegate->closed == 1 && ![window isVisible]);
                CHECK(window->performed == 0);
            }
            [window setDelegate: nil];
            [delegate release];
            [window release];
        }
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
