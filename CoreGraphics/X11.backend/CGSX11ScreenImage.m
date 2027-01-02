/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// See CGSX11ScreenImage.h. The pixels come with the MIT-SHM extension where the server can attach a
// segment of ours, else with XGetImage().
//
// The picture of chosen windows is put together by the server (RENDER) from the windows' own pixmaps
// (COMPOSITE), which hold what other windows cover on the screen.
#import "CGSX11ScreenImage.h"
#import "CGSWindowX11.h"
#import "X11Image.h"
#import "X11WindowOwner.h"
#import <CoreGraphics/CGBitmapContext.h>
#import <CoreGraphics/CGColorSpace.h>
#import <CoreGraphics/CGWindowPrivate.h>
#import <Foundation/NSObjCRuntime.h>

#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// MIT-SHM needs a System V segment, which is made with the host's C library, and the pointer's picture
// needs libXfixes: host code and memory that is loaded at run time, which emulated programs (i386
// among them) cannot call without a declared signature. Those do without both, and without the pictures
// of chosen windows, which need libXcomposite, libXdamage and libXrender too.
#if defined(__x86_64__)
#define HOST_LIBRARIES 1
#include <X11/extensions/XShm.h>
#include <X11/extensions/Xfixes.h>
#include <X11/extensions/Xrender.h>
#include <X11/extensions/composite.h>
#include <X11/extensions/damagewire.h>
#include <X11/extensions/shape.h>
#include <elfcalls.h>

extern struct elf_calls *_elfcalls;

// A window whose own pixels are read: it is redirected to a pixmap for as long as the reader exists, which is why its
// owner closes it when it is not used.
typedef struct {
	Window window; // a child of the root window
	Picture picture;
	BOOL blended; // its pixels have alpha
	int width, height, border;
	// Until the window has been drawn everywhere: what was drawn since the pixmap was made, and the part that
	// was not. The server fills a new pixmap with what the screen shows. That is other windows' pixels where they cover it,
	// and where they did until now, for as long as the owner has not drawn there.
	XID damage;
	XserverRegion missing;
	BOOL leftovers; // the pixmap can still have such pixels: the window is in no picture
	BOOL answered; // the owner has drawn something since it was asked, not only the server the background
	BOOL waited; // in vain
	// A compositing window manager had the server keep its pixels before the reader did: they are what that one shows,
	// so the window is in a picture as it is. Blanking it would lose what its owner does not draw again, such as OpenGL.
	// But a pixmap that is made while the reader watches the screen starts with the screen's pixels as well. `damage` and
	// `missing` (None: all of it) are then about what the owner has drawn in it.
	BOOL composited;
	BOOL watched; // nothing was drawn in the pixmap before the damage was there to tell
	CFAbsoluteTime noticed; // else when the damage was made
	BOOL asked; // its owner, to draw it again
} ReaderWindow;
#endif

// What does not change about a child of the root window while its owner's window is in it
typedef struct {
	Window window, client;
	pid_t owner;
	NSInteger number;
	BOOL readers; // a reader's own
} KnownWindow;

struct CGSX11ScreenReader {
	Display *display;
	BOOL holdsServer;
	KnownWindow *known;
	int knownCount;
#if HOST_LIBRARIES
	// libXfixes, loaded at run time, for the pointer's picture
	Bool (*queryFixes)(Display *, int *, int *);
	Status (*queryFixesVersion)(Display *, int *, int *);
	XFixesCursorImage *(*cursorImage)(Display *);
	// The host's System V shared memory calls
	int (*shmGet)(int, size_t, int);
	void *(*shmAt)(int, const void *, int);
	int (*shmDt)(const void *);
	int (*shmCtl)(int, int, void *);
	BOOL shmUsable;
	XShmSegmentInfo segment;
	XImage *image; // in the segment, of the size asked for last

	// For the pictures of chosen windows
	BOOL composes;
	Bool (*queryComposite)(Display *, int *, int *);
	void (*redirectWindow)(Display *, Window, int);
	Pixmap (*nameWindowPixmap)(Display *, Window);
	Bool (*queryDamage)(Display *, int *, int *);
	XID (*createDamage)(Display *, Drawable, int);
	void (*destroyDamage)(Display *, XID);
	void (*subtractDamage)(Display *, XID, XserverRegion, XserverRegion);
	XserverRegion (*createRegion)(Display *, XRectangle *, int);
	XserverRegion (*createWindowRegion)(Display *, Window, int);
	void (*destroyRegion)(Display *, XserverRegion);
	void (*subtractRegion)(Display *, XserverRegion, XserverRegion, XserverRegion);
	void (*intersectRegion)(Display *, XserverRegion, XserverRegion, XserverRegion);
	XRectangle *(*fetchRegion)(Display *, XserverRegion, int *);
	void (*setPictureClip)(Display *, XID, int, int, XserverRegion);
	Bool (*queryRender)(Display *, int *, int *);
	XRenderPictFormat *(*visualFormat)(Display *, Visual *);
	XRenderPictFormat *(*standardFormat)(Display *, int);
	Picture (*createPicture)(Display *, Drawable, XRenderPictFormat *, unsigned long, XRenderPictureAttributes *);
	void (*freePicture)(Display *, Picture);
	void (*composite)(Display *, int, Picture, Picture, Picture, int, int, int, int, int, int, unsigned, unsigned);
	void (*fill)(Display *, int, Picture, XRenderColor *, int, int, unsigned, unsigned);
	ReaderWindow *windows;
	int windowCount;
	BOOL watches; // the children of the root window
	Window backdrop; // shows the root window's background and nothing else, itself not on the screen
	Picture backdropPicture;
	int backdropWidth, backdropHeight;
#endif
};

#if HOST_LIBRARIES
static void *hostSymbol(const char *library, const char *name) {
	if (_elfcalls == NULL)
		return NULL;
	void *handle = ELFCALL(_elfcalls, dlopen)(library);
	if (handle == NULL)
		return NULL;
	void *raw = ELFCALL(_elfcalls, dlsym)(handle, name);
	return raw == NULL ? NULL : ELFCALLS_SIGN(raw);
}
#endif

