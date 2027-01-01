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
#import <CoreGraphics/CGSConnection.h>
#import <CoreGraphics/CGSServerSPI.h>
#import <CoreGraphics/CGSWindow.h>
#import <CoreGraphics/CGWindowPrivate.h>
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>

static pthread_mutex_t mainConnectionLock = PTHREAD_MUTEX_INITIALIZER;
static CGSConnectionID mainConnectionID; // 0 until created
static BOOL mainConnectionFailureLogged;

CGSConnectionID CGSMainConnectionID(void)
{
    CGSConnectionID result;

    // GUESS: created on the first call, under a lock so racing first calls create one connection.
    pthread_mutex_lock(&mainConnectionLock);
    if (mainConnectionID == 0) {
        CGSConnectionID created = 0;
        CGError error = CGSNewConnection(NULL, &created);

        if (error == kCGErrorSuccess && created != 0 &&
            _CGSConnectionForID(created) != nil) {
            mainConnectionID = created;
        } else if (!mainConnectionFailureLogged && !_CGSWindowServerConnectionsDenied()) {
            // (a process that denied itself connections expects to have none)
            // GUESS: failure returns 0 and is not cached, so a later call retries.
            mainConnectionFailureLogged = YES;
            NSLog(@"CGSMainConnectionID: cannot create the default connection "
                  @"(CGSNewConnection error %d, id %u)",
                  (int) error, created);
        }
    }
    result = mainConnectionID;
    pthread_mutex_unlock(&mainConnectionLock);

    return result;
}

// Called by CGSShutdownServerConnections: the shutdown empties the connection table, so the
// cached id must not outlive it.
__attribute__((visibility("hidden")))
void _CGSResetMainConnection(void)
{
    pthread_mutex_lock(&mainConnectionLock);
    mainConnectionID = 0;
    mainConnectionFailureLogged = NO;
    pthread_mutex_unlock(&mainConnectionLock);
}

CGError CGSSetWindowAlpha(CGSConnectionID connection, CGSWindowID windowID,
                          float alpha)
{
    CGS_SCOPED_POOL;
    // The identifier is a CGS window of the connection, or the window number AppKit reports for one of
    // its windows.
    CGSWindow *window = [_CGSConnectionForID(connection) copyWindowForId: windowID];
    CGWindow *appWindow = [CGWindow windowWithWindowNumber: windowID];

    // GUESS: clamp to the NSWindow.alphaValue range (NaN becomes 0).
    CGFloat clamped = fmin(fmax(alpha, 0.0), 1.0);
    CGError error = kCGErrorSuccess;

    // AppKit's window keeps its own record of the alpha, so it is told of it. A number AppKit gave a
    // window that has no CGS window of its own does not hide a CGS window with the same id.
    if (appWindow != nil &&
        (window == nil || [appWindow _assignedWindowNumber] == (NSInteger) windowID))
        [appWindow setAlphaValue: clamped];
    else if (window != nil)
        error = [window setToplevelAlpha: clamped];
    else
        error = kCGErrorIllegalArgument; // GUESS: an unknown window is an illegal argument.

    [window release];
    return error;
}

// Window toolkits set this to blur what is behind a translucent window. Neither backend can ask the window system
// for that, so the radius is accepted for a window that exists and the window is shown without the blur.
CGError CGSSetWindowBackgroundBlurRadius(CGSConnectionID connection, CGSWindowID windowID, int radius)
{
    CGS_SCOPED_WINDOW window = [_CGSConnectionForID(connection) copyWindowForId: windowID];
    if (window == nil &&
        [CGWindow windowWithWindowNumber: windowID] == nil)
        return kCGErrorIllegalArgument;
    return kCGErrorSuccess;
}

CGError CGSSetWindowBackgroundBlurRadiusStyle(CGSConnectionID connection, CGSWindowID windowID, int radius, int style)
{
    (void)style;
    return CGSSetWindowBackgroundBlurRadius(connection, windowID, radius);
}

