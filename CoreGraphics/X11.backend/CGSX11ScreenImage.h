/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#ifndef CGSX11SCREENIMAGE_H
#define CGSX11SCREENIMAGE_H

#include <CoreGraphics/CGImage.h>
#include <X11/Xlib.h>

typedef struct CGSX11ScreenReader CGSX11ScreenReader;

// Whether the server has a screen of its own, which clients can read and drive with input. The rootless Xwayland of a
// desktop session has not: the compositor shows its windows among others, nothing is drawn into its root window, and
// input given to it reaches X clients only. A rootful one is a complete screen in a window.
BOOL CGSX11ServerHasOwnScreen(Display *display);

// Reads the pixels of the screen of the server named by DISPLAY, over a connection of its own: captures
// run on their callers' threads, and must not take events off the connection the run loop watches.
// NULL when the server has no screen of its own.
CGSX11ScreenReader *CGSX11ScreenReaderCreate(void);
void CGSX11ScreenReaderDestroy(CGSX11ScreenReader *reader);

// An opaque image of the root window rectangle, in device pixels, with the pointer's picture drawn
// into it when asked. Parts outside the screen are black. NULL on failure. The caller releases it.
// Not thread safe: the caller serialises the calls.
CGImageRef CGSX11ScreenReaderCopyImage(CGSX11ScreenReader *reader, int x, int y, int width, int height, BOOL showsCursor);

#endif
