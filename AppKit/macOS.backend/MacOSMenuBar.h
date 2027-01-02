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

// The application's main menu in the Mac's own menu bar, which the host shows while the application is at the front. The host
// has no way to ask for the menu when it opens, so the whole menu is sent again whenever something in it changed.

#import "MacOSMenuTable.h"
#import "MacOSProps.h"
#import <AppKit/NSMenu.h>
#import <CoreGraphics/CGSConnection.h>

@interface MacOSMenuBar : NSObject {
    CGSConnection *_connection; // not retained: lives as long as the display
    NSMenu *_menu;
    NSArray<NSMenuItem *> *_items; // of the newest table: item n has the number n + 1
    mab_menu_table *_sent, *_built;
    NSTimer *_timer; // not retained: runs while a change may be waiting
    CFRunLoopObserverRef _observer;
    double _last; // when the menu was looked at last
    unsigned _choices; // that were read and not acted on yet
    BOOL _ownWake, _building, _refused;
    mab_quit _quit;
}
// nil when the host has no menu bar for this process: then the windows carry the menu.
- (instancetype) initWithConnection: (CGSConnection *) connection;
- (void) setMainMenu: (NSMenu *) menu;
- (void) itemChosen: (uint32_t) number;
- (void) quitRequested;
@end
