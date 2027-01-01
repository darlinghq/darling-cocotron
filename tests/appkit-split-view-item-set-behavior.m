// Copyright (C) 2026 Darling Developers
//
// SwiftUI's NavigationSplitViewController calls -[NSSplitViewItem setBehavior:]
// directly despite the public property being readonly.
// Needs no window server. No ARC.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    if (!ok)
        failures++;
}

@interface TestSplitViewItem : NSSplitViewItem
@end

@implementation TestSplitViewItem
@end

static void testItem(NSSplitViewItem *item, const char *tag) {
    SEL setSel = sel_registerName("setBehavior:");
    expect([item respondsToSelector: setSel], tag);
    if (![item respondsToSelector: setSel])
        return;

    void (*setter)(id, SEL, NSSplitViewItemBehavior) = (void (*)(id, SEL, NSSplitViewItemBehavior)) objc_msgSend;
    setter(item, setSel, NSSplitViewItemBehaviorSidebar);
    expect([item behavior] == NSSplitViewItemBehaviorSidebar, "round-trips Sidebar behavior");
    setter(item, setSel, NSSplitViewItemBehaviorContentList);
    expect([item behavior] == NSSplitViewItemBehaviorContentList, "round-trips ContentList behavior");
    setter(item, setSel, NSSplitViewItemBehaviorInspector);
    expect([item behavior] == NSSplitViewItemBehaviorInspector, "round-trips Inspector behavior");
    setter(item, setSel, NSSplitViewItemBehaviorDefault);
    expect([item behavior] == NSSplitViewItemBehaviorDefault, "round-trips Default behavior");
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {

        NSViewController *vc = [[[NSViewController alloc] init] autorelease];
        NSSplitViewItem *item = [NSSplitViewItem splitViewItemWithViewController: vc];
        testItem(item, "NSSplitViewItem responds to setBehavior:");

        TestSplitViewItem *sub = [TestSplitViewItem splitViewItemWithViewController: vc];
        testItem(sub, "NSSplitViewItem subclass responds to setBehavior:");
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}
