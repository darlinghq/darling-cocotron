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

#import <AppKit/NSColor.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSWorkspace.h>
#import <AppKit/NSWorkspace+Private.h>
#import <AppKit/NSRunningApplication.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import "NSWorkspaceVolumeEvents.h"
#import "NSNotifyRunLoop.h"
#include <dispatch/dispatch.h>
#include <notify.h>
#include <pthread.h>
#include <sys/event.h>
#import <AppKit/NSPrivateConstants.h>

@interface NSRunningApplication (NSWorkspaceRunningApplications)
+ (NSArray<NSRunningApplication *> *) _allApplications;
@end

NSString *const NSWorkspaceApplicationKey = @"NSWorkspaceApplicationKey";

NSWorkspaceDesktopImageOptionKey const NSWorkspaceDesktopImageScalingKey =
        @"NSWorkspaceDesktopImageScalingKey";
NSWorkspaceDesktopImageOptionKey const NSWorkspaceDesktopImageAllowClippingKey =
        @"NSWorkspaceDesktopImageAllowClippingKey";
NSWorkspaceDesktopImageOptionKey const NSWorkspaceDesktopImageFillColorKey =
        @"NSWorkspaceDesktopImageFillColorKey";

NSString *const NSWorkspaceWillPowerOffNotification =
        @"NSWorkspaceWillPowerOffNotification";

NSWorkspaceFileOperationName NSWorkspaceMoveOperation = @"move";
NSWorkspaceFileOperationName NSWorkspaceCopyOperation = @"copy";
NSWorkspaceFileOperationName NSWorkspaceRecycleOperation = @"recycle";
NSWorkspaceFileOperationName NSWorkspaceDuplicateOperation = @"duplicate";

// QUIRK: The string values of the operation and file-type constants are
// undocumented. recycle/duplicate/link/compress/decompress/encrypt/decrypt/
// destroy, an empty string, NXDirectoryFileType, app, NXFilesystemFileType and
// NXShellCommandFileType were read from the exported symbols on macOS 10.14.4
// and 26.7.3 (identical on both). Tier 2 black-box evidence.
// Test: tests/appkit-early-constants.m
NSWorkspaceFileOperationName NSWorkspaceLinkOperation = @"link";
NSWorkspaceFileOperationName NSWorkspaceCompressOperation = @"compress";
NSWorkspaceFileOperationName NSWorkspaceDecompressOperation = @"decompress";
NSWorkspaceFileOperationName NSWorkspaceEncryptOperation = @"encrypt";
NSWorkspaceFileOperationName NSWorkspaceDecryptOperation = @"decrypt";
NSWorkspaceFileOperationName NSWorkspaceDestroyOperation = @"destroy";
NSString *NSPlainFileType = @"";
NSString *NSDirectoryFileType = @"NXDirectoryFileType";
NSString *NSApplicationFileType = @"app";
NSString *NSFilesystemFileType = @"NXFilesystemFileType";
NSString *NSShellCommandFileType = @"NXShellCommandFileType";

// Not declared in a public header.
APPKIT_EXPORT const NSNotificationName
        NSWorkspaceAccessibilityFocusedElementDidChangeNotification;
const NSNotificationName NSWorkspaceAccessibilityFocusedElementDidChangeNotification =
        @"NSWorkspaceAccessibilityFocusedElementDidChangeNotification";

NSString *const NSWorkspaceLaunchConfigurationAppleEvent =
        @"NSWorkspaceLaunchConfigurationAppleEvent";
NSString *const NSWorkspaceLaunchConfigurationArguments =
        @"NSWorkspaceLaunchConfigurationArguments";
NSString *const NSWorkspaceLaunchConfigurationEnvironment =
        @"NSWorkspaceLaunchConfigurationEnvironment";
NSString *const NSWorkspaceLaunchConfigurationArchitecture =
        @"NSWorkspaceLaunchConfigurationArchitecture";

NSString *const NSWorkspaceActiveSpaceDidChangeNotification =
        @"NSWorkspaceActiveSpaceDidChangeNotification";
const NSNotificationName NSWorkspaceDidDeactivateApplicationNotification =
        @"NSWorkspaceDidDeactivateApplicationNotification";
const NSNotificationName NSWorkspaceDidWakeNotification = 
        @"NSWorkspaceDidWakeNotification";
NSString *const NSWorkspaceDidLaunchApplicationNotification =
        @"NSWorkspaceDidLaunchApplicationNotification";
const NSNotificationName NSWorkspaceDidPerformFileOperationNotification =
        @"NSWorkspaceDidPerformFileOperationNotification";
