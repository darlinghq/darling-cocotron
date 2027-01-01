/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import <CoreGraphics/CGWindowPrivate.h>
#import <Onyx2D/O2Exceptions.h>
#include <pthread.h>
#include <stdlib.h>

const CFStringRef kCGWindowAlpha = CFSTR("kCGWindowAlpha");
const CFStringRef kCGWindowBounds = CFSTR("kCGWindowBounds");
const CFStringRef kCGWindowLayer = CFSTR("kCGWindowLayer");
const CFStringRef kCGWindowOwnerName = CFSTR("kCGWindowOwnerName");
const CFStringRef kCGWindowOwnerPID = CFSTR("kCGWindowOwnerPID");
const CFStringRef kCGWindowNumber = CFSTR("kCGWindowNumber");
const CFStringRef kCGWindowName = CFSTR("kCGWindowName");
const CFStringRef kCGWindowIsOnscreen = CFSTR("kCGWindowIsOnscreen");
const CFStringRef kCGWindowStoreType = CFSTR("kCGWindowStoreType");
const CFStringRef kCGWindowSharingState = CFSTR("kCGWindowSharingState");
const CFStringRef kCGWindowMemoryUsage = CFSTR("kCGWindowMemoryUsage");

@implementation CGWindow

- (CGFloat) backingScaleFactor { return 0; }

- (void) setDelegate: delegate {
    O2InvalidAbstractInvocation();
}

- delegate {
    O2InvalidAbstractInvocation();
    return nil;
}

- (void) invalidate {
    O2InvalidAbstractInvocation();
}

- (void) syncDelegateProperties {
    O2InvalidAbstractInvocation();
}

//-(O2Context *)cgContext {
//  O2InvalidAbstractInvocation();
//   return nil;
//}

- (NSUInteger) styleMask {
    O2InvalidAbstractInvocation();
    return 0;
}

- (CGLContextObj) cglContext {
    O2InvalidAbstractInvocation();
    return nil;
}

- (void) setLevel: (int) value {
    O2InvalidAbstractInvocation();
}

- (void) setStyleMask: (NSUInteger) mask {
    O2InvalidAbstractInvocation();
}

- (void) setTitle: (NSString *) title {
    O2InvalidAbstractInvocation();
}

- (void) setFrame: (CGRect) frame {
    O2InvalidAbstractInvocation();
}

- (CGRect) frame {
    return CGRectNull;
}

- (void) setOpaque: (BOOL) value {
    O2InvalidAbstractInvocation();
}

- (void) setAlphaValue: (CGFloat) value {
    O2InvalidAbstractInvocation();
}

- (void) setHasShadow: (BOOL) value {
    O2InvalidAbstractInvocation();
}

- (void) sheetOrderFrontFromFrame: (NSRect) frame
                      aboveWindow: (CGWindow *) aboveWindow
{
    O2InvalidAbstractInvocation();
}

- (void) sheetOrderOutToFrame: (NSRect) frame {
    O2InvalidAbstractInvocation();
}

- (void) showWindowForAppActivation: (NSRect) frame {
    O2InvalidAbstractInvocation();
}

- (void) hideWindowForAppDeactivation: (NSRect) frame {
    O2InvalidAbstractInvocation();
}

- (void) showWindowWithoutActivation {
    O2InvalidAbstractInvocation();
}

- (void) hideWindow {
    O2InvalidAbstractInvocation();
}

// Window numbers. On macOS they are small positive integers, and applications
// pass them around as 32-bit CGWindowID/CGSWindowID values (for example to
// window server calls). The number used to be the CGWindow's address, which
// doesn't survive truncation to 32 bits on 64-bit systems, so each window gets a
// small number on first use, and a registry maps numbers back to live windows.
// Numbers are never reused within a process.
static pthread_mutex_t windowNumberLock = PTHREAD_MUTEX_INITIALIZER;
static CFMutableDictionaryRef windowsByNumber; // number -> CGWindow (not retained)
static CFMutableDictionaryRef numbersByWindow; // CGWindow -> number
static NSInteger nextWindowNumber = 1;

+ windowWithWindowNumber: (NSInteger) windowNumber {
    CGWindow *result = nil;

    pthread_mutex_lock(&windowNumberLock);
    if (windowsByNumber != NULL && windowNumber > 0)
        result = (CGWindow *) CFDictionaryGetValue(windowsByNumber,
                                                   (void *) windowNumber);
    pthread_mutex_unlock(&windowNumberLock);

    return result;
}

