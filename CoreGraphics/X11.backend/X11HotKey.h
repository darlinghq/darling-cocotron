/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

// Global key grabs of the X11 backend: a key with modifiers is grabbed on the
// root window, so its presses and releases reach this connection wherever the
// keyboard focus is. Plain C on Xlib (no CoreGraphics, no Objective-C), so that
// tests/x11-hotkey-grab.c can build this file natively and run it on an Xvfb.
//
// A passive grab is exclusive in X11: while one client holds a key and
// modifier combination, another client's attempt fails with BadAccess. The
// grab is also made for every combination of the lock modifiers (Caps Lock
// and Num Lock), because X11 matches the modifier state exactly and a hot
// key must work whatever the locks are. Which state bits stand for Option,
// Command and Num Lock is the server's modifier mapping (X11ModifierMap.h).

#ifndef X11HOTKEY_H
#define X11HOTKEY_H

#include <pthread.h>
#include <stdbool.h>
#include <X11/Xlib.h>
#include "X11ModifierMap.h"

#ifdef DARLING
#include <elfcalls.h>
#else // the native build of tests/x11-hotkey-grab.c
#define ELFCALLS_STRIP(fn) (fn)
#define ELFCALLS_SIGN(raw) (raw)
#endif

enum
{
	// The modifiers that take part in matching a hot key. Caps Lock and Num
	// Lock never do.
	X11HotKeyRelevantModifiers = X11ModifierShift | X11ModifierControl | X11ModifierOption | X11ModifierCommand,
};

typedef enum
{
	X11HotKeyGrabbed = 0,
	X11HotKeyGrabBusy,      // another client holds the combination
	X11HotKeyGrabFailed,    // some other X error
} X11HotKeyGrabResult;

// The modifiers of a hot key, as X11ModifierMap.h names them
static inline unsigned X11HotKeyModifiers(bool shift, bool control, bool option, bool command)
{
	return (shift ? X11ModifierShift : 0) | (control ? X11ModifierControl : 0) | (option ? X11ModifierOption : 0)
		| (command ? X11ModifierCommand : 0);
}

// Whether a key event's state selects the hot key with the given modifiers
static inline bool X11HotKeyMatches(const X11ModifierMap* map, unsigned eventState, unsigned modifiers)
{
	return (X11ModifiersForState(map, eventState) & X11HotKeyRelevantModifiers) == modifiers;
}

// The state bits a hot key with the given modifiers is grabbed with: every
// combination of the bits that stand for exactly those modifiers. Only bits that
// a key drives count: with no key for one of the modifiers there is no
// combination, and the hot key is not grabbed at all.
static inline int X11HotKeyGrabMasks(const X11ModifierMap* map, unsigned modifiers, unsigned char masks[256])
{
	unsigned driven = 0, relevant = 0;
	for (int code = 0; code < 256; code++)
		driven |= map->keyMask[code];
	for (int bit = 0; bit < 8; bit++)
	{
		if (map->meaning[bit] & X11HotKeyRelevantModifiers)
			relevant |= driven & (1u << bit);
	}
	int count = 0;
	for (unsigned mask = 0; mask < 256; mask++)
	{
		if ((mask & ~relevant) == 0 && X11HotKeyMatches(map, mask, modifiers))
			masks[count++] = (unsigned char) mask;
	}
	return count;
}

// The state bits of Caps Lock and Num Lock
static inline unsigned X11HotKeyLockMask(const X11ModifierMap* map)
{
	unsigned locks = 0;
	for (int bit = 0; bit < 8; bit++)
	{
		if ((map->meaning[bit] & (X11ModifierCapsLock | X11ModifierNumLock))
				&& !(map->meaning[bit] & X11HotKeyRelevantModifiers))
			locks |= 1u << bit;
	}
	return locks;
}

// Xlib reports a failed request later and process-wide, so the grab swaps in
// an error handler for the duration of a synchronised request.
static pthread_mutex_t x11HotKeyErrorLock = PTHREAD_MUTEX_INITIALIZER;
static Display* x11HotKeyErrorDisplay;
static int x11HotKeyErrorCode;
static XErrorHandler x11HotKeyPreviousHandler;

static int X11HotKeyErrorHandler(Display* display, XErrorEvent* event)
{
	if (display == x11HotKeyErrorDisplay)
	{
		if (x11HotKeyErrorCode == 0)
			x11HotKeyErrorCode = event->error_code;
		return 0;
	}
	return x11HotKeyPreviousHandler
		? ((XErrorHandler) ELFCALLS_SIGN(x11HotKeyPreviousHandler))(display, event) : 0;
}

// Grabs keycode with the state bits `mask`, and with every combination of the
// bits of `locks` added, on the root window. Either every variant is grabbed or
// none is.
static inline X11HotKeyGrabResult X11HotKeyGrab(Display* display, int keycode, unsigned mask, unsigned locks)
{
	Window root = DefaultRootWindow(display);
	X11HotKeyGrabResult result = X11HotKeyGrabbed;

	pthread_mutex_lock(&x11HotKeyErrorLock);
	x11HotKeyErrorDisplay = display;
	x11HotKeyErrorCode = 0;
	x11HotKeyPreviousHandler = XSetErrorHandler(ELFCALLS_STRIP(X11HotKeyErrorHandler));

	unsigned variant = 0;
	do
		XGrabKey(display, keycode, mask | variant, root, False, GrabModeAsync, GrabModeAsync);
	while ((variant = (variant - locks) & locks) != 0); // the next subset of the lock bits
	XSync(display, False);

	if (x11HotKeyErrorCode != 0)
	{
		result = x11HotKeyErrorCode == BadAccess ? X11HotKeyGrabBusy : X11HotKeyGrabFailed;
		// The variants that were granted
		do
			XUngrabKey(display, keycode, mask | variant, root);
		while ((variant = (variant - locks) & locks) != 0);
		XSync(display, False);
	}

	XSetErrorHandler(x11HotKeyPreviousHandler);
	x11HotKeyErrorDisplay = NULL;
	pthread_mutex_unlock(&x11HotKeyErrorLock);
	return result;
}

static inline void X11HotKeyUngrab(Display* display, int keycode, unsigned mask, unsigned locks)
{
	Window root = DefaultRootWindow(display);

	unsigned variant = 0;
	do
		XUngrabKey(display, keycode, mask | variant, root);
	while ((variant = (variant - locks) & locks) != 0);
	XFlush(display);
}

#endif
