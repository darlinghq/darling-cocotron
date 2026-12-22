// NSTextInsertionIndicator's defaults, its drawing in each display mode, blinking, and that a blinking indicator is
// deallocated. What Apple's documentation does not say is marked GUESS. Needs a display. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); failures++; } } while (0)

static int deallocated;
@interface Indicator : NSTextInsertionIndicator
@end
@implementation Indicator
- (void) dealloc {
    deallocated++;
    [super dealloc];
}
@end

// Draws the indicator, 9 points wide, and returns the number of red pixels in the middle row; the first is in *x.
static int redPixels(NSTextInsertionIndicator *indicator, int *x) {
    NSRect bounds = [indicator bounds];
    NSBitmapImageRep *rep = [indicator bitmapImageRepForCachingDisplayInRect: bounds];
    [indicator cacheDisplayInRect: bounds toBitmapImageRep: rep];
    int count = 0;
    for (int i = 0; i < [rep pixelsWide]; i++) {
        NSColor *color = [[rep colorAtX: i y: [rep pixelsHigh] / 2] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
        if ([color alphaComponent] > 0.5 && [color redComponent] > 0.5 && [color greenComponent] < 0.5 && count++ == 0)
            *x = i;
    }
    return count;
}

static void run(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

// Whether the indicator disappears within 2 seconds, four times the blink interval.
static BOOL goesOff(NSTextInsertionIndicator *indicator) {
    int x;
    for (int i = 0; i < 40; i++) {
        run(0.05);
        if (redPixels(indicator, &x) == 0)
            return YES;
    }
    return NO;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    Indicator *indicator = [[Indicator alloc] initWithFrame: NSMakeRect(10, 10, 9, 20)];
    int x = -1;

    CHECK([indicator isKindOfClass: [NSView class]], "it is a view");
    CHECK([indicator automaticModeOptions] == NSTextInsertionIndicatorAutomaticModeOptionsShowEffectsView,
          "the effects view is shown by default");
    CHECK([[indicator color] isEqual: [NSColor textInsertionPointColor]], "the default color");
    CHECK([indicator effectsViewInserter] == nil, "no inserter by default");
    CHECK([indicator displayMode] == NSTextInsertionIndicatorDisplayModeAutomatic, "GUESS: automatic by default");

    [indicator setColor: [NSColor redColor]];
    CHECK([[indicator color] isEqual: [NSColor redColor]], "the color is kept");
    [indicator setDisplayMode: NSTextInsertionIndicatorDisplayModeVisible];
    CHECK(redPixels(indicator, &x) >= 1 && x >= 3 && x <= 5, "a visible indicator is drawn in the middle");
    [indicator setDisplayMode: NSTextInsertionIndicatorDisplayModeHidden];
    CHECK(redPixels(indicator, &x) == 0, "a hidden indicator is not drawn");

    // Visible right after a move or a resize, then blinking.
    [[window contentView] addSubview: indicator];
    [indicator setDisplayMode: NSTextInsertionIndicatorDisplayModeAutomatic];
    CHECK(redPixels(indicator, &x) >= 1, "an automatic indicator starts visible");
    CHECK(goesOff(indicator), "an automatic indicator blinks");
    [indicator setFrameOrigin: NSMakePoint(20, 10)];
    CHECK(redPixels(indicator, &x) >= 1, "moving the indicator shows it again");
    CHECK(goesOff(indicator), "it blinks again after the move");
    [indicator setFrameSize: NSMakeSize(9, 30)];
    CHECK(redPixels(indicator, &x) >= 1, "resizing the indicator shows it again");
    [indicator setDisplayMode: NSTextInsertionIndicatorDisplayModeVisible];
    CHECK(!goesOff(indicator), "a visible indicator does not blink");

    [indicator setColor: nil];
    CHECK([[indicator color] isEqual: [NSColor textInsertionPointColor]], "nil gives the default color");
    __block int calls = 0;
    [indicator setEffectsViewInserter: ^(NSView *view) {
        calls++;
    }];
    [indicator effectsViewInserter](indicator);
    CHECK(calls == 1, "the inserter is kept");

    // The timer stops when the indicator leaves the window, so that it is deallocated.
    [indicator setDisplayMode: NSTextInsertionIndicatorDisplayModeAutomatic];
    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
    [indicator removeFromSuperview];
    [indicator release];
    [inner drain];
    [pool drain];
    CHECK(deallocated == 1, "the indicator is deallocated");

    printf(failures ? "FAILED\n" : "OK\n");
    return failures ? 1 : 0;
}
