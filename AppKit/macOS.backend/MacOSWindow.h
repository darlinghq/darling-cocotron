/* Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#import <CoreGraphics/CGSWindow.h>
#import <CoreGraphics/CGWindowPrivate.h>

#include "MacOSGeometry.h"

@class MacOSDisplay, NSWindow, O2Context;

// A borderless toplevel window of a macOS host: the NSWindow draws into a backing of this window, and the window gives it
// to the host through the CoreGraphics window it is made on (see -flushBuffer), which also tells what the host does with
// it (a click, a close request, a new scale). The host does the compositing, the frame and the shape, so what it cannot
// do is refused with an exception whose reason starts with "macOS.backend:".
@interface MacOSWindow : CGWindow {
    NSWindow *_delegate; // not retained: the NSWindow outlives its platform window and invalidates it first
    CGSWindow *_cgsWindow; // the host's window; its id is this window's number
    MacOSDisplay *_display;
    NSUInteger _styleMask;
    BOOL _menuLike;    // a menu or a helper of one: the only windows that are pop-ups
    BOOL _popup;       // above the others and never with the focus (a menu)
    BOOL _translucent; // its pixels have alpha
    CGRect _frame; // Cocoa global points
    NSMutableDictionary *_deviceDictionary;
    BOOL _invalidated, _scaleUpdatePending, _frameReportPending, _sizeReportPending, _loggedBackingSize, _loggedFrameLoss;
    BOOL _keyFocus, _focusReportPending, _focusReported; // the host's keyboard focus, and what AppKit was last told of it
    CGSize _minCorrectedFrom; // the too-small size of the host that a correction was last asked for (mab_min_size_correction)
    uint32_t _announcedPct; // the scale AppKit was last told of (-platformWindow:didChangeBackingScaleFrom:)
    // The backing and what of it the host has not been given. A flush can come from another thread, so these and _frame and
    // _cgsWindow are guarded by @synchronized(self), never across a present (which can wait for the host). _generation
    // changes with every backing, so that a flush can tell that its present was of one that is gone.
    O2Context *_context;
    uint32_t _contextScalePct;
    CGSize _contextPoints; // the size of the window in points the backing was made for
    uint64_t _generation;
    mab_damage _damage;
}
// nil when the host could not make the window; raises for a property of the NSWindow the host cannot honour.
- (instancetype) initWithDelegate: (NSWindow *) delegate;
@end

// What the files of the window (MacOSWindow.m, MacOSWindowDrawing.m, MacOSWindowEvents.m) share.
@interface MacOSWindow (Internal)
// The backing is replaced (a new size or scale): the host forgets the old one, and the NSWindow its contexts.
- (void) dropBacking;
// Presents what is pending, through the NSWindow's -flushWindow when there is one, which holds back while a flush is
// disabled; what is pending then goes out with the next flush.
- (void) flushThroughWindow;
- (void) flushBufferRetained;
// What the host says of the window, on the main thread.
- (void) toplevelEvent: (const CGSToplevelEvent *) event;
- (void) reportFocus;
- (BOOL) applyPendingFocusGain;
- (BOOL) blockedByModalSession;
// The NSWindow, for the display.
- (NSWindow *) keyEventWindow;
- (CGSWindow *) cgsWindow;
- (CGSize) frameSize;
- (BOOL) compositeBGRABytes: (const void *) bytes
                      width: (uint32_t) width
                     height: (uint32_t) height
                bytesPerRow: (uint32_t) bytesPerRow
                  cocoaRect: (CGRect) cocoaRect
                     opaque: (BOOL) opaque;
@end
