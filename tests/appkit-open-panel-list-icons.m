// Copyright (C) 2026 Lubos Dolezel
//
// guest test: the file list of an open panel shows an icon before each name (the icon NSWorkspace gives the
// file) and, in the Kind column, the description of the entry's type as NSWorkspace gives it, with the generic
// folder, application and document texts only for a type it has no description for. Before, the name column
// was a text-only cell, and every directory (a package too) read "Folder".
// The checks look at what Darling draws and sets: macOS draws the icon in a private cell class, so the cell
// checks are skipped there.
//
// Build: clang -framework AppKit appkit-open-panel-list-icons.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void collect(NSView *view, Class cls, NSMutableArray *out) {
    if ([view isKindOfClass: cls])
        [out addObject: view];
    for (NSView *sub in [view subviews])
        collect(sub, cls, out);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        NSString *root = [[NSTemporaryDirectory() stringByResolvingSymlinksInPath]
                stringByAppendingPathComponent: [NSString stringWithFormat: @"openpanel-icons-%d", getpid()]];
        NSArray *names = @[ @"Project.xcodeproj", @"a.txt", @"folder" ];
        [fm createDirectoryAtPath: [root stringByAppendingPathComponent: @"Project.xcodeproj"]
                withIntermediateDirectories: YES attributes: nil error: nil];
        [fm createDirectoryAtPath: [root stringByAppendingPathComponent: @"folder"]
                withIntermediateDirectories: YES attributes: nil error: nil];
        [@"x" writeToFile: [root stringByAppendingPathComponent: @"a.txt"] atomically: NO
                 encoding: NSUTF8StringEncoding error: nil];

        NSOpenPanel *panel = [NSOpenPanel openPanel];
        [panel setDirectoryURL: [NSURL fileURLWithPath: root isDirectory: YES]];
        [panel setCanChooseDirectories: YES];
        [panel beginWithCompletionHandler: ^(NSModalResponse r) {}];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];

        NSMutableArray *outlines = [NSMutableArray array];
        collect([panel contentView], [NSOutlineView class], outlines);
        NSOutlineView *list = [outlines firstObject];
        CHECK(list != nil && [list numberOfRows] == 3);
        if (list == nil || [list numberOfRows] != 3)
            return 1;

        // Darling's own list class: the cell checks apply to it only (macOS draws the icons in private classes)
        BOOL darling = [NSStringFromClass([list class]) isEqualToString: @"_NSSavePanelListView"];
        CHECK(darling || ![NSStringFromClass([list class]) hasPrefix: @"_NSSavePanel"]);
        NSTableColumn *nameColumn = [list tableColumnWithIdentifier: @"name"];
        NSTableColumn *kindColumn = [list tableColumnWithIdentifier: @"kind"];
        CHECK(nameColumn != nil && kindColumn != nil);

        for (NSInteger row = 0; row < 3; row++) {
            NSURL *url = [list itemAtRow: row];
            NSString *path = [url path];
            NSString *name = [url lastPathComponent];
            CHECK([names containsObject: name]);

            // the Kind column: the description of the type
            NSString *kind = [[list dataSource] outlineView: list objectValueForTableColumn: kindColumn byItem: url];
            NSString *type = [workspace typeOfFile: path error: NULL];
            NSString *description = type != nil ? [workspace localizedDescriptionForType: type] : nil;
            printf("%s: type %s, description %s, kind %s\n", [name UTF8String], [type UTF8String],
                   [description UTF8String], [kind UTF8String]);
            CHECK([kind length] > 0);
            if ([description length] > 0)
                CHECK([kind isEqual: description]);

            // the name column's cell carries the file's icon once the table is about to draw it
            NSCell *cell = [list preparedCellAtColumn: 0 row: row];
            [[list delegate] outlineView: list willDisplayCell: cell forTableColumn: nameColumn item: url];
            if (darling) {
                CHECK([cell respondsToSelector: @selector(icon)]);
                NSImage *icon = [cell respondsToSelector: @selector(icon)] ? [cell performSelector: @selector(icon)] : nil;
                CHECK(icon != nil);
                CHECK(icon == [(id) [list dataSource] iconOfEntry: url]);
            }
        }

        // what is drawn: the first thing in the row is the icon's square (dense, 16 points wide), then a gap
        // before the name starts; a name drawn from the cell's edge has no such gap
        NSRect row = [list rectOfRow: 2];
        NSBitmapImageRep *rep = [list bitmapImageRepForCachingDisplayInRect: [list bounds]];
        [list deselectAll: nil];
        [list cacheDisplayInRect: [list bounds] toBitmapImageRep: rep];
        CGFloat scale = [rep pixelsWide] / NSWidth([list bounds]);
        // the row's own background (rows alternate): the pixel at the row's left edge, where nothing is drawn.
        // The icons are pale, so a pixel counts as drawn when it differs by more than 0.02 in a component.
        NSColor *background = [[rep colorAtX: (int) ((NSMinX(row) + 1) * scale) y: (int) (NSMidY(row) * scale)]
                colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        // pixels of the row's x range [from, to) (points from the row's left edge) that differ from the background
        int (^differing)(CGFloat, CGFloat) = ^int(CGFloat from, CGFloat to) {
            int count = 0;
            for (int x = (int) ((NSMinX(row) + from) * scale); x < (int) ((NSMinX(row) + to) * scale); x++)
                for (int y = (int) (NSMinY(row) * scale); y < (int) (NSMaxY(row) * scale); y++) {
                    NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                    if (fabs([c redComponent] - [background redComponent]) > 0.02 ||
                        fabs([c greenComponent] - [background greenComponent]) > 0.02 ||
                        fabs([c blueComponent] - [background blueComponent]) > 0.02)
                        count++;
                }
            return count;
        };
        CGFloat first = -1;
        for (CGFloat x = 0; x < 120 && first < 0; x += 1.0 / scale)
            if (differing(x, x + 1.0 / scale) > 0)
                first = x;
        printf("first drawn column at %.1f points\n", first);
        CHECK(first >= 0);
        if (first >= 0) {
            CHECK(differing(first, first + 14) > 60);              // the icon
            // an empty run of 3 points after the icon, before the name; letters of a name leave no such gap
            BOOL gap = NO;
            for (CGFloat x = first + 14; x + 3 <= first + 32 && !gap; x += 1.0 / scale)
                gap = differing(x, x + 3) == 0;
            CHECK(gap);
        }

        [panel cancel: nil];
        [fm removeItemAtPath: root error: nil];
    }
    if (failures == 0)
        printf("PASS appkit-open-panel-list-icons\n");
    return failures != 0;
}
