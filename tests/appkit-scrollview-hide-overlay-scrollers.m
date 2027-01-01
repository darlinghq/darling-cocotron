/*
 This file is part of Darling.

 Copyright (C) 2026 Darling developers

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

// Standalone guest test for -[NSScrollView _hideOverlayScrollers] SPI.
// Build: clang -DDARLING=1 -fno-objc-arc -framework Foundation -framework AppKit tests/appkit-scrollview-hide-overlay-scrollers.m
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#ifdef DARLING
#import <objc/runtime.h>
#include <dlfcn.h>
#include <string.h>
#endif
#include <stdio.h>

@interface NSScrollView (OverlayScrollerHideSPI)
- (void) _hideOverlayScrollers;
#ifdef DARLING
- (void) _hideFlashedScrollers;
#endif
@end

@interface TestOverlayScrollViewSubclass : NSScrollView {
#ifdef DARLING
    int _hideFlashedCount;
#endif
}
#ifdef DARLING
- (int) hideFlashedCount;
#endif
@end

@implementation TestOverlayScrollViewSubclass
#ifdef DARLING
- (void) _hideFlashedScrollers
{
    _hideFlashedCount++;
    [super _hideFlashedScrollers];
}

- (int) hideFlashedCount
{
    return _hideFlashedCount;
}
#endif
@end

static int failures;

static void report(const char *name, BOOL ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    report("NSScrollView responds to _hideOverlayScrollers",
           [NSScrollView instancesRespondToSelector: @selector(_hideOverlayScrollers)]);
    report("NSScrollView subclass responds to _hideOverlayScrollers",
           [TestOverlayScrollViewSubclass instancesRespondToSelector: @selector(_hideOverlayScrollers)]);
    report("NSObject does not respond to _hideOverlayScrollers",
           ![NSObject instancesRespondToSelector: @selector(_hideOverlayScrollers)]);

#ifdef DARLING
    // Unmeasured on real macOS: AppKit IMP residency, return type encoding,
    // overlay-scroller hiding behavior, timer cancellation, and legacy-style preservation.
    Method m = class_getInstanceMethod([NSScrollView class], @selector(_hideOverlayScrollers));
    IMP imp = m != NULL ? method_getImplementation(m) : NULL;
    Dl_info info;
    BOOL inAppKit = imp != NULL && dladdr((const void *) imp, &info) != 0 &&
                    info.dli_fname != NULL && strstr(info.dli_fname, "AppKit") != NULL;
    report("_hideOverlayScrollers lives in AppKit", inAppKit);

    char retType[64] = {0};
    if (m != NULL)
        method_getReturnType(m, retType, sizeof(retType));
    report("_hideOverlayScrollers return encoding is void",
           strcmp(retType, @encode(void)) == 0);

    TestOverlayScrollViewSubclass *sv =
        [[TestOverlayScrollViewSubclass alloc] initWithFrame: NSMakeRect(0, 0, 200, 120)];
    NSView *doc = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 500)];
    [sv setHasVerticalScroller: YES];
    [sv setHasHorizontalScroller: YES];
    [sv setDocumentView: doc];
    [sv setScrollerStyle: NSScrollerStyleOverlay];
    [[sv contentView] scrollToPoint: NSMakePoint(40, 60)];
    [sv reflectScrolledClipView: [sv contentView]];

    // Hide overlay scrollers at a non-zero origin before any flashScrollers call.
    [sv _hideOverlayScrollers];
    report("overlay vertical scroller hidden before first flash",
           [[sv verticalScroller] isHidden]);
    report("overlay horizontal scroller hidden before first flash",
           [[sv horizontalScroller] isHidden]);

    // Reflecting again at the same non-zero origin must keep scrollers hidden.
    [sv reflectScrolledClipView: [sv contentView]];
    report("overlay vertical scroller stays hidden on reflect at non-zero origin",
           [[sv verticalScroller] isHidden]);
    report("overlay horizontal scroller stays hidden on reflect at non-zero origin",
           [[sv horizontalScroller] isHidden]);

    // Flash scrollers visible, then hide immediately and confirm delayed timer is cancelled.
    [sv flashScrollers];
    report("overlay vertical scroller visible while flashing",
           ![[sv verticalScroller] isHidden]);
    report("overlay horizontal scroller visible while flashing",
           ![[sv horizontalScroller] isHidden]);

    [sv _hideOverlayScrollers];
    report("overlay vertical scroller hidden immediately after _hideOverlayScrollers",
           [[sv verticalScroller] isHidden]);
    report("overlay horizontal scroller hidden immediately after _hideOverlayScrollers",
           [[sv horizontalScroller] isHidden]);

    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.75]];
    report("pending flash-hide timer was cancelled",
           [sv hideFlashedCount] == 0);

    // Calling _hideOverlayScrollers in legacy style must be a no-op and must not leak
    // transient-overlay state when switching back to NSScrollerStyleOverlay.
    [sv setScrollerStyle: NSScrollerStyleLegacy];
    [sv reflectScrolledClipView: [sv contentView]];
    [sv _hideOverlayScrollers];
    report("legacy vertical scroller stays visible after _hideOverlayScrollers",
           ![[sv verticalScroller] isHidden]);
    report("legacy horizontal scroller stays visible after _hideOverlayScrollers",
           ![[sv horizontalScroller] isHidden]);

    [sv setScrollerStyle: NSScrollerStyleOverlay];
    [sv reflectScrolledClipView: [sv contentView]];
    report("switching back to overlay after legacy call does not hide scrollers",
           ![[sv verticalScroller] isHidden] && ![[sv horizontalScroller] isHidden]);

    [doc release];
    [sv release];
#endif

    [pool release];
    return failures != 0;
}