NSString *const NSWorkspaceDidTerminateApplicationNotification =
        @"NSWorkspaceDidTerminateApplicationNotification";
const NSNotificationName NSWorkspaceScreensDidSleepNotification =
        @"NSWorkspaceScreensDidSleepNotification";
const NSNotificationName NSWorkspaceScreensDidWakeNotification =
        @"NSWorkspaceScreensDidWakeNotification";
const NSNotificationName NSWorkspaceWillSleepNotification =
        @"NSWorkspaceWillSleepNotification";
// Nothing posts this yet.
const NSNotificationName NSWorkspaceWillLaunchApplicationNotification =
        @"NSWorkspaceWillLaunchApplicationNotification";
const NSNotificationName NSWorkspaceSessionDidBecomeActiveNotification =
        @"NSWorkspaceSessionDidBecomeActiveNotification";
const NSNotificationName NSWorkspaceSessionDidResignActiveNotification =
        @"NSWorkspaceSessionDidResignActiveNotification";
NSNotificationName const NSWorkspaceDidActivateApplicationNotification = @"NSWorkspaceDidActivateApplicationNotification";

const NSNotificationName
        NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification =
                @"NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification";

NSNotificationName NSWorkspaceDidMountNotification = @"NSWorkspaceDidMountNotification";
NSNotificationName NSWorkspaceDidUnmountNotification = @"NSWorkspaceDidUnmountNotification";
NSNotificationName NSWorkspaceWillUnmountNotification = @"NSWorkspaceWillUnmountNotification";

@implementation NSWorkspace

static NSWorkspace *sharedWorkspaceInstance;
static pthread_once_t sharedWorkspaceOnce = PTHREAD_ONCE_INIT;

static void sharedWorkspaceInit(void) {
    sharedWorkspaceInstance = [NSWorkspace new];
}

+ (NSWorkspace *) sharedWorkspace {
    // one workspace for the process, whichever thread asks first
    pthread_once(&sharedWorkspaceOnce, sharedWorkspaceInit);
    return sharedWorkspaceInstance;
}

// The Finder's labels, at the index of their label number: no label, then gray, green, purple, blue, yellow, red and
// orange (the names and colors of macOS 26.7.3, black-box observation).
- (NSArray<NSString *> *) fileLabels {
    return [NSArray arrayWithObjects: @"None", @"Gray", @"Green", @"Purple", @"Blue", @"Yellow", @"Red", @"Orange", nil];
}

- (NSArray<NSColor *> *) fileLabelColors {
    static const CGFloat components[8][3] = {
        {0, 0, 0},                      {0.65626, 0.65626, 0.65626},  {0.699229, 0.83595, 0.265629},
        {0.746105, 0.546883, 0.843763}, {0.339849, 0.628916, 0.996109}, {0.933608, 0.851575, 0.265629},
        {0.980484, 0.382818, 0.347662}, {0.960952, 0.660166, 0.25391},
    };
    NSMutableArray *colors = [NSMutableArray arrayWithCapacity: 8];

    for (int i = 0; i < 8; i++)
        [colors addObject: [NSColor colorWithCalibratedRed: components[i][0]
                                                     green: components[i][1]
                                                      blue: components[i][2]
                                                     alpha: 1.0]];
    return colors;
}

// The front application and the menu bar owning application, as last reported by this process, and
// whether a refresh is under way (key-value observing reads the old value through the getter,
// which must not start another one). Only the main thread uses them once the workspace is made, and
// only it reports changes: observers may wait for it, so it must not wait for a thread that reports.
static NSRunningApplication *frontApplication;
static NSRunningApplication *menuBarOwner;
static BOOL refreshingFrontApplication;

// The front process is kept by CoreGraphics (the display server answers where it can) and
// every change is posted under kCGSFrontProcessNotificationName; this only turns the pid into
// the application object registered for it.
static NSRunningApplication *QueryFrontApplication(void) {
    pid_t pid = 0;
    if (_CGSGetFrontProcess(&pid) != kCGErrorSuccess || pid <= 0)
        return nil;
    return [NSRunningApplication runningApplicationWithProcessIdentifier: pid];
}

// The menu bar owner is kept by CoreGraphics as well (see _CGSSetMenuBarOwnerProcess).
static NSRunningApplication *QueryMenuBarOwner(void) {
    pid_t pid = 0;
    if (_CGSGetMenuBarOwnerProcess(&pid) != kCGErrorSuccess || pid <= 0)
        return nil;
    return [NSRunningApplication runningApplicationWithProcessIdentifier: pid];
}

static BOOL SameApplication(NSRunningApplication *a, NSRunningApplication *b) {
    return a == b || (a != nil && [a isEqual: b]);
}

