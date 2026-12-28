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

// What the portal clients of the backend share.

#ifndef CGSWAYLANDPORTAL_H
#define CGSWAYLANDPORTAL_H

#include <dbus/dbus.h>

// A connection of its own to the session bus, or NULL.
extern DBusConnection *CGSWaylandPortalConnect(void);
// Tells the portal which application the connection belongs to. Returns the reply (the caller unreferences it), NULL
// from a portal that does not want to know.
extern DBusMessage *CGSWaylandPortalRegister(DBusConnection *bus);

#endif
