/*
 This file is part of Darling.

 Copyright (C) 2020 Lubos Dolezel
 Copyright (C) 2027 Marco Rolappe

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

#import "CGDisplayGeometry.h"
#import "CGDisplayReconfiguration.h"
#include "CGDisplayUUID.h"
#import <CoreGraphics/CGSConnection.h>
#import <CoreGraphics/CGSDisplaySPI.h>
#import <CoreGraphics/CGSPointerController.h>
#import <CoreGraphics/CGSScreen.h>
#import <CoreGraphics/CGSWindow.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <CoreGraphics/CGDirectDisplay.h>
#import <CoreGraphics/CGError.h>
#import <IOKit/graphics/IOGraphicsLib.h>
#import <IOKit/graphics/IOGraphicsTypes.h>
#include <dlfcn.h>
#include <elfcalls.h>
#include <limits.h>
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <sys/mman.h>
#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
#include <dispatch/dispatch.h>
#include <screen_capture_backend.h>
#endif

extern struct elf_calls *_elfcalls;

// not sure what type or value this has
unsigned int kCGDisplayPixelHeight = 8200;
unsigned int kCGDisplayPixelWidth = 8200;

const CFStringRef kCGDisplayProductNameKey = CFSTR("kCGDisplayProductNameKey");
const CFStringRef kCGDisplayShowDuplicateLowResolutionModes = CFSTR("kCGDisplayShowDuplicateLowResolutionModes");

// The IOKit flags of the display modes (see modeIOFlags).
static NSUInteger defaultListedModeIndex(CGDirectDisplayID displayID, NSArray *modes, NSUInteger currentIndex);
static NSDictionary *modeAddingIOFlags(NSDictionary *mode, BOOL isDefault);
static NSArray *backendModesForDisplay(CGDirectDisplayID displayID, NSUInteger *currentIndex);
static uint32_t framebufferDepthOverride(CGDirectDisplayID display);
static BOOL framebufferIsLive(void);
static unsigned listedBitsPerPixel(NSDictionary *mode);

// The display calls are C functions, and a program that calls them need not have an autorelease pool that is ever drained: an
// event loop of its own that asks for the bounds of the display each time round has none. What a call makes to find its
// answer (the descriptions of the displays) is therefore released when the call returns. What it returns is a plain value or
// an object with a reference of its own. At the start of the function: the returned expression is evaluated before the pool
// is drained.
#define DRAIN_AUTORELEASED_ON_RETURN \
    NSAutoreleasePool *callPool __attribute__((cleanup(drainCallPool), unused)) = [[NSAutoreleasePool alloc] init]

static void drainCallPool(NSAutoreleasePool **pool) {
    [*pool drain];
}

// The displays are the ones the window system connection of this process reports (see
// -[CGSConnection createScreens]); CoreGraphics knows nothing of the frameworks above it.
static CGSConnection *displayConnection(void) {
    CGSConnectionID connectionID = CGSMainConnectionID();
    return connectionID != 0 ? _CGSConnectionForID(connectionID) : nil;
}

// The displays of the window system, the main display first, autoreleased. *connected says whether the
// process has a connection at all: a connection can report no display.
static NSArray<CGSScreen *> *windowSystemScreens(BOOL *connected) {
    CGSConnection *connection = displayConnection();
    if (connected != NULL)
        *connected = connection != nil;
    return [[connection createScreens] autorelease];
}

static CGSScreen *screenForDisplayID(NSArray<CGSScreen *> *screens, CGDirectDisplayID displayID);

// Counts the changes of what the display calls give for the framebuffer of a display: its depth, its memory, the screen window
// and its scale, and the mode of a display. A layer that keeps those values (the classic screen) asks for them again only when
// the count has changed, as building them costs a round trip to the window system each time.
static uint32_t gFramebufferGeneration = 1;

static void framebufferChanged(void) {
    __atomic_add_fetch(&gFramebufferGeneration, 1, __ATOMIC_SEQ_CST);
}

__attribute__((visibility("default"))) uint32_t _CGSDisplayFramebufferGeneration(void) {
    return __atomic_load_n(&gFramebufferGeneration, __ATOMIC_SEQ_CST);
}

#pragma mark - The screen in a window

// A program written for a machine with one screen that it owns (the screen of the classic Mac OS, Inside Macintosh: Imaging
// With QuickDraw, "Graphics Devices": global coordinates have their origin at the top left of the main screen, and screenBits
// is that screen) can be given a screen of its own: a window of the process that is the main display for it
// (_CGSDisplaySetScreenWindow). While the window is the screen, for this process:
// - the active displays are that one display, of the size given, at (0, 0) of the global space, with one mode of that size;
// - the framebuffer of the display (see CGDisplayBaseAddress) has that size and is shown in the window;
// - the pointer is in that display's space: the location of the events of the window system, the location CGEventCreate()
//   gives and the point CGWarpMouseCursorPosition() takes are those of the window's content, its top left at (0, 0).
// The window itself is the caller's (a CGS window it made, titled and shown by it). It is put fullscreen when the size is
// that of the display itself. The screen can be shown at an integer scale (_CGSDisplaySetScreenWindowScale): each of its
// pixels is then a square of scale by scale pixels of the window (nearest neighbour), and the pointer's position in the
// window is divided by the scale; the display, its framebuffer and the pointer keep the screen's own size and coordinates.
// The scales across and down can differ (_CGSDisplaySetScreenWindowScales), for a screen whose pixels were not square.
typedef struct {
    unsigned across, down;
} CGSScreenScale;

static pthread_mutex_t gScreenWindowLock = PTHREAD_MUTEX_INITIALIZER;
static CGSWindow *gScreenWindow;            // retained; nil while the displays are the window system's
static CGDirectDisplayID gScreenDisplay;
static CGSize gScreenSize;
static CGSScreenScale gScreenScale = {1, 1};

static CGSWindow *copyScreenWindowScaled(CGDirectDisplayID *display, CGSize *size, CGSScreenScale *scale);

// The logical screen (_CGSDisplaySetLogicalSize): a screen of the process that is not a window of its own. The display is
// of the size given at (0, 0) of the global space of the process, and the windows of the process stay windows of the
// window system. The screen is at gLogicalOrigin in the window system's global space (centred on the real display), which
// is what the pointer and the windows are offset by. Guarded by gScreenWindowLock.
static BOOL gLogicalSet;
static CGDirectDisplayID gLogicalDisplay;
static CGSize gLogicalSize;
static CGPoint gLogicalOrigin;

static BOOL copyLogicalScreen(CGDirectDisplayID *display, CGSize *size, CGPoint *origin) {
    pthread_mutex_lock(&gScreenWindowLock);
    BOOL set = gLogicalSet;
    if (display != NULL)
        *display = gLogicalDisplay;
    if (size != NULL)
        *size = gLogicalSize;
    if (origin != NULL)
        *origin = gLogicalOrigin;
    pthread_mutex_unlock(&gScreenWindowLock);
    return set;
}

// The screen window, retained, and its display and size; nil when there is none.
static CGSWindow *copyScreenWindow(CGDirectDisplayID *display, CGSize *size) {
    return copyScreenWindowScaled(display, size, NULL);
}

static CGSWindow *copyScreenWindowScaled(CGDirectDisplayID *display, CGSize *size, CGSScreenScale *scale) {
    pthread_mutex_lock(&gScreenWindowLock);
    if (scale != NULL)
        *scale = gScreenScale;
    CGSWindow *window = [gScreenWindow retain];
    if (display != NULL)
        *display = gScreenDisplay;
    if (size != NULL)
        *size = gScreenSize;
    pthread_mutex_unlock(&gScreenWindowLock);
    return window;
}

// The active displays, the main display first, autoreleased: the window system's, or the screen in a window.
static NSArray<CGSScreen *> *activeScreens(BOOL *connected) {
    NSArray<CGSScreen *> *screens = windowSystemScreens(connected);
    CGDirectDisplayID display;
    CGSize size;
    CGSWindow *window = copyScreenWindow(&display, &size);
    if (window == nil) {
        if (!copyLogicalScreen(&display, &size, NULL))
            return screens;
    } else {
        [window release];
    }
    CGSScreen *real = screenForDisplayID(screens, display);
    if (real == nil)
        return screens;

    CGSScreen *screen = [[[CGSScreen alloc] init] autorelease];
    NSDictionary *current = [real currentModeDictionary];
    NSNumber *depth = [current objectForKey: @"Depth"];
    NSNumber *rate = [current objectForKey: @"RefreshRate"];
    NSNumber *width = [NSNumber numberWithUnsignedInt: (unsigned) size.width];
    NSNumber *height = [NSNumber numberWithUnsignedInt: (unsigned) size.height];
    NSDictionary *mode = [NSDictionary dictionaryWithObjectsAndKeys:
            width, @"Width", height, @"Height", width, @"PixelWidth", height, @"PixelHeight",
            depth != nil ? depth : [NSNumber numberWithUnsignedInt: 24], @"Depth",
            rate != nil ? rate : [NSNumber numberWithDouble: 0.0], @"RefreshRate", nil];
    [screen setDisplayID: display];
    [screen setBounds: CGRectMake(0, 0, size.width, size.height)];
    [screen setBackingScale: 1];
    [screen setName: [real name]];
    [screen setConnectorName: [real connectorName]];
    [screen setColorInfo: [real colorInfo]];
    [screen setEdid: [real edid]];
    [screen setModes: [NSArray arrayWithObject: mode]];
    [screen setCurrentMode: 0];
    return [NSArray arrayWithObject: screen];
}

// The top left of the screen window's content in the window system's global space and the scale it shows the screen at, or NO
// when there is no screen window.
static BOOL screenWindowOrigin(CGPoint *origin, CGSScreenScale *scale) {
    CGSWindow *window = copyScreenWindowScaled(NULL, NULL, scale);
    if (window == nil && copyLogicalScreen(NULL, NULL, origin)) {
        *scale = (CGSScreenScale) {1, 1};
        return YES;
    }
    CGRect frame;
    BOOL known = window != nil && [window getRect: &frame] == kCGSErrorSuccess;
    [window release];
    if (known)
        *origin = frame.origin;
    return known;
}

// For the event code of this framework: a point of the window system's global space in the space of the process (the
// screen window's content while there is one). NO, and the point as it is, when there is no screen window.
__attribute__((visibility("hidden"))) BOOL _CGSScreenWindowPointFromGlobal(CGPoint global, CGPoint *point) {
    CGPoint origin;
    CGSScreenScale scale;
    *point = global;
    if (!screenWindowOrigin(&origin, &scale))
        return NO;
    *point = CGPointMake(floor((global.x - origin.x) / scale.across), floor((global.y - origin.y) / scale.down));
    return YES;
}

static CGPoint globalFromScreenWindowPoint(CGPoint point) {
    CGPoint origin;
    CGSScreenScale scale;
    if (!screenWindowOrigin(&origin, &scale))
        return point;
    return CGPointMake(point.x * scale.across + origin.x, point.y * scale.down + origin.y);
}

static void framebufferScreenWindowChanged(CGDirectDisplayID display);

CGError _CGSDisplaySetScreenWindow(CGDirectDisplayID display, CGSConnectionID cid, CGSWindowID wid, CGSize size) {
    DRAIN_AUTORELEASED_ON_RETURN;
    if (wid == 0) {
        pthread_mutex_lock(&gScreenWindowLock);
        CGSWindow *old = gScreenWindow;
        CGDirectDisplayID oldDisplay = gScreenDisplay;
        gScreenWindow = nil;
        pthread_mutex_unlock(&gScreenWindowLock);
        if (old != nil) {
            [old release];
            framebufferScreenWindowChanged(oldDisplay);
        }
        return kCGErrorSuccess;
    }
    BOOL connected;
    NSArray<CGSScreen *> *screens = windowSystemScreens(&connected);
    if (!connected)
        return kCGErrorInvalidConnection;
    CGSScreen *real = [screens count] > 0 ? [screens objectAtIndex: 0] : nil;
    if (real == nil || [real displayID] != display)
        return kCGErrorIllegalArgument;
    CGSize available = [real bounds].size;
    size = CGSizeMake(floor(size.width), floor(size.height));
    if (size.width < 1 || size.height < 1 || size.width > available.width || size.height > available.height)
        return kCGErrorRangeCheck;
    CGSConnection *connection = _CGSConnectionForID(cid);
    CGSWindow *window = [connection copyWindowForId: wid];
    if (window == nil)
        return kCGErrorIllegalArgument;

    pthread_mutex_lock(&gScreenWindowLock);
    if (gLogicalSet) {
        // the display of the process is the logical screen (_CGSDisplaySetLogicalSize)
        pthread_mutex_unlock(&gScreenWindowLock);
        [window release];
        return kCGErrorIllegalArgument;
    }
    CGSWindow *old = gScreenWindow;
    gScreenWindow = window;
    gScreenDisplay = display;
    gScreenSize = size;
    gScreenScale = (CGSScreenScale) {1, 1};
    pthread_mutex_unlock(&gScreenWindowLock);
    [old release];
    // A screen as large as the display is the display: the window covers it, without a frame of the window system.
    if (size.width == available.width && size.height == available.height)
        [window setToplevelFullscreen: YES force: YES];
    framebufferScreenWindowChanged(display);
    return kCGErrorSuccess;
}

// Whether a 1-bit block that nothing was drawn in is shown as a white screen (see presentFramebuffer).
static BOOL gBlankFramebufferShown = YES;

void _CGDisplaySetBlankFramebufferShown(CGDirectDisplayID display, boolean_t shown) {
    gBlankFramebufferShown = shown ? YES : NO;
}

CGError _CGSDisplaySetScreenWindowScale(CGDirectDisplayID display, uint32_t scale) {
    return _CGSDisplaySetScreenWindowScales(display, scale, scale);
}

CGError _CGSDisplaySetScreenWindowScales(CGDirectDisplayID display, uint32_t across, uint32_t down) {
    DRAIN_AUTORELEASED_ON_RETURN;
    if (across < 1 || across > 8 || down < 1 || down > 8)
        return kCGErrorRangeCheck;
    BOOL connected;
    NSArray<CGSScreen *> *screens = windowSystemScreens(&connected);
    CGSScreen *real = [screens count] > 0 ? [screens objectAtIndex: 0] : nil;
    CGDirectDisplayID screenDisplay;
    CGSize size;
    CGSWindow *window = copyScreenWindow(&screenDisplay, &size);
    if (window == nil || real == nil || screenDisplay != display || [real displayID] != display) {
        [window release];
        return kCGErrorIllegalArgument;
    }
    CGSize available = [real bounds].size;
    if (size.width * across > available.width || size.height * down > available.height) {
        [window release];
        return kCGErrorRangeCheck;
    }
    pthread_mutex_lock(&gScreenWindowLock);
    gScreenScale = (CGSScreenScale) {across, down};
    pthread_mutex_unlock(&gScreenWindowLock);
    if (size.width * across == available.width && size.height * down == available.height)
        [window setToplevelFullscreen: YES force: YES];
    [window release];
    framebufferScreenWindowChanged(display);
    return kCGErrorSuccess;
}

CGError _CGSDisplaySetLogicalSize(CGDirectDisplayID display, CGSize size) {
    DRAIN_AUTORELEASED_ON_RETURN;
    if (size.width == 0 && size.height == 0) {
        pthread_mutex_lock(&gScreenWindowLock);
        CGDirectDisplayID old = gLogicalDisplay;
        BOOL was = gLogicalSet;
        gLogicalSet = NO;
        pthread_mutex_unlock(&gScreenWindowLock);
        if (was)
            framebufferScreenWindowChanged(old);
        return kCGErrorSuccess;
    }
    BOOL connected;
    NSArray<CGSScreen *> *screens = windowSystemScreens(&connected);
    if (!connected)
        return kCGErrorInvalidConnection;
    CGSScreen *real = [screens count] > 0 ? [screens objectAtIndex: 0] : nil;
    if (real == nil || [real displayID] != display)
        return kCGErrorIllegalArgument;
    CGSWindow *window = copyScreenWindow(NULL, NULL);
    [window release];
    if (window != nil)
        return kCGErrorIllegalArgument;
    CGRect available = [real bounds];
    size = CGSizeMake(floor(size.width), floor(size.height));
    if (size.width < 1 || size.height < 1 || size.width > available.size.width || size.height > available.size.height)
        return kCGErrorRangeCheck;
    pthread_mutex_lock(&gScreenWindowLock);
    gLogicalSet = YES;
    gLogicalDisplay = display;
    gLogicalSize = size;
    gLogicalOrigin = CGPointMake(available.origin.x + floor((available.size.width - size.width) / 2),
                                 available.origin.y + floor((available.size.height - size.height) / 2));
    pthread_mutex_unlock(&gScreenWindowLock);
    framebufferScreenWindowChanged(display);
    return kCGErrorSuccess;
}

CGError _CGSDisplayGetLogicalOrigin(CGDirectDisplayID display, CGPoint *origin) {
    CGDirectDisplayID logical;
    CGPoint where;
    if (!copyLogicalScreen(&logical, NULL, &where) || logical != display)
        return kCGErrorNoneAvailable;
    if (origin != NULL)
        *origin = where;
    return kCGErrorSuccess;
}

// The place of a screen of the given size at the middle of the screen window's content, in the window system's global
// space, or NO when there is no screen window. The other windows of the process stay windows of the window system, which
// the process places in the screen's coordinates; this is where its screen is for them: what it centres on its screen is
// centred on the screen window, and at scale 1 the screen's coordinates are those of the window's content.
static BOOL copyScreenWindowPlace(CGDirectDisplayID *display, CGSize *size, CGPoint *where) {
    CGDirectDisplayID screen;
    CGSize screenSize;
    CGSWindow *window = copyScreenWindow(&screen, &screenSize);
    CGRect frame;
    BOOL known = window != nil && [window getRect: &frame] == kCGSErrorSuccess;
    [window release];
    if (!known)
        return NO;
    *display = screen;
    *size = screenSize;
    *where = CGPointMake(floor(CGRectGetMidX(frame) - screenSize.width / 2), floor(CGRectGetMidY(frame) - screenSize.height / 2));
    return YES;
}

CGError _CGSDisplayGetLogicalFrameOffset(CGDirectDisplayID display, CGPoint *offset) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGDirectDisplayID logical;
    CGSize size;
    CGPoint where;
    if (!copyScreenWindowPlace(&logical, &size, &where) && !copyLogicalScreen(&logical, &size, &where))
        return kCGErrorNoneAvailable;
    if (logical != display)
        return kCGErrorNoneAvailable;
    BOOL connected;
    NSArray<CGSScreen *> *screens = windowSystemScreens(&connected);
    if ([screens count] == 0)
        return kCGErrorInvalidConnection;
    CGRect real = [[screens objectAtIndex: 0] bounds];
    if (offset != NULL)
        *offset = CGPointMake(where.x - real.origin.x, real.origin.y + real.size.height - (where.y + size.height));
    return kCGErrorSuccess;
}

static CGSScreen *screenForDisplayID(NSArray<CGSScreen *> *screens,
                                     CGDirectDisplayID displayID)
{
    for (CGSScreen *screen in screens) {
        if ([screen displayID] == displayID)
            return screen;
    }
    return nil;
}

// What owns the pointer in this process, when something has registered (see
// CGSPointerController.h).
static void *volatile gPointerController;

void _CGSSetPointerController(id<CGSPointerController> controller) {
    __atomic_store_n(&gPointerController, (void *) controller, __ATOMIC_RELEASE);
}

static id<CGSPointerController> pointerController(void) {
    return (id<CGSPointerController>) __atomic_load_n(&gPointerController, __ATOMIC_ACQUIRE);
}

CGDirectDisplayID CGMainDisplayID(void) {
    DRAIN_AUTORELEASED_ON_RETURN;
    NSArray<CGSScreen *> *screens = activeScreens(NULL);

    return [screens count] > 0 ? [[screens objectAtIndex: 0] displayID]
                               : kCGNullDirectDisplay;
}

CGError CGSAcceleratorForDisplayNumber(CGDirectDisplayID display,
                                       io_service_t *accelerator,
                                       uint32_t *framebufferIndex)
{
    // The host window system does not publish an IOKit accelerator for its outputs.
    *accelerator = IO_OBJECT_NULL;
    *framebufferIndex = 0;

    // QUIRK: macOS 26.7.3 accepts display zero and clears both outputs even for an
    // unknown nonzero display ID. Verified by tests/coregraphics-display-accelerator.c.
    if (display != kCGNullDirectDisplay && screenForDisplayID(activeScreens(NULL), display) == nil)
        return kCGErrorFailure;
    return kCGErrorSuccess;
}

// Hands the display IDs found to the caller as the display list functions
// document: an array that is NULL (or has no room) is not written and the count
// is of all the displays; with an array the count is of the IDs written, at
// most maxDisplays. The count pointer is optional here.
static void deliverDisplayIDs(const CGDirectDisplayID *ids, uint32_t total,
                              uint32_t maxDisplays, CGDirectDisplayID *out,
                              uint32_t *count)
{
    BOOL wantsIDs = out != NULL && maxDisplays > 0;
    uint32_t written = wantsIDs ? MIN(total, maxDisplays) : total;

    for (uint32_t i = 0; wantsIDs && i < written; i++)
        out[i] = ids[i];
    if (count != NULL)
        *count = written;
}

// The online displays are the active ones: the backends list only outputs that show something.
static CGError listDisplays(uint32_t maxDisplays, CGDirectDisplayID *out, uint32_t *count) {
    DRAIN_AUTORELEASED_ON_RETURN;
    BOOL connected;
    NSArray<CGSScreen *> *screens = activeScreens(&connected);
    if (!connected)
        return kCGErrorInvalidConnection;

    NSMutableData *storage = [NSMutableData
            dataWithLength: ([screens count] + 1) * sizeof(CGDirectDisplayID)];
    CGDirectDisplayID *ids = [storage mutableBytes];
    uint32_t total = 0;

    for (CGSScreen *screen in screens)
        ids[total++] = [screen displayID];

    deliverDisplayIDs(ids, total, maxDisplays, out, count);
    return kCGErrorSuccess;
}

CGError CGGetOnlineDisplayList(uint32_t maxDisplays,
                               CGDirectDisplayID *onlineDisplays,
                               uint32_t *displayCount)
{
    return listDisplays(maxDisplays, onlineDisplays, displayCount);
}

size_t CGDisplayPixelsHigh(CGDirectDisplayID displayIndex) {
    return (size_t) CGDisplayBounds(displayIndex).size.height;
}

size_t CGDisplayPixelsWide(CGDirectDisplayID displayIndex) {
    return (size_t) CGDisplayBounds(displayIndex).size.width;
}

CGError CGGetActiveDisplayList(uint32_t maxDisplays,
                               CGDirectDisplayID *activeDisplays,
                               uint32_t *displayCount)
{
    return listDisplays(maxDisplays, activeDisplays, displayCount);
}

CGError CGGetDisplaysWithOpenGLDisplayMask(CGOpenGLDisplayMask mask,
                                           uint32_t maxDisplays,
                                           CGDirectDisplayID *displays,
                                           uint32_t *matchingDisplayCount)
{
    return CGGetOnlineDisplayList(maxDisplays, displays, matchingDisplayCount);
}

// An OpenGL display mask has one bit per online display, the main display
// (first in the online list) being bit 0.
CGOpenGLDisplayMask CGDisplayIDToOpenGLDisplayMask(CGDirectDisplayID display) {
    CGDirectDisplayID online[32];
    uint32_t count = 0;
    if (display == kCGNullDirectDisplay ||
        CGGetOnlineDisplayList(32, online, &count) != kCGErrorSuccess)
        return 0;
    for (uint32_t i = 0; i < count && i < 32; i++) {
        if (online[i] == display)
            return (CGOpenGLDisplayMask) 1 << i;
    }
    return 0;
}

CGDirectDisplayID CGOpenGLDisplayMaskToDisplayID(CGOpenGLDisplayMask mask) {
    CGDirectDisplayID online[32];
    uint32_t count = 0;
    if (mask == 0 || CGGetOnlineDisplayList(32, online, &count) != kCGErrorSuccess)
        return kCGNullDirectDisplay;
    for (uint32_t i = 0; i < count && i < 32; i++) {
        if (mask & ((CGOpenGLDisplayMask) 1 << i))
            return online[i];
    }
    return kCGNullDirectDisplay;
}

// The displays a point or a rectangle falls on. As documented, the array may
// be NULL (or of no room): the count is then of all the displays that match;
// with an array it is of the IDs written, at most maxDisplays.
static CGError displaysMatching(CGPoint point, CGRect rect, BOOL isPoint,
                                uint32_t maxDisplays, CGDirectDisplayID *displays,
                                uint32_t *matchingDisplayCount)
{
    DRAIN_AUTORELEASED_ON_RETURN;
    BOOL connected;
    NSArray<CGSScreen *> *screens = activeScreens(&connected);
    if (!connected)
        return kCGErrorInvalidConnection;

    NSMutableData *storage = [NSMutableData
            dataWithLength: ([screens count] + 1) * sizeof(CGDirectDisplayID)];
    CGDirectDisplayID *ids = [storage mutableBytes];
    uint32_t total = 0;

    for (CGSScreen *screen in screens) {
        CGRect screenRect = [screen bounds];
        BOOL hit = isPoint ? CGRectContainsPoint(screenRect, point)
                           : CGRectIntersectsRect(rect, screenRect);
        if (hit)
            ids[total++] = [screen displayID];
    }

    deliverDisplayIDs(ids, total, maxDisplays, displays, matchingDisplayCount);
    return kCGErrorSuccess;
}

CGError CGGetDisplaysWithPoint(CGPoint point, uint32_t maxDisplays,
                               CGDirectDisplayID *displays,
                               uint32_t *matchingDisplayCount)
{
    return displaysMatching(point, CGRectZero, YES, maxDisplays, displays,
                            matchingDisplayCount);
}

CGError CGGetDisplaysWithRect(CGRect rect, uint32_t maxDisplays,
                              CGDirectDisplayID *displays,
                              uint32_t *matchingDisplayCount)
{
    return displaysMatching(CGPointZero, rect, NO, maxDisplays, displays,
                            matchingDisplayCount);
}

CGRect CGDisplayBounds(CGDirectDisplayID displayIndex) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), displayIndex);

    return screen != nil ? [screen bounds] : CGRectZero;
}

// The pointer's state is kept by the window system connection where the backend decodes the pointer itself
// (X11); otherwise by what owns the pointer in this process (see CGSPointerController.h). A process with
// neither has no cursor of its own to hide.
static CGSConnection *pointerConnection(void) {
    CGSConnection *connection = displayConnection();

    return [connection managesPointer] ? connection : nil;
}

// Hides the cursor once more; each call is undone by one CGDisplayShowCursor(). The count is the
// process', not the display's.
CGError CGDisplayHideCursor(CGDirectDisplayID displayIndex) {
    CGSConnection *connection = pointerConnection();

    if (connection != nil)
        [connection hideCursor];
    else
        [pointerController() hideCursor];
    return kCGErrorSuccess;
}

CGError CGDisplayShowCursor(CGDirectDisplayID displayIndex) {
    CGSConnection *connection = pointerConnection();

    if (connection != nil)
        [connection unhideCursor];
    else
        [pointerController() unhideCursor];
    return kCGErrorSuccess;
}

// Whether the cursor is visible: no hide is pending. A process with no pointer of its own has nothing hiding it.
boolean_t CGCursorIsVisible(void) {
    CGSConnection *connection = pointerConnection();

    if (connection != nil)
        return [connection cursorIsVisible];
    id<CGSPointerController> controller = pointerController();
    if ([controller respondsToSelector: @selector(cursorIsVisible)])
        return [controller cursorIsVisible];
    return true;
}

// Callers pass the connection id and nothing else, and do not use a result;
// the function returns nothing on macOS. Seen in use around
// CGDisplayHideCursor()/CGDisplayShowCursor() pairs, which fits "show the
// cursor whatever the hide count was". The effect itself is not observable
// from outside; this is the minimal reading of the name.
// Test: coregraphics-cgs-force-show-cursor.m.
void CGSForceShowCursor(CGSConnectionID cid) {
    CGSConnection *connection = pointerConnection();

    if (connection != nil)
        [connection forceShowCursor];
    else
        [pointerController() forceShowCursor];
}

// The image of a cursor the window server has registered under a name (for
// example the one currently shown, "com.apple.coregraphics.GlobalCurrent"), with
// its hot spot in outHotspot. A name that is not registered gives NULL and leaves
// the hot spot alone, and so does any name here: the backends do not tell what
// cursor the window system shows and cannot read its image, in line with
// CGDisplayCreateImageForRect(), which has no pixels to return either. Callers
// that draw a cursor onto a capture skip it when they get NULL.
// Seen: the call takes the connection id, the name and an optional hot spot
// pointer, and returns a new CGImage that the caller releases.
// Test: coregraphics-registered-cursor-image.c.
CGImageRef CGSCreateRegisteredCursorImage(CGSConnectionID cid, const char *cursorName, CGPoint *outHotspot) {
    return NULL;
}

boolean_t CGDisplayIsInMirrorSet(CGDirectDisplayID display) {
    return CGDisplayMirrorsDisplay(display) != kCGNullDirectDisplay;
}

Boolean CGDisplayIsMain(CGDirectDisplayID display) {
    return display != kCGNullDirectDisplay && display == CGMainDisplayID();
}

static boolean_t displayInList(CGDirectDisplayID display,
                               CGError (*list)(uint32_t, CGDirectDisplayID *, uint32_t *)) {
    CGDirectDisplayID displays[32];
    uint32_t count = 0;
    if (display == kCGNullDirectDisplay || list(32, displays, &count) != kCGErrorSuccess)
        return false;
    for (uint32_t i = 0; i < count; i++) {
        if (displays[i] == display)
            return true;
    }
    return false;
}

// A display is active when it is drawable, that is in CGGetActiveDisplayList().
boolean_t CGDisplayIsActive(CGDirectDisplayID display) {
    return displayInList(display, CGGetActiveDisplayList);
}

// A display is online when it is connected, whether or not it is drawable.
// https://developer.apple.com/documentation/coregraphics/1454963-cgdisplayisonline
boolean_t CGDisplayIsOnline(CGDirectDisplayID display) {
    return displayInList(display, CGGetOnlineDisplayList);
}

uint32_t CGDisplayUnitNumber(CGDirectDisplayID display) {
    return (display > 0) ? (display - 1) : 0;
}

boolean_t CGDisplayUsesOpenGLAcceleration(CGDirectDisplayID display) {
    return TRUE;
}

CGDirectDisplayID CGDisplayMirrorsDisplay(CGDirectDisplayID display) {
    // STUB!
    // TODO: Get this from XRandR
    return kCGNullDirectDisplay;
}

// Displays here are neither mirrored in hardware nor run in stereo.
// QUIRK: for an ID that is no display the three queries answer -1 (all bits set, so true) and CGDisplayPrimaryDisplay
// gives 0xffffffff, but 0 for the null display. Not documented. Evidence: black-box observation on macOS 26.7.3
// (tier 2). Test: tests/coregraphics-display-configuration.c.
// GUESS: the null display answers the queries like any other ID that is no display.
static boolean_t falseForDisplay(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    return screenForDisplayID(activeScreens(NULL), display) != nil ? 0 : (boolean_t) -1;
}

boolean_t CGDisplayIsAlwaysInMirrorSet(CGDirectDisplayID display) {
    return falseForDisplay(display);
}

boolean_t CGDisplayIsInHWMirrorSet(CGDirectDisplayID display) {
    return falseForDisplay(display);
}

boolean_t CGDisplayIsStereo(CGDirectDisplayID display) {
    return falseForDisplay(display);
}

CGDirectDisplayID CGDisplayPrimaryDisplay(CGDirectDisplayID display) {
    if (display == kCGNullDirectDisplay || falseForDisplay(display) == 0)
        return display;
    return (CGDirectDisplayID) -1;
}

// NULL for a display that does not exist, as on macOS 10.14.4 and 26.7.3 (observed through the public API;
// tests/coregraphics-displays-without-appkit.m).
CGDisplayModeRef CGDisplayCopyDisplayMode(CGDirectDisplayID displayId) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), displayId);
    NSDictionary *current = [screen currentModeDictionary];
    if (current == nil)
        return NULL;
    NSUInteger index = 0;
    NSArray *modes = backendModesForDisplay(displayId, &index);
    BOOL listed = [screen currentMode] >= 0 && (NSUInteger) [screen currentMode] < [[screen modes] count] && index < [modes count];
    if (listed)
        current = [modes objectAtIndex: index];
    // A depth QuickDraw chose (1, 2, 4 or 8 bits) has no entry in the list; the mode shows it as CGDisplayBitsPerPixel does.
    uint32_t override = framebufferDepthOverride(displayId);
    if (override != 0 && override != listedBitsPerPixel(current)) {
        NSMutableDictionary *changed = [NSMutableDictionary dictionaryWithDictionary: current];
        [changed setObject: [NSNumber numberWithUnsignedInt: override] forKey: @"Depth"];
        current = changed;
    }
    // The current mode is the default one unless this process changed the display's mode.
    BOOL isDefault = listed ? (index == defaultListedModeIndex(displayId, modes, index)) : ([[screen modes] count] == 0);
    return (CGDisplayModeRef) [modeAddingIOFlags(current, isDefault) retain];
}

void CGDisplayModeRelease(CGDisplayModeRef mode) {
    if (mode != NULL)
        CFRelease(mode);
}

CGDisplayModeRef CGDisplayModeRetain(CGDisplayModeRef mode) {
    if (mode)
        CFRetain(mode);
    return mode;
}

// The documentation calls this I/O Kit's mode ID. The window systems here have no such number, so it is made from what
// tells the modes of a display apart: it is the same in every run, and never 0, which a program can use for "no mode".
int32_t CGDisplayModeGetIODisplayModeID(CGDisplayModeRef mode) {
    if (mode == NULL)
        return 0;
    NSString *keys[] = {@"Width", @"Height", @"PixelWidth", @"PixelHeight", @"Depth", @"RefreshRate"};
    uint32_t hash = 2166136261u; // FNV-1a, one word per property
    for (size_t i = 0; i < sizeof keys / sizeof *keys; i++) {
        double value = [[(NSDictionary *) mode objectForKey: keys[i]] doubleValue];
        hash = (hash ^ (uint32_t) llround(value * 100)) * 16777619u;
    }
    hash &= INT32_MAX;
    return hash != 0 ? (int32_t) hash : 1;
}

size_t CGDisplayModeGetHeight(CGDisplayModeRef mode) {
    NSDictionary *dict = (NSDictionary *) mode;
    return [[dict valueForKey: @"Height"] unsignedIntValue];
}

size_t CGDisplayModeGetWidth(CGDisplayModeRef mode) {
    NSDictionary *dict = (NSDictionary *) mode;
    return [[dict valueForKey: @"Width"] unsignedIntValue];
}

double CGDisplayModeGetRefreshRate(CGDisplayModeRef mode) {
    NSDictionary *dict = (NSDictionary *) mode;
    return [[dict valueForKey: @"RefreshRate"] doubleValue];
}

CFStringRef CGDisplayModeCopyPixelEncoding(CGDisplayModeRef mode) {
    NSDictionary *dict = (NSDictionary *) mode;
    unsigned depth = [[dict valueForKey: @"Depth"] unsignedIntValue];

    switch (depth) {
    case 24:
    case 32:
        return CFSTR(IO32BitDirectPixels);
    case 16:
        return CFSTR(IO16BitDirectPixels);
    default:
        return CFSTR("");
    }
}

const CFStringRef kCGSDisplayColorPrimariesKey = CFSTR("Primaries");
const CFStringRef kCGSDisplayColorTransferFunctionKey = CFSTR("TransferFunction");
const CFStringRef kCGSDisplayColorMinLuminanceKey = CFSTR("MinLuminance");
const CFStringRef kCGSDisplayColorMaxLuminanceKey = CFSTR("MaxLuminance");
const CFStringRef kCGSDisplayColorReferenceLuminanceKey = CFSTR("ReferenceLuminance");
const CFStringRef kCGSDisplayColorTargetMinLuminanceKey = CFSTR("TargetMinLuminance");
const CFStringRef kCGSDisplayColorTargetMaxLuminanceKey = CFSTR("TargetMaxLuminance");
const CFStringRef kCGSDisplayColorICCProfileKey = CFSTR("ICCProfile");
const CFStringRef kCGSDisplayColorPrimariesChromaticityKey = CFSTR("PrimariesChromaticity");
const CFStringRef kCGSDisplayColorTargetPrimariesChromaticityKey = CFSTR("TargetPrimariesChromaticity");
const CFStringRef kCGSDisplayColorTransferFunctionPowerKey = CFSTR("TransferFunctionPower");
const CFStringRef kCGSDisplayColorTargetMaxCLLKey = CFSTR("TargetMaxCLL");
const CFStringRef kCGSDisplayColorTargetMaxFALLKey = CFSTR("TargetMaxFALL");

CFArrayRef CGDisplayCopyAllDisplayModes(CGDirectDisplayID displayIndex,
                                        CFDictionaryRef options)
{
    DRAIN_AUTORELEASED_ON_RETURN;
    NSUInteger current = 0;
    NSArray *modes = backendModesForDisplay(displayIndex, &current);
    if (modes == nil)
        return NULL;
    NSUInteger defaultIndex = defaultListedModeIndex(displayIndex, modes, current);
    NSMutableArray *flagged = [[NSMutableArray alloc] initWithCapacity: [modes count]];
    for (NSUInteger i = 0; i < [modes count]; i++)
        [flagged addObject: modeAddingIOFlags([modes objectAtIndex: i], i == defaultIndex)];
    return (CFArrayRef) flagged;
}

double _CGSDisplayBackingScaleFactor(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), display);
    CGFloat scale = [screen backingScale];

    return scale >= 1 ? scale : 1;
}

bool _CGSDisplayNativeFrame(CGDirectDisplayID display, CGRect *frame) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), display);

    if (screen == nil || ![screen hasNativeFrame] || frame == NULL)
        return false;
    *frame = [screen nativeFrame];
    return true;
}

CGRect _CGSDisplayFreeArea(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), display);

    if (screen == nil)
        return CGRectNull;
    return CGRectIsEmpty([screen freeArea]) ? [screen bounds] : [screen freeArea];
}

CFDataRef _CGSDisplayCopyEDID(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), display);

    return (CFDataRef) [[screen edid] retain];
}

CFStringRef _CGSDisplayCopyOutputName(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), display);

    return (CFStringRef) [[screen name] retain];
}

CFDictionaryRef _CGSDisplayCopyColorInfo(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), display);

    return (CFDictionaryRef) [[screen colorInfo] retain];
}

static NSData *screenEDID(CGSScreen *screen) {
    NSData *edid = [screen edid];
    if (edid && [edid length] >= 16)
        return edid;

    return nil;
}

static NSData *edidForDisplay(CGDirectDisplayID displayId) {
    return screenEDID(screenForDisplayID(activeScreens(NULL), displayId));
}

// The numbers of an EDID block (VESA E-EDID): the manufacturer ID is big-endian, the product code and the serial
// number are little-endian.
static uint32_t edidSerialNumber(NSData *edid) {
    return CFSwapInt32LittleToHost(*(const uint32_t *) ((const uint8_t *) [edid bytes] + 12));
}

static uint32_t edidModelNumber(NSData *edid) {
    return CFSwapInt16LittleToHost(*(const uint16_t *) ((const uint8_t *) [edid bytes] + 10));
}

static uint32_t edidVendorNumber(NSData *edid) {
    return CFSwapInt16BigToHost(*(const uint16_t *) ((const uint8_t *) [edid bytes] + 8));
}

// The UUIDs are those of the window system's displays: a screen window or logical screen stands on one of them and
// keeps its ID, and every monitor stays one to tell apart from.
static NSData *displayUUIDBytes(NSArray<CGSScreen *> *screens, NSUInteger index) {
    NSUInteger count = [screens count];
    NSMutableData *storage = [NSMutableData dataWithLength: count * sizeof(CGDisplayIdentity)];
    CGDisplayIdentity *identities = [storage mutableBytes];

    for (NSUInteger i = 0; i < count; i++) {
        CGSScreen *screen = [screens objectAtIndex: i];
        NSData *edid = screenEDID(screen);
        identities[i].hasEDID = edid != nil;
        if (edid != nil) {
            identities[i].vendor = edidVendorNumber(edid);
            identities[i].model = edidModelNumber(edid);
            identities[i].serial = edidSerialNumber(edid);
        }
        identities[i].connector = [[screen connectorName] UTF8String];
        identities[i].unit = CGDisplayUnitNumber([screen displayID]);
    }

    uint8_t bytes[16];
    CGDisplayIdentityUUIDBytes(identities, count, index, bytes);
    return [NSData dataWithBytes: bytes length: sizeof bytes];
}

static CFUUIDRef createUUID(NSData *data) {
    CFUUIDBytes bytes;
    memcpy(&bytes, [data bytes], sizeof bytes);
    return CFUUIDCreateFromUUIDBytes(kCFAllocatorDefault, bytes);
}

CFUUIDRef _CGSDisplayCopyUUID(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    NSArray<CGSScreen *> *screens = windowSystemScreens(NULL);

    for (NSUInteger i = 0; i < [screens count]; i++) {
        if ([[screens objectAtIndex: i] displayID] == display)
            return createUUID(displayUUIDBytes(screens, i));
    }
    return NULL;
}

CGDirectDisplayID _CGSDisplayForUUID(CFUUIDRef uuid) {
    DRAIN_AUTORELEASED_ON_RETURN;
    if (uuid == NULL)
        return kCGNullDirectDisplay;
    CFUUIDBytes wanted = CFUUIDGetUUIDBytes(uuid);
    NSArray<CGSScreen *> *screens = windowSystemScreens(NULL);

    for (NSUInteger i = 0; i < [screens count]; i++) {
        if (memcmp([displayUUIDBytes(screens, i) bytes], &wanted, sizeof wanted) == 0)
            return [[screens objectAtIndex: i] displayID];
    }
    return kCGNullDirectDisplay;
}

// EDID 1.x, first 18-byte descriptor at offset 54. Returns the image size in mm
// from it when it is a detailed timing descriptor (non-zero pixel clock), else
// from the basic display parameters (maximum image size in cm). false when
// neither holds a size. Kept free of Objective-C so tests can compile it alone.
static bool screenSizeFromEDID(const uint8_t *bytes, size_t length,
                               double *widthMM, double *heightMM)
{
    if (length < 128)
        return false;

    double width = 0, height = 0;
    /* A display descriptor (pixel clock 0) holds text or range limits, not a size. */
    if (bytes[54] != 0 || bytes[55] != 0) {
        width = bytes[66] | ((bytes[68] & 0xf0) << 4);
        height = bytes[67] | ((bytes[68] & 0x0f) << 8);
    }
    /* DTV timings may encode only an aspect ratio in these fields. */
    bool aspectRatioOnly = (width == 16 && height == 9) ||
                           (width == 4 && height == 3);
    if (width <= 0 || height <= 0 || aspectRatioOnly) {
        width = bytes[21] * 10.0;
        height = bytes[22] * 10.0;
    }
    if (width <= 0 || height <= 0)
        return false;
    *widthMM = width;
    *heightMM = height;
    return true;
}

