/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import "private-include/AppKit/NSMenuBarController.h"
#import "NSAccessibilityServer.h"
#import "NSControl-Private.h"
#import "NSDelegateNotifications.h"
#import <AppKit/NSAlert.h>
#import <AppKit/NSAppearance.h>
#import <AppKit/NSApplication.h>
#import "DarlingLayout.h"
#import <AppKit/NSUserInterfaceItemSearching.h>
#import <AppKit/NSColorPanel.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSDisplay.h>
#import <AppKit/NSGlobalMenu+Private.h>
#import <AppKit/NSDockTile.h>
#import <AppKit/NSDocument.h>
#import <AppKit/NSDocumentController.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSImageView.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSKeyValueBinding.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSModalSessionX.h>
#import <AppKit/NSNibLoading.h>
#import <AppKit/NSPageLayout.h>
#import <AppKit/NSPanel.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSScreen.h>
#import <AppKit/NSSecureTextView.h>
#import <AppKit/NSSheetContext.h>
#import <AppKit/NSSpellChecker.h>
#import <AppKit/NSStatusBar_(Private).h>
#import <AppKit/NSStoryboard-Private.h>
#import <AppKit/NSToolTipWindow.h>
#import <AppKit/NSSystemInfoPanel.h>
#import <AppKit/NSWindow-Private.h>
#import <AppKit/NSWindowController.h>
#import <AppKit/NSWorkspace.h>
#import <CoreGraphics/CGSNativeConnection.h>
#import <CoreGraphics/CGSServerSPI.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <HIToolbox/CarbonEvents.h>
#import <HIToolbox/CarbonEventsCore.h>
#import <CoreGraphics/CGWindowPrivate.h>
#import <CoreGraphics/CGSConnection.h>
#import "NSEventQueue.h"
#import "NSPopover-Private.h"
#import <Foundation/NSAppleEventManager.h>
#import "private-include/AppKit/NSEventTime.h"
#import <Foundation/NSAppleEventDescriptor.h>
#import <objc/message.h>
#import <objc/runtime.h>

// private CGL (OpenGL.framework)
extern void _CGLBeginUnpacedFlushes(void);
extern void _CGLEndUnpacedFlushes(void);
#import <pthread.h>
#include <notify.h>
#include <LaunchServices/LaunchServices.h>
#include <sys/event.h>
#import "NSNotifyRunLoop.h"
#include <mach-o/dyld_priv.h>
#import <AppKit/NSPrivateConstants.h>

@interface NSApplication (AppearancePrivate)
- (void) _systemAppearanceDidChange;
- (NSAppearance *) _deriveSystemAppearance;
- (NSAppearance *) _interfaceStyleAppearance;
- (void) _userDefaultsDidChangeForAppearance: (NSNotification *) note;
- (void) _captureSystemAppearanceState;
@end

BOOL NSAccessibilityDisplayShouldIncreaseContrast(void);

// The state the last system appearance change left, so that a change is only reported when a value differs.
NSInteger _NSAccentCodeFromDefaults(void); // NSColor.m
static NSInteger s_lastAccent;
static id s_lastHighlight = nil;
static NSAppearanceName s_lastEffectiveAppearanceName = nil;
static BOOL s_lastIncreaseContrast = NO;

// QUIRK: macOS announces a change of the interface style as AppleInterfaceThemeChangedNotification and a
// change of the accent or highlight colour as AppleColorPreferencesChangedNotification, both through the
// distributed notification center. Neither is documented by Apple.
// Evidence: widely reported behaviour (tier 4): tools that follow the theme observe the former through
// DistributedNotificationCenter (https://samasaur1.github.io/blog/terminal-apps-respecting-system-dark-mode,
// https://docs.rs/crate/dark-light/0.1.1/source/src/macos.rs) and posting the latter is how a changed accent is
// applied (https://alexwlchan.net/2022/changing-the-macos-accent-colour/).
// Test: tests/appkit-appearance-theme.m (the notification is posted from another process)
static void _themeChangedNotificationCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    [(NSApplication *)observer _systemAppearanceDidChange];
}

// Runs the +[NSEvent addLocalMonitorForEventsMatchingMask:handler:] handlers.
extern NSEvent *NSEventApplyLocalMonitors(NSEvent *event);

const NSRunLoopMode NSModalPanelRunLoopMode = @"NSModalPanelRunLoopMode";
const NSRunLoopMode NSEventTrackingRunLoopMode = @"NSEventTrackingRunLoopMode";

const NSNotificationName NSApplicationWillFinishLaunchingNotification =
        @"NSApplicationWillFinishLaunchingNotification";
const NSNotificationName NSApplicationDidFinishLaunchingNotification =
        @"NSApplicationDidFinishLaunchingNotification";
const NSNotificationName NSApplicationDidFinishRestoringWindowsNotification =
        @"NSApplicationDidFinishRestoringWindowsNotification";

const NSNotificationName NSApplicationWillBecomeActiveNotification =
        @"NSApplicationWillBecomeActiveNotification";
const NSNotificationName NSApplicationDidBecomeActiveNotification =
        @"NSApplicationDidBecomeActiveNotification";
const NSNotificationName NSApplicationWillResignActiveNotification =
        @"NSApplicationWillResignActiveNotification";
const NSNotificationName NSApplicationDidResignActiveNotification =
        @"NSApplicationDidResignActiveNotification";

const NSNotificationName NSApplicationWillUpdateNotification =
        @"NSApplicationWillUpdateNotification";
const NSNotificationName NSApplicationDidUpdateNotification =
        @"NSApplicationDidUpdateNotification";

const NSNotificationName NSApplicationWillHideNotification =
        @"NSApplicationWillHideNotification";
const NSNotificationName NSApplicationDidHideNotification =
        @"NSApplicationDidHideNotification";
const NSNotificationName NSApplicationWillUnhideNotification =
        @"NSApplicationWillUnhideNotification";
const NSNotificationName NSApplicationDidUnhideNotification =
        @"NSApplicationDidUnhideNotification";

const NSNotificationName NSApplicationWillTerminateNotification =
        @"NSApplicationWillTerminateNotification";

const NSNotificationName NSApplicationDidChangeScreenParametersNotification =
        @"NSApplicationDidChangeScreenParametersNotification";

NSNotificationName
        NSApplicationShouldBeginSuppressingHighDynamicRangeContentNotification =
                @"NSApplicationShouldBeginSuppressingHighDynamicRangeContentNotification";
NSNotificationName
        NSApplicationShouldEndSuppressingHighDynamicRangeContentNotification =
                @"NSApplicationShouldEndSuppressingHighDynamicRangeContentNotification";

NSString *const NSApplicationLaunchIsDefaultLaunchKey =
        @"NSApplicationLaunchIsDefaultLaunchKey";
NSString *const NSApplicationLaunchUserNotificationKey =
        @"NSApplicationLaunchUserNotificationKey";

const NSAppKitVersion NSAppKitVersionNumber = 1504; // macOS 10.12

NSApplication *NSApp = nil;

// Preview imports this variable. Measured on macOS 26.7.3: nil before +sharedApplication, an NSRecursiveLock
// afterwards (cristim/darling Actions run 53083045395). AppKit itself does not use the lock.
NSRecursiveLock *_NSAppKitGlobalLock = nil;

@interface NSDocumentController (forward)
- (void) _updateRecentDocumentsMenu;
- (void) _forgetAnswers;
- (void) _abandonReviews;
- (BOOL) _hasUnansweredChanges;
- (void) _reviewChangesWithDelegate: delegate didReviewAllSelector: (SEL) selector contextInfo: (void *) info;
@end

@interface NSDocument (Termination)
+ (void) _waitForBackgroundSaves;
@end

@interface NSApplication (Termination)
- (BOOL) _hasSheetOrModalSession;
- (BOOL) _waitForTerminateReply;
- (void) _finishTermination;
- (void) _cancelTermination;
- (void) _documentController: (NSDocumentController *) docController
            didReviewChanges: (BOOL) didReviewAll
                 contextInfo: (void *) info;
@end

@interface NSMenu (private)
- (NSMenu *) _menuWithName: (NSString *) name;
- (NSString *) _name;
- (void) _setMenuName: (NSString *) name;
@end

@interface NSDockTile (private)
- initWithOwner: owner;
@end

// The documents a process argument list asks to open (arguments[0] is the
// executable), by the rule the Cocoa application object follows: every
// argument that is not a switch names a document, and "--" ends the list.
// Every switch, -NSOpen included, takes the following argument as its value
// ("-NSBindingDebugLogLevel 2", "-psn_0_12345"), so the value is not a
// document, except that the value of -NSOpen is one. Empty arguments are
// documents like any other.
static NSArray *NSApplicationDocumentsInArguments(NSArray *arguments) {
    NSMutableArray *documents = [NSMutableArray array];

    for (NSUInteger i = 1; i < [arguments count]; i++) {
        NSString *argument = [arguments objectAtIndex: i];

        if ([argument isEqualToString: @"--"])
            break;
        if (![argument hasPrefix: @"-"]) {
            [documents addObject: argument];
            continue;
        }
        if (++i < [arguments count] && [argument isEqualToString: @"-NSOpen"]) {
            [documents addObject: [arguments objectAtIndex: i]];
        }
    }
    return documents;
}

@interface NSDisplay (DarlingApplicationIcon)
// Implemented by the backends (see DarlingDisplay.h).
- (void) applicationIconImageChanged;
@end

@interface NSRunningApplication (NSApplicationBundleless)
- (BOOL) _isOutsideApplicationBundle;
@end

@interface NSApplication ()
- (void) _handleInitialEvent: (int) kind paths: (NSArray *) paths;
- (void) _openURLs: (NSArray *) urls;
- (BOOL) _openFileNames: (NSArray *) openFiles;
- (void) _openUntitledFileIfNeeded;
- (void) _checkForAppActivation;
- (void) _finishLaunchingIsDefault: (BOOL) isDefault;
- (void) _updateWindowsIfNeededInMode: (NSRunLoopMode) mode;
- (NSModalResponse) _runModalSession: (NSModalSession) session untilDate: (NSDate *) untilDate;
- (void) _orderFrontStandardAboutPanelWithOptions: (nullable NSDictionary *) options;
- (void) _resignIfNoWindowIsActive;
- (void) _resignActiveResigningWindows: (BOOL) resignWindows;
@end

// Makes the application the handler of a standard Apple event unless the program has a handler for it already
static void _installStandardAppleEventHandler(id application, SEL selector, AEEventClass eventClass, AEEventID eventID) {
    AEEventHandlerUPP existing = NULL;
    SRefCon refcon = 0;

    if (AEGetEventHandler(eventClass, eventID, &existing, &refcon, false) == noErr && existing != NULL)
        return;
    [[NSAppleEventManager sharedAppleEventManager] setEventHandler: application
                                                       andSelector: selector
                                                     forEventClass: eventClass
                                                        andEventID: eventID];
}

static CFRunLoopObserverRef launchRunObserver = NULL;
static void watchRunBeforeLaunch(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *info);

@interface NSWindow (NSMenuStripVisibility)
+ (void) _updateMenuStripsForMenuBarVisibility;
@end

@implementation NSApplication

NS_EXTRA_DEALLOC(NSApplication)

static NSUserInterfaceLayoutDirection computeLayoutDirection(void) {
    // Use the app's selected localization, not the user's regional locale:
    // an app without an RTL localization still presents its LTR interface.
    NSString *language = [[[NSBundle mainBundle] preferredLocalizations] firstObject];
    if (language != nil &&
        [NSLocale characterDirectionForLanguage: language] ==
                NSLocaleLanguageDirectionRightToLeft) {
        return NSUserInterfaceLayoutDirectionRightToLeft;
    }
    return NSUserInterfaceLayoutDirectionLeftToRight;
}

// The direction is read for every leading and trailing edge a layout pass solves, and finding the
// app's localization is costly, so it is worked out once and again only when the preferred
// languages (the AppleLanguages default) or the current locale may have changed.
static NSInteger cachedLayoutDirection = -1;

- (void) _layoutDirectionInputsDidChange: (NSNotification *) note {
    if (![NSThread isMainThread]) {
        [self performSelectorOnMainThread: _cmd withObject: nil waitUntilDone: NO];
        return;
    }
    if (cachedLayoutDirection < 0)
        return;
    NSUserInterfaceLayoutDirection direction = computeLayoutDirection();
    if (direction == (NSUserInterfaceLayoutDirection) cachedLayoutDirection)
        return;
    cachedLayoutDirection = direction;
    // Views that inherit the direction lay out their leading and trailing edges again.
    DarlingLayoutInputsChanged();
    for (NSWindow *window in [self windows]) {
        [[window contentView] setNeedsLayout: YES];
        [[window contentView] setNeedsDisplay: YES];
    }
}

- (NSUserInterfaceLayoutDirection) userInterfaceLayoutDirection {
    if (cachedLayoutDirection < 0) {
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserver: self
                   selector: @selector(_layoutDirectionInputsDidChange:)
                       name: NSUserDefaultsDidChangeNotification
                     object: nil];
        [center addObserver: self
                   selector: @selector(_layoutDirectionInputsDidChange:)
                       name: NSCurrentLocaleDidChangeNotification
                     object: nil];
        cachedLayoutDirection = computeLayoutDirection();
    }
    return (NSUserInterfaceLayoutDirection) cachedLayoutDirection;
}

// SPI. Asks AppKit not to connect the process to the Dock; WebKit's web content process calls it,
// before or after NSApp exists. On macOS 26.7.3 the process sees no difference (its activation
// policy and setActivationPolicy: are unchanged). Darling's AppKit never connects to a Dock, so
// there is nothing to prevent.
+ (void) _preventDockConnections {
}

// SPI. Prepares the process for accessibility; WebKit's web content process calls it when it
// is asked to initialize accessibility. On macOS 26.7.3 the observable effect is that NSApp
// exists afterwards, an instance of the receiving class, as +sharedApplication makes it, and a
// second call is harmless. Test: tests/appkit-accessibility-initialize.m.
+ (void) _accessibilityInitialize {
    [self sharedApplication];
}

// The element that has the accessibility focus: the first responder of the key window, or the window itself when it has none,
// and nothing without a key window. Test: tests/appkit-accessibility-focused-element.m.
- accessibilityFocusedUIElement {
    NSWindow *window = [self keyWindow];
    return [window firstResponder] ?: window;
}

+ (NSApplication *) sharedApplication {
    if (NSApp == nil) {
        [[self alloc] init]; // NSApp must be nil inside init
    }
    return NSApp;
}

+ (void) detachDrawingThread: (SEL) selector
                    toTarget: target
                  withObject: object
{
    NSUnimplementedMethod();
}

- (void) _showSplashImage {
    NSImage *image = [NSImage imageNamed: @"splash"];

    if (image != nil) {
        NSSize imageSize = [image size];
        NSRect rect = NSMakeRect(0, 0, imageSize.width, imageSize.height);
        NSWindow *splash =
                [[NSWindow alloc] initWithContentRect: rect
                                            styleMask: NSBorderlessWindowMask
                                              backing: NSBackingStoreBuffered
                                                defer: NO];
        [splash setLevel: NSFloatingWindowLevel];

        NSImageView *view = [[NSImageView alloc] initWithFrame: rect];
        [view setImage: image];
        [splash setContentView: view];
        [view release];
        [splash setReleasedWhenClosed: YES];
        [splash center];
        [splash orderFront: nil];
        [splash display];
    }
}

- (void) _closeSplashImage {
    for (NSWindow *window in _windows) {
        NSView *contentView = [window contentView];

        if ([contentView isKindOfClass: [NSImageView class]])
            if ([[[(NSImageView *) contentView image] name]
                        isEqual: @"splash"]) {
                [window close];
                return;
            }
    }
}

// Another process (NSRunningApplication -hide, -unhide, -terminate) asks this application for the
// command with a libnotify notification named after this process, see _CGSSendProcessCommand().
// The requests are handled by the run loop, not in a block of the main dispatch queue: they run the application's
// handlers, whose exceptions -run reports, where libdispatch ends the process.
static NSApplication *processCommandsApplication;
static SEL processCommandActions[3];

static void processCommandPosted(void *context) {
    [processCommandsApplication performSelector: *(SEL *) context withObject: nil];
}

static void observeProcessCommands(NSApplication *application) {
    const struct {
        const char *prefix;
        SEL action;
    } commands[] = {
        {kCGSProcessHideNotificationPrefix, @selector(hide:)},
        {kCGSProcessUnhideNotificationPrefix, @selector(unhide:)},
        {kCGSProcessQuitNotificationPrefix, @selector(terminate:)},
    };

    for (size_t i = 0; i < sizeof(commands) / sizeof(commands[0]); i++) {
        char name[96];
        int token;

        snprintf(name, sizeof(name), "%s%d", commands[i].prefix, (int) getpid());
        // The token stays registered for the life of the process.
        processCommandsApplication = application;
        processCommandActions[i] = commands[i].action;
        _NSObserveNotifyNameOnMainRunLoop(name, processCommandPosted, &processCommandActions[i], &token);
    }
}

// An application that owns the menu bar while an application that is not regular (see
// -_publishActivation) has the focus is made active again when that application ends with the focus
// still on it, as macOS gives the activation back to the previous application when the front one quits.
// Without it the focus would stay on no application of ours, and the menu bar would be gone.
static pid_t yieldedTo;
static BOOL yieldedHasFocus;
#if __BLOCKS__
static dispatch_source_t yieldedSource;
#else
static CFSocketRef yieldedWatch;
#endif

static void stopWatchingYielded(void) {
#if __BLOCKS__
    if (yieldedSource != NULL) {
        dispatch_source_cancel(yieldedSource);
        dispatch_release(yieldedSource);
        yieldedSource = NULL;
    }
#else
    if (yieldedWatch != NULL) {
        CFSocketInvalidate(yieldedWatch);
        CFRelease(yieldedWatch);
        yieldedWatch = NULL;
    }
#endif
    yieldedTo = 0;
    yieldedHasFocus = NO;
}

static void yieldedProcessExited(void) {
    BOOL give = yieldedHasFocus && ![NSApp isActive];

    stopWatchingYielded();
    if (give)
        [NSApp activateIgnoringOtherApps: YES];
}

#if !__BLOCKS__
static void yieldedQueueReady(CFSocketRef watch, CFSocketCallBackType type, CFDataRef address, const void *data,
                              void *info) {
    struct kevent event;
    struct timespec now = {0, 0};

    if (kevent(CFSocketGetNative(watch), NULL, 0, &event, 1, &now) > 0)
        yieldedProcessExited();
    else
        CFSocketEnableCallBacks(watch, kCFSocketReadCallBack);
}

// Without libdispatch the exit of the process is a kqueue event, read on the main run loop. The kqueue is watched as
// a CFSocket, which closes it when it is invalidated: CoreFoundation's CFFileDescriptor is built on libdispatch.
static CFSocketRef watchProcessExit(pid_t pid) {
    struct kevent event;
    int queue = kqueue();

    if (queue < 0)
        return NULL;
    EV_SET(&event, pid, EVFILT_PROC, EV_ADD | EV_ONESHOT, NOTE_EXIT, 0, NULL);
    if (kevent(queue, &event, 1, NULL, 0, NULL) < 0) {
        close(queue);
        return NULL;
    }
    CFSocketRef watch = CFSocketCreateWithNative(NULL, queue, kCFSocketReadCallBack, yieldedQueueReady, NULL);
    if (watch == NULL) {
        close(queue);
        return NULL;
    }
    // read once per kevent check: the callback enables the next one
    CFSocketSetSocketFlags(watch, CFSocketGetSocketFlags(watch) & ~kCFSocketAutomaticallyReenableReadCallBack);
    CFRunLoopSourceRef source = CFSocketCreateRunLoopSource(NULL, watch, 0);
    if (source == NULL) {
        CFSocketInvalidate(watch);
        CFRelease(watch);
        return NULL;
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
    CFRelease(source);
    return watch;
}
#endif

// The front process or the menu bar owner changed.
static void followMenuBarOwnership(void) {
    pid_t owner = 0, front = 0;
    BOOL ownsBar = _CGSGetMenuBarOwnerProcess(&owner) == kCGErrorSuccess && owner == getpid();
    BOOL frontKnown = _CGSGetFrontProcess(&front) == kCGErrorSuccess;

    if (frontKnown && front == getpid()) {
        stopWatchingYielded();
        return;
    }
    // An application that is active without the focus in one of its windows gets no focus-out.
    if (frontKnown)
        [NSApp _systemFocusMovedToAnotherClient];
    if (ownsBar && frontKnown) {
        if (yieldedTo != front) {
            stopWatchingYielded();
            yieldedTo = front;
#if __BLOCKS__
            yieldedSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t) front,
                                                   DISPATCH_PROC_EXIT, dispatch_get_main_queue());
            if (yieldedSource == NULL) {
                yieldedTo = 0;
                return;
            }
            dispatch_source_set_event_handler(yieldedSource, ^{
                yieldedProcessExited();
            });
            dispatch_resume(yieldedSource);
#else
            yieldedWatch = watchProcessExit(front);
            if (yieldedWatch == NULL) {
                yieldedTo = 0;
                return;
            }
#endif
        }
        yieldedHasFocus = YES;
    } else if (frontKnown) {
        // Another application has the focus and owns the menu bar.
        stopWatchingYielded();
    } else {
        // Nobody known has the focus: it may have gone to another client of the display server.
        yieldedHasFocus = NO;
    }
}