// Compares the front application and the menu bar owner with the ones seen last, and when they
// differ reports the change: key-value observers, then (for the front application) the
// deactivation of the old and the activation of the new application. Without notify, only the
// stored values are brought up to date.
- (void) _refreshFrontApplicationPosting: (BOOL) post {
    if (refreshingFrontApplication)
        return;
    NSRunningApplication *now = QueryFrontApplication();
    NSRunningApplication *old = frontApplication;
    NSRunningApplication *ownerNow = QueryMenuBarOwner();
    NSRunningApplication *ownerOld = menuBarOwner;
    BOOL frontChanged = !SameApplication(now, old);
    BOOL ownerChanged = !SameApplication(ownerNow, ownerOld);
    if (!frontChanged && !ownerChanged)
        return;

    if (!post) {
        frontApplication = [now retain];
        menuBarOwner = [ownerNow retain];
        [old release];
        [ownerOld release];
        return;
    }

    refreshingFrontApplication = YES;
    @try {
        if (frontChanged)
            [self willChangeValueForKey: @"frontmostApplication"];
        if (ownerChanged)
            [self willChangeValueForKey: @"menuBarOwningApplication"];
        frontApplication = [now retain];
        menuBarOwner = [ownerNow retain];
        if (ownerChanged)
            [self didChangeValueForKey: @"menuBarOwningApplication"];
        if (frontChanged)
            [self didChangeValueForKey: @"frontmostApplication"];
    } @finally {
        refreshingFrontApplication = NO; // also when an observer raises: later changes are still reported
    }

    // The activation comes before the deactivation of the old front application, as on macOS.
    if (frontChanged && now != nil)
        [_notificationCenter postNotificationName: NSWorkspaceDidActivateApplicationNotification
                                           object: self
                                         userInfo: [NSDictionary dictionaryWithObject: now forKey: NSWorkspaceApplicationKey]];
    if (frontChanged && old != nil)
        [_notificationCenter postNotificationName: NSWorkspaceDidDeactivateApplicationNotification
                                           object: self
                                         userInfo: [NSDictionary dictionaryWithObject: old forKey: NSWorkspaceApplicationKey]];
    [old release];
    [ownerOld release];
}

#if __BLOCKS__
// Exceptions of observers, until the run loop raises them again. Only the main thread uses these.
static NSMutableArray *exceptions;
static CFRunLoopSourceRef exceptionSource;

static void raiseAgain(void *info) {
    id exception = [[[exceptions objectAtIndex: 0] retain] autorelease];

    [exceptions removeObjectAtIndex: 0];
    if ([exceptions count] != 0)
        CFRunLoopSourceSignal(exceptionSource);
    @throw exception;
}

// For an exception in a block of the main queue: libdispatch ends the process for one that leaves the block. The caller
// of the run loop gets it instead (NSApplication reports it and goes on).
static void raiseFromRunLoop(id exception) {
    if (exceptionSource == NULL) {
        CFRunLoopSourceContext context = {.version = 0, .perform = raiseAgain};
        exceptions = [NSMutableArray new];
        exceptionSource = CFRunLoopSourceCreate(NULL, 0, &context);
        CFRunLoopAddSource(CFRunLoopGetMain(), exceptionSource, kCFRunLoopCommonModes);
    }
    [exceptions addObject: exception];
    CFRunLoopSourceSignal(exceptionSource);
    CFRunLoopWakeUp(CFRunLoopGetMain());
}

static void watchFrontProcess(void) {
    int token;
    notify_register_dispatch(kCGSFrontProcessNotificationName, &token, dispatch_get_main_queue(),
        ^(int unused) {
            @try {
                [[NSWorkspace sharedWorkspace] _refreshFrontApplicationPosting: YES];
            } @catch (id exception) {
                raiseFromRunLoop(exception);
            }
        });
}
#else
static void frontProcessChanged(void *context) {
    [[NSWorkspace sharedWorkspace] _refreshFrontApplicationPosting: YES];
}

static void watchFrontProcess(void) {
    _NSObserveNotifyNameOnMainRunLoop(kCGSFrontProcessNotificationName, frontProcessChanged, NULL, NULL);
}
#endif /* __BLOCKS__ */

static pthread_once_t frontProcessWatchOnce = PTHREAD_ONCE_INIT;

- init {
    _notificationCenter = [[NSNotificationCenter alloc] init];

    [self _refreshFrontApplicationPosting: NO];
    pthread_once(&frontProcessWatchOnce, watchFrontProcess);
    return self;
}

