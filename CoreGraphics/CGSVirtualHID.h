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

// The window system's keyboard and pointer input as the input of the HID devices the machine has.
//
// A program that enumerates HID devices (IOHIDManager) must find a keyboard and a pointer and see
// them work. When iokitd cannot publish real ones (the evdev nodes are not readable, a container)
// it publishes a built-in keyboard and pointer, and the processes that receive window system
// events post those events to them: the events of the window system enter the process through
// _CGSEventStreamPost(), which hands each key, button, motion and scroll event on here. Nothing
// happens when the devices do not exist (the real devices deliver the events instead).

#ifndef COREGRAPHICS_CGSVIRTUALHID_H
#define COREGRAPHICS_CGSVIRTUALHID_H

#include <CoreGraphics/CoreGraphics.h>

CF_EXTERN_C_BEGIN

// Posts an event of the window system to the built-in devices, if there are any
extern void _CGSVirtualHIDPost(CGEventRef event);
// The window lost the keyboard focus: the keys and buttons this process pressed are released
extern void _CGSVirtualHIDReleaseAll(void);

CF_EXTERN_C_END

#endif