CGSize CGDisplayScreenSize(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    /* Zero for an invalid display, as documented. Callers that divide by this
     * size must handle 0; an unknown id is not silently answered for the main
     * display. */
    CGSize pixels = CGDisplayBounds(display).size;
    if (pixels.width <= 0 || pixels.height <= 0)
        return CGSizeZero;

    NSData *edid = edidForDisplay(display);
    double width, height;
    if (edid && screenSizeFromEDID([edid bytes], [edid length], &width, &height))
        return (CGSize){.width = width, .height = height};

    /* No usable EDID size: estimate from the bounds at 72 dpi (2.835 pixels/mm),
     * as documented for CGDisplayScreenSize. */
    return (CGSize){.width = pixels.width * 25.4 / 72, .height = pixels.height * 25.4 / 72};
}

uint32_t CGDisplaySerialNumber(CGDirectDisplayID displayId) {
    NSData *edid = edidForDisplay(displayId);
    if (!edid)
        return displayId;

    return edidSerialNumber(edid);
}

uint32_t CGDisplayModelNumber(CGDirectDisplayID displayId) {
    NSData *edid = edidForDisplay(displayId);
    if (!edid)
        return kDisplayProductIDGeneric;

    return edidModelNumber(edid);
}

uint32_t CGDisplayVendorNumber(CGDirectDisplayID displayId) {
    NSData *edid = edidForDisplay(displayId);
    if (!edid)
        return kDisplayVendorIDUnknown;

    return edidVendorNumber(edid);
}

