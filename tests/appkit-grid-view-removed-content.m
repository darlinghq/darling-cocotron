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

// A content view taken out with -removeFromSuperview must not stop the layout of the tree, nor be read once freed, and is
// placed again once put back. Custom constraints that name no removed view stay active. What macOS does with the
// view's cell and with its custom constraints, and where it puts the view back, is not measured.
#import <Cocoa/Cocoa.h>
#include <stdio.h>
static int failures;
static void expect(BOOL ok, const char *what) { printf("%s: %s\n", ok ? "PASS" : "FAIL", what); failures += !ok; }
@interface Sized : NSView @end
@implementation Sized
- (NSSize) intrinsicContentSize { return NSMakeSize(40, 20); }
@end
static BOOL lay(NSView *view) {
    @try { [view layoutSubtreeIfNeeded]; return YES; }
    @catch (NSException *e) { printf("  raised %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]); return NO; }
}
static void run(BOOL emptyCell) {
    NSAutoreleasePool *outer = [NSAutoreleasePool new];
    NSView *top = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    NSView *beside = [[Sized new] autorelease];
    NSGridView *grid = nil;
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSView *a = [[Sized new] autorelease], *b = [[Sized new] autorelease];
    grid = [NSGridView gridViewWithViews: @[ @[ a, b ] ]];
    for (NSView *v in @[ grid, beside ]) {
        [v setTranslatesAutoresizingMaskIntoConstraints: NO];
        [top addSubview: v];
        [[[v topAnchor] constraintEqualToAnchor: [top topAnchor]] setActive: YES];
    }
    [[[grid leadingAnchor] constraintEqualToAnchor: [top leadingAnchor]] setActive: YES];
    NSLayoutConstraint *x = [[beside leadingAnchor] constraintEqualToAnchor: [top leadingAnchor] constant: 150];
    [x setActive: YES];
    expect(lay(top) && NSMinX([beside frame]) == 150, "first layout");
    [b removeFromSuperview];
    [x setConstant: 200];
    expect(lay(top), "layout after removing a content view does not raise");
    expect(NSMinX([beside frame]) == 200, "the view beside the grid view follows its constraint");
    if (emptyCell) [[grid cellAtColumnIndex: 1 rowIndex: 0] setContentView: nil];
    [pool drain]; // b is now held by its cell at most
    if (emptyCell) expect(lay(top), "and after the cell is emptied");
    [top release];
    [outer drain]; // frees the grid view, which removes the constraints it lists, without reading the removed view
}
static NSGridView *gridInTop(NSArray *rows) {
    NSView *top = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSGridView *grid = [NSGridView gridViewWithViews: rows];
    [grid setTranslatesAutoresizingMaskIntoConstraints: NO];
    [top addSubview: grid];
    [[[grid topAnchor] constraintEqualToAnchor: [top topAnchor]] setActive: YES];
    [[[grid leadingAnchor] constraintEqualToAnchor: [top leadingAnchor]] setActive: YES];
    return grid;
}
// Put back with -addSubview: or by setting it on its cell again, the view is placed where it was.
static void putBack(BOOL bySetter) {
    NSView *a = [[Sized new] autorelease], *b = [[Sized new] autorelease];
    NSGridView *grid = gridInTop(@[ @[ a, b ] ]);
    NSLayoutConstraint *same = [[a widthAnchor] constraintEqualToAnchor: [b widthAnchor]];
    [[grid cellAtColumnIndex: 0 rowIndex: 0] setCustomPlacementConstraints: @[ same ]];
    expect(lay([grid superview]) && [same isActive], "layout before the removal");
    NSRect placed = [b frame];
    [b removeFromSuperview];
    expect(lay([grid superview]) && ![same isActive], "layout without the view, its custom constraint inactive");
    if (bySetter) [[grid cellAtColumnIndex: 1 rowIndex: 0] setContentView: b];
    else [grid addSubview: b];
    expect([b superview] == grid && lay([grid superview]), "layout with the view put back");
    expect(NSEqualRects([b frame], placed), "the view put back is where it was");
    expect([same isActive], "its custom constraint is active again");
}
// Given to another cell after the removal, the view leaves the cell that held it.
static void giveAway(void) {
    NSView *a = [[Sized new] autorelease], *b = [[Sized new] autorelease], *c = [[Sized new] autorelease];
    NSGridView *grid = gridInTop(@[ @[ a, b, c ] ]);
    expect(lay([grid superview]), "layout of three cells");
    [b removeFromSuperview];
    [[grid cellAtColumnIndex: 2 rowIndex: 0] setContentView: b];
    expect([[grid cellAtColumnIndex: 1 rowIndex: 0] contentView] == nil, "the cell that held it is empty");
    expect([grid cellForView: b] == [grid cellAtColumnIndex: 2 rowIndex: 0] && lay([grid superview]), "the new cell holds it");
}
// Customs that name a layout guide of the grid view, or a view inside a content view, are activated.
static void customs(void) {
    NSView *box = [[Sized new] autorelease], *a = [[Sized new] autorelease], *label = [[Sized new] autorelease];
    [label setTranslatesAutoresizingMaskIntoConstraints: NO];
    [box addSubview: label];
    NSGridView *grid = gridInTop(@[ @[ a ], @[ box ] ]);
    NSLayoutGuide *guide = [[NSLayoutGuide new] autorelease];
    [grid addLayoutGuide: guide];
    [[[guide leadingAnchor] constraintEqualToAnchor: [grid leadingAnchor] constant: 7] setActive: YES];
    NSLayoutConstraint *toGuide = [[a leadingAnchor] constraintEqualToAnchor: [guide leadingAnchor]];
    NSLayoutConstraint *inBox = [[label leadingAnchor] constraintEqualToAnchor: [box leadingAnchor] constant: 3];
    [[grid cellAtColumnIndex: 0 rowIndex: 0] setCustomPlacementConstraints: @[ toGuide ]];
    [[grid cellAtColumnIndex: 0 rowIndex: 1] setCustomPlacementConstraints: @[ inBox ]];
    expect(lay([grid superview]), "layout with custom constraints");
    expect([toGuide isActive] && NSMinX([a frame]) == 7, "the one to a guide of the grid view is active and met");
    expect([inBox isActive] && NSMinX([label frame]) == 3, "the one to a view inside a content view is active and met");
}
int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    run(YES);
    run(NO);
    putBack(NO);
    putBack(YES);
    giveAway();
    customs();
    [pool drain];
    printf("%d failures\n", failures);
    return failures != 0;
}