#if __BLOCKS__
// Exceptions caught in a block of the main queue, until the run loop raises them again. Only the main thread uses these.
static NSMutableArray *caughtExceptions;
static CFRunLoopSourceRef caughtExceptionSource;

static void raiseCaughtException(void *info) {
    id exception = [[[caughtExceptions objectAtIndex: 0] retain] autorelease];

    [caughtExceptions removeObjectAtIndex: 0];
    if ([caughtExceptions count] != 0)
        CFRunLoopSourceSignal(caughtExceptionSource);
    @throw exception;
}

// libdispatch ends the process for an exception that leaves a block; -run reports one that comes from the run loop.
static void raiseLaterFromRunLoop(id exception) {
    if (caughtExceptionSource == NULL) {
        CFRunLoopSourceContext context = {.version = 0, .perform = raiseCaughtException};
        caughtExceptions = [NSMutableArray new];
        caughtExceptionSource = CFRunLoopSourceCreate(NULL, 0, &context);
        CFRunLoopAddSource(CFRunLoopGetMain(), caughtExceptionSource, kCFRunLoopCommonModes);
    }
    [caughtExceptions addObject: exception];
    CFRunLoopSourceSignal(caughtExceptionSource);
    CFRunLoopWakeUp(CFRunLoopGetMain());
}
#else
static void menuBarOwnershipChanged(void *context) {
    followMenuBarOwnership();
}
#endif

static void observeMenuBarOwnership(void) {
    int token;

    // The token stays registered for the life of the process.
#if __BLOCKS__
    // On the main queue, not from a run loop source as the commands: that changes the order to the window system's
    // events, and so whether the application resigns for a process that is in front for some milliseconds only.
    notify_register_dispatch(kCGSFrontProcessNotificationName, &token, dispatch_get_main_queue(),
                             ^(int ignored) {
                                 @try {
                                     followMenuBarOwnership(); // can resign, which runs the application's handlers
                                 } @catch (id exception) {
                                     raiseLaterFromRunLoop(exception);
                                 }
                             });
#else
    _NSObserveNotifyNameOnMainRunLoop(kCGSFrontProcessNotificationName, menuBarOwnershipChanged, NULL, &token);
#endif
}

// QUIRK: an application bundle is registered with LaunchServices while NSApplication starts, also
// when its executable was run directly instead of being opened through LaunchServices. Its
// declarations (document types, exported and imported types) are then known in every process; for
// example NSURLIsPackageKey is true for a directory with the extension of an exported type that
// conforms to com.apple.package, in the application and in other processes. A program that does
// not create NSApp is not registered. Not documented. Evidence: black-box observation on macOS
// 26.7.3 (tier 2) with a bundle declaring such a type: in the application, NSURLIsPackageKey is
// false before +sharedApplication and true after it; lsregister -dump lists the bundle from then on,
// and other processes get true; a Foundation-only executable of the same bundle changes nothing.
// LSRegisterURL is the public way to register, and works with whichever LaunchServices is loaded.
// Test: tests/appkit-launch-registration.m.
static void registerApplicationBundle(void) {
    NSString *path = [[NSBundle mainBundle] bundlePath];

    if ([[path pathExtension] caseInsensitiveCompare: @"app"] != NSOrderedSame)
        return;
    CFURLRef url = CFURLCreateWithFileSystemPath(NULL, (CFStringRef) path, kCFURLPOSIXPathStyle, true);
    if (url != NULL) {
        LSRegisterURL(url, false);
        CFRelease(url);
    }
}

- (instancetype) init {
    if (NSApp)
        NSAssert(!NSApp, @"NSApplication is a singleton");
    NSApp = self;
    if (_NSAppKitGlobalLock == nil)
        _NSAppKitGlobalLock = [[NSRecursiveLock alloc] init];
    // Before the connection to the window system: other processes send commands as soon as it is there, and one that is
    // sent before this process listens is lost.
    observeProcessCommands(self);
    NS_EXTRA(NSApplication, self)->_display = [[NSDisplay currentDisplay] retain];
    // An application connects to the window system as it starts, which is also what makes it
    // known as an application to other processes.
    (void) CGSMainConnectionID();
    _CGSSetProcessActivationPolicy((int) [self activationPolicy]);
    observeMenuBarOwnership();
    registerApplicationBundle();

    _windows = [NSMutableArray new];
    _mainMenu = nil;
    NS_EXTRA(NSApplication, self)->_servicesMenu = nil;
    NS_EXTRA(NSApplication, self)->_appleMenu = nil;
    NS_EXTRA(NSApplication, self)->_helpMenu = nil;
    NS_EXTRA(NSApplication, self)->_dockMenuOutlet = nil;

    NS_EXTRA(NSApplication, self)->_dockTile = [[NSDockTile alloc] initWithOwner: self];
    NS_EXTRA(NSApplication, self)->_modalStack = [NSMutableArray new];

    NS_EXTRA(NSApplication, self)->_lock = NSZoneMalloc(NULL, sizeof(pthread_mutex_t));

    CFRunLoopAddCommonMode(CFRunLoopGetCurrent(),
                           (CFStringRef) NSModalPanelRunLoopMode);
    CFRunLoopAddCommonMode(CFRunLoopGetCurrent(),
                           (CFStringRef) NSEventTrackingRunLoopMode);

    pthread_mutex_init(NS_EXTRA(NSApplication, self)->_lock, NULL);

    [[NSNotificationCenter defaultCenter]
            addObserver: self
               selector: @selector(_windowWillClose:)
                   name: NSWindowWillCloseNotification
                 object: nil];

    CFNotificationCenterRef distCenter = CFNotificationCenterGetDistributedCenter();
    if (distCenter != NULL) {
        CFNotificationCenterAddObserver(
            distCenter,
            (void *)self,
            _themeChangedNotificationCallback,
            CFSTR("AppleInterfaceThemeChangedNotification"),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );
        CFNotificationCenterAddObserver(
            distCenter,
            (void *)self,
            _themeChangedNotificationCallback,
            CFSTR("AppleColorPreferencesChangedNotification"),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );
    }
    [self _captureSystemAppearanceState];

    [self _showSplashImage];

    // The standard handlers of the events that open the application's URLs and documents. A handler that the
    // program installed before (a Carbon program that uses Navigation Services or another part of the toolkit
    // reaches here with its own) is kept: the program decides what these events do.
    _installStandardAppleEventHandler(self, @selector(_handleGetURLEvent:withReplyEvent:), kInternetEventClass, kAEGetURL);
    _installStandardAppleEventHandler(self, @selector(_handleOpenDocumentsEvent:withReplyEvent:), kCoreEventClass, kAEOpenDocuments);
    _installStandardAppleEventHandler(self, @selector(_handlePrintDocumentsEvent:withReplyEvent:), kCoreEventClass, kAEPrintDocuments);
    _installStandardAppleEventHandler(self, @selector(_handleOpenApplicationEvent:withReplyEvent:), kCoreEventClass, kAEOpenApplication);
    _installStandardAppleEventHandler(self, @selector(_handleReopenApplicationEvent:withReplyEvent:), kCoreEventClass, kAEReopenApplication);

    launchRunObserver = CFRunLoopObserverCreate(NULL, kCFRunLoopEntry | kCFRunLoopExit, true, 0, watchRunBeforeLaunch, NULL);
    CFRunLoopAddObserver(CFRunLoopGetMain(), launchRunObserver, kCFRunLoopCommonModes);

    return NSApp;
}

// Paths named by the direct object of an open or print documents event: a file URL or a list of them.
static NSArray *pathsOfDocumentsEvent(NSAppleEventDescriptor *event) {
    NSAppleEventDescriptor *object = [event paramDescriptorForKeyword: keyDirectObject];
    NSMutableArray *paths = [NSMutableArray array];
    NSInteger count = [object descriptorType] == typeAEList ? [object numberOfItems] : 1;

    if (object == nil)
        return paths;
    for (NSInteger i = 1; i <= count; i++) {
        NSAppleEventDescriptor *item =
                [object descriptorType] == typeAEList ? [object descriptorAtIndex: i] : object;
        NSString *string = nil;

        // Items are file URLs, text, or anything that coerces to a file URL (such as bookmark data).
        if ([item descriptorType] != typeUTF8Text)
            item = [item coerceToDescriptorType: typeFileURL];
        if (item != nil)
            string = [[[NSString alloc] initWithData: [item data] encoding: NSUTF8StringEncoding] autorelease];

        NSURL *url = string != nil ? [NSURL URLWithString: string] : nil;
        if ([url isFileURL] && [[url path] length] > 0)
            [paths addObject: [url path]];
    }
    return paths;
}

// Every launch receives one initial Apple Event: kAEOpenDocuments or kAEPrintDocuments when the
// application was started to open documents, kAEGetURL when it was started to open a URL, otherwise
// kAEOpenApplication, or kAEReopenApplication if that is what it was started with.
// -finishLaunching waits for it, handles it, and only then posts NSApplicationDidFinishLaunchingNotification.
enum {
    InitialEventNone,
    InitialEventOpenApplication,
    InitialEventOpenDocuments,
    InitialEventPrintDocuments,
    InitialEventOpenURLs,
    InitialEventReopenApplication
};

// How long -finishLaunching waits for the initial event. The event is expected to arrive; this
// only keeps an application running when nothing can send it.
#define INITIAL_EVENT_TIMEOUT 5.0

static int initialEventKind = InitialEventNone;     // an initial event that arrived before the wait began
static NSArray *initialEventPaths = nil;
static BOOL waitingForInitialEvent = NO;
static BOOL initialEventHandled = NO;
static BOOL launchComplete = NO;
static BOOL finishLaunchingDeferred = NO;
static BOOL argumentDocumentsOpened = NO;
static BOOL reopeningDelayed = NO;
static BOOL untitledFilePending = NO;

// QUIRK: launching is also done once the program's own handler of the initial event returned; the event does not reach
// the handlers below then, and nothing is opened for it. Not documented. Evidence: black-box observation on macOS
// 26.7.3 (tier 2) with handlers for open-application, reopen, documents and a URL.
// Test: tests/appkit-launch-own-event-handlers.m
// Until launching has finished, this pre-dispatch handler takes note of the event and passes it on. It is
// installed only while the main run loop runs and while -finishLaunching waits.
static AEEventID dispatchedInitialEvent = 0;
static AEEventHandlerUPP programPreDispatchHandler = NULL;

static OSErr noteInitialEvent(const AppleEvent *event, AppleEvent *reply, SRefCon refcon) {
    AEEventClass eventClass = 0;
    AEEventID eventID = 0;
    DescType type;
    Size size;
    static BOOL passingOn = NO;

    // A handler that the program installed over this one and that calls the one it replaced comes back here.
    if (passingOn)
        return errAEEventNotHandled;

    AEGetAttributePtr(event, keyEventClassAttr, typeType, &type, &eventClass, sizeof(eventClass), &size);
    AEGetAttributePtr(event, keyEventIDAttr, typeType, &type, &eventID, sizeof(eventID), &size);
    if (dispatchedInitialEvent == 0 &&
        ((eventClass == kInternetEventClass && eventID == kAEGetURL) ||
         (eventClass == kCoreEventClass &&
          (eventID == kAEOpenApplication || eventID == kAEReopenApplication ||
           eventID == kAEOpenDocuments || eventID == kAEPrintDocuments))))
        dispatchedInitialEvent = eventID;
    if (programPreDispatchHandler == NULL)
        return errAEEventNotHandled;
    passingOn = YES;
    OSErr result = programPreDispatchHandler(event, reply, refcon);
    passingOn = NO;
    return result;
}

static void startNotingInitialEvent(void) {
    AEEventHandlerUPP current = NULL;

    AEGetSpecialHandler(keyPreDispatch, &current, false);
    if (current != noteInitialEvent) {
        programPreDispatchHandler = current;
        AEInstallSpecialHandler(keyPreDispatch, noteInitialEvent, false);
    }
}

// A handler that the program installed meanwhile stays.
static void stopNotingInitialEvent(void) {
    AEEventHandlerUPP current = NULL;

    AEGetSpecialHandler(keyPreDispatch, &current, false);
    if (current == noteInitialEvent) {
        AERemoveSpecialHandler(keyPreDispatch, noteInitialEvent, false);
        if (programPreDispatchHandler != NULL)
            AEInstallSpecialHandler(keyPreDispatch, programPreDispatchHandler, false);
    }
}

// A program may take the event it was launched with before -finishLaunching, in an event loop of its own and
// with handlers of its own. The runs of the main run loop are therefore watched from the start, so that
// -finishLaunching does not wait for an event that has been handled already.
static void watchRunBeforeLaunch(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *info) {
    static int depth = 0;

    if (activity == kCFRunLoopEntry) {
        depth++;
        startNotingInitialEvent();
    } else if (depth > 0 && --depth == 0) {
        stopNotingInitialEvent();
    }
}

// Documents and URLs that arrive during launch after the initial event; opened when launching is done.
static NSMutableArray *pendingOpenFiles = nil;
static NSMutableArray *pendingOpenURLs = nil;

- (void) _launchEvent: (int) kind paths: (NSArray *) paths {
    if (initialEventHandled || (initialEventKind != InitialEventNone && !waitingForInitialEvent)) {
        if (kind == InitialEventOpenDocuments && [paths count] > 0) {
            if (pendingOpenFiles == nil)
                pendingOpenFiles = [[NSMutableArray alloc] init];
            [pendingOpenFiles addObjectsFromArray: paths];
        } else if (kind == InitialEventOpenURLs && [paths count] > 0) {
            if (pendingOpenURLs == nil)
                pendingOpenURLs = [[NSMutableArray alloc] init];
            [pendingOpenURLs addObjectsFromArray: paths];
        }
        return;
    }
    if (!waitingForInitialEvent) {
        initialEventKind = kind;
        initialEventPaths = [paths copy];
        return;
    }
    [self _handleInitialEvent: kind paths: paths];
}

// The documents of an open-documents event go to application:openURLs:, as file URLs, when the
// delegate implements it; application:openFile: and application:openFiles: are then not called
// (NSApplicationDelegate documentation). Documents named in argv are not an event: they go to
// openFile(s): (observed on macOS 26.7.3; tests/src/launch_documents_delivery.m in darling).
- (void) _openDocumentsOfEvent: (NSArray *) paths {
    if ([paths count] == 0)
        return;
    if ([_delegate respondsToSelector: @selector(application:openURLs:)]) {
        NSMutableArray *urls = [NSMutableArray arrayWithCapacity: [paths count]];
        for (NSString *path in paths)
            [urls addObject: [NSURL fileURLWithPath: path]];
        [self _openURLs: urls];
    } else
        [self _openFileNames: paths];
}

- (void) _handleOpenDocumentsEvent: (NSAppleEventDescriptor *) event
                    withReplyEvent: (NSAppleEventDescriptor *) reply {
    NSArray *paths = pathsOfDocumentsEvent(event);

    if (launchComplete) {
        [self _openDocumentsOfEvent: paths];
        return;
    }
    [self _launchEvent: InitialEventOpenDocuments paths: paths];
}

- (void) _printFileNames: (NSArray *) paths {
    if ([paths count] == 0)
        return;
    if ([_delegate respondsToSelector: @selector(application:
                                                  printFiles:withSettings:
                                              showPrintPanels:)]) {
        [_delegate application: self
                    printFiles: paths
                  withSettings: [NSDictionary dictionary]
               showPrintPanels: YES];
    } else if ([_delegate respondsToSelector: @selector(application:printFiles:)]) {
        [_delegate application: self printFiles: paths];
    } else if ([_delegate respondsToSelector: @selector(application:printFile:)]) {
        for (NSString *path in paths)
            [_delegate application: self printFile: path];
    }
}

- (void) _handlePrintDocumentsEvent: (NSAppleEventDescriptor *) event
                     withReplyEvent: (NSAppleEventDescriptor *) reply {
    NSArray *paths = pathsOfDocumentsEvent(event);

    if (launchComplete)
        [self _printFileNames: paths];
    else
        [self _launchEvent: InitialEventPrintDocuments paths: paths];
}

- (void) _openURLs: (NSArray *) urls {
    if ([urls count] > 0 && [_delegate respondsToSelector: @selector(application:openURLs:)])
        [_delegate application: self openURLs: urls];
}

- (void) _handleGetURLEvent: (NSAppleEventDescriptor *) event
             withReplyEvent: (NSAppleEventDescriptor *) reply
{
    NSAppleEventDescriptor *object = [event paramDescriptorForKeyword: keyDirectObject];
    NSMutableArray *urls = [NSMutableArray array];

    // The direct object is the URL's text, or a list of them.
    NSInteger count = [object descriptorType] == typeAEList ? [object numberOfItems] : 1;
    for (NSInteger i = 1; object != nil && i <= count; i++) {
        NSAppleEventDescriptor *item =
                [object descriptorType] == typeAEList ? [object descriptorAtIndex: i] : object;
        NSString *string = [item stringValue];
        NSURL *url = string != nil ? [NSURL URLWithString: string] : nil;

        if (url != nil)
            [urls addObject: url];
    }

    // A URL that launched the application is the launch's own event.
    if (launchComplete)
        [self _openURLs: urls];
    else
        [self _launchEvent: InitialEventOpenURLs paths: urls];
}

- (void) _handleOpenApplicationEvent: (NSAppleEventDescriptor *) event
                      withReplyEvent: (NSAppleEventDescriptor *) reply {
    // Only the launch's own event matters; an application that is running is already open.
    if (!launchComplete)
        [self _launchEvent: InitialEventOpenApplication paths: nil];
}

- (void) _handleReopenApplicationEvent: (NSAppleEventDescriptor *) event
                        withReplyEvent: (NSAppleEventDescriptor *) reply {
    if (launchComplete)
        [self _handleReopen];
    else
        [self _launchEvent: InitialEventReopenApplication paths: nil];
}

- (void) _handleReopen {
    BOOL hasVisibleWindows = NO;
    for (NSWindow *window in _windows)
        if ([window isVisible] && !([window styleMask] & NSAppKitPrivateWindow))
            hasVisibleWindows = YES;

    BOOL handle = YES;
    if ([_delegate respondsToSelector: @selector(applicationShouldHandleReopen:
                                                               hasVisibleWindows:)])
        handle = [_delegate applicationShouldHandleReopen: self
                                        hasVisibleWindows: hasVisibleWindows];
    if (handle && !hasVisibleWindows)
        [self _openUntitledFileIfNeeded];
}

- (NSGraphicsContext *) context {
    NSUnimplementedMethod();
    return nil;
}

- delegate {
    return _delegate;
}

- (NSArray *) windows {
    return _windows;
}

// Window numbers come from CGWindow's registry, so look the number up there.
// Asking every window for its number instead would create a platform window
// for each window that doesn't have one yet, now on every mouse event too.
- (NSWindow *) windowWithWindowNumber: (NSInteger) number {
    NSWindow *window = [[CGWindow windowWithWindowNumber: number] delegate];

    if (window == nil)
        return nil;
    // Windows of the framework's own (not listed in -windows) still get the
    // events that land on them.
    if ([_windows indexOfObjectIdenticalTo: window] == NSNotFound &&
        !([window styleMask] & NSAppKitPrivateWindow))
        return nil;
    return window;
}

// Private. The argument is an NSInteger (type encoding q on 64-bit, i on i386, observed on
// macOS 26.7.3 and 10.14.4). AppKit-hosting frameworks (Mac Catalyst) ask the application which
// window owns a rendering context id. Cocotron has no per-window context ids:
// -contextID is the process's one CGS connection id, a counter apart from window
// numbers, so no id can be mapped to a window honestly. Answering with the window
// of the same number would return a wrong window for a caller's context id, so
// no window is ever found.
- (NSWindow *) _findWindowUsingContextID: (NSInteger) contextID {
    return nil;
}

- (NSMenu *) mainMenu {
    return _mainMenu;
}

- (NSMenu *) menu {
    return [self mainMenu];
}

- (NSMenu *) windowsMenu {
    if (NS_EXTRA(NSApplication, self)->_windowsMenu == nil) {
        NS_EXTRA(NSApplication, self)->_windowsMenu = [[NSApp mainMenu] _menuWithName: @"_NSWindowsMenu"];
        NSMenuItem *lastItem = [[NS_EXTRA(NSApplication, self)->_windowsMenu itemArray] lastObject];
        if (NS_EXTRA(NSApplication, self)->_windowsMenu && ![lastItem isSeparatorItem])
            [NS_EXTRA(NSApplication, self)->_windowsMenu addItem: [NSMenuItem separatorItem]];
    }

    return NS_EXTRA(NSApplication, self)->_windowsMenu;
}

+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key {
    if ([key isEqualToString: @"mainWindow"] || [key isEqualToString: @"keyWindow"]) {
        return NO;
    }
    return [super automaticallyNotifiesObserversForKey: key];
}

- (NSWindow *) mainWindow {
    return _mainWindow;
}