io_service_t CGDisplayIOServicePort(CGDirectDisplayID displayID) {
    // The code in this function is:
    // Copyright (c) 2002-2006 Marcus Geelnard
    // Copyright (c) 2006-2010 Camilla Berglund <elmindreda@elmindreda.org>
    // Taken from
    // https://github.com/glfw/glfw/blob/e0a6772e5e4c672179fc69a90bcda3369792ed1f/src/cocoa_monitor.m

    io_iterator_t iter;
    io_service_t serv, servicePort = 0;

    CFMutableDictionaryRef matching = IOServiceMatching("IODisplayConnect");

    // releases matching for us
    kern_return_t err =
            IOServiceGetMatchingServices(kIOMasterPortDefault, matching, &iter);
    if (err)
        return 0;

    while ((serv = IOIteratorNext(iter)) != 0) {
        CFDictionaryRef info;
        CFIndex vendorID, productID, serialNumber;
        CFNumberRef vendorIDRef, productIDRef, serialNumberRef;
        Boolean success;

        info = IODisplayCreateInfoDictionary(serv, kIODisplayOnlyPreferredName);

        vendorIDRef = CFDictionaryGetValue(info, CFSTR(kDisplayVendorID));
        productIDRef = CFDictionaryGetValue(info, CFSTR(kDisplayProductID));
        serialNumberRef =
                CFDictionaryGetValue(info, CFSTR(kDisplaySerialNumber));

        if (!vendorIDRef || !productIDRef || !serialNumberRef) {
            CFRelease(info);
            continue;
        }

        success =
                CFNumberGetValue(vendorIDRef, kCFNumberCFIndexType, &vendorID);
        success &= CFNumberGetValue(productIDRef, kCFNumberCFIndexType,
                                    &productID);
        success &= CFNumberGetValue(serialNumberRef, kCFNumberCFIndexType,
                                    &serialNumber);

        if (!success) {
            CFRelease(info);
            continue;
        }

        // If the vendor and product id along with the serial don't match
        // then we are not looking at the correct monitor.
        // NOTE: The serial number is important in cases where two monitors
        //       are the exact same.
        if (CGDisplayVendorNumber(displayID) != vendorID ||
            CGDisplayModelNumber(displayID) != productID ||
            CGDisplaySerialNumber(displayID) != serialNumber) {
            CFRelease(info);
            continue;
        }

        // The VendorID, Product ID, and the Serial Number all Match Up!
        // Therefore we have found the appropriate display io_service
        servicePort = serv;
        CFRelease(info);
        break;
    }

    IOObjectRelease(iter);
    return servicePort;
}

// The union of the active displays in CoreGraphics' global space.
static CGDisplayGeometryRect desktopBounds(NSArray<CGSScreen *> *screens) {
    CGDisplayGeometryRect desktop = {0, 0, 0, 0};
    for (CGSScreen *screen in screens) {
        CGRect rect = [screen bounds];
        if (CGRectIsEmpty(rect))
            continue;
        desktop = CGDisplayGeometryUnion(
                desktop, (CGDisplayGeometryRect){rect.origin.x, rect.origin.y,
                                                 rect.size.width, rect.size.height});
    }
    return desktop;
}

// QUIRK: a coordinate that is not a finite number (NaN, +infinity, -infinity) is taken as 0, on its own axis, and the
// warp succeeds: the cursor goes to 0 on that axis (and where it was asked to on the other one), it is not clamped to
// the far edge for +infinity and no error is returned. Not documented. Evidence (tier 2, black-box): the return code
// and the cursor position CGEventCreate(NULL) reports after CGWarpMouseCursorPosition and CGDisplayMoveCursorToPoint
// with NaN, +infinity and -infinity as x, y or both on macOS 26.7.3 and 10.14.4 (x86_64, main display at the origin):
// success every time, the position 0 on every non-finite axis. Probe: vd-upstream/mac-probes/937-b2c-warp-nonfinite.c.
// Test: coregraphics-warp-mouse-glue (non-finite coordinates).
static CGPoint warpTargetWithFiniteCoordinates(CGPoint point) {
    if (!isfinite(point.x))
        point.x = 0;
    if (!isfinite(point.y))
        point.y = 0;
    return point;
}

// The one place CoreGraphics' global point meets the window system's: clip it to the
// desktop and hand it on, in the same global space (the space CGEventGetLocation()
// reports). The rules are written down in CGDisplayGeometry.h.
static CGError warpToGlobalPoint(CGPoint point) {
    point = warpTargetWithFiniteCoordinates(point);

    BOOL connected;
    NSArray<CGSScreen *> *screens = activeScreens(&connected);
    if (!connected)
        return kCGErrorInvalidConnection;
    // No active output: the point has no desktop to land in.
    if ([screens count] == 0)
        return kCGErrorCannotComplete;

    CGFloat scale = [[screens objectAtIndex: 0] backingScale];
    if (!(scale >= 1))
        scale = 1;

    CGDisplayGeometryPoint clipped = CGDisplayGeometryClamp(
            desktopBounds(screens), scale,
            (CGDisplayGeometryPoint){point.x, point.y});
    // The screen in a window has the point in its own space (see _CGSDisplaySetScreenWindow).
    CGPoint target = globalFromScreenWindowPoint(CGPointMake(clipped.x, clipped.y));

    // The connection moves the pointer when it keeps the pointer's state itself; otherwise what owns the
    // pointer state (the relative-mouse grab among it) is asked first, until this framework owns the
    // connection that has the windows on every backend.
    id<CGSPointerController> controller = [displayConnection() managesPointer] ? nil : pointerController();
    if (controller != nil) {
        [controller warpPointerToPoint: target];
        return kCGErrorSuccess;
    }
    return [displayConnection() warpPointerToPoint: target];
}

CGError CGWarpMouseCursorPosition(CGPoint newCursorPosition) {
    return warpToGlobalPoint(newCursorPosition);
}

CGError CGDisplayMoveCursorToPoint(CGDirectDisplayID displayID, CGPoint newCursorPosition) {
    DRAIN_AUTORELEASED_ON_RETURN;
    // The point is relative to the upper-left corner of that display.
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), displayID);
    if (!screen || CGRectIsEmpty([screen bounds]))
        return kCGErrorIllegalArgument;

    CGRect bounds = [screen bounds];
    CGDisplayGeometryPoint global = CGDisplayGeometryDisplayToGlobal(
            (CGDisplayGeometryRect){bounds.origin.x, bounds.origin.y,
                                    bounds.size.width, bounds.size.height},
            (CGDisplayGeometryPoint){newCursorPosition.x, newCursorPosition.y});
    return warpToGlobalPoint(CGPointMake(global.x, global.y));
}

// The mouse motion reported since the previous call, in screen pixels. The deltas come
// from the input the window system delivers to the windows, so without a pointer
// controller there are none.
void CGGetLastMouseDelta(int32_t *deltaX, int32_t *deltaY) {
    int32_t dx = 0, dy = 0;
    CGSConnection *connection = pointerConnection();

    if (connection != nil)
        [connection takeMouseDeltaX: &dx y: &dy];
    else
        [pointerController() takeMouseDeltaX: &dx y: &dy];
    if (deltaX)
        *deltaX = dx;
    if (deltaY)
        *deltaY = dy;
}

CGError CGAssociateMouseAndMouseCursorPosition(boolean_t connected) {
    // Disconnecting the mouse from the cursor: the cursor stays put and the mouse only
    // produces deltas.
    CGSConnection *connection = pointerConnection();

    if (connection != nil)
        [connection setMouseAssociatedWithCursor: connected != 0];
    else
        [pointerController() setMouseAssociatedWithCursor: connected != 0];
    return kCGErrorSuccess;
}

#pragma mark - Legacy display modes (CFDictionary based)

// The legacy mode dictionaries are the backend's mode (Width, Height in
// points; Depth; RefreshRate; PixelWidth/PixelHeight) with the keys the
// legacy API documents added: BitsPerPixel (a 24-bit visual is a 32-bit pixel
// format), BitsPerSample, SamplesPerPixel, the framebuffer's pixel size and
// row size, the refresh rate (0 when the display reports none, as for flat
// panels) and the mode's index in the list CGDisplayAvailableModes returns.
// The IOKit flags of a mode that the backend does not describe (the key kCGDisplayIOFlags of the legacy mode
// dictionaries, CGDisplayModeGetIOFlags). The modes of the list are the ones the display can be set to, so every mode
// gets kDisplayModeValidFlag | kDisplayModeSafeFlag | kDisplayModeAlwaysShowFlag, and the display's default (native)
// mode also kDisplayModeDefaultFlag (flag values of the public IOGraphicsTypes.h).
// QUIRK: the flags of a display mode are not documented for these calls. Evidence: black-box observation on macOS 26.7.3
// x86_64 (tier 2): the machine's only mode, which is also its current mode, reports 0xF (valid, safe, default, always
// show). That says nothing about how the flags divide over several modes; that every mode is valid, safe and always
// shown and that only the default mode carries the default flag is an inference (tier 5) from the flag definitions.
// Test: tests/coregraphics-legacy-display.c (checks 39-43).
static NSNumber *modeIOFlags(BOOL isDefault) {
    uint32_t flags = kDisplayModeValidFlag | kDisplayModeSafeFlag | kDisplayModeAlwaysShowFlag;
    if (isDefault)
        flags |= kDisplayModeDefaultFlag;
    return [NSNumber numberWithUnsignedInt: flags];
}

static BOOL sameBackendMode(NSDictionary *a, NSDictionary *b);
static NSMutableDictionary *gDisplayState;
static NSObject *gDisplayStateLock;

// The bits a pixel of the mode has (the backend's 24-bit depth is 32 bits a pixel).
static unsigned listedBitsPerPixel(NSDictionary *mode) {
    NSNumber *depth = [mode objectForKey: @"Depth"];
    unsigned bits = depth ? [depth unsignedIntValue] : 24;
    return bits == 24 ? 32 : bits;
}

// The index of the display's default mode: the mode it had before this process changed it, else its current mode. The first
// entry of a size is the one at the display's own depth, so that is the default of a size whatever depth the process has now.
static NSUInteger defaultListedModeIndex(CGDirectDisplayID displayID, NSArray *modes, NSUInteger currentIndex) {
    NSDictionary *original = nil;
    @synchronized(gDisplayStateLock) {
        original = [[[gDisplayState objectForKey: [NSNumber numberWithUnsignedInt: displayID]] objectForKey: @"original"] retain];
    }
    NSUInteger result = currentIndex;
    NSDictionary *target = original ?: (currentIndex < [modes count] ? [modes objectAtIndex: currentIndex] : nil);
    if (target) {
        for (NSUInteger i = 0; i < [modes count]; i++) {
            if (sameBackendMode([modes objectAtIndex: i], target)) {
                result = i;
                break;
            }
        }
    }
    [original release];
    return result;
}

// The mode with its flags, if the backend gave none.
static NSDictionary *modeAddingIOFlags(NSDictionary *mode, BOOL isDefault) {
    if ([mode objectForKey: (NSString *) kCGDisplayIOFlags] != nil)
        return mode;
    NSMutableDictionary *flagged = [NSMutableDictionary dictionaryWithDictionary: mode];
    [flagged setObject: modeIOFlags(isDefault) forKey: (NSString *) kCGDisplayIOFlags];
    return flagged;
}

static NSDictionary *legacyModeDictionary(NSDictionary *mode, NSUInteger index, BOOL isDefault) {
    unsigned bitsPerPixel = listedBitsPerPixel(mode);
    unsigned bitsPerSample = (bitsPerPixel >= 24) ? 8 : (bitsPerPixel == 16 ? 5 : bitsPerPixel);
    unsigned samplesPerPixel = (bitsPerPixel > 8) ? 3 : 1;
    unsigned width = [[mode objectForKey: @"Width"] unsignedIntValue];
    unsigned height = [[mode objectForKey: @"Height"] unsignedIntValue];
    NSNumber *pixelWidth = [mode objectForKey: @"PixelWidth"];
    NSNumber *pixelHeight = [mode objectForKey: @"PixelHeight"];
    unsigned pw = pixelWidth ? [pixelWidth unsignedIntValue] : width;
    unsigned ph = pixelHeight ? [pixelHeight unsignedIntValue] : height;

    NSMutableDictionary *legacy = [NSMutableDictionary dictionaryWithDictionary: mode];
    [legacy setObject: [NSNumber numberWithUnsignedInt: bitsPerPixel] forKey: (NSString *) kCGDisplayBitsPerPixel];
    [legacy setObject: [NSNumber numberWithUnsignedInt: bitsPerSample] forKey: (NSString *) kCGDisplayBitsPerSample];
    [legacy setObject: [NSNumber numberWithUnsignedInt: samplesPerPixel] forKey: (NSString *) kCGDisplaySamplesPerPixel];
    [legacy setObject: [NSNumber numberWithUnsignedInt: pw * bitsPerPixel / 8] forKey: (NSString *) kCGDisplayBytesPerRow];
    [legacy setObject: [NSNumber numberWithUnsignedInt: pw] forKey: @"kCGDisplayPixelsWide"];
    [legacy setObject: [NSNumber numberWithUnsignedInt: ph] forKey: @"kCGDisplayPixelsHigh"];
    [legacy setObject: [NSNumber numberWithUnsignedInt: (unsigned) index] forKey: (NSString *) kCGDisplayMode];
    if ([legacy objectForKey: @"RefreshRate"] == nil)
        [legacy setObject: [NSNumber numberWithDouble: 0.0] forKey: (NSString *) kCGDisplayRefreshRate];
    if ([legacy objectForKey: (NSString *) kCGDisplayIOFlags] == nil)
        [legacy setObject: modeIOFlags(isDefault) forKey: (NSString *) kCGDisplayIOFlags];
    // A CFBoolean in the dictionary of every mode: programs hand it to CFBooleanGetValue without looking.
    // The value is the one CGDisplayModeIsUsableForDesktopGUI gives for the mode.
    if ([legacy objectForKey: (NSString *) kCGDisplayModeUsableForDesktopGUI] == nil)
        [legacy setObject: (id) kCFBooleanTrue forKey: (NSString *) kCGDisplayModeUsableForDesktopGUI];
    // Whether the mode can be set without asking the user to confirm it. The backends list only modes that the display
    // reports as its own.
    if ([legacy objectForKey: (NSString *) kCGDisplayModeIsSafeForHardware] == nil)
        [legacy setObject: (id) kCFBooleanTrue forKey: (NSString *) kCGDisplayModeIsSafeForHardware];
    return legacy;
}

// The display's modes, or its current mode alone when the backend lists none.
// nil for a display that does not exist. A program whose framebuffer is live (framebufferIsLive: an SDK before 10.6, or
// a screen window set, as a Classic program has) sees each mode at the display's own depth and (when that is not already 16)
// at 16 bits a pixel, because the block is plain memory the presenter converts and can hold either; the display's own entry
// comes first, so a caller that takes the first mode of a size (AGL.c copyFullScreenMode) gets the display's own depth.
// GUESS: macOS of that era listed its depths in this order (tier 5, no Mac to ask). Any other program sees the backend's list,
// as macOS 10.14.4 and 26.7.3 list one 32-bit mode a size.
// currentIndex is the entry at the depth the program has now.
static NSArray *backendModesForDisplay(CGDirectDisplayID displayID, NSUInteger *currentIndex) {
    if (displayID == kCGNullDirectDisplay)
        return nil;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), displayID);
    if (!screen)
        return nil;

    NSArray *modes = [screen modes];
    NSDictionary *current = [screen currentModeDictionary];
    if ([modes count] == 0)
        modes = [current count] > 0 ? [NSArray arrayWithObject: current] : nil;

    NSUInteger index = [screen currentMode] >= 0 && (NSUInteger) [screen currentMode] < [modes count]
                               ? (NSUInteger) [screen currentMode] : 0;
    if (modes != nil && framebufferIsLive()) {
        BOOL sixteen = framebufferDepthOverride(displayID) == 16;
        NSUInteger listedIndex = 0;
        NSMutableArray *listed = [NSMutableArray arrayWithCapacity: [modes count] * 2];
        for (NSUInteger i = 0; i < [modes count]; i++) {
            NSDictionary *mode = [modes objectAtIndex: i];
            BOOL addSixteen = listedBitsPerPixel(mode) != 16;
            if (i == index)
                listedIndex = [listed count] + (addSixteen && sixteen ? 1 : 0);
            [listed addObject: mode];
            if (addSixteen) {
                NSMutableDictionary *variant = [NSMutableDictionary dictionaryWithDictionary: mode];
                [variant setObject: [NSNumber numberWithUnsignedInt: 16] forKey: @"Depth"];
                [listed addObject: variant];
            }
        }
        modes = listed;
        index = listedIndex;
    }
    if (currentIndex)
        *currentIndex = index;
    return modes;
}

static NSDictionary *modeWithFramebufferDepth(CGDirectDisplayID display, NSDictionary *mode);

static NSDictionary *legacyCurrentMode(CGDirectDisplayID displayID) {
    NSUInteger index = 0;
    NSArray *modes = backendModesForDisplay(displayID, &index);
    if ([modes count] == 0)
        return nil;
    return modeWithFramebufferDepth(displayID, legacyModeDictionary([modes objectAtIndex: index], index, index == defaultListedModeIndex(displayID, modes, index)));
}

// Dictionaries with the keys the legacy API documents; see legacyModeDictionary.
CFArrayRef CGDisplayAvailableModes(CGDirectDisplayID displayIndex) {
    NSUInteger current = 0;
    NSArray *modes = backendModesForDisplay(displayIndex, &current);
    if (!modes)
        return NULL;
    NSUInteger defaultIndex = defaultListedModeIndex(displayIndex, modes, current);
    NSMutableArray *legacy = [NSMutableArray arrayWithCapacity: [modes count]];
    for (NSUInteger i = 0; i < [modes count]; i++)
        [legacy addObject: legacyModeDictionary([modes objectAtIndex: i], i, i == defaultIndex)];
    return (CFArrayRef) legacy;
}

