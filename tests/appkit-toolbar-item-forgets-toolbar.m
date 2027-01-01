// An item the application keeps must not keep pointing at a toolbar that is gone: a group, its subitems and a
// plain item answer toolbar == nil afterwards, and can still be changed.
// Needs a display (X11 or Wayland).
// CFLAGS: -fno-objc-arc -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL toolbarGone;

@interface NSToolbarItem (TestPrivate)
- (void)_setToolbar:(NSToolbar *)toolbar;
@end

@interface TestToolbar : NSToolbar {
@public
    NSToolbarItem *late;
}
@end
@implementation TestToolbar
- (void)dealloc {
    toolbarGone = YES;
    // an item that is given the toolbar while it deallocates
    [late _setToolbar:self];
    CHECK([late toolbar] == nil);
    [super dealloc];
}
@end

@interface Items : NSObject <NSToolbarDelegate> {
@public
    NSToolbarItemGroup *group;
    NSToolbarItem *first, *second, *plain;
}
@end
@implementation Items
- (id)init {
    self = [super init];
    group = [[NSToolbarItemGroup alloc] initWithItemIdentifier:@"group"];
    first = [[NSToolbarItem alloc] initWithItemIdentifier:@"first"];
    second = [[NSToolbarItem alloc] initWithItemIdentifier:@"second"];
    plain = [[NSToolbarItem alloc] initWithItemIdentifier:@"plain"];
    [group setSubitems:[NSArray arrayWithObjects:first, second, nil]];
    return self;
}
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier
 willBeInsertedIntoToolbar:(BOOL)inserted {
    return [identifier isEqualToString:@"group"] ? group : plain;
}
@end

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    Items *items = [Items new];

    NSAutoreleasePool *lifetime = [NSAutoreleasePool new];
    TestToolbar *toolbar = [[TestToolbar alloc] initWithIdentifier:@"forgets"];
    NSToolbarItem *late = [[NSToolbarItem alloc] initWithItemIdentifier:@"late"];
    toolbar->late = late;
    [toolbar setDelegate:items];
    [toolbar insertItemWithItemIdentifier:@"group" atIndex:0];
    [toolbar insertItemWithItemIdentifier:@"plain" atIndex:1];
    CHECK([items->group toolbar] == toolbar);
    CHECK([items->first toolbar] == toolbar);
    CHECK([items->plain toolbar] == toolbar);

    [toolbar release];
    [lifetime drain];
    CHECK(toolbarGone);
    CHECK([late toolbar] == nil);

    NSToolbarItem *kept[] = { items->group, items->first, items->second, items->plain };
    for (int i = 0; i < 4; i++) {
        CHECK([kept[i] toolbar] == nil);
    }
    // without this the calls below would message freed memory
    if (failures)
        return 1;
    for (int i = 0; i < 4; i++) {
        [kept[i] setLabel:@"changed"];
        CHECK([[kept[i] label] isEqualToString:@"changed"]);
        NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 20, 20)] autorelease];
        [kept[i] setView:view];
        CHECK([kept[i] view] == view);
        [kept[i] setView:nil];
    }
    [items->group setSubitems:[NSArray arrayWithObject:items->second]];
    CHECK([[items->group subitems] count] == 1);
    CHECK([items->second toolbar] == nil);

    [pool drain];
    printf("%s\n", failures ? "FAILED" : "PASS");
    return failures != 0;
}