// SPI. GUESS: opacity-hint variant of CGSSetWindowBackgroundBlurRadius;
// delegates window-existence validation to CGSSetWindowBackgroundBlurRadius and
// ignores opacityHint since neither backend composites window-server blur. Not
// documented; exact type of opacityHint and any range validation have not been
// measured on real macOS yet.
// Test: tests/coregraphics-window-blur-opacity-hint.m.
COREGRAPHICS_EXPORT CGError CGSSetWindowBackgroundBlurRadiusWithOpacityHint(CGSConnectionID connection, CGSWindowID windowID, int radius, double opacityHint)
{
    (void) opacityHint;
    return CGSSetWindowBackgroundBlurRadius(connection, windowID, radius);
}

#pragma mark - Connection properties

static pthread_mutex_t connectionPropertiesLock = PTHREAD_MUTEX_INITIALIZER;
// connection id -> (key -> value)
static CFMutableDictionaryRef connectionProperties;

// A connection's properties may be set and read by the connection itself only.
static BOOL isOwnConnection(CGSConnectionID cid, CGSConnectionID ownerCid)
{
    return cid == ownerCid && _CGSConnectionForID(cid) != nil;
}

CGError CGSSetConnectionProperty(CGSConnectionID cid, CGSConnectionID ownerCid, CFStringRef key, CFTypeRef value)
{
    if (!isOwnConnection(cid, ownerCid) || key == NULL)
        return kCGErrorFailure;

    pthread_mutex_lock(&connectionPropertiesLock);
    if (connectionProperties == NULL)
        connectionProperties = CFDictionaryCreateMutable(NULL, 0, NULL, &kCFTypeDictionaryValueCallBacks);
    CFMutableDictionaryRef properties = (CFMutableDictionaryRef) CFDictionaryGetValue(connectionProperties, (const void *) (uintptr_t) cid);
    if (properties == NULL && value != NULL) {
        properties = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFDictionarySetValue(connectionProperties, (const void *) (uintptr_t) cid, properties);
        CFRelease(properties);
    }
    if (properties != NULL) {
        if (value != NULL)
            CFDictionarySetValue(properties, key, value);
        else
            CFDictionaryRemoveValue(properties, key);
    }
    pthread_mutex_unlock(&connectionPropertiesLock);
    return kCGErrorSuccess;
}

CGError CGSCopyConnectionProperty(CGSConnectionID cid, CGSConnectionID ownerCid, CFStringRef key, CFTypeRef *value)
{
    if (!isOwnConnection(cid, ownerCid) || key == NULL || value == NULL)
        return kCGErrorFailure;

    pthread_mutex_lock(&connectionPropertiesLock);
    CFDictionaryRef properties = connectionProperties != NULL
        ? (CFDictionaryRef) CFDictionaryGetValue(connectionProperties, (const void *) (uintptr_t) cid) : NULL;
    CFTypeRef found = properties != NULL ? CFDictionaryGetValue(properties, key) : NULL;
    *value = found != NULL ? CFRetain(found) : NULL;
    pthread_mutex_unlock(&connectionPropertiesLock);
    return kCGErrorSuccess;
}

#pragma mark - Connection notifications

typedef struct {
    CGSConnectionID cid;
    CGSNotifyConnectionProcPtr proc;
    uint32_t type;
    void *arg;
} ConnectionNotifyProc;

static pthread_mutex_t connectionNotifyProcsLock = PTHREAD_MUTEX_INITIALIZER;
static ConnectionNotifyProc *connectionNotifyProcs;
static int connectionNotifyProcCount;

// A proc is accepted for every type, and called for the ones CGSRequestNotificationsForWindows() has.
CGError CGSRegisterConnectionNotifyProc(CGSConnectionID cid, CGSNotifyConnectionProcPtr proc, uint32_t type, void *arg)
{
    pthread_mutex_lock(&connectionNotifyProcsLock);
    ConnectionNotifyProc *procs = realloc(connectionNotifyProcs, (connectionNotifyProcCount + 1) * sizeof(*procs));
    if (procs != NULL) {
        connectionNotifyProcs = procs;
        procs[connectionNotifyProcCount++] = (ConnectionNotifyProc) { cid, proc, type, arg };
    }
    pthread_mutex_unlock(&connectionNotifyProcsLock);
    return procs != NULL ? kCGErrorSuccess : kCGErrorCannotComplete;
}

