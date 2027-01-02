/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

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

#ifndef CGSHOSTSESSION_H
#define CGSHOSTSESSION_H

#include <CoreGraphics/CGBase.h>

#ifdef __cplusplus
extern "C" {
#endif

// The value of one of the variables that name the host's window system (DISPLAY, WAYLAND_DISPLAY, XAUTHORITY,
// XDG_RUNTIME_DIR, DARLING_APPKIT_BACKEND), or NULL. It comes from the process' environment. A process that was started
// with neither DISPLAY nor WAYLAND_DISPLAY gets the values of the nearest ancestor that was started with one.
// Ask for these variables here and not with getenv(), before the first connection to the window system.
CG_EXTERN const char *_CGSHostSessionVariable(const char *name);

#ifdef __cplusplus
}
#endif

#endif
