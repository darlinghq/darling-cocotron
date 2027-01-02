// The split view an NSSplitViewController makes for itself has a thin divider, 1 point thick, and is vertical, before and
// after its view loads and with items (observed on macOS 26.1). A plain NSSplitView has a thick divider of 9 points. A
// split view the program sets keeps its style in Darling (the attempt to observe this case on macOS 26.1 ended in a crash,
// so that part runs only in Darling).
// Build: clang -fobjc-arc -framework AppKit appkit-splitviewcontroller-divider-style.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    if (!ok) {
        fprintf(stderr, "FAIL %s\n", what);
        failures++;
    }
}

static void expectThin(NSSplitView *split, const char *when) {
    expect([split dividerStyle] == NSSplitViewDividerStyleThin && [split dividerThickness] == 1 && [split isVertical],
           when);
}

static NSSplitViewItem *item(void) {
    NSViewController *controller = [[NSViewController alloc] init];
    [controller setView:[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)]];
    return [NSSplitViewItem splitViewItemWithViewController:controller];
}

int main(void) {
    @autoreleasepool {
        NSSplitView *plain = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        expect([plain dividerStyle] == NSSplitViewDividerStyleThick && [plain dividerThickness] == 9, "plain split view");

        NSSplitViewController *controller = [[NSSplitViewController alloc] init];
        expectThin([controller splitView], "before the view loads");
        (void)[controller view];
        expectThin([controller splitView], "after the view loads");
        [controller addSplitViewItem:item()];
        [controller addSplitViewItem:item()];
        expectThin([controller splitView], "with items");

        if (access("/Volumes/SystemRoot", F_OK) == 0) {
            NSSplitViewController *other = [[NSSplitViewController alloc] init];
            [other setSplitView:plain];
            (void)[other view];
            [other addSplitViewItem:item()];
            [other addSplitViewItem:item()];
            expect([other splitView] == plain && [plain dividerStyle] == NSSplitViewDividerStyleThick &&
                   [plain dividerThickness] == 9, "a split view that was set keeps its style");
        }
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
