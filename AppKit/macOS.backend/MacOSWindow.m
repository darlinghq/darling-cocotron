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

#import "MacOSWindow.h"

#import "MacOSDisplay.h"
#import "MacOSProps.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSWindow.h>
#import <CoreGraphics/CGDirectDisplay.h>
#import <CoreGraphics/CGSServerSPI.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#include <math.h>

// MacOSProps.h repeats the style bits and the normal level, so that it needs no AppKit header.
_Static_assert((NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                NSWindowStyleMaskResizable) == MAB_STYLE_FRAME_BITS,
               "NSWindowStyleMask");
_Static_assert(NSNormalWindowLevel == 0, "NSNormalWindowLevel");

// What AppKit makes for a menu or as a helper of one, and puts above the other windows: the windows of the menus, the list of a
// pop-up button and of a combo box, the tool tip, the panel of a pop-over, and the strip that carries the main menu. They are
// the pop-ups of the host; a window of the program is not, whatever its level.
static BOOL MacOSWindowIsMenuLike(NSWindow *window) {
    static const char *const names[] = {"NSMenuWindow", "NSPopUpWindow", "NSComboBoxWindow", "NSToolTipWindow",
                                        "DarlingPopoverPanel", "NSMenuBarWindow", NULL};
    for (int i = 0; names[i] != NULL; i++) {
        Class cls = NSClassFromString([NSString stringWithUTF8String: names[i]]);
        if (cls != Nil && [window isKindOfClass: cls])
            return YES;
    }
    return NO;
}

static void MacOSWindowToplevelEvent(CGSWindow *window, const CGSToplevelEvent *event, void *info) {
    [(MacOSWindow *) info toplevelEvent: event];
}

@implementation MacOSWindow

- (instancetype) initWithDelegate: (NSWindow *) delegate {
    if ((self = [super init]) == nil)
        return nil;
    _delegate = delegate;
    _styleMask = [delegate styleMask];
    _deviceDictionary = [NSMutableDictionary new];

    // A setter of the NSWindow before the platform window existed messaged nothing (NSWindow.m:2305, 2417), so the values
    // are read now.
    _menuLike = MacOSWindowIsMenuLike(delegate);
    mab_props props = {[delegate level], _styleMask, [delegate isOpaque], [delegate alphaValue], [delegate hasShadow],
                       [delegate ignoresMouseEvents], _menuLike};
    [self noteFullScreenStyle: _styleMask];
    [self noteIgnoredLevel: props.level style: _styleMask];
    mab_prop_problem problem = mab_props_problem(&props);
    if (problem != MAB_PROP_OK) {
        [self release];
        switch (problem) {
        case MAB_PROP_LEVEL:
            [NSException raise: NSInvalidArgumentException format: @"macOS.backend: window levels are not supported at G3"];
        case MAB_PROP_STYLE:
            [NSException raise: NSInvalidArgumentException
                        format: @"macOS.backend: a window with buttons or resizing needs a title bar"];
        case MAB_PROP_ALPHA:
            [NSException raise: NSInvalidArgumentException format: @"macOS.backend: window alpha is not supported at G3"];
        case MAB_PROP_SHADOW:
            [NSException raise: NSInvalidArgumentException format: @"macOS.backend: the host owns window shadows"];
        default:
            [NSException raise: NSInvalidArgumentException
                        format: @"macOS.backend: ignoresMouseEvents is not supported at G3"];
        }
    }

    _popup = mab_is_popup(props.level, _styleMask, _menuLike);
    _translucent = _popup && !props.opaque;
    [self noteOpaqueIgnored: props.opaque];
    _display = [(MacOSDisplay *) [NSDisplay currentDisplay] retain];
    _frame = NSRectToCGRect([delegate frame]);
    _frame.size.width = MAX(_frame.size.width, 1.0);
    _frame.size.height = MAX(_frame.size.height, 1.0);
    mab_damage_reset(&_damage);

    // The window of the host: its id is this window's number.
    CGSToplevelAttributes attributes = {.frame = _frame, .unmanaged = _popup, .translucent = _translucent,
                                        .frameStyle = (unsigned int) (_styleMask & MAB_STYLE_FRAME_BITS)};
    _cgsWindow = [_CGSNewToplevelWindow(&attributes) retain];
    if (_cgsWindow == nil) {
        NSLog(@"macOS.backend: the host made no window");
        [self release];
        return nil;
    }
    [_cgsWindow setToplevelEventProc: MacOSWindowToplevelEvent info: self];
    _announcedPct = mab_scale_pct([_cgsWindow toplevelBackingScaleFactor]);
    [_display windowCreated: self];
    // The host's mouse events name the window by its number, which AppKit looks up in a registry that knows only the windows
    // whose number was asked for: without this the first click on a borderless window is dropped.
    [self windowNumber];
    return self;
}

