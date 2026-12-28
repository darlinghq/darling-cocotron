/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// See CGSX11ScreenImage.h. The pixels come with the MIT-SHM extension where the server can attach a
// segment of ours, else with XGetImage().
#import "CGSX11ScreenImage.h"
#import "X11Image.h"
#import <CoreGraphics/CGBitmapContext.h>
#import <CoreGraphics/CGColorSpace.h>
#import <Foundation/NSObjCRuntime.h>

#include <X11/Xutil.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// MIT-SHM needs a System V segment, which is made with the host's C library, and the pointer's picture
// needs libXfixes: host code and memory that is loaded at run time, which emulated programs (i386
// among them) cannot call without a declared signature. Those do without both.
#if defined(__x86_64__)
#define HOST_LIBRARIES 1
#include <X11/extensions/XShm.h>
#include <X11/extensions/Xfixes.h>
#include <elfcalls.h>

extern struct elf_calls *_elfcalls;
#endif

struct CGSX11ScreenReader {
	Display *display;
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
#endif
	return reader;
}

#if HOST_LIBRARIES
// Linux's values: the segment is made by the host.
enum { hostIPC_PRIVATE = 0, hostIPC_CREAT = 01000, hostIPC_RMID = 0 };

static BOOL g_attachFailed;

static int noteAttachError(Display *display, XErrorEvent *event) {
	g_attachFailed = YES;
	return 0;
}

static void releaseSegment(CGSX11ScreenReader *reader) {
	if (reader->image == NULL)
		return;
	XShmDetach(reader->display, &reader->segment);
	reader->image->data = NULL;
	X11DestroyImage(reader->image);
	reader->shmDt(reader->segment.shmaddr);
	reader->image = NULL;
}

static BOOL makeSegment(CGSX11ScreenReader *reader, int width, int height) {
	if (reader->image != NULL && reader->image->width == width && reader->image->height == height)
		return YES;
	releaseSegment(reader);

	int screen = DefaultScreen(reader->display);
	XImage *image = XShmCreateImage(reader->display, DefaultVisual(reader->display, screen),
		DefaultDepth(reader->display, screen), ZPixmap, NULL, &reader->segment, width, height);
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

	// A server on another machine, or in another IPC namespace, cannot attach it: an error, not a return value.
	XSync(reader->display, False);
	g_attachFailed = NO;
	XErrorHandler previous = XSetErrorHandler(ELFCALLS_STRIP(noteAttachError));
	Status attached = XShmAttach(reader->display, &reader->segment);
	XSync(reader->display, False);
	XSetErrorHandler(previous);
	// Attached by both now (or never): the segment goes away with the last of them.
	reader->shmCtl(reader->segment.shmid, hostIPC_RMID, NULL);
	if (!attached || g_attachFailed) {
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
#endif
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

// Copies the image into 32 bit little endian XRGB pixels.
static void convert(XImage *image, uint8_t *target, size_t targetStride) {
	BOOL direct = image->bits_per_pixel == 32 && image->byte_order == LSBFirst && image->red_mask == 0xff0000 &&
		image->green_mask == 0xff00 && image->blue_mask == 0xff;
	for (int y = 0; y < image->height; y++) {
		uint8_t *row = target + (size_t) y * targetStride;
		if (direct) {
			memcpy(row, image->data + (size_t) y * image->bytes_per_line, (size_t) image->width * 4);
			for (int x = 0; x < image->width; x++)
				row[4 * x + 3] = 0xff;
			continue;
		}
		for (int x = 0; x < image->width; x++) {
			unsigned long pixel = imagePixel(image, x, y);
			row[4 * x] = channel(pixel, image->blue_mask);
			row[4 * x + 1] = channel(pixel, image->green_mask);
			row[4 * x + 2] = channel(pixel, image->red_mask);
			row[4 * x + 3] = 0xff;
		}
	}
}

// Reads a rectangle that lies within the root window.
static BOOL readRectangle(CGSX11ScreenReader *reader, int x, int y, int width, int height, uint8_t *target, size_t targetStride) {
	Window root = DefaultRootWindow(reader->display);
#if HOST_LIBRARIES
	if (reader->shmUsable) {
		if (makeSegment(reader, width, height) &&
			XShmGetImage(reader->display, root, reader->image, x, y, AllPlanes)) {
			convert(reader->image, target, targetStride);
			return YES;
		}
		reader->shmUsable = NO;
	}
#endif
	XImage *image = XGetImage(reader->display, root, x, y, width, height, AllPlanes, ZPixmap);
	if (image == NULL)
		return NO;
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
	if (reader == NULL || width <= 0 || height <= 0 || width > 32767 || height > 32767)
		return NULL;

	XWindowAttributes root;
	if (!XGetWindowAttributes(reader->display, DefaultRootWindow(reader->display), &root))
		return NULL;
	int left = x > 0 ? x : 0, top = y > 0 ? y : 0;
	int right = x + width < root.width ? x + width : root.width;
	int bottom = y + height < root.height ? y + height : root.height;

	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, (size_t) width * 4, space,
		kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
	CGColorSpaceRelease(space);
	if (context == NULL)
		return NULL;
	uint8_t *pixels = CGBitmapContextGetData(context);
	size_t stride = CGBitmapContextGetBytesPerRow(context);
	// Black where the rectangle reaches past the screen; the screen's own pixels overwrite the rest.
	BOOL clipped = left != x || top != y || right != x + width || bottom != y + height;
	for (int row = 0; clipped && row < height; row++)
		for (int column = 0; column < width; column++)
			*(uint32_t *) (pixels + (size_t) row * stride + (size_t) column * 4) = 0xff000000u;

	CGImageRef image = NULL;
	if (left >= right || top >= bottom ||
		readRectangle(reader, left, top, right - left, bottom - top,
			pixels + (size_t) (top - y) * stride + (size_t) (left - x) * 4, stride)) {
#if HOST_LIBRARIES
		if (showsCursor)
			drawCursor(reader, x, y, width, height, pixels, stride);
#endif
		image = CGBitmapContextCreateImage(context);
	}
	CGContextRelease(context);
	return image;
}
