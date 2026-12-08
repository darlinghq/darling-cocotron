/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A stack view that arranges other stack views (a pane of sections, each a header above a body) must
// follow the size of a section when the section's body is hidden and shown again. With
// detachesHiddenViews set, a hidden arranged view is detached and takes no room, and a reattached one
// takes its room again, so the section's intrinsic height is the header alone while the body is
// hidden, and the pane places the later sections by that height. Fixed-size stand-in views, no window,
// so no font metrics matter.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define CHECK_NEAR(a, b) do { double a_ = (a), b_ = (b); if (fabs(a_ - b_) > 0.01) { fprintf(stderr, "FAIL line %d: %s = %g, want %g\n", __LINE__, #a, a_, b_); failures++; } } while (0)

@interface FixedSizeView : NSView {
    NSSize _size;
}
- (instancetype) initWithSize: (NSSize) size;
@end
@implementation FixedSizeView
- (instancetype) initWithSize: (NSSize) size {
    if ((self = [super initWithFrame: NSMakeRect(0, 0, size.width, size.height)]))
        _size = size;
    return self;
}
- (NSSize) intrinsicContentSize {
    return _size;
}
@end

static const CGFloat headerHeight = 20, bodyHeight = 50, sectionSpacing = 4, paneSpacing = 10;

static NSStackView *makeSection(NSView *header, NSView *body) {
    NSStackView *section = [NSStackView stackViewWithViews: [NSArray arrayWithObjects: header, body, nil]];

    [section setOrientation: NSUserInterfaceLayoutOrientationVertical];
    [section setAlignment: NSLayoutAttributeLeading];
    [section setSpacing: sectionSpacing];
    [section setDetachesHiddenViews: YES];
    [section setFrame: NSMakeRect(0, 0, 200, 100)];
    return section;
}

static NSStackView *makePane(NSArray *sections) {
    NSStackView *pane = [NSStackView stackViewWithViews: sections];

    [pane setOrientation: NSUserInterfaceLayoutOrientationVertical];
    [pane setAlignment: NSLayoutAttributeLeading];
    [pane setSpacing: paneSpacing];
    [pane setDetachesHiddenViews: YES];
    [pane setFrame: NSMakeRect(0, 0, 270, 500)];
    return pane;
}

// The distance of a view's top edge from the top of its (not flipped) superview.
static CGFloat fromTop(NSView *view) {
    return NSMaxY([[view superview] bounds]) - NSMaxY([view frame]);
}

int main(void) {
    @autoreleasepool {
        NSMutableArray *sections = [NSMutableArray array];
        NSMutableArray *bodies = [NSMutableArray array];

        for (int i = 0; i < 3; i++) {
            NSView *header = [[[FixedSizeView alloc] initWithSize: NSMakeSize(80, headerHeight)] autorelease];
            NSView *body = [[[FixedSizeView alloc] initWithSize: NSMakeSize(100, bodyHeight)] autorelease];

            [bodies addObject: body];
            [sections addObject: makeSection(header, body)];
        }

        NSStackView *pane = makePane(sections);
        CGFloat full = headerHeight + sectionSpacing + bodyHeight;
        NSStackView *first = [sections objectAtIndex: 0];

        [pane layoutSubtreeIfNeeded];
        CHECK_NEAR([first intrinsicContentSize].height, full);
        CHECK_NEAR(fromTop([sections objectAtIndex: 1]), full + paneSpacing);

        // Hiding the body of the first section: the section is the header high and the others follow it.
        [[bodies objectAtIndex: 0] setHidden: YES];
        CHECK([[first detachedViews] count] == 1);
        CHECK_NEAR([first intrinsicContentSize].height, headerHeight);
        [pane layoutSubtreeIfNeeded];
        CHECK_NEAR(NSHeight([first frame]), headerHeight);
        CHECK_NEAR(fromTop([sections objectAtIndex: 1]), headerHeight + paneSpacing);
        CHECK_NEAR(fromTop([sections objectAtIndex: 2]), headerHeight + paneSpacing + full + paneSpacing);

        // Showing it again restores the section and the positions of the later ones.
        [[bodies objectAtIndex: 0] setHidden: NO];
        CHECK([[first detachedViews] count] == 0);
        CHECK_NEAR([first intrinsicContentSize].height, full);
        [pane layoutSubtreeIfNeeded];
        CHECK_NEAR(NSHeight([first frame]), full);
        CHECK_NEAR(fromTop([sections objectAtIndex: 1]), full + paneSpacing);
        CHECK_NEAR(fromTop([sections objectAtIndex: 2]), 2 * (full + paneSpacing));

        if (failures) {
            printf("FAIL %d\n", failures);
            return 1;
        }
        printf("PASS\n");
    }
    return 0;
}
