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
#import "MacOSSubWindow.h"
#import "../NSWindow-Private.h"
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
_Static_assert(kCGNormalWindowLevel == 0, "kCGNormalWindowLevel");
#if defined(__clang__)
_Static_assert(NSNormalWindowLevel == 0, "NSNormalWindowLevel");
#endif
_Static_assert(NSAppKitPrivateWindow == MAB_STYLE_PRIVATE, "NSAppKitPrivateWindow");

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
    NSUInteger rawStyle = [delegate styleMask];
    _styleMask = mab_effective_style(rawStyle);
    _deviceDictionary = [NSMutableDictionary new];

    // A setter of the NSWindow before the platform window existed messaged nothing (NSWindow.m:2305, 2417), so the values
    // are read now. What the host cannot honour is left out, with one log line each: the window is shown all the same.
    _menuLike = mab_is_menu_like(rawStyle, MacOSWindowIsMenuLike(delegate));
    mab_props props = {[delegate level], rawStyle, [delegate isOpaque], [delegate alphaValue], [delegate hasShadow],
                       [delegate ignoresMouseEvents], _menuLike};
    [self noteFullScreenStyle: _styleMask];
    [self noteIgnored: mab_props_ignored(&props)];

    _popup = mab_is_popup(props.level, rawStyle, _menuLike);
    _translucent = _popup && !props.opaque;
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
        [self noteIgnored: MAB_IGNORED_MOUSE];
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

// What the host cannot honour is left out, and said once each (never raised: a program that asks for a level, a shadow, a
// see-through window, a fade, a frame change or a window the mouse goes through is not wrong, the host is only less). The window
// is shown all the same.
+ (void) noteIgnored: (unsigned) bits {
    static const struct {
        unsigned bit;
        const char *text;
    } table[] = {
        {MAB_IGNORED_LEVEL, "the window level is ignored: the window is shown at the normal level"},
        {MAB_IGNORED_STYLE, "the frame of a window is the one it was made with: a change of Closable, Miniaturizable or Resizable "
                            "(or one without a title bar) is ignored"},
        {MAB_IGNORED_OPAQUE, "a window that is not opaque is shown opaque, its transparent pixels black"},
        {MAB_IGNORED_ALPHA, "the window alpha is ignored: the window is shown opaque"},
        {MAB_IGNORED_SHADOW, "the shadow of a borderless window is ignored"},
        {MAB_IGNORED_MOUSE, "ignoresMouseEvents is ignored: the window takes the mouse"},
    };
    static unsigned said;
    for (size_t i = 0; i < sizeof table / sizeof table[0]; i++) {
        if ((bits & table[i].bit) && !(said & table[i].bit)) {
            said |= table[i].bit;
            NSLog(@"macOS.backend: %s", table[i].text);
        }
    }
}

- (void) noteIgnored: (unsigned) bits {
    [MacOSWindow noteIgnored: bits];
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
    // The host gives a window its frame when it makes it, and keeps it.
    if ((mask ^ _styleMask) & MAB_STYLE_FRAME_BITS) {
        [self noteIgnored: MAB_IGNORED_STYLE];
        mask = (mask & ~(NSUInteger) MAB_STYLE_FRAME_BITS) | (_styleMask & MAB_STYLE_FRAME_BITS);
    }
    _styleMask = mask;
}

- (CGLContextObj) cglContext {
    [NSException raise: NSInvalidArgumentException format: @"macOS.backend: no CGL context"];
    return NULL;
}

// The host has two levels, the normal one and that of a pop-up, and a window keeps the one it was made with.
- (void) setLevel: (int) value {
    if (mab_level_set_ignored(_popup, value))
        [self noteIgnored: MAB_IGNORED_LEVEL];
}

// A window that is not opaque and is no pop-up is made opaque towards the host (the host keeps transparency only for pop-ups), now
// and whenever the program asks: what it drew as transparent shows as black (see mab_opaque_is_ignored).
- (void) setOpaque: (BOOL) value {
    if (mab_opaque_set_ignored(value, _translucent))
        [self noteIgnored: MAB_IGNORED_OPAQUE];
}

- (void) setAlphaValue: (CGFloat) value {
    if (value != 1.0)
        [self noteIgnored: MAB_IGNORED_ALPHA];
}

// A titled window has the shadow the host gives it; a pop-up has its own.
- (void) setHasShadow: (BOOL) value {
    if (value && !_popup && !(_styleMask & MAB_STYLE_TITLED))
        [self noteIgnored: MAB_IGNORED_SHADOW];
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
    // The host has no request for the attention of the user: nothing flashes.
    static BOOL logged;
    if (!logged) {
        logged = YES;
        NSLog(@"macOS.backend: flashWindow does nothing");
    }
}

- (void) sendEvent: (CGEvent *) event {
    [NSException raise: NSInvalidArgumentException format: @"macOS.backend: events cannot be sent to a window at G3"];
}

- (CGSize) frameSize {
    @synchronized(self) {
        return _frame.size;
    }
}

- (CGSubWindow *) createSubWindowWithFrame: (CGRect) frame {
    return [[[MacOSSubWindow alloc] initWithParentWindow: self frame: frame] autorelease];
}

@end