CGError CGSRemoveConnectionNotifyProc(CGSConnectionID cid, CGSNotifyConnectionProcPtr proc, uint32_t type, void *arg)
{
    CGError result = kCGErrorIllegalArgument;

    pthread_mutex_lock(&connectionNotifyProcsLock);
    for (int i = 0; i < connectionNotifyProcCount; i++) {
        ConnectionNotifyProc *entry = &connectionNotifyProcs[i];
        if (entry->cid != cid || entry->proc != proc || entry->type != type || entry->arg != arg)
            continue;
        connectionNotifyProcCount--;
        memmove(entry, entry + 1, (connectionNotifyProcCount - i) * sizeof(*entry));
        result = kCGErrorSuccess;
        break;
    }
    pthread_mutex_unlock(&connectionNotifyProcsLock);
    return result;
}

CGError CGSRequestNotificationsForWindows(CGSConnectionID cid, const CGSWindowID *windowList, int windowCount)
{
    CGSConnection *connection = _CGSConnectionForID(cid);

    if (connection == nil)
        return kCGErrorInvalidConnection;
    if (windowCount < 0 || (windowCount > 0 && windowList == NULL))
        return kCGErrorIllegalArgument;
    return [connection watchWindows: windowList count: windowCount];
}

__attribute__((visibility("hidden")))
void _CGSPostWindowNotification(CGSConnectionID cid, uint32_t type, CGSWindowID window)
{
    // Called outside the lock: a proc may register or remove procs.
    pthread_mutex_lock(&connectionNotifyProcsLock);
    int count = 0;
    ConnectionNotifyProc *procs = malloc(connectionNotifyProcCount * sizeof(*procs) + 1);
    for (int i = 0; procs != NULL && i < connectionNotifyProcCount; i++)
        if (connectionNotifyProcs[i].cid == cid && connectionNotifyProcs[i].type == type)
            procs[count++] = connectionNotifyProcs[i];
    pthread_mutex_unlock(&connectionNotifyProcsLock);

    for (int i = 0; i < count; i++) {
        uint32_t data = window;
        procs[i].proc(type, &data, sizeof(data), procs[i].arg, cid);
    }
    free(procs);
}

// The display servers Darling draws through tell nothing of the occlusion or modification of
// windows, so enabling these notifications succeeds without effect.

// Inference (no evidence of the value for a visible process; macOS gave false to a process with
// no visible window): the process counts as visible, since occlusion is not tracked.
CGError CGSPackagesEnableConnectionOcclusionNotifications(CGSConnectionID cid, bool enable, bool *outCurrentVisibilityState)
{
    if (outCurrentVisibilityState != NULL)
        *outCurrentVisibilityState = true;
    return kCGErrorSuccess;
}

// The connection counts as idle, as macOS reported for a connection with no window changes.
CGError CGSPackagesEnableConnectionWindowModificationNotifications(CGSConnectionID cid, bool enable, bool *outConnectionIsCurrentlyIdle)
{
    if (outConnectionIsCurrentlyIdle != NULL)
        *outConnectionIsCurrentlyIdle = true;
    return kCGErrorSuccess;
}

// Measured on macOS 26 (cristim/darling Actions run 52128090670), read as bool: false for the calling program, another
// application, one with a blocked main thread (whether events reached it was not checked), and unknown processes. True was
// never seen. NULL crashed there. Stub: an application that hangs is not noticed.
bool CGSEventIsAppUnresponsive(CGSConnectionID cid, const void *processSerialNumber)
{
    // No block here: the compiler of the ppc slice has none. A race only logs twice.
    static bool logged;
    if (!logged) {
        logged = true;
        NSLog(@"STUB: CGSEventIsAppUnresponsive always answers no");
    }
    return false;
}
