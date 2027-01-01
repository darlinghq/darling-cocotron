/*
 * Copyright (C) 2026 Darling Developers
 *
 * Regression test verifying that -[NSMenuItem setAttributedTitle:nil] clears
 * the attributed title without wiping a plain -title set earlier or turning
 * the item into a separator.
 *
 * Source: public NSMenuItem and NSPopUpButtonCell documentation
 * (attributedTitle, title, separatorItem, usesItemFromMenu).
 *
 * Needs no display.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int gFailures = 0;

static void expect(BOOL cond, const char *msg)
{
    printf("%s %s\n", cond ? "PASS" : "FAIL", msg);
    if (!cond)
        gFailures++;
}

@interface MenuChangeRecorder : NSObject {
    NSInteger _count;
    NSNumber *_lastIndex;
}
@property (readonly) NSInteger count;
@property (readonly) NSNumber *lastIndex;
- (void) menuDidChangeItem: (NSNotification *) note;
@end

@implementation MenuChangeRecorder
@synthesize count = _count, lastIndex = _lastIndex;

- (void) dealloc
{
    [_lastIndex release];
    [super dealloc];
}

- (void) menuDidChangeItem: (NSNotification *) note
{
    _count++;
    [_lastIndex release];
    _lastIndex = [[[note userInfo] objectForKey: @"NSMenuItemIndex"] retain];
}
@end

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* Case 1: setTitle: followed by setAttributedTitle:nil keeps title and is not separator. */
        NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"" action: NULL keyEquivalent: @""] autorelease];
        [item setTitle: @"Use System Value"];
        [item setAttributedTitle: nil];
        expect([[item title] isEqualToString: @"Use System Value"],
               "case 1: setAttributedTitle:nil preserves plain title set by setTitle:");
        expect([item attributedTitle] == nil,
               "case 1: attributedTitle is nil after setAttributedTitle:nil");
        expect(![item isSeparatorItem],
               "case 1: item does not become a separator item");

        /* Case 2: NSPopUpButtonCell with usesItemFromMenu=NO shows preserved title and wider cellSize. */
        NSMenuItem *emptyItem = [[[NSMenuItem alloc] initWithTitle: @"" action: NULL keyEquivalent: @""] autorelease];
        NSPopUpButtonCell *emptyCell = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease];
        [emptyCell setUsesItemFromMenu: NO];
        [emptyCell setMenuItem: emptyItem];
        NSSize emptyCellSize = [emptyCell cellSize];

        NSPopUpButtonCell *popCell = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease];
        [popCell setUsesItemFromMenu: NO];
        [popCell setMenuItem: item];
        expect([[popCell title] isEqualToString: @"Use System Value"],
               "case 2: NSPopUpButtonCell displays preserved item title when usesItemFromMenu=NO");
        expect([popCell cellSize].width > emptyCellSize.width,
               "case 2: NSPopUpButtonCell cellSize is wider than an empty-title cell");

        /* Case 3: setAttributedTitle:rich followed by setAttributedTitle:nil preserves plain string. */
        NSAttributedString *rich = [[[NSAttributedString alloc] initWithString: @"Rich"
                                                                    attributes: @{
            NSFontAttributeName: [NSFont boldSystemFontOfSize: 13.0]
        }] autorelease];
        NSMenuItem *richItem = [[[NSMenuItem alloc] initWithTitle: @"" action: NULL keyEquivalent: @""] autorelease];
        [richItem setAttributedTitle: rich];
        [richItem setAttributedTitle: nil];
        expect([richItem attributedTitle] == nil,
               "case 3: attributedTitle is cleared to nil");
        expect([[richItem title] isEqualToString: @"Rich"],
               "case 3: plain title remains @\"Rich\" after clearing attributedTitle");
        expect(![richItem isSeparatorItem],
               "case 3: item stays non-separator after clearing attributedTitle");

        /* Case 4: Item in an NSMenu posts NSMenuDidChangeItemNotification once when a non-nil attributedTitle is cleared. */
        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Menu"] autorelease];
        NSMenuItem *menuItem = [[[NSMenuItem alloc] initWithTitle: @"Initial" action: NULL keyEquivalent: @""] autorelease];
        [menuItem setAttributedTitle: rich];
        [menu addItem: menuItem];

        MenuChangeRecorder *recorder = [[[MenuChangeRecorder alloc] init] autorelease];
        [[NSNotificationCenter defaultCenter] addObserver: recorder
                                                 selector: @selector(menuDidChangeItem:)
                                                     name: NSMenuDidChangeItemNotification
                                                   object: menu];
        [menuItem setAttributedTitle: nil];
        [[NSNotificationCenter defaultCenter] removeObserver: recorder];
        expect([recorder count] == 1 && [[recorder lastIndex] isEqualToNumber: @0],
               "case 4: setAttributedTitle:nil posts NSMenuDidChangeItemNotification once with index 0");

        /* Case 5: Separator item remains a separator after setAttributedTitle:nil. */
        NSMenuItem *sep = [NSMenuItem separatorItem];
        [sep setAttributedTitle: nil];
        expect([sep isSeparatorItem] && [[sep title] isEqualToString: @""],
               "case 5: separator item stays a separator with empty title after setAttributedTitle:nil");

        /* Case 6: Setting a non-nil attributedTitle updates both attributedTitle and title. */
        NSMenuItem *setAttrItem = [[[NSMenuItem alloc] initWithTitle: @"Old" action: NULL keyEquivalent: @""] autorelease];
        [setAttrItem setAttributedTitle: rich];
        expect([[setAttrItem attributedTitle] isEqual: rich] && [[setAttrItem title] isEqualToString: @"Rich"],
               "case 6: setAttributedTitle:rich updates attributedTitle and plain title");
    }
    return gFailures != 0 ? 1 : 0;
}
