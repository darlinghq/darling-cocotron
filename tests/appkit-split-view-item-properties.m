/* Copyright (c) 2026 Darling Developers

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

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The defaults, setters and keyed archive round trip of the properties added in macOS 11 and 13. Runs on macOS as
// well (26.7.3: default Automatic and NO, -isAnimating answers NO outside an animation, the properties survive a
// keyed archive).
int main(void) {
    @autoreleasepool {
        NSViewController *vc = [[[NSViewController alloc] init] autorelease];
        NSSplitViewItem *item = [NSSplitViewItem sidebarWithViewController: vc];

        CHECK([item titlebarSeparatorStyle] == NSTitlebarSeparatorStyleAutomatic);
        CHECK([item automaticallyAdjustsSafeAreaInsets] == NO);
        CHECK([item isAnimating] == NO);

        [item setTitlebarSeparatorStyle: NSTitlebarSeparatorStyleLine];
        [item setAutomaticallyAdjustsSafeAreaInsets: YES];
        [item setCollapsed: YES];
        CHECK([item titlebarSeparatorStyle] == NSTitlebarSeparatorStyleLine);
        CHECK([item automaticallyAdjustsSafeAreaInsets] == YES);
        CHECK([item isAnimating] == NO);

        // Keyed archive/unarchive round trip
        NSMutableData *data = [NSMutableData data];
        NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
        [archiver encodeObject: item forKey: @"root"];
        [archiver finishEncoding];
        NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
        NSSplitViewItem *decoded = [unarchiver decodeObjectForKey: @"root"];
        CHECK([decoded isKindOfClass: [NSSplitViewItem class]]);
        CHECK([decoded behavior] == NSSplitViewItemBehaviorSidebar);
        CHECK([decoded isCollapsed] == YES);
        CHECK([decoded titlebarSeparatorStyle] == NSTitlebarSeparatorStyleLine);
        CHECK([decoded automaticallyAdjustsSafeAreaInsets] == YES);
        CHECK([decoded isAnimating] == NO);
        CHECK([decoded viewController] != nil);

        // A content item keeps the defaults through a round trip.
        NSSplitViewItem *content = [NSSplitViewItem splitViewItemWithViewController: vc];
        data = [NSMutableData data];
        archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
        [archiver encodeObject: content forKey: @"root"];
        [archiver finishEncoding];
        unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
        decoded = [unarchiver decodeObjectForKey: @"root"];
        CHECK([decoded behavior] == NSSplitViewItemBehaviorDefault);
        CHECK([decoded titlebarSeparatorStyle] == NSTitlebarSeparatorStyleAutomatic);
        CHECK([decoded automaticallyAdjustsSafeAreaInsets] == NO);
    }
    if (failures == 0)
        printf("PASS: appkit-split-view-item-properties\n");
    return failures ? 1 : 0;
}
