// CFLAGS: -framework Foundation -framework AppKit
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// guest test: in the file list of an open panel the Kind column is wide enough for a long kind text, grows with
// the panel up to its maximum, and the columns are not wider than the list.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define expect(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString *longKind(id self, SEL _cmd, NSString *type) {
    return @"Adobe digital negative image";
}

static NSOutlineView *findList(NSView *view) {
    if ([view isKindOfClass: [NSOutlineView class]])
        return (NSOutlineView *) view;
    for (NSView *sub in [view subviews]) {
        NSOutlineView *found = findList(sub);
        if (found != nil)
            return found;
    }
    return nil;
}

static void expectColumnsFit(NSOutlineView *list) {
    CGFloat total = 0;
    for (NSTableColumn *column in [list tableColumns])
        total += [column width] + [list intercellSpacing].width;
    CGFloat available = NSWidth([[list superview] bounds]);
    printf("list %.1f wide, columns %.1f, kind %.1f\n", available, total,
           [[list tableColumnWithIdentifier: @"kind"] width]);
    expect(total <= available + 0.5);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        // A fixed long text, whatever types the system knows. The shared workspace is a subclass with its own method.
        Method describe = class_getInstanceMethod([[NSWorkspace sharedWorkspace] class],
                                                  @selector(localizedDescriptionForType:));
        IMP original = method_setImplementation(describe, (IMP) longKind);
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *root = [[NSTemporaryDirectory() stringByResolvingSymlinksInPath]
                stringByAppendingPathComponent: [NSString stringWithFormat: @"openpanel-kind-%d", getpid()]];
        [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: nil];
        [@"x" writeToFile: [root stringByAppendingPathComponent: @"a.txt"] atomically: NO
                 encoding: NSUTF8StringEncoding error: nil];

        NSOpenPanel *panel = [NSOpenPanel openPanel];
        [panel setDirectoryURL: [NSURL fileURLWithPath: root isDirectory: YES]];
        [panel beginWithCompletionHandler: ^(NSModalResponse r) {}];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];

        NSOutlineView *list = findList([panel contentView]);
        expect(list != nil && [list numberOfRows] == 1);
        if (list == nil || [list numberOfRows] != 1)
            return 1;

        NSInteger kind = [list columnWithIdentifier: @"kind"];
        NSCell *cell = [list preparedCellAtColumn: kind row: 0];
        expect([[cell stringValue] isEqual: longKind(nil, NULL, nil)]);
        // whether the text fits depends on the font, so show what was measured
        printf("kind cell %.1f wide in a frame of %.1f, font %s %.1f\n", [cell cellSize].width,
               NSWidth([list frameOfCellAtColumn: kind row: 0]), [[[cell font] fontName] UTF8String],
               [[cell font] pointSize]);
        expect([cell cellSize].width <= NSWidth([list frameOfCellAtColumn: kind row: 0]));
        expectColumnsFit(list);

        NSTableColumn *kindColumn = [list tableColumnWithIdentifier: @"kind"];
        CGFloat start = [kindColumn width];
        NSSize size = [[panel contentView] frame].size;
        [panel setContentSize: NSMakeSize(size.width + 440, size.height)];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
        expect([kindColumn width] > start);
        expect([kindColumn width] <= 260);
        expectColumnsFit(list);
        CGFloat total = 0;
        for (NSTableColumn *column in [list tableColumns])
            total += [column width] + [list intercellSpacing].width;
        expect(total >= NSWidth([[list superview] bounds]) - 1);

        [panel setContentSize: size];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
        expectColumnsFit(list);
        expect([kindColumn width] >= 140);

        [panel cancel: nil];
        [fm removeItemAtPath: root error: nil];
        method_setImplementation(describe, original);
    }
    if (failures == 0)
        printf("PASS appkit-open-panel-kind-column-width\n");
    return failures != 0;
}