BOOL CGSX11ServerHasOwnScreen(Display *display) {
	int opcode, event, error;
	if (!XQueryExtension(display, "XWAYLAND", &opcode, &event, &error))
		return YES;

	// Copying a pixel of the root window and what covers it, the server says whether the pixel was there (the
	// core protocol's graphics exposures). Without an answer it is taken for the desktop's server.
	Window root = DefaultRootWindow(display);
	XGCValues values = { .subwindow_mode = IncludeInferiors, .graphics_exposures = True };
	XEvent answer;

	XLockDisplay(display);
	Pixmap pixel = XCreatePixmap(display, root, 1, 1, DefaultDepth(display, DefaultScreen(display)));
	GC gc = XCreateGC(display, pixel, GCSubwindowMode | GCGraphicsExposures, &values);
	XCopyArea(display, root, pixel, gc, 0, 0, 1, 1, 0, 0);
	XSync(display, False);
	BOOL own = XCheckTypedWindowEvent(display, pixel, NoExpose, &answer);
	if (!own)
		XCheckTypedWindowEvent(display, pixel, GraphicsExpose, &answer);
	XFreeGC(display, gc);
	XFreePixmap(display, pixel);
	XUnlockDisplay(display);
	return own;
}

CGSX11ScreenReader *CGSX11ScreenReaderCreate(void) {
	Display *display = XOpenDisplay(NULL);
	if (display == NULL)
		return NULL;
	CGSX11ScreenReader *reader = NULL;
	if (!CGSX11ServerHasOwnScreen(display) || (reader = calloc(1, sizeof(*reader))) == NULL) {
		XCloseDisplay(display);
		return NULL;
	}
	reader->display = display;

#if HOST_LIBRARIES
	reader->queryFixes = hostSymbol("libXfixes.so.3", "XFixesQueryExtension");
	reader->queryFixesVersion = hostSymbol("libXfixes.so.3", "XFixesQueryVersion");
	reader->cursorImage = hostSymbol("libXfixes.so.3", "XFixesGetCursorImage");
	int event, error, major, minor;
	if (!reader->queryFixes || !reader->queryFixesVersion || !reader->cursorImage ||
		!reader->queryFixes(display, &event, &error) || !reader->queryFixesVersion(display, &major, &minor))
		reader->cursorImage = NULL;

	reader->shmGet = hostSymbol("libc.so.6", "shmget");
	reader->shmAt = hostSymbol("libc.so.6", "shmat");
	reader->shmDt = hostSymbol("libc.so.6", "shmdt");
	reader->shmCtl = hostSymbol("libc.so.6", "shmctl");
	reader->shmUsable = reader->shmGet && reader->shmAt && reader->shmDt && reader->shmCtl && XShmQueryExtension(display);

	struct { void *function; const char *library, *name; } functions[] = {
		{ &reader->queryComposite, "libXcomposite.so.1", "XCompositeQueryExtension" },
		{ &reader->redirectWindow, "libXcomposite.so.1", "XCompositeRedirectWindow" },
		{ &reader->nameWindowPixmap, "libXcomposite.so.1", "XCompositeNameWindowPixmap" },
		{ &reader->queryDamage, "libXdamage.so.1", "XDamageQueryExtension" },
		{ &reader->createDamage, "libXdamage.so.1", "XDamageCreate" },
		{ &reader->destroyDamage, "libXdamage.so.1", "XDamageDestroy" },
		{ &reader->subtractDamage, "libXdamage.so.1", "XDamageSubtract" },
		{ &reader->createRegion, "libXfixes.so.3", "XFixesCreateRegion" },
		{ &reader->createWindowRegion, "libXfixes.so.3", "XFixesCreateRegionFromWindow" },
		{ &reader->destroyRegion, "libXfixes.so.3", "XFixesDestroyRegion" },
		{ &reader->subtractRegion, "libXfixes.so.3", "XFixesSubtractRegion" },
		{ &reader->intersectRegion, "libXfixes.so.3", "XFixesIntersectRegion" },
		{ &reader->fetchRegion, "libXfixes.so.3", "XFixesFetchRegion" },
		{ &reader->setPictureClip, "libXfixes.so.3", "XFixesSetPictureClipRegion" },
		{ &reader->queryRender, "libXrender.so.1", "XRenderQueryExtension" },
		{ &reader->visualFormat, "libXrender.so.1", "XRenderFindVisualFormat" },
		{ &reader->standardFormat, "libXrender.so.1", "XRenderFindStandardFormat" },
		{ &reader->createPicture, "libXrender.so.1", "XRenderCreatePicture" },
		{ &reader->freePicture, "libXrender.so.1", "XRenderFreePicture" },
		{ &reader->composite, "libXrender.so.1", "XRenderComposite" },
		{ &reader->fill, "libXrender.so.1", "XRenderFillRectangle" },
	};
	reader->composes = reader->cursorImage != NULL;
	for (size_t i = 0; i < sizeof(functions) / sizeof(functions[0]); i++) {
		void *symbol = hostSymbol(functions[i].library, functions[i].name);
		*(void **) functions[i].function = symbol;
		reader->composes = reader->composes && symbol != NULL;
	}
	reader->composes = reader->composes && reader->queryComposite(display, &event, &error) &&
		reader->queryDamage(display, &event, &error) && reader->queryRender(display, &event, &error);
#endif
	return reader;
}

#if HOST_LIBRARIES
// Linux's values: the segment is made by the host.
enum { hostIPC_PRIVATE = 0, hostIPC_CREAT = 01000, hostIPC_RMID = 0 };

static void releaseSegment(CGSX11ScreenReader *reader) {
	if (reader->image == NULL)
		return;
	// Without the extension's use the server never attached it.
	if (reader->shmUsable)
		XShmDetach(reader->display, &reader->segment);
	reader->image->data = NULL;
	X11DestroyImage(reader->image);
	reader->shmDt(reader->segment.shmaddr);
	reader->image = NULL;
}

static BOOL makeSegment(CGSX11ScreenReader *reader, int width, int height, int depth) {
	if (reader->image != NULL && reader->image->width == width && reader->image->height == height &&
		reader->image->depth == depth)
		return YES;
	releaseSegment(reader);

	int screen = DefaultScreen(reader->display);
	XImage *image = XShmCreateImage(reader->display, DefaultVisual(reader->display, screen), depth, ZPixmap, NULL,
		&reader->segment, width, height);
	if (image == NULL)
		return NO;
	reader->segment.shmid = reader->shmGet(hostIPC_PRIVATE, (size_t) image->bytes_per_line * image->height,
		hostIPC_CREAT | 0600);
	if (reader->segment.shmid < 0) {
		X11DestroyImage(image);
		return NO;
	}
	void *address = reader->shmAt(reader->segment.shmid, NULL, 0);
	if (address == (void *) -1) {
		reader->shmCtl(reader->segment.shmid, hostIPC_RMID, NULL);
		X11DestroyImage(image);
		return NO;
	}
	reader->segment.shmaddr = image->data = address;
	reader->segment.readOnly = False;

	// A server on another machine, or in another IPC namespace, cannot attach it. That is an error for the process's
	// handler, which all threads share and nobody may exchange here; the first read then fails and says so.
	Status attached = XShmAttach(reader->display, &reader->segment);
	XSync(reader->display, False);
	// Attached by both now (or never): the segment goes away with the last of them.
	reader->shmCtl(reader->segment.shmid, hostIPC_RMID, NULL);
	if (!attached) {
		image->data = NULL;
		X11DestroyImage(image);
		reader->shmDt(address);
		return NO;
	}
	reader->image = image;
	return YES;
}
#endif