+ (NSInteger) windowNumberForPlatformWindowID: (unsigned long) platformWindowID {
    NSInteger result = 0;

    if (platformWindowID == 0)
        return 0;

    pthread_mutex_lock(&windowNumberLock);
    if (windowsByNumber != NULL) {
        CFIndex count = CFDictionaryGetCount(windowsByNumber);
        const void **numbers = malloc(count * sizeof(void *));
        const void **windows = malloc(count * sizeof(void *));

        if (numbers != NULL && windows != NULL) {
            CFDictionaryGetKeysAndValues(windowsByNumber, numbers, windows);
            for (CFIndex i = 0; i < count; i++) {
                if ([(CGWindow *) windows[i] platformWindowID] ==
                    platformWindowID) {
                    result = (NSInteger) numbers[i];
                    break;
                }
            }
        }
        free(numbers);
        free(windows);
    }
    pthread_mutex_unlock(&windowNumberLock);

    return result;
}

- (unsigned long) platformWindowID {
    return 0;
}

- (NSInteger) _assignedWindowNumber {
    return 0;
}

- (NSInteger) windowNumber {
    NSInteger number;

    pthread_mutex_lock(&windowNumberLock);
    if (windowsByNumber == NULL) {
        windowsByNumber = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
        numbersByWindow = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    }
    number = (NSInteger) CFDictionaryGetValue(numbersByWindow, self);
    if (number == 0) {
        number = [self _assignedWindowNumber];
        if (number <= 0)
            number = nextWindowNumber++;
        CFDictionarySetValue(numbersByWindow, self, (void *) number);
        CFDictionarySetValue(windowsByNumber, (void *) number, self);
    }
    pthread_mutex_unlock(&windowNumberLock);

    return number;
}

- (void) setTitlebarKind: (int) kind {
}

- (void) setDarkFrame: (BOOL) dark {
}

- (BOOL) moveByWindowSystem {
    return NO;
}

- (NSString *) ensureSessionToplevelName {
    return nil;
}

- (void) setSessionToplevelName: (NSString *) name restoring: (BOOL) restoring {
    (void) name;
    (void) restoring;
}

- (void) dealloc {
    pthread_mutex_lock(&windowNumberLock);
    if (numbersByWindow != NULL) {
        NSInteger number =
                (NSInteger) CFDictionaryGetValue(numbersByWindow, self);
        if (number != 0) {
            CFDictionaryRemoveValue(numbersByWindow, self);
            CFDictionaryRemoveValue(windowsByNumber, (void *) number);
        }
    }
    pthread_mutex_unlock(&windowNumberLock);

    [super dealloc];
}

- (void) placeAboveWindow: (NSInteger) other {
    O2InvalidAbstractInvocation();
}

- (void) placeBelowWindow: (NSInteger) other {
    O2InvalidAbstractInvocation();
}

- (void) makeKey {
    O2InvalidAbstractInvocation();
}

- (void) makeMain {
    O2InvalidAbstractInvocation();
}

- (void) captureEvents {
    O2InvalidAbstractInvocation();
}

- (void) miniaturize {
    O2InvalidAbstractInvocation();
}

- (void) deminiaturize {
    O2InvalidAbstractInvocation();
}

- (BOOL) isMiniaturized {
    O2InvalidAbstractInvocation();
    return NO;
}

- (BOOL) isOccluded {
    return NO;
}

- (void) disableFlushWindow {
}

- (void) enableFlushWindow {
}

- (void) flushBuffer {
    O2InvalidAbstractInvocation();
}

- (void) dirtyRect: (CGRect) rect {
    // Default does nothing - that can be used for optimized redraws
}

- (NSPoint) mouseLocationOutsideOfEventStream {
    O2InvalidAbstractInvocation();
    return NSZeroPoint;
}

- (void) sendEvent: (CGEvent *) event {
    O2InvalidAbstractInvocation();
}

- (void) addEntriesToDeviceDictionary: (NSDictionary *) entries {
    O2InvalidAbstractInvocation();
}

- (void) flashWindow {
    O2InvalidAbstractInvocation();
}

- (void) addCGLContext: (CGLContextObj) cglContext {
}

- (void) removeCGLContext: (CGLContextObj) cglContext {
}

- (void) flushCGLContext: (CGLContextObj) cglContext {
}

- (CGSubWindow *) createSubWindowWithFrame: (CGRect) frame {
    O2InvalidAbstractInvocation();
    return nil;
}

- (void) orderSubWindows: (NSArray *) subwindows {
}

@end
