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

#import <AppKit/NSView.h>

typedef enum {
    NSWindowNoBorderType = 0,
    NSWindowSheetBorderType,
    NSWindowToolTipBorderType,
} NSWindowBorderType;

@interface NSThemeFrame : NSView {
    NSWindowBorderType _borderType;
    NSView *_titlebarContainer;
    BOOL _updatingStandardButtons;
}
- (NSWindowBorderType) windowBorderType;
- (void) setWindowBorderType: (NSWindowBorderType) borderType;
// Shows the window's standard buttons in this view when the window shows no
// title bar of its own (the window manager's frame is not there to show
// them), and takes them out again when it does. When the window manager shows the title bar, the buttons
// are kept in a hidden title bar view, so that they have a superview as on macOS.
- (void) _updateStandardWindowButtons;
// Private: gives the shown standard buttons layers, so that they show above the native windows of the content.
- (void) _layerBackStandardWindowButtons;
// Private: rebuilds the window's mouse tracking after a change of the window (see the QUIRK in NSThemeFrame.m).
- (void) _updateMouseTracking;
// Adds or removes the tab bar as the window's -_tabBarHeight says and redraws
// it; YES when it was added or removed, so the other views need tiling.
- (BOOL) _updateTabStrip;
- (void) _redrawTabStrip;
- (void) _forgetTabStripPointer;
// The room above the tab bar that is left to the standard buttons.
- (CGFloat) _tabStripTopInset;

@end
