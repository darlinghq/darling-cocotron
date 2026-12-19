/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// https://developer.apple.com/documentation/appkit/nsbackgroundextensionview
// NSBackgroundExtensionView hosts a contentView as a subview; automaticallyPlacesContentView defaults
// to YES and keeps the content inside the view's safe area, NO leaves the content frame alone.
// The extension effect itself is not rendered. Built without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

int main(void) {
    @autoreleasepool {
        Class cls = NSClassFromString(@"NSBackgroundExtensionView");
        CHECK(cls != Nil);
        if (cls == Nil) { printf("FAIL\n"); return 1; }
        NSBackgroundExtensionView *ext = [[[cls alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        CHECK([ext isKindOfClass: [NSView class]]);
        CHECK([ext contentView] == nil);
        CHECK([ext automaticallyPlacesContentView]);

        NSView *content = [[[NSView alloc] initWithFrame: NSMakeRect(5, 5, 10, 10)] autorelease];
        [ext setContentView: content];
        CHECK([ext contentView] == content);
        CHECK([content superview] == ext);
        CHECK(NSEqualRects([content frame], [ext safeAreaRect]));

        [ext setFrameSize: NSMakeSize(300, 120)];
        CHECK(NSEqualRects([content frame], [ext safeAreaRect]));

        [ext setAdditionalSafeAreaInsets: NSEdgeInsetsMake(10, 20, 5, 15)];
        CHECK(NSEqualRects([content frame], [ext safeAreaRect]));
        CHECK(NSEqualRects([content frame], NSMakeRect(20, 5, 265, 105)));
        [ext setAdditionalSafeAreaInsets: NSEdgeInsetsMake(0, 0, 0, 0)];

        [ext setAutomaticallyPlacesContentView: NO];
        CHECK(![ext automaticallyPlacesContentView]);
        [content setFrame: NSMakeRect(1, 2, 3, 4)];
        [ext setFrameSize: NSMakeSize(400, 140)];
        CHECK(NSEqualRects([content frame], NSMakeRect(1, 2, 3, 4)));

        NSView *other = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [ext setContentView: other];
        CHECK([content superview] == nil);
        CHECK([other superview] == ext);
        [ext setContentView: nil];
        CHECK([ext contentView] == nil);
        CHECK([other superview] == nil);
    }
    printf(g_failures ? "FAIL\n" : "PASS\n");
    return g_failures ? 1 : 0;
}