- (NSRunningApplication *) frontmostApplication {
    if (![NSThread isMainThread])
        return QueryFrontApplication();
    [self _refreshFrontApplicationPosting: YES];
    return [[frontApplication retain] autorelease];
}

// The menu bar belongs to the last regular application that became active, which an application
// that is not regular (an agent) taking the focus does not change, as long as a Darling
// application has the focus (see _CGSGetMenuBarOwnerProcess).
- (NSRunningApplication *) menuBarOwningApplication {
    if (![NSThread isMainThread])
        return QueryMenuBarOwner();
    [self _refreshFrontApplicationPosting: YES];
    return [[menuBarOwner retain] autorelease];
}

// The array -runningApplications returns: replaced, not changed, and only on the main thread once it was made.
static NSArray<NSRunningApplication *> *runningApplications;
static pthread_mutex_t runningApplicationsLock = PTHREAD_MUTEX_INITIALIZER; // guards the pointer
static pthread_once_t runningApplicationsOnce = PTHREAD_ONCE_INIT;
static int exitQueue = -1; // a kqueue with the exit of every application in the array

static NSArray<NSRunningApplication *> *copyRunningApplications(void) {
    pthread_mutex_lock(&runningApplicationsLock);
    NSArray *applications = [runningApplications retain];
    pthread_mutex_unlock(&runningApplicationsLock);
    return applications;
}

static void setRunningApplications(NSArray<NSRunningApplication *> *applications) {
    pthread_mutex_lock(&runningApplicationsLock);
    NSArray *old = runningApplications;
    runningApplications = [applications copy];
    pthread_mutex_unlock(&runningApplicationsLock);
    [old release];
}

// The applications that are not in the array yet. Their exit is watched from here on; one that ended meanwhile
// cannot be watched and is left out.
static NSArray<NSRunningApplication *> *newApplications(void) {
    NSMutableArray *result = [NSMutableArray array];

    for (NSRunningApplication *application in [NSRunningApplication _allApplications]) {
        pid_t pid = [application processIdentifier];
        struct kevent event;

        // This process is always among all applications, but may not have connected to the window system
        if ([runningApplications containsObject: application] || (pid == getpid() && !_CGSProcessHasConnection(pid)))
            continue;
        EV_SET(&event, pid, EVFILT_PROC, EV_ADD | EV_ONESHOT, NOTE_EXIT, 0, NULL);
        if (kevent(exitQueue, &event, 1, NULL, 0, NULL) < 0)
            continue;
        [application activationPolicy]; // finds the bundle, which it cannot do once the application ended
        [result addObject: application];
    }
    return result;
}

// Launches and exits are announced for regular applications only; key-value observers see all of them.
static void postIfRegular(NSNotificationName name, NSRunningApplication *application) {
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];

    if ([application activationPolicy] == NSApplicationActivationPolicyRegular)
        [workspace->_notificationCenter postNotificationName: name
                                                      object: workspace
                                                    userInfo: [NSDictionary dictionaryWithObject: application
                                                                                          forKey: NSWorkspaceApplicationKey]];
}

static void changeRunningApplications(NSKeyValueChange change, NSIndexSet *indexes, NSArray *applications) {
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];

    [workspace willChange: change valuesAtIndexes: indexes forKey: @"runningApplications"];
    setRunningApplications(applications);
    [workspace didChange: change valuesAtIndexes: indexes forKey: @"runningApplications"];
}

static void startRunningApplications(void);

// A process connected to the window system
static void applicationsConnected(void *context) {
    pthread_once(&runningApplicationsOnce, startRunningApplications);

    NSArray *added = newApplications();
    if ([added count] == 0)
        return;
    changeRunningApplications(NSKeyValueChangeInsertion,
                              [NSIndexSet indexSetWithIndexesInRange: NSMakeRange([runningApplications count], [added count])],
                              [runningApplications arrayByAddingObjectsFromArray: added]);
    for (NSRunningApplication *application in added)
        postIfRegular(NSWorkspaceDidLaunchApplicationNotification, application);
}

// The kqueue is readable
static void applicationsExited(CFSocketRef socket, CFSocketCallBackType type, CFDataRef address, const void *data,
                               void *info) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    struct timespec now = {0, 0};
    struct kevent event;

    // Another thread may still be making the array: an exit taken from the queue before that would be lost
    pthread_once(&runningApplicationsOnce, startRunningApplications);
    @try {
        while (kevent(exitQueue, NULL, 0, &event, 1, &now) > 0) {
            for (NSUInteger i = 0; i < [runningApplications count]; i++) {
                NSRunningApplication *application = [[[runningApplications objectAtIndex: i] retain] autorelease];
                if ([application processIdentifier] != (pid_t) event.ident)
                    continue;

                NSMutableArray *left = [NSMutableArray arrayWithArray: runningApplications];
                [left removeObjectAtIndex: i];
                changeRunningApplications(NSKeyValueChangeRemoval, [NSIndexSet indexSetWithIndex: i], left);
                postIfRegular(NSWorkspaceDidTerminateApplicationNotification, application);
                break;
            }
        }
    } @finally {
        CFSocketEnableCallBacks(socket, kCFSocketReadCallBack); // also when an observer raises
    }
    [pool drain];
}