- (void) _setMainWindow: (NSWindow *) window {
    if (_mainWindow == window) {
        return;
    }

    // Explicit retain/release keeps temporary references scoped so callers like
    // -_checkForReleasedWindows still observe the original retainCount afterwards.
    NSWindow *previous = [_mainWindow retain];
    NSWindow *next = [window retain];

    [self willChangeValueForKey: @"mainWindow"];
    [previous willChangeValueForKey: @"mainWindow"];
    [next willChangeValueForKey: @"mainWindow"];
    _mainWindow = window;
    [next didChangeValueForKey: @"mainWindow"];
    [previous didChangeValueForKey: @"mainWindow"];
    [self didChangeValueForKey: @"mainWindow"];

    [next release];
    [previous release];
}

- (NSWindow *) keyWindow {
    return _keyWindow;
}

// The windows that have the status, whatever an application that overrides -keyWindow or -mainWindow answers.
- (NSWindow *) _windowWithKeyStatus {
    return _keyWindow;
}

- (NSWindow *) _windowWithMainStatus {
    return _mainWindow;
}

// The cursor that the most recent cursor update of a cursor rectangle (-[NSView addCursorRect:cursor:]) set.
static NSCursor *cursorRectCursor = nil;

// Private AppKit method that WebKit sends before it sets the cursor for the content under the pointer. Same answers
// as macOS 26.7.3 (black box): nil until the pointer has entered a cursor rectangle, then that rectangle's cursor,
// which stays after the pointer left the rectangle or the window.
- (NSCursor *) _cursorRectCursor {
    return cursorRectCursor;
}

- (void) _setCursorRectCursor: (NSCursor *) cursor {
    [cursor retain];
    [cursorRectCursor release];
    cursorRectCursor = cursor;
}

- (void) _setKeyWindow: (NSWindow *) window {
    if (_keyWindow == window) {
        return;
    }

    NSWindow *previous = [_keyWindow retain];
    NSWindow *next = [window retain];

    [self willChangeValueForKey: @"keyWindow"];
    [previous willChangeValueForKey: @"keyWindow"];
    [next willChangeValueForKey: @"keyWindow"];
    _keyWindow = window;
    [next didChangeValueForKey: @"keyWindow"];
    [previous didChangeValueForKey: @"keyWindow"];
    [self didChangeValueForKey: @"keyWindow"];

    [next release];
    [previous release];
    [self _updateSecureEventInput];
}

// Secure event input is on while a secure text field has the keyboard (Apple's Technical Note TN2150).
- (void) _updateSecureEventInput {
    static BOOL focused;
    // A panel can have the keyboard while the application is not active.
    BOOL keyboard = [self isActive] || [_keyWindow _isActive];
    BOOL now = keyboard && [[_keyWindow _currentFirstResponder] isKindOfClass: [NSSecureTextView class]];

    if (now != focused) {
        focused = now;
        _CGSSetSecureTextFieldFocused(now);
    }
}

// The icon of the main bundle, named by CFBundleIconFile (the name may leave out the .icns extension).
// Without an image set by the application, this is the application icon.
- (NSImage *) _bundleApplicationIconImage {
    NSString *name = [[[NSBundle mainBundle] infoDictionary] objectForKey: @"CFBundleIconFile"];
    if (![name isKindOfClass: [NSString class]] || [name length] == 0)
        return nil;

    if ([[name pathExtension] length] == 0)
        name = [name stringByAppendingPathExtension: @"icns"];
    return [NSImage imageNamed: name];
}

- (NSImage *) applicationIconImage {
    NSImage *image = NS_EXTRA(NSApplication, self)->_applicationIconImage;

    return image != nil ? image : [self _bundleApplicationIconImage];
}

// Whether the main bundle declares an application without a Dock presence (LSUIElement or LSBackgroundOnly).
static BOOL bundleIsFaceless(NSDictionary *info) {
    for (NSString *key in [NSArray arrayWithObjects: @"LSUIElement", @"LSBackgroundOnly", nil]) {
        id value = [info objectForKey: key];
        if ([value respondsToSelector: @selector(boolValue)] && [value boolValue])
            return YES;
    }
    return NO;
}

// Whether a directory is an application bundle, judged by its contents and not by its name: it has
// Contents/Info.plist that declares package type APPL or, with no package type, an executable that is in
// Contents/MacOS.
static NSBundle *applicationBundleAtPath(NSString *path) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath: [path stringByAppendingPathComponent: @"Contents/Info.plist"]])
        return nil;
    NSBundle *bundle = [NSBundle bundleWithPath: path];
    NSDictionary *info = [bundle infoDictionary];
    id type = [info objectForKey: @"CFBundlePackageType"];
    if ([type isKindOfClass: [NSString class]])
        return [type isEqualToString: @"APPL"] ? bundle : nil;
    id executable = [info objectForKey: @"CFBundleExecutable"];
    if ([executable isKindOfClass: [NSString class]] && [executable length] > 0 &&
        [fm fileExistsAtPath: [[path stringByAppendingPathComponent: @"Contents/MacOS"]
                                  stringByAppendingPathComponent: executable]])
        return bundle;
    return nil;
}

// The icon file of an application bundle, from its CFBundleIconFile (the extension may be left out).
static NSImage *iconOfApplicationBundle(NSBundle *bundle) {
    NSString *name = [[bundle infoDictionary] objectForKey: @"CFBundleIconFile"];
    if (![name isKindOfClass: [NSString class]] || [name length] == 0)
        return nil;
    if ([[name pathExtension] length] == 0)
        name = [name stringByAppendingPathExtension: @"icns"];
    NSString *path = [[bundle resourcePath] stringByAppendingPathComponent: name];
    return [[[NSImage alloc] initWithContentsOfFile: path] autorelease];
}

// The image the window system gets for this application's windows (title bars, task managers): the
// application icon, and for a faceless helper without an icon of its own, the icon of the application
// bundle it is nested in (an application bundle is recognised by its contents, not by a .app name).
//
// This is a presentation mapping of the window-system backends, not a change of what the application
// can observe: -applicationIconImage, NSRunningApplication and NSWorkspace give such a helper the
// generic application icon, as macOS does. macOS windows carry no icon of their own; the user meets an
// application in the Dock and the application switcher, where a faceless helper never shows and the
// application that contains (and started) it does. Other window systems show a per-window icon, and the
// helper window would be shown with a default one, so it takes the nearest enclosing application's
// icon. An image set with -setApplicationIconImage: always wins.
- (NSImage *) _windowApplicationIconImage {
    NSImage *image = [self applicationIconImage];
    if (image != nil)
        return image;
    NSBundle *main = [NSBundle mainBundle];
    if (!bundleIsFaceless([main infoDictionary]))
        return nil;
    NSString *directory = [[main bundlePath] stringByDeletingLastPathComponent];
    while ([directory length] > 1) {
        NSBundle *enclosing = applicationBundleAtPath(directory);
        if (enclosing != nil) {
            image = iconOfApplicationBundle(enclosing);
            if (image != nil)
                return image;
        }
        directory = [directory stringByDeletingLastPathComponent];
    }
    return nil;
}

// Documented as "whether your application should suppress HDR content based on established policy"
// (https://developer.apple.com/documentation/appkit/nsapplication/applicationshouldsuppresshighdynamicrangecontent).
// Darling has no HDR display and posts no begin/end suppression notification, so the policy never asks for it.
- (BOOL) applicationShouldSuppressHighDynamicRangeContent {
    return NO;
}

// QUIRK: SwiftUI's environment setup sends this shorter, undocumented name to the application (seen at run time
// on Xcode's IDEApplication, darlinghq/darling#1733); it is taken to mean the documented property.
- (BOOL) applicationShouldSuppressHDRContent {
    return [self applicationShouldSuppressHighDynamicRangeContent];
}

- (BOOL) isActiveExcludingWindow: (NSWindow *) exclude {
    int count = [_windows count];

    while (--count >= 0) {
        NSWindow *check = [_windows objectAtIndex: count];

        if (check == exclude)
            continue;

        // A nonactivating panel with the focus keeps an active application active, and does not activate one.
        if ([check _isActive] && (NS_EXTRA(NSApplication, self)->_isActive || ![check _isNonactivatingPanel]))
            return YES;
    }

    return NO;
}

// The application is active from the end of launching, and while one of its
// windows has the input focus. Having a visible window is not required.
- (BOOL) isActive {
    return NS_EXTRA(NSApplication, self)->_isActive || [self isActiveExcludingWindow: nil];
}

// Tells the other processes that this application owns the menu bar from now on, if it is a
// regular application.
// QUIRK: an application that is not regular (LSUIElement, LSBackgroundOnly or set to the accessory
// or prohibited policy) that becomes active does not take the menu bar over: the application that
// had it keeps it, and its menu stays in the menu bar, although it is no longer the active one.
// Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2): after such a helper's
// window became key and main (frontmostApplication was the helper, the regular application had
// resigned), NSWorkspace.menuBarOwningApplication stayed the regular application until the helper
// quit.
// Test: tests/appkit-global-menu/run-*-menu-style.py ("owner" cases).
- (void) _publishActivation {
    if ([self activationPolicy] == NSApplicationActivationPolicyRegular)
        _CGSSetMenuBarOwnerProcess(getpid());
}

// Becomes the active application, posting the notifications, unless it is
// already active.
- (void) _becomeActive {
    if ([self isActive])
        return;

    // An application that activates is the front application, even if none of its windows can have
    // the focus, and a regular one owns the menu bar then. A prohibited one (see -[NSRunningApplication
    // activationPolicy]) is neither: its windows have the focus, but it is not what the system calls
    // the front application.
    if ([self activationPolicy] != NSApplicationActivationPolicyProhibited) {
        _CGSSetFrontProcess(getpid());
        [self _publishActivation];
    }

    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSApplicationWillBecomeActiveNotification
                          object: self];
    NS_EXTRA(NSApplication, self)->_isActive = YES;
    [self _updateSecureEventInput];
    [_windows makeObjectsPerformSelector: @selector(_updateLevelForActivation)];
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSApplicationDidBecomeActiveNotification
                          object: self];
    [_windows makeObjectsPerformSelector: @selector(_invalidateTrackingAreas)];
    [self _checkForAppActivation];
}

// Private, required by Mac Catalyst frameworks and not documented. The name
// asks the same question as the public -isActive.
- (BOOL) _isActiveApp {
    return [self isActive];
}

- (BOOL) isHidden {
    return NS_EXTRA(NSApplication, self)->_isHidden;
}

// Visible when any of the application's windows is visible, which the documentation allows
// (visible means at least part of some window can be seen): a window counts when its own
// occlusionState says so, so one the window system reports as unseen does not. A hidden
// application has no visible window.
- (NSApplicationOcclusionState) occlusionState {
    if (NS_EXTRA(NSApplication, self)->_isHidden)
        return 0;
    for (NSWindow *window in [[_windows copy] autorelease]) {
        if ([window occlusionState] & NSWindowOcclusionStateVisible)
            return NSApplicationOcclusionStateVisible;
    }
    return 0;
}

// Called wherever something -occlusionState depends on may have changed (a window's occlusion
// state, hiding, unhiding, the window list): posts the notification when the state differs from
// the one last reported.
- (void) _updateOcclusionState {
    NSApplicationOcclusionState state = [self occlusionState];
    if (state == NS_EXTRA(NSApplication, self)->_occlusionState)
        return;
    NS_EXTRA(NSApplication, self)->_occlusionState = state;
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSApplicationDidChangeOcclusionStateNotification
                          object: self];
}

- (BOOL) isRunning {
    return _running;
}

// Private AppKit method that Apple frameworks look up on NSApplication and
// require to exist (Mac Catalyst apps such as Stocks and Clock raise
// NSInternalInconsistencyException without it). It posts the application
// launch signpost, a diagnostics-only event, and Darling has no signpost
// backend, so this deliberately does nothing.
- (void) _emitApplicationLaunchSignpost {
}

// Private AppKit query that apps send to their NSApplication subclass (seen
// from Screen Sharing's SSApplication). Apple documents it nowhere. It is
// taken to be the event mask of gesture events the application can receive,
// so it answers the documented masks of the gesture event types Cocotron's
// backends produce, magnify and rotate.
- (NSEventMask) gestureEventMask {
    return NSEventMaskMagnify | NSEventMaskRotate;
}

// Full keyboard access is on when the user lets the keyboard move the focus between all controls.
// QUIRK: the AppleKeyboardUIMode global default holds it: 0 moves the focus between text boxes and
// lists only, 2 and 3 between all controls (the Keyboard pane of System Preferences writes 3).
// Evidence: independent public sources give `defaults write -g AppleKeyboardUIMode -int 3` as "full
// keyboard access for all controls" (tier 4): https://eclecticlight.co/2019/08/15/global-defaults-in-macos-mojave
// (lists it with 2 as the normal value), https://community.jamf.com/t5/jamf-pro/script-to-enable-keyboard-gt-shortcuts-gt-full-keyboard-access/td-p/165672
// (reported working on Mojave). Apple's own page only describes the setting in the Keyboard pane
// (https://support.apple.com/guide/mac-help/mchlc06d1059); the documented property only says whether
// full keyboard access is on. Test: tests/appkit-full-keyboard-access.m (test_quirk_keyboard_ui_mode)
- (BOOL) isFullKeyboardAccessEnabled {
    CFPreferencesAppSynchronize(kCFPreferencesAnyApplication);
    CFPropertyListRef value = CFPreferencesCopyAppValue(CFSTR("AppleKeyboardUIMode"), kCFPreferencesCurrentApplication);
    BOOL enabled = NO;
    int mode;

    if (value != NULL) {
        if (CFGetTypeID(value) == CFNumberGetTypeID() && CFNumberGetValue(value, kCFNumberIntType, &mode))
            enabled = (mode & 2) != 0;
        else if (CFGetTypeID(value) == CFStringGetTypeID())
            enabled = (CFStringGetIntValue(value) & 2) != 0;
        CFRelease(value);
    }
    return enabled;
}

- (NSAppearance *) appearance {
    return _appearance;
}

+ (NSSet *) keyPathsForValuesAffectingEffectiveAppearance {
    return [NSSet setWithObject: @"appearance"];
}

// Deriving the system appearance reads defaults and the Info.plist and runs for every dynamic colour, so it is
// kept until an input may have changed; the generation keeps a derivation racing an invalidation from being stored.
// A change that posts nothing (a write by another process, which NSUserDefaults only picks up on its 30 s
// synchronize timer) is seen once the kept appearance is older than 30 s, so within about 60 s of the write.
static const CFTimeInterval s_systemAppearanceLifetime = 30;
static pthread_mutex_t s_systemAppearanceLock = PTHREAD_MUTEX_INITIALIZER;
static NSAppearance *s_systemAppearance;
static CFAbsoluteTime s_systemAppearanceDerivedAt;
static NSUInteger s_systemAppearanceGeneration;
static BOOL s_systemAppearanceObserving;

static void invalidateSystemAppearance(void) {
    pthread_mutex_lock(&s_systemAppearanceLock);
    [s_systemAppearance release];
    s_systemAppearance = nil;
    s_systemAppearanceGeneration++;
    pthread_mutex_unlock(&s_systemAppearanceLock);
}

- (void) setAppearance: (NSAppearance *) appearance {
    if (_appearance == appearance)
        return;
    NSArray *windows = [[self windows] copy];

    // The application's own effectiveAppearance observers are told through the dependency on appearance
    // (+keyPathsForValuesAffectingEffectiveAppearance), so it is not announced a second time here.
    // Windows that have an appearance of their own report it too (macOS 10.14.4 and 26.7.3 did for a window on screen).
    for (NSWindow *window in windows)
        [window willChangeValueForKey: @"effectiveAppearance"];
    appearance = [appearance retain];
    [_appearance release];
    _appearance = appearance;
    for (NSWindow *window in windows) {
        [window didChangeValueForKey: @"effectiveAppearance"];
        if ([window appearance] == nil)
            [window _effectiveAppearanceDidChange];
    }
    [windows release];
}

// Records the appearance, accent, highlight and contrast in effect, as the reference for later changes.
- (void) _captureSystemAppearanceState {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

    s_lastAccent = _NSAccentCodeFromDefaults();
    [s_lastHighlight release];
    s_lastHighlight = [[defaults objectForKey: @"AppleHighlightColor"] retain];
    [s_lastEffectiveAppearanceName release];
    s_lastEffectiveAppearanceName = [[[self effectiveAppearance] name] copy];
    s_lastIncreaseContrast = NSAccessibilityDisplayShouldIncreaseContrast();
}

- (void) _systemAppearanceDidChange {
    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
    CFPreferencesAppSynchronize(kCFPreferencesAnyApplication);
    CFPreferencesAppSynchronize(CFSTR("com.apple.universalaccess"));
    [[NSUserDefaults standardUserDefaults] synchronize];
    invalidateSystemAppearance();

    [NSMenuBarController systemAppearanceDidChange];

    BOOL contrast = NSAccessibilityDisplayShouldIncreaseContrast();
    BOOL contrastChanged = (contrast != s_lastIncreaseContrast);
    s_lastIncreaseContrast = contrast;
    if (contrastChanged) {
        [[[NSWorkspace sharedWorkspace] notificationCenter]
                postNotificationName: NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification
                              object: [NSWorkspace sharedWorkspace]];
    }

    NSInteger currentAccent = _NSAccentCodeFromDefaults();
    id currentHighlight = [[NSUserDefaults standardUserDefaults] objectForKey: @"AppleHighlightColor"];
    BOOL colorsChanged = NO;
    if (currentAccent != s_lastAccent) {
        colorsChanged = YES;
    }
    if ((currentHighlight != nil || s_lastHighlight != nil) && ![currentHighlight isEqual: s_lastHighlight]) {
        colorsChanged = YES;
    }
    s_lastAccent = currentAccent;
    [s_lastHighlight release];
    s_lastHighlight = [currentHighlight retain];

    if (colorsChanged) {
        [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
    }

    NSAppearance *newAppAppearance = [self effectiveAppearance];
    NSAppearanceName newName = [newAppAppearance name];
    BOOL appAppearanceChanged = (_appearance == nil && (![newName isEqualToString: s_lastEffectiveAppearanceName]));
    if (appAppearanceChanged) {
        [s_lastEffectiveAppearanceName release];
        s_lastEffectiveAppearanceName = [newName copy];
    }

    if (appAppearanceChanged) {
        [self willChangeValueForKey: @"effectiveAppearance"];
        [self didChangeValueForKey: @"effectiveAppearance"];
    }

    if (appAppearanceChanged || colorsChanged || contrastChanged) {
        NSArray *windows = [[self windows] copy];
        for (NSWindow *window in windows) {
            BOOL windowHasExplicitAppearance = ([window appearance] != nil);
            if (appAppearanceChanged && !windowHasExplicitAppearance) {
                [window willChangeValueForKey: @"effectiveAppearance"];
                [window didChangeValueForKey: @"effectiveAppearance"];
            }
            if (appAppearanceChanged && !windowHasExplicitAppearance)
                [window _effectiveAppearanceDidChange];
            else
                [[window contentView] setNeedsDisplay: YES];
        }
        [windows release];
    }
}

// Without an explicit appearance the application follows the system one,
// derived from AppleInterfaceStyle.
- (NSAppearance *) effectiveAppearance {
    if (_appearance != nil)
        return _appearance;

    pthread_mutex_lock(&s_systemAppearanceLock);
    BOOL startObserving = !s_systemAppearanceObserving;
    s_systemAppearanceObserving = YES;
    pthread_mutex_unlock(&s_systemAppearanceLock);
    if (startObserving)
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(_userDefaultsDidChangeForAppearance:)
                                                     name: NSUserDefaultsDidChangeNotification
                                                   object: nil];

    pthread_mutex_lock(&s_systemAppearanceLock);
    NSAppearance *cached = nil;
    if (CFAbsoluteTimeGetCurrent() - s_systemAppearanceDerivedAt < s_systemAppearanceLifetime)
        cached = [[s_systemAppearance retain] autorelease];
    NSUInteger generation = s_systemAppearanceGeneration;
    pthread_mutex_unlock(&s_systemAppearanceLock);
    if (cached != nil)
        return cached;

    NSAppearance *derived = [self _deriveSystemAppearance];
    pthread_mutex_lock(&s_systemAppearanceLock);
    if (generation == s_systemAppearanceGeneration) {
        [s_systemAppearance release];
        s_systemAppearance = [derived retain];
        s_systemAppearanceDerivedAt = CFAbsoluteTimeGetCurrent();
    }
    pthread_mutex_unlock(&s_systemAppearanceLock);
    return derived;
}

- (void) _userDefaultsDidChangeForAppearance: (NSNotification *) note {
    invalidateSystemAppearance();
}

