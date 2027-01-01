// Copyright (C) 2026 Lubos Dolezel
//
// An image resource whose extension is written in capitals is found by its name, as on macOS with its case-insensitive file
// system. Prints PASS, or the failures with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"capital-extension-%d.bundle", getpid()]];
        NSString *resources = [directory stringByAppendingPathComponent: @"Contents/Resources"];
        [[NSFileManager defaultManager] createDirectoryAtPath: resources withIntermediateDirectories: YES
                                                   attributes: nil error: NULL];
        NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 4, 4)] autorelease];
        [[view dataWithPDFInsideRect: [view bounds]]
                writeToFile: [resources stringByAppendingPathComponent: @"shape_Template.PDF"] atomically: NO];

        NSBundle *bundle = [NSBundle bundleWithPath: directory];
        BOOL found = [bundle pathForImageResource: @"shape_Template"] != nil &&
                     [[bundle imageForResource: @"shape_Template"] isValid];
        [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
        printf(found ? "PASS\n" : "FAIL the image is not found\n");
        return !found;
    }
}
