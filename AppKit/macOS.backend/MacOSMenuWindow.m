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

#import "MacOSMenuWindow.h"
#import "MacOSProps.h"
#import "../NSWindow-Private.h"
#import "../private-include/AppKit/NSMenuBarController.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSMainMenuView.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSScreen.h>

@interface NSWindow (MacOSMenuWindowStrip)
- (BOOL) hasMainMenu;
@end

@interface NSMainMenuView (MacOSMenuWindowWidth)
- (CGFloat) widthOfTitles;
@end

// Long enough that a program which opens its first window, or replaces its only one, does not make the menu flash.
static const NSTimeInterval showDelay = 0.5;

// Private style: the application does not find it among its windows, and it does not keep it from quitting.
@interface MacOSMenuCarrier : NSWindow
@end
@implementation MacOSMenuCarrier
+ (BOOL) hasMainMenuForStyleMask: (NSWindowStyleMask) styleMask {
    return NO; // its content is the menu: no second strip
}
- (BOOL) canBecomeKeyWindow {
    return NO;
}
- (BOOL) canBecomeMainWindow {
    return NO;
}
// A menu opens at the first click, whether the application is active or not.
- (BOOL) _withholdsFirstMouseEvent: (NSEvent *) event fromView: (NSView *) view {
    return NO;
}
@end

@implementation MacOSMenuWindow

static void beforeWaiting(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *info) {
    [(MacOSMenuWindow *) info update];
}

- (instancetype) init {
    if ((self = [super init]) == nil)
        return nil;
    CFRunLoopObserverContext context = {.version = 0, .info = self};
    _observer = CFRunLoopObserverCreate(kCFAllocatorDefault, kCFRunLoopBeforeWaiting, true, 0, beforeWaiting, &context);
    CFRunLoopAddObserver(CFRunLoopGetMain(), _observer, kCFRunLoopCommonModes);
    return self;
}

- (void) dealloc {
    CFRunLoopObserverInvalidate(_observer);
    CFRelease(_observer);
    [_timer invalidate];
    [_window close];
    [_window release];
    [_menu release];
    [super dealloc];
}

- (void) setMainMenu: (NSMenu *) menu {
    if (menu == _menu)
        return;
    [_menu release];
    _menu = [menu retain];
    [(NSMainMenuView *) [[[_window contentView] subviews] firstObject] setMenu: menu];
    [self update];
}

- (BOOL) wanted {
    mab_menu_state state = {.items = [_menu numberOfItems],
                            .regular = [NSApp activationPolicy] == NSApplicationActivationPolicyRegular,
                            .running = [NSApp isRunning],
                            .hidden = [NSApp isHidden],
                            .strip_shown = 0};
    for (NSWindow *window in [NSApp windows])
        if ([window isVisible] && [window hasMainMenu])
            state.strip_shown = 1;
    return mab_wants_menu_window(&state);
}

- (void) show {
    NSScreen *screen = [[NSScreen screens] firstObject];
    NSRect visible = [screen visibleFrame];
    if (_window == nil) {
        NSRect content = NSMakeRect(0, 0, 200, [NSMainMenuView menuHeight]);
        _window = [[MacOSMenuCarrier alloc] initWithContentRect: content
                                                      styleMask: NSWindowStyleMaskTitled | NSAppKitPrivateWindow
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
        [_window setReleasedWhenClosed: NO];
        [_window setTitle: [NSMenuBarController applicationName]];
        NSMainMenuView *bar = [[NSMainMenuView alloc] initWithFrame: content menu: _menu];
        [bar setAutoresizingMask: NSViewWidthSizable];
        [[_window contentView] addSubview: bar];
        [bar release];
    }
    NSMainMenuView *bar = [[[_window contentView] subviews] firstObject];
    [_window setContentSize: NSMakeSize(mab_menu_window_width([bar widthOfTitles], NSWidth(visible)),
                                        [NSMainMenuView menuHeight])];
    if (!_placed) { // later it comes back where the user left it
        _placed = YES;
        [_window setFrameTopLeftPoint: NSMakePoint(NSMinX(visible) + 20, NSMaxY(visible) - 20)];
    }
    // A window that is shown is only resized: ordering it in again brings it to the front and gives it the keyboard.
    if (mab_menu_window_orders_in([_window isVisible]))
        [_window orderFront: nil];
}

- (void) timerFired: (NSTimer *) timer {
    _timer = nil;
    if ([self wanted])
        [self show];
}

- (void) update {
    BOOL wanted = [self wanted];
    BOOL visible = [_window isVisible];
    CGFloat width = 0;
    BOOL changed = NO;
    if (wanted && visible) {
        // Items may have come or gone. The window is not among the application's, so nothing else draws it.
        width = mab_menu_window_width([(NSMainMenuView *) [[[_window contentView] subviews] firstObject] widthOfTitles],
                                      NSWidth([[[NSScreen screens] firstObject] visibleFrame]));
        changed = width != NSWidth([[_window contentView] frame]);
    }
    switch (mab_menu_window_update(wanted, visible, _timer != nil, changed)) {
    case MAB_MENU_WINDOW_HIDE:
        [_timer invalidate];
        _timer = nil;
        if (visible)
            [_window orderOut: nil];
        break;
    case MAB_MENU_WINDOW_REFIT:
        [self show];
        break;
    case MAB_MENU_WINDOW_ARM:
        _timer = [NSTimer timerWithTimeInterval: showDelay target: self selector: @selector(timerFired:) userInfo: nil
                                        repeats: NO];
        [[NSRunLoop mainRunLoop] addTimer: _timer forMode: NSRunLoopCommonModes];
        break;
    case MAB_MENU_WINDOW_NONE:
        break;
    }
    if (wanted && visible)
        [_window displayIfNeeded];
}

@end
