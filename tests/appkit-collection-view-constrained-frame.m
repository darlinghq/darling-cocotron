// Copyright (C) 2026 Lubos Dolezel
// guest test: a collection view that Auto Layout constraints size, outside a scroll view, keeps the frame the constraints
// give it and settles: its layout does not resize it to the size of its content (which a scroll view's clip view
// asks for), so the frame stops changing instead of switching between the two sizes on every layout pass.
// Needs a window system. Build: clang -framework AppKit appkit-collection-view-constrained-frame.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static int frameChanges;

@interface ItemView : NSView
@end
@implementation ItemView
@end

@interface Item : NSCollectionViewItem
@end
@implementation Item
- (void) loadView {
    self.view = [[[ItemView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
}
@end

@interface Source : NSObject <NSCollectionViewDataSource>
@end
@implementation Source
- (NSInteger) collectionView: (NSCollectionView *) collectionView numberOfItemsInSection: (NSInteger) section {
    return 200;
}
- (NSCollectionViewItem *) collectionView: (NSCollectionView *) collectionView
      itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path
{
    return [collectionView makeItemWithIdentifier: @"item" forIndexPath: path];
}
@end

@interface Counter : NSObject
- (void) changed: (NSNotification *) note;
@end
@implementation Counter
- (void) changed: (NSNotification *) note {
    frameChanges++;
}
@end

static void spin(void)
{
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *container = [window contentView];

        NSCollectionViewFlowLayout *layout = [[[NSCollectionViewFlowLayout alloc] init] autorelease];
        layout.itemSize = NSMakeSize(50, 50);
        NSCollectionView *view = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
        view.collectionViewLayout = layout;
        Source *source = [[[Source alloc] init] autorelease];
        view.dataSource = source;
        [view registerClass: [Item class] forItemWithIdentifier: @"item"];
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [container addSubview: view];
        [NSLayoutConstraint activateConstraints: @[
            [view.leadingAnchor constraintEqualToAnchor: container.leadingAnchor],
            [view.trailingAnchor constraintEqualToAnchor: container.trailingAnchor],
            [view.topAnchor constraintEqualToAnchor: container.topAnchor],
            [view.bottomAnchor constraintEqualToAnchor: container.bottomAnchor],
        ]];
        [window makeKeyAndOrderFront: nil];
        for (int i = 0; i < 20; i++)
            spin();

        view.postsFrameChangedNotifications = YES;
        Counter *counter = [[[Counter alloc] init] autorelease];
        [[NSNotificationCenter defaultCenter] addObserver: counter
                                                 selector: @selector(changed:)
                                                     name: NSViewFrameDidChangeNotification
                                                   object: view];
        for (int i = 0; i < 10; i++)
            spin();
        NSSize size = [view frame].size;
        CHECK(size.width == [container bounds].size.width);
        CHECK(size.height == [container bounds].size.height);
        CHECK(frameChanges == 0);
        [[NSNotificationCenter defaultCenter] removeObserver: counter];
        [window orderOut: nil];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
