/*
 This file is part of Darling.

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

// Prototypes from WebKit PAL CoreGraphicsSPI.h (BSD), vendored at
// src/external/WebCore/PAL/pal/spi/cg/CoreGraphicsSPI.h.

#ifndef CGSSERVERSPI_H
#define CGSSERVERSPI_H

#include <stdint.h>
#include <CoreGraphics/CGError.h>
#include <CoreGraphics/CGEventTypes.h>
#include <CoreGraphics/CGGeometry.h>
#include <CoreFoundation/CFArray.h>
#include <mach/port.h>
#include <stdbool.h>
#include <CoreGraphics/CoreGraphicsExport.h>

typedef uint32_t CGSConnectionID;
typedef uint32_t CGSWindowID;

COREGRAPHICS_EXPORT CGSConnectionID CGSMainConnectionID(void);
// Pointer location in global display coordinates, origin at the top left.
COREGRAPHICS_EXPORT CGPoint CGSCurrentInputPointerPosition(void);
COREGRAPHICS_EXPORT CGError CGSSetWindowAlpha(CGSConnectionID, CGSWindowID, float alpha);
COREGRAPHICS_EXPORT CGError CGSSetWindowBackgroundBlurRadius(CGSConnectionID, CGSWindowID, int radius);
COREGRAPHICS_EXPORT CGError CGSSetWindowBackgroundBlurRadiusStyle(CGSConnectionID, CGSWindowID, int radius, int style);

// Properties of a connection, set and read by the connection that owns them. A property that was
// never set reads as NULL; setting NULL removes it.
COREGRAPHICS_EXPORT CGError CGSSetConnectionProperty(CGSConnectionID cid, CGSConnectionID ownerCid, CFStringRef key, CFTypeRef value);
COREGRAPHICS_EXPORT CGError CGSCopyConnectionProperty(CGSConnectionID cid, CGSConnectionID ownerCid, CFStringRef key, CFTypeRef *value);

// Notifications the window server sends to a connection about its windows.
typedef void (*CGSNotifyConnectionProcPtr)(uint32_t type, void *data, uint32_t dataLength, void *arg, CGSConnectionID cid);
COREGRAPHICS_EXPORT CGError CGSRegisterConnectionNotifyProc(CGSConnectionID cid, CGSNotifyConnectionProcPtr proc, uint32_t type, void *arg);
// Stops what the same arguments registered. kCGErrorIllegalArgument when nothing did.
COREGRAPHICS_EXPORT CGError CGSRemoveConnectionNotifyProc(CGSConnectionID cid, CGSNotifyConnectionProcPtr proc, uint32_t type, void *arg);
// Chooses the windows, of any process, whose notifications the connection's procs get, instead of those chosen before; none
// ends them. The procs are called on the main thread, while its run loop runs, with the window's id (a uint32_t) as the data.
// QUIRK: private and not documented. Evidence, tier 4 (inference), as the public projects are about the SkyLight functions of
// the same names:
// - The arguments: yabai (https://github.com/asmvik/yabai, src/misc/extern.h).
// - The numbers: JankyBorders (https://github.com/FelixKratz/JankyBorders, src/events.h) and AltTab
//   (https://github.com/lwouis/alt-tab-macos, src/windowserver/WsEventRouting.swift).
// - The window's id as the data, and that a call replaces the previous one, seen on macOS 26.5: AltTab
//   (src/events/WindowServerEvents.swift).
// The errors are chosen here: kCGErrorInvalidConnection, kCGErrorIllegalArgument when none of the windows exists, and
// kCGErrorNotImplemented where the window system does not tell of windows (Wayland).
// Test: tests/coregraphics-cgs-window-notifications.m
enum {
	kCGSWindowClosed = 804,
	kCGSWindowMoved = 806,
	kCGSWindowResized = 807,
	kCGSWindowReordered = 808,
	kCGSWindowOrderedIn = 815,
	kCGSWindowOrderedOut = 816,
};
COREGRAPHICS_EXPORT CGError CGSRequestNotificationsForWindows(CGSConnectionID cid, const CGSWindowID *windowList, int windowCount);
COREGRAPHICS_EXPORT CGError CGSPackagesEnableConnectionOcclusionNotifications(CGSConnectionID cid, bool enable, bool *outCurrentVisibilityState);
COREGRAPHICS_EXPORT CGError CGSPackagesEnableConnectionWindowModificationNotifications(CGSConnectionID cid, bool enable, bool *outConnectionIsCurrentlyIdle);

// The events of a connection, for a program that reads them itself instead of through an event loop. Only the main
// connection has them here (kCGErrorNotImplemented for another one), and it shares them with the event loop of the process.
//
// QUIRK: neither function is documented. Declared as in Chromium (ui/display/mac/ca_display_link_mac.mm, BSD licence,
// https://chromium-review.googlesource.com/c/chromium/src/+/8289748), which also describes the message and the ownership of the
// event. The rest is black-box observation on macOS 26.7.3 (arm64). Test: tests/coregraphics-cgs-event-port.m
// - CGSGetEventPort: the port that gets a message, a header alone, when there are events to read; the reader then calls
//   CGEventCreateNextEvent until it returns NULL. The task has the receive and a send right, the queue limit is 1, and every
//   call gives the same port, which stays the connection's. kCGErrorFailure, with *port left alone, for an unknown connection.
// - CGEventCreateNextEvent: the oldest event, which the caller releases; NULL when there is none, or for an unknown connection.
// Input reaches the port while the main run loop runs, which is what reads the window system's connection.
COREGRAPHICS_EXPORT CGError CGSGetEventPort(CGSConnectionID cid, mach_port_t *port);
COREGRAPHICS_EXPORT CGEventRef CGEventCreateNextEvent(CGSConnectionID cid);

// Images of the windows' contents, one per window, or NULL when they cannot be captured.
COREGRAPHICS_EXPORT CFArrayRef CGSHWCaptureWindowList(CGSConnectionID cid, CGSWindowID *windowList, uint32_t windowCount, uint32_t options);

// Not from WebKit: the types are those of a public example (gist.github.com/softbrada/4890185831a2eafaba5492ffb79d7a3d).
// GUESS from the name: whether a process does not take its events. The argument is a ProcessSerialNumber.
COREGRAPHICS_EXPORT bool CGSEventIsAppUnresponsive(CGSConnectionID cid, const void *processSerialNumber);

#endif