- (NSAppearance *) _deriveSystemAppearance {
    // Applications linked against an SDK before 10.14 keep the Aqua appearance, as Apple documents for Dark
    // Mode (https://developer.apple.com/documentation/appkit/choosing-a-specific-appearance-for-your-macos-app).
    // This is not observed black-box here (the ssh sessions of the Macs have no window server session).
    // Test: tests/appkit-appearance-theme.m
    uint32_t sdk = dyld_get_program_sdk_version();
    if (sdk != 0 && sdk < 0x000A0E00) {
        return [NSAppearance appearanceNamed: NSAppearanceNameAqua];
    }

    // QUIRK: NSRequiresAquaSystemAppearance forces Aqua when it is an Info.plist key, as Apple documents (same page),
    // and also when it is a user default (`defaults write <bundle id> NSRequiresAquaSystemAppearance -bool YES`),
    // which the documentation does not say.
    // Evidence: widely reported Mojave behaviour (tier 4); the Info.plist key is documented.
    // Test: tests/appkit-appearance-theme.m
    id reqAqua = [[NSUserDefaults standardUserDefaults] objectForKey: @"NSRequiresAquaSystemAppearance"];
    if (reqAqua == nil) {
        reqAqua = [[NSBundle mainBundle] objectForInfoDictionaryKey: @"NSRequiresAquaSystemAppearance"];
    }
    if (reqAqua != nil && [reqAqua boolValue]) {
        return [NSAppearance appearanceNamed: NSAppearanceNameAqua];
    }

    return [self _interfaceStyleAppearance];
}

// The appearance the user chose for the system, whatever the application supports.
- (NSAppearance *) _interfaceStyleAppearance {
    // QUIRK: AppleInterfaceStyle in the global domain is "Dark" in dark mode and absent in light mode.
    // Evidence: widely reported (tier 4), for example `defaults read -g AppleInterfaceStyle` in
    // https://gist.github.com/jerblack/869a303d1a604171bf8f00bbbefa59c2 and
    // https://samasaur1.github.io/blog/terminal-apps-respecting-system-dark-mode.
    // Test: tests/appkit-appearance-theme.m
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *style = [defaults stringForKey: @"AppleInterfaceStyle"];
    if (style != nil && [style isEqualToString: @"Dark"]) {
        return [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua];
    }
    return [NSAppearance appearanceNamed: NSAppearanceNameAqua];
}

- (NSWindow *) makeWindowsPerform: (SEL) selector inOrder: (BOOL) inOrder {
    NSUnimplementedMethod();
    return nil;
}

- (void) miniaturizeAll: sender {
    int count = [_windows count];

    while (--count >= 0)
        [[_windows objectAtIndex: count] miniaturize: sender];
}

// Private, required by Mac Catalyst frameworks and not documented. It restores one minimized
// window, as a click on the application's Dock tile does: the first miniaturized window in
// -orderedWindows order, and none when no window is miniaturized. It returns nothing (type
// encoding v on macOS 10.14.4 and 26.7.3, where a probe with real windows restored the first
// miniaturized one in -orderedWindows order on each call). Test: appkit-application-catalyst-methods.
- (void) _restoreMiniaturizedWindow {
    for (NSWindow *window in [self orderedWindows]) {
        if ([window isMiniaturized]) {
            [window deminiaturize: nil];
            return;
        }
    }
}

- (NSArray *) orderedDocuments {
    NSMutableArray *result = [NSMutableArray array];
    NSArray *orderedWindows = [self orderedWindows];

    for (NSWindow *checkWindow in orderedWindows) {
        NSDocument *checkDocument = [[checkWindow windowController] document];

        if (checkDocument != nil)
            [result addObject: checkDocument];
    }

    return result;
}

static BOOL windowCountsInOrderedWindows(NSWindow *window) {
    return window != nil && ![window isKindOfClass: [NSPanel class]] &&
           !([window styleMask] & NSAppKitPrivateWindow) &&
           ![window isKindOfClass: [NSToolTipWindow class]] &&
           ![window isKindOfClass: NSClassFromString(@"NSWindowDragImageWindow")];
}

// The program's windows, front to back, without panels (documented).
// QUIRK: windows of the private style (NSAppKitPrivateWindow: the menu bar window, the image cache windows) and
// internal helper windows are left out, so every window listed here is also listed by -windows. Not documented.
// Evidence (tier 2, black-box probe of the public API on macOS 10.14.4 and 26.7.3): with an ordinary window, a
// utility panel, a borderless window and an open popup menu, -orderedWindows lists the two non-panel windows only,
// and every window it lists is also in -windows; panels and the application's own helper windows are never in it.
// Test: appkit-ordered-windows-excludes-private-windows, appkit-ordered-windows-includes-unshown.
// QUIRK: the non-panel windows that are not on screen (never ordered in, ordered out, miniaturized, or closed
// without being released) are listed too, after the windows on screen, in the order -windows has them. Not
// documented. Evidence (tier 2, black-box probe of the public API on macOS 10.14.4 and 26.7.3): a window made with
// defer:YES and never shown is listed behind the shown ones; an ordered-out window moves behind them; four windows
// that are all off screen are listed in creation order. macOS 26.7.3 keeps a miniaturized window ahead of the
// off-screen ones, 10.14.4 lists it with them; the older behaviour is followed.
// Test: tests/appkit-ordered-windows-includes-unshown.m
- (NSArray *) orderedWindows {
    NSMutableArray *result = [NSMutableArray array];
    NSArray *numbers = [NS_EXTRA(NSApplication, self)->_display orderedWindowNumbers];

    for (NSNumber *number in numbers) {
        NSWindow *window = [self windowWithWindowNumber: [number integerValue]];

        if (windowCountsInOrderedWindows(window) && [window isVisible] && ![window isMiniaturized])
            [result addObject: window];
    }

    for (NSWindow *window in _windows) {
        if (windowCountsInOrderedWindows(window) &&
            [result indexOfObjectIdenticalTo: window] == NSNotFound)
            [result addObject: window];
    }

    return result;
}

// Private, required by Mac Catalyst frameworks and not documented. The
// window-cycling command (Cmd-` and Shift-Cmd-`). -orderedWindows is front to
// back and activating a window moves it to the front, so cycling by position
// next to the key window would only alternate between two windows. Forward
// makes the backmost window key and frontmost, which visits every window in
// turn; reversed sends the key window to the back and makes the window that is
// then frontmost key. Only visible, not miniaturized windows that can become
// key take part; panels are left out because -orderedWindows leaves them out.
// With no candidate nothing happens. Limit: -orderBack: does nothing on Wayland
// (WaylandWindow only ensures the window is mapped), so there reversed cycling
// alternates between the top two windows; the X11 backend stacks as modelled.
- (void) _cycleWindowsReversed: (BOOL) reversed {
    NSMutableArray *candidates = [NSMutableArray array];

    for (NSWindow *window in [self orderedWindows]) {
        if ([window isVisible] && ![window isMiniaturized] &&
            [window canBecomeKeyWindow])
            [candidates addObject: window];
    }

    NSWindow *key = [self keyWindow];
    NSWindow *target = nil;

    if (!reversed) {
        target = [candidates lastObject];
    } else {
        for (NSWindow *window in candidates) {
            if (window != key) {
                target = window;
                break;
            }
        }
        if (target != nil && [candidates indexOfObjectIdenticalTo: key] != NSNotFound)
            [key orderBack: nil];
    }

    if (target != nil && target != key)
        [target makeKeyAndOrderFront: nil];
}

// Private, required by Mac Catalyst frameworks and not documented. Cocotron has
// no debug menu to add, so this does nothing; the main menu is never modified.
- (void) _addDebugMenuIfNeeded {
}

- (void) preventWindowOrdering {
    NSUnimplementedMethod();
}

// The delegate is an observer of the application's notifications for the methods it implements.
static void applicationDelegateNotifications(NSDelegateNotification notes[16]) {
    NSDelegateNotification table[] = {
        {NSApplicationWillFinishLaunchingNotification, @selector(applicationWillFinishLaunching:)},
        {NSApplicationDidFinishLaunchingNotification, @selector(applicationDidFinishLaunching:)},
        {NSApplicationWillBecomeActiveNotification, @selector(applicationWillBecomeActive:)},
        {NSApplicationDidBecomeActiveNotification, @selector(applicationDidBecomeActive:)},
        {NSApplicationWillResignActiveNotification, @selector(applicationWillResignActive:)},
        {NSApplicationDidResignActiveNotification, @selector(applicationDidResignActive:)},
        {NSApplicationWillHideNotification, @selector(applicationWillHide:)},
        {NSApplicationDidHideNotification, @selector(applicationDidHide:)},
        {NSApplicationWillUnhideNotification, @selector(applicationWillUnhide:)},
        {NSApplicationDidUnhideNotification, @selector(applicationDidUnhide:)},
        {NSApplicationWillUpdateNotification, @selector(applicationWillUpdate:)},
        {NSApplicationDidUpdateNotification, @selector(applicationDidUpdate:)},
        {NSApplicationWillTerminateNotification, @selector(applicationWillTerminate:)},
        {NSApplicationDidChangeScreenParametersNotification, @selector(applicationDidChangeScreenParameters:)},
        {NSApplicationDidChangeOcclusionStateNotification, @selector(applicationDidChangeOcclusionState:)},
        {nil, NULL}};
    memcpy(notes, table, sizeof table);
}

- (void) unregisterDelegate {
    NSDelegateNotification notes[16];

    applicationDelegateNotifications(notes);
    NSDelegateNotificationsRemove(_delegate, self, notes);
}

- (void) registerDelegate {
    NSDelegateNotification notes[16];

    applicationDelegateNotifications(notes);
    NSDelegateNotificationsAdd(_delegate, self, notes);
}

- (void) setDelegate: delegate {
    [self unregisterDelegate];
    _delegate = delegate;
    [self registerDelegate];
}

// The windows show the in-window menu strip only while the main menu has items, so they follow the menu's first and
// last item.
- (void) _mainMenuItemsDidChange: (NSNotification *) note {
    for (NSWindow *window in [NSArray arrayWithArray: _windows]) {
        if (![window isKindOfClass: [NSPanel class]])
            [window setMenu: _mainMenu];
    }
}

- (void) setMainMenu: (NSMenu *) menu {
    int i, count = [_windows count];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center removeObserver: self name: NSMenuDidAddItemNotification object: _mainMenu];
    [center removeObserver: self name: NSMenuDidRemoveItemNotification object: _mainMenu];
    [_mainMenu autorelease];
    _mainMenu = [menu retain];
    if (_mainMenu != nil) {
        [center addObserver: self selector: @selector(_mainMenuItemsDidChange:)
                       name: NSMenuDidAddItemNotification object: _mainMenu];
        [center addObserver: self selector: @selector(_mainMenuItemsDidChange:)
                       name: NSMenuDidRemoveItemNotification object: _mainMenu];
    }

    for (i = 0; i < count; i++) {
        NSWindow *window = [_windows objectAtIndex: i];

        if (![window isKindOfClass: [NSPanel class]])
            [window setMenu: _mainMenu];
    }

    [NS_EXTRA(NSApplication, self)->_display _mainMenuDidChange: _mainMenu];
}

- (BOOL) isAutomaticCustomizeTouchBarMenuItemEnabled {
    return NS_EXTRA(NSApplication, self)->_automaticCustomizeTouchBarMenuItemEnabled;
}

- (void) setAutomaticCustomizeTouchBarMenuItemEnabled: (BOOL) enabled {
    NS_EXTRA(NSApplication, self)->_automaticCustomizeTouchBarMenuItemEnabled = enabled;
}

- (IBAction) toggleTouchBarCustomizationPalette: (id) sender {
    // No Touch Bar: nothing to customize.
}

- (unsigned int) contextID {
    return CGSMainConnectionID();
}

- (BOOL) isDefaultHelpBookSearchEnabled {
    return NS_EXTRA(NSApplication, self)->_defaultHelpBookSearchEnabled;
}

- (void) setDefaultHelpBookSearchEnabled: (BOOL) enabled {
    NS_EXTRA(NSApplication, self)->_defaultHelpBookSearchEnabled = enabled;
}

- (void) setMenu: (NSMenu *) menu {
    [self setMainMenu: menu];
}

- (void) setApplicationIconImage: (NSImage *) image {
    image = [image retain];
    [NS_EXTRA(NSApplication, self)->_applicationIconImage release];
    NS_EXTRA(NSApplication, self)->_applicationIconImage = image;

    [image setName: NSImageNameApplicationIcon];

    // Windows already shown carry the previous icon in the window system.
    NSDisplay *display = NS_EXTRA(NSApplication, self)->_display;
    if ([display respondsToSelector: @selector(applicationIconImageChanged)])
        [(id) display applicationIconImageChanged];
}

// Until the program sets one, the policy is what the bundle declares (LSUIElement: accessory,
// LSBackgroundOnly: prohibited; see -[NSRunningApplication activationPolicy]); a program without a
// bundle is a regular application.
- (NSApplicationActivationPolicy) activationPolicy {
    if (NS_EXTRA(NSApplication, self)->_activationPolicySet)
        return (NSApplicationActivationPolicy) NS_EXTRA(NSApplication, self)->_activationPolicy;
    return [[NSRunningApplication currentApplication] activationPolicy];
}

- (BOOL) setActivationPolicy: (NSApplicationActivationPolicy) activationPolicy {
    if (activationPolicy != NSApplicationActivationPolicyRegular &&
        activationPolicy != NSApplicationActivationPolicyAccessory &&
        activationPolicy != NSApplicationActivationPolicyProhibited)
        return NO;
    NS_EXTRA(NSApplication, self)->_activationPolicy = activationPolicy;
    NS_EXTRA(NSApplication, self)->_activationPolicySet = YES;
    _CGSSetProcessActivationPolicy((int) activationPolicy);
    // A program that was prohibited and is active takes up the part of the front application now.
    if (activationPolicy != NSApplicationActivationPolicyProhibited &&
        NS_EXTRA(NSApplication, self)->_isActive) {
        _CGSSetFrontProcess(getpid());
        [self _publishActivation];
    }
    return YES;
}

- (void) setWindowsMenu: (NSMenu *) menu {
    [NS_EXTRA(NSApplication, self)->_windowsMenu autorelease];
    NS_EXTRA(NSApplication, self)->_windowsMenu = [menu retain];
}

- (void) addWindowsItem: (NSWindow *) window
                  title: (NSString *) title
               filename: (BOOL) isFilename
{
    NSMenuItem *item;

    if ([[self windowsMenu]
                indexOfItemWithTarget: window
                            andAction: @selector(makeKeyAndOrderFront:)] != -1)
        return;

    if (isFilename)
        title = [NSString
                stringWithFormat: @"%@  --  %@", [title lastPathComponent],
                                  [title stringByDeletingLastPathComponent]];

    item = [[[NSMenuItem alloc] initWithTitle: title
                                       action: @selector(makeKeyAndOrderFront:)
                                keyEquivalent: @""] autorelease];
    [item setTarget: window];

    [[self windowsMenu] addItem: item];
}

- (void) changeWindowsItem: (NSWindow *) window
                     title: (NSString *) title
                  filename: (BOOL) isFilename
{

    if ([title length] == 0) {
        // Windows with no name aren't in the Windows menu
        [self removeWindowsItem: window];
    } else {
        int itemIndex = [[self windowsMenu]
                indexOfItemWithTarget: window
                            andAction: @selector(makeKeyAndOrderFront:)];

        if (itemIndex != -1) {
            NSMenuItem *item = [[self windowsMenu] itemAtIndex: itemIndex];

            if (isFilename)
                title = [NSString
                        stringWithFormat:
                                @"%@  --  %@", [title lastPathComponent],
                                [title stringByDeletingLastPathComponent]];

            [item setTitle: title];
            [[self windowsMenu] itemChanged: item];
        } else
            [self addWindowsItem: window title: title filename: isFilename];
    }
}

- (void) removeWindowsItem: (NSWindow *) window {
    int itemIndex = [[self windowsMenu]
            indexOfItemWithTarget: window
                        andAction: @selector(makeKeyAndOrderFront:)];

    if (itemIndex != -1) {
        [[self windowsMenu] removeItemAtIndex: itemIndex];

        if ([[[[self windowsMenu] itemArray] lastObject] isSeparatorItem]) {
            [[self windowsMenu]
                    removeItem: [[[self windowsMenu] itemArray] lastObject]];
        }
    }
}

- (void) updateWindowsItem: (NSWindow *) window {
#if 0
    NSUnimplementedMethod();
#else
    NSMenu *menu = [self windowsMenu];
    int itemIndex = [[self windowsMenu]
            indexOfItemWithTarget: window
                        andAction: @selector(makeKeyAndOrderFront:)];

    if (itemIndex != -1) {
        NSMenuItem *item = [menu itemAtIndex: itemIndex];
    }
#endif
}

- (BOOL) openFiles {
    BOOL opened = NO;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

    id nsOpen = [defaults objectForKey: @"NSOpen"];
    NSArray *openFiles = nil;

    if ([nsOpen isKindOfClass: [NSString class]] && [nsOpen length]) {
        openFiles = [NSArray arrayWithObject: nsOpen];
    } else if ([nsOpen isKindOfClass: [NSArray class]]) {
        openFiles = nsOpen;
    }

    [defaults removeObjectForKey: @"NSOpen"];

    return [self _openFileNames: openFiles];
}

// Hands documents to the delegate (or the document controller) the way a request to open files is.
- (BOOL) _openFileNames: (NSArray *) openFiles {
    BOOL opened = NO;

    if ([openFiles count] == 0) {
        return NO;
    }

    if ([openFiles count] == 1 &&
        [_delegate respondsToSelector: @selector(application:openFile:)]) {
        opened = [_delegate application: self openFile: [openFiles lastObject]];
    } else if ([_delegate respondsToSelector: @selector(application:
                                                          openFiles:)]) {
        [_delegate application: self openFiles: openFiles];
        opened = YES;
    } else {
        id target = _delegate;
        if (![_delegate respondsToSelector: @selector(application:openFile:)]) {
            target = [NSDocumentController sharedDocumentController];
        }
        for (NSString *aFile in openFiles) {
            opened |= [target application: self openFile: aFile];
        }
    }

    return opened;
}

// Whether the application names a document class (NSDocumentClass in a CFBundleDocumentTypes
// entry), which is what makes the document controller the one to open documents for it.
- (BOOL) _declaresDocumentClass {
    id types = [[[NSBundle mainBundle] infoDictionary]
            objectForKey: @"CFBundleDocumentTypes"];

    if (![types isKindOfClass: [NSArray class]])
        return NO;
    for (id type in types) {
        if (![type isKindOfClass: [NSDictionary class]])
            continue;
        id documentClass = [type objectForKey: @"NSDocumentClass"];
        if ([documentClass isKindOfClass: [NSString class]] && [documentClass length] > 0)
            return YES;
    }
    return NO;
}

// Hands launch documents to the delegate (or the document controller) one call
// per file, in order, as macOS does for documents named in the process
// arguments: -application:openFiles: with a one-element array when the
// delegate implements it, otherwise -application:openFile:.
//
// An application that names no document class (an executable without a
// bundle, or a bundle whose CFBundleDocumentTypes is absent or has no
// NSDocumentClass) has no document controller to fall back to: the document
// controller is never offered a document of such an application, whatever its
// delegate implements and answers. Words that are not files are common
// arguments of such programs, and the controller would fail on each and
// present an error.
- (BOOL) _openArgumentDocuments: (NSArray *) documents {
    BOOL opened = NO;
    BOOL documentClass = [self _declaresDocumentClass];

    for (NSString *document in documents) {
        NSArray *one = [NSArray arrayWithObject: document];

        if ([_delegate respondsToSelector: @selector(application:openFiles:)]) {
            [_delegate application: self openFiles: one];
            opened = YES;
        } else if ([_delegate respondsToSelector: @selector(application:openFile:)]) {
            BOOL taken = [_delegate application: self openFile: document];

            // QUIRK: a document named in the process arguments that the delegate's -application:openFile: does
            // not take (answers NO) is then tried by the document controller, which presents an error when it
            // cannot open it, but only in an application that names a document class (NSDocumentClass). Not
            // documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2), a document-based
            // application started from its executable with words that are no documents, and an application
            // without document types with a delegate that answers NO; on macOS 26.7.3, an application with
            // types but no class, with a file and a word, and the delegate absent, without open methods or
            // refusing.
            // Test: appkit-argument-documents (-delegate openFile),
            // appkit-argument-documents-non-document-apps
            if (!taken && documentClass)
                taken = [[NSDocumentController sharedDocumentController] application: self openFile: document];
            opened |= taken;
        } else if (documentClass) {
            opened |= [self _openFileNames: one];
        }
    }
    return opened;
}

- (BOOL) _isFinishedLaunching {
    return NS_EXTRA(NSApplication, self)->_finishedLaunching;
}

// Private. An application sends isRunningTest and then isLaunchedForTesting to its NSApplication subclass at launch (a launch that
// answers neither raises an unrecognized selector exception and the app goes on without finishing its startup). Neither
// the subclass nor anything it inherits defines them; nothing public documents either name. GUESS: both are test
// environment probes, and an app that is not under a test harness answers NO. A category an application framework defines
// on NSApplication normally replaces these (the order in which categories of different images attach is undefined).
- (BOOL) isRunningTest {
    return NO;
}

- (BOOL) isLaunchedForTesting {
    return NO;
}

// GUESS: private selector an application sends once its launch is done (caught as unrecognized in a run); there is no launch
// bookkeeping to complete here.
- (void) markAppLaunchComplete {
}

