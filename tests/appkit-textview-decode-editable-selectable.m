// Copyright (C) 2026 Lubos Dolezel
//
// Contract: a text view decoded from a keyed archive (as every text view loaded from a nib is) takes the editable
// and selectable bits of the shared data's NSFlags (selectable 0x1, editable 0x2) exactly as archived. Decoding does
// not apply the coupling of the setters: NSFlags 0x2 (editable, not selectable) decodes as editable and not
// selectable. Expected values are the read-backs observed on macOS 26.1 (tier 2, Mac probe P38, ui-dev/runs/
// p38-textview-decode-flags/p38-out.txt, rows "B1" and "B2": NSFlags low two bits 0/1/2/3 read back ed=0 sel=0, ed=0 sel=1,
// ed=1 sel=0, ed=1 sel=1, with and without a text container).
// No display needed. No ARC. Prints PASS/FAIL lines, then PASS or FAIL.
#import <AppKit/AppKit.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static id uid(int n) { return @{@"CF$UID": @(n)}; }

// A text view archive with no text network: the shared data and the flags are what the contract is about.
static NSTextView *decodeTextView(int sharedFlags) {
    NSDictionary *archive = @{
        @"$archiver": @"NSKeyedArchiver", @"$version": @100000,
        @"$top": @{@"root": uid(1)},
        @"$objects": @[
            @"$null",
            @{@"$class": uid(3), @"NSTVFlags": @0, @"NSSharedData": uid(2)},
            @{@"$class": uid(4), @"NSFlags": @(sharedFlags)},
            @{@"$classname": @"NSTextView", @"$classes": @[@"NSTextView", @"NSText", @"NSView", @"NSResponder", @"NSObject"]},
            @{@"$classname": @"NSTextViewSharedData", @"$classes": @[@"NSTextViewSharedData", @"NSObject"]},
        ],
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList: archive
                                                              format: NSPropertyListXMLFormat_v1_0
                                                             options: 0
                                                               error: NULL];
    return [NSKeyedUnarchiver unarchiveObjectWithData: data];
}

static const struct {
    int flags;           // NSFlags: bit 0 selectable, bit 1 editable
    int editable, selectable;
} rows[] = {
    {0x3, 1, 1}, // P38 B2 NSFlags=0x3: ed=1 sel=1
    {0x2, 1, 0}, // P38 B2 NSFlags=0x2: ed=1 sel=0 (a pair the setters cannot make; decoded as archived)
    {0x1, 0, 1}, // P38 B2 NSFlags=0x1: ed=0 sel=1
    {0x0, 0, 0}, // P38 B2 NSFlags=0x0: ed=0 sel=0
};

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        for (size_t i = 0; i < sizeof rows / sizeof rows[0]; i++) {
            char line[160];
            NSTextView *view = decodeTextView(rows[i].flags);
            snprintf(line, sizeof line, "NSFlags %#x decodes to editable %d selectable %d (want %d %d)", rows[i].flags,
                     view ? [view isEditable] : -1, view ? [view isSelectable] : -1, rows[i].editable,
                     rows[i].selectable);
            expect(view != nil && [view isEditable] == rows[i].editable && [view isSelectable] == rows[i].selectable,
                   line);
        }
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