static void startRunningApplications(void) {
    // As in NSApplication.m, the kqueue is watched as a CFSocket, which every architecture has. The callback
    // enables the next one.
    exitQueue = kqueue();
    CFSocketRef socket = CFSocketCreateWithNative(NULL, exitQueue, kCFSocketReadCallBack, applicationsExited, NULL);
    CFSocketSetSocketFlags(socket, CFSocketGetSocketFlags(socket) & ~kCFSocketAutomaticallyReenableReadCallBack);
    CFRunLoopSourceRef source = CFSocketCreateRunLoopSource(NULL, socket, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
    CFRelease(source);
    CFRelease(socket);

    // Watched before the first look, so that no application is missed in between
#if __BLOCKS__
    int token;
    notify_register_dispatch(kCGSProcessConnectionsNotificationName, &token, dispatch_get_main_queue(),
        ^(int unused) {
            @try {
                applicationsConnected(NULL);
            } @catch (id exception) {
                raiseFromRunLoop(exception);
            }
        });
#else
    _NSObserveNotifyNameOnMainRunLoop(kCGSProcessConnectionsNotificationName, applicationsConnected, NULL, NULL);
#endif
    setRunningApplications(newApplications());
}

// The array is made, and followed from then on, when something first asks for it: that looks at every process.
- (NSArray<NSRunningApplication *> *) runningApplications {
    pthread_once(&runningApplicationsOnce, startRunningApplications);
    return [copyRunningApplications() autorelease];
}

- (void) addObserver: (NSObject *) observer
          forKeyPath: (NSString *) keyPath
             options: (NSKeyValueObservingOptions) options
             context: (void *) context
{
    // An observer need not read the array for it to be followed
    if ([keyPath isEqualToString: @"runningApplications"])
        pthread_once(&runningApplicationsOnce, startRunningApplications);
    [super addObserver: observer forKeyPath: keyPath options: options context: context];
}

- (NSNotificationCenter *) notificationCenter {
    NSWorkspaceVolumeEventsStart(self);
    pthread_once(&runningApplicationsOnce, startRunningApplications);
    return _notificationCenter;
}

// Increase Contrast is the increaseContrast preference of com.apple.universalaccess. The other unbridged
// accessibility display options report the standard, unmodified display mode (see showToolbarButtonShapes below).
// QUIRK: reading the preference is what +accessibilityDisplayShouldIncreaseContrast does here; macOS asks its
// accessibility server, which this preference drives.
// Evidence: black-box reads on macOS 10.14.4 and 26.7.3 (tier 2): writing increaseContrast in
// com.apple.universalaccess and starting a new process flips the property, and removing the key flips it back.
// Test: tests/appkit-appearance-theme.m
static BOOL NSUniversalAccessFlag(CFStringRef key) {
    CFPropertyListRef value = CFPreferencesCopyAppValue(key, CFSTR("com.apple.universalaccess"));
    BOOL result = NO;

    if (value != NULL) {
        if (CFGetTypeID(value) == CFBooleanGetTypeID())
            result = CFBooleanGetValue(value) ? YES : NO;
        else if (CFGetTypeID(value) == CFNumberGetTypeID()) {
            double n = 0.0;
            if (CFNumberGetValue(value, kCFNumberDoubleType, &n))
                result = (n != 0.0) && (n == n);
        }
        CFRelease(value);
    }
    return result;
}

BOOL NSAccessibilityDisplayShouldIncreaseContrast(void) {
    return NSUniversalAccessFlag(CFSTR("increaseContrast"));
}
- (BOOL) accessibilityDisplayShouldDifferentiateWithoutColor { return NO; }
- (BOOL) accessibilityDisplayShouldIncreaseContrast {
    return NSAccessibilityDisplayShouldIncreaseContrast();
}
- (BOOL) accessibilityDisplayShouldReduceTransparency { return NO; }
- (BOOL) accessibilityDisplayShouldInvertColors { return NO; }
- (BOOL) accessibilityDisplayShouldReduceMotion { return NO; }
// Not in the public NSWorkspace documentation (GUESS: NO, the unmodified display mode, like its siblings); Mac Catalyst clients ask for it.
- (BOOL) accessibilityDisplayShouldUseGrayscale { return NO; }
// GUESS: the preference key. The property is documented in Apple's public developer documentation,
// so the key name is by analogy with increaseContrast; absent or unset reads NO, the unmodified display mode.
// Test: tests/appkit-workspace-toolbar-shapes.m
- (BOOL) accessibilityDisplayShouldShowToolbarButtonShapes {
    return NSUniversalAccessFlag(CFSTR("showToolbarButtonShapes"));
}

// No assistive-technology client exists on this platform, so VoiceOver and Switch Control are never running.
- (BOOL) isVoiceOverEnabled { return NO; }
- (BOOL) isSwitchControlEnabled { return NO; }
// Not in the public NSWorkspace documentation (GUESS: NO, like isVoiceOverEnabled and isSwitchControlEnabled;
// no assistive-technology full keyboard access service exists on this platform). SwiftUI accessibility
// settings queries it on the shared workspace (for example when opening Settings).
- (BOOL) isAccessibilityFullKeyboardAccessEnabled { return NO; }

// Darling draws no desktop behind the windows, so no screen has a desktop image.
- (NSURL *) desktopImageURLForScreen: (NSScreen *) screen {
    return nil;
}

- (NSImage *) iconForFile: (NSString *) path {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSImage *) iconForFiles: (NSArray *) array {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSImage *) iconForFileType: (NSString *) type {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSString *) localizedDescriptionForType: (NSString *) type {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) filenameExtension: (NSString *) extension
            isValidForType: (NSString *) type
{
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSString *) preferredFilenameExtensionForType: (NSString *) type {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) type: (NSString *) type conformsToType: (NSString *) conformsToType {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSString *) typeOfFile: (NSString *) path error: (NSError **) error {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) openFile: (NSString *) path {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) openFile: (NSString *) path withApplication: (NSString *) application {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) openTempFile: (NSString *) path {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) openFile: (NSString *) path
        fromImage: (NSImage *) image
               at: (NSPoint) point
           inView: (NSView *) view
{
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) openFile: (NSString *) path
        withApplication: (NSString *) application
          andDeactivate: (BOOL) deactivate
{
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) openURL: (NSURL *) url {
    NSInvalidAbstractInvocation();
    return 0;
}

#if __BLOCKS__
- (void) openURL: (NSURL *) url
        configuration: (NSWorkspaceOpenConfiguration *) configuration
    completionHandler: (void (^)(NSRunningApplication *app, NSError *error)) completionHandler
{
    NSInvalidAbstractInvocation();
}
#endif /* __BLOCKS__ */

- (BOOL) openURLs: (NSArray<NSURL *> *) urls
           withAppBundleIdentifier: (NSString *) bundleIdentifier
                           options: (NSWorkspaceLaunchOptions) options
    additionalEventParamDescriptor: (NSAppleEventDescriptor *) descriptor
                 launchIdentifiers: (NSArray<NSNumber *> * _Nullable * _Nullable) identifiers
{
    NSInvalidAbstractInvocation();
    return NO;
}

- (BOOL) selectFile: (NSString *) path
        inFileViewerRootedAtPath: (NSString *) rootedAtPath
{
    NSInvalidAbstractInvocation();
    return 0;
}

- (void) slideImage: (NSImage *) image from: (NSPoint) from to: (NSPoint) to {
    NSInvalidAbstractInvocation();
}

- (BOOL) performFileOperation: (NSString *) operation
                       source: (NSString *) source
                  destination: (NSString *) destination
                        files: (NSArray *) files
                          tag: (NSInteger *) tag
{
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) getFileSystemInfoForPath: (NSString *) path
                      isRemovable: (BOOL *) isRemovable
                       isWritable: (BOOL *) isWritable
                    isUnmountable: (BOOL *) isUnmountable
                      description: (NSString **) description
                             type: (NSString **) type
{
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) getInfoForFile: (NSString *) path
            application: (NSString **) application
                   type: (NSString **) type
{
    NSInvalidAbstractInvocation();
    return 0;
}

- (void) checkForRemovableMedia {
    NSInvalidAbstractInvocation();
}

- (NSArray *) mountNewRemovableMedia {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSArray *) mountedRemovableMedia {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSArray *) mountedLocalVolumePaths {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) unmountAndEjectDeviceAtPath: (NSString *) path {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) unmountAndEjectDeviceAtURL: (NSURL *) url error: (NSError **) error {
    NSInvalidAbstractInvocation();
    return 0;
}

#if __BLOCKS__
- (void) recycleURLs: (NSArray<NSURL *> *) URLs
   completionHandler: (void (^)(NSDictionary<NSURL *, NSURL *> *newURLs, NSError *error)) handler {
    NSInvalidAbstractInvocation();
}
#endif /* __BLOCKS__ */

- (BOOL) fileSystemChanged {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) userDefaultsChanged {
    NSInvalidAbstractInvocation();
    return 0;
}

- (void) noteFileSystemChanged {
    NSInvalidAbstractInvocation();
}

- (void) noteFileSystemChanged: (NSString *) path {
    NSInvalidAbstractInvocation();
}

- (void) noteUserDefaultsChanged {
    NSInvalidAbstractInvocation();
}

- (BOOL) isFilePackageAtPath: (NSString *) path {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSString *) absolutePathForAppBundleWithIdentifier: (NSString *) identifier {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSString *) pathForApplication: (NSString *) application {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSArray *) launchedApplications {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) launchApplication: (NSString *) application {
    NSInvalidAbstractInvocation();
    return 0;
}

- (BOOL) launchApplication: (NSString *) application
                  showIcon: (BOOL) showIcon
                autolaunch: (BOOL) autolaunch
{
    NSInvalidAbstractInvocation();
    return 0;
}

- (void) findApplications {
    NSInvalidAbstractInvocation();
}

- (NSDictionary *) activeApplication {
    NSInvalidAbstractInvocation();
    return 0;
}

- (void) hideOtherApplications {
    NSInvalidAbstractInvocation();
}

- (NSInteger) extendPowerOffBy: (NSInteger) milliseconds {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSString *) fullPathForApplication: (NSString *) appName {
    NSInvalidAbstractInvocation();
    return nil;
}

- (NSDictionary *) desktopImageOptionsForScreen: (NSScreen *) screen {
    // The host window system owns the desktop.
    return nil;
}

- (BOOL) setDesktopImageURL: (NSURL *) url forScreen: (NSScreen *) screen
                    options: (NSDictionary *) options error: (NSError **) error {
    if (error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFeatureUnsupportedError userInfo: nil];
    return NO;
}

- (BOOL) showSearchResultsForQueryString: (NSString *) queryString {
    // No desktop search application is provided by the workspace.
    return NO;
}

#if __BLOCKS__
- (void) requestAuthorizationOfType: (NSWorkspaceAuthorizationType) type
                 completionHandler: (void (^)(NSWorkspaceAuthorization *, NSError *)) handler {
    if (handler != nil)
        dispatch_async(dispatch_get_main_queue(), ^{
            handler(nil, [NSError errorWithDomain: NSCocoaErrorDomain
                                             code: NSFeatureUnsupportedError userInfo: nil]);
        });
}
#endif

@end

@implementation NSWorkspace (CocotronAdditions)

- (BOOL) isFileHiddenAtPath: (NSString *) path {
    return NO;
}

@end

@implementation NSWorkspaceOpenConfiguration

@synthesize requiresUniversalLinks = _requiresUniversalLinks;
@synthesize forPrinting = _forPrinting;
@synthesize activates = _activates;
@synthesize addsToRecentItems = _addsToRecentItems;
@synthesize allowsRunningApplicationSubstitution = _allowsRunningApplicationSubstitution;
@synthesize createsNewApplicationInstance = _createsNewApplicationInstance;
@synthesize hides = _hides;
@synthesize hidesOthers = _hidesOthers;
@synthesize promptsUserIfNeeded = _promptsUserIfNeeded;
@synthesize appleEvent = _appleEvent;
@synthesize arguments = _arguments;
@synthesize environment = _environment;
@synthesize architecture = _architecture;

static char const *AdditionalLSOpenOptionsKey = "NSWorkspaceOpenConfiguration._additionalLSOpenOptions";

- (NSDictionary<NSString *, id> *) _additionalLSOpenOptions {
    return objc_getAssociatedObject(self, AdditionalLSOpenOptionsKey);
}

- (void) _setAdditionalLSOpenOptions: (NSDictionary<NSString *, id> *) options {
    objc_setAssociatedObject(self, AdditionalLSOpenOptionsKey, [options copy],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

+ (instancetype)configuration {
    return [[[self alloc] init] autorelease];
}

// The defaults are the ones Apple documents for each property.
- (instancetype)init {
    if ((self = [super init]) != nil) {
        _activates = YES;
        _addsToRecentItems = YES;
        _allowsRunningApplicationSubstitution = YES;
        _promptsUserIfNeeded = YES;
        _arguments = [[NSArray alloc] init];
        _environment = [[NSDictionary alloc] init];
        _architecture = CPU_TYPE_ANY;
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    NSWorkspaceOpenConfiguration *copy = [[[self class] allocWithZone:zone] init];
    copy->_requiresUniversalLinks = _requiresUniversalLinks;
    copy->_forPrinting = _forPrinting;
    copy->_activates = _activates;
    copy->_addsToRecentItems = _addsToRecentItems;
    copy->_allowsRunningApplicationSubstitution = _allowsRunningApplicationSubstitution;
    copy->_createsNewApplicationInstance = _createsNewApplicationInstance;
    copy->_hides = _hides;
    copy->_hidesOthers = _hidesOthers;
    copy->_promptsUserIfNeeded = _promptsUserIfNeeded;
    copy.appleEvent = _appleEvent;
    copy.arguments = _arguments;
    copy.environment = _environment;
    copy->_architecture = _architecture;
    [copy _setAdditionalLSOpenOptions: [self _additionalLSOpenOptions]];
    return copy;
}

- (void)dealloc {
    [_appleEvent release];
    [_arguments release];
    [_environment release];
    [super dealloc];
}

@end

@implementation NSWorkspace (NSOpenURLsWithApplication)

// Opens file URLs with the application (by path) and other URLs with
// -openURL:. Returns nil with an error if anything couldn't be opened. Launched
// applications aren't tracked, so success returns an NSRunningApplication that
// doesn't describe the opened application.
- (NSRunningApplication *) openURLs: (NSArray<NSURL *> *) urls
               withApplicationAtURL: (NSURL *) applicationURL
                            options: (NSUInteger) options
                      configuration: (NSDictionary *) configuration
                              error: (NSError **) error
{
    BOOL ok = YES;
    for (NSURL *url in urls) {
        @try {
            if ([url isFileURL])
                ok = [self openFile: [url path] withApplication: [applicationURL path]] && ok;
            else
                ok = [self openURL: url] && ok;
        } @catch (NSException *exception) {
            ok = NO;
        }
    }
    if (!ok) {
        if (error)
            *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFileReadUnknownError userInfo: nil];
        return nil;
    }
    if (error)
        *error = nil;
    return [[[NSRunningApplication alloc] init] autorelease];
}

@end

// Darling has no helper that changes files for other users, and nobody to ask. Every request is granted, and the file manager
// does what the process itself may do; its errors are those of an ordinary file manager.
@implementation NSWorkspaceAuthorization
@end

@implementation NSWorkspace (NSWorkspaceAuthorization)

#if __BLOCKS__
- (void) requestAuthorizationOfType: (NSWorkspaceAuthorizationType) type
                  completionHandler: (void (^)(NSWorkspaceAuthorization *authorization, NSError *error)) completionHandler {
    if (completionHandler == nil)
        return;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        completionHandler([[[NSWorkspaceAuthorization alloc] init] autorelease], nil);
        [pool drain];
    });
}
#endif

@end

@implementation NSFileManager (NSWorkspaceAuthorization)

+ (instancetype) fileManagerWithAuthorization: (NSWorkspaceAuthorization *) authorization {
    return [[[self alloc] init] autorelease];
}

@end

NSNotificationName const NSWorkspaceDidHideApplicationNotification = @"NSWorkspaceDidHideApplicationNotification";
NSNotificationName const NSWorkspaceDidUnhideApplicationNotification = @"NSWorkspaceDidUnhideApplicationNotification";
NSString * const NSWorkspaceVolumeLocalizedNameKey = @"NSWorkspaceVolumeLocalizedNameKey";
NSString * const NSWorkspaceVolumeURLKey = @"NSWorkspaceVolumeURLKey";
NSString * const NSWorkspaceVolumeOldLocalizedNameKey = @"NSWorkspaceVolumeOldLocalizedNameKey";
NSString * const NSWorkspaceVolumeOldURLKey = @"NSWorkspaceVolumeOldURLKey";
NSNotificationName const NSWorkspaceDidRenameVolumeNotification = @"NSWorkspaceDidRenameVolumeNotification";
NSNotificationName const NSWorkspaceDidChangeFileLabelsNotification = @"NSWorkspaceDidChangeFileLabelsNotification";
// AppKit.tbd lists the name, no header or documentation gives the value. The value is what the constant holds on
// macOS 26.7.3 (read through dlsym, black-box observation); test: tests/appkit-tbd-string-constants.m
NSNotificationName const NSWorkspaceMenuBarAppearanceDidChangeNotification = @"NSWorkspaceMenuBarAppearanceDidChangeNotification";

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSWorkspaceIconAppearanceConfigurationDidChangeNotification = @"NSWorkspaceIconAppearanceConfigurationDidChangeNotification";
