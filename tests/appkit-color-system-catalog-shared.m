// Copyright (C) 2026 Lubos Dolezel
//
// The colors of the System catalog are shared instances that live as long as the process: every call for a name
// answers the same object, +colorWithCatalogName:@"System" colorName: answers the object of the class method, and
// an object kept without a retain is still valid after the autorelease pools it was obtained in have drained.
// See the QUIRK comment in AppKit/NSColor.subproj/NSColor_catalog.m. Run with MallocScribble=1 so that a use after
// free fails at once. Build without ARC: clang -framework AppKit appkit-color-system-catalog-shared.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

int main(void) {
    SEL names[] = { @selector(controlTextColor), @selector(disabledControlTextColor), @selector(textColor),
                    @selector(headerTextColor), @selector(controlColor), @selector(windowBackgroundColor),
                    @selector(selectedTextBackgroundColor), @selector(labelColor), @selector(gridColor),
                    @selector(keyboardFocusIndicatorColor), @selector(controlBackgroundColor),
                    @selector(selectedControlTextColor), @selector(textBackgroundColor) };
    const int count = sizeof(names) / sizeof(names[0]);
    NSColor *kept[sizeof(names) / sizeof(names[0])];
    NSString *described[sizeof(names) / sizeof(names[0])];
    // Before any pool exists (as from a static initializer), and then inside one
    for (int i = 0; i < count; i++)
        kept[i] = [NSColor performSelector: names[i]];
    @autoreleasepool {
        for (int i = 0; i < count; i++) {
            const char *name = NSStringFromSelector(names[i]).UTF8String;
            CHECK(kept[i] != nil, name);
            CHECK(kept[i] == [NSColor performSelector: names[i]], name);
            CHECK(kept[i] == [NSColor colorWithCatalogName: @"System" colorName: NSStringFromSelector(names[i])], name);
            CHECK([kept[i] type] == NSColorTypeCatalog, name);
            described[i] = [[kept[i] description] copy];
        }
    }
    // churn the autorelease pools and the allocator, then use the objects that were not retained
    for (int i = 0; i < 200; i++) {
        @autoreleasepool {
            for (int j = 0; j < count; j++)
                (void) [[NSColor performSelector: names[j]] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
            (void) [NSColor colorWithCalibratedRed: i / 200.0 green: 0.5 blue: 0.25 alpha: 1.0];
            (void) [[[NSString stringWithFormat: @"%d padding to churn the allocator", i] copy] autorelease];
        }
    }
    @autoreleasepool {
        for (int i = 0; i < count; i++) {
            CHECK([kept[i] type] == NSColorTypeCatalog, "usable after the pools drained");
            CHECK([[kept[i] description] isEqualToString: described[i]], "same color after the pools drained");
            CHECK([kept[i] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]] != nil, "convertible after the pools drained");
        }
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