- (void) finishLaunching {
    // The launch notifications are delivered once. Applications may call
    // this themselves before -run, which calls it as well.
    if (NS_EXTRA(NSApplication, self)->_finishedLaunching)
        return;
    NS_EXTRA(NSApplication, self)->_finishedLaunching = YES;

    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    if (launchRunObserver != NULL) {
        CFRunLoopObserverInvalidate(launchRunObserver);
        CFRelease(launchRunObserver);
        launchRunObserver = NULL;
        stopNotingInitialEvent();
    }

    NS_DURING [[NSNotificationCenter defaultCenter]
            postNotificationName: NSApplicationWillFinishLaunchingNotification
                          object: self];
    NS_HANDLER [self reportException: localException];
    NS_ENDHANDLER

    // Saved windows are recreated here: after the delegate's applicationWillFinishLaunching:
    // and before applicationDidFinishLaunching:.
    NS_DURING [self _restoreWindowsFromSavedState];
    NS_HANDLER [self reportException: localException];
    NS_ENDHANDLER

    // Give us a first event
    [NSTimer scheduledTimerWithTimeInterval: 0.1
                                     target: self
                                   selector: @selector(_firstEventTimerFired:)
                                   userInfo: nil
                                    repeats: NO];

    [self _closeSplashImage];

    // Documents named on the command line are opened first; an initial open-application event then
    // creates no untitled document.
    argumentDocumentsOpened = [self _openArgumentDocuments:
            NSApplicationDocumentsInArguments(
                    [[NSProcessInfo processInfo] arguments])];

    if (!initialEventHandled) {
        if (initialEventKind != InitialEventNone) {
            int kind = initialEventKind;
            NSArray *paths = [initialEventPaths autorelease];

            initialEventKind = InitialEventNone;
            initialEventPaths = nil;
            [self _handleInitialEvent: kind paths: paths];
        } else {
            // Without launchservicesd nothing can send the event.
            const char *noServer = getenv("SCDontUseServer");
            NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: INITIAL_EVENT_TIMEOUT];

            waitingForInitialEvent = !(noServer != NULL && atoi(noServer) != 0);
            startNotingInitialEvent();
            while (waitingForInitialEvent && !initialEventHandled && dispatchedInitialEvent == 0 &&
                   [deadline timeIntervalSinceNow] > 0) {
                // The first events of the windows arrive here, and timers fire.
                NS_DURING CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
                NS_HANDLER [self reportException: localException];
                NS_ENDHANDLER
            }
            waitingForInitialEvent = NO;
            stopNotingInitialEvent();
            if (!initialEventHandled && dispatchedInitialEvent != 0) {
                initialEventHandled = YES;
                [self _finishLaunchingIsDefault: dispatchedInitialEvent == kAEOpenApplication];
            } else if (!initialEventHandled)
                [self _handleInitialEvent: InitialEventOpenApplication paths: nil];
        }
    }
    if (finishLaunchingDeferred) {
        finishLaunchingDeferred = NO;
        [self _finishLaunchingIsDefault: NO];
    }
    _NSAccessibilityStartServer();

    [pool release];
}

// Opens a new untitled document the way a launch without documents does, if the delegate or the
// document controller wants one.
- (void) _openUntitledFileIfNeeded {
    if (reopeningDelayed) {
        untitledFilePending = YES;
        return;
    }

    BOOL needsUntitled = YES;
    NSDocumentController *controller = nil;
    if ([self _declaresDocumentClass])
        controller = [NSDocumentController sharedDocumentController];

    if (needsUntitled && _delegate &&
        [_delegate respondsToSelector: @selector
                   (applicationShouldOpenUntitledFile:)]) {
        needsUntitled = [_delegate applicationShouldOpenUntitledFile: self];
    }

    if (needsUntitled && _delegate &&
        [_delegate
                respondsToSelector: @selector(applicationOpenUntitledFile:)]) {
        needsUntitled = ![_delegate applicationOpenUntitledFile: self];
    }

    if (needsUntitled && controller &&
        ![controller documentClassForType: [controller defaultType]]) {
        needsUntitled = NO;
    }

    if (needsUntitled && controller) {
        [controller _updateRecentDocumentsMenu];
        [controller newDocument: self];
    }
}

// Private, Mail sends both: its first window waits until it has its accounts.
// GUESS: only the untitled file waits. The restored windows do not.
- (void) _delayReopening {
    reopeningDelayed = YES;
}

- (void) _continueReopening {
    BOOL pending = untitledFilePending;

    reopeningDelayed = NO;
    untitledFilePending = NO;
    if (pending)
        [self _openUntitledFileIfNeeded];
}

// Handles the launch's initial event and completes launching: the application is told it
// finished, with whether this was a plain launch (open-application) or one to open documents.
- (void) _handleInitialEvent: (int) kind paths: (NSArray *) paths {
    initialEventHandled = YES;

    if (kind == InitialEventOpenApplication) {
        if (!argumentDocumentsOpened)
            [self _openUntitledFileIfNeeded];
    } else if (kind == InitialEventOpenDocuments) {
        [self _openDocumentsOfEvent: paths];
    } else if (kind == InitialEventOpenURLs) {
        [self _openURLs: paths];
    } else if (kind == InitialEventReopenApplication) {
        [self _handleReopen];
    } else {
        [self _printFileNames: paths];
    }

    // The did-finish notification follows the open-application event within its handling, but a
    // documents or URL event once its handling is over.
    if (kind == InitialEventOpenApplication)
        [self _finishLaunchingIsDefault: YES];
    else
        finishLaunchingDeferred = YES;
}

// Posts the did-finish notification and completes launching.
- (void) _finishLaunchingIsDefault: (BOOL) isDefault {
    NS_DURING [[NSNotificationCenter defaultCenter]
            postNotificationName: NSApplicationDidFinishLaunchingNotification
                          object: self
                        userInfo: [NSDictionary
                                          dictionaryWithObject: [NSNumber
                                                                        numberWithBool: isDefault]
                                                        forKey: NSApplicationLaunchIsDefaultLaunchKey]];
    NS_HANDLER [self reportException: localException];
    NS_ENDHANDLER

    // The recreated windows receive their saved state once the delegate has been told.
    NS_DURING [self _finishRestoringWindowsAfterLaunch];
    NS_HANDLER [self reportException: localException];
    NS_ENDHANDLER

    // A launched application becomes active once it has finished launching,
    // whether or not it has a visible window.
    NS_DURING [self _becomeActive];
    NS_HANDLER [self reportException: localException];
    NS_ENDHANDLER

    launchComplete = YES;
    if ([pendingOpenFiles count] > 0) {
        NSArray *paths = [pendingOpenFiles autorelease];

        pendingOpenFiles = nil;
        [self _openDocumentsOfEvent: paths];
    }
    if ([pendingOpenURLs count] > 0) {
        NSArray *urls = [pendingOpenURLs autorelease];

        pendingOpenURLs = nil;
        [self _openURLs: urls];
    }
}

- (void) _checkForReleasedWindows {
    int count = [_windows count];

    while (--count >= 0) {
        NSWindow *check = [_windows objectAtIndex: count];

        if ([check retainCount] == 1) {

            // Use the setters here - give a chance to the observer to notice
            // something happened
            if (check == _keyWindow) {
                [self _setKeyWindow: nil];
            }

            if (check == _mainWindow) {
                [self _setMainWindow: nil];
            }

            // The list may hold the last reference, and releases it while
            // the window is still in it. Keep the window alive until it is
            // out: what its deallocation causes (focus changes, window
            // updates) reads the list and must not find a dying window.
            [check retain];
            [_windows removeObjectAtIndex: count];
            [check release];
            [self _updateOcclusionState];
        }
    }
}

// Windows that never count as one of the application's windows when deciding
// whether the last one is gone: panels, which include the menu, pop-up and
// alert windows, sheets, and the application's internal helper windows.
//
// QUIRK: a panel or sheet that is left does not keep the application from being
// asked, but a borderless or floating ordinary window, one that is minimized, or
// one without a close button does. Not documented. Evidence: black-box
// observation on macOS 26.7.3 (tier 2), delegate answering YES.
// Test: tests/appkit-terminate-after-last-window.sh, the "panel left over",
// "borderless window left over" and "miniaturized window" cases.
static BOOL windowCountsAsApplicationWindow(NSWindow *window) {
    // anything may post NSWindowWillCloseNotification; only windows count.
    if (![window isKindOfClass: [NSWindow class]] || [window isKindOfClass: [NSPanel class]] || [window isSheet] ||
        [window isKindOfClass: [NSToolTipWindow class]] ||
        [window isKindOfClass: NSClassFromString(@"NSMenuBarWindow")] ||
        [window isKindOfClass: NSClassFromString(@"NSWindowDragImageWindow")])
        return NO;
    return YES;
}

- (void) _scheduleTerminateCheck {
    // After the close or order-out has completed, on the next run-loop pass.
    [self performSelector: @selector(_checkForTerminate)
               withObject: nil
               afterDelay: 0.0];
}

- (void) _windowWillClose: (NSNotification *) note {
    NSWindow *window = [note object];

    if (!windowCountsAsApplicationWindow(window))
        return;
    NS_EXTRA(NSApplication, self)->_windowClosedSinceTerminateCheck = YES;
    // A window without a title bar or close button is not one that the user
    // closes to leave the application.
    if ([window _isClosingByUser] &&
        ([window styleMask] & NSTitledWindowMask) &&
        ([window styleMask] & NSClosableWindowMask))
        NS_EXTRA(NSApplication, self)->_windowClosedByUserSinceTerminateCheck = YES;
    [self _scheduleTerminateCheck];
}

// QUIRK: ordering the last window out, not only closing it, makes the delegate
// be asked -applicationShouldTerminateAfterLastWindowClosed:. This is not
// documented; the documentation speaks of closing. Evidence: black-box
// observation on macOS 26.7.3 (tier 2): with a delegate answering YES, an
// application whose only window was ordered out called
// -applicationShouldTerminate: (and quit) just as when the window was closed,
// also for the last of several windows ordered out one by one.
// Test: tests/appkit-terminate-after-last-window.sh, "delegate YES: quits when
// the last window is ordered out". It only concerns the delegate; the
// TerminateAfterLastWindowClosed setting acts on closes by the user.
- (void) _windowWasOrderedOut: (NSWindow *) window {
    if (!windowCountsAsApplicationWindow(window))
        return;
    NS_EXTRA(NSApplication, self)->_windowClosedSinceTerminateCheck = YES;
    [self _scheduleTerminateCheck];
}

// The Darling setting TerminateAfterLastWindowClosed (boolean, off by default).
// The application's own value wins; otherwise the user's org.darlinghq.AppKit
// domain decides, so that it can be set for all applications.
static BOOL terminateAfterLastWindowClosedSetting(void) {
    CFStringRef key = CFSTR("TerminateAfterLastWindowClosed");
    Boolean valid = false;
    Boolean flag = CFPreferencesGetAppBooleanValue(
            key, kCFPreferencesCurrentApplication, &valid);

    if (!valid)
        flag = CFPreferencesGetAppBooleanValue(
                key, CFSTR("org.darlinghq.AppKit"), &valid);
    return valid && flag;
}

// Terminates the application once its last window has been closed, if the
// delegate asks for that. Hiding or never opening windows does not count.
//
// Mirrors macOS: when no window of the application is left on screen, after
// a window was closed or ordered out, the delegate is asked
// -applicationShouldTerminateAfterLastWindowClosed: and a YES makes the
// application call -terminate:. Minimized windows, windows hidden by
// deactivation and ordinary windows of any style still count as open.
//
// Darling has no Dock, so an application that stays running without a window
// looks stuck on Linux desktops. With TerminateAfterLastWindowClosed set, a
// regular application that does not implement the delegate method also calls
// -terminate: when the user closes its last window. An application that
// implements the method keeps its own decision, whichever way it answers.
- (void) _checkForTerminate {
    BOOL closed = NS_EXTRA(NSApplication, self)->_windowClosedSinceTerminateCheck;
    BOOL closedByUser = NS_EXTRA(NSApplication, self)->_windowClosedByUserSinceTerminateCheck;

    if (!closed && !closedByUser)
        return;
    NS_EXTRA(NSApplication, self)->_windowClosedSinceTerminateCheck = NO;
    NS_EXTRA(NSApplication, self)->_windowClosedByUserSinceTerminateCheck = NO;
    // Documents closing as part of -terminate: are not the user leaving.
    if (NS_EXTRA(NSApplication, self)->_terminateInProgress)
        return;

    int count = [_windows count];

    while (--count >= 0) {
        NSWindow *check = [_windows objectAtIndex: count];

        if (!windowCountsAsApplicationWindow(check))
            continue;
        if ([check isVisible] || [check _isHiddenForDeactivation])
            return;
    }

    if ([_delegate respondsToSelector: @selector
                   (applicationShouldTerminateAfterLastWindowClosed:)]) {
        if ([_delegate applicationShouldTerminateAfterLastWindowClosed: self])
            [self terminate: self];
        return;
    }

    // (A program outside an application bundle is prohibited until it sets a policy, but has always
    // ended with its last window.)
    if (closedByUser && terminateAfterLastWindowClosedSetting() &&
        ([self activationPolicy] == NSApplicationActivationPolicyRegular ||
         (!NS_EXTRA(NSApplication, self)->_activationPolicySet &&
          [[NSRunningApplication currentApplication] _isOutsideApplicationBundle])) &&
        ![NSStatusBar _hasStatusItems])
        [self terminate: self];
}

- (void) _checkForAppActivation {
#if 1
    if ([self isActive])
        [_windows makeObjectsPerformSelector: @selector(_showForActivation)];
    else {
        [_windows makeObjectsPerformSelector: @selector(_hideForDeactivation)];
    }
#endif
}

- (void) run {
    NSAutoreleasePool *pool;

    _running = YES;

    pool = [NSAutoreleasePool new];
    [self finishLaunching];
    [pool release];

    const NSTimeInterval updateInterval = 1.0 / 60;
    NSTimeInterval lastUpdate = 0;
    BOOL updatePending = NO;

    do {
        pool = [NSAutoreleasePool new];
        NSEvent *event;

        // The windows are brought up to date after events, but at most once per frame of the display, however fast
        // the events arrive (black-box, macOS 26.7.3: with 1000 events a second there are 60 update notifications a
        // second). An update that is due later waits for that time, or for the first event after it.
        NSDate *until = [NSDate distantFuture];
        if (updatePending)
            until = [NSDate dateWithTimeIntervalSinceNow: lastUpdate + updateInterval - [[NSProcessInfo processInfo] systemUptime]];

        event = [self nextEventMatchingMask: NSAnyEventMask
                                  untilDate: until
                                     inMode: NSDefaultRunLoopMode
                                    dequeue: YES];

        if (event != nil) {
            NS_DURING [self sendEvent: event];

            NS_HANDLER [self reportException: localException];
            NS_ENDHANDLER

            updatePending = YES;
        }

        BOOL update = updatePending && [[NSProcessInfo processInfo] systemUptime] - lastUpdate >= updateInterval;
        if (update) {
            lastUpdate = [[NSProcessInfo processInfo] systemUptime];
            updatePending = NO;
        }
        // Observers of the updates and window delegates run here: what they raise is reported like what an event's
        // handler raises.
        NS_DURING
        if (update)
            [self updateWindows];
        [self _checkForReleasedWindows];
        [self _checkForTerminate];
        NS_HANDLER [self reportException: localException];
        NS_ENDHANDLER

        [pool release];
    } while (_running);
}

- (BOOL) _performKeyEquivalent: (NSEvent *) event {
    if (event.charactersIgnoringModifiers.length > 0) {
        /* order is important here, views may want to handle the event before
         * menu*/

        if ([[self keyWindow] performKeyEquivalent: event])
            return YES;
        // The main window is not modal, so it gets no key equivalent during a modal session.
        if ([self modalWindow] == nil && [[self mainWindow] performKeyEquivalent: event])
            return YES;
        if ([[self mainMenu] performKeyEquivalent: event])
            return YES;
    }
    // documentation says to send it to all windows
    return NO;
}

- (void) sendEvent: (NSEvent *) event {
    // Local monitors see every event dispatched here, and may replace it or
    // swallow it by returning nil.
    event = NSEventApplyLocalMonitors(event);
    if (event == nil)
        return;

    // QUIRK: a system-defined event of subtype 6 is a hot key press and one of subtype 9 a
    // release; data1 names the hot key. HIToolbox turns it into the Carbon hot key event (AppKit
    // passes the event's Carbon event on with SendEventToEventTarget), so an
    // application that overrides -sendEvent: without calling super gets no Carbon callback, as on
    // macOS. Not documented. Evidence: public write-ups (The Register, 2009,
    // https://www.theregister.co.uk/2009/02/24/hotkeys_framework2/; cocoa-dev 2011-10,
    // https://lists.apple.com/archives/cocoa-dev/2011/Oct/msg00526.html; cocoa-dev 2009-09,
    // https://lists.apple.com/archives/cocoa-dev/2009/Sep/msg01824.html), tier 4. That data1 is
    // the uid that HIToolbox gave the window system is inference: its value on 64-bit macOS is
    // not verified.
    // Test: tests/src/carbon_hotkeys_appkit.m
    if ([event type] == NSSystemDefined &&
        ([event subtype] == kCGSHotKeyPressedSubtype || [event subtype] == kCGSHotKeyReleasedSubtype)) {
        // Through the public Carbon Event Manager: the raw event (the one taken from HIToolbox's
        // queue) goes to the event dispatcher target, whose standard handler (in HIToolbox) sends the
        // hot key event.
        EventRef carbonEvent = (EventRef) [event eventRef];

        if (carbonEvent != NULL)
            SendEventToEventTarget(carbonEvent, GetEventDispatcherTarget());
        return;
    }

    switch ([event type]) {
    case NSLeftMouseDown:
    case NSRightMouseDown:
    case NSOtherMouseDown:
        [NSPopover _closeForMouseDown: event];
        break;
    default:
        break;
    }

    if ([event type] == NSKeyDown) {
        unsigned modifierFlags = [event modifierFlags];

        // A shortcut written with Control (menus show it as such) works too.
        if (modifierFlags & (NSCommandKeyMask | NSAlternateKeyMask | NSControlKeyMask))
            if ([self _performKeyEquivalent: event])
                return;
    }

    [[event window] sendEvent: event];
}

// This method is used by NSWindow
- (void) _displayAllWindowsIfNeeded {
    // Constraint/layout callbacks may close windows or open new ones.
    NSArray *windows = [[NSApp windows] copy];
    @try {
        for (NSWindow *window in windows)
            [window _layoutAndDisplayIfNeeded];
    } @finally {
        [windows release];
    }
}

- (NSEvent *) nextEventMatchingMask: (NSUInteger) mask
                          untilDate: (NSDate *) untilDate
                             inMode: (NSRunLoopMode) mode
                            dequeue: (BOOL) dequeue
{
    NSEvent *nextEvent = nil;

    do {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];

        NS_DURING
        // This should happen before _makeSureIsOnAScreen so we don't reposition
        // done windows
        [self _checkForReleasedWindows];

        [[NSApp windows]
                makeObjectsPerformSelector: @selector(_makeSureIsOnAScreen)];

        [self _checkForAppActivation];
        [self _updateWindowsIfNeededInMode: mode];
        [self _displayAllWindowsIfNeeded];

        // One wait in HIToolbox's event queue, which holds AppKit's events
        [NS_EXTRA(NSApplication, self)->_display willWaitForEvents];
        nextEvent = [_NSEventQueueNextEvent(mask, untilDate, mode, dequeue) retain];

        NS_HANDLER [self reportException: localException];
        NS_ENDHANDLER

                [pool release];
    } while (nextEvent == nil && [untilDate timeIntervalSinceNow] > 0);

    if (nextEvent != nil) {
        nextEvent = [nextEvent retain];

        pthread_mutex_lock(NS_EXTRA(NSApplication, self)->_lock);
        [_currentEvent release];
        _currentEvent = nextEvent;
        pthread_mutex_unlock(NS_EXTRA(NSApplication, self)->_lock);
        if (dequeue)
            _NSControlTrackingDequeued(nextEvent);
    }

    return [nextEvent autorelease];
}

- (NSEvent *) currentEvent {
    /* Apps do use currentEvent from secondary threads and it doesn't crash on
     * OS X, so we need to be safe here too. */
    NSEvent *result;

    pthread_mutex_lock(NS_EXTRA(NSApplication, self)->_lock);
    result = [_currentEvent retain];
    pthread_mutex_unlock(NS_EXTRA(NSApplication, self)->_lock);

    return [result autorelease];
}

// Private on macOS. WebKit calls it before it sends on a key event that the
// page left unhandled, so that -currentEvent is that event.
- (void) _setCurrentEvent: (NSEvent *) event {
    pthread_mutex_lock(NS_EXTRA(NSApplication, self)->_lock);
    [event retain];
    [_currentEvent release];
    _currentEvent = event;
    pthread_mutex_unlock(NS_EXTRA(NSApplication, self)->_lock);
}

- (void) discardEventsMatchingMask: (NSUInteger) mask
                       beforeEvent: (NSEvent *) event
{
    _NSEventQueueDiscard(mask, event);
}