void CGSX11ScreenReaderDestroy(CGSX11ScreenReader *reader) {
	if (reader == NULL)
		return;
#if HOST_LIBRARIES
	releaseSegment(reader);
	free(reader->windows);
#endif
	free(reader->known);
	XCloseDisplay(reader->display);
	free(reader);
}

// The 8 bit value of the channel that `mask` selects.
static uint8_t channel(unsigned long pixel, unsigned long mask) {
	if (mask == 0)
		return 0;
	unsigned long max = mask / (mask & -mask);
	return (uint8_t) (((pixel & mask) / (mask & -mask) * 255 + max / 2) / max);
}

#ifdef __LP64__
// As for XDestroyImage() (X11Image.h): the macro would call a pointer to host code.
extern unsigned long (XGetPixel)(XImage *image, int x, int y);
#endif

static unsigned long imagePixel(XImage *image, int x, int y) {
#ifdef __LP64__
	return (XGetPixel)(image, x, y);
#else
	return XGetPixel(image, x, y);
#endif
}

// Copies the image into 32 bit little endian pixels: XRGB, or ARGB from an image of depth 32.
static void convert(XImage *image, uint8_t *target, size_t targetStride) {
	BOOL alpha = image->depth == 32;
	BOOL direct = image->bits_per_pixel == 32 && image->byte_order == LSBFirst && image->red_mask == 0xff0000 &&
		image->green_mask == 0xff00 && image->blue_mask == 0xff;
	for (int y = 0; y < image->height; y++) {
		uint8_t *row = target + (size_t) y * targetStride;
		if (direct) {
			memcpy(row, image->data + (size_t) y * image->bytes_per_line, (size_t) image->width * 4);
			for (int x = 0; !alpha && x < image->width; x++)
				row[4 * x + 3] = 0xff;
			continue;
		}
		for (int x = 0; x < image->width; x++) {
			unsigned long pixel = imagePixel(image, x, y);
			row[4 * x] = channel(pixel, image->blue_mask);
			row[4 * x + 1] = channel(pixel, image->green_mask);
			row[4 * x + 2] = channel(pixel, image->red_mask);
			row[4 * x + 3] = alpha ? channel(pixel, 0xff000000) : 0xff;
		}
	}
}

// The channels of the pixmaps of depth 32 that pictures are put together in: they have no visual that says so.
static void setChannels(XImage *image) {
	if (image->depth != 32)
		return;
	image->red_mask = 0xff0000;
	image->green_mask = 0xff00;
	image->blue_mask = 0xff;
}

// Reads a rectangle that lies within the root window or the pixmap.
static BOOL readRectangle(CGSX11ScreenReader *reader, Drawable source, int depth, int x, int y, int width, int height,
	uint8_t *target, size_t targetStride) {
#if HOST_LIBRARIES
	if (reader->shmUsable) {
		if (makeSegment(reader, width, height, depth) &&
			XShmGetImage(reader->display, source, reader->image, x, y, AllPlanes)) {
			CGSX11ScreenReaderReleaseServer(reader); // the rest does not need it
			setChannels(reader->image);
			convert(reader->image, target, targetStride);
			return YES;
		}
		reader->shmUsable = NO;
		releaseSegment(reader);
	}
#endif
	XImage *image = XGetImage(reader->display, source, x, y, width, height, AllPlanes, ZPixmap);
	if (image == NULL)
		return NO;
	CGSX11ScreenReaderReleaseServer(reader);
	setChannels(image);
	convert(image, target, targetStride);
	X11DestroyImage(image);
	return YES;
}

#if HOST_LIBRARIES
// Draws the pointer's picture, premultiplied ARGB, over the pixels of the rectangle at (x, y).
static void drawCursor(CGSX11ScreenReader *reader, int x, int y, int width, int height, uint8_t *pixels, size_t stride) {
	if (reader->cursorImage == NULL)
		return;
	XFixesCursorImage *cursor = reader->cursorImage(reader->display);
	if (cursor == NULL)
		return;
	int left = cursor->x - cursor->xhot - x, top = cursor->y - cursor->yhot - y;
	for (int row = 0; row < cursor->height; row++) {
		if (top + row < 0 || top + row >= height)
			continue;
		for (int column = 0; column < cursor->width; column++) {
			if (left + column < 0 || left + column >= width)
				continue;
			uint32_t source = (uint32_t) cursor->pixels[row * cursor->width + column];
			unsigned keep = 255 - (source >> 24);
			uint8_t *p = pixels + (size_t) (top + row) * stride + (size_t) (left + column) * 4;
			for (int c = 0; c < 3; c++) {
				unsigned value = ((source >> (8 * c)) & 0xff) + (p[c] * keep + 127) / 255;
				p[c] = value > 255 ? 255 : value;
			}
		}
	}
	XFree(cursor);
}
#endif

CGImageRef CGSX11ScreenReaderCopyImage(CGSX11ScreenReader *reader, int x, int y, int width, int height, BOOL showsCursor) {
	XWindowAttributes root;
	if (width <= 0 || height <= 0 || width > 32767 || height > 32767 ||
		!XGetWindowAttributes(reader->display, DefaultRootWindow(reader->display), &root)) {
		CGSX11ScreenReaderReleaseServer(reader);
		return NULL;
	}
	int left = x > 0 ? x : 0, top = y > 0 ? y : 0;
	int right = x + width < root.width ? x + width : root.width;
	int bottom = y + height < root.height ? y + height : root.height;

	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, (size_t) width * 4, space,
		kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
	CGColorSpaceRelease(space);
	if (context == NULL) {
		CGSX11ScreenReaderReleaseServer(reader);
		return NULL;
	}
	uint8_t *pixels = CGBitmapContextGetData(context);
	size_t stride = CGBitmapContextGetBytesPerRow(context);
	// Black where the rectangle reaches past the screen; the screen's own pixels overwrite the rest.
	BOOL clipped = left != x || top != y || right != x + width || bottom != y + height;
	for (int row = 0; clipped && row < height; row++)
		for (int column = 0; column < width; column++)
			*(uint32_t *) (pixels + (size_t) row * stride + (size_t) column * 4) = CFSwapInt32HostToLittle(0xff000000u);

	CGImageRef image = NULL;
	if (left >= right || top >= bottom ||
		readRectangle(reader, DefaultRootWindow(reader->display), root.depth, left, top, right - left, bottom - top,
			pixels + (size_t) (top - y) * stride + (size_t) (left - x) * 4, stride)) {
#if HOST_LIBRARIES
		if (showsCursor)
			drawCursor(reader, x, y, width, height, pixels, stride);
#endif
		image = CGBitmapContextCreateImage(context);
	}
	CGSX11ScreenReaderReleaseServer(reader);
	CGContextRelease(context);
	return image;
}

