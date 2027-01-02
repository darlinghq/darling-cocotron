// NSApplication -makeWindowsPerform:inOrder: iterates orderedWindows (when inOrder=YES)
// or windows (when inOrder=NO) and returns the first window whose selector returns non-nil.
// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

static NSMutableArray *visited;

@interface NSWindow (MakeWindowsPerformTest)
- (id) checkMatch;
- (id) alwaysNil;
@end
@implementation NSWindow (MakeWindowsPerformTest)
- (id) checkMatch { return nil; }
- (id) alwaysNil { return nil; }
@end

@interface ProbeWindow : NSWindow {
@public
    BOOL match;
    NSString *tag;
}
@end
@implementation ProbeWindow
- (id) checkMatch {
    [visited addObject: tag];
    return match ? self : nil;
}
- (id) alwaysNil {
    [visited addObject: tag];
    return nil;
}
- (void) dealloc {
    [tag release];
    [super dealloc];
}
@end

static ProbeWindow *makeWin(NSString *tag, BOOL match) {
    ProbeWindow *w = [[[ProbeWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO] autorelease];
    w->tag = [tag copy];
    w->match = match;
    [w setReleasedWhenClosed: NO];
    return w;
}

int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        visited = [[NSMutableArray alloc] init];

        // NULL selector returns nil safely
        CHECK([app makeWindowsPerform: NULL inOrder: YES] == nil, "NULL selector returns nil");

        ProbeWindow *w1 = makeWin(@"w1", NO);
        ProbeWindow *w2 = makeWin(@"w2", YES);
        ProbeWindow *w3 = makeWin(@"w3", YES);
        [w1 orderFront: nil];
        [w2 orderFront: nil];
        [w3 orderFront: nil];

        // inOrder=YES checks orderedWindows order and stops at the first matching window
        NSWindow *expectedFirst = nil;
        for (NSWindow *win in [app orderedWindows]) {
            if ([win isKindOfClass: [ProbeWindow class]] && ((ProbeWindow *) win)->match) {
                expectedFirst = win;
                break;
            }
        }
        [visited removeAllObjects];
        NSWindow *foundOrdered = [app makeWindowsPerform: @selector(checkMatch) inOrder: YES];
        CHECK(expectedFirst != nil && foundOrdered == expectedFirst,
              "inOrder=YES returns first matching window in orderedWindows");
        CHECK([visited count] >= 1 && [[visited lastObject] isEqualToString: ((ProbeWindow *) expectedFirst)->tag],
              "inOrder=YES stops immediately after first non-nil result");

        // All return nil -> returns nil after visiting all ordered windows
        [visited removeAllObjects];
        CHECK([app makeWindowsPerform: @selector(alwaysNil) inOrder: YES] == nil,
              "returns nil when no window returns non-nil");
        CHECK([visited count] >= 3, "visits all ordered windows when all return nil");

        // inOrder=NO iterates [NSApp windows] and returns first match
        [visited removeAllObjects];
        NSWindow *foundAny = [app makeWindowsPerform: @selector(checkMatch) inOrder: NO];
        CHECK(foundAny == w2 || foundAny == w3, "inOrder=NO returns a matching window");

        [w1 close];
        [w2 close];
        [w3 close];
        [visited release];
    }
    printf(failures ? "FAIL appkit-application-make-windows-perform\n"
                    : "PASS appkit-application-make-windows-perform\n");
    return failures != 0;
}
