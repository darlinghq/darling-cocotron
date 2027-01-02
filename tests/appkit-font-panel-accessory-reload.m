// Link with AppKit and Foundation. Run with no arguments.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int g_failures = 0;

static void check(BOOL cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        g_failures++;
    } else {
        printf("PASS: %s\n", msg);
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSFontPanel *panel = [NSFontPanel sharedFontPanel];
    check(panel != nil, "sharedFontPanel created");
    check([panel accessoryView] == nil, "accessoryView starts nil");

    NSRect origFrame = [panel frame];
    NSSize origMin = [panel contentMinSize];
    NSArray *origSubviews = [[panel contentView] subviews];
    NSView *existingSub = [origSubviews count] > 0 ? [origSubviews objectAtIndex: 0] : nil;
    CGFloat origSubY = existingSub != nil ? [existingSub frame].origin.y : 0.0;

    // 1. setAccessoryView: adds view to contentView, shifts existing subviews up, grows height & contentMinSize
    NSView *acc1 = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 160, 44)];
    [panel setAccessoryView: acc1];
    check([panel accessoryView] == acc1, "accessoryView returns installed view");
    check([acc1 superview] == [panel contentView], "accessoryView is added as subview of contentView");
    NSRect grownFrame = [panel frame];
    check(fabs(grownFrame.size.height - (origFrame.size.height + 44.0)) < 1.0,
          "setAccessoryView: grows panel height by accessory height");
    check(fabs(NSMaxY(grownFrame) - NSMaxY(origFrame)) < 1.0,
          "setAccessoryView: keeps panel top edge fixed");
    if (existingSub != nil) {
        check(fabs([existingSub frame].origin.y - (origSubY + 44.0)) < 1.0,
              "setAccessoryView: shifts existing subviews upward by accessory height");
    }
    check(fabs([panel contentMinSize].height - (origMin.height + 44.0)) < 1.0,
          "setAccessoryView: increases contentMinSize height");

    // Re-setting same view is a no-op
    [panel setAccessoryView: acc1];
    check(fabs([panel frame].size.height - grownFrame.size.height) < 1.0,
          "setAccessoryView: with same view is a no-op");

    // Replacing with a wider+taller accessory view widens panel and updates contentMinSize
    CGFloat wideW = origFrame.size.width + 120.0;
    NSView *acc2 = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, wideW, 60)];
    [panel setAccessoryView: acc2];
    check([panel accessoryView] == acc2, "accessoryView updated to wider second view");
    check([acc1 superview] == nil, "previous accessoryView removed from superview");
    check([acc2 superview] == [panel contentView], "second accessoryView added to contentView");
    check(fabs([panel frame].size.height - (origFrame.size.height + 60.0)) < 1.0,
          "replacing accessoryView adjusts height to new accessory height");
    check([[panel contentView] bounds].size.width + 1.0 >= wideW,
          "wider accessoryView widens panel contentView");
    check([panel contentMinSize].width + 1.0 >= wideW,
          "wider accessoryView updates contentMinSize width");

    // Clearing accessoryView restores original panel height, subview position, and contentMinSize
    [panel setAccessoryView: nil];
    check([panel accessoryView] == nil, "setAccessoryView:nil clears accessoryView");
    check([acc2 superview] == nil, "cleared accessoryView removed from superview");
    check(fabs([panel frame].size.height - origFrame.size.height) < 1.0,
          "setAccessoryView:nil restores original panel height");
    if (existingSub != nil) {
        check(fabs([existingSub frame].origin.y - origSubY) < 1.0,
              "setAccessoryView:nil restores existing subview origin.y");
    }
    check(fabs([panel contentMinSize].width - origMin.width) < 1.0 &&
          fabs([panel contentMinSize].height - origMin.height) < 1.0,
          "setAccessoryView:nil restores original contentMinSize");

    [acc1 release];
    [acc2 release];

    // 2. reloadDefaultFontFamilies repopulates family matrix and preserves non-zero selection
    NSMatrix *famMatrix = [panel valueForKey: @"_familyMatrix"];
    NSMatrix *faceMatrix = [panel valueForKey: @"_typefaceMatrix"];
    NSInteger initialRows = [famMatrix numberOfRows];
    check(initialRows > 0, "family matrix initially populated");
    if (initialRows > 1) {
        [famMatrix selectCellAtRow: 1 column: 0];
        NSString *chosen = [[[[famMatrix selectedCell] stringValue] retain] autorelease];
        [panel reloadDefaultFontFamilies];
        check([famMatrix selectedRow] == 1 &&
              [[[famMatrix selectedCell] stringValue] isEqualToString: chosen],
              "reloadDefaultFontFamilies preserves non-zero family selection");
        check([faceMatrix numberOfRows] > 0,
              "reloadDefaultFontFamilies refreshes typeface matrix");
    }

    [famMatrix renewRows: 0 columns: 1];
    check([famMatrix numberOfRows] == 0, "cleared family matrix before reload");
    [panel reloadDefaultFontFamilies];
    check([famMatrix numberOfRows] == initialRows,
          "reloadDefaultFontFamilies repopulates cleared family matrix");

    [pool drain];
    if (g_failures == 0) {
        puts("ALL PASSED");
        return 0;
    }
    fprintf(stderr, "TOTAL FAILURES: %d\n", g_failures);
    return 1;
}
