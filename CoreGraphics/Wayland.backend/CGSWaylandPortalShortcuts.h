/* Copyright (C) 2026 Lubos Dolezel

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

// The xdg-desktop-portal GlobalShortcuts client of the CoreGraphics Wayland backend. A session
// offers the connection's registered hot keys to the desktop; the desktop asks the user to confirm
// them and reports presses and releases as Activated and Deactivated signals, which are posted into
// the same CGS event stream as the keys of the local wl_keyboard.
//
// The portal is optional: when no session bus, portal or backend is available, registration still
// succeeds and the hot keys keep working while the process has the keyboard focus.

#ifndef CGSWAYLANDPORTALSHORTCUTS_H
#define CGSWAYLANDPORTALSHORTCUTS_H

#import <CoreFoundation/CFSocket.h>
#import <Foundation/NSObject.h>
#include <dbus/dbus.h>

@class CGSConnectionWayland;
@class NSDictionary;
@class NSMutableSet;
@class NSNumber;
@class NSString;

@interface CGSWaylandPortalShortcuts : NSObject {
    // The connection owns this object.
    CGSConnectionWayland *_connection;
    DBusConnection *_bus;
    CFSocketRef _socket;
    CFRunLoopSourceRef _source;
    NSString *_portalOwner;
    NSString *_sessionPath;
    NSString *_requestPath;
    // What _requestPath answers: 1 CreateSession, 2 ListShortcuts, 3 BindShortcuts, 4 BindShortcuts to
    // have old IDs forgotten.
    int _requestKind;
    // A hot key set changed while a request was in flight; rebuild the session after it answers.
    BOOL _restartRequested;
    unsigned long long _counter;
    // The shortcut IDs of the session, each with the hot keys it stands for (NSArrays of what
    // -enabledHotKeysForPortal returns).
    NSDictionary *_hotKeysByShortcutID;
    // The shortcuts that the desktop has for the app id, by ID, with their descriptions. Programs may
    // share an app id.
    NSDictionary *_listedShortcuts;
    // Shortcuts with IDs of the old form were looked for and forgotten.
    BOOL _forgotOldIDs;
    // How often the portal went away since the date.
    int _losses;
    CFAbsoluteTime _firstLoss;
    // The IDs that have a key, those that were bound for the first time and may have one, those that the
    // program's own keyboard reported without one, and the uids whose press has not yet had a release.
    NSMutableSet *_boundIDs;
    NSMutableSet *_newIDs;
    NSMutableSet *_localIDs;
    NSMutableSet *_pressedUIDs;
}

- (instancetype) initWithConnection: (CGSConnectionWayland *) connection;
- (void) invalidate;
// The registered hot keys changed: offer the current set in a new session.
- (void) hotKeysDidChange;
// Whether the desktop reports this uid, for a press that the program's own keyboard is about to report. If
// not, that press is noted, so that the portal does not report it a second time.
- (BOOL) takesLocalPressOfUID: (int) uid;

@end

#endif