CFDictionaryRef CGDisplayCurrentMode(CGDirectDisplayID display) {
    return (CFDictionaryRef) legacyCurrentMode(display);
}

static size_t legacyModeNumber(CGDirectDisplayID display, CFStringRef key) {
    DRAIN_AUTORELEASED_ON_RETURN;
    return [[legacyCurrentMode(display) objectForKey: (NSString *) key] unsignedLongValue];
}

size_t CGDisplayBitsPerPixel(CGDirectDisplayID display) {
    return legacyModeNumber(display, kCGDisplayBitsPerPixel);
}

size_t CGDisplayBitsPerSample(CGDirectDisplayID display) {
    return legacyModeNumber(display, kCGDisplayBitsPerSample);
}

size_t CGDisplaySamplesPerPixel(CGDirectDisplayID display) {
    return legacyModeNumber(display, kCGDisplaySamplesPerPixel);
}

size_t CGDisplayBytesPerRow(CGDirectDisplayID display) {
    return legacyModeNumber(display, kCGDisplayBytesPerRow);
}

// Closest mode to the request. A mode of the requested pixel depth is
// preferred, then the next deeper one, then the deepest shallower one; within
// that depth, the smallest mode that is at least as wide and as high as
// requested, or else the largest mode; among those of the chosen size, the one
// whose refresh rate is nearest the requested one (a rate of 0 on either side
// means unspecified). exactMatch is set when the depth and the size equal the
// request and the refresh rate matches.
CFDictionaryRef CGDisplayBestModeForParametersAndRefreshRate(
        CGDirectDisplayID display, size_t bitsPerPixel, size_t width,
        size_t height, CGRefreshRate refreshRate, boolean_t *exactMatch)
{
    NSUInteger current = 0;
    NSArray *modes = backendModesForDisplay(display, &current);
    if ([modes count] == 0)
        return NULL;

    NSUInteger defaultIndex = defaultListedModeIndex(display, modes, current);
    NSMutableArray *legacy = [NSMutableArray arrayWithCapacity: [modes count]];
    for (NSUInteger i = 0; i < [modes count]; i++)
        [legacy addObject: legacyModeDictionary([modes objectAtIndex: i], i, i == defaultIndex)];

    // Depth class.
    size_t chosenDepth = 0;
    BOOL haveDepth = NO;
    for (NSDictionary *mode in legacy) {
        size_t depth = [[mode objectForKey: (NSString *) kCGDisplayBitsPerPixel] unsignedLongValue];
        if (depth == bitsPerPixel) {
            chosenDepth = depth;
            haveDepth = YES;
            break;
        }
    }
    if (!haveDepth) {
        for (NSDictionary *mode in legacy) {
            size_t depth = [[mode objectForKey: (NSString *) kCGDisplayBitsPerPixel] unsignedLongValue];
            if (depth > bitsPerPixel && (!haveDepth || depth < chosenDepth)) {
                chosenDepth = depth;
                haveDepth = YES;
            }
        }
    }
    if (!haveDepth) {
        for (NSDictionary *mode in legacy) {
            size_t depth = [[mode objectForKey: (NSString *) kCGDisplayBitsPerPixel] unsignedLongValue];
            if (!haveDepth || depth > chosenDepth) {
                chosenDepth = depth;
                haveDepth = YES;
            }
        }
    }

    NSDictionary *best = nil;
    double bestScore = 0;
    for (NSDictionary *mode in legacy) {
        size_t depth = [[mode objectForKey: (NSString *) kCGDisplayBitsPerPixel] unsignedLongValue];
        if (depth != chosenDepth)
            continue;
        double w = [[mode objectForKey: (NSString *) kCGDisplayWidth] doubleValue];
        double h = [[mode objectForKey: (NSString *) kCGDisplayHeight] doubleValue];
        double rate = [[mode objectForKey: (NSString *) kCGDisplayRefreshRate] doubleValue];
        BOOL covers = w >= width && h >= height;
        // Lower scores are better: covering modes by their excess area, the
        // others (all modes are smaller) by their shortfall, after every covering mode.
        double score = covers ? (w * h - (double) width * height)
                              : 1e18 + ((double) width * height - w * h);
        if (refreshRate > 0 && rate > 0)
            score += fabs(rate - refreshRate) / 1000.0;
        if (!best || score < bestScore) {
            best = mode;
            bestScore = score;
        }
    }

    if (exactMatch) {
        double w = [[best objectForKey: (NSString *) kCGDisplayWidth] doubleValue];
        double h = [[best objectForKey: (NSString *) kCGDisplayHeight] doubleValue];
        double rate = [[best objectForKey: (NSString *) kCGDisplayRefreshRate] doubleValue];
        BOOL rateMatches = refreshRate <= 0 || rate <= 0 || round(rate) == round(refreshRate);
        *exactMatch = (chosenDepth == bitsPerPixel && w == width && h == height && rateMatches);
    }
    return (CFDictionaryRef) best;
}

CFDictionaryRef CGDisplayBestModeForParameters(CGDirectDisplayID display,
                                               size_t bitsPerPixel,
                                               size_t width, size_t height,
                                               boolean_t *exactMatch)
{
    return CGDisplayBestModeForParametersAndRefreshRate(display, bitsPerPixel,
                                                        width, height, 0,
                                                        exactMatch);
}

#pragma mark - Mode switching, capture and release

static size_t framebufferRowBytes(unsigned width, uint32_t depth);
// A block allocated for a larger size, not yet the display's.
typedef struct {
    void *memory;
    size_t length;
} FramebufferSpare;
static CGError framebufferPrepareDepth(CGDirectDisplayID display, uint32_t bitsPerPixel, unsigned pixelsWide, unsigned pixelsHigh,
                                       unsigned pointsWide, unsigned pointsHigh, BOOL checkCallerMemory, FramebufferSpare *spare);
static CGError framebufferApplyDepth(CGDirectDisplayID display, uint32_t bitsPerPixel, size_t minCallerLength, FramebufferSpare *spare);
static void framebufferDiscardSpare(FramebufferSpare *spare);

// Leaves the framebuffer depth as it is.
#define KEEP_FRAMEBUFFER_DEPTH UINT32_MAX

// A backend mode is identified by its size in device pixels (the point size
// when the backend reports none) and its refresh rate.
static BOOL sameBackendMode(NSDictionary *a, NSDictionary *b) {
    NSNumber *aw = [a objectForKey: @"PixelWidth"] ?: [a objectForKey: @"Width"];
    NSNumber *ah = [a objectForKey: @"PixelHeight"] ?: [a objectForKey: @"Height"];
    NSNumber *bw = [b objectForKey: @"PixelWidth"] ?: [b objectForKey: @"Width"];
    NSNumber *bh = [b objectForKey: @"PixelHeight"] ?: [b objectForKey: @"Height"];
    if (![aw isEqual: bw] || ![ah isEqual: bh])
        return NO;
    double ar = [[a objectForKey: @"RefreshRate"] doubleValue];
    double br = [[b objectForKey: @"RefreshRate"] doubleValue];
    return fabs(ar - br) < 0.01;
}

static void initDisplayState(void);
static NSMutableDictionary *stateForDisplay(CGDirectDisplayID display);

// The framebuffer depth override a mode dictionary asks for (0 for the display's own depth, KEEP_FRAMEBUFFER_DEPTH when it
// names no depth or the one the display has now); NO for a depth that is neither the screen's own (24 and 32 count as it)
// nor 16. The screen's own depth is not that of the chosen list entry: with a live framebuffer the list has a 16-bit copy of each mode.
static BOOL requestedFramebufferDepth(NSDictionary *wanted, CGDirectDisplayID display, uint32_t *depth) {
    NSNumber *number = [wanted objectForKey: (NSString *) kCGDisplayBitsPerPixel] ?: [wanted objectForKey: @"Depth"];
    uint32_t current = framebufferDepthOverride(display);
    *depth = KEEP_FRAMEBUFFER_DEPTH;
    if (number == nil)
        return YES;
    unsigned bits = [number unsignedIntValue];
    if (current != 0 && bits == current)
        return YES;
    // A screen whose current mode is not in its list has no current mode dictionary; its modes all share the screen's depth.
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), display);
    NSArray *screenModes = [screen modes];
    NSDictionary *own = [screen currentModeDictionary] ?: ([screenModes count] > 0 ? [screenModes objectAtIndex: 0] : nil);
    if (bits == listedBitsPerPixel(own) || bits == 24 || bits == 32) {
        // A depth QuickDraw's SetDepth chose stays; only one an earlier switch chose goes back to the display's own.
        initDisplayState();
        @synchronized(gDisplayStateLock) {
            if ([[stateForDisplay(display) objectForKey: @"depthFromSwitch"] boolValue])
                *depth = 0;
        }
        return YES;
    }
    if (bits == 16) {
        *depth = 16;
        return YES;
    }
    return NO;
}

// The display's mode list entry a mode (a legacy dictionary or a
// CGDisplayModeRef) stands for, or NSNotFound. A legacy dictionary carries the
// index it had in CGDisplayAvailableModes; otherwise the size selects the
// mode (all the size keys the dictionary has must agree), and among modes of
// that size the nearest refresh rate does.
static NSUInteger indexOfMode(NSArray *modes, NSDictionary *wanted) {
    NSNumber *wantedIndex = [wanted objectForKey: (NSString *) kCGDisplayMode];
    if (wantedIndex && [wantedIndex unsignedIntegerValue] < [modes count]) {
        // The index names a mode only while the dictionary still describes it.
        NSDictionary *listed = [modes objectAtIndex: [wantedIndex unsignedIntegerValue]];
        NSNumber *width = [wanted objectForKey: @"Width"], *height = [wanted objectForKey: @"Height"];
        if ((width == nil || [width isEqual: [listed objectForKey: @"Width"]]) &&
            (height == nil || [height isEqual: [listed objectForKey: @"Height"]]))
            return [wantedIndex unsignedIntegerValue];
    }
    NSUInteger found = NSNotFound;
    double foundDistance = 0;
    double wantedRate = [[wanted objectForKey: @"RefreshRate"] doubleValue];
    // Every size key the dictionary carries has to match, so a dictionary
    // edited in any one of them names no listed mode.
    NSArray *sizeKeys = [NSArray arrayWithObjects: @"Width", @"Height", @"PixelWidth", @"PixelHeight", nil];
    for (NSUInteger i = 0; i < [modes count]; i++) {
        NSDictionary *candidate = [modes objectAtIndex: i];
        BOOL sameSize = YES;
        for (NSString *key in sizeKeys) {
            NSNumber *value = [wanted objectForKey: key], *listed = [candidate objectForKey: key];
            // A backend that reports no pixel size lists none to compare.
            if (value && listed && ![value isEqual: listed])
                sameSize = NO;
        }
        if (!sameSize)
            continue;
        double distance = fabs([[candidate objectForKey: @"RefreshRate"] doubleValue] - wantedRate);
        if (found == NSNotFound || distance < foundDistance) {
            found = i;
            foundDistance = distance;
        }
    }
    return found;
}

// Per display: whether the process captured it, and the mode it had before
// the first switch since it was last restored.
static NSMutableDictionary *gDisplayState;
static NSObject *gDisplayStateLock;
static pthread_once_t gDisplayStateOnce = PTHREAD_ONCE_INIT;

static void restoreDisplayModesOnExit(void);

static void createDisplayState(void) {
    gDisplayState = [[NSMutableDictionary alloc] init];
    gDisplayStateLock = [[NSObject alloc] init];
    // The modes this process changed go back when it exits.
    atexit(restoreDisplayModesOnExit);
}

static void initDisplayState(void) {
    pthread_once(&gDisplayStateOnce, createDisplayState);
}

static NSMutableDictionary *stateForDisplay(CGDirectDisplayID display) {
    NSNumber *key = [NSNumber numberWithUnsignedInt: display];
    NSMutableDictionary *state = [gDisplayState objectForKey: key];
    if (!state) {
        state = [NSMutableDictionary dictionary];
        [gDisplayState setObject: state forKey: key];
    }
    return state;
}

// Asks the backend for the mode, reporting the change to the registered
// reconfiguration callbacks. depth is the framebuffer depth override to have
// (see requestedFramebufferDepth). When remember is set, the mode and depth the display had
// are kept so that a release restores them.
static CGError changeBackendMode(CGDirectDisplayID displayID, NSDictionary *mode, uint32_t depth, BOOL remember) {
    CGSConnection *connection = displayConnection();
    if (!connection)
        return kCGErrorInvalidConnection;
    NSDictionary *before = [screenForDisplayID(activeScreens(NULL), displayID) currentModeDictionary];
    uint32_t beforeDepth = framebufferDepthOverride(displayID);
    BOOL sizeChange = !sameBackendMode(before, mode);
    BOOL depthChange = depth != KEEP_FRAMEBUFFER_DEPTH && depth != beforeDepth;
    if (!sizeChange && !depthChange)
        return kCGErrorSuccess;
    FramebufferSpare spare = {NULL, 0};
    size_t minCallerLength = 0;
    if (depthChange) {
        // A restore (remember NO) skips the caller-memory check: that memory, sized for the depth switched to, may be too small for the one it goes back to.
        // Everything that can refuse the depth happens before the display changes, so a refusal needs no rollback.
        NSNumber *width = [mode objectForKey: @"Width"], *height = [mode objectForKey: @"Height"];
        NSNumber *pixelWidth = [mode objectForKey: @"PixelWidth"] ?: width, *pixelHeight = [mode objectForKey: @"PixelHeight"] ?: height;
        if (remember)
            minCallerLength = framebufferRowBytes([width unsignedIntValue], depth != 0 ? depth : 32) * [height unsignedIntValue];
        if (framebufferPrepareDepth(displayID, depth, [pixelWidth unsignedIntValue], [pixelHeight unsignedIntValue],
                                    [width unsignedIntValue], [height unsignedIntValue],
                                    remember, &spare) != kCGErrorSuccess)
            return kCGErrorFailure;
    }

    initDisplayState();
    CGDisplayPostReconfiguration(displayID, kCGDisplayBeginConfigurationFlag);
    BOOL changed = sizeChange ? [connection changeMode: mode forScreen: displayID - 1] : YES;
    if (changed && depthChange) {
        if (framebufferApplyDepth(displayID, depth, minCallerLength, &spare) != kCGErrorSuccess) {
            changed = NO;
        } else if (remember) {
            @synchronized(gDisplayStateLock) {
                [stateForDisplay(displayID) setObject: [NSNumber numberWithBool: YES] forKey: @"depthFromSwitch"];
            }
        }
    }
    framebufferDiscardSpare(&spare);
    framebufferChanged();
    CGDisplayChangeSummaryFlags flags = 0;
    if (changed) {
        flags = kCGDisplaySetModeFlag;
        NSDictionary *after = [screenForDisplayID(activeScreens(NULL), displayID) currentModeDictionary];
        for (NSString *key in [NSArray arrayWithObjects: @"Width", @"Height", @"PixelWidth", @"PixelHeight", nil]) {
            if (![[before objectForKey: key] isEqual: [after objectForKey: key]])
                flags |= kCGDisplayDesktopShapeChangedFlag;
        }
        if (remember) {
            @synchronized(gDisplayStateLock) {
                NSMutableDictionary *state = stateForDisplay(displayID);
                // before is nil when the backend does not list the mode the display was in: there is none to go back to.
                if (before != nil && ![state objectForKey: @"original"]) {
                    [state setObject: before forKey: @"original"];
                    [state setObject: [NSNumber numberWithUnsignedInt: beforeDepth] forKey: @"originalDepth"];
                }
            }
        }
    }
    CGDisplayPostReconfiguration(displayID, flags);
    return changed ? kCGErrorSuccess : kCGErrorFailure;
}

// Puts the display back in the mode it had before this process changed it. Unless permanent is set, that is the mode
// the process configured for the login session (CGCompleteDisplayConfiguration), if it did. With restoreDepth, the
// framebuffer depth is put back too.
static void restoreDisplayMode(CGDirectDisplayID displayID, BOOL permanent, BOOL restoreDepth) {
    NSDictionary *target = nil;
    uint32_t targetDepth = KEEP_FRAMEBUFFER_DEPTH;
    @synchronized(gDisplayStateLock) {
        NSMutableDictionary *state = [gDisplayState objectForKey: [NSNumber numberWithUnsignedInt: displayID]];
        target = permanent ? nil : [[state objectForKey: @"session"] retain];
        if (target != nil) {
            NSNumber *sessionDepth = [state objectForKey: @"sessionDepth"];
            if (restoreDepth && [[state objectForKey: @"depthFromSwitch"] boolValue] && sessionDepth != nil)
                targetDepth = [sessionDepth unsignedIntValue];
        } else {
            target = [[state objectForKey: @"original"] retain];
            // A depth QuickDraw set since the switch is not this process's switch to undo.
            NSNumber *originalDepth = [state objectForKey: @"originalDepth"];
            if (restoreDepth && target && [[state objectForKey: @"depthFromSwitch"] boolValue] && originalDepth != nil)
                targetDepth = [originalDepth unsignedIntValue];
            [state removeObjectForKey: @"original"];
            [state removeObjectForKey: @"originalDepth"];
            [state removeObjectForKey: @"session"];
            [state removeObjectForKey: @"sessionDepth"];
            if (restoreDepth)
                [state removeObjectForKey: @"depthFromSwitch"];
        }
    }
    if (target) {
        changeBackendMode(displayID, target, targetDepth, NO);
        [target release];
    }
}

static void restoreAllDisplayModes(BOOL permanent, BOOL restoreDepth) {
    NSArray *ids;
    @synchronized(gDisplayStateLock) {
        ids = [[gDisplayState allKeys] copy];
    }
    for (NSNumber *key in ids)
        restoreDisplayMode([key unsignedIntValue], permanent, restoreDepth);
    [ids release];
}

static void restoreDisplayModesOnExit(void) {
    restoreAllDisplayModes(NO, NO);
}

// Puts every display back into the mode it had before this process changed it (the mode the user
// configured). Nothing changes for a process that has not switched a display's mode.
void CGRestorePermanentDisplayConfiguration(void) {
    initDisplayState();
    restoreAllDisplayModes(YES, YES);
}

