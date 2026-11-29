// Copyright (C) 2026 Lubos Dolezel
//
// An alert with showsSuppressionButton set shows a checkbox, "Do not show this message again" by default, under
// the informative text and above an accessory view, in the text column (probe measurements through the public API
// on macOS 10.14: a switch-type NSButton, state off, 18 points tall, the default title above, the same
// suppressionButton object before, during and after the alert runs; its checked state is kept after runModal,
// and clicking it toggles it). The panel is laid out with the public -layout and measured from its window and by
// rendering it; the sheet case shows the alert on a window as a sheet. Needs the window server connection of the
// backend in use (run it with DARLING_APPKIT_BACKEND=x11 and with =wayland). Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static void expectf(BOOL condition, const char *name, const char *what) {
    char text[256];
    snprintf(text, sizeof text, "%s: %s", name, what);
    expect(condition, text);
}

static NSAlert *makeAlert(BOOL informative, BOOL accessory) {
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText: @"Message"];
    if (informative)
        [alert setInformativeText: @"Informative text"];
    [alert addButtonWithTitle: @"OK"];
    [alert addButtonWithTitle: @"Cancel"];
    if (accessory)
        [alert setAccessoryView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 30)] autorelease]];
    [alert setShowsSuppressionButton: YES];
    return alert;
}

// Number of pixels of the view's rendering that differ clearly from the window background colour.
static NSUInteger inkPixels(NSView *content, NSRect rect) {
    NSBitmapImageRep *rep = [content bitmapImageRepForCachingDisplayInRect: [content bounds]];
    [content cacheDisplayInRect: [content bounds] toBitmapImageRep: rep];
    NSInteger height = [rep pixelsHigh], width = [rep pixelsWide];
    CGFloat scale = (CGFloat) width / NSWidth([content bounds]);
    NSColor *background = [rep colorAtX: width - 2 y: height - 2];
    NSUInteger count = 0;
    NSInteger x0 = MAX(0, (NSInteger) (NSMinX(rect) * scale)), x1 = MIN(width, (NSInteger) (NSMaxX(rect) * scale));
    // Cocoa view coordinates are flipped against the bitmap rows for a non-flipped content view.
    NSInteger y0 = MAX(0, (NSInteger) ((NSHeight([content bounds]) - NSMaxY(rect)) * scale));
    NSInteger y1 = MIN(height, (NSInteger) ((NSHeight([content bounds]) - NSMinY(rect)) * scale));
    if ([content isFlipped]) {
        y0 = MAX(0, (NSInteger) (NSMinY(rect) * scale));
        y1 = MIN(height, (NSInteger) (NSMaxY(rect) * scale));
    }
    for (NSInteger y = y0; y < y1; y++)
        for (NSInteger x = x0; x < x1; x++) {
            NSColor *c = [rep colorAtX: x y: y];
            if (c == nil)
                continue;
            CGFloat d = fabs([c redComponent] - [background redComponent]) + fabs([c greenComponent] - [background greenComponent]) +
                        fabs([c blueComponent] - [background blueComponent]);
            if (d > 0.3)
                count++;
        }
    return count;
}

// The checkbox rendered on its own, as bytes.
static NSData *render(NSView *view) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    return [NSData dataWithBytes: [rep bitmapData] length: [rep bytesPerRow] * [rep pixelsHigh]];
}

