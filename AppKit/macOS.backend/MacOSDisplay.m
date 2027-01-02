/* Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#import "MacOSDisplay.h"

#import "../NSCGSDraggingManager.h"
#import "../NSWindow-Private.h"
#import "MacOSWindow.h"
#import <AppKit/NSErrors.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <CoreGraphics/CGSConnection.h>
#import <CoreGraphics/CGSWindow.h>
#import "MacOSMenuBar.h"
#import "MacOSMenuWindow.h"
#include <unistd.h>

@implementation MacOSDisplay

- (instancetype) init {
    // The connection is looked at before DarlingDisplay and NSDisplay set up what a display with a use has (the event
    // queue, the pointer controller, which keeps its display): a display that is refused leaves none of it behind.
    // The first connection loads the CoreGraphics backend, so its class can be looked up only after it.
    CGSConnectionID connectionID = CGSMainConnectionID();
    Class macOSConnection = NSClassFromString(@"CGSConnectionMacOS");
    CGSConnection *connection = connectionID != 0 ? _CGSConnectionForID(connectionID) : nil;
    if (macOSConnection == Nil || ![connection isKindOfClass: macOSConnection]) {
        [self release];
        return nil;
    }

    self = [super init];
    if (self == nil)
        return nil;

    // The process has one display and keeps it, so neither the list nor the observer is ever taken back.
    _windows = CFArrayCreateMutable(NULL, 0, NULL);
    _CGSSetNativeConnectionObserver(self);
    // A user who wants the menu in the windows (DarlingMenuBarStyle) gets it there.
    CGSMenuBarStyle style = _CGSMenuBarStyle();
    if (style != kCGSMenuBarStyleWindow && style != kCGSMenuBarStyleMainWindow)
        _menuBar = [[MacOSMenuBar alloc] initWithConnection: connection];
    if (_menuBar != nil)
        _CGSNativeConnectionSetGlobalMenuAvailable(YES); // the windows draw no menu
    return self;
}

// The screens come from the connection (-buildScreens), and the events from its doorbells: this display has nothing to
// read. A wait for events starts by taking what the doorbells have not drained yet.
- (void) willWaitForEvents {
    _CGSProcessNativeConnectionEvents();
}

- (void) nativeConnectionHostMenuItemChosen: (uint32_t) number {
    [_menuBar itemChosen: number];
}

- (void) nativeConnectionQuitRequested {
    [_menuBar quitRequested];
}

- (void) _mainMenuDidChange: (NSMenu *) menu {
    if (_menuBar != nil) {
        [_menuBar setMainMenu: menu];
        return;
    }
    if (_menuWindow == nil)
        _menuWindow = [MacOSMenuWindow new];
    [_menuWindow setMainMenu: menu];
}

#pragma mark - Windows

- (CGWindow *) newWindowWithDelegate: (NSWindow *) delegate {
    MacOSWindow *window = [[MacOSWindow alloc] initWithDelegate: delegate];
    // NSWindow keeps what this returns, and every later message to a nil platform window would silently do nothing.
    if (window == nil)
        [NSException raise: NSWindowServerCommunicationException
                    format: @"macOS.backend: the host could not make a window"];
    return window;
}

- (void) windowCreated: (MacOSWindow *) window {
    CFArrayAppendValue(_windows, window);
}

- (void) windowDestroyed: (MacOSWindow *) window {
    CFIndex index = CFArrayGetFirstIndexOfValue(_windows, CFRangeMake(0, CFArrayGetCount(_windows)), window);
    if (index >= 0)
        CFArrayRemoveValueAtIndex(_windows, index);
    if (_hostKeyWindow == window)
        _hostKeyWindow = nil;
    if (_programKeyWindow == window)
        _programKeyWindow = nil;
}

// The windows are numbered by their CoreGraphics ids, which CoreGraphics lists front to back. A window gets its place in
// the registry that maps numbers to windows when it is first asked for its number, so every window is asked first.
- (NSArray *) orderedWindowNumbers {
    for (CFIndex i = 0; i < CFArrayGetCount(_windows); i++)
        [(MacOSWindow *) CFArrayGetValueAtIndex(_windows, i) windowNumber];
    return _CGSOrderedToplevelWindowIDs();
}

#pragma mark - Keys

// The platform window of an NSWindow if it is one of this display's (a window that was closed has left the list and is no
// longer a window to remember, whatever the NSWindow still says), else nil.
- (MacOSWindow *) registeredPlatformWindowOf: (NSWindow *) window {
    // Looked up by address, before anything is sent to it: a closed window's platform window may be gone.
    id platform = [window _platformWindow];
    if (platform == nil || CFArrayGetFirstIndexOfValue(_windows, CFRangeMake(0, CFArrayGetCount(_windows)), platform) < 0)
        return nil;
    return [platform isKindOfClass: [MacOSWindow class]] ? platform : nil;
}

- (void) hostFocusSettled {
    _hostKeyWindow = [self registeredPlatformWindowOf: [NSApp keyWindow]];
    _programKeyWindow = nil;
}

- (void) hostActivated: (NSWindow *) window keyBefore: (NSWindow *) before {
    NSWindow *key = [NSApp keyWindow];
    if (key == window || key == before) {
        [self hostFocusSettled];
        return;
    }
    // A third window became key while the report ran (the program's windowDidBecomeKey): the host's focus found the window
    // that was key before, and the third one keeps the mark.
    _hostKeyWindow = [self registeredPlatformWindowOf: before];
    _programKeyWindow = nil;
}

// Whether the program made a window key: it is the key window, it is not the one that was key when the host's focus arrived (a
// sheet, a modal session or a hidden window can leave that one key, so "the host did not make it key" is not enough), and it is
// still shown. The mark is kept until the host's focus arrives again, or the window stops being key, closes or is hidden.
- (void) noteKeyWindow {
    MacOSWindow *key = [self registeredPlatformWindowOf: [NSApp keyWindow]];
    if (key != nil && key != _hostKeyWindow && [key keyEventWindow] != nil)
        _programKeyWindow = key;
    else if (key != _programKeyWindow || [_programKeyWindow keyEventWindow] == nil)
        _programKeyWindow = nil;
}

// The window a key event is for: the one that the host sent it to (kCGSTouchWindowNumber, which macOS.backend sets on every key
// event) and not the key window of the moment, which is one report of the host's focus late: keys typed in window A just
// before the focus went to B are A's, and the keys right after FOCUS 1 are the window's that got it. The exceptions are
// a key window that the program made key (it keeps the keys, as AppKit does everywhere else) and a window the user cannot
// type in: where that is a modal session or a sheet the keys go to the modal window or the sheet (-[MacOSWindow
// keyEventWindow]). A key for a window that is hidden or gone goes to the key window, as the display of AppKit does: the
// key is not dropped, as text typed ahead would be lost, but it can reach a default button there (a second Return for a panel the
// first one closed). That is the rule, and a known limit. The other accepted cost: a window that AppKit passed the key to (a window
// closed, a modal session ended) counts as the program's choice until the next report of the host's focus.
- (BOOL) windowNumber: (NSInteger *) windowNumber location: (NSPoint *) location forKeyEvent: (CGEventRef) event {
    NSInteger number = (NSInteger) CGEventGetIntegerValueField(event, kCGSTouchWindowNumber);
    MacOSWindow *named = nil;
    for (CFIndex i = 0; number != 0 && i < CFArrayGetCount(_windows); i++) {
        MacOSWindow *window = (MacOSWindow *) CFArrayGetValueAtIndex(_windows, i);
        if ([window windowNumber] == number)
            named = window;
    }
    // The report of a gain can close the window it is applied to: it is held while it is used.
    [[named retain] autorelease];
    [named applyPendingFocusGain];
    [self noteKeyWindow];
    // The program's key window keeps the keys (and where a modal session blocks it they go to the modal window).
    NSWindow *target = [(_programKeyWindow != nil ? _programKeyWindow : named) keyEventWindow];
    if (target == nil)
        return [super windowNumber: windowNumber location: location forKeyEvent: event];
    *windowNumber = [target windowNumber];
    *location = [target mouseLocationOutsideOfEventStream];
    return YES;
}

#pragma mark - Clipboard, drag and drop, pointer and unsupported calls

// NSPasteboard builds its pasteboards without asking the display.
- (NSPasteboard *) pasteboardWithName: (NSPasteboardName) name {
    [NSException raise: NSInvalidArgumentException format: @"macOS.backend: the display has no pasteboard"];
    return nil;
}

// nil while the connection takes no drags (-_dragAvailable); NSWindow asks for every window it makes and accepts nil.
- (NSDraggingManager *) draggingManager {
    return [NSCGSDraggingManager sharedManager];
}

// The host has no call to hide its cursor; the count is NSDisplay's.
static void logCursorOnce(void) {
    static BOOL logged;
    if (!logged) {
        logged = YES;
        NSLog(@"macOS.backend: host cursor is not hidden");
    }
}

- (void) hideCursor {
    logCursorOnce();
}

- (void) unhideCursor {
    logCursorOnce();
}

- (void) grabMouse: (BOOL) doGrab {
    // CGAssociateMouseAndMouseCursorPosition(true) reaches this with NO: that is the normal state.
    // A game that takes the pointer for itself is not wrong, the host only keeps it: said once, the pointer stays associated.
    static BOOL logged;
    if (doGrab && !logged) {
        logged = YES;
        NSLog(@"macOS.backend: the mouse cannot be disassociated from the pointer; it stays associated");
    }
}

- (void) warpMouse: (NSPoint) position {
    static BOOL logged;
    if (!logged) {
        logged = YES;
        NSLog(@"macOS.backend: the host pointer cannot be warped; it stays where it is");
    }
}

// The host has no call for a sound in interface v1.
- (void) beep {
    static const char bell = 0x07;
    (void) write(STDERR_FILENO, &bell, 1);
}

@end