// Applies the modes of a display configuration transaction (CGDisplayModeRefs keyed by display ID, or NSNull for a
// display that only has a change that needs nothing done). Every mode is checked before any is applied, and the
// displays already switched are switched back when one fails.
CGError CGDisplayApplyConfiguration(NSDictionary *changes, BOOL forSession) {
    DRAIN_AUTORELEASED_ON_RETURN;
    initDisplayState();
    NSMutableDictionary *wanted = [NSMutableDictionary dictionary], *before = [NSMutableDictionary dictionary];
    NSMutableDictionary *wantedDepths = [NSMutableDictionary dictionary], *beforeDepths = [NSMutableDictionary dictionary];
    NSMutableDictionary *beforeDepthFromSwitch = [NSMutableDictionary dictionary], *hadOriginal = [NSMutableDictionary dictionary];
    for (NSNumber *key in changes) {
        CGDirectDisplayID displayID = [key unsignedIntValue];
        NSArray *modes = backendModesForDisplay(displayID, NULL);
        if (modes == nil)
            return kCGErrorIllegalArgument;
        uint32_t curDepth = framebufferDepthOverride(displayID);
        id mode = [changes objectForKey: key];
        if (mode != [NSNull null]) {
            NSUInteger index = indexOfMode(modes, mode);
            uint32_t depth = KEEP_FRAMEBUFFER_DEPTH;
            if (index == NSNotFound || !requestedFramebufferDepth(mode, displayID, &depth))
                return kCGErrorIllegalArgument;
            if (depth != KEEP_FRAMEBUFFER_DEPTH && depth != curDepth && !framebufferIsLive())
                return kCGErrorFailure;
            [wanted setObject: [modes objectAtIndex: index] forKey: key];
            [wantedDepths setObject: [NSNumber numberWithUnsignedInt: depth] forKey: key];
        }
        // nil when the backend does not list the current mode: that display cannot be switched back.
        NSDictionary *current = [screenForDisplayID(activeScreens(NULL), displayID) currentModeDictionary];
        if (current != nil)
            [before setObject: current forKey: key];
        [beforeDepths setObject: [NSNumber numberWithUnsignedInt: curDepth] forKey: key];
        @synchronized(gDisplayStateLock) {
            NSMutableDictionary *state = [gDisplayState objectForKey: key];
            [beforeDepthFromSwitch setObject: [NSNumber numberWithBool: [[state objectForKey: @"depthFromSwitch"] boolValue]] forKey: key];
            [hadOriginal setObject: [NSNumber numberWithBool: [state objectForKey: @"original"] != nil] forKey: key];
        }
    }

    NSMutableArray *switched = [NSMutableArray array];
    for (NSNumber *key in wanted) {
        CGError error = changeBackendMode([key unsignedIntValue], [wanted objectForKey: key],
                                          [[wantedDepths objectForKey: key] unsignedIntValue], YES);
        if (error != kCGErrorSuccess) {
            for (NSNumber *done in switched) {
                CGDirectDisplayID doneID = [done unsignedIntValue];
                uint32_t origDepth = [[beforeDepths objectForKey: done] unsignedIntValue];
                NSDictionary *was = [before objectForKey: done];
                if (was != nil) {
                    changeBackendMode(doneID, was, origDepth, NO);
                } else if (framebufferDepthOverride(doneID) != origDepth) {
                    NSDictionary *curMode = legacyCurrentMode(doneID);
                    FramebufferSpare spare = {NULL, 0};
                    unsigned pw = [[curMode objectForKey: @"kCGDisplayPixelsWide"] unsignedIntValue];
                    unsigned ph = [[curMode objectForKey: @"kCGDisplayPixelsHigh"] unsignedIntValue];
                    unsigned ptsW = (unsigned) CGDisplayPixelsWide(doneID);
                    unsigned ptsH = (unsigned) CGDisplayPixelsHigh(doneID);
                    if (framebufferPrepareDepth(doneID, origDepth, pw, ph, ptsW, ptsH, NO, &spare) == kCGErrorSuccess)
                        framebufferApplyDepth(doneID, origDepth, 0, &spare);
                    framebufferDiscardSpare(&spare);
                }
                @synchronized(gDisplayStateLock) {
                    NSMutableDictionary *state = stateForDisplay(doneID);
                    if ([[beforeDepthFromSwitch objectForKey: done] boolValue])
                        [state setObject: [NSNumber numberWithBool: YES] forKey: @"depthFromSwitch"];
                    else
                        [state removeObjectForKey: @"depthFromSwitch"];
                    if (![[hadOriginal objectForKey: done] boolValue]) {
                        [state removeObjectForKey: @"original"];
                        [state removeObjectForKey: @"originalDepth"];
                    }
                }
            }
            return error;
        }
        [switched addObject: key];
    }

    if (forSession && [wanted count] > 0) {
        initDisplayState();
        @synchronized(gDisplayStateLock) {
            for (NSNumber *key in wanted) {
                // Only for a display this process has switched: else there is nothing to undo at exit, and putting
                // the mode back would undo a change the user made since.
                NSMutableDictionary *state = stateForDisplay([key unsignedIntValue]);
                if ([state objectForKey: @"original"]) {
                    [state setObject: [wanted objectForKey: key] forKey: @"session"];
                    [state setObject: [NSNumber numberWithUnsignedInt: framebufferDepthOverride([key unsignedIntValue])] forKey: @"sessionDepth"];
                }
            }
        }
    }

    // A completed change is reported also when it left the mode as it was (observed on macOS 26.7.3 for a new origin
    // of the only display). GUESS: the same for a transaction that asks for the current mode.
    for (NSNumber *key in changes) {
        NSDictionary *mode = [wanted objectForKey: key];
        uint32_t wantedDepth = mode != nil ? [[wantedDepths objectForKey: key] unsignedIntValue] : KEEP_FRAMEBUFFER_DEPTH;
        uint32_t beforeDepth = [[beforeDepths objectForKey: key] unsignedIntValue];
        BOOL depthChanged = mode != nil && wantedDepth != KEEP_FRAMEBUFFER_DEPTH && wantedDepth != beforeDepth;
        if (mode == nil || (sameBackendMode([before objectForKey: key], mode) && !depthChanged)) {
            CGDisplayPostReconfiguration([key unsignedIntValue], kCGDisplayBeginConfigurationFlag);
            CGDisplayPostReconfiguration([key unsignedIntValue], 0);
        }
    }
    return kCGErrorSuccess;
}

// The mode must be one the display lists (as the dictionaries the legacy
// calls return are). Switching to the mode the display is already in
// succeeds; any other is left to the display backend, which reports whether
// it could change the mode.
//
// The errors are kCGErrorFailure for a missing mode, a mode the display does not
// list and an unknown display (observed on macOS 10.14.4; pinned by
// tests/coregraphics-display-mode-switch.m).
CGError CGDisplaySwitchToMode(CGDirectDisplayID displayID, CFDictionaryRef mode) {
    if (mode == NULL)
        return kCGErrorFailure;
    NSUInteger currentIndex = 0;
    NSArray *modes = backendModesForDisplay(displayID, &currentIndex);
    if ([modes count] == 0)
        return kCGErrorFailure;

    NSUInteger index = indexOfMode(modes, (NSDictionary *) mode);
    uint32_t depth;
    if (index == NSNotFound || !requestedFramebufferDepth((NSDictionary *) mode, displayID, &depth))
        return kCGErrorFailure;
    return changeBackendMode(displayID, [modes objectAtIndex: index], depth, YES);
}

CGError CGDisplaySetDisplayMode(CGDirectDisplayID displayID, CGDisplayModeRef mode, CFDictionaryRef options) {
    if (mode == NULL)
        return kCGErrorFailure;
    NSArray *modes = backendModesForDisplay(displayID, NULL);
    if ([modes count] == 0)
        return kCGErrorFailure;
    NSUInteger index = indexOfMode(modes, (NSDictionary *) mode);
    uint32_t depth;
    if (index == NSNotFound || !requestedFramebufferDepth((NSDictionary *) mode, displayID, &depth))
        return kCGErrorFailure;
    return changeBackendMode(displayID, [modes objectAtIndex: index], depth, YES);
}

uint32_t CGDisplayGammaTableCapacity(CGDirectDisplayID display) {
    (void)display;
    return 256;
}

// QUIRK: capturing a display ID that is not a display succeeds (and captures
// nothing). Not documented. Evidence: black-box observation on macOS 10.14.4
// (tier 2). Test: coregraphics-display-mode-switch, check 12.
CGError CGDisplayCapture(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    BOOL connected;
    NSArray<CGSScreen *> *screens = activeScreens(&connected);
    if (!connected)
        return kCGErrorInvalidConnection;
    if (!screenForDisplayID(screens, display))
        return kCGErrorSuccess;
    initDisplayState();
    @synchronized(gDisplayStateLock) {
        [stateForDisplay(display) setObject: [NSNumber numberWithBool: YES] forKey: @"captured"];
        // The frameworks take the menu bar off the display on the next pass of the main run loop
        CFRunLoopWakeUp(CFRunLoopGetMain());
    }
    return kCGErrorSuccess;
}

// Releasing a display puts back the mode this process switched it from. A
// display that is neither captured nor was switched by this process, and one
// that does not exist, give kCGErrorIllegalArgument (observed on macOS 10.14.4).
CGError CGDisplayRelease(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    BOOL connected;
    NSArray<CGSScreen *> *screens = activeScreens(&connected);
    if (!connected)
        return kCGErrorInvalidConnection;
    if (!screenForDisplayID(screens, display))
        return kCGErrorIllegalArgument;
    initDisplayState();
    BOOL known;
    @synchronized(gDisplayStateLock) {
        NSMutableDictionary *state = [gDisplayState objectForKey: [NSNumber numberWithUnsignedInt: display]];
        known = [state objectForKey: @"captured"] != nil || [state objectForKey: @"original"] != nil;
        [state removeObjectForKey: @"captured"];
        CFRunLoopWakeUp(CFRunLoopGetMain());
    }
    if (!known)
        return kCGErrorIllegalArgument;
    restoreDisplayMode(display, NO, YES);
    return kCGErrorSuccess;
}

CGError CGCaptureAllDisplays(void) {
    DRAIN_AUTORELEASED_ON_RETURN;
    BOOL connected;
    NSArray<CGSScreen *> *screens = activeScreens(&connected);
    if (!connected)
        return kCGErrorInvalidConnection;
    for (CGSScreen *screen in screens)
        CGDisplayCapture([screen displayID]);
    return kCGErrorSuccess;
}

// kCGErrorFailure when nothing was captured or switched (observed on macOS 10.14.4).
CGError CGReleaseAllDisplays(void) {
    DRAIN_AUTORELEASED_ON_RETURN;
    if (displayConnection() == nil)
        return kCGErrorInvalidConnection;
    initDisplayState();
    NSArray *ids;
    BOOL any = NO;
    @synchronized(gDisplayStateLock) {
        ids = [[gDisplayState allKeys] copy];
        for (NSNumber *key in ids) {
            NSMutableDictionary *state = [gDisplayState objectForKey: key];
            if ([state objectForKey: @"captured"] || [state objectForKey: @"original"])
                any = YES;
            [state removeObjectForKey: @"captured"];
            CFRunLoopWakeUp(CFRunLoopGetMain());
        }
    }
    for (NSNumber *key in ids)
        restoreDisplayMode([key unsignedIntValue], NO, YES);
    [ids release];
    return any ? kCGErrorSuccess : kCGErrorFailure;
}

boolean_t CGDisplayIsCaptured(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    if (gDisplayState == nil)
        return FALSE;
    @synchronized(gDisplayStateLock) {
        return [[gDisplayState objectForKey: [NSNumber numberWithUnsignedInt: display]] objectForKey: @"captured"] != nil;
    }
}

#pragma mark - Framebuffer access and palettes

// Displays here are windows or X screens, composited by the window system: a program cannot map the framebuffer.
// What CGDisplayBaseAddress gives depends on the SDK the program was linked against.
//
// A program linked against SDK 10.6 or later gets a private, zero-filled block of pixel memory of the current mode's
// size, the same for every query, so that code that writes pixels through it works but shows nothing (that is how
// the display was observed to behave on macOS 10.14.4, tier 2).
//
// A program linked against an earlier SDK (or one that records none) comes from the time when games and Carbon programs
// drew straight into the screen through CGDisplayBaseAddress and CGDisplayBytesPerRow, which Mac OS X allowed up to about
// 10.6. The documented contract of those calls is a pointer to the pixels of the display. Such a program gets a block of
// the size of the display in the pixel layout of its architecture (blue first in memory on little-endian processors,
// big-endian xRGB and 1-5-5-5 on big-endian ones; 8 bits per pixel are indices of the display's palette), and what it
// draws there is shown: a timer of the main run loop (about 60 Hz) compares the block with the last frame shown, converts
// the rows that changed and has a window of the display show them (see presentFramebuffer). The cut-off at 10.6 is a
// guess, the same as that of the 8-bit screen modes of QuickDraw.
//
// Where the window is in the stack: Mac OS X composited direct drawing over the windows of the display, which a program
// that captured the display relied on (nothing of the desktop was seen). A captured display is covered by the
// framebuffer window above all other windows; otherwise the window is a desktop window (the lowest level, behind the
// program's own windows, and for the window system a desktop background, as the desktop was on the Macs of that time), so
// that a program that draws into the screen and keeps windows shows its windows over what it drew.
//
// The depth (bits per pixel) of the block is that of the display unless the layer above (QuickDraw's SetDepth) asked
// for another with _CGSDisplaySetFramebufferDepth; nothing of the host display changes. A change of depth clears the
// block, which keeps its address (the one block of the size of a 32-bit display serves every depth, so that a program
// that still writes through the address it had does no harm).
typedef struct {
    CGDirectDisplayID display;
    void *memory;           // the pixels the program sees
    size_t length;          // of memory
    uint32_t depth;         // 0: the display's own
    BOOL callerMemory;      // memory belongs to the layer above (_CGSDisplaySetFramebufferMemory); it is of a fixed size
    uint32_t palette[256];  // 0xAARRGGBB, with alpha 0xFF
    BOOL paletteSet;
    BOOL repaint;           // what is shown has to be drawn again as a whole (palette or depth changed)
    uint8_t *shadow;        // what was last shown, in the layout of memory
    size_t shadowLength;
    size_t shownRowBytes;   // the row size of shadow
    uint32_t shownDepth;
    CFRunLoopTimerRef timer;
    unsigned quietPasses;   // passes of the timer in a row that found nothing to show
    BOOL idlePresenter;     // the timer runs at the idle rate (see presenterAdapt)
    CGSWindow *window;
    BOOL windowCaptured;    // which kind of window the one above is
    BOOL windowShown;
    NSMutableData *backing; // what the window shows: BGRA, premultiplied, rows as wide as the display
    size_t backingWidth, backingHeight;
    CGSFramebufferDamageHandler damageHandler; // told what the program wrote (_CGSDisplaySetFramebufferDamageHandler)
    uint8_t *reported;      // the block as the handler last heard of it (zero at first: the block is cleared when it is made)
    uint8_t *snapshot;      // the part of the block that is being reported, as it was when it was compared
    size_t reportedLength;
    size_t reportedRowBytes;
    uint32_t reportedDepth;
    // How often the block was found written (framebufferWrites), and that count when the presenter and when the damage
    // handler last compared the whole block
    uint64_t writes;
    uint64_t shownWrites;
    uint64_t reportedWrites;
    unsigned modeWidth, modeHeight; // the size of the display that the last frame saw
    CGSFramebufferRowConverter converter; // makes the rows shown in the screen window (_CGSDisplaySetFramebufferRowConverter)
    void *converterInfo;
    NSMutableData *expanded; // the picture for the screen window when its rows are not those of backing at one scale
} DisplayFramebuffer;

static DisplayFramebuffer gFramebuffers[16];
static size_t gFramebufferCount;
static pthread_mutex_t gFramebufferLock = PTHREAD_MUTEX_INITIALIZER;

// The release of the SDK the main program was linked against, packed as 0x00MMmm00 (libdyld; 0 when it has none)
extern uint32_t dyld_get_program_sdk_version(void);

// Whether the block is shown in the screen window (see _CGSDisplaySetScreenWindow), which shows all of it, whatever it holds.
static BOOL framebufferInScreenWindow(void) {
    CGSWindow *window = copyScreenWindow(NULL, NULL);
    [window release];
    return window != nil;
}

// A screen in a window (_CGSDisplaySetScreenWindow) always has its block: the layer above asked for a screen to draw into.
static BOOL framebufferIsLive(void) {
    return dyld_get_program_sdk_version() < 0x000A0600 || framebufferInScreenWindow();
}

// With the lock held.
static DisplayFramebuffer *framebufferEntry(CGDirectDisplayID display, BOOL create) {
    for (size_t i = 0; i < gFramebufferCount; i++) {
        if (gFramebuffers[i].display == display)
            return &gFramebuffers[i];
    }
    if (!create || gFramebufferCount >= sizeof gFramebuffers / sizeof *gFramebuffers)
        return NULL;
    DisplayFramebuffer *entry = &gFramebuffers[gFramebufferCount++];
    memset(entry, 0, sizeof *entry);
    entry->display = display;
    return entry;
}

static uint32_t framebufferDepthOverride(CGDirectDisplayID display) {
    uint32_t depth = 0;
    if (!framebufferIsLive())
        return 0;
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, NO);
    if (entry != NULL)
        depth = entry->depth;
    pthread_mutex_unlock(&gFramebufferLock);
    return depth;
}

// The size of a row of the block in bytes: whole pixels at 8 bits and more; at 1 bit the pixels are packed (leftmost pixel in
// the high bit) and a row is a whole number of 16-bit words, which is how Inside Macintosh: Imaging With QuickDraw sizes the
// rows of a bit map; the pixels of 2 and 4 bits are packed the same way, the leftmost in the high bits.
static size_t framebufferRowBytes(unsigned width, uint32_t depth) {
    if (depth < 8)
        return (size_t) (((size_t) width * depth + 15) / 16) * 2;
    return (size_t) width * depth / 8;
}

// The mode dictionary as the program that has chosen another depth sees it: the depth, the samples and the row size of the
// framebuffer.
static NSDictionary *modeWithFramebufferDepth(CGDirectDisplayID display, NSDictionary *mode) {
    uint32_t depth = framebufferDepthOverride(display);
    if (depth == 0 || mode == nil)
        return mode;
    unsigned width = [[mode objectForKey: @"kCGDisplayPixelsWide"] unsignedIntValue];
    NSMutableDictionary *changed = [NSMutableDictionary dictionaryWithDictionary: mode];
    [changed setObject: [NSNumber numberWithUnsignedInt: depth] forKey: (NSString *) kCGDisplayBitsPerPixel];
    [changed setObject: [NSNumber numberWithUnsignedInt: depth >= 24 ? 8 : (depth == 16 ? 5 : depth)]
                forKey: (NSString *) kCGDisplayBitsPerSample];
    [changed setObject: [NSNumber numberWithUnsignedInt: depth > 8 ? 3 : 1] forKey: (NSString *) kCGDisplaySamplesPerPixel];
    [changed setObject: [NSNumber numberWithUnsignedInt: (unsigned) framebufferRowBytes(width, depth)]
                forKey: (NSString *) kCGDisplayBytesPerRow];
    return changed;
}

static void presentFramebuffer(CFRunLoopTimerRef timer, void *info);

// With the lock held: a count that changes when the block was written into since it was last asked, whatever made the write
// (the program, the layers above, a host library), so that one who compared the block need not compare it again while the
// count is the same. 0 when the system cannot tell (memory_written of elfcalls.h), and the block has to be compared.
static uint64_t framebufferWrites(DisplayFramebuffer *entry) {
    if (_elfcalls == NULL || _elfcalls->memory_written == NULL || entry->memory == NULL)
        return 0;
    int written = _elfcalls->memory_written(entry->memory, entry->length);
    if (written < 0)
        return 0;
    if (written > 0 || entry->writes == 0)
        entry->writes++;
    return entry->writes;
}

// framebufferWrites of the display's block, for the layer that composes the screen in it (the classic Window Manager): it looks
// for what the program wrote into the block only when the count has changed.
__attribute__((visibility("default"))) uint64_t _CGSDisplayFramebufferWrites(CGDirectDisplayID display) {
    uint64_t writes = 0;
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, NO);
    if (entry != NULL)
        writes = framebufferWrites(entry);
    pthread_mutex_unlock(&gFramebufferLock);
    return writes;
}

// With the lock held: the memory of the block, as large as one of the display's pixels at 32 bits needs, kept for the life of
// the process (a larger mode needs a new block; the old one stays valid for code still using it).
static BOOL framebufferEnsureMemory(DisplayFramebuffer *entry, size_t length) {
    if (entry->length >= length)
        return YES;
    void *memory = mmap(NULL, length, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
    if (memory == MAP_FAILED)
        return NO;
    entry->memory = memory;
    entry->length = length;
    entry->repaint = YES;
    framebufferChanged();
    return YES;
}

// How often the timer looks at the block: sixty times a second while the program draws, and four times a second after half a
// second of passes that found nothing changed. Comparing the whole block costs more than anything else a program that waits for
// its input does, so a program that is idle spends that on nothing; what it draws next is shown within a quarter of a second (and
// at once when the layer that composes the screen says it drew, _CGSDisplayFramebufferTouched). GUESS: the half second and the
// quarter second are chosen, no document gives them; the rate while the program draws is the one the timer always had.
#define PRESENT_BUSY_INTERVAL (1.0 / 60.0)
#define PRESENT_IDLE_INTERVAL (1.0 / 4.0)
#define PRESENT_QUIET_PASSES 30

// With the lock held: the timer of the entry, at the busy or the idle rate (an earlier one is taken away).
static void framebufferStartTimer(DisplayFramebuffer *entry, BOOL idle) {
    if (entry->timer != NULL) {
        CFRunLoopTimerInvalidate(entry->timer);
        CFRelease(entry->timer);
        entry->timer = NULL;
    }
    CFTimeInterval interval = idle ? PRESENT_IDLE_INTERVAL : PRESENT_BUSY_INTERVAL;
    CFRunLoopTimerContext context = {0, NULL, NULL, NULL, NULL};
    context.info = (void *) (uintptr_t) entry->display;
    entry->timer = CFRunLoopTimerCreate(kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + interval, interval, 0, 0,
                                        presentFramebuffer, &context);
    entry->idlePresenter = idle;
    if (entry->timer != NULL)
        CFRunLoopAddTimer(CFRunLoopGetMain(), entry->timer, kCFRunLoopCommonModes);
}

// With the lock held: starts the timer that shows the block, once.
static void framebufferStartPresenter(DisplayFramebuffer *entry) {
    if (entry->timer != NULL)
        return;
    entry->quietPasses = 0;
    framebufferStartTimer(entry, NO);
}

// After a pass of the timer: it goes to the idle rate once the passes find nothing, and back to the busy one with the first pass
// that does.
static void presenterAdapt(CGDirectDisplayID display, BOOL found) {
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, NO);
    if (entry != NULL && entry->timer != NULL) {
        if (found) {
            entry->quietPasses = 0;
        } else if (entry->quietPasses < PRESENT_QUIET_PASSES) {
            entry->quietPasses++;
        }
        BOOL idle = entry->quietPasses >= PRESENT_QUIET_PASSES;
        if (idle != entry->idlePresenter)
            framebufferStartTimer(entry, idle);
    }
    pthread_mutex_unlock(&gFramebufferLock);
}

