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

// The main menu of an application that has no window to carry it. The macOS host shows no menu bar for a guest, and a
// guest's menu along the top of the screen would lie under the Mac's own, so the menu stands in a small titled window
// until a window of the application carries the strip again.

#import <AppKit/NSWindow.h>

@class NSMenu;

@interface MacOSMenuWindow : NSObject {
    NSWindow *_window;
    NSMenu *_menu;
    NSTimer *_timer; // not retained: runs while the window is wanted and not shown yet
    BOOL _placed;
    CFRunLoopObserverRef _observer;
}
- (void) setMainMenu: (NSMenu *) menu;
// Shows or hides the window after something it depends on may have changed. Asked before the main run loop sleeps: a window
// can be closed by a timer as well, with no event, and a menu that is open runs a loop of its own.
- (void) update;
@end