// QUIRK: what an application posts with -[NSApplication postEvent:atStart:] is queued as it is: posted drags are
// dequeued one by one, never coalesced. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; darling's tests/collection-view.md).
// Test: appkit-posted-events-not-coalesced.m
- (void) postEvent: (NSEvent *) event atStart: (BOOL) atStart {
    _NSEventQueuePost(event, atStart);
}

// A responder that implements the action is the target. Otherwise its supplemental target, if it names one, is.
// QUIRK: a supplemental target that does not implement the action (the responder itself included) raises
// NSInternalInconsistencyException instead of being skipped. Not documented. Evidence: black-box observation on
// macOS 26.7.3 and 10.14.4 (tier 2). Test: tests/appkit-target-for-action.m
static id targetOrSupplemental(id obj, SEL action, id sender) {
    if (obj == nil || action == NULL)
        return nil;
    if ([obj respondsToSelector: action])
        return obj;
    if ([obj respondsToSelector: @selector(supplementalTargetForAction:sender:)]) {
        id supp = [obj supplementalTargetForAction: action sender: sender];
        if (supp != nil) {
            if (![supp respondsToSelector: action])
                [NSException raise: NSInternalInconsistencyException
                            format: @"Supplemental target %@ does not respond to selector %@",
                                    NSStringFromClass([supp class]), NSStringFromSelector(action)];
            return supp;
        }
    }
    return nil;
}

// QUIRK: the window's delegate, the controller's document, the application delegate, the document controller and a
// window controller that is not in the window's responder chain are asked whether they implement the action; their
// supplemental targets are not consulted. A window controller in the chain is a responder like the others there.
// Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4, x86_64 (tier 2).
// Test: tests/appkit-target-for-action.m
static id directTarget(id obj, SEL action) {
    return (obj != nil && action != NULL && [obj respondsToSelector: action]) ? obj : nil;
}

// Whether a responder chain that starts at start passes through obj.
static BOOL responderChainContains(id start, id obj) {
    for (int steps = 0; start != nil && steps < 4096; steps++) {
        if (start == obj)
            return YES;
        if (![start respondsToSelector: @selector(nextResponder)])
            break;
        start = [start nextResponder];
    }
    return NO;
}

- _searchForAction: (SEL) action
         responder: target
            sender: sender
      sawResponder: (id) needle
               saw: (BOOL *) sawOut {
    // Search a responder chain, consulting supplementalTargetForAction:sender:
    // on each responder before advancing to nextResponder.
    id stackSeen[32];
    int stackCount = 0;
    CFMutableSetRef heapSeen = NULL;
    id result = nil;

    while (target != nil) {
        BOOL seen = NO;
        for (int i = 0; i < stackCount; i++) {
            if (stackSeen[i] == target) {
                seen = YES;
                break;
            }
        }
        if (!seen && heapSeen != NULL)
            seen = CFSetContainsValue(heapSeen, (const void *)target);
        if (seen)
            break;

        if (stackCount < 32)
            stackSeen[stackCount++] = target;
        else {
            if (heapSeen == NULL)
                heapSeen = CFSetCreateMutable(NULL, 0, NULL);
            if (heapSeen != NULL)
                CFSetAddValue(heapSeen, (const void *)target);
        }

        if (needle != nil && target == needle && sawOut != NULL)
            *sawOut = YES;

        // The window controller follows its window in the chain and is asked like any responder there, its
        // supplemental target included (see the QUIRK at directTarget).
        id match = targetOrSupplemental(target, action, sender);
        if (match != nil) {
            result = match;
            break;
        }

        if (![target respondsToSelector: @selector(nextResponder)])
            break;

        target = [target nextResponder];
    }

    if (heapSeen != NULL)
        CFRelease(heapSeen);
    return result;
}

- _searchForAction: (SEL) action responder: target sender: sender {
    return [self _searchForAction: action
                        responder: target
                           sender: sender
                     sawResponder: nil
                              saw: NULL];
}

- _searchForAction: (SEL) action responder: target {
    return [self _searchForAction: action responder: target sender: nil];
}

- _searchForAction: (SEL) action window: (NSWindow *) window sender: sender {
    if (window == nil)
        return nil;

    BOOL sawWindow = NO;
    id check = [self _searchForAction: action
                            responder: [window firstResponder]
                               sender: sender
                         sawResponder: window
                                  saw: &sawWindow];
    if (check != nil)
        return check;

    if (!sawWindow) {
        check = [self _searchForAction: action responder: window sender: sender];
        if (check != nil)
            return check;
    }

    // QUIRK: the window controller is the next responder of its window, and after the responder chain the search
    // visits the window's delegate and then the controller's document. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 and 10.14.4 (tier 2): with the default next responder the order is window, window
    // controller, delegate, document; a window whose next responder was replaced reaches the delegate before the
    // controller. By default the window controller makes itself the window's next responder (-[NSWindowController
    // setWindow:]), so the controller is found by the chain walk above; one that is not in the chain is asked after
    // the delegate.
    // Test: tests/appkit-target-for-action.m
    id delegate = [window delegate];
    NSWindowController *wc = [window windowController];
    check = directTarget(delegate, action);
    if (check != nil)
        return check;

    if (wc != nil && !responderChainContains([window firstResponder], wc) && !responderChainContains(window, wc)) {
        check = directTarget(wc, action);
        if (check != nil)
            return check;
    }

    id doc = [wc document];
    if (doc != nil && doc != delegate) {
        check = directTarget(doc, action);
        if (check != nil)
            return check;
    }

    return nil;
}

- _searchForAction: (SEL) action window: (NSWindow *) window {
    return [self _searchForAction: action window: window sender: nil];
}

- targetForAction: (SEL) action {
    return [self targetForAction: action to: nil from: nil];
}

- targetForAction: (SEL) action to: target from: sender {
    if (action == NULL)
        return nil;

    // QUIRK: an explicit target is returned as it is, whether or not it implements the action: -sendAction:to:from:
    // then raises for a target that does not implement it. Not documented. Evidence: black-box observation on macOS
    // 26.7.3 and 10.14.4 (tier 2). Test: tests/appkit-target-for-action.m
    if (target != nil)
        return target;

    NSWindow *keyWindow = [self keyWindow];
    NSWindow *mainWindow = [self mainWindow];

    id match = [self _searchForAction: action window: keyWindow sender: sender];
    if (match != nil)
        return match;

    if (mainWindow != keyWindow) {
        match = [self _searchForAction: action window: mainWindow sender: sender];
        if (match != nil)
            return match;
    }

    // QUIRK: the application, then its delegate, then the rest of the application's responder chain. Not documented.
    // Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-target-for-action.m
    match = targetOrSupplemental(self, action, sender);
    if (match != nil)
        return match;

    match = directTarget([self delegate], action);
    if (match != nil)
        return match;

    match = [self _searchForAction: action responder: [self nextResponder] sender: sender];
    if (match != nil)
        return match;

    // The documents are reached through their windows' controllers above; the document controller's current
    // document is not asked on its own (black-box observation on macOS 26.7.3 and 10.14.4, x86_64, with a current
    // document that has no window; test: tests/appkit-target-for-action.m).
    match = directTarget([NSDocumentController sharedDocumentController], action);
    if (match != nil)
        return match;

    return nil;
}

- (BOOL) sendAction: (SEL) action to: target from: sender {
    // Choosing a menu item whose value is bound and that has no action toggles
    // its state; the binding writes the new value to the bound object.
    if (action == NULL && [sender isKindOfClass: [NSMenuItem class]] &&
        [sender _binderForBinding: NSValueBinding] != nil) {
        [sender setState: [sender state] == NSOnState ? NSOffState : NSOnState];
        return YES;
    }

    target = [self targetForAction: action to: target from: sender];
    if (target != nil) {
        // The action of a control event may take the event after the sender.
        [target performSelector: action withObject: sender withObject: [self currentEvent]];
        return YES;
    }

    return NO;
}

- (BOOL) tryToPerform: (SEL) selector with: object {
    if ([self respondsToSelector: selector]) {
        [self performSelector: selector withObject: object];
        return YES;
    }

    if ([[self delegate] respondsToSelector: selector]) {
        [[self delegate] performSelector: selector withObject: object];
        return YES;
    }

    return NO;
}

// QUIRK: -hide: validates YES only while the application is active, and every other action, -unhide: and
// -terminate: included, validates YES (also for a nil item, a NULL action, an action NSApplication does not
// implement, and -terminate: during a modal session or a sheet). Not documented. Evidence: black-box observation on
// macOS 26.7.3 and 10.14.4 (tier 2): an inactive command-line process gets hide: NO, unhide: YES, terminate: YES, and
// the same process as an activated application bundle with a visible window gets YES for all three, on both; macOS
// 26.1 arm64 gave the same YES for the other actions. isHidden was not observed to matter (a hidden state could not
// be reached in the probe).
// Test: appkit-application-validate-menu-item (test_quirk_hide_validates_only_while_active)
- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    SEL action = [item action];

    if (action != NULL && sel_isEqual(action, @selector(hide:)))
        return [self isActive];

    return YES;
}

- (BOOL) validateMenuItem: (NSMenuItem *) menuItem {
    return [self validateUserInterfaceItem: menuItem];
}

// The next -nextEventMatchingMask:... in the default or modal panel run loop
// mode updates the windows.
- (void) setWindowsNeedUpdate: (BOOL) value {
    NS_EXTRA(NSApplication, self)->_windowsNeedUpdate = value;
}

// SPI. An accent color the application chose for itself, nil unless set; it
// doesn't change +[NSColor controlAccentColor]. The application object lives
// for the whole process, so the color is never released.
- (NSColor *) _accentColor {
    return NS_EXTRA(NSApplication, self)->_accentColor;
}

- (void) _setAccentColor: (NSColor *) color {
    color = [color copy];
    [NS_EXTRA(NSApplication, self)->_accentColor release];
    NS_EXTRA(NSApplication, self)->_accentColor = color;
}

// SPI. The accent color the application's interface uses when it has its own:
// the one set with -_setAccentColor:. (Darling doesn't read the color that
// NSAccentColorName names in the Info.plist, as it would come from an asset
// catalog.)
- (NSColor *) _effectiveAccentColor {
    return [[NS_EXTRA(NSApplication, self)->_accentColor retain] autorelease];
}

// The windows are updated between the two notifications; only the windows on screen are updated (and their
// toolbars validated), as documented. Test: tests/appkit-toolbar-closed-window-validation.m
// The thread is marked for CGL while the windows are updated, which then does not hold it back for a flush made by an
// observer of the application's or a window's update notifications (see _CGLBeginUnpacedFlushes).
- (void) updateWindows {
    _CGLBeginUnpacedFlushes();
    NS_DURING
    [[NSNotificationCenter defaultCenter] postNotificationName: NSApplicationWillUpdateNotification object: self];
    for (NSWindow *window in [[_windows copy] autorelease])
        if ([window isVisible])
            [window update];
    [[NSNotificationCenter defaultCenter] postNotificationName: NSApplicationDidUpdateNotification object: self];
    NS_HANDLER
    _CGLEndUnpacedFlushes();
    [localException raise];
    NS_ENDHANDLER
    _CGLEndUnpacedFlushes();
}

- (void) _updateWindowsIfNeededInMode: (NSRunLoopMode) mode {
    if (!NS_EXTRA(NSApplication, self)->_windowsNeedUpdate)
        return;
    if (![mode isEqualToString: NSDefaultRunLoopMode] && ![mode isEqualToString: NSModalPanelRunLoopMode])
        return;
    NS_EXTRA(NSApplication, self)->_windowsNeedUpdate = NO;
    [self updateWindows];
}

// Whether a window of this application may ask the window system for the input focus now. Ordering a
// window in and making it key does not make an inactive application the active one (activation is
// -activateIgnoringOtherApps:, or the user choosing one of its windows), so once launching is over an
// application that is not active leaves the focus where it is.
static BOOL activationInProgress;

- (BOOL) _mayTakeInputFocus {
    return !launchComplete || activationInProgress || [self isActive];
}

// Activating means making a window key again, which asks the platform for input
// focus: the key window, else the main window, else the frontmost window that
// can become key.
- (void) activateIgnoringOtherApps: (BOOL) flag {
    // Without the flag the application may only become active if no other
    // application is, which cannot be determined here, so leave focus alone.
    if (!flag)
        return;

    NSWindow *window = _keyWindow;

    if (![window isVisible])
        window = _mainWindow;
    if (![window isVisible]) {
        window = nil;
        for (NSWindow *check in [self orderedWindows]) {
            if ([check isVisible] && [check canBecomeKeyWindow]) {
                window = check;
                break;
            }
        }
    }

    activationInProgress = YES;
    if (window != nil)
        [window makeKeyAndOrderFront: self];
    else
        [self _becomeActive];
    activationInProgress = NO;
}

- (void) activate {
    [self activateIgnoringOtherApps: NO];
}

static BOOL deactivationInProgress = NO;

- (void) deactivate {
    if (![self isActive] || deactivationInProgress)
        return;
    resignPending = NO;
    resignForced = NO;
    [self _resignActiveResigningWindows: YES];
}

// Cooperative activation: an application tells the system that another one
// may take over activation. The display backends activate a window on request
// without checking who asked, so there is no activation to hand over and
// nothing to record. The calls accept any argument and return at once.
- (void) yieldActivationToApplication: (NSRunningApplication *) application {
}

- (void) yieldActivationToApplicationWithBundleIdentifier: (NSString *) bundleIdentifier {
}

- (NSWindow *) modalWindow {
    return [[NS_EXTRA(NSApplication, self)->_modalStack lastObject] modalWindow];
}

- (BOOL) _isRunningModal {
    return [NS_EXTRA(NSApplication, self)->_modalStack count] > 0;
}

// QUIRK: -[NSApplication _isRunningAppModal] is a private BOOL method with no arguments. It is NO outside a modal
// session and YES from beginModalSessionForWindow: until endModalSession: (also after stopModal and while a nested
// session has ended but the outer one is still open, and inside runModalForWindow:). Unlike _isRunningModal it is
// NO when a sheet is attached and no modal session is running; with a sheet and a session it is YES. So it asks
// about modal sessions only, and the stack of sessions is tested here directly rather than through _isRunningModal,
// whose answer is not the same question. Undocumented. Evidence: black-box observation on macOS 15.8.3 (Intel) by
// a contributor (tier 2), reported on https://github.com/darlinghq/darling-cocotron/pull/2064; macOS 26 and Apple
// silicon were not measured. Test: tests/appkit-application-is-running-app-modal.m
- (BOOL) _isRunningAppModal {
    return [NS_EXTRA(NSApplication, self)->_modalStack count] > 0;
}

- (NSModalSession) beginModalSessionForWindow: (NSWindow *) window {
    NSModalSessionX *session = [NSModalSessionX sessionWithWindow: window];

    [NS_EXTRA(NSApplication, self)->_modalStack addObject: session];

    // Copies of the list of windows end up in the pool. In that of the caller, which may stay for the whole session, they
    // would keep each window that was released until the session ends (see -_checkForReleasedWindows).
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [window _hideMenuViewIfNeeded];
    if (![window isVisible]) {
        [window center];
    }
    [window makeKeyAndOrderFront: self];
    [pool drain];

    return session;
}

- (NSModalResponse) runModalSession: (NSModalSession) session {
    return [self _runModalSession: session untilDate: [NSDate date]];
}

// Whether the modal window of the session, or a sheet attached to it (or to a sheet of it), is `window`: the
// windows the user can work with while the session runs.
static BOOL isModalWindowOrItsSheet(NSWindow *window, NSWindow *modalWindow) {
    for (NSWindow *candidate = modalWindow; candidate != nil; candidate = [candidate attachedSheet]) {
        if (candidate == window)
            return YES;
    }
    return NO;
}

- (BOOL) _isModalWindowOrItsSheet: (NSWindow *) window {
    return isModalWindowOrItsSheet(window, [self modalWindow]);
}

// Processes the events that arrive until the date; returns the stop code. runModalSession: passes the current date
// (poll), runModalForWindow: a short time ahead, so that a modal loop sleeps between events instead of spinning.
- (NSModalResponse) _runModalSession: (NSModalSession) session untilDate: (NSDate *) untilDate {
    while ([session stopCode] == NSRunContinuesResponse) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSEvent *event = [self nextEventMatchingMask: NSAnyEventMask
                                           untilDate: untilDate
                                              inMode: NSModalPanelRunLoopMode
                                             dequeue: YES];

        if (event == nil) {
            [pool release];
            break;
        }

        NSWindow *window = [event window];

        // QUIRK: the Escape key does not end the session; it goes to the window like any other key, where a button can have it as
        // its key equivalent. Undocumented; black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-modal-escape.m
        if (isModalWindowOrItsSheet(window, [session modalWindow]) || [window worksWhenModal])
            [self sendEvent: event];
        else if ([event type] == NSLeftMouseDown)
            [[session modalWindow] makeKeyAndOrderFront: self];
        else {
            // We need to preserve some events which are not processed in the
            // modal loop and requeue them. The particular case we need to
            // handle is mouse down. run modal. then actually receive the mouse
            // up when the modal is done. So we know this works in Cocoa, save
            // the mouse up here. We don't want to save mouse moved or such.
            // There is kind of adhoc, probably a better way to do it, find out
            // which combinations should work (e.g. mouse enter, do we get mouse
            // exit?)
            if ([[session unprocessedEvents] count] == 0) {
                switch ([event type]) {
                case NSLeftMouseUp:
                case NSRightMouseUp:
                    [session addUnprocessedEvent: event];
                    break;
                default:
                    // don't save
                    break;
                }
            }
        }
        [pool release];
    }

    return [session stopCode];
}

- (void) endModalSession: (NSModalSession) session {
    if (session != [NS_EXTRA(NSApplication, self)->_modalStack lastObject])
        [NSException
                 raise: NSInvalidArgumentException
                format: @"-[%@ %s] modal session %@ is not the current one %@",
                        [self class], sel_getName(_cmd), session,
                        [NS_EXTRA(NSApplication, self)->_modalStack lastObject]];

    for (NSEvent *requeue in [session unprocessedEvents]) {
        [self postEvent: requeue atStart: YES];
    }

    [[session modalWindow] _showMenuViewIfNeeded];
    [NS_EXTRA(NSApplication, self)->_modalStack removeLastObject];
}

- (void) stopModalWithCode: (NSModalResponse) code {
    // This should silently ignore any attempt to end a session when there is
    // none.
    [[NS_EXTRA(NSApplication, self)->_modalStack lastObject] stopModalWithCode: code];
}

- (void) _mainThreadRunModalForWindow: (NSMutableDictionary *) values {
    NSWindow *window = [values objectForKey: @"NSWindow"];

    NSModalSession session = [self beginModalSessionForWindow: window];
    NSModalResponse result;

    // Wait for events a short while at a time: the window's own stop (from a timer or a button) is noticed within
    // that time, and the thread is not kept busy in between.
    while ((result = [self _runModalSession: session
                                  untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]]) ==
           NSRunContinuesResponse)
        ;
    [self endModalSession: session];

    [values setObject: [NSNumber numberWithInteger: result] forKey: @"result"];
}

- (NSModalResponse) runModalForWindow: (NSWindow *) window {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    [values setObject: window forKeyedSubscript: @"NSWindow"];

    [self performSelectorOnMainThread: @selector(_mainThreadRunModalForWindow:)
                           withObject: values
                        waitUntilDone: YES
                                modes: [NSArray arrayWithObjects:
                                    NSDefaultRunLoopMode,
                                    NSModalPanelRunLoopMode, nil
                                ]];

    NSNumber *result = [values objectForKey: @"result"];

    return [result integerValue];
}

- (void) stopModal {
    [self stopModalWithCode: NSRunStoppedResponse];
}

- (void) abortModal {
    [self stopModalWithCode: NSRunAbortedResponse];
}

// cancel modal windows
- (void) cancel: sender {
    if ([self modalWindow] != nil)
        [self abortModal];
}

- (void) cancelOperation: sender {
    [self cancel: sender];
}

- (void) beginSheet: (NSWindow *) sheet
        modalForWindow: (NSWindow *) window
         modalDelegate: (id) modalDelegate
        didEndSelector: (SEL) didEndSelector
           contextInfo: (void *) contextInfo
{
    NSSheetContext *context =
            [NSSheetContext sheetContextWithSheet: sheet
                                    modalDelegate: modalDelegate
                                   didEndSelector: didEndSelector
                                      contextInfo: contextInfo
                                            frame: [sheet frame]];

    if ([[NSUserDefaults standardUserDefaults]
                boolForKey: @"NSRunAllSheetsAsModalPanel"]) {
        // Center the sheet on the window.
        NSPoint windowCenter =
                NSMakePoint(NSMidX([window frame]), NSMidY([window frame]));
        NSPoint sheetCenter =
                NSMakePoint(NSMidX([sheet frame]), NSMidY([sheet frame]));
        NSPoint origin = [sheet frame].origin;
        origin.x += windowCenter.x - sheetCenter.x;
        origin.y += windowCenter.y - sheetCenter.y;
        [sheet setFrameOrigin: origin];
        [sheet _setSheetContext: context];
        [sheet setLevel: NSModalPanelWindowLevel];
        [sheet _setNormalLevelWhileInactive];
        NSModalSession session = [self beginModalSessionForWindow: sheet];
        [context setModalSession: session];

        while ([NSApp runModalSession: session] == NSRunContinuesResponse) {
            [[NSRunLoop currentRunLoop] runMode: NSModalPanelRunLoopMode
                                     beforeDate: [NSDate distantFuture]];
        }
        [self endModalSession: session];
    } else {
        [window _attachSheetContextOrderFrontAndAnimate: context];
    }
}

