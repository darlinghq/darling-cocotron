/* Copyright (C) 2026 Darling contributors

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

// Posted keyboard, mouse and scroll events for other programs, through the xdg-desktop-portal RemoteDesktop interface.
// The portal asks the user in a dialog of the desktop, which is the only consent there is: nothing of the answer is
// stored, and a process whose session was refused or has ended is not asked for again.
// The session belongs to the process. The functions can be called on any thread.

#ifndef CGSWAYLANDINPUT_H
#define CGSWAYLANDINPUT_H

#import <CoreGraphics/CGEvent.h>
#import <CoreGraphics/CGSScreen.h>
#import <Foundation/NSArray.h>

// Whether the desktop takes events from programs and has not refused or ended the session. Never opens the dialog.
extern BOOL CGSWaylandInputAvailable(void);
// Opens the dialog, once in the life of the process, and returns without waiting for the answer.
extern void CGSWaylandInputRequest(NSArray<CGSScreen *> *screens);
// Gives the event to the desktop. NO: it was not taken, also while the user has not answered yet; the first event
// that could be taken opens the dialog. `echo`: a window of this process has the keyboard, so a key comes back.
// An event that was given a place that is not certain to be found is not taken.
extern BOOL CGSWaylandInputPost(CGEventRef event, NSArray<CGSScreen *> *screens, BOOL echo);

// Whether the user has given the pointer to this process. Never opens the dialog, and does not wait for the portal.
extern BOOL CGSWaylandInputHasPointer(void);
// Moves the pointer without an event of the program. NO: it was not taken. Never opens the dialog. Waits for the portal, and
// for other threads that do. When *newest is no longer number by then, the caller wants the pointer elsewhere: nothing is
// sent, and the result is YES.
extern BOOL CGSWaylandInputMovePointer(CGPoint location, NSArray<CGSScreen *> *screens, const uint32_t *newest, uint32_t number);
// Where the desktop took the last movement to and when that was, of the clock below.
extern BOOL CGSWaylandInputGetLastMotion(CGPoint *location, uint64_t *time);
// When something happened that wl_pointer or wl_keyboard gives this time, in nanoseconds of CLOCK_UPTIME_RAW.
extern uint64_t CGSWaylandInputTimeOfEvent(uint32_t milliseconds);

// Whether a key of wl_keyboard (an evdev code, and the keysym it gives) is the return of one that was posted. `posted`
// gets the event, owned by the caller, or NULL for a key that was only pressed for its modifier or for a string.
// `milliseconds` is the time that wl_keyboard gave.
extern BOOL CGSWaylandInputTakeEcho(uint32_t key, uint32_t keysym, BOOL pressed, uint32_t milliseconds,
                                    CGEventRef *posted);
// The keyboard has left the windows of this process: no key comes back any more.
extern void CGSWaylandInputForgetKeyEchoes(void);
// The same for the mouse or scroll event that was made of what wl_pointer said. It has to be where one was posted.
extern BOOL CGSWaylandInputTakePointerEcho(CGEventRef event, uint32_t milliseconds, CGEventRef *posted);
// Whether a posted movement to this place has not come back, and when it was posted.
extern BOOL CGSWaylandInputExpectsMotion(CGPoint location, uint32_t *milliseconds);

#endif
