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

#include <CoreGraphics/CGSSessionSPI.h>
#include <CoreGraphics/CGSession.h>

// The documented user name key is CFSTR("kCGSSessionUserNameKey") (CGSession.h, kCGSessionUserNameKey).
const CFStringRef kCGSSessionUserNameKey = CFSTR("kCGSSessionUserNameKey");
// GUESS: the long user name key follows the same spelling; no public header gives its string.
const CFStringRef kCGSSessionLongUserNameKey = CFSTR("kCGSSessionLongUserNameKey");

// Measured on macOS 26 (cristim/darling Actions run 52124823107): the entries of the public dictionary with equal values,
// and one more, which is not known and left out here. Test: coregraphics-cgs-session-properties.c.
CFDictionaryRef CGSSessionCopyCurrentSessionProperties(void) {
    return CGSessionCopyCurrentDictionary();
}
