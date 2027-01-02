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
#import "MacOSDisplay.h"

#import <AppKit/NSApplication.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSWindow.h>

// The windows a modal session lets the user work with (NSMenu.m declares it the same way).
@interface NSApplication (MacOSWindowEvents)
- (BOOL) _isModalWindowOrItsSheet: (NSWindow *) window;
@end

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
    // The host took a menu away (the program lost the keyboard focus): its tracking ends as if the user had dismissed it.
    if (_popup) {
        if ([_delegate respondsToSelector: @selector(menuView)]) {
            NSMenu *root = [[(id) _delegate menuView] menu];
            while ([root supermenu] != nil)
                root = [root supermenu];
            [root cancelTracking];
        }
        return;
    }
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
    // The key window now is the one the host's focus found: only another one, later, is the program's choice.
    if (focused)
        [_display hostFocusSettled];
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
// program leaves it out) and is not blocked by a modal session (it would take the keys of the modal window, which AppKit
// ignores for it); it stays key when the host's focus goes, as AppKit leaves it (the next window to get the focus takes it).
- (void) reportFocus {
    if (_invalidated || _delegate == nil || _keyFocus == _focusReported)
        return;
    if (_keyFocus && (![_delegate isVisible] || [self blockedByModalSession]))
        return;
    _focusReported = _keyFocus;
    // The report runs the program's code (windowDidBecomeKey, windowDidResignKey), which can close and free windows, this one
    // and the old key window included: what is used afterwards is held until the pool is drained, and the display checks that
    // a window it is given is still one of its own.
    MacOSWindow *me = [[self retain] autorelease];
    NSWindow *delegate = [[_delegate retain] autorelease];
    MacOSDisplay *display = [[_display retain] autorelease];
    if (_keyFocus) {
        NSWindow *keyBefore = [[[NSApp keyWindow] retain] autorelease];
        [delegate platformWindowActivated: me displayIfNeeded: YES];
        // A window with a sheet leaves the key window alone (the sheet is to become key), and a blocked one is not made key:
        // what is key after the report is what the host's focus found. The activation runs the program's own code
        // (windowDidBecomeKey), which can make a third window key: that one is the program's choice.
        [display hostActivated: delegate keyBefore: keyBefore];
    } else {
        [delegate platformWindowDeactivated: me checkForAppDeactivation: NO];
    }
}

// A key event of this window is being read while the report of a focus gain is still to come: the report goes first, so
// that the keys that follow FOCUS 1 in one drain find the window key. A pending loss waits: the keys that came before it
// are this window's. A gain that was left out when it came (a modal session blocked the window, it was hidden) is tried again,
// as nothing else would report it. Returns whether the host's focus is with this window as AppKit knows it.
- (BOOL) applyPendingFocusGain {
    if (_keyFocus && !_focusReported) {
        // The report can close this window: what is read after it is read while it is held.
        [[self retain] autorelease];
        [self reportFocus];
    }
    return _focusReported;
}

// A modal session is running and this window is neither its modal window nor a sheet of it, and does not work when modal:
// the user cannot work with it, as AppKit decides it everywhere else (-[NSMenu] and the modal loop use the same test).
- (BOOL) blockedByModalSession {
    return [NSApp modalWindow] != nil && ![NSApp _isModalWindowOrItsSheet: _delegate] && ![_delegate worksWhenModal];
}

// The NSWindow that a key event of this window goes to, or nil when it goes to the key window of the display: none while
// the window is gone or hidden. Where the user cannot type in this window the key goes where AppKit has it: the modal
// window of a session that blocks it, and the innermost sheet of a window that has one.
- (NSWindow *) keyEventWindow {
    if (_invalidated || _delegate == nil || ![_delegate isVisible])
        return nil;
    NSWindow *target = [self blockedByModalSession] ? [NSApp modalWindow] : _delegate;
    for (NSWindow *sheet = [target attachedSheet]; sheet != nil; sheet = [target attachedSheet])
        target = sheet;
    return [target isVisible] ? target : nil;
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
    BOOL resized = !CGSizeEqualToSize(_frame.size, frame.size);
    @synchronized(self) {
        _frame = frame;
    }
    if (resized) { // a move alone keeps the pixels
        _sizeReportPending = YES;
        [self dropBacking];
    }
    if (_frameReportPending)
        return;
    _frameReportPending = YES;
    [self performDeferred: @selector(frameReportDeferred)];
}

- (void) frameReportDeferred {
    BOOL resized = _sizeReportPending;
    _frameReportPending = _sizeReportPending = NO;
    if (_invalidated || _delegate == nil)
        return;
    [_delegate platformWindow: self frameChanged: NSRectFromCGRect(_frame) didSize: resized];
    if (resized)
        [self askHostForMinimumSize];
}

// The host is not told the window's minimum size (the protocol has none), so the user can drag it smaller, and AppKit keeps its
// own larger frame (platformWindow:frameChanged:didSize: limits it). The host is asked for the size AppKit keeps, through the
// ordinary frame call, with the top edge where it is. A size that the host keeps after being asked is not asked for again, and
// nothing here repeats by itself: only the next size the host reports can ask again, so a drag is followed, never fought in a loop.
- (void) askHostForMinimumSize {
    if (_invalidated || _delegate == nil || (_styleMask & NSWindowStyleMaskFullScreen))
        return;
    NSSize min = [_delegate minSize];
    double wantW, wantH;
    CGRect frame = _frame;
    if (!mab_min_size_correction(frame.size.width, frame.size.height, min.width, min.height, _minCorrectedFrom.width,
                                 _minCorrectedFrom.height, &wantW, &wantH)) {
        if (frame.size.width >= min.width && frame.size.height >= min.height)
            _minCorrectedFrom = CGSizeZero;
        return;
    }
    _minCorrectedFrom = frame.size;
    frame.origin.y += frame.size.height - wantH;
    frame.size = CGSizeMake(wantW, wantH);
    [self setFrame: frame];
}

@end
