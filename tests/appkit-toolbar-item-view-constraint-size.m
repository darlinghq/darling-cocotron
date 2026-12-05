// A toolbar item whose view is sized by its own constraints (width and height constraints, no intrinsic content
// size, autoresizing mask not translated) is as large as those constraints make it, not as large as the view's
// empty frame; so is one that keeps the default of translating its autoresizing mask while its frame is empty. A
// view that translates its autoresizing mask and has a 200 x 30 frame, with a subview that fits it to 50 x 10, is
// 50 x 10; a view with a frame and no constraints keeps its frame (tests/appkit-toolbar-item-view-sizes.m).
// Black-box observation on macOS 26.7.3 (x86_64): every size checked below. For the view of at least 160 points,
// macOS also gives a maximum width of 10000 and stretches the view (329 x 22 in this window); only its minimum
// size is checked, as Darling's toolbar does not stretch items.
// Built without ARC: clang -framework AppKit appkit-toolbar-item-view-constraint-size.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface TbDelegate : NSObject <NSToolbarDelegate>
@end

@implementation TbDelegate
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return @[ @"constrained", @"atLeast", @"defaulted", @"container" ];
}
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarAllowedItemIdentifiers:toolbar];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
     itemForItemIdentifier:(NSString *)ident
 willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:ident] autorelease];
    NSView *view = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
    if ([ident isEqual:@"container"]) {
        // Translates its autoresizing mask: the 50 x 10 its child fits it to wins over its 200 x 30 frame.
        [view setFrame:NSMakeRect(0, 0, 200, 30)];
        NSView *child = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
        [child setTranslatesAutoresizingMaskIntoConstraints:NO];
        [view addSubview:child];
        [[child widthAnchor] constraintEqualToConstant:50].active = YES;
        [[child heightAnchor] constraintEqualToConstant:10].active = YES;
        [[child leadingAnchor] constraintEqualToAnchor:[view leadingAnchor]].active = YES;
        [[child topAnchor] constraintEqualToAnchor:[view topAnchor]].active = YES;
        NSLayoutConstraint *trailing = [[child trailingAnchor] constraintEqualToAnchor:[view trailingAnchor]];
        NSLayoutConstraint *bottom = [[child bottomAnchor] constraintEqualToAnchor:[view bottomAnchor]];
        [trailing setPriority:NSLayoutPriorityDefaultLow];
        [bottom setPriority:NSLayoutPriorityDefaultLow];
        trailing.active = YES;
        bottom.active = YES;
    } else {
        if (![ident isEqual:@"defaulted"])
            [view setTranslatesAutoresizingMaskIntoConstraints:NO];
        BOOL exact = ![ident isEqual:@"atLeast"];
        [[view widthAnchor] constraintEqualToConstant:84].active = exact;
        if (!exact)
            [[view widthAnchor] constraintGreaterThanOrEqualToConstant:160].active = YES;
        [[view heightAnchor] constraintEqualToConstant:22].active = YES;
    }
    [item setView:view];
    return item;
}
@end

static NSToolbarItem *itemNamed(NSToolbar *toolbar, NSString *name) {
    for (NSToolbarItem *item in [toolbar items])
        if ([[item itemIdentifier] isEqual:name])
            return item;
    return nil;
}

static BOOL sizeIs(NSSize size, CGFloat width, CGFloat height) {
    return fabs(size.width - width) < 0.5 && fabs(size.height - height) < 0.5;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 300, 900, 200)
                                                       styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        TbDelegate *delegate = [[TbDelegate alloc] init];
        NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"constraint-size"];
        [toolbar setDelegate:delegate];
        [window setToolbar:toolbar];
        [window orderFrontRegardless];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]];

        NSToolbarItem *constrained = itemNamed(toolbar, @"constrained");
        EXPECT(sizeIs([constrained minSize], 84, 22));
        EXPECT(sizeIs([constrained maxSize], 84, 22));
        EXPECT(sizeIs([[constrained view] frame].size, 84, 22));

        NSToolbarItem *atLeast = itemNamed(toolbar, @"atLeast");
        EXPECT(sizeIs([atLeast minSize], 160, 22));

        NSToolbarItem *defaulted = itemNamed(toolbar, @"defaulted");
        EXPECT(sizeIs([defaulted minSize], 84, 22));
        EXPECT(sizeIs([defaulted maxSize], 84, 22));
        EXPECT(sizeIs([[defaulted view] frame].size, 84, 22));

        NSToolbarItem *container = itemNamed(toolbar, @"container");
        EXPECT(sizeIs([container minSize], 50, 10));
        EXPECT(sizeIs([container maxSize], 50, 10));
        EXPECT(sizeIs([[container view] frame].size, 50, 10));

        [window close];
        if (g_failures) {
            printf("%d FAILED\n", g_failures);
            return 1;
        }
        printf("ALL PASSED\n");
    }
    return 0;
}