- (void) endSheet: (NSWindow *) sheet returnCode: (NSModalResponse) returnCode {
    if ([[NSUserDefaults standardUserDefaults]
                boolForKey: @"NSRunAllSheetsAsModalPanel"]) {
        NSSheetContext *context = [sheet _sheetContext];
        NSModalSession session = [context modalSession];
        [session stopModalWithCode: NSRunStoppedResponse];

        IMP function = [[context modalDelegate]
                methodForSelector: [context didEndSelector]];
        if (function != NULL) {
            ((void(*)(id, SEL, id, NSModalResponse, void *))function)([context modalDelegate], [context didEndSelector], sheet,
                     returnCode, [context contextInfo]);
        }
        [sheet _setSheetContext: nil];
    } else {
        NSInteger count = [_windows count];

        while (--count >= 0) {
            NSWindow *check = [_windows objectAtIndex: count];
            NSSheetContext *context = [check _sheetContext];
            IMP function;

            if ([context sheet] == sheet) {
                [[context retain] autorelease];

                [check _detachSheetContextAnimateAndOrderOut];

                function = [[context modalDelegate]
                        methodForSelector: [context didEndSelector]];
                if (function != NULL)
                    ((void(*)(id, SEL, id, NSModalResponse, void *))function)([context modalDelegate], [context didEndSelector],
                             sheet, returnCode, [context contextInfo]);

                return;
            }
        }

        // QUIRK: endSheet:returnCode: for the window of the running modal session (a panel shown with
        // runModalForWindow:, never attached as a sheet) ends that session, and runModalForWindow: returns the
        // return code. Not documented. Evidence: black-box observation on macOS 10.14.4 i386 (tier 2); older
        // third-party update panels end their modal panel this way.
        // Test: test_quirk_endsheet_ends_modal_session in appkit_modal_end_sheet.m (guest test)
        if (sheet != nil && sheet == [self modalWindow])
            [self stopModalWithCode: returnCode];
    }
}

- (void) endSheet: (NSWindow *) sheet {
    [self endSheet: sheet returnCode: NSRunStoppedResponse];
}

- (void) reportException: (NSException *) exception {
    // macOS logs "*** <reason>" and then the stack to the unified log; NSLog keeps both on stderr.
    NSLog(@"*** %@", [exception reason]);
    NSArray *symbols = [exception callStackSymbols];
    if ([symbols count] > 0)
        NSLog(@"%@", symbols);
}

- (void) _attentionTimer: (NSTimer *) timer {
    [_windows makeObjectsPerformSelector: @selector(_flashWindow)];
}

- (int) requestUserAttention: (NSRequestUserAttentionType) attentionType {
    [NS_EXTRA(NSApplication, self)->_attentionTimer invalidate];
    NS_EXTRA(NSApplication, self)->_attentionTimer =
            [NSTimer scheduledTimerWithTimeInterval: 3
                                             target: self
                                           selector: @selector(_attentionTimer:)
                                           userInfo: nil
                                            repeats: YES];

    return 0;
}

- (void) cancelUserAttentionRequest: (int) requestNumber {
    // There is only ever one request, so any number cancels it.
    [NS_EXTRA(NSApplication, self)->_attentionTimer invalidate];
    NS_EXTRA(NSApplication, self)->_attentionTimer = nil;
}

- (void) runPageLayout: sender {
    [[NSPageLayout pageLayout] runModal];
}

- (void) orderFrontColorPanel: (id) sender {
    [[NSColorPanel sharedColorPanel] orderFront: sender];
}

- (void) orderFrontCharacterPalette: sender {
    NSUnimplementedMethod();
}

- (void) hide: (id) sender {
    // Deactivates the application and hides all windows.
    if (NS_EXTRA(NSApplication, self)->_isHidden) {
        return;
    }
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSApplicationWillHideNotification
                          object: self];
    // Do no use orderOut here ist causes the application to quit if no window
    // is visible.
    [_windows
            makeObjectsPerformSelector: @selector(_forcedHideForDeactivation)];
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSApplicationDidHideNotification
                          object: self];
    NS_EXTRA(NSApplication, self)->_isHidden = YES;
    _CGSSetProcessHidden(true);
    [self _updateOcclusionState];
}

- (void) hideOtherApplications: sender {
    pid_t me = getpid();
    for (NSRunningApplication *app in [[NSWorkspace sharedWorkspace] runningApplications]) {
        if ([app processIdentifier] == me)
            continue;
        if ([app activationPolicy] != NSApplicationActivationPolicyRegular)
            continue;
        if (![app isHidden])
            [app hide];
    }
}

- (void) unhide: sender {

    if (NS_EXTRA(NSApplication, self)->_isHidden) {
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSApplicationWillUnhideNotification
                              object: self];
        [_windows makeObjectsPerformSelector: @selector
                  (_showForActivation)]; // only shows previously hidden windows
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSApplicationDidUnhideNotification
                              object: self];
    }
    NS_EXTRA(NSApplication, self)->_isHidden = NO;
    _CGSSetProcessHidden(false);
    [self _updateOcclusionState];
    //[self activateIgnoringOtherApps:NO]
}

- (void) unhideAllApplications: sender {
    if (NS_EXTRA(NSApplication, self)->_isHidden)
        [self unhideWithoutActivation];
    pid_t me = getpid();
    for (NSRunningApplication *app in [[NSWorkspace sharedWorkspace] runningApplications]) {
        if ([app processIdentifier] == me)
            continue;
        if ([app isHidden])
            [app unhide];
    }
}

- (void) unhideWithoutActivation {
    if (NS_EXTRA(NSApplication, self)->_isHidden) {

        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSApplicationWillUnhideNotification
                              object: self];
        [_windows makeObjectsPerformSelector: @selector
                  (_showForActivation)]; // only shows previously hidden windows
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSApplicationDidUnhideNotification
                              object: self];
    }
    NS_EXTRA(NSApplication, self)->_isHidden = NO;
    _CGSSetProcessHidden(false);
    [self _updateOcclusionState];
}

- (void) stop: sender {
    if ([NS_EXTRA(NSApplication, self)->_modalStack lastObject] != nil) {
        [self stopModal];
        return;
    }

    _running = NO;
}

// -applicationShouldTerminate: or a NSTerminateLater reply is outstanding, and what the reply said.
static BOOL terminateReplyPending, terminateReply;
// How many calls of a termination are on the stack, and which termination is the current one.
static NSUInteger terminateDepth, terminateAttempt;

- (void) terminate: sender {
    NSDocumentController *controller = [NSDocumentController sharedDocumentController];

    if (NS_EXTRA(NSApplication, self)->_terminateInProgress) {
        // The first request is still being answered. With nothing of it running or on screen its answer may
        // never come (an exception, a callback that is not made), so it is given up and asked anew.
        if (terminateDepth > 0 || [self _hasSheetOrModalSession])
            return;
        [controller _abandonReviews];
    }
    NS_EXTRA(NSApplication, self)->_terminateInProgress = YES;
    terminateReplyPending = NO;
    terminateAttempt++;
    [controller _forgetAnswers];
    // The windows are saved before the documents close them.
    NS_DURING [self _saveRestorableStateForTermination];
    NS_HANDLER [self reportException: localException];
    NS_ENDHANDLER

    terminateDepth++;
    NS_DURING
    [controller reviewUnsavedDocumentsWithAlertTitle: nil
                                         cancellable: YES
                                            delegate: self
                                didReviewAllSelector: @selector(_documentController:didReviewAll:contextInfo:)
                                         contextInfo: (void *) terminateAttempt];
    NS_HANDLER
    terminateDepth--;
    [self _cancelTermination];
    [localException raise];
    NS_ENDHANDLER
    terminateDepth--;
}

- (BOOL) _hasSheetOrModalSession {
    if ([self modalWindow] != nil)
        return YES;
    for (NSWindow *window in _windows) {
        // A window closed by code can keep a sheet that nobody will ever answer.
        if (([window isVisible] || [window isMiniaturized]) && [window attachedSheet] != nil)
            return YES;
    }
    return NO;
}

- (void) _cancelTermination {
    terminateReplyPending = NO;
    NS_EXTRA(NSApplication, self)->_terminateInProgress = NO;
    // They hold the documents, closed ones too.
    [[NSDocumentController sharedDocumentController] _forgetAnswers];
}

// NSTerminateLater: the application runs in the modal panel mode until it replies.
- (BOOL) _waitForTerminateReply {
    while (terminateReplyPending) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];

        NS_DURING
        NSEvent *event = [self nextEventMatchingMask: NSAnyEventMask
                                           untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                              inMode: NSModalPanelRunLoopMode
                                             dequeue: YES];

        if (event != nil)
            [self sendEvent: event];
        NS_HANDLER [self reportException: localException];
        NS_ENDHANDLER
        [pool release];
    }
    return terminateReply;
}

- (void) _documentController: (NSDocumentController *) docController
                didReviewAll: (BOOL) didReviewAll
                 contextInfo: (void *) info
{
    // callback method for terminate:
    if (info != (void *) terminateAttempt || !NS_EXTRA(NSApplication, self)->_terminateInProgress)
        return;

    BOOL quit = didReviewAll;

    terminateDepth++;
    NS_DURING
    if (quit && [_delegate respondsToSelector: @selector(applicationShouldTerminate:)]) {
        terminateReplyPending = YES;
        NSApplicationTerminateReply answer = [_delegate applicationShouldTerminate: self];

        if (answer == NSTerminateLater)
            quit = [self _waitForTerminateReply];
        else
            quit = answer == NSTerminateNow;
        terminateReplyPending = NO;
    }

    if (quit)
        [self _finishTermination];
    else
        [self _cancelTermination];
    NS_HANDLER
    terminateDepth--;
    [self _cancelTermination];
    [localException raise];
    NS_ENDHANDLER
    terminateDepth--;
}

- (void) _finishTermination {
    NSDocumentController *controller = [NSDocumentController sharedDocumentController];

    // Opened or changed since its answer, by the user, the delegate or anything else: asked again.
    if ([controller _hasUnansweredChanges])
        [controller _reviewChangesWithDelegate: self
                          didReviewAllSelector: @selector(_documentController:didReviewChanges:contextInfo:)
                                   contextInfo: (void *) terminateAttempt];
    else
        [self _documentController: controller didReviewChanges: YES contextInfo: (void *) terminateAttempt];
}

- (void) _documentController: (NSDocumentController *) docController
            didReviewChanges: (BOOL) didReviewAll
                 contextInfo: (void *) info
{
    if (info != (void *) terminateAttempt || !NS_EXTRA(NSApplication, self)->_terminateInProgress)
        return;
    if (!didReviewAll) {
        [self _cancelTermination];
        return;
    }

    terminateDepth++;
    NS_DURING
    // Quitting is certain, so the documents close.
    for (NSDocument *document in [[[docController documents] copy] autorelease])
        [document close];
    // The process is really exiting now, so the next launch must not treat it as a crash.
    [self _removeWindowSessionMarker];
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSApplicationWillTerminateNotification
                          object: self];
    [NSDocument _waitForBackgroundSaves];
    exit(0);
    NS_HANDLER
    terminateDepth--;
    [self _cancelTermination];
    [localException raise];
    NS_ENDHANDLER
}

- (void) replyToApplicationShouldTerminate: (BOOL) terminate {
    if (terminateReplyPending) {
        // The reply is in place before the wait, maybe on another thread, sees that it is.
        terminateReply = terminate;
        terminateReplyPending = NO;
    } else if (terminate && !NS_EXTRA(NSApplication, self)->_terminateInProgress) {
        // Not asked for: still not a way past unsaved changes.
        NS_EXTRA(NSApplication, self)->_terminateInProgress = YES;
        terminateAttempt++;
        [[NSDocumentController sharedDocumentController] _forgetAnswers];
        [self _finishTermination];
    }
}

- (void) replyToOpenOrPrint: (NSApplicationDelegateReply) reply {
    NSUnimplementedMethod();
}

- (void) arrangeInFront: sender {
    if ([[NSScreen screens] count] == 0)
        return;
#define CASCADE_DELTA 20 // ? isn't there a call for this?
    NSMutableArray *visibleWindows = [NSMutableArray new];
    NSRect rect = [[[NSScreen screens] objectAtIndex: 0] frame], winRect;
    NSArray *windowsItems = [[self windowsMenu] itemArray];
    int i, count = [windowsItems count];

    for (i = 0; i < count; ++i) {
        id target = [[windowsItems objectAtIndex: i] target];

        if ([target isKindOfClass: [NSWindow class]])
            [visibleWindows addObject: target];
    }

    count = [visibleWindows count];
    if (count == 0)
        return;

    // find screen center.
    // subtract window w,h /2
    winRect = [[visibleWindows objectAtIndex: 0] frame];
    rect.origin.x = (rect.size.width / 2) - (winRect.size.width / 2);
    rect.origin.x -= count * CASCADE_DELTA / 2;
    rect.origin.x = floor(rect.origin.x);

    rect.origin.y = (rect.size.height / 2) + (winRect.size.height / 2);
    rect.origin.y += count * CASCADE_DELTA / 2;
    rect.origin.y = floor(rect.origin.y);

    for (i = 0; i < count; ++i) {
        [[visibleWindows objectAtIndex: i] setFrameTopLeftPoint: rect.origin];
        [[visibleWindows objectAtIndex: i] orderFront: nil];

        rect.origin.x += CASCADE_DELTA;
        rect.origin.y -= CASCADE_DELTA;
    }
}

// This is a method removed from official headers in 10.4,
// but it still exists and is widely used.
// The application menu is the first menu of the main menu; a menu given here is only kept. Setting it leaves the main
// menu as it is (black-box, macOS 26.7.3).
- (void) setAppleMenu: (NSMenu *) menu {
    [menu retain];
    [NS_EXTRA(NSApplication, self)->_appleMenu release];
    NS_EXTRA(NSApplication, self)->_appleMenu = menu;
}

- (NSMenu *) servicesMenu {
    return [[NSApp mainMenu] _menuWithName: @"_NSServicesMenu"];
}

- (void) setServicesMenu: (NSMenu *) menu {
    [NS_EXTRA(NSApplication, self)->_servicesMenu autorelease];

    if ([menu _name] == nil) {
        [menu _setMenuName: @"_NSServicesMenu"];
    }

    NS_EXTRA(NSApplication, self)->_servicesMenu = [menu retain];
}

- (NSMenu *) helpMenu {
    return NS_EXTRA(NSApplication, self)->_helpMenu;
}

- (void) setHelpMenu: (NSMenu *) menu {
    [NS_EXTRA(NSApplication, self)->_helpMenu autorelease];

    [NS_EXTRA(NSApplication, self)->_helpMenu _setMenuName: @""];
    [menu _setMenuName: @"_NSHelpMenu"];

    NS_EXTRA(NSApplication, self)->_helpMenu = [menu retain];
}

// Interface Builder connects NSApplication's dockMenu outlet via KVC.
- (NSMenu *) _dockMenu {
    return NS_EXTRA(NSApplication, self)->_dockMenuOutlet;
}

- (void) _setDockMenu: (NSMenu *) menu {
    NSMenu *old = NS_EXTRA(NSApplication, self)->_dockMenuOutlet;
    if (old == menu) {
        return;
    }
    NS_EXTRA(NSApplication, self)->_dockMenuOutlet = [menu retain];
    [old release];
}

- servicesProvider {
    return nil;
}

- (void) setServicesProvider: provider {
}

- (void) registerServicesMenuSendTypes: (NSArray *) sendTypes
                           returnTypes: (NSArray *) returnTypes
{
    // tiredofthesewarnings NSUnsupportedMethod();
}

- validRequestorForSendType: (NSString *) sendType
                 returnType: (NSString *) returnType
{
    NSUnimplementedMethod();
    return nil;
}

- (void) orderFrontStandardAboutPanel: sender {
    // No options: show the panel with its defaults.
    [self _orderFrontStandardAboutPanelWithOptions: nil];
}

// Only exists to make the run loop deliver a first event after launch.
- (void) _firstEventTimerFired: (NSTimer *) timer {
}

- (void) orderFrontStandardAboutPanelWithOptions: (NSDictionary *) options {
    [self _orderFrontStandardAboutPanelWithOptions: options];
}

- (void) _orderFrontStandardAboutPanelWithOptions:
        (nullable NSDictionary *) options
{
    NSSystemInfoPanel *standardAboutPanel =
            [[NSSystemInfoPanel standardAboutPanel] retain];
    [standardAboutPanel showInfoPanel: self withOptions: options];
}

- (void) activateContextHelpMode: sender {
    NSUnimplementedMethod();
}

- (void) showGuessPanel: sender {
    [[[NSSpellChecker sharedSpellChecker] spellingPanel]
            makeKeyAndOrderFront: self];
}

- (void) showHelp: sender {
    NSString *helpBookFolder = [[[NSBundle mainBundle] infoDictionary]
            objectForKey: @"CFBundleHelpBookFolder"];
    if (helpBookFolder != nil) {
        BOOL isDir;
        NSString *folder =
                [[NSBundle mainBundle] pathForResource: helpBookFolder
                                                ofType: nil];
        if (folder != nil &&
            [[NSFileManager defaultManager] fileExistsAtPath: folder
                                                 isDirectory: &isDir] &&
            isDir) {
            NSBundle *helpBundle = [NSBundle bundleWithPath: folder];
            if (helpBundle) {
                NSString *helpBookName = [[helpBundle infoDictionary]
                        objectForKey: @"CFBundleHelpTOCFile"];
                if (helpBookName != nil) {
                    NSString *helpFilePath =
                            [helpBundle pathForResource: helpBookName
                                                 ofType: nil];
                    if (helpFilePath) {
                        if ([[NSWorkspace sharedWorkspace]
                                           openFile: helpFilePath
                                    withApplication: @"Help Viewer"] == YES) {
                            return;
                        }
                    }
                }
                // Perhaps there's an index.html file that'll be usable?
                NSString *helpFilePath = [helpBundle pathForResource: @"index"
                                                              ofType: @"html"];
                if (helpFilePath) {
                    if ([[NSWorkspace sharedWorkspace]
                                       openFile: helpFilePath
                                withApplication: @"Help Viewer"] == YES) {
                        return;
                    }
                }
            }
        }
    }

    NSString *processName = [[NSProcessInfo processInfo] processName];
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText: NSLocalizedStringFromTableInBundle(
                                   @"Help", nil,
                                   [NSBundle bundleForClass: [NSApplication
                                                                     class]],
                                   @"Help alert title")];
    [alert setInformativeText:
                    [NSString stringWithFormat:
                                      NSLocalizedStringFromTableInBundle(
                                              @"Help isn't available for %@.",
                                              nil,
                                              [NSBundle bundleForClass:
                                                                [NSApplication
                                                                        class]],
                                              @""),
                                      processName]];
    [alert runModal];
    [alert release];
}

- (NSDockTile *) dockTile {
    return NS_EXTRA(NSApplication, self)->_dockTile;
}

// Darling has no login session that relaunches applications, and the setting cannot be read
// back through the public API, so these have nothing to record.
- (void) disableRelaunchOnLogin {
}

- (void) enableRelaunchOnLogin {
}

- (void) doCommandBySelector: (SEL) selector {
    if ([_delegate respondsToSelector: selector])
        [_delegate performSelector: selector withObject: nil];
    else
        [super doCommandBySelector: selector];
}

- (void) _addWindow: (NSWindow *) window {
    [_windows addObject: window];
}

// Whether the focus of the window says nothing about the application, which is not active and stays so.
- (BOOL) _focusLeavesInactive: (NSWindow *) window {
    return !NS_EXTRA(NSApplication, self)->_isActive && [window _isNonactivatingPanel];
}

- (void) _windowWillBecomeActive: (NSWindow *) window {
    if ([self _focusLeavesInactive: window])
        return;
    [NS_EXTRA(NSApplication, self)->_attentionTimer invalidate];
    NS_EXTRA(NSApplication, self)->_attentionTimer = nil;

    if (![self isActive]) {
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSApplicationWillBecomeActiveNotification
                              object: self];
    }
}

// The display backend reports the input focus moving between two windows of
// the application as the focus leaving one window and then arriving in the
// other. The application must not resign in between, as on macOS, so the
// decision to resign is taken once the current run-loop pass has finished,
// and is dropped when a window has taken the focus by then.
static BOOL resignPending;
// Set when the window system itself reported another client having the focus.
static BOOL resignForced;

static NSTimeInterval lastActivationTime;

- (NSTimeInterval) _lastActivationTime {
    return lastActivationTime;
}