// The layer that composes the screen (the classic Window Manager) calls this when it wrote into the block: the timer looks at it
// now, and runs at the busy rate while there is something to show.
__attribute__((visibility("default"))) void _CGSDisplayFramebufferTouched(void) {
    pthread_mutex_lock(&gFramebufferLock);
    for (size_t i = 0; i < gFramebufferCount; i++) {
        DisplayFramebuffer *entry = &gFramebuffers[i];
        if (entry->timer != NULL && entry->idlePresenter) {
            entry->quietPasses = 0;
            CFRunLoopTimerSetNextFireDate(entry->timer, CFAbsoluteTimeGetCurrent());
        }
    }
    pthread_mutex_unlock(&gFramebufferLock);
}

// The layer that composes the screen calls this when a call of the program ends. The timer that shows the block runs on the main
// run loop, which a program of the era of direct screen access does not run while it works: one that fills a document for minutes
// without asking for an event would show nothing of it all that time, where the screen of such a machine shows what is in its memory
// at once. So on the main thread a pass that is due (its timer should have fired) is made now, and the timer counts from it.
__attribute__((visibility("default"))) void _CGSDisplayFramebufferPresentDue(void) {
    if (!pthread_main_np())
        return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    CGDirectDisplayID due[8];
    size_t count = 0;
    pthread_mutex_lock(&gFramebufferLock);
    for (size_t i = 0; i < gFramebufferCount && count < sizeof(due) / sizeof(due[0]); i++) {
        DisplayFramebuffer *entry = &gFramebuffers[i];
        if (entry->timer != NULL && CFRunLoopTimerGetNextFireDate(entry->timer) <= now)
            due[count++] = entry->display;
    }
    pthread_mutex_unlock(&gFramebufferLock);
    for (size_t i = 0; i < count; i++) {
        presentFramebuffer(NULL, (void *) (uintptr_t) due[i]);
        pthread_mutex_lock(&gFramebufferLock);
        DisplayFramebuffer *entry = framebufferEntry(due[i], NO);
        if (entry != NULL && entry->timer != NULL)
            CFRunLoopTimerSetNextFireDate(entry->timer, CFAbsoluteTimeGetCurrent() + CFRunLoopTimerGetInterval(entry->timer));
        pthread_mutex_unlock(&gFramebufferLock);
    }
}

void *CGDisplayBaseAddress(CGDirectDisplayID display) {
    DRAIN_AUTORELEASED_ON_RETURN;
    // Rows are counted in pixels, which are not points on a scaled display.
    NSDictionary *mode = legacyCurrentMode(display);
    unsigned pixelsHigh = [[mode objectForKey: @"kCGDisplayPixelsHigh"] unsignedIntValue];
    unsigned pixelsWide = [[mode objectForKey: @"kCGDisplayPixelsWide"] unsignedIntValue];
    size_t length = CGDisplayBytesPerRow(display) * pixelsHigh;
    BOOL live = framebufferIsLive();
    if (live)
        length = (size_t) pixelsWide * 4 * pixelsHigh;
    if (length == 0)
        return NULL;

    void *result = NULL;
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, YES);
    if (entry != NULL && entry->callerMemory) {
        // The memory the layer above gave is not replaced; the block is there while the rows of the depth fit in it.
        size_t needed = framebufferRowBytes(pixelsWide, entry->depth != 0 ? entry->depth : 32) * pixelsHigh;
        if (needed <= entry->length) {
            result = entry->memory;
            if (live)
                framebufferStartPresenter(entry);
        }
    } else if (entry != NULL && framebufferEnsureMemory(entry, length)) {
        result = entry->memory;
        if (live)
            framebufferStartPresenter(entry);
    }
    pthread_mutex_unlock(&gFramebufferLock);
    return result;
}

// The screen window came or went (see _CGSDisplaySetScreenWindow): the block is shown again as a whole, in the window that
// shows it now, at the size the display has now (which CGDisplayBaseAddress gives it, starting the presenter).
static void framebufferScreenWindowChanged(CGDirectDisplayID display) {
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, NO);
    if (entry != NULL)
        entry->repaint = YES;
    framebufferChanged();
    pthread_mutex_unlock(&gFramebufferLock);
    CGDisplayBaseAddress(display);
}

// The checks and the memory that setting a depth needs, for a display of pixelsWide by pixelsHigh pixels (pointsWide by pointsHigh
// points, which is what the caller's memory is checked in, as _CGSDisplaySetFramebufferMemory does). The size is the one the display
// will have, which a mode switch passes before it changes the display. A block the display needs for that size is allocated but
// not made the display's until framebufferApplyDepth, so a switch that fails afterwards leaves the old one presented.
static CGError framebufferPrepareDepth(CGDirectDisplayID display, uint32_t bitsPerPixel, unsigned pixelsWide, unsigned pixelsHigh,
                                       unsigned pointsWide, unsigned pointsHigh, BOOL checkCallerMemory, FramebufferSpare *spare) {
    if (!framebufferIsLive())
        return kCGErrorNoneAvailable;
    if (bitsPerPixel != 0 && bitsPerPixel != 1 && bitsPerPixel != 2 && bitsPerPixel != 4 && bitsPerPixel != 8 && bitsPerPixel != 16 && bitsPerPixel != 32)
        return kCGErrorIllegalArgument;
    CGError error = kCGErrorSuccess;
    size_t length = (size_t) pixelsWide * 4 * pixelsHigh;
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, NO);
    if (entry == NULL) {
        if (length == 0) {
            error = kCGErrorIllegalArgument;
        } else {
            entry = framebufferEntry(display, YES);
            if (entry == NULL)
                error = kCGErrorIllegalArgument;
        }
    }
    if (error == kCGErrorSuccess && entry->callerMemory) {
        // Memory the layer above gave has a size of its own.
        if (checkCallerMemory && framebufferRowBytes(pointsWide, bitsPerPixel != 0 ? bitsPerPixel : 32) * pointsHigh > entry->length)
            error = kCGErrorRangeCheck;
    } else if (error == kCGErrorSuccess && length == 0) {
        error = kCGErrorIllegalArgument;
    } else if (error == kCGErrorSuccess && entry->length < length) {
        void *memory = mmap(NULL, length, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
        if (memory == MAP_FAILED) {
            error = kCGErrorIllegalArgument;
        } else {
            spare->memory = memory;
            spare->length = length;
        }
    }
    pthread_mutex_unlock(&gFramebufferLock);
    return error;
}

static void framebufferDiscardSpare(FramebufferSpare *spare) {
    if (spare->memory != NULL)
        munmap(spare->memory, spare->length);
    spare->memory = NULL;
}

// With framebufferPrepareDepth done: makes the spare block the display's (the old one stays mapped for code still using it), sets
// the depth, clears the block and shows it again as a whole. Re-checks caller memory length under gFramebufferLock when
// minCallerLength > 0 so a concurrent _CGSDisplaySetFramebufferMemory cannot bypass the check.
static CGError framebufferApplyDepth(CGDirectDisplayID display, uint32_t bitsPerPixel, size_t minCallerLength, FramebufferSpare *spare) {
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, NO);
    if (entry != NULL) {
        if (entry->callerMemory && minCallerLength > 0 && minCallerLength > entry->length) {
            pthread_mutex_unlock(&gFramebufferLock);
            return kCGErrorRangeCheck;
        }
        BOOL swapped = spare->memory != NULL && !entry->callerMemory && entry->length < spare->length;
        if (swapped) {
            entry->memory = spare->memory;
            entry->length = spare->length;
            spare->memory = NULL;
        }
        if (swapped || entry->depth != bitsPerPixel) {
            entry->depth = bitsPerPixel;
            if (!swapped)
                memset(entry->memory, 0, entry->length);
            entry->repaint = YES;
            framebufferChanged();
        }
        if (!entry->callerMemory)
            framebufferStartPresenter(entry);
    }
    pthread_mutex_unlock(&gFramebufferLock);
    return kCGErrorSuccess;
}

// Sets the depth of the block of the display (1, 2, 4, 8, 16 or 32 bits per pixel; 0 for the display's own) for the program of the
// era of direct screen access, which the layer above (QuickDraw's SetDepth) does when the program asks for a depth. The block
// is cleared and shown again as a whole. Nothing of the display changes. kCGErrorNoneAvailable for a program that does
// not get such a block (see above), kCGErrorIllegalArgument for another depth.
CGError _CGSDisplaySetFramebufferDepth(CGDirectDisplayID display, uint32_t bitsPerPixel) {
    DRAIN_AUTORELEASED_ON_RETURN;
    // The block is in pixels, which are not the points of CGDisplayPixelsWide on a scaled display.
    NSDictionary *mode = legacyCurrentMode(display);
    unsigned pointsWide = (unsigned) CGDisplayPixelsWide(display), pointsHigh = (unsigned) CGDisplayPixelsHigh(display);
    FramebufferSpare spare = {NULL, 0};
    CGError error = framebufferPrepareDepth(display, bitsPerPixel, [[mode objectForKey: @"kCGDisplayPixelsWide"] unsignedIntValue],
                                            [[mode objectForKey: @"kCGDisplayPixelsHigh"] unsignedIntValue],
                                            pointsWide, pointsHigh, YES, &spare);
    if (error != kCGErrorSuccess)
        return error;
    size_t minCallerLength = framebufferRowBytes(pointsWide, bitsPerPixel != 0 ? bitsPerPixel : 32) * pointsHigh;
    error = framebufferApplyDepth(display, bitsPerPixel, minCallerLength, &spare);
    framebufferDiscardSpare(&spare);
    if (error != kCGErrorSuccess)
        return error;
    initDisplayState();
    @synchronized(gDisplayStateLock) {
        [stateForDisplay(display) removeObjectForKey: @"depthFromSwitch"];
    }
    return kCGErrorSuccess;
}

// Places the block of the display in memory of the caller's: length bytes at memory (which must stay valid and be at least as
// large as the rows of the depth in use need; the 1-bit block of the display is the smallest). The layer above that runs a
// program whose address space is smaller than the display's block (24-bit addressing) uses it to put the block where the
// program can reach it. The block is cleared and shown again as a whole; the memory the block had before stays mapped for code
// still holding its address. A depth that does not fit in the memory is refused with kCGErrorRangeCheck, and the block is not
// there (CGDisplayBaseAddress gives NULL) until a depth that fits is set. kCGErrorNoneAvailable for a program that does not get
// such a block, kCGErrorIllegalArgument for no memory or memory too small for 1 bit.
CGError _CGSDisplaySetFramebufferMemory(CGDirectDisplayID display, void *memory, size_t length) {
    if (!framebufferIsLive())
        return kCGErrorNoneAvailable;
    size_t smallest = framebufferRowBytes((unsigned) CGDisplayPixelsWide(display), 1) * CGDisplayPixelsHigh(display);
    if (memory == NULL || smallest == 0 || length < smallest)
        return kCGErrorIllegalArgument;
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, YES);
    if (entry != NULL) {
        entry->memory = memory;
        entry->length = length;
        entry->callerMemory = YES;
        memset(memory, 0, length);
        free(entry->shadow);
        entry->shadow = NULL;
        entry->shadowLength = 0;
        entry->repaint = YES;
        framebufferChanged();
    }
    pthread_mutex_unlock(&gFramebufferLock);
    return entry != NULL ? kCGErrorSuccess : kCGErrorFailure;
}

CGError _CGSDisplaySetFramebufferDamageHandler(CGDirectDisplayID display, CGSFramebufferDamageHandler handler) {
    if (!framebufferIsLive())
        return kCGErrorNoneAvailable;
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, YES);
    if (entry != NULL)
        entry->damageHandler = handler;
    pthread_mutex_unlock(&gFramebufferLock);
    return entry != NULL ? kCGErrorSuccess : kCGErrorFailure;
}

static void framebufferReportDamage(CGDirectDisplayID display, CGRect area);

CGError _CGSDisplayCollectFramebufferDamage(CGDirectDisplayID display, CGRect area) {
    if (!framebufferIsLive())
        return kCGErrorNoneAvailable;
    framebufferReportDamage(display, area);
    return kCGErrorSuccess;
}

// Sets the palette of the block at 2, 4 or 8 bits per pixel: count entries (at most 256) of 0x00RRGGBB; the block is shown again
// with the new colors. The layer above (QuickDraw's SetEntries and AnimateEntries) keeps its own table of the device and
// tells this one the colors.
CGError _CGSDisplaySetFramebufferPalette(CGDirectDisplayID display, const uint32_t *rgb, uint32_t count) {
    if (!framebufferIsLive())
        return kCGErrorNoneAvailable;
    if (rgb == NULL || count > 256)
        return kCGErrorIllegalArgument;
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, YES);
    if (entry != NULL) {
        for (uint32_t i = 0; i < count; i++)
            entry->palette[i] = 0xFF000000u | (rgb[i] & 0x00FFFFFFu);
        entry->paletteSet = YES;
        entry->repaint = YES;
    }
    pthread_mutex_unlock(&gFramebufferLock);
    return entry != NULL ? kCGErrorSuccess : kCGErrorFailure;
}

CGError _CGSDisplaySetFramebufferRowConverter(CGDirectDisplayID display, CGSFramebufferRowConverter converter, void *info) {
    if (!framebufferIsLive())
        return kCGErrorNoneAvailable;
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, YES);
    if (entry != NULL) {
        entry->converter = converter;
        entry->converterInfo = info;
        entry->repaint = YES;
    }
    pthread_mutex_unlock(&gFramebufferLock);
    _CGSDisplayFramebufferTouched();
    return entry != NULL ? kCGErrorSuccess : kCGErrorFailure;
}

// With the lock held: the rows from top to bottom (exclusive) of the block, as the screen window shows them, in the picture that has
// each pixel of the screen scale.across times across and scale.down times down. The rows come from the converter of the layer above
// when there is one, else from the backing. NO without memory.
static BOOL framebufferExpand(DisplayFramebuffer *entry, unsigned width, unsigned height, CGSScreenScale scale, unsigned top,
                              unsigned bottom) {
    size_t across = (size_t) width * scale.across, length = across * 4 * height * scale.down;
    BOOL fresh = [entry->expanded length] != length;
    if (fresh) {
        [entry->expanded release];
        entry->expanded = [[NSMutableData alloc] initWithLength: length];
        top = 0;
        bottom = height;
    }
    uint32_t *picture = [entry->expanded mutableBytes];
    if (picture == NULL)
        return NO;
    const uint32_t *backing = [entry->backing bytes];
    for (unsigned y = top; y < bottom; y++) {
        uint32_t *row = picture + (size_t) y * scale.down * across;
        if (entry->converter != NULL) {
            entry->converter(entry->converterInfo, entry->shadow + (size_t) y * entry->shownRowBytes, y, row, (uint32_t) across);
        } else {
            const uint32_t *from = backing + (size_t) y * width;
            for (size_t x = 0; x < across; x++)
                row[x] = from[x / scale.across];
        }
        for (unsigned k = 1; k < scale.down; k++)
            memcpy(row + k * across, row, across * 4);
    }
    return YES;
}

// With the lock held: the palette of an 8-bit block that has none yet is the standard 8-bit table of the Macs of that time.
static void framebufferDefaultPalette(DisplayFramebuffer *entry) {
    if (entry->paletteSet)
        return;
    CGDirectPaletteRef standard = CGPaletteCreateDefaultColorPalette();
    for (uint32_t i = 0; i < 256; i++) {
        CGDeviceColor c = standard != NULL ? CGPaletteGetColorAtIndex(standard, i) : (CGDeviceColor){0, 0, 0};
        uint32_t r = (uint32_t) (c.red * 255.0f + 0.5f), g = (uint32_t) (c.green * 255.0f + 0.5f),
                 b = (uint32_t) (c.blue * 255.0f + 0.5f);
        entry->palette[i] = 0xFF000000u | (r << 16) | (g << 8) | b;
    }
    if (standard != NULL)
        CGPaletteRelease(standard);
    entry->paletteSet = YES;
}

// One row of the block converted to BGRA (alpha 0xFF) for the pixels from first to last (exclusive).
static void framebufferConvertRow(const uint8_t *src, uint8_t *dst, unsigned first, unsigned last, uint32_t depth,
                                  const uint32_t *palette) {
    for (unsigned x = first; x < last; x++) {
        uint8_t *out = dst + (size_t) x * 4;
        if (depth == 1) {
            // a set bit is black, a clear bit white (the table of a 1-bit pixel map, Imaging With QuickDraw, Color Tables)
            uint8_t v = (src[x >> 3] >> (7 - (x & 7))) & 1 ? 0x00 : 0xFF;
            out[0] = out[1] = out[2] = v;
        } else if (depth == 2 || depth == 4) {
            // an index into the palette, packed with the leftmost pixel in the high bits of a byte
            unsigned bit = x * depth;
            uint32_t c = palette[(src[bit >> 3] >> (8 - depth - (bit & 7))) & ((1u << depth) - 1)];
            out[0] = (uint8_t) c;
            out[1] = (uint8_t) (c >> 8);
            out[2] = (uint8_t) (c >> 16);
        } else if (depth == 8) {
            uint32_t c = palette[src[x]];
            out[0] = (uint8_t) c;
            out[1] = (uint8_t) (c >> 8);
            out[2] = (uint8_t) (c >> 16);
        } else if (depth == 16) {
            const uint8_t *p = src + (size_t) x * 2;
#if defined(__BIG_ENDIAN__)
            unsigned v = ((unsigned) p[0] << 8) | p[1];
#else
            unsigned v = ((unsigned) p[1] << 8) | p[0];
#endif
            unsigned r = (v >> 10) & 31, g = (v >> 5) & 31, b = v & 31;
            out[0] = (uint8_t) ((b << 3) | (b >> 2));
            out[1] = (uint8_t) ((g << 3) | (g >> 2));
            out[2] = (uint8_t) ((r << 3) | (r >> 2));
        } else {
            const uint8_t *p = src + (size_t) x * 4;
#if defined(__BIG_ENDIAN__)
            out[0] = p[3]; out[1] = p[2]; out[2] = p[1];
#else
            out[0] = p[0]; out[1] = p[1]; out[2] = p[2];
#endif
        }
        out[3] = 0xFF;
    }
}

// A window system that decides the size of the window and waits for the client to answer (Wayland) is answered at once: the
// backing is as large as the display and is shown scaled to the size the window system chose. A window system that asks for
// the window to be painted again (the window was mapped or uncovered) has the whole block shown again with the next frame.
static void framebufferWindowEvent(CGSWindow *window, const CGSToplevelEvent *event, void *info) {
    if (event->kind == kCGSToplevelEventConfigured) {
        [window toplevelConfigureApplied];
    } else if (event->kind == kCGSToplevelEventExposed) {
        pthread_mutex_lock(&gFramebufferLock);
        DisplayFramebuffer *entry = framebufferEntry((CGDirectDisplayID) (uintptr_t) info, NO);
        if (entry != NULL && entry->window == window)
            entry->repaint = YES;
        pthread_mutex_unlock(&gFramebufferLock);
    }
}

// Makes the window that shows the block: a window of the display's size and place, without a frame or focus. Not captured:
// a window of the desktop kind at the desktop level. Captured: not managed by the window manager, fullscreen, above all.
static CGSWindow *framebufferMakeWindow(CGDirectDisplayID display, BOOL captured) {
    CGRect bounds = CGDisplayBounds(display);
    CGRect main = CGDisplayBounds(CGMainDisplayID());
    CGSToplevelAttributes attributes;
    memset(&attributes, 0, sizeof attributes);
    attributes.frame = CGRectMake(bounds.origin.x, main.size.height - (bounds.origin.y + bounds.size.height), bounds.size.width,
                                  bounds.size.height);
    CGPoint logicalOrigin;
    if (copyLogicalScreen(NULL, NULL, &logicalOrigin)) {
        // The logical screen is a part of the real display: the window is there, not at the display's origin.
        BOOL connected;
        NSArray<CGSScreen *> *screens = windowSystemScreens(&connected);
        CGSScreen *real = [screens count] > 0 ? [screens objectAtIndex: 0] : nil;
        if (real != nil)
            attributes.frame = CGRectMake(logicalOrigin.x, [real bounds].size.height - (logicalOrigin.y + bounds.size.height),
                                          bounds.size.width, bounds.size.height);
    }
    attributes.unmanaged = captured;
    CGSWindow *window = _CGSNewToplevelWindow(&attributes);
    if (window == nil)
        return nil;
    CGSToplevelHints hints;
    memset(&hints, 0, sizeof hints);
    hints.kind = captured ? kCGSToplevelKindNormal : kCGSToplevelKindDesktop;
    hints.skipsTaskList = YES;
    [window setToplevelHints: &hints];
    [window setToplevelTitlebarKind: kCGSToplevelTitlebarNone];
    [window setToplevelDecorated: NO];
    [window setToplevelContentsOpaque: YES];
    [window setToplevelEventProc: framebufferWindowEvent info: (void *) (uintptr_t) display];
    // The backing has the pixels of the display; the window is as large as the display is in points.
    CGSize pixels = CGSizeMake((CGFloat) CGDisplayPixelsWide(display), (CGFloat) CGDisplayPixelsHigh(display));
    CGFloat scale = bounds.size.width > 0 ? pixels.width / bounds.size.width : 1;
    [window setPresentedBackingScale: (uint32_t) (scale * 120 + 0.5) integerScale: (int32_t) (scale + 0.5) logicalSize: bounds.size];
    [window setToplevelStacksByLevel: NO];
    [window setToplevelLevel: captured ? CGShieldingWindowLevel() : kCGDesktopWindowLevel];
    [window setToplevelFrame: attributes.frame];
    if (captured)
        [window setToplevelFullscreen: YES force: NO];
    return window;
}