Display *CGSX11ScreenReaderDisplay(CGSX11ScreenReader *reader) {
	return reader->display;
}

static void followWindows(CGSX11ScreenReader *reader);

// While this connection holds the server, no other client's request is carried out: no window comes or changes between two
// requests, and none goes, but for those of a client whose connection breaks. What is asked about such a window fails, and
// the process's error handler reports it: another one cannot be set for this connection alone.
void CGSX11ScreenReaderHoldServer(CGSX11ScreenReader *reader) {
	XGrabServer(reader->display);
	XSync(reader->display, False);
	reader->holdsServer = YES;
	followWindows(reader);
}

void CGSX11ScreenReaderReleaseServer(CGSX11ScreenReader *reader) {
	if (!reader->holdsServer)
		return;
	reader->holdsServer = NO;
	XUngrabServer(reader->display);
	XFlush(reader->display);
}

BOOL CGSX11ScreenReaderIsComposited(CGSX11ScreenReader *reader) {
	char name[32];
	snprintf(name, sizeof(name), "_NET_WM_CM_S%d", DefaultScreen(reader->display)); // the selection it owns (EWMH)
	return XGetSelectionOwner(reader->display, XInternAtom(reader->display, name, False)) != None;
}

BOOL CGSX11ScreenReaderComposes(CGSX11ScreenReader *reader) {
#if HOST_LIBRARIES
	return reader->composes;
#else
	return NO;
#endif
}

// The type of a window's property and, where it is one number, its value. NO when the server does not say.
static BOOL readProperty(Display *display, Window window, Atom property, Atom *type, unsigned long *value) {
	int format = 0;
	unsigned long count = 0, remaining;
	unsigned char *data = NULL;
	*type = None;
	*value = 0;
	if (property == None)
		return YES;
	if (XGetWindowProperty(display, window, property, 0, 1, False, AnyPropertyType, type, &format, &count, &remaining,
			&data) != Success)
		return NO;
	if (*type == XA_CARDINAL && format == 32 && count == 1 && data != NULL)
		*value = *(unsigned long *) data;
	if (data != NULL)
		XFree(data);
	return YES;
}

// The first window with the property in a top-level window, that one included; None when there is none. NO when the server
// does not say.
static BOOL findMarked(Display *display, Window window, Atom mark, Window *result) {
	Window root, parent, *children = NULL;
	unsigned count = 0;
	Atom type;
	unsigned long value;
	*result = None;
	if (!readProperty(display, window, mark, &type, &value))
		return NO;
	if (type != None) {
		*result = window;
		return YES;
	}
	if (mark == None)
		return YES;
	if (!XQueryTree(display, window, &root, &parent, &children, &count))
		return NO;
	BOOL found = YES;
	for (int i = (int) count - 1; i >= 0 && found && *result == None; i--)
		found = findMarked(display, children[i], mark, result);
	if (children != NULL)
		XFree(children);
	return found;
}

// The application's window in a top-level window, None when there is none: the window itself, unless a window manager has
// put it into a frame. A window manager marks it with WM_STATE; its frame can have _NET_WM_PID too. NO when the server does
// not say.
static BOOL findClient(Display *display, Window window, Window *client) {
	return findMarked(display, window, XInternAtom(display, "WM_STATE", True), client) &&
		(*client != None || findMarked(display, window, XInternAtom(display, "_NET_WM_PID", True), client));
}

static BOOL identify(CGSX11ScreenReader *reader, Window window, BOOL viewable, KnownWindow *result) {
	Display *display = reader->display;
	Atom type;
	unsigned long value;
	for (int i = 0; i < reader->knownCount; i++) {
		if (reader->known[i].window == window) {
			*result = reader->known[i];
			return YES;
		}
	}
	*result = (KnownWindow) { .window = window };
	if (!readProperty(display, window, XInternAtom(display, X11_SCREEN_READER_ATOM, True), &type, &value))
		return NO;
	result->readers = type != None;
	if (!result->readers) {
		if (!findClient(display, window, &result->client))
			return NO;
		// A window without a client can get one, and one that was not shown yet has not said all about itself. These are
		// looked at every time.
		if (result->client == None || !viewable)
			return YES;
		// Its number is the one that its owner lists it under (see the window list of CGSConnectionX11).
		result->owner = X11WindowOwnerPID(display, result->client);
		result->number = X11WindowOwnerWindowID(display, result->client);
		if (result->number == 0 && result->owner == getpid())
			result->number = [CGWindow windowNumberForPlatformWindowID: result->client];
		if (result->number == 0)
			result->number = (NSInteger) result->client;
	}
	KnownWindow *known = realloc(reader->known, (reader->knownCount + 1) * sizeof(KnownWindow));
	if (known == NULL)
		return NO;
	reader->known = known;
	known[reader->knownCount++] = *result;
	XSelectInput(display, window, StructureNotifyMask); // it says when the window is gone
	return YES;
}

// Whether a window can be read with all that is in it. A window manager's frame can look like a client itself, and hold the
// windows of several, at any depth. NO when the server does not say.
static BOOL readSharing(Display *display, Window window, Atom sharing, BOOL *shared) {
	Window root, parent, *children = NULL;
	unsigned count = 0;
	Atom type;
	unsigned long value;
	if (!readProperty(display, window, sharing, &type, &value))
		return NO;
	// A value that is none of a window's sharing types does not say that the window can be read.
	*shared = type == None || value == kCGWindowSharingReadOnly || value == kCGWindowSharingReadWrite;
	if (!*shared || sharing == None)
		return YES;
	if (!XQueryTree(display, window, &root, &parent, &children, &count))
		return NO;
	BOOL known = YES;
	for (unsigned i = 0; i < count && known && *shared; i++)
		known = readSharing(display, children[i], sharing, shared);
	if (children != NULL)
		XFree(children);
	return known;
}

