// Copyright (C) 2026 Darling Developers
//
// Regression test verifying that NSPopUpButtonCell with usesItemFromMenu == NO
// reflects its own menuItem's title and attributedTitle in -title,
// -attributedTitle, and drawing, even if a subclass overrides
// -synchronizeTitleAndSelectedItem as a no-op or if the caller mutates the
// menuItem after calling -setMenuItem:.
//
// Source: public NSPopUpButtonCell documentation (usesItemFromMenu, menuItem,
// setMenuItem:, synchronizeTitleAndSelectedItem).
//
// Needs a display.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int gFailures = 0;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    if (!ok)
        gFailures++;
}

@interface NoOpSyncPopUpButtonCell : NSPopUpButtonCell
@end

@implementation NoOpSyncPopUpButtonCell
- (void) synchronizeTitleAndSelectedItem {
    // Deliberately skip super, matching subclasses that manage an empty menu.
}
@end

@interface TrackingPopUpButton : NSPopUpButton {
@public
    int invalidateCount;
}
@end

@implementation TrackingPopUpButton
+ (Class) cellClass {
    return [NoOpSyncPopUpButtonCell class];
}

- (void) invalidateIntrinsicContentSize {
    invalidateCount++;
    [super invalidateIntrinsicContentSize];
}
@end