// What the program wrote into the block inside `area` (display pixels; the part outside the display is ignored) since it was last
// reported, told to the handler of _CGSDisplaySetFramebufferDamageHandler now, on the calling thread: the rectangle of the pixels
// that differ and the block as it was before. The frame of the presenter reports the whole block; the layer above asks for a part
// (_CGSDisplayCollectFramebufferDamage) before it draws there. A call from the handler itself does nothing.
static void framebufferReportDamage(CGDirectDisplayID display, CGRect area) {
    static __thread BOOL inHandler;
    static pthread_mutex_t reportLock = PTHREAD_MUTEX_INITIALIZER;
    if (inHandler || framebufferInScreenWindow())
        return;
    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, NO);
    if (entry == NULL || entry->damageHandler == NULL || entry->memory == NULL) {
        pthread_mutex_unlock(&gFramebufferLock);
        return;
    }
    if (entry->modeWidth == 0 || entry->modeHeight == 0) {
        pthread_mutex_unlock(&gFramebufferLock);
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSDictionary *mode = legacyCurrentMode(display);
        unsigned w = [[mode objectForKey: @"kCGDisplayPixelsWide"] unsignedIntValue];
        unsigned h = [[mode objectForKey: @"kCGDisplayPixelsHigh"] unsignedIntValue];
        [pool release];
        pthread_mutex_lock(&gFramebufferLock);
        entry = framebufferEntry(display, NO);
        if (entry == NULL || entry->damageHandler == NULL || entry->memory == NULL) {
            pthread_mutex_unlock(&gFramebufferLock);
            return;
        }
        entry->modeWidth = w;
        entry->modeHeight = h;
    }
    unsigned width = entry->modeWidth, height = entry->modeHeight;
    uint32_t depth = entry->depth != 0 ? entry->depth : 32;
    size_t rowBytes = framebufferRowBytes(width, depth);
    if (width == 0 || height == 0 || rowBytes * height > entry->length) {
        pthread_mutex_unlock(&gFramebufferLock);
        return;
    }
    if (entry->reported == NULL || entry->reportedLength != entry->length || entry->reportedRowBytes != rowBytes ||
        entry->reportedDepth != depth) {
        // a block of another layout is a cleared one
        free(entry->reported);
        free(entry->snapshot);
        entry->reported = calloc(1, entry->length);
        entry->snapshot = calloc(1, entry->length);
        entry->reportedLength = entry->reported != NULL && entry->snapshot != NULL ? entry->length : 0;
        entry->reportedRowBytes = rowBytes;
        entry->reportedDepth = depth;
        entry->reportedWrites = 0;
    }
    if (entry->reportedLength == 0) {
        pthread_mutex_unlock(&gFramebufferLock);
        return;
    }
    // nothing was written since the whole block was last reported: there is nothing to find in any part of it
    uint64_t writes = framebufferWrites(entry);
    if (writes != 0 && writes == entry->reportedWrites) {
        pthread_mutex_unlock(&gFramebufferLock);
        return;
    }
    CGSFramebufferDamageHandler handler = entry->damageHandler;
    const uint8_t *memory = entry->memory;
    uint8_t *reported = entry->reported, *snapshot = entry->snapshot;
    // the part of the block to compare: rows y0 to y1, in each the bytes of the pixels x0 to x1
    CGRect clipped = CGRectIntersection(area, CGRectMake(0, 0, width, height));
    if (CGRectIsNull(clipped) || CGRectIsEmpty(clipped)) {
        pthread_mutex_unlock(&gFramebufferLock);
        return;
    }
    unsigned y0 = (unsigned) clipped.origin.y, y1 = (unsigned) ceil(clipped.origin.y + clipped.size.height);
    unsigned x0 = (unsigned) clipped.origin.x, x1 = (unsigned) ceil(clipped.origin.x + clipped.size.width);
    size_t b0 = (size_t) x0 * depth / 8, b1 = ((size_t) x1 * depth + 7) / 8;
    if (b1 > rowBytes)
        b1 = rowBytes;
    unsigned dTop = height, dBottom = 0, dLeft = width, dRight = 0;
    for (unsigned y = y0; y < y1; y++) {
        const uint8_t *row = memory + (size_t) y * rowBytes;
        uint8_t *old = reported + (size_t) y * rowBytes, *snap = snapshot + (size_t) y * rowBytes;
        memcpy(snap + b0, row + b0, b1 - b0);
        if (memcmp(snap + b0, old + b0, b1 - b0) == 0)
            continue;
        size_t a = b0, b = b1;
        while (snap[a] == old[a])
            a++;
        while (snap[b - 1] == old[b - 1])
            b--;
        unsigned first = (unsigned) (a * 8 / depth), last = (unsigned) ((b * 8 + depth - 1) / depth);
        if (last > width)
            last = width;
        if (y < dTop) dTop = y;
        dBottom = y + 1;
        if (first < dLeft) dLeft = first;
        if (last > dRight) dRight = last;
    }
    BOOL whole = y0 == 0 && y1 >= height && b0 == 0 && b1 >= rowBytes;
    if (whole && !(dBottom > dTop && dRight > dLeft))
        entry->reportedWrites = writes;
    pthread_mutex_unlock(&gFramebufferLock);
    if (dBottom > dTop && dRight > dLeft) {
        pthread_mutex_lock(&reportLock);
        inHandler = YES;
        handler(display, CGRectMake(dLeft, dTop, dRight - dLeft, dBottom - dTop), reported, rowBytes);
        inHandler = NO;
        pthread_mutex_unlock(&reportLock);
        // what was compared is what the handler has been told about
        pthread_mutex_lock(&gFramebufferLock);
        entry = framebufferEntry(display, NO);
        if (entry != NULL && entry->reported == reported && entry->snapshot == snapshot) {
            for (unsigned y = dTop; y < dBottom; y++)
                memcpy(reported + (size_t) y * rowBytes + b0, snapshot + (size_t) y * rowBytes + b0, b1 - b0);
            if (whole)
                entry->reportedWrites = writes;
        }
        pthread_mutex_unlock(&gFramebufferLock);
    }
}

// The size of the display's mode, for the timer. Building the mode costs round trips to the window system, which the timer would
// make sixty times a second for as long as the process lives, so the size is kept for as long as the count of the changes of the
// framebuffer (framebufferChanged: the mode, the depth, the memory, the screen window) says nothing changed.
static void presenterModeSize(CGDirectDisplayID display, unsigned *width, unsigned *height) {
    static struct {
        CGDirectDisplayID display;
        uint32_t generation;
        unsigned width, height;
        BOOL known;
    } cache;
    uint32_t generation = _CGSDisplayFramebufferGeneration();
    if (!cache.known || cache.display != display || cache.generation != generation) {
        NSDictionary *mode = legacyCurrentMode(display);
        cache.width = [[mode objectForKey: @"kCGDisplayPixelsWide"] unsignedIntValue];
        cache.height = [[mode objectForKey: @"kCGDisplayPixelsHigh"] unsignedIntValue];
        cache.display = display;
        cache.generation = generation;
        cache.known = cache.width != 0 && cache.height != 0;
    }
    *width = cache.width;
    *height = cache.height;
}

// The timer of the main run loop: shows what the program drew. The rows of the block that differ from the last frame are
// converted (through the palette at 2, 4 and 8 bits) into the backing of the window, which shows the changed part.
// Says whether it found something to show (or the window's state changed).
static BOOL presentFramebufferPass(CGDirectDisplayID display) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    unsigned width, height;
    presenterModeSize(display, &width, &height);
    BOOL captured = CGDisplayIsCaptured(display);

    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *known = framebufferEntry(display, NO);
    if (known != NULL) {
        known->modeWidth = width;
        known->modeHeight = height;
    }
    pthread_mutex_unlock(&gFramebufferLock);
    framebufferReportDamage(display, CGRectMake(0, 0, width, height));

    pthread_mutex_lock(&gFramebufferLock);
    DisplayFramebuffer *entry = framebufferEntry(display, NO);
    if (entry != NULL && entry->damageHandler != NULL && !framebufferInScreenWindow()) {
        // The layer above has taken over what the program writes (_CGSDisplaySetFramebufferDamageHandler): it shows it in the
        // program's own windows, so the block has no window of its own. One would show a second copy of the screen next to them
        // (on the Wayland backend a background surface at the output's origin, which is not one of the program's windows).
        CGSWindow *own = entry->window;
        entry->window = nil;
        entry->windowShown = NO;
        pthread_mutex_unlock(&gFramebufferLock);
        if (own != nil) {
            [own orderWindow: kCGSOrderOut relativeTo: nil];
            [own release];
        }
        [pool release];
        return NO;
    }
    uint32_t blockDepth = entry != NULL && entry->depth != 0 ? entry->depth : 32;
    if (entry == NULL || entry->memory == NULL || width == 0 || height == 0 ||
        framebufferRowBytes(width, blockDepth) * height > entry->length) {
        pthread_mutex_unlock(&gFramebufferLock);
        [pool release];
        return NO;
    }
    uint32_t depth = entry->depth != 0 ? entry->depth : 32;
    size_t rowBytes = framebufferRowBytes(width, depth);
    size_t used = rowBytes * height;
    if (entry->shadow == NULL || entry->shadowLength < used || entry->shownRowBytes != rowBytes || entry->shownDepth != depth) {
        free(entry->shadow);
        entry->shadow = calloc(1, entry->length);
        entry->shadowLength = entry->shadow != NULL ? entry->length : 0;
        entry->shownRowBytes = rowBytes;
        entry->shownDepth = depth;
        entry->repaint = entry->window != nil || framebufferInScreenWindow();
    }
    if (entry->shadow == NULL) {
        pthread_mutex_unlock(&gFramebufferLock);
        [pool release];
        return NO;
    }
    if (depth == 2 || depth == 4 || depth == 8)
        framebufferDefaultPalette(entry);
    if (entry->backing == nil || entry->backingWidth != width || entry->backingHeight != height) {
        [entry->backing release];
        entry->backing = [[NSMutableData alloc] initWithLength: (size_t) width * 4 * height];
        entry->backingWidth = width;
        entry->backingHeight = height;
        entry->repaint = entry->window != nil || framebufferInScreenWindow();
    }

    // What changed: the rows, and in them from the first to the last pixel that differs.
    const uint8_t *memory = entry->memory;
    uint8_t *shadow = entry->shadow;
    uint8_t *backing = [entry->backing mutableBytes];
    BOOL all = entry->repaint;
    // asked before the comparison, so that a write made during it counts for the next one
    uint64_t writes = framebufferWrites(entry);
    BOOL unwritten = !all && writes != 0 && writes == entry->shownWrites;
    entry->shownWrites = writes;
    unsigned top = height, bottom = 0, left = width, right = 0;
    for (unsigned y = 0; y < height && !unwritten; y++) {
        const uint8_t *row = memory + (size_t) y * rowBytes;
        uint8_t *shown = shadow + (size_t) y * rowBytes;
        unsigned first = 0, last = width;
        if (!all) {
            if (memcmp(row, shown, rowBytes) == 0)
                continue;
            size_t a = 0, b = rowBytes;
            while (row[a] == shown[a])
                a++;
            while (row[b - 1] == shown[b - 1])
                b--;
            first = (unsigned) (a * 8 / depth);
            last = (unsigned) ((b * 8 + depth - 1) / depth);
            if (last > width)
                last = width;
        }
        memcpy(shown, row, rowBytes);
        framebufferConvertRow(row, backing + (size_t) y * width * 4, first, last, depth, entry->palette);
        if (y < top) top = y;
        bottom = y + 1;
        if (first < left) left = first;
        if (last > right) right = last;
    }
    entry->repaint = NO;
    CGSScreenScale scale = {1, 1};
    CGSWindow *screenWindow = copyScreenWindowScaled(NULL, NULL, &scale);
    if (screenWindow != nil) {
        // The screen in a window (see _CGSDisplaySetScreenWindow) is one retained surface: only what changed is copied into the
        // window's contents, and the window is presented as a whole, because a window-system backend may not preserve pixels
        // outside a partial update while the pointer is grabbed for tracking.
        // The framebuffer's own window is not used.
        CGSWindow *own = entry->window;
        entry->window = nil;
        entry->windowShown = NO;
        NSMutableData *pixels = bottom > top && right > left ? [entry->backing retain] : nil;
        CGRect changed = CGRectMake(left, top, right - left, bottom - top);
        unsigned shownWidth = width, shownHeight = height, shownScale = scale.across;
        if (pixels != nil && (scale.across != scale.down || entry->converter != NULL)) {
            // The rows of the converter depend on more than the pixels that changed, so all of a changed row is drawn again.
            if (!framebufferExpand(entry, width, height, scale, top, bottom)) {
                entry->repaint = YES;
                pthread_mutex_unlock(&gFramebufferLock);
                [pixels release];
                [screenWindow release];
                [own release];
                [pool release];
                return NO;
            }
            [pixels release];
            pixels = [entry->expanded retain];
            shownWidth = width * scale.across;
            shownHeight = height * scale.down;
            shownScale = 1;
            changed = CGRectMake(0, top * scale.down, shownWidth, (bottom - top) * scale.down);
        }
        pthread_mutex_unlock(&gFramebufferLock);
        if (own != nil) {
            [own orderWindow: kCGSOrderOut relativeTo: nil];
            [own release];
        }
        if (pixels != nil && [screenWindow drawPixels: [pixels bytes]
                                                width: shownWidth
                                               height: shownHeight
                                                scale: shownScale
                                              changed: changed] != kCGErrorSuccess) {
            // Not drawn: the next pass gives the window all of it
            pthread_mutex_lock(&gFramebufferLock);
            entry = framebufferEntry(display, NO);
            if (entry != NULL)
                entry->repaint = YES;
            pthread_mutex_unlock(&gFramebufferLock);
        }
        [pixels release];
        [screenWindow release];
        [pool release];
        return pixels != nil;
    }
    CGSWindow *window = entry->window;
    // A 1-bit block that nothing was drawn in is a white screen, which is shown (a program that sets the 1-bit screen expects the
    // white screen of the Macs of that time) unless the program asked for the desktop to be left alone (it has its windows in the window
    // system: _CGDisplaySetBlankFramebufferShown); a block of another depth with nothing drawn in it leaves the desktop as it is.
    BOOL changed = bottom > top || (window == nil && depth == 1 && gBlankFramebufferShown);
    if (!changed && !(window != nil && entry->windowCaptured != captured)) {
        pthread_mutex_unlock(&gFramebufferLock);
        [pool release];
        return NO;
    }
    if (window != nil && entry->windowCaptured != captured) {
        // The display was captured, or released: the window of the other kind shows the block.
        [window orderWindow: kCGSOrderOut relativeTo: nil];
        [window release];
        entry->window = window = nil;
        entry->windowShown = NO;
        top = 0; bottom = height; left = 0; right = width;
        memset(shadow, 0, entry->shadowLength);
        entry->repaint = YES;
    }
    NSMutableData *owner = [entry->backing retain];
    if (window == nil) {
        window = framebufferMakeWindow(display, captured);
        if (window != nil) {
            entry->window = [window retain];
            entry->windowCaptured = captured;
            // A new window shows the whole block, which includes what was drawn before it existed.
            top = 0; bottom = height; left = 0; right = width;
            for (unsigned y = 0; y < height; y++)
                framebufferConvertRow(memory + (size_t) y * rowBytes, backing + (size_t) y * width * 4, 0, width, depth, entry->palette);
        }
    }
    pthread_mutex_unlock(&gFramebufferLock);
    if (window != nil) {
        if (!entry->windowShown) {
            [window orderWindow: kCGSOrderIn relativeTo: nil];
            entry->windowShown = YES;
        }
        [window presentBackingBytes: [owner bytes]
                              width: width
                             height: height
                        bytesPerRow: (size_t) width * 4
                             damage: CGRectMake(left, top, right - left, bottom - top)
                             opaque: YES
                              owner: owner];
    }
    [owner release];
    [pool release];
    return YES;
}

static void presentFramebuffer(CFRunLoopTimerRef timer, void *info) {
    CGDirectDisplayID display = (CGDirectDisplayID) (uintptr_t) info;
    BOOL found = presentFramebufferPass(display);
    presenterAdapt(display, found);
}

void *CGDisplayAddressForPosition(CGDirectDisplayID display, CGDisplayCoord x, CGDisplayCoord y) {
    DRAIN_AUTORELEASED_ON_RETURN;
    NSDictionary *mode = legacyCurrentMode(display);
    unsigned width = [[mode objectForKey: @"kCGDisplayPixelsWide"] unsignedIntValue];
    unsigned height = [[mode objectForKey: @"kCGDisplayPixelsHigh"] unsignedIntValue];
    if (x < 0 || y < 0 || (unsigned) x >= width || (unsigned) y >= height)
        return NULL;
    char *base = CGDisplayBaseAddress(display);
    if (base == NULL)
        return NULL;
    size_t bitsPerPixel = [[mode objectForKey: (NSString *) kCGDisplayBitsPerPixel] unsignedLongValue];
    // at 1 bit the address is that of the byte that holds the pixel
    return base + (size_t) y * CGDisplayBytesPerRow(display) + (size_t) x * bitsPerPixel / 8;
}

// There is no vertical retrace to observe: the position is always 0, as for
// a display without a scanning beam.
uint32_t CGDisplayBeamPosition(CGDirectDisplayID display) {
    return 0;
}

// Only displays with an indexed (8-bit) pixel format have a palette to set. The modes here are all direct color, except for
// the program that chose 8 bits for the framebuffer it draws into (see CGDisplayBaseAddress), where the palette is that of
// the framebuffer.
boolean_t CGDisplayCanSetPalette(CGDirectDisplayID display) {
    return framebufferDepthOverride(display) == 8 ? TRUE : FALSE;
}

CGError CGDisplaySetPalette(CGDirectDisplayID display, const CGDirectPaletteRef palette) {
    if (framebufferDepthOverride(display) != 8)
        return kCGErrorNoneAvailable;
    if (palette == NULL)
        return kCGErrorIllegalArgument;
    uint32_t colors[256];
    CGTableCount count = CGPaletteGetNumberOfSamples(palette);
    if (count > 256)
        count = 256;
    for (CGTableCount i = 0; i < count; i++) {
        CGDeviceColor c = CGPaletteGetColorAtIndex(palette, i);
        colors[i] = ((uint32_t) (c.red * 255.0f + 0.5f) << 16) | ((uint32_t) (c.green * 255.0f + 0.5f) << 8) |
                    (uint32_t) (c.blue * 255.0f + 0.5f);
    }
    return _CGSDisplaySetFramebufferPalette(display, colors, (uint32_t) count);
}

size_t CGDisplayModeGetPixelWidth(CGDisplayModeRef mode) {
    NSDictionary *dict = (NSDictionary *) mode;
    NSNumber *pixelWidth = [dict valueForKey: @"PixelWidth"];
    if (pixelWidth)
        return [pixelWidth unsignedIntValue];
    return CGDisplayModeGetWidth(mode);
}

size_t CGDisplayModeGetPixelHeight(CGDisplayModeRef mode) {
    NSDictionary *dict = (NSDictionary *) mode;
    NSNumber *pixelHeight = [dict valueForKey: @"PixelHeight"];
    if (pixelHeight)
        return [pixelHeight unsignedIntValue];
    return CGDisplayModeGetHeight(mode);
}

uint32_t CGDisplayModeGetIOFlags(CGDisplayModeRef mode) {
    NSDictionary *dict = (NSDictionary *) mode;
    NSNumber *flags = [dict valueForKey: @"IOFlags"];
    return [flags ? flags : modeIOFlags(NO) unsignedIntValue];
}

boolean_t CGDisplayModeIsUsableForDesktopGUI(CGDisplayModeRef mode) {
    NSDictionary *dict = (NSDictionary *) mode;
    NSNumber *usable = [dict valueForKey: @"UsableForDesktopGUI"];
    if (usable)
        return [usable boolValue];
    return TRUE;
}