CGSX11ScreenWindow *CGSX11ScreenReaderCopyWindowList(CGSX11ScreenReader *reader, BOOL hidden, int *count) {
	Display *display = reader->display;
	Window root, parent, *children = NULL;
	unsigned childCount = 0;
	Atom sharing = XInternAtom(display, X11_WINDOW_SHARING_ATOM, True);
	XWindowAttributes screen;
	*count = 0;
	if (!XGetWindowAttributes(display, DefaultRootWindow(display), &screen) ||
		!XQueryTree(display, DefaultRootWindow(display), &root, &parent, &children, &childCount))
		return NULL;
	CGSX11ScreenWindow *windows = calloc(childCount + 1, sizeof(*windows));
	BOOL complete = windows != NULL;
	for (unsigned i = 0; i < childCount && complete; i++) {
		XWindowAttributes attributes;
		KnownWindow known;
		complete = XGetWindowAttributes(display, children[i], &attributes) != 0;
		if (!complete || (attributes.map_state != IsViewable && !hidden) || attributes.class != InputOutput)
			continue;
		complete = identify(reader, children[i], attributes.map_state == IsViewable, &known);
		if (!complete || known.readers)
			continue;
		BOOL shared = NO;
		complete = readSharing(display, children[i], sharing, &shared);
		// Window managers have such a window for themselves, outside the screen, and never draw it. It is no frame, so
		// nobody but its owner moves it.
		if (shared && known.owner == 0 && attributes.override_redirect && (known.client == None || known.client == children[i]) &&
			(attributes.x + attributes.width <= 0 || attributes.y + attributes.height <= 0 ||
				attributes.x >= screen.width || attributes.y >= screen.height))
			continue;
		windows[(*count)++] = (CGSX11ScreenWindow) { .window = children[i], .client = known.client, .owner = known.owner,
			.number = known.number, .shared = shared, .viewable = attributes.map_state == IsViewable,
			.x = attributes.x + attributes.border_width, .y = attributes.y + attributes.border_width,
			.width = attributes.width, .height = attributes.height };
	}
	if (children != NULL)
		XFree(children);
	if (complete)
		return windows;
	free(windows);
	return NULL;
}

BOOL CGSX11ScreenReaderMayShowUnsharedWindows(CGSX11ScreenReader *reader) {
	Display *display = reader->display;
	Atom type;
	unsigned long value;
	return !readProperty(display, DefaultRootWindow(display), XInternAtom(display, X11_UNSHARED_WINDOWS_ATOM, True), &type,
		&value) || type != None;
}

BOOL CGSX11ScreenReaderSettled(CGSX11ScreenReader *reader, const CGSX11ScreenWindow *windows, int count) {
	for (int i = 0; i < count; i++)
		if (!windows[i].shared)
			return NO;
	return !CGSX11ScreenReaderIsComposited(reader);
}

#if HOST_LIBRARIES
// Has the window and those in it draw themselves again, over what they show or with the background first.
static void askToDraw(Display *display, Window window, BOOL clear) {
	Window root, parent, *children = NULL;
	unsigned count = 0;
	XWindowAttributes attributes;
	if (!XGetWindowAttributes(display, window, &attributes) || attributes.class != InputOutput)
		return; // such a window has no pixels, nor have those in it
	if (clear) {
		XClearArea(display, window, 0, 0, 0, 0, True);
	} else {
		XEvent event = { .xexpose = { .type = Expose, .window = window, .width = attributes.width, .height = attributes.height } };
		XSendEvent(display, window, False, ExposureMask, &event);
	}
	if (!XQueryTree(display, window, &root, &parent, &children, &count))
		return;
	for (unsigned i = 0; i < count; i++)
		askToDraw(display, children[i], clear);
	if (children != NULL)
		XFree(children);
}

static BOOL isEmpty(CGSX11ScreenReader *reader, XserverRegion region) {
	int count = 0;
	XRectangle *rectangles = reader->fetchRegion(reader->display, region, &count);
	if (rectangles != NULL)
		XFree(rectangles);
	return rectangles != NULL && count == 0;
}

// Takes what was drawn since the last time off the part that is missing. NO when nothing was.
static BOOL countDrawing(CGSX11ScreenReader *reader, ReaderWindow *window) {
	XserverRegion parts = reader->createRegion(reader->display, NULL, 0);
	reader->subtractDamage(reader->display, window->damage, None, parts);
	reader->subtractRegion(reader->display, window->missing, window->missing, parts);
	BOOL drawn = !isEmpty(reader, parts);
	reader->destroyRegion(reader->display, parts);
	return drawn;
}

// All of the window is missing, but for its border, which is in no picture.
static void missAll(CGSX11ScreenReader *reader, ReaderWindow *window) {
	Display *display = reader->display;
	if (window->missing != None)
		reader->destroyRegion(display, window->missing);
	window->missing = reader->createWindowRegion(display, window->window, ShapeBounding);
	XserverRegion inside = reader->createWindowRegion(display, window->window, ShapeClip);
	reader->intersectRegion(display, window->missing, window->missing, inside);
	reader->destroyRegion(display, inside);
}

static void missNothing(CGSX11ScreenReader *reader, ReaderWindow *window) {
	if (window->damage != None)
		reader->destroyDamage(reader->display, window->damage);
	if (window->missing != None)
		reader->destroyRegion(reader->display, window->missing);
	window->damage = window->missing = None;
}

// From now on only what is drawn next counts.
static void drawAgain(CGSX11ScreenReader *reader, ReaderWindow *window) {
	Display *display = reader->display;
	missAll(reader, window);
	reader->subtractDamage(display, window->damage, None, None);
	askToDraw(display, window->window, YES);
	countDrawing(reader, window); // the background, which the server draws at once
	// A window of this process is drawn here: the thread that draws it can be the one that waits for the picture.
	KnownWindow known;
	window->answered = identify(reader, window->window, YES, &known) && CGSX11DrawWindowFromBacking(display, known.client);
}

static BOOL isViewable(Display *display, Window window, XWindowAttributes *attributes) {
	return XGetWindowAttributes(display, window, attributes) && attributes->map_state == IsViewable;
}

// Whether the server keeps the window's own pixels. A picture of a window whose pixels it does not keep shows the screen,
// with whatever covers the window.
static BOOL hasPixmap(CGSX11ScreenReader *reader, Window window) {
	Window root;
	int x, y;
	unsigned width, height, border, depth;
	Pixmap pixmap = reader->nameWindowPixmap(reader->display, window);
	if (!XGetGeometry(reader->display, pixmap, &root, &x, &y, &width, &height, &border, &depth))
		return NO;
	XFreePixmap(reader->display, pixmap);
	return YES;
}

// The window has a new pixmap: nothing in it counts until the window's owner has drawn it. The pixmap stays as it is until
// then, because the screen shows it. A window that is hidden again has none, and starts over when it is shown.
static void startOver(CGSX11ScreenReader *reader, ReaderWindow *window) {
	XWindowAttributes attributes;
	if (!isViewable(reader->display, window->window, &attributes))
		return;
	if (window->damage == None)
		window->damage = reader->createDamage(reader->display, window->window, XDamageReportNonEmpty);
	window->waited = NO;
	window->leftovers = YES;
	drawAgain(reader, window);
}

