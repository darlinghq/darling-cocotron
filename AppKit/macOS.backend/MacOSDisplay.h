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

// macOS display backend: the windows of the application are windows of a macOS host, which a separate process makes and
// composites (see CoreGraphics/macOS.backend, whose connection this display uses; plans/gui-backend-contract.md is the
// plan). -init returns nil, which makes NSDisplay go on to the next backend, when CoreGraphics did not choose the macOS
// connection, so a guest without a host is left to the X11 and Wayland backends.
//
// MacOSDisplay subclasses DarlingDisplay, which holds the parts shared with the other backends (system colours, fonts,
// metrics, click counts). The screens, the events and the pointer are CoreGraphics'; the clipboard and drag and drop
// are not supported yet, and what the host cannot do raises an exception whose reason starts with "macOS.backend:".

#import "../private-include/AppKit/DarlingDisplay.h"
#import <CoreGraphics/CGSNativeConnection.h>

@class MacOSWindow, MacOSMenuWindow, MacOSMenuBar;

// The observer hears of the host's menu bar, and keeps the connection alive at shutdown (CGSShutdownServerConnections()
// returns early while there is one).
@interface MacOSDisplay : DarlingDisplay <CGSNativeConnectionObserver> {
    CFMutableArrayRef _windows; // MacOSWindow, not retained
    // The window that was key when the host's focus last arrived (or after its report), and the window that the program made key
    // since, if one is (a key window that differs from it): neither is retained, both are forgotten when the window goes.
    MacOSWindow *_hostKeyWindow, *_programKeyWindow;
    MacOSMenuBar *_menuBar;       // the main menu in the host's menu bar, nil when it has none for this process. Then:
    MacOSMenuWindow *_menuWindow; // the main menu while no window carries it
}
- (void) windowCreated: (MacOSWindow *) window;
- (void) windowDestroyed: (MacOSWindow *) window;
// The host's focus arrived at a window, or its report was made: the window that is key now is the one the host's focus found.
- (void) hostFocusSettled;
// The report of a gain made window key (it ran the program's code): what is key now is what the host's focus found if it is this
// window or the key window from before, and a third window is the program's choice.
- (void) hostActivated: (NSWindow *) window keyBefore: (NSWindow *) before;
@end
