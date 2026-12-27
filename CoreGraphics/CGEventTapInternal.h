/*
 This file is part of Darling.

 Copyright (C) 2020 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/
#ifndef CGEVENTTAP_INTERNAL_H
#define CGEVENTTAP_INTERNAL_H
#include <CoreGraphics/CGEventTypes.h>
#include <CoreGraphics/CGRemoteOperation.h>
#include <mach/message.h>

#ifdef __cplusplus
extern "C" {
#endif

// Whether the calling thread is in the callback of an event tap (CGEventTap.m).
extern bool _CGEventInTapCallback(void);
// The same for the calling thread, whichever it is.
extern bool _CGEventThreadInTapCallback(void);

// The keyboard type that a source reports until it is given one, and the one that the events
// made with CGEventCreateKeyboardEvent() carry when their source has not been given one.
#define kCGEventDefaultKeyboardTypeOfSource 40
#define kCGEventCreatedKeyboardType 3

// State tables of event sources (CGEventSource.m). A table is named by an ID: 0 is the combined
// session state, 1 the HID system state, anything else (positive) is the private state of one
// source. Events posted with a source change the table of its state; the HID state also feeds
// the combined one.
#define kCGEventStateTableCombined 0
#define kCGEventStateTableHID 1
extern int32_t _CGEventStateNewPrivateTable(void);
extern void _CGEventStateReleasePrivateTable(int32_t tableId);
// Records an event the system is about to deliver in the table named by the event's state ID
// (and the combined one for the HID state).
extern void _CGEventStateRecordEvent(CGEventRef event);
extern void _CGEventStateSyncWindowSystemKeys(const uint8_t bitmap[32]);
extern void _CGEventStateReleaseWindowSystemButtons(void);
extern void _CGEventStateBeginWindowSystemPost(void);
extern void _CGEventStateEndWindowSystemPost(void);
extern bool _CGEventStateKeyDown(int32_t tableId, CGKeyCode key, bool* known);
extern void _CGEventStateKeyBitmap(int32_t tableId, uint8_t bitmap[32]);
extern bool _CGEventStateButtonDown(int32_t tableId, CGMouseButton button, bool* known);
extern bool _CGEventStateFlags(int32_t tableId, CGEventFlags* flags, CGEventFlags notFromWindowSystem);
extern bool _CGEventStateLastEventTime(int32_t tableId, CGEventType type, uint64_t* time);
extern bool _CGEventStateCounter(int32_t tableId, CGEventType type, uint32_t* count);

// The device independent modifier flag that a modifier key code (54..63) sets while pressed, or 0.
extern uint32_t _CGEventModifierMaskOfKey(CGKeyCode key);

// Posting (CGEventTap.m). The event goes through the taps from `location` on, then to the event
// stream of the process (see CGEventStream.m). `pid` is the destination process, or 0 for every
// process; an event for another process is sent to it (CGEventPort.m) and goes through its taps and stream. With
// `copy` the event is copied (it belongs to the caller), otherwise it is retained until it has been delivered.
extern void _CGEventPostToPipeline(CGEventRef event, CGEventTapLocation location, pid_t pid, bool copy);

// The event stream (CGEventStream.m), called by the end of the pipeline.
extern void _CGEventStreamEnqueue(CGEventRef event);

// Events posted to other processes (CGEventPort.m): lets other processes post to this one (once it reads its event
// stream), and sends an event to another process, or nowhere if that process does not take events.
__attribute__((visibility("hidden"))) void _CGEventPortOpen(void);
__attribute__((visibility("hidden"))) void _CGEventSendToProcess(CGEventRef event, pid_t pid);

// The same way, the permission to take the focus (see -[CGSConnection copyActivationToken]). Returns false if the process
// takes no messages. In that process, _CGSActivationTokenReceived() (CGS.m) gets it.
__attribute__((visibility("hidden"))) bool _CGEventPortSendActivationToken(const char* token, pid_t pid);
__attribute__((visibility("hidden"))) void _CGSActivationTokenReceived(const char* token, size_t length);

#pragma GCC visibility push(hidden)
// Taps of other processes (CGEventTap.m keeps them in its chain, CGEventPort.m talks to the processes). A process that
// receives an event for one of its windows sends it to the taps of the others before it hands it to its application.
typedef struct {
    uint32_t tapId;
    uint32_t location, placement, options;
    int32_t pid; // the process the tap was made for, or 0
    uint32_t enabled;
    uint64_t mask;
    uint64_t created; // of the clock all processes have
} CGEventTapDescription;

enum {
    kCGTapEventPosted = 1, // posted by the sending process, and it will arrive once more from the window system
    kCGTapEventListenOnly = 2, // no answer is waited for
};
enum { kCGTapAnswerUnchanged, kCGTapAnswerChanged, kCGTapAnswerDropped };

// Identifies an event a process waits for: only that process can tell what the numbers mean.
typedef struct {
    uint64_t pass;
    uint32_t seq;
} CGTapTicket;

// CGEventPort.m, for the process that has the event. False: the tap did not get it.
extern bool _CGEventPortSendToTap(mach_port_t port, uint32_t tapId, CGEventRef event, CGTapTicket ticket, uint32_t flags);
extern void _CGEventPortTellTimeout(mach_port_t port, uint32_t tapId);
// CGEventPort.m, for the process that has the tap. `event` is NULL unless it was changed.
extern void _CGEventPortAnswer(mach_port_t port, CGTapTicket ticket, int answer, CGEventRef event);
extern void _CGEventPortPostAfterTap(mach_port_t port, CGTapTicket ticket, CGEventRef event);
// The taps of this process have changed: the others make their list again.
extern void _CGEventPortTapsChanged(void);

// CGEventTap.m, called with what other processes sent. `owner` and `asker` are from the audit trailer, `port` is what launchd has for it.
extern void _CGEventTapSetForeign(pid_t owner, mach_port_t port, const CGEventTapDescription* taps, int count);
extern void _CGEventTapOwnerDied(mach_port_t port);
extern void _CGEventTapAnswered(CGTapTicket ticket, pid_t owner, int answer, CGEventRef event);
extern void _CGEventTapPostedAfter(CGTapTicket ticket, pid_t owner, CGEventRef event);
extern int _CGEventTapDescribe(CGEventTapDescription* taps, int room);
// Takes over the reference to `port`, the send right the answer goes to.
extern void _CGEventTapRequested(uint32_t tapId, pid_t asker, CGEventRef event, CGTapTicket ticket, uint32_t flags, mach_port_t port);
extern void _CGEventTapTimedOut(uint32_t tapId, pid_t asker);
// An event this process has posted came back to it, not to another process.
extern void _CGEventTapForgetSeen(CGEventRef event);

#pragma GCC visibility pop

// What is sent to a tap's port: pointers within this process only.
struct TapMachMessage {
    mach_msg_header_t header;
    void* pass;
    uint32_t listenOnly;
    uint32_t seq;
};

#ifdef __cplusplus
}
#endif

#endif