static ReaderWindow *findWindow(CGSX11ScreenReader *reader, Window window) {
	for (int i = 0; i < reader->windowCount; i++)
		if (reader->windows[i].window == window)
			return &reader->windows[i];
	return NULL;
}

static ReaderWindow *addWindow(CGSX11ScreenReader *reader, Window window, const XWindowAttributes *attributes) {
	ReaderWindow *windows = realloc(reader->windows, (reader->windowCount + 1) * sizeof(ReaderWindow));
	if (windows == NULL)
		return NULL;
	reader->windows = windows;
	windows[reader->windowCount] = (ReaderWindow) { .window = window, .width = attributes->width, .height = attributes->height,
		.border = attributes->border_width };
	return &windows[reader->windowCount++];
}

static void forgetWindow(CGSX11ScreenReader *reader, ReaderWindow *window) {
	if (window->missing != None)
		reader->destroyRegion(reader->display, window->missing);
	*window = reader->windows[--reader->windowCount];
}

// The window is new, hidden, or has changed its size: what its owner draws from now on is its own. The caller holds the server.
static void watchWindow(CGSX11ScreenReader *reader, ReaderWindow *window, const XWindowAttributes *attributes) {
	Display *display = reader->display;
	missNothing(reader, window);
	window->damage = reader->createDamage(display, window->window, XDamageReportNonEmpty);
	window->watched = attributes->map_state == IsUnmapped;
	if (window->watched)
		return;
	reader->subtractDamage(display, window->damage, None, None); // a new one starts with all of the window
	window->noticed = CFAbsoluteTimeGetCurrent();
	window->asked = NO;
}

// Adds the children of the root window that are not known. The caller holds the server.
static BOOL addWindows(CGSX11ScreenReader *reader) {
	Display *display = reader->display;
	Window root, parent, *children = NULL;
	unsigned count = 0;
	if (!XQueryTree(display, DefaultRootWindow(display), &root, &parent, &children, &count))
		return NO;
	for (unsigned i = 0; i < count; i++) {
		XWindowAttributes attributes;
		ReaderWindow *window;
		if (findWindow(reader, children[i]) != NULL || !XGetWindowAttributes(display, children[i], &attributes) ||
			attributes.class != InputOutput || (window = addWindow(reader, children[i], &attributes)) == NULL)
			continue;
		// Nothing tells whether a window was drawn that the reader finds on the screen when it starts to watch. It is taken
		// for one that was: most are, and some do not draw again.
		if (reader->watches || attributes.map_state == IsUnmapped)
			watchWindow(reader, window, &attributes);
	}
	if (children != NULL)
		XFree(children);
	return YES;
}

// Whether an event about a child of the root window says that there is a new one, or that one has a new pixmap or will have.
static BOOL isAboutPixmap(CGSX11ScreenReader *reader, const XEvent *event) {
	if (event->type == CreateNotify || event->type == ReparentNotify)
		return YES;
	if (event->type == UnmapNotify)
		return findWindow(reader, event->xunmap.window) != NULL;
	ReaderWindow *window = event->type == ConfigureNotify ? findWindow(reader, event->xconfigure.window) : NULL;
	return window != NULL && (event->xconfigure.width != window->width || event->xconfigure.height != window->height ||
		event->xconfigure.border_width != window->border);
}

// A window that the reader had redirected before the window manager did is not followed here. YES when there are new windows.
static BOOL followChild(CGSX11ScreenReader *reader, const XEvent *event) {
	XWindowAttributes attributes;
	if (!isAboutPixmap(reader, event))
		return NO;
	if (event->type == CreateNotify || (event->type == ReparentNotify && event->xreparent.parent == event->xreparent.event))
		return YES;
	ReaderWindow *window = findWindow(reader, event->type == ReparentNotify ? event->xreparent.window :
		event->type == UnmapNotify ? event->xunmap.window : event->xconfigure.window);
	if (window == NULL || (window->picture != None && !window->composited))
		return NO;
	if (event->type == ReparentNotify) { // it is in a window manager's frame now
		missNothing(reader, window);
		if (window->picture == None)
			forgetWindow(reader, window);
	} else if (XGetWindowAttributes(reader->display, window->window, &attributes)) {
		window->width = attributes.width;
		window->height = attributes.height;
		window->border = attributes.border_width;
		watchWindow(reader, window, &attributes);
	}
	return NO;
}
#endif

int CGSX11ScreenReaderWatch(CGSX11ScreenReader *reader) {
#if HOST_LIBRARIES
	if (!reader->composes || !CGSX11ScreenReaderIsComposited(reader))
		return -1;
	XSelectInput(reader->display, DefaultRootWindow(reader->display), SubstructureNotifyMask);
	reader->watches = addWindows(reader);
	return reader->watches ? ConnectionNumber(reader->display) : -1;
#else
	return -1;
#endif
}

void CGSX11ScreenReaderFollow(CGSX11ScreenReader *reader) {
#if HOST_LIBRARIES
	XEvent event;
	while (reader->watches && XPending(reader->display)) {
		XPeekEvent(reader->display, &event);
		ReaderWindow *window = findWindow(reader, event.xany.window);
		if (event.type == DestroyNotify || (window != NULL && window->picture != None && !window->composited) ||
			(event.xany.window == DefaultRootWindow(reader->display) && isAboutPixmap(reader, &event))) {
			CGSX11ScreenReaderHoldServer(reader); // follows all there are
			CGSX11ScreenReaderReleaseServer(reader);
		} else
			XNextEvent(reader->display, &event);
	}
#endif
}

// Follows the windows that are known: one that was mapped or changed its size has a new pixmap. Those that are gone come
// first, so that the server is asked nothing about them.
static void followWindows(CGSX11ScreenReader *reader) {
	Display *display = reader->display;
	XEvent event;
	BOOL added = NO;
	while (XCheckTypedEvent(display, DestroyNotify, &event)) {
		Window gone = event.xdestroywindow.window;
		for (int i = 0; i < reader->knownCount; i++) {
			if (reader->known[i].window == gone) {
				reader->known[i] = reader->known[--reader->knownCount];
				break;
			}
		}
#if HOST_LIBRARIES
		ReaderWindow *window = findWindow(reader, gone);
		if (window == NULL)
			continue;
		forgetWindow(reader, window); // the server has freed the picture and the damage with it
#endif
	}
	while (XPending(display)) {
		XNextEvent(display, &event);
#if HOST_LIBRARIES
		if (event.xany.window == DefaultRootWindow(display)) {
			added |= followChild(reader, &event);
			continue;
		}
		ReaderWindow *window = findWindow(reader, event.xany.window);
		if (window == NULL || window->picture == None || window->composited)
			continue;
		if (event.type == MapNotify) {
			startOver(reader, window);
		} else if (event.type == ConfigureNotify &&
			(event.xconfigure.width != window->width || event.xconfigure.height != window->height ||
				event.xconfigure.border_width != window->border)) {
			window->width = event.xconfigure.width;
			window->height = event.xconfigure.height;
			window->border = event.xconfigure.border_width;
			startOver(reader, window);
		}
#endif
	}
#if HOST_LIBRARIES
	if (added)
		addWindows(reader);
#endif
}

