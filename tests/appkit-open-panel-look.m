// Copyright (C) 2026 Lubos Dolezel
//
// The look of the controls of an open panel:
//  - the back and forward buttons show the chevron images of NSImageNameGoBackTemplate and NSImageNameGoForwardTemplate
//    and no text;
//  - the Options button that discloses an accessory view is a momentary push button: it stays in the off state while
//    the view is disclosed, so that it is not drawn as the default button, which is the Open button;
//  - the sidebar rows start with an icon: the pixels of the icon's square differ from the sidebar's background.
// Needs a display.
#import <AppKit/AppKit.h>
#include <stdio.h>

// accessoryViewDisclosed is declared by the newer AppKit headers only.
@interface NSObject (AccessoryViewDisclosedTest)
- (BOOL) isAccessoryViewDisclosed;
@end

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void collect(NSView *view, Class cls, NSMutableArray *out) {
    if ([view isKindOfClass: cls])
        [out addObject: view];
    for (NSView *sub in [view subviews])
        collect(sub, cls, out);
}

static NSArray *viewsOf(NSWindow *window, Class cls) {
    NSMutableArray *out = [NSMutableArray array];
    collect([window contentView], cls, out);
    return out;
}

static NSButton *buttonTitled(NSWindow *window, NSString *title) {
    for (NSButton *button in viewsOf(window, [NSButton class]))
        if ([[button title] isEqual: title])
            return button;
    return nil;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        NSView *accessory = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 40)] autorelease];
        [panel setAccessoryView: accessory];
        [panel beginWithCompletionHandler: ^(NSModalResponse r) {}];
        spin(0.5);

        // the navigation buttons: a chevron image, no text
        NSImage *back = [NSImage imageNamed: NSImageNameGoBackTemplate];
        NSImage *forward = [NSImage imageNamed: NSImageNameGoForwardTemplate];
        CHECK(back != nil && forward != nil);
        int found = 0;
        for (NSButton *button in viewsOf(panel, [NSButton class])) {
            if ([button action] == NSSelectorFromString(@"goBack:")) {
                CHECK([button image] == back);
                CHECK([[button title] length] == 0);
                CHECK([button imagePosition] == NSImageOnly);
                found++;
            } else if ([button action] == NSSelectorFromString(@"goForward:")) {
                CHECK([button image] == forward);
                CHECK([[button title] length] == 0);
                found++;
            }
        }
        CHECK(found == 2);

        // the Options button
        NSButton *options = buttonTitled(panel, @"Options");
        CHECK(options != nil);
        if (options != nil) {
            [options performClick: nil];
            spin(0.3);
            CHECK([(id) panel isAccessoryViewDisclosed]);
            CHECK([options state] == NSOffState);
            CHECK([[options keyEquivalent] length] == 0);
            [options performClick: nil];
            spin(0.3);
            CHECK(![(id) panel isAccessoryViewDisclosed]);
        }
        NSButton *open = buttonTitled(panel, @"Open");
        CHECK(open != nil && [[open keyEquivalent] isEqual: @"\r"]);

        // the sidebar: an icon before the first row's name, none text-coloured before the name itself
        NSTableView *sidebar = nil;
        for (NSTableView *table in viewsOf(panel, [NSTableView class]))
            if (![table isKindOfClass: [NSOutlineView class]])
                sidebar = table;
        CHECK(sidebar != nil && [sidebar numberOfRows] > 1);
        if (sidebar != nil && [sidebar numberOfRows] > 1) {
            [sidebar deselectAll: nil];
            NSRect row = [sidebar rectOfRow: 1];
            NSBitmapImageRep *rep = [sidebar bitmapImageRepForCachingDisplayInRect: [sidebar bounds]];
            [sidebar cacheDisplayInRect: [sidebar bounds] toBitmapImageRep: rep];
            CGFloat scale = [rep pixelsWide] / NSWidth([sidebar bounds]);
            NSColor *background = [[sidebar backgroundColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            // pixels of the row's columns [from, to) points that differ from the background
            int (^differing)(CGFloat, CGFloat) = ^int(CGFloat from, CGFloat to) {
                int count = 0;
                for (int x = (int) ((NSMinX(row) + from) * scale); x < (int) ((NSMinX(row) + to) * scale); x++)
                    for (int y = (int) (NSMinY(row) * scale); y < (int) (NSMaxY(row) * scale); y++) {
                        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                        if (fabs([c redComponent] - [background redComponent]) > 0.05 ||
                            fabs([c greenComponent] - [background greenComponent]) > 0.05 ||
                            fabs([c blueComponent] - [background blueComponent]) > 0.05)
                            count++;
                    }
                return count;
            };
            CHECK(differing(6, 22) > 20);      // the icon's square
            CHECK(differing(2, 6) == 0);       // where the name started before the icon: nothing now
            CHECK(differing(24, 26) == 0);     // the gap before the name: no text started yet
        }
        [panel cancel: nil];
    }
    puts(failures ? "FAILED" : "PASSED");
    return failures != 0;
}