- (NSInteger) _assignedWindowNumber {
    return _cgsWindow != nil ? (NSInteger) [_cgsWindow windowId] : 0;
}

- (void) dealloc {
    [self invalidate];
    [_deviceDictionary release];
    [_display release];
    [super dealloc];
}

- (void) invalidate {
    // NSWindow's -dealloc calls this, and nothing else does: a host that is lost asks for the window to be closed (the
    // CoreGraphics window posts a close request), and AppKit closes and releases it the way it does any other, so the window
    // has one state after a loss, the one of a window the host no longer answers for (its calls do nothing), until then.
    if (_invalidated)
        return;
    CGSWindow *cgsWindow;
    @synchronized(self) {
        _invalidated = YES;
        _delegate = nil;
        [_context release];
        _context = nil;
        _generation++;
        mab_damage_reset(&_damage);
        cgsWindow = _cgsWindow;
        _cgsWindow = nil;
    }
    [cgsWindow discardPresentedBacking];
    [cgsWindow invalidate];
    [cgsWindow release];
    [_display windowDestroyed: self];
}

- (void) setDelegate: (id) delegate {
    _delegate = delegate;
}

- (id) delegate {
    return _delegate;
}

- (void) syncDelegateProperties {
    // setIgnoresMouseEvents: and setAcceptsMouseMovedEvents: come here; a move is told to the window the pointer is over
    // by AppKit itself, so only a window that does not take the mouse is refused.
    if ([_delegate ignoresMouseEvents])
        [NSException raise: NSInvalidArgumentException format: @"macOS.backend: ignoresMouseEvents is not supported at G3"];
}

- (CGSWindow *) cgsWindow {
    return _cgsWindow;
}

#pragma mark - Properties

- (CGFloat) backingScaleFactor {
    return _cgsWindow != nil ? [_cgsWindow toplevelBackingScaleFactor] : _announcedPct / 100.0;
}

// The host's windows are not shown full screen on request: the bit is accepted (it is no frame) and has no effect.
- (void) noteFullScreenStyle: (NSUInteger) mask {
    static BOOL logged;
    if ((mask & NSWindowStyleMaskFullScreen) && !logged) {
        logged = YES;
        NSLog(@"macOS.backend: the full screen style is ignored");
    }
}

// The host has no levels for a window with a title bar it draws: an alert or a panel above the others (NSModalPanelWindowLevel,
// NSFloatingWindowLevel) is shown as an ordinary titled window, at the normal level, and the level stays what AppKit has.
- (void) noteIgnoredLevel: (long) level style: (NSUInteger) mask {
    static BOOL logged;
    if (mab_level_is_ignored(level, mask, _menuLike) && !logged) {
        logged = YES;
        NSLog(@"macOS.backend: the window level %ld is ignored: a window with a title bar is shown at the normal level", level);
    }
}

- (NSUInteger) styleMask {
    return _styleMask;
}