#if HOST_LIBRARIES
static BOOL redirect(CGSX11ScreenReader *reader, Window id) {
	Display *display = reader->display;
	XWindowAttributes attributes;
	XSelectInput(display, id, StructureNotifyMask);
	if (!isViewable(display, id, &attributes))
		return NO;
	XRenderPictFormat *format = reader->visualFormat(display, attributes.visual);
	ReaderWindow *window = findWindow(reader, id);
	if (format == NULL || (window == NULL && (window = addWindow(reader, id, &attributes)) == NULL))
		return NO;

	window->blended = format->direct.alphaMask != 0;
	XRenderPictureAttributes inferiors = { .subwindow_mode = IncludeInferiors };
	window->picture = reader->createPicture(display, id, format, CPSubwindowMode, &inferiors);
	// A compositing window manager can leave a window that fills the screen to draw on the screen itself.
	window->composited = CGSX11ScreenReaderIsComposited(reader) && hasPixmap(reader, id);
	reader->redirectWindow(display, id, CompositeRedirectAutomatic);
	if (hasPixmap(reader, id)) {
		if (!window->composited)
			startOver(reader, window);
		return YES;
	}
	reader->freePicture(display, window->picture);
	missNothing(reader, window);
	forgetWindow(reader, window);
	return NO;
}

// Whether a window on the screen has the pixels of one that is not in the picture, where that one is: compared in points of 16
// rows, half of which are enough, because the other one can have round corners or be covered in part.
static BOOL showsHidden(CGSX11ScreenReader *reader, const CGSX11ScreenWindow *window, const CGSX11ScreenWindow *hidden,
	int count) {
	Display *display = reader->display;
	int screen = DefaultScreen(display), same = 0, all = 0;
	for (int i = 0; i < count; i++) {
		int left = MAX(MAX(window->x, hidden[i].x), 0), top = MAX(MAX(window->y, hidden[i].y), 0);
		int right = MIN(MIN(window->x + window->width, hidden[i].x + hidden[i].width), DisplayWidth(display, screen));
		int bottom = MIN(MIN(window->y + window->height, hidden[i].y + hidden[i].height), DisplayHeight(display, screen));
		if (!hidden[i].viewable || left >= right || top >= bottom)
			continue;
		for (int row = 0; row < 16; row++) {
			int y = top + (bottom - top) * row / 16;
			XImage *own = XGetImage(display, window->window, left - window->x, y - window->y, right - left, 1,
				AllPlanes, ZPixmap);
			XImage *other = XGetImage(display, hidden[i].window, left - hidden[i].x, y - hidden[i].y, right - left, 1,
				AllPlanes, ZPixmap);
			for (int point = 0; own != NULL && other != NULL && point < 64; point++, all++) {
				int x = (right - left) * point / 64;
				same += ((imagePixel(own, x, 0) ^ imagePixel(other, x, 0)) & 0xffffff) == 0;
			}
			if (own != NULL)
				X11DestroyImage(own);
			if (other != NULL)
				X11DestroyImage(other);
		}
		if (all > 0 && same * 2 >= all)
			return YES;
		same = all = 0;
	}
	return NO;
}

// How long a window that was on the screen already when it was noticed counts as not drawn while its owner draws nothing. Then
// its pixels are looked at.
static const CFTimeInterval kUnknownTime = 0.5;

// Whether all of a window that is watched is its owner's.
static BOOL isDrawn(CGSX11ScreenReader *reader, const CGSX11ScreenWindow *info, const CGSX11ScreenWindow *hidden, int count) {
	ReaderWindow *window = findWindow(reader, info->window);
	if (window->damage == None)
		return YES;
	if (window->missing == None)
		missAll(reader, window);
	countDrawing(reader, window);
	if (!isEmpty(reader, window->missing)) {
		if (window->watched)
			return NO;
		if (!window->asked)
			askToDraw(reader->display, window->window, NO);
		window->asked = YES;
		if (CFAbsoluteTimeGetCurrent() - window->noticed < kUnknownTime || showsHidden(reader, info, hidden, count))
			return NO;
	}
	missNothing(reader, window);
	return YES;
}

// Whether the window's owner has drawn all of it. When it has nothing to draw but the background, that is known the last time.
static BOOL drawn(CGSX11ScreenReader *reader, ReaderWindow *window, BOOL last) {
	if (window->damage == None)
		return YES;
	Display *display = reader->display;
	window->answered |= countDrawing(reader, window);
	if (!isEmpty(reader, window->missing))
		return NO;
	if (window->leftovers) {
		// The server also reports what another window has uncovered, where the owner drew nothing. So the leftovers are
		// taken off now, and the owner draws once more. The window of a program that does not answer is not blanked.
		Pixmap pixmap = reader->nameWindowPixmap(display, window->window);
		GC gc = XCreateGC(display, pixmap, 0, NULL);
		XFillRectangle(display, pixmap, gc, window->border, window->border, window->width, window->height);
		XFreeGC(display, gc);
		XFreePixmap(display, pixmap);
		window->leftovers = NO;
		drawAgain(reader, window);
		return NO;
	}
	if (!window->answered && !last)
		return NO;
	reader->destroyDamage(display, window->damage);
	reader->destroyRegion(display, window->missing);
	window->damage = window->missing = None;
	return YES;
}

