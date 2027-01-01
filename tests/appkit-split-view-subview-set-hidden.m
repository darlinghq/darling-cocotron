// Calling setHidden: on a subview of a constraint-based NSSplitView must
// invalidate the split view's constraints so remaining visible panes resize
// instead of staying overlapped or leaving empty space.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what)
{
    if (!ok) {
        NSLog(@"FAIL: %@", what);
        failures++;
    }
}

static void addPinnedSplit(NSWindow *window, NSSplitView *split)
{
    NSView *content = [window contentView];
    [split setTranslatesAutoresizingMaskIntoConstraints:NO];
    [content addSubview:split];
    [NSLayoutConstraint activateConstraints:@[
        [[split leadingAnchor] constraintEqualToAnchor:[content leadingAnchor]],
        [[split trailingAnchor] constraintEqualToAnchor:[content trailingAnchor]],
        [[split topAnchor] constraintEqualToAnchor:[content topAnchor]],
        [[split bottomAnchor] constraintEqualToAnchor:[content bottomAnchor]],
    ]];
}

int main(void)
{
    @autoreleasepool
    {
        [NSApplication sharedApplication];

        // Test 1 & 2: initially hidden bottom pane unhidden then hidden again.
        NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 400)
                                                        styleMask:NSWindowStyleMaskTitled
                                                          backing:NSBackingStoreBuffered
                                                            defer:NO] autorelease];

        NSSplitView *split = [[[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)] autorelease];
        [split setVertical:NO];
        [split setDividerStyle:NSSplitViewDividerStyleThin];

        NSView *top = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)] autorelease];
        NSView *bottom = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 100)] autorelease];
        [bottom setHidden:YES];

        [split addArrangedSubview:top];
        [split addArrangedSubview:bottom];
        addPinnedSplit(window, split);
        [window layoutIfNeeded];

        expect(fabs(NSHeight([top frame]) - 400) < 0.5,
               @"Test 1 initial: visible pane fills full height when second pane starts hidden");

        [bottom setHidden:NO];
        [window layoutIfNeeded];

        CGFloat divider = [split dividerThickness];
        expect(NSHeight([bottom frame]) > 1.0,
               @"Test 1 unhide: unhidden pane has non-zero height");
        expect(NSHeight([top frame]) < 400 - divider - 1.0,
               @"Test 1 unhide: top pane shrinks when bottom pane unhides");
        expect(fabs(NSHeight([top frame]) + NSHeight([bottom frame]) + divider - 400) < 0.5,
               @"Test 1 unhide: visible panes plus divider equal split height");
        expect(NSIsEmptyRect(NSIntersectionRect([top frame], [bottom frame])),
               @"Test 1 unhide: panes do not overlap");

        [bottom setHidden:YES];
        [window layoutIfNeeded];

        expect(fabs(NSHeight([top frame]) - 400) < 0.5,
               @"Test 2 re-hide: visible pane expands back to full height");

        // Test 3: bottom pane with higher holding priority keeps its 100pt height on unhide.
        NSWindow *window2 = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 400)
                                                         styleMask:NSWindowStyleMaskTitled
                                                           backing:NSBackingStoreBuffered
                                                             defer:NO] autorelease];

        NSSplitView *split2 = [[[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)] autorelease];
        [split2 setVertical:NO];
        [split2 setDividerStyle:NSSplitViewDividerStyleThin];

        NSView *top2 = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)] autorelease];
        NSView *bottom2 = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 100)] autorelease];
        [bottom2 setHidden:YES];

        [split2 addArrangedSubview:top2];
        [split2 addArrangedSubview:bottom2];
        [split2 setHoldingPriority:260 forSubviewAtIndex:1];
        addPinnedSplit(window2, split2);
        [window2 layoutIfNeeded];

        [bottom2 setHidden:NO];
        [window2 layoutIfNeeded];

        CGFloat divider2 = [split2 dividerThickness];
        expect(fabs(NSHeight([bottom2 frame]) - 100) < 0.5,
               @"Test 3 holding priority: unhidden bottom pane keeps preferred 100pt height");
        expect(fabs(NSHeight([top2 frame]) - (400 - 100 - divider2)) < 0.5,
               @"Test 3 holding priority: top pane shrinks to remaining height");
        expect(NSIsEmptyRect(NSIntersectionRect([top2 frame], [bottom2 frame])),
               @"Test 3 holding priority: panes do not overlap");
    }

    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
