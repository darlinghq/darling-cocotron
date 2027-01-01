// CFLAGS: -framework Foundation -framework AppKit
//
// A button made in code dims its image when disabled; switch and radio buttons do not (documented for
// imageDimsWhenDisabled). An archived value is kept.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

// The highest alpha of the button's render
static CGFloat ink(NSButton *button)
{
    NSBitmapImageRep *rep = [button bitmapImageRepForCachingDisplayInRect: [button bounds]];
    CGFloat most = 0;

    [button cacheDisplayInRect: [button bounds] toBitmapImageRep: rep];
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
        for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
            most = MAX(most, [[rep colorAtX: x y: y] alphaComponent]);
    return most;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
        [image lockFocus];
        [[NSColor blackColor] set];
        NSRectFill(NSMakeRect(0, 0, 16, 16));
        [image unlockFocus];
        [image setTemplate: YES];

        NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 32, 32)] autorelease];
        expect([[button cell] imageDimsWhenDisabled], "a button made with a frame dims its image");
        [button setBordered: NO];
        [button setImagePosition: NSImageOnly];
        [button setImage: image];
        CGFloat enabled = ink(button);
        [button setEnabled: NO];
        CGFloat disabled = ink(button);
        expect(enabled > 0.3 && disabled < enabled * 0.75, "the disabled button's image is lighter");

        NSButtonCell *text = [[[NSButtonCell alloc] initTextCell: @"t"] autorelease];
        NSButtonCell *pictured = [[[NSButtonCell alloc] initImageCell: image] autorelease];
        expect([text imageDimsWhenDisabled] && [pictured imageDimsWhenDisabled], "both kinds of cell dim");

        [pictured setButtonType: NSSwitchButton];
        expect(![pictured imageDimsWhenDisabled], "a switch does not dim its image");
        [pictured setButtonType: NSRadioButton];
        expect(![pictured imageDimsWhenDisabled], "a radio button does not dim its image");
        [pictured setButtonType: NSMomentaryPushInButton];
        expect([pictured imageDimsWhenDisabled], "a push button dims again");

        [text setImageDimsWhenDisabled: NO];
        NSButtonCell *decoded = [NSKeyedUnarchiver
                unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: text]];
        expect(decoded != nil && ![decoded imageDimsWhenDisabled], "an archived NO stays NO");
    }
    if (failures)
        printf("FAILED %d\n", failures);
    else
        puts("ALL PASSED");
    return failures ? 1 : 0;
}
