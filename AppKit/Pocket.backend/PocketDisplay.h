/* AppKit's Pocket backend: the display of a phone host.

 Permission is hereby granted, free of charge, to any person obtaining a copy of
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

// One fullscreen screen whose size, scale and safe area the host gives, and
// the windows of the application drawn for it. The wire format is
// PocketProtocol.h.
//
// Selection: DARLING_POCKET_DISPLAY names the host's socket (a path inside
// the container). Without it, -init returns nil and NSDisplay goes on to the
// next backend. The display never opens a connection to an X server or a
// compositor, and CoreGraphics has no Pocket backend, so the screen is the
// host's and CoreGraphics' own display list is empty.

#import "../private-include/AppKit/DarlingDisplay.h"
#import "PocketProtocol.h"

@class PocketWindow;

// Posted (object: NSApp) when the host's soft keyboard came, went or resized. userInfo @"height" is the
// height in points that the keyboard covers at the bottom of the screen, 0 once it is gone. UIKit,
// which sits above AppKit, turns this into its keyboard notifications.
extern NSString *const PocketKeyboardHeightDidChangeNotification;

@interface PocketDisplay : DarlingDisplay {
    int _socket;
    CFSocketRef _pocketSocket;
    CFRunLoopSourceRef _pocketSource;
    uint8_t _input[POCKET_MAX_MESSAGE * 4];
    size_t _inputLength;

    struct pocket_screen _screen;
    BOOL _haveScreen;

    // Bottom to top, not retained.
    CFMutableArrayRef _windows;

    NSPoint _lastTouch;                 // where a finger last was, in AppKit's global space
    NSUInteger _modifierFlags;          // the modifiers of the last key
    NSMutableDictionary *_windowsByFinger; // finger -> number of the window it began in

    struct pocket_keyboard _keyboard; // what the host was last asked for
    CGFloat _keyboardHeight;          // points, as the host last said
}

// Pixels per point.
- (CGFloat) scale;
// The screen in points, AppKit's way up.
- (NSRect) screenFrame;

// Where the last finger was, in AppKit's global space (NSDisplay no longer declares it).
- (NSPoint) mouseLocation;

// Messages to the host. A send that fails ends the app: its host is gone.
- (void) send: (uint32_t) type bytes: (const void *) bytes length: (size_t) length;
// With a file descriptor sent along (SCM_RIGHTS), or -1 for none.
- (void) send: (uint32_t) type bytes: (const void *) bytes length: (size_t) length fd: (int) fd;

- (void) windowCreated: (PocketWindow *) window;
- (void) windowDestroyed: (PocketWindow *) window;
- (void) windowRaised: (PocketWindow *) window force: (BOOL) force;
- (void) windowLowered: (PocketWindow *) window;
// Asks the host to show the soft keyboard while text is being edited, with the traits of the text.
// A window calls it when it changes what is on the screen.
- (void) updateKeyboard;

@end