- (void) setStyleMask: (NSUInteger) mask {
    [self noteFullScreenStyle: mask];
    // A sheet is the window of an alert or a panel that AppKit turns into a document-modal one: the host has made it with its
    // frame and keeps that frame, so the sheet is shown as an ordinary window, and the frame bits stay those the host has.
    if (mask & NSWindowStyleMaskDocModalWindow) {
        static BOOL logged;
        if (!logged && ((mask ^ _styleMask) & MAB_STYLE_FRAME_BITS)) {
            logged = YES;
            NSLog(@"macOS.backend: a sheet is shown as an ordinary window with the frame it was made with");
        }
        mask = (mask & ~(NSUInteger) MAB_STYLE_FRAME_BITS) | (_styleMask & MAB_STYLE_FRAME_BITS);
    }
    // The host gives a window its frame when it makes it.
    if ((mask ^ _styleMask) & MAB_STYLE_FRAME_BITS)
        [NSException raise: NSInvalidArgumentException format: @"macOS.backend: the frame of a window cannot be changed yet"];
    _styleMask = mask;
}

- (CGLContextObj) cglContext {
    [NSException raise: NSInvalidArgumentException format: @"macOS.backend: no CGL context"];
    return NULL;
}

// The host has two levels, the normal one and that of a pop-up, and a window keeps the one it was made with.
- (void) setLevel: (int) value {
    if (mab_level_is_ignored(value, _styleMask, _menuLike)) {
        [self noteIgnoredLevel: value style: _styleMask];
        return;
    }
    if (_popup ? !mab_is_popup(value, _styleMask, _menuLike) : value != NSNormalWindowLevel)
        [NSException raise: NSInvalidArgumentException format: @"macOS.backend: window levels are not supported at G3"];
}

// A window that is not opaque and is no pop-up is made opaque towards the host (the host keeps transparency only for pop-ups), now
// and whenever the program asks: what it drew as transparent shows as black (see mab_opaque_is_ignored), and nothing raises.
- (void) noteOpaqueIgnored: (BOOL) opaque {
    static BOOL logged;
    if (mab_opaque_is_ignored(opaque, _popup) && !logged) {
        logged = YES;
        NSLog(@"macOS.backend: a window that is not opaque is shown opaque, its transparent pixels black");
    }
}

- (void) setOpaque: (BOOL) value {
    [self noteOpaqueIgnored: value];
}

- (void) setAlphaValue: (CGFloat) value {
    if (value != 1.0)
        [NSException raise: NSInvalidArgumentException format: @"macOS.backend: window alpha is not supported at G3"];
}

- (void) setHasShadow: (BOOL) value {
    if (value && !_popup)
        [NSException raise: NSInvalidArgumentException format: @"macOS.backend: the host owns window shadows"];
}

- (void) setTitle: (NSString *) title {
    [_cgsWindow setProperty: kCGSWindowTitle value: (CFTypeRef) title];
}

- (void) addEntriesToDeviceDictionary: (NSDictionary *) entries {
    [_deviceDictionary addEntriesFromDictionary: entries];
}

#pragma mark - Frame

- (CGRect) frame {
    return _frame;
}

- (void) setFrame: (CGRect) frame {
    frame.size.width = MAX(frame.size.width, 1.0);
    frame.size.height = MAX(frame.size.height, 1.0);
    if (_invalidated)
        return;
    BOOL sized;
    @synchronized(self) {
        sized = !CGSizeEqualToSize(frame.size, _frame.size);
        _frame = frame;
    }
    if (sized)
        [self dropBacking];
    // A frame the host cannot make (larger than the window was made for, while it is shown) comes back as an event, with
    // the frame that holds. A call that fails leaves the host with the frame it had, and AppKit with this one.
    CGError error = [_cgsWindow setToplevelFrame: frame];
    // After a loss every call fails: it is said once.
    if (error != kCGSErrorSuccess && !_loggedFrameLoss) {
        _loggedFrameLoss = YES;
        NSLog(@"macOS.backend: the host did not take the frame of window %ld (error %d)", (long) [self windowNumber], (int) error);
    }
}

