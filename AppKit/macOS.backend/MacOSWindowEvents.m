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

#import "MacOSWindow.h"

#import <AppKit/NSApplication.h>
#import <AppKit/NSWindow.h>

// The modes a deferred call runs in: the ones a window is closed or redrawn in while a modal panel or a click is tracked.
static NSArray *DeferredModes(void) {
    return [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode, nil];
}

@implementation MacOSWindow (Events)

- (void) toplevelEvent: (const CGSToplevelEvent *) event {
    switch (event->kind) {
    case kCGSToplevelEventCloseRequested:
        [self closeRequested];
        break;
    case kCGSToplevelEventBackingScaleChanged:
        [self scheduleScaleUpdate];
        break;
    case kCGSToplevelEventFrameChanged:
        [self hostChangedFrame: event->rect];
        break;
    case kCGSToplevelEventFocusGained:
    case kCGSToplevelEventFocusLost:
        [self hostChangedFocus: event->kind == kCGSToplevelEventFocusGained];
        break;
    default:
        // The host sends nothing else a window of this kind shows.
        break;
    }
}

- (void) performDeferred: (SEL) selector {
    [[NSRunLoop currentRunLoop] performSelector: selector target: self argument: nil order: 0 modes: DeferredModes()];
}

// The window is closed on the next pass of the run loop, never inside the drain of the host's events.
- (void) closeRequested {
    if (_invalidated || _delegate == nil)
        return;
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    [loop cancelPerformSelector: @selector(platformWindowWillClose:) target: _delegate argument: self];
    [loop performSelector: @selector(platformWindowWillClose:)
                   target: _delegate
                 argument: self
                    order: 0
                    modes: DeferredModes()];
}

// The host's keyboard focus reaches the NSWindow one pass after the drain, as the last state of a burst: a window that
// is key gets the keys, which AppKit sends to the key window. The NSWindow decides whether it can become key.
- (void) hostChangedFocus: (BOOL) focused {
    _keyFocus = focused;
    if (_focusReportPending)
        return;
    _focusReportPending = YES;
    [self performDeferred: @selector(focusReportDeferred)];
}

- (void) focusReportDeferred {
    _focusReportPending = NO;
    [self reportFocus];
}

// What AppKit is told of the host's focus, now: the window is made key when it is shown (FOCUS 1 and then orderOut: of the
// program leaves it out), and stops being key when the host's focus goes.
- (void) reportFocus {
    if (_invalidated || _delegate == nil || _keyFocus == _focusReported)
        return;
    if (_keyFocus && ![_delegate isVisible])
        return;
    _focusReported = _keyFocus;
    if (_keyFocus)
        [_delegate platformWindowActivated: self displayIfNeeded: YES];
    else
        [_delegate platformWindowDeactivated: self checkForAppDeactivation: NO];
}

// A key event of this window is being read while the report of a focus gain is still to come: the report goes first, so
// that the keys that follow FOCUS 1 in one drain find the window key. A pending loss waits: the keys that came before it
// are this window's. Returns whether the host's focus is with this window as AppKit knows it.
- (BOOL) applyPendingFocusGain {
    if (_focusReportPending && _keyFocus && !_focusReported)
        [self reportFocus];
    return _focusReported;
}

// The NSWindow the display gives key events to (MacOSDisplay -windowNumber:location:forKeyEvent:); none once it is gone.
- (NSWindow *) keyEventWindow {
    return _invalidated ? nil : _delegate;
}

// A new scale is acted on one pass after the drain, so that a burst of events makes one new backing.
- (void) scheduleScaleUpdate {
    if (_scaleUpdatePending)
        return;
    _scaleUpdatePending = YES;
    [self performDeferred: @selector(scaleUpdateDeferred)];
}

- (void) scaleUpdateDeferred {
    _scaleUpdatePending = NO;
    if (_invalidated || _delegate == nil)
        return;
    uint32_t livePct = mab_scale_pct([_cgsWindow toplevelBackingScaleFactor]);
    uint32_t contextPct;
    @synchronized(self) {
        contextPct = _context != nil ? _contextScalePct : 0;
    }
    mab_scale_action action = mab_scale_update(_announcedPct, livePct, contextPct);
    if (action == MAB_SCALE_KEEP)
        return;
    uint32_t oldPct = _announcedPct;
    _announcedPct = livePct;
    [self dropBacking];
    // The window and its views learn of the new scale before they redraw.
    if (action == MAB_SCALE_ANNOUNCE && [_delegate respondsToSelector: @selector(platformWindow:didChangeBackingScaleFrom:)])
        [_delegate platformWindow: self didChangeBackingScaleFrom: oldPct / 100.0];
    // A new backing is drawn whole, whether or not a view has invalidated anything (the first present at a new scale is a
    // full frame).
    [_delegate display];
}

// The host's window cannot be as large as the frame asked for: the frame that holds is told to AppKit one pass later,
// not inside the call that asked.
- (void) hostChangedFrame: (CGRect) frame {
    @synchronized(self) {
        _frame = frame;
    }
    [self dropBacking];
    if (_frameReportPending)
        return;
    _frameReportPending = YES;
    [self performDeferred: @selector(frameReportDeferred)];
}

- (void) frameReportDeferred {
    _frameReportPending = NO;
    if (_invalidated || _delegate == nil)
        return;
    [_delegate platformWindow: self frameChanged: NSRectFromCGRect(_frame) didSize: YES];
}

@end
