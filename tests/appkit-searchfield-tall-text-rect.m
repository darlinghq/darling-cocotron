// CFLAGS: -framework Foundation -framework AppKit
//
// A search field and a text field with a rounded bezel keep the bezel's height in a taller frame and centre it. The text,
// and so the field editor, stays inside the bezel: the bezel's lines are whole while the field is edited. Wrapping text with
// room for two lines, or a font with lines higher than the bezel's inside, keeps the whole frame.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static NSBitmapImageRep *render(NSView *view)
{
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];

    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    return rep;
}

// Whether a row of the two renders is the same between the columns, and shows something
static BOOL sameLine(NSBitmapImageRep *before, NSBitmapImageRep *after, NSInteger y)
{
    for (NSInteger x = 24; x < 150; x++) {
        NSColor *a = [[before colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        NSColor *b = [[after colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];

        if ([a alphaComponent] < 0.05 || fabs([a alphaComponent] - [b alphaComponent]) > 0.02 ||
            fabs([a redComponent] - [b redComponent]) > 0.02)
            return NO;
    }
    return YES;
}

static void checkEditing(NSWindow *window, NSTextField *field, const char *top, const char *bottom)
{
    // a scrollable cell edits in a clip view, as fields from a nib do
    [[field cell] setScrollable: YES];
    [[window contentView] addSubview: field];
    NSBitmapImageRep *before = render(field);
    [window makeFirstResponder: field];
    expect([[field currentEditor] isDescendantOf: field], "the field is edited");
    NSBitmapImageRep *after = render(field);
    // the 22 point bezel of a 28 point field covers rows 3 to 24
    expect(sameLine(before, after, 3), top);
    expect(sameLine(before, after, 24), bottom);
    [window makeFirstResponder: nil];
    [field removeFromSuperview];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSearchField *low = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 180, 22)] autorelease];
        NSSearchField *tall = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 180, 28)] autorelease];
        NSRect of22 = [low rectForSearchTextWhenCentered: NO];
        NSRect of28 = [tall rectForSearchTextWhenCentered: NO];

        expect(NSMinX(of22) == 20 && NSWidth(of22) == 138 && NSMinY(of22) >= 1 && NSMaxY(of22) <= 21,
               "the text of a 22 point search field is inside it");
        expect(NSMinY(of28) >= 4 && NSMaxY(of28) <= 24, "the text of a 28 point search field is inside its bezel");
        expect(NSEqualRects(of28, NSOffsetRect(of22, 0, 3)), "it is the 22 point layout, centred");

        NSTextField *rounded = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 180, 28)] autorelease];
        [rounded setBezelStyle: NSTextFieldRoundedBezel];
        [[rounded cell] setWraps: NO]; // a field made in code wraps
        NSRect interior = [[rounded cell] drawingRectForBounds: [rounded bounds]];
        expect(NSMinY(interior) >= 4 && NSMaxY(interior) <= 24,
               "the text of a 28 point rounded text field is inside its bezel");

        NSSearchField *big = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 180, 32)] autorelease];
        [big setFont: [NSFont systemFontOfSize: 20]];
        NSRect ofBig = [big rectForSearchTextWhenCentered: NO];
        expect(NSMinY(ofBig) <= 3 && NSHeight(ofBig) >= 26, "a 20 point font keeps the whole frame of a 32 point field");

        NSTextField *wrapping = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 180, 60)] autorelease];
        [wrapping setBezelStyle: NSTextFieldRoundedBezel];
        [[wrapping cell] setWraps: YES];
        expect(NSEqualRects([[wrapping cell] drawingRectForBounds: [wrapping bounds]], NSMakeRect(30, 3, 120, 54)),
               "a wrapping rounded field with room for two lines keeps the whole frame");
        [wrapping setFrameSize: NSMakeSize(180, 28)];
        interior = [[wrapping cell] drawingRectForBounds: [wrapping bounds]];
        expect(NSMinY(interior) == 6 && NSHeight(interior) == 16,
               "a wrapping 28 point rounded field takes the bezel's inside");

        NSTextField *small = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 180, 28)] autorelease];
        [small setBezelStyle: NSTextFieldRoundedBezel];
        [[small cell] setControlSize: NSSmallControlSize];
        [small setFont: [NSFont systemFontOfSize: 11]];
        [[small cell] setWraps: NO];
        interior = [[small cell] drawingRectForBounds: [small bounds]];
        expect(NSMinY(interior) == 8 && NSHeight(interior) == 13, "a small rounded field takes the bezel's inside");

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window makeKeyAndOrderFront: nil];
        checkEditing(window, tall, "the top line of an edited search field is whole",
                     "the bottom line of an edited search field is whole");
        checkEditing(window, rounded, "the top line of an edited rounded field is whole",
                     "the bottom line of an edited rounded field is whole");
    }
    if (failures)
        printf("FAILED %d\n", failures);
    else
        puts("ALL PASSED");
    return failures ? 1 : 0;
}
