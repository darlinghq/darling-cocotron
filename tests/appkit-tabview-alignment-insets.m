// Copyright (C) 2026 Lubos Dolezel
//
// NSTabView alignment insets (top, left, bottom, right) by type and control size, from Mac probe P9 (black-box,
// macOS 26.1): regular top tabs (6,7,10,7), left (4,5,10,7), bottom (4,7,6,7), right (4,7,10,6), no tabs with a bezel
// (2,4,4,4), none for the line and no-border types; small and mini shrink the inset on the tab edge; large has none.
// So a top-tab view's frame is 13 pt wider and 16 pt taller than the rectangle its constraints give. VLC 3.0's Open
// Source sheet (Open.xib, File tab) depends on it: the tab view is pinned 20 pt from the sides, 12 from the top and
// 262 high (frame 576x278, page 556x232), and the rows inside are pinned to the page, so three rounded push buttons
// (no height constraint, 750 priority intrinsic height of 21) fit exactly with the 20, 34, 31, 1, 25 and 3 pt gaps, a
// 14 pt text field and a 41 pt box. With zero insets the page was 216 high and the solver squeezed one button
// (Browse...) to a 16 pt frame (darlinghq/darling#4496).
//
// Build: clang -fobjc-arc -framework AppKit appkit-tabview-alignment-insets.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSButton *pushButton(NSString *title, NSView *parent) {
    NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 102, 32)];
    [b setButtonType:NSMomentaryPushInButton];
    [b setBezelStyle:NSRoundedBezelStyle];
    [b setTitle:title];
    [b setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:b];
    return b;
}

static void pin(id a, NSLayoutAttribute aa, id b, NSLayoutAttribute ba, CGFloat c) {
    [[NSLayoutConstraint constraintWithItem:a attribute:aa relatedBy:NSLayoutRelationEqual toItem:b attribute:ba
                                 multiplier:1 constant:c] setActive:YES];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 602, 426) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        NSView *root = [w contentView];

        NSTabView *tv = [[NSTabView alloc] initWithFrame:NSMakeRect(13, 142, 576, 278)];
        [tv setTranslatesAutoresizingMaskIntoConstraints:NO];
        NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:@"file"];
        [item setLabel:@"File"];
        NSView *page = [[NSView alloc] initWithFrame:NSMakeRect(10, 33, 556, 232)];
        [page setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [item setView:page];
        [tv addTabViewItem:item];
        [root addSubview:tv];
        pin(tv, NSLayoutAttributeLeading, root, NSLayoutAttributeLeading, 20);
        pin(tv, NSLayoutAttributeTrailing, root, NSLayoutAttributeTrailing, -20);
        pin(tv, NSLayoutAttributeTop, root, NSLayoutAttributeTop, 12);
        pin(tv, NSLayoutAttributeHeight, nil, NSLayoutAttributeNotAnAttribute, 262);

        // The File tab of Open.xib: a column pinned to the top and the bottom of the page.
        NSButton *browse = pushButton(@"Browse...", page);
        NSButton *settings = pushButton(@"Settings...", page);
        NSButton *choose = pushButton(@"Choose...", page);
        NSTextField *name = [NSTextField labelWithString:@"Such Great Heights.mp3"];
        [[name cell] setControlSize:NSControlSizeSmall];
        [name setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
        [name setTranslatesAutoresizingMaskIntoConstraints:NO];
        [page addSubview:name];
        NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(0, 0, 100, 41)];
        [box setTranslatesAutoresizingMaskIntoConstraints:NO];
        [page addSubview:box];
        pin(browse, NSLayoutAttributeTop, page, NSLayoutAttributeTop, 20);
        pin(settings, NSLayoutAttributeTop, browse, NSLayoutAttributeBottom, 34);
        pin(choose, NSLayoutAttributeTop, settings, NSLayoutAttributeBottom, 31);
        pin(name, NSLayoutAttributeTop, choose, NSLayoutAttributeBottom, 1);
        pin(box, NSLayoutAttributeTop, name, NSLayoutAttributeBottom, 25);
        pin(box, NSLayoutAttributeBottom, page, NSLayoutAttributeBottom, -3);
        pin(box, NSLayoutAttributeHeight, nil, NSLayoutAttributeNotAnAttribute, 41);
        for (NSView *v in @[browse, settings, choose, name, box]) {
            pin(v, NSLayoutAttributeLeading, page, NSLayoutAttributeLeading, 20);
            pin(v, NSLayoutAttributeWidth, nil, NSLayoutAttributeNotAnAttribute, 102);
        }

        [root layoutSubtreeIfNeeded];

        NSEdgeInsets i = [tv alignmentRectInsets];
        CHECK(i.top == 6 && i.left == 7 && i.bottom == 10 && i.right == 7);
        CHECK(NSEqualRects([tv frame], NSMakeRect(13, 142, 576, 278)));
        CHECK(NSEqualSizes([page frame].size, NSMakeSize(556, 232)));
        // Every rounded push button keeps its bezel: a 21 pt bezel in a 32 pt frame.
        CHECK([browse frame].size.height == 32);
        CHECK([settings frame].size.height == 32);
        CHECK([choose frame].size.height == 32);

        // A new type or size is laid out again: small has top 3, so the frame is 262 + 3 + 10 high.
        [tv setControlSize:NSControlSizeSmall];
        [root layoutSubtreeIfNeeded];
        CHECK([tv frame].size.height == 275);
        [tv setControlSize:NSControlSizeRegular];
        [root layoutSubtreeIfNeeded];
        CHECK([tv frame].size.height == 278);

        // Probe P9, (top, left, bottom, right): every type at regular, small and mini, and large.
        static const CGFloat expected[7][4][4] = {
            {{6, 7, 10, 7}, {3, 7, 10, 7}, {2, 7, 10, 7}, {0, 0, 0, 0}},
            {{4, 5, 10, 7}, {4, 3, 10, 7}, {4, 2, 10, 7}, {0, 0, 0, 0}},
            {{4, 7, 6, 7}, {4, 7, 5, 7}, {4, 7, 2, 7}, {0, 0, 0, 0}},
            {{4, 7, 10, 6}, {4, 7, 10, 5}, {4, 7, 10, 2}, {0, 0, 0, 0}},
            {{2, 4, 4, 4}, {2, 3, 4, 3}, {2, 3, 4, 3}, {0, 0, 0, 0}},
            {{0, 0, 0, 0}, {0, 0, 0, 0}, {0, 0, 0, 0}, {0, 0, 0, 0}},
            {{0, 0, 0, 0}, {0, 0, 0, 0}, {0, 0, 0, 0}, {0, 0, 0, 0}},
        };
        for (int type = 0; type < 7; type++)
            for (int size = 0; size < 4; size++) {
                NSTabView *t = [[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, 576, 278)];
                [t setTabViewType:(NSTabViewType)type];
                [t setControlSize:(NSControlSize)size];
                NSEdgeInsets e = [t alignmentRectInsets];
                if (e.top != expected[type][size][0] || e.left != expected[type][size][1] ||
                    e.bottom != expected[type][size][2] || e.right != expected[type][size][3]) {
                    fprintf(stderr, "FAIL type=%d size=%d insets=(%g,%g,%g,%g)\n", type, size, e.top, e.left, e.bottom, e.right);
                    failures++;
                }
            }
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