// BuiltinDisplay (org.darlinghq.platform): whether the main display is reported as the built-in
// panel. X11 has no reliable notion of a built-in display, so by default none is, as on a Mac
// laptop running closed with external displays. Read once per process.
static bool gMainDisplayIsBuiltin = false;

static void readMainDisplayIsBuiltin(void) {
    CFPropertyListRef value = CFPreferencesCopyValue(
        CFSTR("BuiltinDisplay"), CFSTR("org.darlinghq.platform"),
        kCFPreferencesAnyUser, kCFPreferencesCurrentHost);
    if (!value)
        return;
    if (CFGetTypeID(value) == CFBooleanGetTypeID()) {
        gMainDisplayIsBuiltin = CFBooleanGetValue((CFBooleanRef) value);
    } else if (CFGetTypeID(value) == CFNumberGetTypeID()) {
        int number = 0;
        gMainDisplayIsBuiltin = CFNumberGetValue((CFNumberRef) value, kCFNumberIntType,
                                                 &number) &&
                                number != 0;
    }
    CFRelease(value);
}

static bool mainDisplayIsBuiltin(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;

    pthread_once(&once, readMainDisplayIsBuiltin);
    return gMainDisplayIsBuiltin;
}

// The display backends report no display power state, and a display
// they list stays drawable, so no display is ever reported asleep.
boolean_t CGDisplayIsAsleep(CGDirectDisplayID display) {
    return false;
}

boolean_t CGDisplayIsBuiltin(CGDirectDisplayID display) {
    // A Mac has at most one built-in display.
    return display != kCGNullDirectDisplay && display == CGMainDisplayID() &&
           mainDisplayIsBuiltin();
}

double CGDisplayRotation(CGDirectDisplayID display) {
    // The backends present every display unrotated.
    return 0.0;
}

// QUIRK: an ID that names no display has the sRGB colour space. Black-box observation of macOS 15.8.3 (arm64 and
// x86_64, tier 2). No colour description of a display is used here, so every display has that space; unlike a
// device space it has ICC data, from which ColorSync makes the profile of the display.
// Test: tests/coregraphics-display-color-space.c
CGColorSpaceRef CGDisplayCopyColorSpace(CGDirectDisplayID display) {
    return CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
}

// The screen under `rect` as the window system gives it, NULL where it does not: a ScreenCast portal is then asked.
CGImageRef CGSCopyFilteredScreenImage(CGRect rect, bool showsCursor, CFDictionaryRef filter, bool again) {
    CGSConnection *connection = _CGSConnectionForID(CGSMainConnectionID());
    return [connection newImageOfScreenRect: rect showsCursor: showsCursor filter: (NSDictionary *) filter
        again: again];
}

CGImageRef CGSCopyScreenImage(CGRect rect, bool showsCursor) {
    return CGSCopyFilteredScreenImage(rect, showsCursor, NULL, false);
}

#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
// `rect` in the desktop's global space, in which a ScreenCast portal tells where its streams are.
__attribute__((visibility("hidden"))) CGRect CGSDesktopRect(CGRect rect) {
    CGPoint origin = [[windowSystemScreens(NULL) firstObject] desktopOrigin];
    return CGRectOffset(rect, origin.x, origin.y);
}

// `rect` of a display with these bounds, both in points, in the pixels of a captured frame of that display.
__attribute__((visibility("hidden"))) CGRect CGSCaptureFrameRect(const struct darling_screen_capture_frame *frame,
        CGRect rect, CGRect bounds) {
    CGFloat x = frame->width / bounds.size.width, y = frame->height / bounds.size.height;
    CGFloat left = floor((rect.origin.x - bounds.origin.x) * x), top = floor((rect.origin.y - bounds.origin.y) * y);
    CGFloat right = MIN(ceil((CGRectGetMaxX(rect) - bounds.origin.x) * x), frame->width);
    CGFloat bottom = MIN(ceil((CGRectGetMaxY(rect) - bounds.origin.y) * y), frame->height);
    return CGRectMake(left, top, right - left, bottom - top);
}

static bool nearSize(CGSize a, CGSize b) {
    return fabs(a.width - b.width) <= 1 && fabs(a.height - b.height) <= 1; // fractional scales are rounded
}

static bool nearPoint(CGPoint a, CGPoint b) {
    return fabs(a.x - b.x) <= 1 && fabs(a.y - b.y) <= 1;
}

static CGRect wholeDesktop(void) {
    CGDisplayGeometryRect desktop = desktopBounds(windowSystemScreens(NULL));
    return CGRectMake(desktop.x, desktop.y, desktop.width, desktop.height);
}

// The user can share the whole desktop instead of the display with these bounds. *shown is then the desktop's rectangle, of
// which the display is a part, else CGRectNull. False when it is not certain what the picture shows. A portal need not tell a
// position. It should tell the size in points, but there are some that tell it in pixels, with 0, 0 as the position of
// everything. So a stream with the size of another display is never taken for the desktop, and a part of the desktop is not used.
__attribute__((visibility("hidden"))) bool CGSCaptureShownRect(struct darling_screen_capture_stream *stream, CGRect bounds,
        CGRect *shown) {
    NSArray<CGSScreen *> *screens = windowSystemScreens(NULL);
    int32_t x, y;
    uint32_t width, height;
    bool placed = darling_screen_capture_place(stream, &x, &y, &width, &height) != 0;
    *shown = CGRectNull;
    if ([screens count] <= 1)
        return true;

    CGPoint origin = [[screens firstObject] desktopOrigin];
    CGRect told = CGRectMake(x - origin.x, y - origin.y, width, height), desktop = wholeDesktop();
    bool same = false, other = false;
    for (CGSScreen *screen in screens) {
        CGRect rect = [screen bounds];
        NSDictionary *mode = [screen currentModeDictionary];
        CGFloat wide = [[mode objectForKey: @"PixelWidth"] doubleValue], high = [[mode objectForKey: @"PixelHeight"] doubleValue];
        bool points = nearSize(told.size, rect.size);
        bool pixels = nearSize(told.size, CGSizeMake(wide, high)) || nearSize(told.size, CGSizeMake(high, wide));
        if (CGRectEqualToRect(rect, bounds) && (placed ? nearPoint(told.origin, rect.origin) && (points || pixels) : points))
            same = true;
        else if (points || pixels)
            other = true;
    }
    bool whole = nearSize(told.size, desktop.size) && (!placed || nearPoint(told.origin, desktop.origin));
    if (same)
        return !whole || CGRectEqualToRect(desktop, bounds);
    if (!whole || other)
        return false;
    *shown = desktop;
    return true;
}

// Whether a frame is a picture of the desktop with the bounds `shown`: not when the displays have changed since then.
__attribute__((visibility("hidden"))) bool CGSCaptureFrameFits(const struct darling_screen_capture_frame *frame, CGRect shown) {
    CGFloat x = frame->width / shown.size.width, y = frame->height / shown.size.height;
    return CGRectEqualToRect(shown, wholeDesktop()) && fabs(x - y) * MIN(shown.size.width, shown.size.height) <= 1 + 2 * MAX(x, y);
}

// One captured frame, converted into the caller's pixels by the stream's frame callback.
typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t cond;
    uint8_t *pixels;
    size_t width, height, bytesPerRow;
    CGRect captureRect, bounds, shown;
    int done, converted;
} CGDisplayImageGrab;

static void CGDisplayImageGrabFrame(const struct darling_screen_capture_frame *frame, void *userData) {
    CGDisplayImageGrab *grab = userData;

    pthread_mutex_lock(&grab->lock);
    if (!grab->done) {
        bool whole = !CGRectIsNull(grab->shown);
        CGRect source = CGSCaptureFrameRect(frame, grab->captureRect, whole ? grab->shown : grab->bounds);
        grab->converted = (!whole || CGSCaptureFrameFits(frame, grab->shown)) &&
            darling_screen_capture_convert_bgra_rect(frame, grab->pixels, (uint32_t) grab->bytesPerRow,
            (uint32_t) grab->width, (uint32_t) grab->height,
            (int32_t) source.origin.x, (int32_t) source.origin.y,
            (uint32_t) source.size.width, (uint32_t) source.size.height,
            0, 0, (uint32_t) grab->width, (uint32_t) grab->height) == 0;
        grab->done = 1;
        pthread_cond_signal(&grab->cond);
    }
    pthread_mutex_unlock(&grab->lock);
}
#endif

// The part of `rect` that is on the display, NULL when the display cannot be read.
__attribute__((visibility("hidden"))) CGImageRef CGSCopyDisplayImage(CGDirectDisplayID display, CGRect rect, bool showsCursor) {
    CGRect bounds = CGDisplayBounds(display);
    CGRect captureRect = CGRectIntersection(rect, bounds);
    if (CGRectIsNull(captureRect) || CGRectIsEmpty(captureRect))
        return NULL;
    CGImageRef screen = CGSCopyScreenImage(captureRect, false);
    if (screen != NULL)
        return screen;
#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
    struct darling_screen_capture_stream *stream = NULL;
    CGDisplayImageGrab grab;
    CGColorSpaceRef space = NULL;
    CGContextRef context = NULL;
    CGImageRef image = NULL;
    int result;

    memset(&grab, 0, sizeof(grab));
    grab.width = (size_t) captureRect.size.width;
    grab.height = (size_t) captureRect.size.height;
    grab.bytesPerRow = grab.width * 4;
    grab.captureRect = captureRect;
    grab.bounds = bounds;
    grab.pixels = calloc(1, grab.bytesPerRow * grab.height);
    if (grab.pixels == NULL)
        return NULL;
    pthread_mutex_init(&grab.lock, NULL);
    pthread_cond_init(&grab.cond, NULL);

    {
        struct darling_screen_capture_callbacks callbacks;
        CGRect desktop = CGSDesktopRect(bounds);
        uint32_t displays = 0;
        CGGetOnlineDisplayList(0, NULL, &displays);
        memset(&callbacks, 0, sizeof(callbacks));
        callbacks.frame = CGDisplayImageGrabFrame;
        // Where the portal tells where its streams are and none is this display's, there is no picture of it.
        result = darling_screen_capture_open_display((int32_t) desktop.origin.x, (int32_t) desktop.origin.y,
            (uint32_t) desktop.size.width, (uint32_t) desktop.size.height, displays <= 1, showsCursor,
            darling_screen_capture_supports_hdr() ? 1 : 0, &callbacks, &grab, &stream);
    }
    if (result == 0 && stream != NULL) {
        if (CGSCaptureShownRect(stream, bounds, &grab.shown) && darling_screen_capture_start(stream, 1) == 0 &&
            darling_screen_capture_wait(stream, 5000) == 0) {
            // The stream is streaming before its first frame arrives; give the compositor a few seconds.
            struct timespec deadline;
            clock_gettime(CLOCK_REALTIME, &deadline);
            deadline.tv_sec += 3;
            pthread_mutex_lock(&grab.lock);
            while (!grab.done && pthread_cond_timedwait(&grab.cond, &grab.lock, &deadline) == 0)
                ;
            pthread_mutex_unlock(&grab.lock);
        }
        // Stopping the stream waits for a running frame callback, so grab is not touched afterwards.
        darling_screen_capture_start(stream, 0);
        darling_screen_capture_close(stream);
    }

    if (grab.done && grab.converted) {
        space = CGColorSpaceCreateDeviceRGB();
        context = CGBitmapContextCreate(grab.pixels, grab.width, grab.height, 8, grab.bytesPerRow, space,
            kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
        if (context != NULL)
            image = CGBitmapContextCreateImage(context);
    }
    if (context != NULL) CGContextRelease(context);
    if (space != NULL) CGColorSpaceRelease(space);
    free(grab.pixels);
    pthread_cond_destroy(&grab.cond);
    pthread_mutex_destroy(&grab.lock);
    return image;
#else
    return NULL;
#endif
}

CGImageRef CGDisplayCreateImageForRect(CGDirectDisplayID display, CGRect rect) {
    return CGSCopyDisplayImage(display, rect, true);
}

CGImageRef CGDisplayCreateImage(CGDirectDisplayID displayID) {
    return CGDisplayCreateImageForRect(displayID, CGDisplayBounds(displayID));
}

boolean_t CGCursorIsDrawnInFramebuffer(void) {
    // The pointer is part of the display contents.
    return true;
}

bool CGDisplayUsesForceToGray(void) {
    // Displays are never forced to grayscale.
    return false;
}

// Darling keeps no screen recording permission of its own, so these functions answer whether the screen
// can be captured: the backend reads it itself, or the capture backend is built in and the host has not
// refused. A window of the process itself is captured without asking them, as on macOS.
// Test: tests/coregraphics-screen-capture-access.m

static bool backendReadsScreen(CGSConnection *connection) {
    return [connection canReadScreen];
}

#if defined(HAVE_PIPEWIRE) && HAVE_PIPEWIRE
// What the host said when asked for a capture session: 0 (also until it has answered) or a negative errno.
static int captureRequestResult;

bool CGPreflightScreenCaptureAccess(void) {
    if (backendReadsScreen(_CGSConnectionForID(CGSMainConnectionID())))
        return true;
    return __atomic_load_n(&captureRequestResult, __ATOMIC_ACQUIRE) == 0;
}

// Like macOS, returns without waiting for the user's answer to the host's dialog.
bool CGRequestScreenCaptureAccess(void) {
    static dispatch_once_t once;
    if (!backendReadsScreen(_CGSConnectionForID(CGSMainConnectionID()))) {
        dispatch_once(&once, ^{
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                __atomic_store_n(&captureRequestResult, darling_screen_capture_request_access(), __ATOMIC_RELEASE);
            });
        });
    }
    return CGPreflightScreenCaptureAccess();
}
#else
bool CGPreflightScreenCaptureAccess(void) {
    CGSConnection *connection = _CGSConnectionForID(CGSMainConnectionID());
    if (backendReadsScreen(connection))
        return true;
    // No block here: the PowerPC slice is compiled without them.
    static int said;
    if (connection != nil && !__atomic_exchange_n(&said, 1, __ATOMIC_RELAXED))
        NSLog(@"Screen capture is off on this window system: build Darling with -DENABLE_PIPEWIRE_CAPTURE=ON to turn it on.");
    return false;
}

bool CGRequestScreenCaptureAccess(void) {
    return CGPreflightScreenCaptureAccess();
}
#endif

id CGDirectDisplayCopyCurrentMetalDevice(CGDirectDisplayID displayID) {
    if (!screenForDisplayID(activeScreens(NULL), displayID))
        return nil;

    // Every display is driven by the system default Metal device. CoreGraphics
    // does not link Metal, so look it up at run time.
    typedef id (*CreateDeviceFunction)(void);
    CreateDeviceFunction create = (CreateDeviceFunction) dlsym(
        RTLD_DEFAULT, "MTLCreateSystemDefaultDevice");
    if (!create) {
        void *metal = dlopen("/System/Library/Frameworks/Metal.framework/Metal",
                             RTLD_LAZY | RTLD_GLOBAL);
        if (metal)
            create = (CreateDeviceFunction) dlsym(
                metal, "MTLCreateSystemDefaultDevice");
    }
    return create ? create() : nil;
}

// Window server display calls that Xcode imports. Their arguments follow what macOS 26.1 did when called with them
// (probe X81); the mode number is the index in the display's mode list, as macOS numbers its modes from 0.

// Probe X81: the current mode number, with a zero result. GUESS: a display that does not exist gives
// kCGErrorIllegalArgument (macOS was not asked).
// The numbering is the backend's, without the 16-bit entries CGDisplayAvailableModes adds for old SDKs.
CGError CGSGetCurrentDisplayMode(CGDirectDisplayID display, int *mode) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), display);

    if (screen == nil || mode == NULL)
        return kCGErrorIllegalArgument;
    NSInteger current = [screen currentMode];
    if (current < 0)
        return kCGErrorIllegalArgument;
    *mode = (int) current;
    return kCGErrorSuccess;
}

// Count of backend display modes for `display`, matching the 0..count-1 index range
// accepted by CGSGetCurrentDisplayMode and CGSGetDisplayModeDescriptionOfLength.
// GUESS: an unknown display returns kCGErrorIllegalArgument (matching CGSGetCurrentDisplayMode).
// Test: tests/coregraphics-cgs-display-modes-count.c
CGError CGSGetNumberOfDisplayModes(CGDirectDisplayID display, int *count) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), display);

    if (screen == nil || count == NULL)
        return kCGErrorIllegalArgument;
    NSArray *modes = [screen modes];
    NSUInteger n = [modes count];
    *count = (n > (NSUInteger) INT_MAX) ? INT_MAX : (int) n;
    return kCGErrorSuccess;
}

// Probe X81: the same rectangle as CGDisplayBounds with a zero result, and a zero rectangle with a zero result for
// a display that does not exist.
CGError CGSGetDisplayBounds(CGDirectDisplayID display, CGRect *bounds) {
    if (bounds == NULL)
        return kCGErrorIllegalArgument;
    *bounds = CGDisplayBounds(display);
    return kCGErrorSuccess;
}

// A record that starts with the mode number, 15, the width and the height; then 4, the row size at 4 bytes a pixel, 32,
// 8, 3, the refresh rate in Hz, and the pixel encoding string "--------RRRRRRRRGGGGGGGGBBBBBBBB" at byte 48. This is what
// macOS 10.14.4 and macOS 26.7.3 answered for a display with 8 bits per colour channel, which is what Darling's displays
// have; macOS 26.1 (probe X81) answered a different record, with 1, 8 bytes a pixel and a 10-bit encoding, for a display
// with 10 bits per channel. Bytes 40 and 44 differ per mode: on a built-in Retina display, macOS 26.1 answered 162 and
// 156 for the 960x600 mode, 303 and 303 for the 1800x1169 mode. INFERRED: they are the horizontal and vertical resolution
// in pixels per inch, rounded up, as at two pixels per point all four then fit one panel, about 302 x 196 mm. The float at
// byte 208, the last of the 212 bytes Preview asks for, was 1 on macOS 26.7.3 on a display at 73 pixels per inch.
// INFERRED: it is the pixels per point of the mode. Bytes 96..207 are not known and left untouched. A mode
// number the display does not have gives kCGErrorIllegalArgument for a negative number (macOS 10.14.4 and 26.7.3 answered
// 1001); GUESS: the same for one past the last mode.
// Lists the backend's modes only, at 32 bits a pixel (see CGSGetCurrentDisplayMode).
CGError CGSGetDisplayModeDescriptionOfLength(CGDirectDisplayID display, int modeNumber, void *buffer, int length) {
    DRAIN_AUTORELEASED_ON_RETURN;
    CGSScreen *screen = screenForDisplayID(activeScreens(NULL), display);
    NSArray *modes = [screen modes];

    if (buffer == NULL || modeNumber < 0 || (NSUInteger) modeNumber >= [modes count])
        return kCGErrorIllegalArgument;
    NSDictionary *mode = [modes objectAtIndex: modeNumber];
    uint32_t width = [[mode valueForKey: @"Width"] unsignedIntValue];
    uint32_t height = [[mode valueForKey: @"Height"] unsignedIntValue];
    uint32_t record[24] = { 0 };
    record[0] = (uint32_t) modeNumber;
    record[1] = 15;
    record[2] = width;
    record[3] = height;
    record[4] = 4;
    record[5] = width * 4;
    record[6] = 32;
    record[7] = 8;
    record[8] = 3;
    record[9] = (uint32_t) [[mode valueForKey: @"RefreshRate"] doubleValue];
    uint32_t pixelWidth = [[mode valueForKey: @"PixelWidth"] ?: [mode valueForKey: @"Width"] unsignedIntValue];
    uint32_t pixelHeight = [[mode valueForKey: @"PixelHeight"] ?: [mode valueForKey: @"Height"] unsignedIntValue];
    CGSize size = CGDisplayScreenSize(display);
    // Without an EDID the size is estimated from the bounds, which are turned with the display; the modes' pixels are not
    NSDictionary *current = [screen currentModeDictionary];
    double wider = [[current valueForKey: @"PixelWidth"] doubleValue] - [[current valueForKey: @"PixelHeight"] doubleValue];
    if (wider * (size.width - size.height) < 0)
        size = CGSizeMake(size.height, size.width);
    // Never 0, in case a caller divides by it. The small term keeps an exact 72 from being rounded up to 73
    record[10] = size.width > 0 ? (uint32_t) ceil(pixelWidth * 25.4 / size.width - 1e-6) : 72;
    record[11] = size.height > 0 ? (uint32_t) ceil(pixelHeight * 25.4 / size.height - 1e-6) : 72;
    memcpy((char *) record + 48, "--------RRRRRRRRGGGGGGGGBBBBBBBB", 32);
    memcpy(buffer, record, length < (int) sizeof(record) ? (size_t) (length > 0 ? length : 0) : sizeof(record));
    if (length >= 212) {
        float scale = width > 0 ? (float) pixelWidth / width : 1;
        memcpy((char *) buffer + 208, &scale, sizeof(scale));
    }
    return kCGErrorSuccess;
}
