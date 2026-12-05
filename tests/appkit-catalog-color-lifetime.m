// Copyright (C) 2026 Lubos Dolezel
//
// Catalog colors are destroyed and freed when their last reference goes (-dealloc ends in NSDeallocateObject):
// creating, copying, converting, archiving and releasing them, and drawing with the system colors, leave no
// color in use after it was freed. Run with MallocScribble=1 so that a use after free fails at once.
// Needs a display. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
static int failures;
#define CHECK(c, m) do { if (!(c)) { printf("FAIL %s\n", m); failures++; } } while (0)
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSColor *base = [NSColor colorWithCalibratedRed: 0.1 green: 0.2 blue: 0.3 alpha: 1];
        for (int i = 0; i < 2000; i++) {
            @autoreleasepool {
                NSString *name = [NSString stringWithFormat: @"c%d", i % 7];
                NSColorList *list = [NSColorList colorListNamed: @"LifetimeTest"];
                if (list == nil) list = [[NSColorList alloc] initWithName: @"LifetimeTest"];
                [list setColor: base forKey: name];
                NSColor *c = [NSColor colorWithCatalogName: @"LifetimeTest" colorName: name];
                if (c == nil) c = [NSColor colorWithCatalogName: @"System" colorName: @"controlColor"];
                CHECK(c != nil, "catalog color");
                CHECK([[c colorSpaceName] isEqualToString: NSNamedColorSpace], "a catalog color is in the named color space");
                NSColor *d = [c copy];
                CHECK([d isEqual: c], "copy equal");
                [d release];
                NSColor *s = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                CHECK(s != nil, "convertible");
                [c description];
                NSData *a = [NSKeyedArchiver archivedDataWithRootObject: c requiringSecureCoding: NO error: NULL];
                NSColor *u = a ? [NSKeyedUnarchiver unarchivedObjectOfClass: [NSColor class] fromData: a error: NULL] : nil;
                (void) u;
            }
        }
        NSColor *sys[] = { [NSColor controlColor], [NSColor controlTextColor], [NSColor windowBackgroundColor],
            [NSColor selectedTextBackgroundColor], [NSColor textColor], [NSColor gridColor], [NSColor highlightColor],
            [NSColor controlBackgroundColor], [NSColor secondarySelectedControlColor], [NSColor labelColor],
            [NSColor linkColor], [NSColor separatorColor], [NSColor keyboardFocusIndicatorColor] };
        for (int round = 0; round < 500; round++) {
            @autoreleasepool {
                for (size_t i = 0; i < sizeof sys / sizeof *sys; i++) {
                    NSColor *c = sys[i];
                    NSColor *rgb = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                    (void) rgb; [c description]; [c copy];
                }
                NSColor *n = [NSColor colorWithCatalogName: @"System" colorName: @"controlColor"];
                (void) [n colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                (void) [NSColor controlHighlightColor];
            }
        }
        NSImage *img = [[NSImage alloc] initWithSize: NSMakeSize(64, 64)];
        for (int i = 0; i < 200; i++) {
            [img lockFocus];
            [[NSColor controlColor] set]; NSRectFill(NSMakeRect(0, 0, 64, 64));
            [[NSColor controlTextColor] set]; [@"x" drawAtPoint: NSMakePoint(2, 2) withAttributes: nil];
            NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(4, 4, 40, 40)];
            [NSGraphicsContext saveGraphicsState]; [p addClip]; [[NSColor selectedTextBackgroundColor] setFill]; [p fill];
            [NSGraphicsContext restoreGraphicsState];
            [img unlockFocus];
        }
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
