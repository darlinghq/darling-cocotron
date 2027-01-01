/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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
#import <AppKit/NSPopUpView.h>
#import <AppKit/NSDisplay.h>
#import <AppKit/NSPopUpWindow.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSMenu+Private.h>

@implementation NSPopUpWindow

- initWithFrame: (NSRect) frame {
    [self initWithContentRect: frame
                    styleMask: NSBorderlessWindowMask
                      backing: NSBackingStoreBuffered
                        defer: NO];
    [self setLevel: NSPopUpMenuWindowLevel];
    NS_EXTRA(NSWindow, self)->_releaseWhenClosed = YES;
    // Rounded corners and a shadow, as for a menu window (see NSMenuWindow).
    [self setOpaque: NO];
    [self setBackgroundColor: [NSColor clearColor]];
    [self setHasShadow: YES];

    _view = [[NSPopUpView alloc]
            initWithFrame: NSMakeRect(0, 0, frame.size.width,
                                      frame.size.height)];
    [[self contentView] addSubview: _view];

    return self;
}

// The window takes the appearance its menu is drawn in (see NSMenuWindow).
- (NSAppearance *) effectiveAppearance {
    return [_view menu] != nil ? _NSMenuDrawingAppearance([_view menu]) : [super effectiveAppearance];
}

- (void) dealloc {
    [_view release];
    [super dealloc];
}

// The radius of the corners the backends cut when they cannot show the window's transparency.
- (CGFloat) _shapedCornerRadius {
    return [[_view graphicsStyle] menuWindowCornerRadius];
}

- (void) setMenu: (NSMenu *) menu {
    [_view setMenu: menu];
}

- (void) setFont: (NSFont *) font {
    [_view setFont: font];
}

- (void) setPullsDown: (BOOL) pullsDown {
    [_view setPullsDown: pullsDown];
}

- (void) selectItemAtIndex: (NSInteger) index {
    [_view selectItemAtIndex: index];
}

- (NSInteger) runTrackingWithEvent: (NSEvent *) event {
    NSSize size = [_view sizeForContents];
    NSRect selectedRect = [_view rectForSelectedItem];
    NSRect frame;

    frame = [self frame];
    // The window was created with the control's size: the menu is never narrower than the control it drops from,
    // as pop-up buttons look on macOS.
    size.width = MAX(size.width, frame.size.width);
    // The selected item is centred on the control; a pull-down has none and starts at its bottom edge.
    if (!NSIsEmptyRect(selectedRect))
        frame.origin.y += floor((frame.size.height - selectedRect.size.height) / 2);
    frame.size.width = size.width;
    // The top of the rows, for the selected one to be over the control.
    CGFloat top = frame.origin.y + selectedRect.origin.y + selectedRect.size.height;

    // The window is no higher than the screen; the rows that do not fit are scrolled to. It is moved onto the screen
    // here unless the window system does that itself: where it does, the client does not know where its windows are.
    NSScreen *screen = [self screen] != nil ? [self screen] : [NSScreen mainScreen];
    NSRect visible = [screen visibleFrame];
    CGFloat height = MIN(size.height, NSHeight(visible));
    CGFloat shownTop = top;
    if (![[NSDisplay currentDisplay] _keepsPopUpsOnScreen])
        shownTop = MAX(MIN(top, NSMaxY(visible)), NSMinY(visible) + height);
    frame.size.height = height;
    frame.origin.y = shownTop - height;
    [self setFrame: frame display: NO];

    [_view setFrameSize: frame.size];
    [_view setFrameOrigin: NSMakePoint(0, 0)];
    // the window system may give the window another height, and the view follows it
    [_view setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [_view setContentHeight: size.height scrollOffset: top - shownTop];
    if (!NSIsEmptyRect(selectedRect))
        [_view scrollItemToVisible: [_view indexOfSelectedItem]];

    [_view setNeedsDisplay: YES];

    [self orderFront: nil];

    return [_view runTrackingWithEvent: event];
}

@end
