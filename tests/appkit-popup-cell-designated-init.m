// Copyright (C) 2026 Darling Developers
//
// NSPopUpButtonCell's designated initializer is -initTextCell:pullsDown::
// -init and -initTextCell: route through it with an empty title rather than
// NSButtonCell's "Button". When usesItemFromMenu is NO, synchronizeTitleAndSelectedItem
// and -cellSize use the cell's own menuItem (including its attributedTitle).
// No ARC. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static int subCellInitCalls;
static BOOL subCellLastPullsDown;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    if (!ok)
        failures++;
}

@interface SubPopUpCell : NSPopUpButtonCell
@end

@implementation SubPopUpCell
- (instancetype) initTextCell: (NSString *) string pullsDown: (BOOL) pullDown {
    subCellInitCalls++;
    subCellLastPullsDown = pullDown;
    return [super initTextCell: string pullsDown: pullDown];
}
@end

@interface SubPopUpButton : NSPopUpButton
@end

@implementation SubPopUpButton
+ (Class) cellClass {
    return [SubPopUpCell class];
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {

        NSPopUpButtonCell *empty = [[[NSPopUpButtonCell alloc] init] autorelease];
        expect([[empty title] isEqualToString: @""], "init creates empty title instead of Button");
        expect([empty numberOfItems] == 0, "init creates zero items");
        expect([empty indexOfSelectedItem] == -1, "init has no selected item");
        expect([empty usesItemFromMenu] == YES, "init defaults usesItemFromMenu to YES");
        expect([empty pullsDown] == NO, "init defaults pullsDown to NO");
        expect([empty bezelStyle] == NSRoundedBezelStyle, "init defaults bezelStyle to rounded");
        expect([empty alignment] == NSTextAlignmentLeft, "init left-aligns title");

        NSPopUpButtonCell *alpha = [[[NSPopUpButtonCell alloc] initTextCell: @"Alpha"] autorelease];
        expect([alpha pullsDown] == NO && [alpha numberOfItems] == 1 &&
               [alpha indexOfSelectedItem] == 0 && [[alpha title] isEqualToString: @"Alpha"],
               "initTextCell: adds initial item with pullsDown NO");

        subCellInitCalls = 0;
        subCellLastPullsDown = YES;
        SubPopUpCell *subAlpha = [[[SubPopUpCell alloc] initTextCell: @"Alpha"] autorelease];
        expect(subCellInitCalls == 1 && subCellLastPullsDown == NO &&
               [[subAlpha title] isEqualToString: @"Alpha"],
               "SubPopUpCell initTextCell: routes through initTextCell:pullsDown:");

        NSPopUpButtonCell *nilCell = [[[NSPopUpButtonCell alloc] initTextCell: nil] autorelease];
        expect([nilCell numberOfItems] == 0 && [[nilCell title] isEqualToString: @""],
               "initTextCell: nil produces 0 items and empty title");

        subCellInitCalls = 0;
        subCellLastPullsDown = YES;
        SubPopUpButton *btn = [[[SubPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 24)
                                                           pullsDown: NO] autorelease];
        expect(subCellInitCalls == 1 && subCellLastPullsDown == NO,
               "NSPopUpButton initWithFrame:pullsDown: routes cell init through initTextCell:pullsDown:");
        expect([[btn title] isEqualToString: @""],
               "NSPopUpButton starts with empty title");

        NSPopUpButtonCell *ownCell = [btn cell];
        [ownCell setUsesItemFromMenu: NO];
        NSMenuItem *custom = [[[NSMenuItem alloc] initWithTitle: @"Custom Medium Option"
                                                         action: NULL
                                                  keyEquivalent: @""] autorelease];
        [ownCell setMenuItem: custom];
        NSSize sz = [ownCell cellSize];
        CGFloat titleWidth = [[custom title] sizeWithAttributes:
            [NSDictionary dictionaryWithObject: [ownCell font] forKey: NSFontAttributeName]].width;
        NSRect titleRect = [ownCell titleRectForBounds: NSMakeRect(0, 0, sz.width, sz.height)];
        expect([[ownCell title] isEqualToString: @"Custom Medium Option"] &&
               titleRect.size.width >= titleWidth,
               "usesItemFromMenu=NO sizes cell for custom menuItem title");

        NSMutableAttributedString *attr = [[[NSMutableAttributedString alloc] initWithString: @"Attributed Option"] autorelease];
        NSFont *bigFont = [NSFont systemFontOfSize: 22.0];
        [attr addAttribute: NSFontAttributeName value: bigFont range: NSMakeRange(0, [attr length])];
        [attr addAttribute: NSForegroundColorAttributeName value: [NSColor redColor] range: NSMakeRange(0, [attr length])];
        [custom setAttributedTitle: attr];
        [ownCell setMenuItem: custom];
        NSAttributedString *cellAttr = [ownCell attributedTitle];
        NSFont *gotFont = [cellAttr attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
        NSColor *gotColor = [cellAttr attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        NSSize bigSz = [ownCell cellSize];
        expect([[cellAttr string] isEqualToString: @"Attributed Option"] &&
               gotFont != nil && [gotFont pointSize] == 22.0 &&
               [gotColor isEqual: [NSColor redColor]],
               "synchronizeTitleAndSelectedItem preserves menuItem attributedTitle attributes");
        expect(bigSz.width > sz.width, "cellSize grows for larger attributedTitle on custom menuItem");

        NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(18, 18)] autorelease];
        [custom setImage: img];
        [ownCell setMenuItem: custom];
        NSSize imgSz = [ownCell cellSize];
        expect(imgSz.width >= bigSz.width + 21.0, "cellSize adds image width for usesItemFromMenu=NO menuItem");

        NSMenuItem *plain = [[[NSMenuItem alloc] initWithTitle: @"Plain" action: NULL keyEquivalent: @""] autorelease];
        [ownCell setMenuItem: plain];
        NSColor *resetColor = [[ownCell attributedTitle] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
        expect([[ownCell title] isEqualToString: @"Plain"] && ![resetColor isEqual: [NSColor redColor]],
               "switching back to plain menuItem clears custom attributedTitle styling");
        [ownCell setMenuItem: nil];
        expect([[ownCell title] isEqualToString: @""], "setting nil menuItem clears title");

        NSPopUpButton *pullBtn = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 24)
                                                             pullsDown: YES] autorelease];
        NSPopUpButtonCell *pullCell = [pullBtn cell];
        [pullCell setUsesItemFromMenu: NO];
        NSMenuItem *pullItem = [[[NSMenuItem alloc] initWithTitle: @"PullDown Own Item" action: NULL keyEquivalent: @""] autorelease];
        [pullCell setMenuItem: pullItem];
        expect([[pullCell title] isEqualToString: @"PullDown Own Item"] && [pullCell cellSize].width > 100.0,
               "pullsDown=YES with usesItemFromMenu=NO shows and sizes own menuItem");
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}
