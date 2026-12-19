/* Copyright (c) 2026 Darling Contributors

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

// Regression test for Go to Folder scrolling a selected file row into view.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static BOOL samePath(NSURL *url, NSString *path) {
    return url != nil && [[[url path] stringByResolvingSymlinksInPath]
                                 isEqual: [path stringByResolvingSymlinksInPath]];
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

static NSOutlineView *listOf(NSWindow *panel) {
    return [viewsOf(panel, [NSOutlineView class]) firstObject];
}

static NSButton *buttonTitled(NSWindow *window, NSString *title) {
    for (NSButton *button in viewsOf(window, [NSButton class]))
        if ([[button title] isEqual: title])
            return button;
    return nil;
}

static void pressKey(NSWindow *panel, NSString *chars, NSString *plain, NSUInteger flags) {
    NSEvent *event = [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: flags
                                     timestamp: 0 windowNumber: [panel windowNumber] context: nil
                                    characters: chars charactersIgnoringModifiers: plain
                                     isARepeat: NO keyCode: 0];
    [panel sendEvent: event];
    spin(0.2);
}

static void goToPath(NSWindow *panel, NSString *typed) {
    pressKey(panel, @"G", @"g", NSCommandKeyMask | NSShiftKeyMask);
    NSWindow *sheet = [panel attachedSheet];
    CHECK(sheet != nil);
    if (sheet == nil)
        return;
    NSTextField *field = nil;
    for (NSTextField *candidate in viewsOf(sheet, [NSTextField class]))
        if ([candidate isEditable])
            field = candidate;
    CHECK(field != nil);
    [field setStringValue: typed];
    NSButton *goButton = buttonTitled(sheet, @"Go");
    CHECK(goButton != nil);
    [goButton performClick: nil];
    spin(0.3);
}

static void makeFile(NSString *path) {
    [@"x" writeToFile: path atomically: NO encoding: NSUTF8StringEncoding error: nil];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *baseTmp = [NSTemporaryDirectory() stringByResolvingSymlinksInPath];
        NSString *root = [baseTmp stringByAppendingPathComponent:
                [NSString stringWithFormat: @"openpanel-goto-scroll-%d", getpid()]];
        CHECK([fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: nil]);
        for (int i = 0; i < 39; i++)
            makeFile([root stringByAppendingPathComponent: [NSString stringWithFormat: @"file-%02d.txt", i]]);
        NSString *targetPath = [root stringByAppendingPathComponent: @"zz-target.txt"];
        NSString *disabledPath = [root stringByAppendingPathComponent: @"zz-disabled.log"];
        makeFile(targetPath);
        makeFile(disabledPath);

        NSOpenPanel *panel = [NSOpenPanel openPanel];
        [panel setDirectoryURL: [NSURL fileURLWithPath: baseTmp isDirectory: YES]];

        __block NSInteger result = -1;
        [panel beginWithCompletionHandler: ^(NSModalResponse r) { result = r; }];
        spin(0.5);
        CHECK([panel isVisible]);

        NSOutlineView *list = listOf(panel);
        CHECK(list != nil);
        if (list == nil) {
            [fm removeItemAtPath: root error: nil];
            return 1;
        }

        // Navigating to a file below the fold selects it and scrolls its row into the visible rect.
        goToPath(panel, targetPath);
        CHECK([panel attachedSheet] == nil);
        CHECK(samePath([panel directoryURL], root));
        NSInteger targetRow = [list selectedRow];
        CHECK(targetRow >= 0);
        if (targetRow >= 0) {
            CHECK([[[list itemAtRow: targetRow] lastPathComponent] isEqual: @"zz-target.txt"]);
            NSRect rowRect = [list rectOfRow: targetRow];
            NSRect visRect = [list visibleRect];
            if (!(NSHeight(visRect) > 0 && NSContainsRect(visRect, rowRect))) {
                fprintf(stderr, "FAIL: row %ld rect={{%.1f,%.1f},{%.1f,%.1f}} not within visibleRect={{%.1f,%.1f},{%.1f,%.1f}}\n",
                        (long) targetRow,
                        rowRect.origin.x, rowRect.origin.y, rowRect.size.width, rowRect.size.height,
                        visRect.origin.x, visRect.origin.y, visRect.size.width, visRect.size.height);
                failures++;
            }
        }

        // Navigating to a disabled file changes folder without selecting or scrolling down.
        [panel setAllowedFileTypes: @[ @"txt" ]];
        [panel setDirectoryURL: [NSURL fileURLWithPath: baseTmp isDirectory: YES]];
        [list scrollRowToVisible: 0];
        spin(0.2);
        CHECK(NSMinY([list visibleRect]) <= 1.0);
        goToPath(panel, disabledPath);
        CHECK([panel attachedSheet] == nil);
        CHECK(samePath([panel directoryURL], root));
        CHECK([list selectedRow] == -1);
        if (NSMinY([list visibleRect]) > 1.0) {
            NSRect vr = [list visibleRect];
            fprintf(stderr, "FAIL: disabled-file navigation scrolled visibleRect to {{%.1f,%.1f},{%.1f,%.1f}}\n",
                    vr.origin.x, vr.origin.y, vr.size.width, vr.size.height);
            failures++;
        }

        [panel cancel: nil];
        spin(0.2);
        CHECK(result == NSCancelButton);
        [fm removeItemAtPath: root error: nil];
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