static void checkAlert(NSAlert *alert, const char *name, BOOL informative, BOOL accessory) {
    NSButton *box = [alert suppressionButton];
    [alert layout];
    NSView *content = [[alert window] contentView];
    NSRect panel = [content bounds];
    NSRect f = [box frame];

    expectf([box isKindOfClass: [NSButton class]] && box == [alert suppressionButton], name, "suppressionButton is a stable NSButton");
    expectf([[box superview] isEqual: content], name, "the checkbox is in the alert's content view");
    expectf(!isnan(f.origin.x) && !isnan(f.origin.y) && !isnan(f.size.width) && !isnan(f.size.height), name,
            "the checkbox frame has no NaN");
    expectf(NSContainsRect(panel, f), name, "the checkbox is inside the panel");
    expectf(NSMinX(f) >= 104 && NSMinX(f) <= 106 && NSWidth(f) >= 100, name, "the checkbox is in the text column");
    expectf(NSHeight(f) >= 14 && NSHeight(f) <= 24, name, "the checkbox is about 18 points tall");

    NSButtonCell *cell = [box cell];
    expectf([cell showsStateBy] == NSContentsCellMask && [cell highlightsBy] == NSContentsCellMask, name,
            "it is a checkbox (switch button) and not a push button");
    expectf([box state] == NSControlStateValueOff, name, "it starts unchecked");
    expectf([[box title] isEqualToString: @"Do not show this message again"], name, "the default title");

    NSView *informativeField = nil;
    for (NSView *view in [content subviews]) {
        if ([view isKindOfClass: [NSTextField class]] && view != [alert accessoryView]) {
            if (informativeField == nil || NSMinY([view frame]) < NSMinY([informativeField frame]))
                informativeField = view;
        }
        if ([view isKindOfClass: [NSButton class]] && view != box)
            expectf(NSMinY(f) >= NSMaxY([view frame]), name, "the checkbox is above the alert buttons");
    }
    if (informative)
        expectf(informativeField != nil && NSMaxY(f) <= NSMinY([informativeField frame]) + 0.5, name,
                "the checkbox is below the informative text");
    if (accessory) {
        NSRect a = [[alert accessoryView] frame];
        expectf(NSMinY(f) >= NSMaxY(a), name, "the checkbox is above the accessory view");
        expectf(NSMinY(a) >= 0 && NSMaxY(a) <= NSHeight(panel), name, "the accessory view is inside the panel");
    }

    expectf(inkPixels(content, f) > 20, name, "the checkbox draws something");
    NSData *unchecked = render(box);
    [box setState: NSControlStateValueOn];
    expectf(![render(box) isEqualToData: unchecked], name, "checking the box changes how it is drawn");
    [box setState: NSControlStateValueOff];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        checkAlert(makeAlert(YES, NO), "informative text", YES, NO);
        checkAlert(makeAlert(NO, NO), "no informative text", NO, NO);
        checkAlert(makeAlert(YES, YES), "accessory view", YES, YES);

        // Turning the checkbox off removes it again, and a different title is shown as given.
        NSAlert *toggled = makeAlert(YES, NO);
        [toggled layout];
        [toggled setShowsSuppressionButton: NO];
        [toggled layout];
        expect([[toggled suppressionButton] superview] == nil && ![toggled showsSuppressionButton],
               "without showsSuppressionButton the checkbox is not in the panel");
        NSAlert *plain = [[[NSAlert alloc] init] autorelease];
        [plain addButtonWithTitle: @"OK"];
        [plain layout];
        expect([[plain suppressionButton] superview] == nil, "an alert without the option has no checkbox in its panel");
        NSAlert *titled = makeAlert(YES, NO);
        [[titled suppressionButton] setTitle: @"Do not ask again"];
        [titled layout];
        expect([[[titled suppressionButton] title] isEqualToString: @"Do not ask again"] &&
                       inkPixels([[titled window] contentView], [[titled suppressionButton] frame]) > 20,
               "a custom title is kept and drawn");

        // The same button object keeps its state through runModal, and clicking it toggles it.
        NSAlert *modal = makeAlert(YES, NO);
        NSButton *box = [modal suppressionButton];
        __block BOOL clicked = NO;
        NSTimer *timer = [NSTimer timerWithTimeInterval: 0.5 repeats: NO block: ^(NSTimer *t) {
            [box performClick: nil];
            clicked = [box state] == NSControlStateValueOn;
            [[[modal buttons] objectAtIndex: 0] performClick: nil];
        }];
        [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
        NSModalResponse response = [modal runModal];
        expect(response == NSAlertFirstButtonReturn, "runModal returns the clicked button");
        expect(clicked, "clicking the checkbox while the alert runs checks it");
        expect([modal suppressionButton] == box && [box state] == NSControlStateValueOn, "the checkbox object and its state survive runModal");

        // As a sheet.
        NSWindow *host = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 400)
                                                      styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO] autorelease];
        [host makeKeyAndOrderFront: nil];
        NSAlert *sheet = makeAlert(YES, YES);
        __block BOOL ended = NO;
        [sheet beginSheetModalForWindow: host completionHandler: ^(NSModalResponse r) { ended = YES; }];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.7]];
        NSView *content = [[sheet window] contentView];
        NSButton *sheetBox = [sheet suppressionButton];
        expect([host attachedSheet] == [sheet window], "the alert is shown as a sheet");
        expect([sheetBox superview] == content && NSContainsRect([content bounds], [sheetBox frame]) && !isnan(NSMinY([sheetBox frame])),
               "sheet: the checkbox is in the sheet, inside it");
        expect(inkPixels(content, [sheetBox frame]) > 20, "sheet: the checkbox draws something");
        [sheetBox performClick: nil];
        expect([sheetBox state] == NSControlStateValueOn, "sheet: clicking the checkbox checks it");
        [[[sheet buttons] objectAtIndex: 0] performClick: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.7]];
        expect(ended && [sheetBox state] == NSControlStateValueOn, "sheet: the completion handler ran and the state is kept");
    }
    printf(failures ? "FAILED\n" : "ALL PASSED\n");
    return failures != 0;
}