static int darkInkInTitleRegion(NSButton *btn, NSWindow *win, NSInteger xStart) {
    NSView *content = [win contentView];
    [btn setFrameOrigin: NSMakePoint(10, 10)];
    [content addSubview: btn];
    [win displayIfNeeded];

    NSSize sz = [btn bounds].size;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                     pixelsWide: (NSInteger) sz.width
                                                                     pixelsHigh: (NSInteger) sz.height
                                                                  bitsPerSample: 8
                                                                samplesPerPixel: 4
                                                                       hasAlpha: YES
                                                                       isPlanar: NO
                                                                 colorSpaceName: NSDeviceRGBColorSpace
                                                                    bytesPerRow: 0
                                                                   bitsPerPixel: 0] autorelease];
    [btn cacheDisplayInRect: [btn bounds] toBitmapImageRep: rep];

    int darkCount = 0;
    NSInteger xMin = xStart;
    NSInteger xMax = (NSInteger) sz.width - 34;
    NSInteger yMin = 5;
    NSInteger yMax = (NSInteger) sz.height - 5;
    for (NSInteger y = yMin; y < yMax; y++) {
        for (NSInteger x = xMin; x < xMax; x++) {
            NSColor *px = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
            if (px == nil)
                continue;
            if ([px alphaComponent] > 0.5 &&
                [px redComponent] < 0.35 &&
                [px greenComponent] < 0.35 &&
                [px blueComponent] < 0.35) {
                darkCount++;
            }
        }
    }
    [btn removeFromSuperview];
    return darkCount;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *win = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 240, 60)
                                                     styleMask: NSWindowStyleMaskBorderless
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO] autorelease];
        if ([win respondsToSelector: @selector(setAppearance:)])
            [win setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 240, 60)] autorelease];
        [win setContentView: host];
        [win orderFront: nil];

        TrackingPopUpButton *blankBtn = [[[TrackingPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 180, 22)
                                                                          pullsDown: NO] autorelease];
        int blankDark = darkInkInTitleRegion(blankBtn, win, 12);
        int blankRightDark = darkInkInTitleRegion(blankBtn, win, 28);

        /* Case 1: NoOpSyncPopUpButtonCell with empty menu, usesItemFromMenu=NO, setMenuItem:. */
        TrackingPopUpButton *btn1 = [[[TrackingPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 180, 22)
                                                                      pullsDown: NO] autorelease];
        NSPopUpButtonCell *c1 = [btn1 cell];
        [c1 setUsesItemFromMenu: NO];
        btn1->invalidateCount = 0;

        NSMenuItem *item1 = [[[NSMenuItem alloc] initWithTitle: @"Use System Value"
                                                        action: NULL
                                                 keyEquivalent: @""] autorelease];
        [c1 setMenuItem: item1];
        expect([[c1 title] isEqualToString: @"Use System Value"],
               "case 1: NoOpSyncPopUpButtonCell -title returns own menuItem title");
        expect([[[c1 attributedTitle] string] isEqualToString: @"Use System Value"],
               "case 1: NoOpSyncPopUpButtonCell -attributedTitle returns own menuItem string");
        expect(btn1->invalidateCount > 0,
               "case 1: setMenuItem: still invalidates intrinsicContentSize despite no-op synchronizeTitleAndSelectedItem");
        int dark1 = darkInkInTitleRegion(btn1, win, 12);
        expect(dark1 > blankDark + 20,
               "case 1: NoOpSyncPopUpButtonCell draws own menuItem title ink into button");

        /* Case 2: Plain NSPopUpButtonCell, mutating menuItem title after setMenuItem:. */
        NSPopUpButton *btn2 = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 180, 22)
                                                          pullsDown: NO] autorelease];
        NSPopUpButtonCell *c2 = [btn2 cell];
        [c2 setUsesItemFromMenu: NO];
        NSMenuItem *item2 = [[[NSMenuItem alloc] initWithTitle: @"i"
                                                        action: NULL
                                                 keyEquivalent: @""] autorelease];
        [c2 setMenuItem: item2];
        [item2 setTitle: @"Updated Wide Title"];
        expect([[c2 title] isEqualToString: @"Updated Wide Title"],
               "case 2: mutating own menuItem title updates cell -title");
        expect([[[c2 attributedTitle] string] isEqualToString: @"Updated Wide Title"],
               "case 2: mutating own menuItem title updates cell -attributedTitle");
        int dark2Right = darkInkInTitleRegion(btn2, win, 28);
        expect(dark2Right > blankRightDark + 20,
               "case 2: drawing picks up mutated menuItem title without re-calling setMenuItem:");

        /* Case 3: NoOpSyncPopUpButtonCell with attributedTitle, then cleared back to nil. */
        TrackingPopUpButton *btn3 = [[[TrackingPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 180, 22)
                                                                      pullsDown: NO] autorelease];
        NSPopUpButtonCell *c3 = [btn3 cell];
        [c3 setUsesItemFromMenu: NO];
        NSMutableAttributedString *rich = [[[NSMutableAttributedString alloc] initWithString: @"Colored Option"] autorelease];
        [rich addAttribute: NSForegroundColorAttributeName value: [NSColor redColor] range: NSMakeRange(0, [rich length])];
        NSMenuItem *item3 = [[[NSMenuItem alloc] initWithTitle: @"Colored Option"
                                                        action: NULL
                                                 keyEquivalent: @""] autorelease];
        [item3 setAttributedTitle: rich];
        [c3 setMenuItem: item3];
        NSAttributedString *attr3 = [c3 attributedTitle];
        NSColor *fg3 = [attr3 length] > 0 ? [attr3 attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL] : nil;
        expect([[c3 title] isEqualToString: @"Colored Option"] && [fg3 isEqual: [NSColor redColor]],
               "case 3: attributedTitle attributes on own menuItem are preserved");

        [item3 setAttributedTitle: nil];
        NSAttributedString *attr3Cleared = [c3 attributedTitle];
        NSColor *fg3Cleared = [attr3Cleared length] > 0 ? [attr3Cleared attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL] : nil;
        expect([[attr3Cleared string] isEqualToString: @"Colored Option"] &&
               ![fg3Cleared isEqual: [NSColor redColor]],
               "case 3: clearing menuItem attributedTitle clears custom foreground color while keeping plain title");

        /* Case 4: setMenuItem:nil and stale stored title with menuItem=nil must return empty. */
        [c1 setMenuItem: nil];
        expect([[c1 title] isEqualToString: @""] && [[c1 attributedTitle] length] == 0,
               "case 4: setMenuItem:nil clears title and attributedTitle");
        NoOpSyncPopUpButtonCell *staleCell = [[[NoOpSyncPopUpButtonCell alloc] initTextCell: @"" pullsDown: YES] autorelease];
        [staleCell setUsesItemFromMenu: NO];
        [staleCell setMenuItem: nil];
        [staleCell setTitle: @"Stale PullDown Title"];
        expect([[staleCell title] isEqualToString: @""] && [[staleCell attributedTitle] length] == 0,
               "case 4: usesItemFromMenu=NO with menuItem=nil ignores stale title and returns empty");

        /* Case 5: Direct drawInteriorWithFrame:inView: respects mutated own menuItem. */
        NSPopUpButton *btn5 = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(10, 10, 180, 22)
                                                          pullsDown: NO] autorelease];
        NSPopUpButtonCell *c5 = [btn5 cell];
        [c5 setUsesItemFromMenu: NO];
        NSMenuItem *item5 = [[[NSMenuItem alloc] initWithTitle: @"i" action: NULL keyEquivalent: @""] autorelease];
        [c5 setMenuItem: item5];
        [host addSubview: btn5];
        [win displayIfNeeded];
        [item5 setTitle: @"Direct Interior Draw"];
        NSBitmapImageRep *rep5 = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                          pixelsWide: 180
                                                                          pixelsHigh: 22
                                                                       bitsPerSample: 8
                                                                     samplesPerPixel: 4
                                                                            hasAlpha: YES
                                                                            isPlanar: NO
                                                                      colorSpaceName: NSDeviceRGBColorSpace
                                                                         bytesPerRow: 0
                                                                        bitsPerPixel: 0] autorelease];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep5]];
        [[NSColor whiteColor] setFill];
        NSRectFill(NSMakeRect(0, 0, 180, 22));
        [c5 drawInteriorWithFrame: NSMakeRect(0, 0, 180, 22) inView: btn5];
        [NSGraphicsContext restoreGraphicsState];
        int dark5Right = 0;
        for (NSInteger y = 5; y < 17; y++) {
            for (NSInteger x = 28; x < 146; x++) {
                NSColor *px = [[rep5 colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
                if (px && [px alphaComponent] > 0.5 && [px redComponent] < 0.35 && [px greenComponent] < 0.35 && [px blueComponent] < 0.35)
                    dark5Right++;
            }
        }
        [btn5 removeFromSuperview];
        expect(dark5Right > 20,
               "case 5: direct drawInteriorWithFrame:inView: renders mutated menuItem title");

        /* Case 6: Switching usesItemFromMenu back to YES invalidates intrinsicContentSize when mutated menuItem differed. */
        TrackingPopUpButton *btn6 = [[[TrackingPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 180, 22)
                                                                      pullsDown: NO] autorelease];
        [btn6 addItemWithTitle: @"Short"];
        [btn6 selectItemAtIndex: 0];
        NSPopUpButtonCell *c6sw = [btn6 cell];
        [c6sw setUsesItemFromMenu: NO];
        NSMenuItem *item6sw = [[[NSMenuItem alloc] initWithTitle: @"Short" action: NULL keyEquivalent: @""] autorelease];
        [c6sw setMenuItem: item6sw];
        [item6sw setTitle: @"Very Long Mutated Title"];
        btn6->invalidateCount = 0;
        [c6sw setUsesItemFromMenu: YES];
        expect(btn6->invalidateCount > 0 && [[c6sw title] isEqualToString: @"Short"],
               "case 6: switching usesItemFromMenu back to YES compares against live mutated menuItem and invalidates size");

        /* Case 7: Control check for usesItemFromMenu=YES, pullsDown=YES, setTitle:. */
        NSPopUpButtonCell *c7 = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: YES] autorelease];
        [c7 addItemWithTitle: @"item0"];
        [c7 setTitle: @"Pull"];
        expect([[c7 title] isEqualToString: @"Pull"],
               "case 7: pull-down cell with usesItemFromMenu=YES preserves explicit setTitle:");

        /* Case 8: Control check for usesItemFromMenu=YES, pullsDown=NO, selectItemAtIndex:. */
        NSPopUpButtonCell *c8 = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease];
        [c8 addItemWithTitle: @"First"];
        [c8 addItemWithTitle: @"Second"];
        [c8 selectItemAtIndex: 1];
        expect([[c8 title] isEqualToString: @"Second"],
               "case 8: pop-up cell with usesItemFromMenu=YES returns selected menu item title");
    }
    return gFailures != 0 ? 1 : 0;
}