- (void) _windowDidBecomeActive: (NSWindow *) window {
    if ([self _focusLeavesInactive: window])
        return;
    resignPending = NO;
    lastActivationTime = NSEventCurrentTime();
    // A window of this process has the input focus, which makes the process the front process:
    // CoreGraphics reports that itself from the window system's focus (and tells the other processes;
    // NSWorkspace's frontmostApplication follows it).
    // The application that resigned while the focus stayed in its windows gets no new report from the window system
    // (the focus did not arrive again), so it reports the focus here, when the window system's keyboard focus is
    // in one of its windows (a backend that does not report its keyboard focus is unchanged). A no-op for one that
    // is the front process.
    if ([self activationPolicy] != NSApplicationActivationPolicyProhibited) {
        if (_CGSNativeConnectionKeyboardFocus() != NULL)
            _CGSNativeFocusReport(YES);
        [self _publishActivation];
    }
    if (!NS_EXTRA(NSApplication, self)->_isActive) {
        NS_EXTRA(NSApplication, self)->_isActive = YES;
        [self _updateSecureEventInput];
        [_windows makeObjectsPerformSelector: @selector(_updateLevelForActivation)];
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSApplicationDidBecomeActiveNotification
                              object: self];
    }
}

- (void) _windowWillBecomeDeactive: (NSWindow *) window {
    if ([self _focusLeavesInactive: window])
        return;
    if (![self isActiveExcludingWindow: window] && !resignPending) {
        resignPending = YES;
#if __BLOCKS__
        CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{
            [self _resignIfNoWindowIsActive];
        });
        CFRunLoopWakeUp(CFRunLoopGetMain());
#else
        [self performSelectorOnMainThread: @selector(_resignIfNoWindowIsActive)
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
#endif /* __BLOCKS__ */
    }
}

- (void) _windowDidBecomeDeactive: (NSWindow *) window {
    // Resigning, if it happens, is decided by -_resignIfNoWindowIsActive.
}

// Whether a window of the application, other than the ones AppKit makes for
// itself (menus, tool tips, the menu bar), is shown or minimized.
- (BOOL) _hasOnScreenWindow {
    for (NSWindow *window in _windows) {
        if ([window styleMask] & NSAppKitPrivateWindow)
            continue;
        if ([window isVisible] || [window isMiniaturized])
            return YES;
    }
    return NO;
}

// The window system reports that another client has the input focus. An application becomes active at the
// end of launching whether or not a window of it ever takes the focus, so for one whose windows never held
// the focus (they cannot become key, or are never shown) no focus-out arrives that would end it. Without
// this it would stay active for good and keep asking for the focus when its windows are ordered in. An
// application one of whose windows still has the focus waits for the focus-out for that window instead.
- (void) _systemFocusMovedToAnotherClient {
    if (!NS_EXTRA(NSApplication, self)->_isActive || activationInProgress)
        return;
    resignPending = YES;
    resignForced = YES;
    [self _resignIfNoWindowIsActive];
}

// The focus leaving the last window of the application because that window
// was closed or hidden is not the user activating another application: the
// application stays active, and keeps its menu bar, until another application
// is activated. The focus leaving a window that is still shown resigns.

- (void) _resignIfNoWindowIsActive {
    if (!resignPending)
        return;
    resignPending = NO;
    BOOL forced = resignForced;
    resignForced = NO;
    if ([self isActiveExcludingWindow: nil])
        return;
    if (!forced && ![self _hasOnScreenWindow])
        return;
    // A window of the application that was made key and shown a moment ago is about to receive the focus, which
    // the window system reports after its own pass (as when a window is closed while its successor is ordered
    // in). The focus that left the previous window did not go to another application.
    // Nor does a nonactivating panel of another application that has the focus make that one active.
    if (!forced) {
        if (_CGSNativeConnectionNonactivatingWindowHasFocus())
            return;
        for (NSWindow *window in _windows)
            if ([window _awaitsPlatformActivation])
                return;
    }

    [self _resignActiveResigningWindows: NO];
}

- (void) _resignActiveResigningWindows: (BOOL) resignWindows {
    if (deactivationInProgress)
        return;
    deactivationInProgress = YES;
    @try {
        // The system's front process is no longer this application when the notifications go out, as on
        // macOS: the front process observers (HIToolbox's application events) run before them.
        _CGSResignFrontProcess(getpid());
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSApplicationWillResignActiveNotification
                              object: self];
        NS_EXTRA(NSApplication, self)->_isActive = NO;
        if (resignWindows) {
            NSArray *snapshot = [_windows copy];
            for (NSWindow *window in snapshot)
                [window _clearActiveForDeactivation];
            [snapshot release];
        }
        [self _updateSecureEventInput];
        [_windows makeObjectsPerformSelector: @selector(_updateLevelForActivation)];

        // Exposed menus are running tight event tracking loops and would remain
        // visible when the app deactivates (making the UI less than community
        // minded) - unfortunately because they're in these tracking loops
        // they're waiting on events and even though they could receive the
        // notification sent here they can't deal with it until an event is
        // received to let them proceed. This special event type was added to
        // help them get unstuck and remove the menu on deactivation
        NSEvent *appKitEvent = [NSEvent otherEventWithType: NSAppKitDefined
                                                  location: NSZeroPoint
                                             modifierFlags: 0
                                                 timestamp: NSEventCurrentTime()
                                               windowNumber: 0
                                                     context: nil
                                                     subtype: NSApplicationDeactivated
                                                       data1: 0
                                                       data2: 0];
        [self postEvent: appKitEvent atStart: YES];

        if (resignWindows) {
            NSWindow *key = [[self _windowWithKeyStatus] retain];
            if (key != nil) {
                [self _setKeyWindow: nil];
                [key resignKeyWindow];
                [key _updatePlatformPresentation];
                [key release];
            }
            NSWindow *main = [[self _windowWithMainStatus] retain];
            if (main != nil) {
                [self _setMainWindow: nil];
                [main resignMainWindow];
                [main _updatePlatformPresentation];
                [main release];
            }
            [self _checkForAppActivation];
        } else {
            // The focus left a nonactivating panel while the application was still active, so the panel stayed key then (see
            // -[NSWindow platformWindowDeactivated:checkForAppDeactivation:]). The keyboard is with another application now.
            NSWindow *key = [[self _windowWithKeyStatus] retain];
            if ([key _isNonactivatingPanel]) {
                [self _setKeyWindow: nil];
                [key resignKeyWindow];
                [key _updatePlatformPresentation];
            }
            [key release];
        }

        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSApplicationDidResignActiveNotification
                              object: self];
    }
    @finally {
        deactivationInProgress = NO;
    }
}

// private method called when the application is reopened
- (void) _reopen {
    BOOL doReopen = YES;
    if ([_delegate respondsToSelector: @selector
                   (applicationShouldHandleReopen:hasVisibleWindows:)])
        doReopen = [_delegate applicationShouldHandleReopen: self
                                          hasVisibleWindows: !NS_EXTRA(NSApplication, self)->_isHidden];
    if (!doReopen)
        return;
    if (NS_EXTRA(NSApplication, self)->_isHidden)
        [self unhide: nil];
}

+ (void) load {
    // Xcode expects this method to exist for some reason?
}

- (NSApplicationPresentationOptions) currentSystemPresentationOptions {
    return [self presentationOptions];
}

// Darling has no push service, so a registration can only fail, as it does for an application without the push
// entitlement on macOS.
// QUIRK: either form of registration marks the application as registered, the older one also keeps the types it was
// given, and each call is followed, on a later pass of the main run loop, by
// -application:didFailToRegisterForRemoteNotificationsWithError: with an NSOSStatusErrorDomain error of code 13 when
// the delegate implements it; -unregisterForRemoteNotifications clears the registration and the types. The
// registration stays marked after the failure. Not documented. Evidence: black-box observation of an application
// without the entitlement on macOS 26.7.3 and Mac OS X 10.14.4 (tier 2; probes cr1201c/probe1.m and probe4.m).
// Test: appkit-application-remote-notifications.
- (void) _failRemoteNotificationRegistration {
    id delegate = [self delegate];

    if ([delegate respondsToSelector: @selector(application:didFailToRegisterForRemoteNotificationsWithError:)]) {
        NSError *error = [NSError errorWithDomain: NSOSStatusErrorDomain code: 13 userInfo: nil];

        [delegate application: self didFailToRegisterForRemoteNotificationsWithError: error];
    }
}

- (void) registerForRemoteNotifications {
    NS_EXTRA(NSApplication, self)->_registeredForRemoteNotifications = YES;
    [self performSelector: @selector(_failRemoteNotificationRegistration) withObject: nil afterDelay: 0];
}

- (void) unregisterForRemoteNotifications {
    NS_EXTRA(NSApplication, self)->_registeredForRemoteNotifications = NO;
    NS_EXTRA(NSApplication, self)->_remoteNotificationTypes = NSRemoteNotificationTypeNone;
}

- (BOOL) isRegisteredForRemoteNotifications {
    return NS_EXTRA(NSApplication, self)->_registeredForRemoteNotifications;
}

- (void) registerForRemoteNotificationTypes: (NSRemoteNotificationType) types {
    NS_EXTRA(NSApplication, self)->_remoteNotificationTypes = types;
    [self registerForRemoteNotifications];
}

- (NSRemoteNotificationType) enabledRemoteNotificationTypes {
    return NS_EXTRA(NSApplication, self)->_remoteNotificationTypes;
}

- (NSApplicationPresentationOptions) presentationOptions {
    // Kept in CoreGraphics, where HIToolbox's SetSystemUIMode() and HideMenuBar() change the same state
    return _CGSPresentationOptions();
}

- (void) setPresentationOptions: (NSApplicationPresentationOptions) options {
    if (options & NSApplicationPresentationAutoHideDock &&
        options & NSApplicationPresentationHideDock) {
        [NSException raise: NSInvalidArgumentException
                    format: @"Both NSApplicationPresentationHideDock and "
                            @"NSApplicationPresentationAutoHideDock were "
                            @"specified; only one is allowed"];
    }

    if (options & NSApplicationPresentationHideMenuBar &&
        (options & NSApplicationPresentationHideDock) == 0) {
        [NSException raise: NSInvalidArgumentException
                    format: @"NSApplicationPresentationHideMenuBar specified "
                            @"without NSApplicationPresentationHideDock"];
    }

    if (options & NSApplicationPresentationAutoHideMenuBar &&
        options & NSApplicationPresentationHideMenuBar) {
        [NSException raise: NSInvalidArgumentException
                    format: @"Both NSApplicationPresentationHideMenuBar and "
                            @"NSApplicationPresentationAutoHideMenuBar were "
                            @"specified; only one is allowed"];
    }

    if ((options & NSApplicationPresentationDisableForceQuit ||
         options & NSApplicationPresentationDisableMenuBarTransparency ||
         options & NSApplicationPresentationDisableProcessSwitching ||
         options & NSApplicationPresentationDisableSessionTermination) &&
        (options & (NSApplicationPresentationHideDock |
                    NSApplicationPresentationAutoHideDock)) == 0) {
        [NSException
                 raise: NSInvalidArgumentException
                format: @"One of NSApplicationPresentationDisableForceQuit, "
                        @"NSApplicationPresentationDisableMenuBarTransparency, "
                        @"NSApplicationPresentationDisableProcessSwitching, or "
                        @"NSApplicationPresentationDisableSessionTermination "
                        @"was specified without either "
                        @"NSApplicationPresentationHideDock or "
                        @"NSApplicationPresentationAutoHideDock"];
    }
#if 0 // The behaviour exists but I couldn't reproduce it at High Sierra and
      // Mojave (need test in newer versions)
    if (
        options & NSApplicationPresentationAutoHideToolbar
        && (
            (options & NSApplicationPresentationFullScreen) == 0
            || (options & NSApplicationPresentationAutoHideMenuBar) == 0
        )
    ) {
        [NSException
                 raise: NSInvalidArgumentException
                format: @""];
    }
#endif

    _CGSSetPresentationOptions(options);
    [NSWindow _updateMenuStripsForMenuBarVisibility];
}

- (NSModalSession) beginModalSessionForWindow: (NSWindow *) window
                             relativeToWindow: (NSWindow *) parent {
    // GUESS: the existing modal engine has application scope.
    return [self beginModalSessionForWindow: window];
}

- (NSInteger) runModalForWindow: (NSWindow *) window
                 relativeToWindow: (NSWindow *) parent {
    // The legacy entry point uses the application-modal engine.
    return [self runModalForWindow: window];
}

- (BOOL) isProtectedDataAvailable {
    // Darling has no device-lock data protection state.
    return YES;
}

@end

// argc and argv are not read: the documents to open come from the process
// arguments when launching finishes (see -finishLaunching), as on macOS, so an
// argv that does not match the process arguments is harmless.
int NSApplicationMain(int argc, const char *argv[]) {
#ifndef DARLING
    __NSInitializeProcess(argc, argv);
#endif

    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSBundle *bundle = [NSBundle mainBundle];
    Class class = [bundle principalClass];
    NSString *nibFile = [[bundle infoDictionary] objectForKey: @"NSMainNibFile"];

    if (class == Nil)
        class = [NSApplication class];

    [class sharedApplication];

    NSStoryboard *storyboard = [NSStoryboard mainStoryboard];
    if (storyboard != nil)
        [storyboard _instantiateAsMainStoryboard];
    else if (nibFile != nil) {
        // An app that declares no NSMainNibFile (a SwiftUI app, or one that builds its UI in code)
        // has no main nib to load.
        nibFile = [nibFile stringByDeletingPathExtension];

        if (![NSBundle loadNibNamed: nibFile owner: NSApp])
            NSLog(@"Unable to load main nib file %@", nibFile);
    }

    [pool release];

    [NSApp run];

    return 0;
}

void NSUpdateDynamicServices(void) {
    // No-op: Darling has no Services registry to rescan, and the function returns nothing.
}

BOOL NSPerformService(NSString *itemName, NSPasteboard *pasteboard) {
    NSUnimplementedFunction();
    return NO;
}

BOOL NSApplicationLoad(void) {
    [NSApplication sharedApplication];
    return YES;
}

@implementation NSApplication (NSUserInterfaceItemSearching)

static BOOL isSearchWordCharacter(unichar character) {
    return character == '_' || [[NSCharacterSet alphanumericCharacterSet] characterIsMember: character];
}

// QUIRK: each word of the search string has to be the beginning of a word of the
// item, in any order, ignoring case but not diacritics; the found range is the
// whole first word that matches, and {NSNotFound, 0} without a match. The
// documentation only speaks of a search string. Evidence: black-box observation
// on macOS 10.14.4, 26.7.3 and 27.3 (tier 2).
// Test: tests/appkit-panel-and-print-settings.m (test_quirk_search_matches_word_beginnings)
- (BOOL) searchString: (NSString *) searchString
    inUserInterfaceItemString: (NSString *) itemString
                  searchRange: (NSRange) range
                   foundRange: (NSRange *) foundRange {
    NSUInteger length = [itemString length];
    NSRange first = NSMakeRange(NSNotFound, 0);
    if (foundRange != NULL)
        *foundRange = first;
    if (range.location > length || range.length > length - range.location)
        return NO;

    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [searchString componentsSeparatedByCharactersInSet:
                                                 [NSCharacterSet whitespaceAndNewlineCharacterSet]])
        if ([word length] != 0)
            [words addObject: word];
    if ([words count] == 0)
        return NO;

    NSMutableSet *missing = [NSMutableSet setWithArray: words];
    NSUInteger end = NSMaxRange(range);
    for (NSUInteger i = range.location; i < end; i++) {
        if (!isSearchWordCharacter([itemString characterAtIndex: i]) ||
            (i != 0 && isSearchWordCharacter([itemString characterAtIndex: i - 1])))
            continue;
        NSUInteger wordEnd = i;
        while (wordEnd < end && isSearchWordCharacter([itemString characterAtIndex: wordEnd]))
            wordEnd++;
        for (NSString *word in words) {
            if ([word length] > end - i ||
                [itemString compare: word options: NSCaseInsensitiveSearch range: NSMakeRange(i, [word length])] !=
                        NSOrderedSame)
                continue;
            [missing removeObject: word];
            if (first.location == NSNotFound)
                first = NSMakeRange(i, wordEnd - i);
        }
    }
    if ([missing count] != 0)
        return NO;
    if (foundRange != NULL)
        *foundRange = first;
    return YES;
}

// There is no system search service to forward the handler's results to, so
// registration is accepted and has no effect.
- (void) registerUserInterfaceItemSearchHandler: (id<NSUserInterfaceItemSearching>) handler {
}

- (void) unregisterUserInterfaceItemSearchHandler: (id<NSUserInterfaceItemSearching>) handler {
}

@end

@implementation NSApplication (NSWindowEnumeration)

#if __BLOCKS__
- (void) enumerateWindowsWithOptions: (NSWindowListOptions) options
                          usingBlock: (void (^)(NSWindow *window, BOOL *stop)) block
{
    if (block == nil)
        return;
    NSArray *windows = (options & NSWindowListOrderedFrontToBack)
                               ? [self orderedWindows]
                               : [[[self windows] copy] autorelease];
    BOOL stop = NO;
    for (NSWindow *window in windows) {
        block(window, &stop);
        if (stop)
            break;
    }
}
#endif /* __BLOCKS__ */

@end

@implementation NSApplication (NSWindowRestoration)

- (void) encodeRestorableStateWithCoder: (NSCoder *) coder {
    [super encodeRestorableStateWithCoder: coder];
    id delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(application:willEncodeRestorableState:)])
        [delegate application: self willEncodeRestorableState: coder];
}

- (void) restoreStateWithCoder: (NSCoder *) coder {
    [super restoreStateWithCoder: coder];
    id delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(application:didDecodeRestorableState:)])
        [delegate application: self didDecodeRestorableState: coder];
}

#if __BLOCKS__
- (BOOL) restoreWindowWithIdentifier: (NSString *) identifier
                               state: (NSCoder *) state
                   completionHandler: (void (^)(NSWindow *window, NSError *error)) completionHandler
{
    Class restorationClass = [NSWindow _restorationClassFromState: state];
    SEL selector = @selector(restoreWindowWithIdentifier:state:completionHandler:);
    if (restorationClass == Nil || ![restorationClass respondsToSelector: selector])
        return NO;
    [(Class<NSWindowRestoration>) restorationClass restoreWindowWithIdentifier: identifier
                                                                         state: state
                                                             completionHandler: completionHandler];
    return YES;
}
#endif /* __BLOCKS__ */

// The restoration phase at launch ends when no restoration class is outstanding; extending it
// holds NSApplicationDidFinishRestoringWindowsNotification back until -completeStateRestoration.
// Outside that phase they do nothing.
- (void) extendStateRestoration {
    [self _extendStateRestoration];
}

- (void) completeStateRestoration {
    [self _completeStateRestoration];
}

@end

// The application's speech (Edit > Speech: a context menu asks -isSpeaking to choose between "Start
// Speaking" and "Stop Speaking"). macOS answers all three: -isSpeaking is NO while nothing speaks and
// -stopSpeaking: does nothing then (black-box observation on macOS 10.14.4 and 26.7.3, tier 2).
// Darling has no speech synthesizer (NSSpeechSynthesizer is a stub), so nothing is ever spoken: a request to
// speak is logged once and dropped.
// Test: tests/appkit-application-speech.m
@implementation NSApplication (NSSpeech)

- (BOOL) isSpeaking {
    return NO;
}

- (void) speakString: (NSString *) string {
    static BOOL logged = NO;
    if (!logged) {
        logged = YES;
        NSLog(@"-[NSApplication speakString:]: no speech synthesizer in Darling, the text is not spoken");
    }
}

- (void) stopSpeaking: (id) sender {
}

@end

@implementation NSApplication (NSApplicationPerformanceTesting)

- (void) startedTest: (NSString *) name {
}

- (void) finishedTest: (NSString *) name {
}

- (void) failedTest: (NSString *) name withFailure: (NSString *) failureReason {
}

@end

NSAboutPanelOptionKey const NSAboutPanelOptionCredits = @"Credits";
NSAboutPanelOptionKey const NSAboutPanelOptionApplicationName = @"ApplicationName";
NSAboutPanelOptionKey const NSAboutPanelOptionApplicationIcon = @"ApplicationIcon";
NSAboutPanelOptionKey const NSAboutPanelOptionVersion = @"Version";
NSAboutPanelOptionKey const NSAboutPanelOptionApplicationVersion = @"ApplicationVersion";
NSString * const NSApplicationLaunchRemoteNotificationKey = @"NSApplicationLaunchRemoteNotificationKey";
NSNotificationName const NSApplicationDidChangeOcclusionStateNotification = @"NSApplicationDidChangeOcclusionStateNotification";

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSApplicationDidChangeAccessibilityEnhancedUserInterfaceNotification = @"NSApplicationDidChangeAccessibilityEnhancedUserInterfaceNotification";
#import <AppKit/NSCalledStandins-Private.h>

// Observed on macOS 26.1: called with a block, returns that same object, which did not fire within 0.5 s.
// SwiftUI calls it with an observer object (SwiftUI.ScrollViewHelper, which does not implement copying), so the
// argument is returned as is (+0), never copied. GUESS: the real semantics (idle-time callback, token for
// _NSUpdateCycleUnregisterIdleObserver) are unknown, so nothing is scheduled or fired.
id _NSUpdateCycleRegisterIdleObserver(id observer) {
    return observer;
}
