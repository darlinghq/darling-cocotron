// CFLAGS: -framework Cocoa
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

// Distances between anchors right to left: both ends follow the direction of the view holding the constraint, and a distance
// with a leading or trailing end is measured leftwards. Equal distances between three views are equal gaps, a view's
// leading to trailing is its width, and a gap of 10 after a view is to its left. Not measured on macOS.
#import <Cocoa/Cocoa.h>
#include <stdio.h>
// a at the leading edge, its leading to trailing 100 wide; b 10 after it.
static BOOL widthAndGap(void) {
    NSView *top = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 100)] autorelease], *v[2];
    [top setUserInterfaceLayoutDirection: NSUserInterfaceLayoutDirectionRightToLeft];
    for (int i = 0; i < 2; i++) {
        v[i] = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [v[i] setTranslatesAutoresizingMaskIntoConstraints: NO];
        [top addSubview: v[i]];
        [[[v[i] heightAnchor] constraintEqualToConstant: 20] setActive: YES];
        [[[v[i] topAnchor] constraintEqualToAnchor: [top topAnchor]] setActive: YES];
    }
    [[[v[0] leadingAnchor] constraintEqualToAnchor: [top leadingAnchor]] setActive: YES];
    [[[[v[0] leadingAnchor] anchorWithOffsetToAnchor: [v[0] trailingAnchor]] constraintEqualToConstant: 100] setActive: YES];
    [[[v[1] widthAnchor] constraintEqualToConstant: 40] setActive: YES];
    [[[[v[0] trailingAnchor] anchorWithOffsetToAnchor: [v[1] leadingAnchor]] constraintEqualToConstant: 10] setActive: YES];
    [top layoutSubtreeIfNeeded];
    BOOL ok = NSMinX([v[0] frame]) == 300 && NSWidth([v[0] frame]) == 100 && NSMinX([v[1] frame]) == 250;
    printf("%s: width %g at %g, then %g\n", ok ? "PASS" : "FAIL", NSWidth([v[0] frame]), NSMinX([v[0] frame]), NSMinX([v[1] frame]));
    return ok;
}
int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSView *top = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 100)] autorelease], *v[3];
    [top setUserInterfaceLayoutDirection: NSUserInterfaceLayoutDirectionRightToLeft];
    for (int i = 0; i < 3; i++) {
        v[i] = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [v[i] setUserInterfaceLayoutDirection: NSUserInterfaceLayoutDirectionRightToLeft];
        [v[i] setTranslatesAutoresizingMaskIntoConstraints: NO];
        [top addSubview: v[i]];
        [[[v[i] widthAnchor] constraintEqualToConstant: 40 + 10 * i] setActive: YES];
        [[[v[i] heightAnchor] constraintEqualToConstant: 20] setActive: YES];
        [[[v[i] topAnchor] constraintEqualToAnchor: [top topAnchor]] setActive: YES];
    }
    [[[v[0] leadingAnchor] constraintEqualToAnchor: [top leadingAnchor]] setActive: YES];
    [[[v[2] trailingAnchor] constraintEqualToAnchor: [top trailingAnchor]] setActive: YES];
    [[[[v[0] trailingAnchor] anchorWithOffsetToAnchor: [v[1] leadingAnchor]]
            constraintEqualToAnchor: [[v[1] trailingAnchor] anchorWithOffsetToAnchor: [v[2] leadingAnchor]]] setActive: YES];
    [top layoutSubtreeIfNeeded];
    BOOL ok = NSMinX([v[0] frame]) == 360 && NSMinX([v[1] frame]) == 185 && NSMinX([v[2] frame]) == 0;
    printf("%s: %g %g %g\n", ok ? "PASS" : "FAIL", NSMinX([v[0] frame]), NSMinX([v[1] frame]), NSMinX([v[2] frame]));
    ok = widthAndGap() && ok;
    [pool drain];
    return !ok;
}
