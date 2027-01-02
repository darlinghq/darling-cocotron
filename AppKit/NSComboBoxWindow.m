/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

// Original - Christopher Lloyd <cjwl@objc.net>
#import <AppKit/NSComboBoxView.h>
#import <AppKit/NSComboBoxWindow.h>

@implementation NSComboBoxWindow

- initWithFrame: (NSRect) frame {
    NSRect rect = NSZeroRect;

    [self initWithContentRect: frame
                    styleMask: NSBorderlessWindowMask
                      backing: NSBackingStoreBuffered
                        defer: NO];
    [self setLevel: NSPopUpMenuWindowLevel];
    NS_EXTRA(NSWindow, self)->_releaseWhenClosed = YES;

    rect.size = frame.size;
    _scrollView = [[NSScrollView alloc] initWithFrame: rect];
    [_scrollView setHasVerticalScroller: NO];
    [_scrollView setHasHorizontalScroller: NO];
    [_scrollView setBorderType: NSLineBorder];

    [[self contentView] addSubview: _scrollView];

    rect.size = [_scrollView contentSize];
    _view = [[NSComboBoxView alloc] initWithFrame: rect];
    [_scrollView setDocumentView: _view];

    return self;
}

- (void) dealloc {
    [_view release];
    [_scrollView release];
    [super dealloc];
}

- (void) setObjectArray: (NSArray *) objects {
    [_view setObjectArray: objects];
}

- (void) setFont: (NSFont *) font {
    [_view setFont: font];
}

- (void) setSelectedIndex: (NSInteger) index {
    [_view setSelectedIndex: index];
}

// A list that fits shows every item. A longer one is limited to numberOfVisibleItems rows (5 if that
// is not positive) and to the height of the screen, and stays on the screen.
- (void) layoutListWithVisibleItems: (NSInteger) visibleItems scroller: (BOOL) hasScroller {
    NSSize size = [_view sizeForContents];
    CGFloat rowHeight = [_view rowHeight];
    NSRect screen = [([self screen] != nil ? [self screen] : [NSScreen mainScreen]) visibleFrame];
    NSInteger rows = visibleItems > 0 ? visibleItems : 5;

    if (!NSIsEmptyRect(screen) && rowHeight > 0)
        rows = MIN(rows, MAX((NSInteger) floor((NSHeight(screen) - 2) / rowHeight), 1));

    BOOL scrolls = size.height > rows * rowHeight;
    NSSize shown = NSMakeSize(size.width, scrolls ? rows * rowHeight : size.height);
    // The line border takes a point on each side. +frameSizeForContentSize: counts one point in all,
    // which would leave the clip view a point short of the rows.
    NSSize scrollViewSize = NSMakeSize(shown.width + 2, shown.height + 2);
    NSRect frame = [self frame];

    frame.size = scrollViewSize;
    frame.origin.y -= shown.height + 1;
    if (scrolls && !NSIsEmptyRect(screen))
        frame.origin.y = MAX(frame.origin.y, NSMinY(screen));
    [self setFrame: frame display: YES];

    [_scrollView setHasVerticalScroller: scrolls && hasScroller];
    // Overlay scrollers show and fade with timers, which do not run while the list tracks the mouse.
    [_scrollView setScrollerStyle: NSScrollerStyleLegacy];
    [_scrollView setVerticalLineScroll: rowHeight];
    [_scrollView setFrameSize: scrollViewSize];
    [_scrollView setFrameOrigin: NSMakePoint(0, 0)];
    [_scrollView tile];

    if (scrolls) {
        size.width = [[_scrollView contentView] frame].size.width;
        [_view setRowWidth: size.width];
    }
    [_view setFrameSize: size];
    [_view setFrameOrigin: NSMakePoint(0, 0)];
    [_scrollView reflectScrolledClipView: [_scrollView contentView]];
}

- (void) scrollItemAtIndex: (NSInteger) index toTop: (BOOL) toTop {
    [_view scrollItemAtIndex: index toTop: toTop];
}

- (NSInteger) runTrackingWithEvent: (NSEvent *) event {
    @try {
        return [_view runTrackingWithEvent: event];
    } @finally {
        // A scrolling list runs periodic events, which must not outlive it.
        [NSEvent stopPeriodicEvents];
    }
}

@end
