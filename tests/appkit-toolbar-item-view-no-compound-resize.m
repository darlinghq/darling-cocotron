// Verifies editable NSTextField returns NSViewNoIntrinsicMetric for intrinsic
// width (even when wrapping with preferredMaxLayoutWidth > 0) and
// NSToolbarItemView resizes flexible subviews within min/max without compounding.
// Built without ARC: clang -framework AppKit appkit-toolbar-item-view-no-compound-resize.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface TbDelegate : NSObject <NSToolbarDelegate> {
@public
    NSSearchField *searchField;
}
@end

@implementation TbDelegate
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return [NSArray arrayWithObject:@"search"];
}
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return [NSArray arrayWithObject:@"search"];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
     itemForItemIdentifier:(NSString *)ident
 willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:ident] autorelease];
    [item setView:searchField];
    [item setMinSize:NSMakeSize(120, 22)];
    [item setMaxSize:NSMakeSize(240, 22)];
    return item;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. Editable NSTextField intrinsic width is NSViewNoIntrinsicMetric,
        // even when wrapping with preferredMaxLayoutWidth > 0; toggling editable updates it.
        NSTextField *editable = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 120, 22)] autorelease];
        [editable setEditable:YES];
        [editable setPreferredMaxLayoutWidth:180.0];
        [editable setStringValue:@"Hello world"];
        EXPECT([editable intrinsicContentSize].width == NSViewNoIntrinsicMetric);

        [editable setEditable:NO];
        EXPECT([editable intrinsicContentSize].width > 0 && [editable intrinsicContentSize].width != NSViewNoIntrinsicMetric);

        [editable setEditable:YES];
        EXPECT([editable intrinsicContentSize].width == NSViewNoIntrinsicMetric);

        // An editable field is one line high however long its text is: wrapping at the preferred
        // width changes the height of a non-editable field only (macOS 10.14.4 and 26.7.3 agree).
        NSTextField *wrapping = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 120, 22)] autorelease];
        [[wrapping cell] setWraps:YES];
        [wrapping setStringValue:@"Hello world long text here that wraps over several lines"];
        [wrapping setPreferredMaxLayoutWidth:80.0];
        [wrapping setEditable:NO];
        CGFloat wrappedHeight = [wrapping intrinsicContentSize].height;
        [wrapping setEditable:YES];
        EXPECT([wrapping intrinsicContentSize].width == NSViewNoIntrinsicMetric);
        EXPECT([wrapping intrinsicContentSize].height > 0);
        EXPECT([wrapping intrinsicContentSize].height < wrappedHeight);

        // The same holds for the other text field classes.
        NSSearchField *search = [[[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 150, 22)] autorelease];
        EXPECT([search intrinsicContentSize].width == NSViewNoIntrinsicMetric);
        NSSecureTextField *secure = [[[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 0, 150, 22)] autorelease];
        EXPECT([secure intrinsicContentSize].width == NSViewNoIntrinsicMetric);

        NSTextField *label = [NSTextField labelWithString:@"Hello"];
        EXPECT([label intrinsicContentSize].width > 0 && [label intrinsicContentSize].width != NSViewNoIntrinsicMetric);

        // 2. NSToolbarItemView grows from 120 to 240 in a wide window, shrinks when
        // narrowed below 240 without overflowing at negative x, and never compounds.
        NSWindow *win = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 400)
                                                     styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                       backing:NSBackingStoreBuffered
                                                         defer:NO] autorelease];
        NSSearchField *sf = [[[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 120, 22)] autorelease];
        [sf setAutoresizingMask:NSViewWidthSizable];

        TbDelegate *del = [[[TbDelegate alloc] init] autorelease];
        del->searchField = sf;

        NSToolbar *tb = [[[NSToolbar alloc] initWithIdentifier:@"test-tb"] autorelease];
        [tb setDelegate:del];
        [win setToolbar:tb];

        // Wide window: subview grows from initial 120 up to maxSize 240.
        [win setFrame:NSMakeRect(0, 0, 800, 400) display:NO];
        EXPECT(NSWidth([sf frame]) >= 239.0 && NSWidth([sf frame]) <= 240.5);

        // Darling's own item view: shrunk below the maximum, it keeps the subview inside it. (macOS lays
        // item views out through a private class and ignores a manual resize, so this is skipped there.)
        NSView *itemView = [sf superview];
        EXPECT(itemView != nil);
        if ([NSStringFromClass([itemView class]) isEqualToString:@"NSToolbarItemView"]) {
            [itemView setFrameSize:NSMakeSize(160.0, NSHeight([itemView frame]))];
            EXPECT(NSWidth([sf frame]) >= 159.0 && NSWidth([sf frame]) <= 161.0);
            EXPECT(NSMinX([sf frame]) >= -0.5);
        }

        // Repeated window resizes never compound beyond maxSize.
        [win setFrame:NSMakeRect(0, 0, 900, 400) display:NO];
        [win setFrame:NSMakeRect(0, 0, 750, 400) display:NO];
        [win setFrame:NSMakeRect(0, 0, 1000, 400) display:NO];
        CGFloat w = NSWidth([sf frame]);
        EXPECT(w >= 120.0 && w <= 240.5);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
