/* CoreGraphics macOS backend: a window of the host.

 Permission is hereby granted, free of charge, to any person obtaining a copy of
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

// A host window for both AppKit toplevel windows (drawn by the UI layer into its own backing) and CGSNewWindow
// Carbon/HIToolbox windows (drawn into CGSWindow's contents bitmap and presented via -presentRect:). The window shows
// pixels by giving them to the host (-presentBackingBytes:...), and receives the host's input, geometry and close events.
// The host does the compositing, the decoration and the shape, so what it cannot do is refused loudly: every
// method that is not supported raises an exception whose reason starts with "macOS.backend:".

#ifndef CGSWINDOWMACOS_H
#define CGSWINDOWMACOS_H

#import <CoreGraphics/CGSWindow.h>

#import "CGSConnectionMacOS.h"

@interface CGSWindowMacOS : CGSWindow {
@protected
    cgs_hwin *_hwin;
    cgs_evwin _ev; // what decoding needs: the frame, the scale and the held buttons
    CGRect _frame; // Cocoa global points
    NSString *_title;
    uint32_t _scalePct;        // what the host was last told
    uint32_t _hostStyle;
    uint32_t _hostAlpha; // DH_ALPHA_*
    uint32_t _presentScalePct; // what the UI layer draws at
    BOOL _invalidated, _lostClosePosted;
    BOOL _carbonWindow; // created via CGSNewWindow: forward events to _CGSPostWindowEvent
    BOOL _shown; // what the UI layer asked for last: SHOW or HIDE
    BOOL _hostShown; // the host took the last SHOW (and no HIDE came after it): only then is a later order no SHOW
    NSMutableArray<NSValue *> *_retired; // cgs_hwin of the windows an enlargement replaced
    CGSMacOSDoorbell *_doorbell;
    CFRunLoopTimerRef _retryTimer;
}

// nil, with a line in the log, when the host cannot make the window.
- (instancetype) initToplevelWithAttributes: (const CGSToplevelAttributes *) attributes
                                 connection: (CGSConnectionMacOS *) connection
                                   windowID: (CGSWindowID) windowID;
// Carbon/HIToolbox window from CGSNewWindow. nil when the region is empty or the host cannot make the window.
- (instancetype) initWithRegion: (CGSRegionRef) region
                     connection: (CGSConnectionMacOS *) connection
                       windowID: (CGSWindowID) windowID;
// Dispatches what the host's queue of this window holds. Main thread.
- (void) drainEvents;
// The display layout changed: the main display's height moves the window's global coordinates.
- (void) mainGeometryChanged;
// The connection to the host is lost (section 8): stops the timers and the doorbell, releases the held buttons, and
// asks for the window to be closed, once.
- (void) connectionLost;
@end

#endif