- (NSPoint) mouseLocationOutsideOfEventStream {
    CGPoint global = CGSCurrentInputPointerPosition();
    double bx, by;
    mab_global_to_base(global.x, global.y, (mab_rect){_frame.origin.x, _frame.origin.y, _frame.size.width, _frame.size.height},
                       CGDisplayBounds(CGMainDisplayID()).size.height, &bx, &by);
    return NSMakePoint(bx, by);
}

#pragma mark - Order

// Every way to show the window ends here: a present while it was hidden can have failed, and the host does not retry it.
- (void) flushAfterShowing {
    BOOL flush;
    @synchronized(self) {
        flush = mab_show_needs_flush(&_damage, _context != nil);
    }
    if (flush)
        [self flushThroughWindow];
}

- (void) showWindowWithoutActivation {
    [_cgsWindow orderWindow: kCGSOrderIn relativeTo: nil];
    [self flushAfterShowing];
}

- (void) showWindowForAppActivation: (NSRect) frame {
    [self setFrame: NSRectToCGRect(frame)];
    [self showWindowWithoutActivation];
}

// The window stays ordered in as far as AppKit knows.
- (void) hideWindowForAppDeactivation: (NSRect) frame {
    [_cgsWindow orderWindow: kCGSOrderOut relativeTo: nil];
}

- (void) hideWindow {
    [_cgsWindow orderWindow: kCGSOrderOut relativeTo: nil];
}

- (CGSWindow *) windowForNumber: (NSInteger) number {
    MacOSWindow *other = number != 0 ? (MacOSWindow *) [MacOSWindow windowWithWindowNumber: number] : nil;
    return [other isKindOfClass: [MacOSWindow class]] ? other->_cgsWindow : nil;
}

// Ordering a window next to another one shows it as well.
- (void) placeAboveWindow: (NSInteger) otherNumber {
    [_cgsWindow orderWindow: kCGSOrderAbove relativeTo: [self windowForNumber: otherNumber]];
    [self flushAfterShowing];
}

- (void) placeBelowWindow: (NSInteger) otherNumber {
    [_cgsWindow orderWindow: kCGSOrderBelow relativeTo: [self windowForNumber: otherNumber]];
    [self flushAfterShowing];
}

// Interface v1 has no request for the keyboard focus, so the host decides which window has it.
- (void) makeKey {
}

- (void) makeMain {
}

- (void) captureEvents {
}

- (BOOL) isMiniaturized {
    return NO;
}

// The protocol has no request to miniaturize, and the host's window keeps its button: the call does nothing, and the window is
// not miniaturized as far as AppKit knows (-isMiniaturized stays NO). The button is not dropped because the host draws the frame
// from the style bits it is made with, and a program may ask for the bit with the rest of the frame.
- (void) miniaturize {
    static BOOL logged;
    if (!logged) {
        logged = YES;
        NSLog(@"macOS.backend: miniaturize is not supported by the host; the window stays as it is");
    }
}

- (void) deminiaturize {
}

// A sheet is shown as an ordinary window at the place AppKit gives it, and hidden again when it ends (no animation).
- (void) sheetOrderFrontFromFrame: (NSRect) frame aboveWindow: (CGWindow *) aboveWindow {
    [self setFrame: NSRectToCGRect(frame)];
    [self showWindowWithoutActivation];
}

- (void) sheetOrderOutToFrame: (NSRect) frame {
    [self hideWindow];
}

- (void) flashWindow {
    [NSException raise: NSInvalidArgumentException format: @"macOS.backend: flashWindow is not supported at G3"];
}

- (void) sendEvent: (CGEvent *) event {
    [NSException raise: NSInvalidArgumentException format: @"macOS.backend: events cannot be sent to a window at G3"];
}

- (CGSubWindow *) createSubWindowWithFrame: (CGRect) frame {
    return nil;
}

@end
