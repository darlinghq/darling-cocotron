/* CoreGraphics macOS backend: a window system connection to a macOS host.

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

// The CoreGraphics counterpart of AppKit's macOS backend. The windows are not made here: they live in a separate host
// process, and the guest reaches it through libdarlinghost (see CGSMacOSHost.h), which is loaded when +isAvailable is
// asked, so a guest without it falls through to the next backend. The plan is plans/gui-backend-contract.md.
//
// Everything is posted into CoreGraphics and AppKit on the main thread: the doorbell of every window and of the
// connection wakes the main run loop, which drains the host's event queues until they are empty.

#ifndef CGSCONNECTIONMACOS_H
#define CGSCONNECTIONMACOS_H

#import <CoreFoundation/CFRunLoop.h>
#import <CoreGraphics/CGSConnection.h>
#import <Foundation/Foundation.h>

#include "CGSMacOSEvent.h"
#include "CGSMacOSHost.h"

@class CGSWindowMacOS;

// A doorbell of the host (a Mach port the library owns) as a run loop source on the main run loop.
typedef struct CGSMacOSDoorbell {
    CFMachPortRef port;
    CFRunLoopSourceRef source;
} CGSMacOSDoorbell;

// One log line "macOS.backend: <call> failed: <status>", once per call and status in the process.
extern void CGSMacOSLogStatus(const char *call, int32_t status);

@interface CGSConnectionMacOS : CGSConnection {
@public
    cgs_host *_host;

@protected
    id _defaultObserver;
    CFRunLoopTimerRef _idleTimer, _wakeTimer;
    CGSMacOSDoorbell *_connectionDoorbell;
    NSMutableArray<NSNumber *> *_order; // shown windows, front to back; guarded by @synchronized(_order)
    CGEventSourceRef _eventSource;
    CGPoint _mouseLocation;
    BOOL _hasMouseLocation;
    uint64_t _modifierFlagsValue;
    NSObject *_screenLock; // _screenData and the main display's values; never held across a dh_* call
    NSData *_screenData;   // the dh_screen_info_t of every screen, read by -readScreens
    uint32_t _mainScalePct;
    double _mainMaxY;
    uint32_t _loggedEventTypes;
    BOOL _lostHandled;
    uint32_t _menuSerial; // of the newest menu the host took; main thread
    BOOL _dying; // -dealloc is running: no loss step may walk the table of windows
}

// The scale_pct and the height in points of the main display, which windows are placed against.
- (BOOL) getMainScalePct: (uint32_t *) scalePct maxY: (double *) maxY;
// The doorbell for a channel (a window handle, 0 for the connection queue). YES with *doorbell NULL where the guest
// cannot have one (an emulated guest polls with a timer instead); NO when the host refuses, with a line in the log.
- (BOOL) newDoorbellForChannel: (uint32_t) channel doorbell: (CGSMacOSDoorbell **) doorbell;
- (void) removeDoorbell: (CGSMacOSDoorbell *) doorbell;
// Notes the status of a dh_* call: logs what is worth a line, and runs the connection-lost steps once on a loss.
- (void) noteStatus: (int32_t) status call: (const char *) call;
// Runs the connection-lost steps when a call has found a loss that nobody acted on yet.
- (void) handleLoss;
// Drains every queue now (the poll of a guest without doorbells).
- (void) processPendingEvents;
- (void) orderWindowID: (CGSWindowID) windowID mode: (CGSWindowOrderingMode) mode relativeTo: (CGSWindowID) relativeID;
// Posts a mouse event of a window into the event stream.
- (void) postMouseAction: (const cgs_action *) action forWindow: (CGSWindowMacOS *) window;
// Posts a scroll wheel or a key event of a window into the event stream.
- (void) postScrollAction: (const cgs_action *) action forWindow: (CGSWindowMacOS *) window;
- (void) postKeyAction: (const cgs_action *) action forWindow: (CGSWindowMacOS *) window;
// Drains the queue of the connection: a provider that is gone is found by the call, and what the queue holds is
// dispatched.
- (void) pingProvider;
// The application's menu for the menu bar of the host, whole (see dh_menu_set). NO: the host shows none for us, and the
// menu before this one, if there was one, stays. Main thread.
- (BOOL) setHostMenuItems: (const dh_menu_item *) items
                    count: (uint32_t) count
                     text: (const void *) text
                   length: (uint32_t) length;
// The answer to -nativeConnectionQuitRequested: the application asks the user, or it does not quit.
- (void) answerQuitAsking: (BOOL) asking;
- (BOOL) lost;
@end

#endif
