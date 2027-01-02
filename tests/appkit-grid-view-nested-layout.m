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

// A layout made inside the grid view's own rebuild reads half-made private lists; what the rebuild adds after its last
// listed constraint must reach the next layout. Compared with a grid view that has no such layout. A layout nested in
// -addConstraint: is not measured on macOS.
#import <Cocoa/Cocoa.h>
#include <stdio.h>
@interface Sized : NSView { @public CGFloat h; } @end
@implementation Sized
- (NSSize) intrinsicContentSize { return NSMakeSize(40, h); }
@end
static BOOL nest;
@interface Nesting : NSGridView @end
@implementation Nesting
- (void) addConstraint: (NSLayoutConstraint *) c {
    [super addConstraint: c];
    if (nest) { nest = NO; [[self superview] layoutSubtreeIfNeeded]; nest = YES; }
}
@end
// The last view placed has no vertical position of its own (None) in a taller row: a private constraint at 249.5 puts it at
// the row's far end, and without that one the weaker constraint below puts it at the top.
static NSRect lastFrame(BOOL nested) {
    NSView *top = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    Sized *a = [[Sized new] autorelease], *b = [[Sized new] autorelease];
    a->h = 60, b->h = 20;
    NSGridView *grid = [Nesting gridViewWithViews: @[ @[ a, b ] ]];
    [[grid cellForView: b] setYPlacement: NSGridCellPlacementNone];
    [grid setTranslatesAutoresizingMaskIntoConstraints: NO];
    [top addSubview: grid];
    [[[grid leadingAnchor] constraintEqualToAnchor: [top leadingAnchor]] setActive: YES];
    [[[grid topAnchor] constraintEqualToAnchor: [top topAnchor]] setActive: YES];
    NSLayoutConstraint *weaker = [[b topAnchor] constraintEqualToAnchor: [top topAnchor]];
    [weaker setPriority: 249.25];
    [weaker setActive: YES];
    nest = nested;
    [top layoutSubtreeIfNeeded];
    nest = NO;
    return [b frame];
}
int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSRect plain = lastFrame(NO), nested = lastFrame(YES);
    BOOL same = NSEqualRects(plain, nested) && NSMinY(plain) == 0;
    printf("%s: %s, with nested layouts %s\n", same ? "PASS" : "FAIL", [NSStringFromRect(plain) UTF8String],
           [NSStringFromRect(nested) UTF8String]);
    [pool drain];
    return !same;
}
