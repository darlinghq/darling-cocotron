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

#include <CoreGraphics/CGSDisplaySPI.h>
#include <stdio.h>
#include <stdlib.h>

CGDirectDisplayID CGSMainDisplayID(void)
{
    return CGMainDisplayID();
}

CGDisplayErr CGSGetOnlineDisplayList(uint32_t maxDisplays, CGDirectDisplayID *displays, uint32_t *outDisplayCount)
{
    return CGGetOnlineDisplayList(maxDisplays, displays, outDisplayCount);
}

// The CGS spelling of CGDisplayCopyColorSpace(): the colour space comes back through the second argument, retained,
// and the function returns kCGErrorSuccess.
//
// QUIRK: any display id succeeds, one that names no display included (observed with 0 and with a connection id
// in the display position). Not documented. Evidence: black-box observation on macOS 15.8.4, arm64 and x86_64
// (tier 2); the argument roles come from which argument the call wrote through. A NULL output pointer made the
// original crash; it is not observed to return, so it fails with kCGErrorIllegalArgument here.
// Test: tests/coregraphics-cgs-copy-display-color-space.c
CGError CGSCopyDisplayColorSpace(CGDirectDisplayID display, CGColorSpaceRef *outColorSpace)
{
    if (outColorSpace == NULL)
        return kCGErrorIllegalArgument;
    *outColorSpace = CGDisplayCopyColorSpace(display);
    return *outColorSpace != NULL ? kCGErrorSuccess : kCGErrorFailure;
}

// The result is the answer itself, not an error code. Measured on macOS 26.7.3 with one built-in unmirrored
// display, for both queries here: 0 for the main display, display 0 is answered like the main display, and an
// unknown display gives -1. No display at all: -1 is a guess, not measured.
// Test: tests/coregraphics-cgs-display-spi.m
CGError CGSDisplayStatusQuery(CGDirectDisplayID display, CGSDisplayQuery query)
{
    // 7 is what Preview asks. Its meaning is not published.
    if (query != 7 && query != CGSDisplayQueryMirrorStatus) {
        fprintf(stderr, "CoreGraphics: CGSDisplayStatusQuery: query %d is not implemented\n", (int) query);
        abort();
    }
    if (display == kCGNullDirectDisplay)
        display = CGMainDisplayID();
    if (!CGDisplayIsOnline(display))
        return (CGError) -1;
    // The 1 for a mirrored display is a reading of the published name, not measured, and cannot happen while
    // CGDisplayMirrorsDisplay() is a stub.
    if (query == CGSDisplayQueryMirrorStatus)
        return (CGError) (CGDisplayIsInMirrorSet(display) ? 1 : 0);
    // Query 7: the value measured on that one Mac.
    return (CGError) 0;
}

// What it boosts is not published and there is nothing to boost here: it succeeds and does nothing. GUESS: its
// arguments are unknown, so none is read. Preview calls it while it opens a document.
CGError CGSSetDisplayAcceleratorBoost(void)
{
    return kCGErrorSuccess;
}
