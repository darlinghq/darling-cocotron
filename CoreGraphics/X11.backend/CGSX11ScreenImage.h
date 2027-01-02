/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#ifndef CGSX11SCREENIMAGE_H
#define CGSX11SCREENIMAGE_H

#include <CoreGraphics/CGImage.h>
#include <Foundation/NSObjCRuntime.h>
#include <X11/Xlib.h>
#include <sys/types.h>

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
// Not thread safe: the caller serialises the calls. When the caller holds the server (see below), this function releases it.
CGImageRef CGSX11ScreenReaderCopyImage(CGSX11ScreenReader *reader, int x, int y, int width, int height, BOOL showsCursor);

// A window that a reader made for itself has this property. It is no part of the screen for any reader.
#define X11_SCREEN_READER_ATOM "_DARLING_CGS_SCREEN_READER"

// The reader's connection, for its caller to look at the windows with.
Display *CGSX11ScreenReaderDisplay(CGSX11ScreenReader *reader);

// Between these two no other client's request is carried out, so that nothing on the screen changes, except that the windows
// of a client whose process ends can go. Until the release the caller must not wait for another connection to the server, nor
// take a lock under which another thread may do so.
void CGSX11ScreenReaderHoldServer(CGSX11ScreenReader *reader);
void CGSX11ScreenReaderReleaseServer(CGSX11ScreenReader *reader);

typedef struct {
	Window window; // a child of the root window
	Window client; // the application's window: the same, or one in it, or None
	pid_t owner; // the Darling process that the client belongs to, or 0
	NSInteger number; // the client's in the window list
	BOOL shared; // its owner lets other programs read it
	BOOL viewable;
	int x, y, width, height; // on the screen, inside the border
} CGSX11ScreenWindow;

// The windows on the screen, and the hidden ones when asked, bottom to top. NULL when the server does not tell all about
// them, so that nobody takes a window that must not be read for one that can. The caller holds the server, and frees the
// list.
CGSX11ScreenWindow *CGSX11ScreenReaderCopyWindowList(CGSX11ScreenReader *reader, BOOL hidden, int *count);

// A window that is not shared can be in the root window's pixels when it is gone, or hidden, until whatever draws there has
// done so: a compositing window manager, which can also let it fade out, or the window below it. So the root window is not
// read from the time such a window exists, hidden or not, until its pixels are known to be gone: every window on the screen
// has drawn itself since they were taken off it. Nothing tells what a compositing window manager has drawn, so while there is
// one that time does not end.
// The caller of these three holds the server.
// Whether that time lasts. YES as well when the server does not say.
BOOL CGSX11ScreenReaderMayShowUnsharedWindows(CGSX11ScreenReader *reader);
// Whether it can end, by the list of all windows, hidden ones too.
BOOL CGSX11ScreenReaderSettled(CGSX11ScreenReader *reader, const CGSX11ScreenWindow *windows, int count);
// Ends it, once the windows on the screen are prepared, unless one of them has not drawn itself, or the server does not keep
// its pixels.
void CGSX11ScreenReaderForgetUnsharedWindows(CGSX11ScreenReader *reader, const CGSX11ScreenWindow *windows, int count);

// Whether there is a compositing window manager. It has the server keep the pixels of all windows itself.
BOOL CGSX11ScreenReaderIsComposited(CGSX11ScreenReader *reader);

// Whether the server and this process can put a picture of chosen windows together.
BOOL CGSX11ScreenReaderComposes(CGSX11ScreenReader *reader);

// A window that comes to the screen has the screen's pixels until it is drawn, and those can be of a window that a picture
// leaves out. So while a compositing window manager has the server keep the windows' pixels, the reader watches the windows.
// The first function starts that and returns the file descriptor of the reader's connection, or -1 when there is nothing to
// watch. The caller holds the server. Whenever the descriptor can be read, the caller calls the second one, soon, and does not
// hold the server.
int CGSX11ScreenReaderWatch(CGSX11ScreenReader *reader);
void CGSX11ScreenReaderFollow(CGSX11ScreenReader *reader);

// Prepares a picture of the first `count` of `all` windows. NO while it is worth waiting for a window to draw itself: the
// caller releases the server, and asks again a little later, for the `last` time some time. A window that has not drawn itself
// by then is waited for again only when `patient`. The caller holds the server.
BOOL CGSX11ScreenReaderPrepareWindows(CGSX11ScreenReader *reader, const CGSX11ScreenWindow *windows, int count, int all,
	BOOL patient, BOOL last);

// The same rectangle with these windows alone, bottom to top, each with all of its own pixels wherever other windows cover
// it. With `screen` over the root window's background, as an opaque image; a part that a window's owner did not draw in time
// is then left out of the picture, and the background is black while there is a compositing window manager. Without `screen`
// the rest is transparent, and there is no image when a part is missing. NULL as well where it cannot be done.
// The caller holds the server, and this function releases it.
CGImageRef CGSX11ScreenReaderCopyWindows(CGSX11ScreenReader *reader, const CGSX11ScreenWindow *windows, int count,
	BOOL screen, int x, int y, int width, int height, BOOL showsCursor);

#endif
