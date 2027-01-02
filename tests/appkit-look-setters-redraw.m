// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
//
// A setter of a value that drawing reads marks the view that draws it for display, so that a change made after the first
// drawing shows. Needs a window server (in a guest test a private Xvfb is enough): the shared application is created,
// though no window is shown.
//
// The needsDisplay and intrinsic size invalidation expectations are Darling-only: on macOS a layer-backed view may
// update without setting needsDisplay. The pixel checks are expected to hold on both. They draw through
// -cacheDisplayInRect:, which does not depend on needsDisplay.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

@interface CountingTextField : NSTextField {
  @public
    int invalidations;
}
@end
@implementation CountingTextField
- (void) invalidateIntrinsicContentSize {
    invalidations++;
    [super invalidateIntrinsicContentSize];
}
@end

static BOOL isRed(NSView *view) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    NSColor *c = [[rep colorAtX: [rep pixelsWide] / 2 y: [rep pixelsHigh] / 2]
            colorUsingColorSpaceName: NSDeviceRGBColorSpace];
    return c != nil && [c redComponent] > 0.8 && [c greenComponent] < 0.3 && [c blueComponent] < 0.3;
}

typedef struct {
    const char *name;
    NSView *view;    // draws the value
    NSView *other;   // draws it too, or nil
    void (^set)(void);
    BOOL pixel;      // the view is red afterwards
} Case;

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 100, 60);
        NSColor *red = [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1];

        NSTextView *text = [[NSTextView alloc] initWithFrame: frame];
        NSTextView *plainText = [[NSTextView alloc] initWithFrame: frame];
        [plainText setDrawsBackground: NO];
        [plainText setBackgroundColor: red];

        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: frame];
        NSScrollView *bareScroll = [[NSScrollView alloc] initWithFrame: frame];
        [bareScroll setDrawsBackground: NO];
        NSClipView *clip = [[NSClipView alloc] initWithFrame: frame];

        NSTableView *table = [[NSTableView alloc] initWithFrame: frame];
        NSTableRowView *row = [[NSTableRowView alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)];
        [table addSubview: row];
        NSTableRowView *looseRow = [[NSTableRowView alloc] initWithFrame: frame];

        CountingTextField *field = [[CountingTextField alloc] initWithFrame: frame];
        [field setStringValue: @"one two three four five six seven eight"];
        NSButton *button = [[NSButton alloc] initWithFrame: frame];

        NSBox *box = [[NSBox alloc] initWithFrame: frame];
        [box setTitle: @"Box"];
        NSTabView *tabs = [[NSTabView alloc] initWithFrame: frame];
        NSColorWell *well = [[NSColorWell alloc] initWithFrame: frame];
        NSTextView *selecting = [[NSTextView alloc] initWithFrame: frame];

        Case cases[] = {
            {"NSTextView setBackgroundColor:", text, nil, ^{ [text setBackgroundColor: red]; }, YES},
            {"NSTextView setDrawsBackground:", plainText, nil, ^{ [plainText setDrawsBackground: YES]; }, YES},
            {"NSClipView setBackgroundColor:", clip, nil, ^{ [clip setBackgroundColor: red]; }, YES},
            {"NSClipView setDrawsBackground:", clip, nil, ^{ [clip setDrawsBackground: YES]; }, NO},
            {"NSScrollView setBackgroundColor:", [scroll contentView], scroll,
             ^{ [scroll setBackgroundColor: red]; }, YES},
            {"NSScrollView setDrawsBackground:", [bareScroll contentView], bareScroll,
             ^{ [bareScroll setDrawsBackground: YES]; }, NO},
            {"NSTableView setUsesAlternatingRowBackgroundColors:", table, nil,
             ^{ [table setUsesAlternatingRowBackgroundColors: YES];
                [table setUsesAlternatingRowBackgroundColors: NO]; }, NO},
            {"NSTableView setBackgroundColor:", table, nil, ^{ [table setBackgroundColor: red]; }, YES},
            {"NSTableView setGridColor:", table, nil, ^{ [table setGridColor: red]; }, NO},
            {"NSTableView setDrawsGrid:", table, nil, ^{ [table setDrawsGrid: YES]; }, NO},
            {"NSTableRowView setBackgroundColor: in a table", row, table, ^{ [row setBackgroundColor: red]; }, NO},
            {"NSTableRowView setBackgroundColor:", looseRow, nil, ^{ [looseRow setBackgroundColor: red]; }, YES},
            {"NSTextField setLineBreakMode:", field, nil,
             ^{ [field setLineBreakMode: NSLineBreakByTruncatingTail]; }, NO},
            {"NSButton setImageScaling:", button, nil, ^{ [button setImageScaling: NSImageScaleNone]; }, NO},
            {"NSBox setTitleFont:", box, nil, ^{ [box setTitleFont: [NSFont systemFontOfSize: 18]]; }, NO},
            {"NSTabView setFont:", tabs, nil, ^{ [tabs setFont: [NSFont systemFontOfSize: 18]]; }, NO},
            {"NSColorWell setBordered:", well, nil, ^{ [well setBordered: NO]; }, NO},
            {"NSTextView setSelectedTextAttributes:", selecting, nil,
             ^{ [selecting setSelectedTextAttributes:
                        [NSDictionary dictionaryWithObject: red forKey: NSBackgroundColorAttributeName]]; }, NO},
        };

        for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            Case c = cases[i];
            int before = field->invalidations;
            [c.view setNeedsDisplay: NO];
            [c.other setNeedsDisplay: NO];
            c.set();
            if (![c.view needsDisplay] || (c.other != nil && ![c.other needsDisplay])) {
                fprintf(stderr, "FAIL (Darling-only): %s does not mark for display (view %d, other %d)\n", c.name,
                        [c.view needsDisplay], [c.other needsDisplay]);
                failures++;
            }
            if (c.view == field && field->invalidations == before) {
                fprintf(stderr, "FAIL (Darling-only): %s keeps the intrinsic size\n", c.name);
                failures++;
            }
            if (c.pixel && !isRed(c.view)) {
                fprintf(stderr, "FAIL: %s is not drawn\n", c.name);
                failures++;
            }
        }

        int invalidations = field->invalidations;
        [field setLineBreakMode: NSLineBreakByTruncatingTail];
        if (field->invalidations != invalidations) {
            fprintf(stderr, "FAIL (Darling-only): an unchanged line break mode invalidates the intrinsic size\n");
            failures++;
        }

        // A row view colour that is set again, as from a drawing hook, does not ask for another pass.
        [looseRow setNeedsDisplay: NO];
        [looseRow setBackgroundColor: red];
        if ([looseRow needsDisplay]) {
            fprintf(stderr, "FAIL (Darling-only): an unchanged row view colour marks for display\n");
            failures++;
        }

        // A row view colour that was read stays usable after another one is set (manual reference counting).
        @autoreleasepool {
            [looseRow setBackgroundColor: [NSColor colorWithDeviceRed: 0.25 green: 0.5 blue: 0.75 alpha: 1]];
        }
        NSColor *held = [looseRow backgroundColor];
        [looseRow setBackgroundColor: red];
        if ([held greenComponent] != 0.5) {
            fprintf(stderr, "FAIL: a row view colour read before a set is gone\n");
            failures++;
        }

        printf("%s (%d failures)\n", failures ? "FAILED" : "PASS", failures);
        fflush(stdout);
        _exit(failures ? 1 : 0);
    }
}