// The root window's background, where nothing is on it, is what a window whose background is its parent's shows. NO, and
// no such window, while there is a compositing window manager: that one draws the background itself, and can stop to
// compose the screen for a window of its size. NO as well when the server does not keep the window's pixels.
static BOOL makeBackdrop(CGSX11ScreenReader *reader, const XWindowAttributes *root) {
	Display *display = reader->display;
	BOOL composited = CGSX11ScreenReaderIsComposited(reader);
	if (reader->backdrop != None &&
		(composited || reader->backdropWidth != root->width || reader->backdropHeight != root->height)) {
		reader->freePicture(display, reader->backdropPicture);
		XDestroyWindow(display, reader->backdrop);
		reader->backdrop = None;
	}
	if (composited)
		return NO;
	if (reader->backdrop == None) {
		// Black first: a root window without a background draws nothing over the pixels of the screen that every new
		// pixmap starts with.
		XSetWindowAttributes attributes = { .background_pixel = BlackPixel(display, DefaultScreen(display)),
			.override_redirect = True };
		reader->backdrop = XCreateWindow(display, DefaultRootWindow(display), 0, 0, root->width, root->height, 0,
			CopyFromParent, InputOutput, CopyFromParent, CWBackPixel | CWOverrideRedirect, &attributes);
		XChangeProperty(display, reader->backdrop, XInternAtom(display, X11_SCREEN_READER_ATOM, False), XA_CARDINAL, 32,
			PropModeReplace, (unsigned char *) &(long) { 1 }, 1);
		reader->backdropWidth = root->width;
		reader->backdropHeight = root->height;
		reader->redirectWindow(display, reader->backdrop, CompositeRedirectAutomatic);
		XShapeCombineRectangles(display, reader->backdrop, ShapeInput, 0, 0, NULL, 0, ShapeSet, Unsorted);
		XLowerWindow(display, reader->backdrop);
		XMapWindow(display, reader->backdrop);
		XClearWindow(display, reader->backdrop);
		XSetWindowBackgroundPixmap(display, reader->backdrop, ParentRelative);
		XClearWindow(display, reader->backdrop); // the server is held: the black is not seen on the screen
		if (!hasPixmap(reader, reader->backdrop)) {
			XDestroyWindow(display, reader->backdrop);
			reader->backdrop = None;
			return NO;
		}
		reader->backdropPicture = reader->createPicture(display, reader->backdrop,
			reader->visualFormat(display, root->visual), 0, NULL);
	} else
		XClearWindow(display, reader->backdrop);
	return YES;
}

#endif

void CGSX11ScreenReaderForgetUnsharedWindows(CGSX11ScreenReader *reader, const CGSX11ScreenWindow *windows, int count) {
#if HOST_LIBRARIES
	for (int i = 0; i < count; i++) {
		ReaderWindow *window = findWindow(reader, windows[i].window);
		if (window == NULL || window->damage != None)
			return;
	}
	// The backdrop takes the pixels off that are left where no window is.
	XWindowAttributes root;
	if (!XGetWindowAttributes(reader->display, DefaultRootWindow(reader->display), &root) || !makeBackdrop(reader, &root))
		return;
	XDeleteProperty(reader->display, DefaultRootWindow(reader->display),
		XInternAtom(reader->display, X11_UNSHARED_WINDOWS_ATOM, False));
#endif
}

// Has the server keep the pixels of the windows. YES when their owners have drawn all of them, or are not worth waiting for.
BOOL CGSX11ScreenReaderPrepareWindows(CGSX11ScreenReader *reader, const CGSX11ScreenWindow *windows, int count, int all,
	BOOL patient, BOOL last) {
#if HOST_LIBRARIES
	BOOL ready = YES;
	for (int i = 0; i < count; i++) {
		ReaderWindow *window = findWindow(reader, windows[i].window);
		if ((window == NULL || window->picture == None) && !redirect(reader, windows[i].window))
			continue; // it is not in the picture
		window = findWindow(reader, windows[i].window);
		if (window->composited) {
			// The picture does not wait for it: what it has not drawn is left out, and is not on the screen either.
			if (!isDrawn(reader, &windows[i], windows + count, all - count))
				ready = ready && !patient;
			continue;
		}
		if (drawn(reader, window, last || window->waited))
			continue;
		window->waited = window->waited || last;
		ready = ready && !patient && window->waited;
	}
	return ready;
#else
	return NO;
#endif
}

CGImageRef CGSX11ScreenReaderCopyWindows(CGSX11ScreenReader *reader, const CGSX11ScreenWindow *windows, int count, BOOL screen, int x,
	int y, int width, int height, BOOL showsCursor) {
	CGImageRef image = NULL;
#if HOST_LIBRARIES
	Display *display = reader->display;
	Window rootWindow = DefaultRootWindow(display);
	XWindowAttributes root;
	if (!reader->composes || width <= 0 || height <= 0 || width > 32767 || height > 32767 ||
		!XGetWindowAttributes(display, rootWindow, &root)) {
		CGSX11ScreenReaderReleaseServer(reader);
		return NULL;
	}

	Pixmap pixmap = XCreatePixmap(display, rootWindow, width, height, 32);
	Picture target = reader->createPicture(display, pixmap, reader->standardFormat(display, PictStandardARGB32), 0, NULL);
	XRenderColor empty = { 0, 0, 0, screen ? 0xffff : 0 };
	reader->fill(display, PictOpSrc, target, &empty, 0, 0, width, height);
	if (screen && makeBackdrop(reader, &root))
		reader->composite(display, PictOpSrc, reader->backdropPicture, None, target, x, y, 0, 0, 0, 0, width, height);
	BOOL whole = YES;
	for (int i = 0; i < count; i++) {
		ReaderWindow *window = findWindow(reader, windows[i].window);
		whole = whole && window != NULL && window->damage == None;
		if (window == NULL || window->picture == None || window->leftovers)
			continue;
		int left = windows[i].x - x, top = windows[i].y - y;
		// Only what the window has drawn itself, and only inside its shape
		XserverRegion clip = reader->createWindowRegion(display, window->window, ShapeBounding);
		if (window->damage != None)
			reader->subtractRegion(display, clip, clip, window->missing);
		reader->setPictureClip(display, target, left, top, clip);
		reader->destroyRegion(display, clip);
		reader->composite(display, window->blended ? PictOpOver : PictOpSrc, window->picture, None, target,
			0, 0, 0, 0, left, top, windows[i].width, windows[i].height);
	}
	reader->freePicture(display, target);
	CGSX11ScreenReaderReleaseServer(reader);
	if (!whole && !screen) {
		XFreePixmap(display, pixmap);
		return NULL;
	}

	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, (size_t) width * 4, space,
		(screen ? kCGImageAlphaNoneSkipFirst : kCGImageAlphaPremultipliedFirst) | kCGBitmapByteOrder32Little);
	CGColorSpaceRelease(space);
	if (context != NULL) {
		uint8_t *pixels = CGBitmapContextGetData(context);
		size_t stride = CGBitmapContextGetBytesPerRow(context);
		if (readRectangle(reader, pixmap, 32, 0, 0, width, height, pixels, stride)) {
			if (showsCursor)
				drawCursor(reader, x, y, width, height, pixels, stride);
			image = CGBitmapContextCreateImage(context);
		}
		CGContextRelease(context);
	}
	XFreePixmap(display, pixmap);
	CGSX11ScreenReaderFollow(reader); // of the events that came with the answers nobody else is told
#else
	CGSX11ScreenReaderReleaseServer(reader);
#endif
	return image;
}
