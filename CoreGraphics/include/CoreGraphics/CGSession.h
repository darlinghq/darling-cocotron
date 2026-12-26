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

#ifndef CGSESSION_H
#define CGSESSION_H

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphicsExport.h>

CF_IMPLICIT_BRIDGING_ENABLED

// The caller's window server session, to be released by the caller, or NULL outside a GUI session.
COREGRAPHICS_EXPORT CFDictionaryRef _Nullable CGSessionCopyCurrentDictionary(void);

CF_IMPLICIT_BRIDGING_DISABLED

// Keys of the session dictionary. Applications compile the strings in, so the spellings (most have
// "CGSSession", the last one "CGSession") have to stay as they are.
#define kCGSessionUserIDKey CFSTR("kCGSSessionUserIDKey")         // CFNumber, unsigned 32 bit
#define kCGSessionUserNameKey CFSTR("kCGSSessionUserNameKey")     // CFString, the short name
#define kCGSessionConsoleSetKey CFSTR("kCGSSessionConsoleSetKey") // CFNumber, unsigned 32 bit
#define kCGSessionOnConsoleKey CFSTR("kCGSSessionOnConsoleKey")   // CFBoolean
#define kCGSessionLoginDoneKey CFSTR("kCGSessionLoginDoneKey")    // CFBoolean

#endif
