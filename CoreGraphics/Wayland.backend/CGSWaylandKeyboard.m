/* CoreGraphics Wayland backend: the keyboard.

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

#import "CGSWaylandKeyboard.h"
#import "CGSConnectionWayland.h"
#import "CGSWaylandInput.h"
#import "CGSWaylandKeymap.h"
#import "WaylandLibrary.h"
#import "WaylandProtocol.h"
#import "../X11.backend/CarbonKeys.h"
#import "../X11.backend/CGSModifierKeys.h"
#import <CoreGraphics/CGEvent.h>
#import <CoreGraphics/CGEventSource.h>
#import <CoreGraphics/CGSNativeConnection.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSString.h>
#include <time.h>

// The public modifier flags: the device-dependent bits in the low half are not part of a hot key event.
static const uint64_t kHotKeyEventFlagsMask = 0xFFFF0000;

static unsigned short carbonKeyCodeForKeysym(xkb_keysym_t sym) {
    switch (sym) {
    case XKB_KEY_a: case XKB_KEY_A: return kVK_ANSI_A;
    case XKB_KEY_b: case XKB_KEY_B: return kVK_ANSI_B;
    case XKB_KEY_c: case XKB_KEY_C: return kVK_ANSI_C;
    case XKB_KEY_d: case XKB_KEY_D: return kVK_ANSI_D;
    case XKB_KEY_e: case XKB_KEY_E: return kVK_ANSI_E;
    case XKB_KEY_f: case XKB_KEY_F: return kVK_ANSI_F;
    case XKB_KEY_g: case XKB_KEY_G: return kVK_ANSI_G;
    case XKB_KEY_h: case XKB_KEY_H: return kVK_ANSI_H;
    case XKB_KEY_i: case XKB_KEY_I: return kVK_ANSI_I;
    case XKB_KEY_j: case XKB_KEY_J: return kVK_ANSI_J;
    case XKB_KEY_k: case XKB_KEY_K: return kVK_ANSI_K;
    case XKB_KEY_l: case XKB_KEY_L: return kVK_ANSI_L;
    case XKB_KEY_m: case XKB_KEY_M: return kVK_ANSI_M;
    case XKB_KEY_n: case XKB_KEY_N: return kVK_ANSI_N;
    case XKB_KEY_o: case XKB_KEY_O: return kVK_ANSI_O;
    case XKB_KEY_p: case XKB_KEY_P: return kVK_ANSI_P;
    case XKB_KEY_q: case XKB_KEY_Q: return kVK_ANSI_Q;
    case XKB_KEY_r: case XKB_KEY_R: return kVK_ANSI_R;
    case XKB_KEY_s: case XKB_KEY_S: return kVK_ANSI_S;
    case XKB_KEY_t: case XKB_KEY_T: return kVK_ANSI_T;
    case XKB_KEY_u: case XKB_KEY_U: return kVK_ANSI_U;
    case XKB_KEY_v: case XKB_KEY_V: return kVK_ANSI_V;
    case XKB_KEY_w: case XKB_KEY_W: return kVK_ANSI_W;
    case XKB_KEY_x: case XKB_KEY_X: return kVK_ANSI_X;
    case XKB_KEY_y: case XKB_KEY_Y: return kVK_ANSI_Y;
    case XKB_KEY_z: case XKB_KEY_Z: return kVK_ANSI_Z;
    case XKB_KEY_0: case XKB_KEY_parenright: return kVK_ANSI_0;
    case XKB_KEY_1: case XKB_KEY_exclam: return kVK_ANSI_1;
    case XKB_KEY_2: case XKB_KEY_at: return kVK_ANSI_2;
    case XKB_KEY_3: case XKB_KEY_numbersign: return kVK_ANSI_3;
    case XKB_KEY_4: case XKB_KEY_dollar: return kVK_ANSI_4;
    case XKB_KEY_5: case XKB_KEY_percent: return kVK_ANSI_5;
    case XKB_KEY_6: case XKB_KEY_asciicircum: return kVK_ANSI_6;
    case XKB_KEY_7: case XKB_KEY_ampersand: return kVK_ANSI_7;
    case XKB_KEY_8: case XKB_KEY_asterisk: return kVK_ANSI_8;
    case XKB_KEY_9: case XKB_KEY_parenleft: return kVK_ANSI_9;
    case XKB_KEY_minus: case XKB_KEY_underscore: return kVK_ANSI_Minus;
    case XKB_KEY_equal: case XKB_KEY_plus: return kVK_ANSI_Equal;
    case XKB_KEY_bracketleft: case XKB_KEY_braceleft: return kVK_ANSI_LeftBracket;
    case XKB_KEY_bracketright: case XKB_KEY_braceright: return kVK_ANSI_RightBracket;
    case XKB_KEY_backslash: case XKB_KEY_bar: return kVK_ANSI_Backslash;
    case XKB_KEY_semicolon: case XKB_KEY_colon: return kVK_ANSI_Semicolon;
    case XKB_KEY_apostrophe: case XKB_KEY_quotedbl: return kVK_ANSI_Quote;
    case XKB_KEY_comma: case XKB_KEY_less: return kVK_ANSI_Comma;
    case XKB_KEY_period: case XKB_KEY_greater: return kVK_ANSI_Period;
    case XKB_KEY_slash: case XKB_KEY_question: return kVK_ANSI_Slash;
    case XKB_KEY_grave: case XKB_KEY_asciitilde: return kVK_ANSI_Grave;
    case XKB_KEY_space: return kVK_Space;
    case XKB_KEY_Return: case XKB_KEY_ISO_Enter: return kVK_Return;
    case XKB_KEY_Tab: case XKB_KEY_ISO_Left_Tab: return kVK_Tab;
    case XKB_KEY_BackSpace: return kVK_Delete;
    case XKB_KEY_Delete: return kVK_ForwardDelete;
    case XKB_KEY_Clear: case XKB_KEY_KP_Begin: return kVK_ANSI_KeypadClear;
    case XKB_KEY_Help: return kVK_Help;
    case XKB_KEY_Home: return kVK_Home;
    case XKB_KEY_End: return kVK_End;
    case XKB_KEY_Prior: return kVK_PageUp;
    case XKB_KEY_Next: return kVK_PageDown;
    case XKB_KEY_Left: return kVK_LeftArrow;
    case XKB_KEY_Right: return kVK_RightArrow;
    case XKB_KEY_Up: return kVK_UpArrow;
    case XKB_KEY_Down: return kVK_DownArrow;
    case XKB_KEY_XF86AudioRaiseVolume: return kVK_VolumeUp;
    case XKB_KEY_XF86AudioLowerVolume: return kVK_VolumeDown;
    case XKB_KEY_XF86AudioMute: return kVK_Mute;
    case XKB_KEY_F1: return kVK_F1;
    case XKB_KEY_F2: return kVK_F2;
    case XKB_KEY_F3: return kVK_F3;
    case XKB_KEY_F4: return kVK_F4;
    case XKB_KEY_F5: return kVK_F5;
    case XKB_KEY_F6: return kVK_F6;
    case XKB_KEY_F7: return kVK_F7;
    case XKB_KEY_F8: return kVK_F8;
    case XKB_KEY_F9: return kVK_F9;
    case XKB_KEY_F10: return kVK_F10;
    case XKB_KEY_F11: return kVK_F11;
    case XKB_KEY_F12: return kVK_F12;
    case XKB_KEY_F13: return kVK_F13;
    case XKB_KEY_F14: return kVK_F14;
    case XKB_KEY_F15: return kVK_F15;
    case XKB_KEY_F16: return kVK_F16;
    case XKB_KEY_F17: return kVK_F17;
    case XKB_KEY_F18: return kVK_F18;
    case XKB_KEY_F19: return kVK_F19;
    case XKB_KEY_F20: return kVK_F20;
    case XKB_KEY_KP_0: return kVK_ANSI_Keypad0;
    case XKB_KEY_KP_1: return kVK_ANSI_Keypad1;
    case XKB_KEY_KP_2: return kVK_ANSI_Keypad2;
    case XKB_KEY_KP_3: return kVK_ANSI_Keypad3;
    case XKB_KEY_KP_4: return kVK_ANSI_Keypad4;
    case XKB_KEY_KP_5: return kVK_ANSI_Keypad5;
    case XKB_KEY_KP_6: return kVK_ANSI_Keypad6;
    case XKB_KEY_KP_7: return kVK_ANSI_Keypad7;
    case XKB_KEY_KP_8: return kVK_ANSI_Keypad8;
    case XKB_KEY_KP_9: return kVK_ANSI_Keypad9;
    case XKB_KEY_KP_Decimal: return kVK_ANSI_KeypadDecimal;
    case XKB_KEY_KP_Multiply: return kVK_ANSI_KeypadMultiply;
    case XKB_KEY_KP_Add: return kVK_ANSI_KeypadPlus;
    case XKB_KEY_KP_Divide: return kVK_ANSI_KeypadDivide;
    case XKB_KEY_KP_Enter: return kVK_ANSI_KeypadEnter;
    case XKB_KEY_KP_Subtract: return kVK_ANSI_KeypadMinus;
    case XKB_KEY_KP_Equal: return kVK_ANSI_KeypadEquals;
    default: return 0xFFFF;
    }
}

// Virtual keyboard tools can assign evdev keycode 1 (x11 keycode 9, kVK_Escape) to non-Escape
// characters; resolve those from the XKB keysym so Escape monitors do not swallow typed keys.
static unsigned short carbonKeyCodeForKeycode(CGSWaylandKeymap *keymap, uint32_t keycode) {
    unsigned short keyCode = keycode < 256 ? x11ToCarbon[keycode] : 0;
    if (keyCode == kVK_Escape && keymap != nil && [keymap isUsable]) {
        xkb_keysym_t sym = [keymap keysymForKeycode: keycode];
        if (sym != XKB_KEY_Escape)
            return carbonKeyCodeForKeysym(sym);
    }
    return keyCode;
}

@interface CGSWaylandKeyboard ()
- (void) repeatKey;
- (void) reportFocusLostIfNoKeyboardFocus;
@end

static void repeatTimerCallback(CFRunLoopTimerRef timer, void *info) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [(CGSWaylandKeyboard *) info repeatKey];
    [pool drain];
}

@implementation CGSWaylandKeyboard

@synthesize focusSurface = _focus;

// How long a wl_keyboard.leave resignation stays eligible to restore when the seat drops its keyboard.
static const uint64_t kLeaveResignGraceNs = 1000000000ULL;

// The keyboard focus left a surface and no surface of the process has it by the end of the pass: it went to another client.
- (void) reportFocusLostIfNoKeyboardFocus {
    if (_CGSNativeConnectionKeyboardFocus() != NULL)
        return;
    // A seat that lost its keyboard (e.g. a virtual keyboard exiting) still keeps our activated toplevel focused.
    if (![_connection hasKeyboard] && [_connection hasActivatedToplevel])
        return;
    _resignedOnLeave = YES;
    _leaveResignTimeNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    _CGSNativeFocusReport(NO);
}

- (BOOL) consumeRecentLeaveResign {
    if (!_resignedOnLeave)
        return NO;
    _resignedOnLeave = NO;
    uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    return now >= _leaveResignTimeNs && (now - _leaveResignTimeNs) < kLeaveResignGraceNs;
}

- (void) setPendingTimestamp: (uint64_t) timestamp {
    _pendingTimestamp = timestamp;
    _hasPendingTimestamp = YES;
}

- (instancetype) initWithConnection: (CGSConnectionWayland *) connection keymap: (CGSWaylandKeymap *) keymap {
    self = [super init];
    if (self == nil)
        return nil;
    _connection = connection;
    _keymap = keymap;
    // Seat default until the compositor sends repeat_info (version 4).
    _repeatRate = 25;
    _repeatDelay = 600;
    _heldKeyIdentities = [NSMutableDictionary new];
    _heldHotKeys = [NSMutableDictionary new];
    _composingKeys = [NSMutableSet new];
    // The keyboard is hardware: the events it posts change the state the hardware state functions report.
    _source = (void *) CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    [self clearKeysDown];
    return self;
}

- (void) dealloc {
    // The connection may be going away too: no hot key events from here.
    [_heldHotKeys removeAllObjects];
    [self stop];
    [_heldKeyIdentities release];
    [_heldHotKeys release];
    [_composingKeys release];
    if (_source != NULL)
        CFRelease((CFTypeRef) _source);
    [super dealloc];
}

- (id<CGSNativeConnectionObserver>) observer {
    return [CGSConnection nativeObserver];
}

#pragma mark - Key state

// The bits are changed with atomic operations, so a query on another thread sees a whole word.
- (void) setKeyDown: (uint32_t) keycode pressed: (BOOL) pressed {
    if (keycode >= 256)
        return;
    uint32_t bit = (uint32_t) 1 << (keycode % 32);
    if (pressed)
        __atomic_or_fetch(&_downKeys[keycode / 32], bit, __ATOMIC_RELAXED);
    else
        __atomic_and_fetch(&_downKeys[keycode / 32], ~bit, __ATOMIC_RELAXED);
}

- (void) setCarbonKeyDown: (uint16_t) carbon pressed: (BOOL) pressed {
    if (carbon >= 256)
        return;
    uint32_t bit = (uint32_t) 1 << (carbon % 32);
    if (pressed)
        __atomic_or_fetch(&_downCarbonKeys[carbon / 32], bit, __ATOMIC_RELAXED);
    else
        __atomic_and_fetch(&_downCarbonKeys[carbon / 32], ~bit, __ATOMIC_RELAXED);
}

- (void) pressCarbonKeyCode: (uint16_t) carbon forKeycode: (uint32_t) keycode {
    if (keycode >= 256)
        return;
    if (__atomic_load_n(&_pressedCarbonKeyCode[keycode], __ATOMIC_RELAXED) == 0xFFFE) {
        __atomic_store_n(&_pressedCarbonKeyCode[keycode], carbon, __ATOMIC_RELAXED);
        if (carbon < 256 && ++_carbonDownCount[carbon] == 1)
            [self setCarbonKeyDown: carbon pressed: YES];
    }
}

- (void) releaseCarbonKeyCodeForKeycode: (uint32_t) keycode {
    if (keycode >= 256)
        return;
    uint16_t carbon = __atomic_load_n(&_pressedCarbonKeyCode[keycode], __ATOMIC_RELAXED);
    __atomic_store_n(&_pressedCarbonKeyCode[keycode], 0xFFFE, __ATOMIC_RELAXED);
    if (carbon < 256 && _carbonDownCount[carbon] > 0 && --_carbonDownCount[carbon] == 0)
        [self setCarbonKeyDown: carbon pressed: NO];
}

- (void) clearKeysDown {
    for (int i = 0; i < 8; i++) {
        __atomic_store_n(&_downKeys[i], 0, __ATOMIC_RELAXED);
        __atomic_store_n(&_downCarbonKeys[i], 0, __ATOMIC_RELAXED);
    }
    for (int i = 0; i < 256; i++) {
        __atomic_store_n(&_pressedCarbonKeyCode[i], 0xFFFE, __ATOMIC_RELAXED);
        _carbonDownCount[i] = 0;
    }
}

- (BOOL) isKeyDown: (unsigned short) carbonKeyCode {
    if (carbonKeyCode < 256 &&
        (__atomic_load_n(&_downCarbonKeys[carbonKeyCode / 32], __ATOMIC_RELAXED) &
         ((uint32_t) 1 << (carbonKeyCode % 32))) != 0)
        return YES;
    if (carbonKeyCode >= sizeof(carbonToX11) / sizeof(carbonToX11[0]))
        return NO;
    // Fallback for keys held at focus enter before press tracking.
    const uint32_t keycode = carbonToX11[carbonKeyCode];
    if (keycode == 0)
        return NO;
    if (keycode < 256) {
        uint16_t pressed = __atomic_load_n(&_pressedCarbonKeyCode[keycode], __ATOMIC_RELAXED);
        if (pressed != 0xFFFE && pressed != carbonKeyCode)
            return NO;
    }
    return (__atomic_load_n(&_downKeys[keycode / 32], __ATOMIC_RELAXED) & ((uint32_t) 1 << (keycode % 32))) != 0;
}

#pragma mark - Modifiers

- (uint64_t) modifierFlags {
    uint64_t flags = [_keymap activeModifierFlags];
    for (NSNumber *identity in [_heldKeyIdentities allValues])
        flags |= CGSModifierDeviceMask([identity intValue]);
    return flags;
}

- (void) cancelPendingModifier {
    if (_modifierSync != NULL) {
        WL.wl_proxy_destroy(_modifierSync);
        _modifierSync = NULL;
    }
    _hasModifierKeycode = NO;
    _modifierIsEcho = NO;
    if (_modifierPosted != NULL)
        CFRelease(_modifierPosted);
    _modifierPosted = NULL;
}

- (void) flushPendingModifier {
    if (_modifierIsEcho)
        _CGSEventStreamBeginEcho(_modifierPosted, kCGEventFlagsChanged);
    if (_hasModifierKeycode)
        [self postModifierKeycode: (unsigned short) _modifierKeycode];
    if (_modifierIsEcho)
        _CGSEventStreamEndEcho();
    [self cancelPendingModifier];
}

- (void) classifyHeldKeys {
    for (NSNumber *key in [_heldKeyIdentities allKeys]) {
        int identity = [_keymap modifierKeyCodeForKeycode: [key unsignedIntValue]];
        [_heldKeyIdentities setObject: [NSNumber numberWithInt: identity] forKey: key];
    }
    _classifyHeldKeys = NO;
}

- (void) resetKeyboardModifiers {
    [self cancelPendingModifier];
    [_heldKeyIdentities removeAllObjects];
    [self clearKeysDown];
    _syncModifierFlags = NO;
    _classifyHeldKeys = NO;
    [self resetComposition];
    [_keymap resetModifiers];
}

// A sequence in progress ends: its keys are not delivered, and the next key starts afresh.
- (void) resetComposition {
    [_composingKeys removeAllObjects];
    [_keymap resetCompose];
}

#pragma mark - Posting

// Posts a key or flags changed event. unicode and unmodified are the characters of a key event.
- (void) postEventOfType: (CGEventType) type
                 keyCode: (unsigned short) keyCode
                   flags: (uint64_t) flags
              characters: (NSString *) characters
      unmodifiedCharacters: (NSString *) unmodified
                  repeat: (BOOL) repeat
                  serial: (uint32_t) serial
{
    CGEventRef event = CGEventCreateKeyboardEvent((CGEventSourceRef) _source, keyCode, type != kCGEventKeyUp);
    if (event == NULL)
        return;
    if (type == kCGEventFlagsChanged)
        CGEventSetType(event, type);
    if (_hasPendingTimestamp) {
        CGEventSetTimestamp(event, _pendingTimestamp);
        _hasPendingTimestamp = NO;
    }
    // The numeric pad and function flags belong to the key, not to the keyboard's modifier state: macOS sets the
    // first on the events of the keypad and arrow keys, the second on those of the arrow and function keys.
    // CGEventCreateKeyboardEvent() gives them to those key codes; the state's flags must not drop them.
    if (type != kCGEventFlagsChanged)
        flags |= CGEventGetFlags(event) & (kCGEventFlagMaskNumericPad | kCGEventFlagMaskSecondaryFn);
    CGEventSetFlags(event, (CGEventFlags) flags);

    NSUInteger length = [characters length];
    if (type != kCGEventFlagsChanged) {
        if (length > 0) {
            UniChar stackBuffer[32];
            UniChar *buffer = length <= 32 ? stackBuffer : malloc(length * sizeof(UniChar));
            if (buffer != NULL) {
                [characters getCharacters: buffer range: NSMakeRange(0, length)];
                CGEventKeyboardSetUnicodeString(event, length, buffer);
                if (buffer != stackBuffer)
                    free(buffer);
            }
        }
        CGEventSetIntegerValueField(event, kCGKeyboardEventAutorepeat, repeat);

        // At most four units: no key has more characters without its modifiers.
        NSUInteger unmodifiedLength = MIN([unmodified length], (NSUInteger) 4);
        int64_t packed = 0;
        for (NSUInteger i = 0; i < unmodifiedLength; i++)
            packed |= (int64_t) [unmodified characterAtIndex: i] << (16 * i);
        CGEventSetIntegerValueField(event, kCGSKeyboardEventUnmodifiedUnicode, packed);
        CGEventSetIntegerValueField(event, kCGSKeyboardEventUnmodifiedLength, unmodifiedLength);
        CGEventSetIntegerValueField(event, kCGSKeyboardEventUnmodifiedKeyCode, keyCode);
    }
    CGEventSetIntegerValueField(event, kCGSEventNativeWindow,
                                (int64_t) (intptr_t) [_connection keyboardTargetSurfaceForFocus: _focus]);
    CGEventSetIntegerValueField(event, kCGSEventInputSerial, serial);

    _CGSEventStreamPost(event);
    CFRelease(event);
}

- (void) postModifierKeycode: (unsigned short) code {
    if (_focus == NULL)
        return;
    [self postEventOfType: kCGEventFlagsChanged
                  keyCode: code
                    flags: [self modifierFlags]
               characters: nil
     unmodifiedCharacters: nil
                   repeat: NO
                   serial: 0];
}

// text is what a dead key or compose sequence produced, nil for the key's own characters.
- (void) postKeyEventForKeycode: (uint32_t) keycode
                        pressed: (BOOL) pressed
                         repeat: (BOOL) repeat
                         serial: (uint32_t) serial
                           text: (NSString *) text
{
    if (_focus == NULL)
        return;
    uint16_t pressedCarbon = keycode < 256
            ? __atomic_load_n(&_pressedCarbonKeyCode[keycode], __ATOMIC_RELAXED)
            : 0xFFFE;
    unsigned short keyCode = pressedCarbon != 0xFFFE
            ? pressedCarbon
            : carbonKeyCodeForKeycode(_keymap, keycode);
    [self postEventOfType: pressed ? kCGEventKeyDown : kCGEventKeyUp
                  keyCode: keyCode
                    flags: [self modifierFlags]
               characters: text ?: [_keymap charactersForKeycode: keycode]
     unmodifiedCharacters: [_keymap unmodifiedCharactersForKeycode: keycode]
                   repeat: repeat
                   serial: serial];
}

#pragma mark - Hot keys

- (void) postHotKeyEventForUIDs: (NSArray *) uids pressed: (BOOL) pressed {
    // The pointer is not known to a Wayland client outside its own surfaces (see -[CGSConnectionWayland
    // mouseLocation]), so the event has no useful location.
    for (NSNumber *uid in uids)
        [_connection postHotKeyEventForUID: [uid intValue]
                                   pressed: pressed
                                     flags: (CGEventFlags) ([self modifierFlags] & kHotKeyEventFlagsMask)
                                  location: CGPointZero
                                      time: clock_gettime_nsec_np(CLOCK_UPTIME_RAW)];
}

// A key that selected hot keys when it went down is not delivered as a key: its release is reported to
// those hot keys, and its repeats are not started. Returns whether the event was taken.
- (BOOL) takeKeyAsHotKey: (uint32_t) keycode pressed: (BOOL) pressed {
    NSNumber *key = [NSNumber numberWithUnsignedInt: keycode];
    if (pressed) {
        if (keycode >= 256)
            return NO;
        NSArray *uids = [_connection activeHotKeyUIDsForKeyCode: carbonKeyCodeForKeycode(_keymap, keycode)
                                                          flags: [self modifierFlags]];
        if ([uids count] == 0)
            return NO;
        [_heldHotKeys setObject: uids forKey: key];
        [self postHotKeyEventForUIDs: uids pressed: YES];
        return YES;
    }
    // Removing the entry releases it: keep the list alive until the event is posted.
    NSArray *uids = [[[_heldHotKeys objectForKey: key] retain] autorelease];
    if (uids == nil)
        return NO;
    [_heldHotKeys removeObjectForKey: key];
    [self postHotKeyEventForUIDs: uids pressed: NO];
    return YES;
}

// The keyboard focus is gone, so the releases will not be seen: the held hot keys end now.
- (void) releaseHeldHotKeys {
    NSArray *held = [_heldHotKeys allValues];
    [_heldHotKeys removeAllObjects];
    for (NSArray *uids in held)
        [self postHotKeyEventForUIDs: uids pressed: NO];
}

#pragma mark - Key repeat

// The user's key repeat settings, the KeyRepeat and InitialKeyRepeat global defaults that the Keyboard
// pane of System Preferences writes: the interval between repeats and the delay before the first one,
// both counted in 15 ms ticks. They take the place of what the compositor reports while they are set.
// A compositor that reports no repeat at all keeps it off.
// QUIRK: the 15 ms tick is not documented. Evidence: independent public reports (tier 4) read the value
// in 15 ms steps: the slowest delay the pane offers, InitialKeyRepeat 15, is 225 ms and the fastest repeat
// it offers, KeyRepeat 2, is 30 ms (https://www.jeffgeerling.com/blog/2011/supercharge-your-key-repeat/,
// https://dev.classmethod.jp/articles/mac-keyboard-speed-2/), and the values are listed as global defaults
// (https://eclecticlight.co/2019/08/15/global-defaults-in-macos-mojave).
// Test: CoreGraphics/Wayland.backend/tests/key-repeat-preferences.m (quirk_tick_is_15_ms)
static double repeatPreferenceMilliseconds(CFStringRef key) {
    CFPropertyListRef value = CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    double milliseconds = -1;
    int ticks;
    if (value != NULL) {
        if (CFGetTypeID(value) == CFNumberGetTypeID() && CFNumberGetValue(value, kCFNumberIntType, &ticks) && ticks > 0)
            milliseconds = ticks * 15.0;
        else if (CFGetTypeID(value) == CFStringGetTypeID() && CFStringGetIntValue(value) > 0)
            milliseconds = CFStringGetIntValue(value) * 15.0;
        CFRelease(value);
    }
    return milliseconds;
}

- (void) getKeyRepeatDelay: (CFTimeInterval *) delay interval: (CFTimeInterval *) interval {
    int32_t rate, milliseconds;
    @synchronized(self) {
        rate = _repeatRate;
        milliseconds = _repeatDelay;
    }
    if (rate <= 0) {
        *delay = *interval = CGS_KEY_REPEAT_OFF;
        return;
    }

    double preferredDelay = repeatPreferenceMilliseconds(CFSTR("InitialKeyRepeat"));
    double preferredInterval = repeatPreferenceMilliseconds(CFSTR("KeyRepeat"));
    *delay = (preferredDelay > 0 ? preferredDelay : milliseconds) / 1000.0;
    *interval = preferredInterval > 0 ? preferredInterval / 1000.0 : 1.0 / rate;
}

- (void) startKeyRepeat: (uint32_t) keycode {
    [self stopKeyRepeat];
    _repeatKeycode = keycode;

    CFTimeInterval delay, interval;
    [self getKeyRepeatDelay: &delay interval: &interval];

    CFRunLoopTimerContext context = {.version = 0, .info = self};
    _repeatTimer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + delay,
                                        interval, 0, 0, repeatTimerCallback, &context);
    CFRunLoopAddTimer(CFRunLoopGetMain(), _repeatTimer, kCFRunLoopCommonModes);
}

- (void) stopKeyRepeat {
    if (_repeatTimer != NULL) {
        CFRunLoopTimerInvalidate(_repeatTimer);
        CFRelease(_repeatTimer);
        _repeatTimer = NULL;
    }
    _repeatKeycode = 0;
}

- (void) repeatKey {
    if (![_keymap isUsable] || _repeatKeycode == 0)
        return;
    // A repeat is the key typed again, not a step of a sequence.
    [self postKeyEventForKeycode: _repeatKeycode pressed: YES repeat: YES serial: 0 text: nil];
}

#pragma mark - Events

- (void) keyboardEvent: (uint32_t) opcode arguments: (union wl_argument *) args {
    id<CGSNativeConnectionObserver> observer = [self observer];
    // A scroll frame that is not complete yet goes out before the key event that follows it.
    [(CGSConnectionWayland *) _connection flushPendingPointerEvents];
    // What the observer queued about the pointer before this event must go out first.
    if ([observer respondsToSelector: @selector(nativeConnectionWillPostKeyboardEvent)])
        [observer nativeConnectionWillPostKeyboardEvent];

    switch (opcode) {
    case WP_KEYBOARD_EV_KEYMAP:
        // The descriptor is the connection's to close.
        if ([_keymap installKeymapAndReport: args[0].u fd: args[1].h size: args[2].u])
            [self keymapInstalled];
        break;

    case WP_KEYBOARD_EV_ENTER: {
        [self resetKeyboardModifiers];
        _focus = (struct wl_proxy *) args[1].o;
        _unmappedFocus = NULL;
        _resignedOnLeave = NO;
        [_connection keyboardEnteredSurface: _focus];
        struct wl_array *keys = args[2].a;
        for (size_t i = 0; i < keys->size / sizeof(uint32_t); i++) {
            uint32_t raw = WaylandArrayWord(keys, i);
            [_heldKeyIdentities setObject: [NSNumber numberWithInt: -1]
                                   forKey: [NSNumber numberWithUnsignedInt: raw + 8]];
            [self setKeyDown: raw + 8 pressed: YES];
        }
        // Enter is followed by modifiers: classify under that current group, without inventing key
        // presses for keys held before focus arrived.
        _classifyHeldKeys = YES;
        _syncModifierFlags = YES;
        // A surface of the process has the keyboard focus: the process is the front process (before the
        // framework that owns the surfaces hears of it).
        _CGSNativeFocusReport(YES);
        if ([observer respondsToSelector: @selector(nativeConnectionKeyboardFocusChanged:)])
            [observer nativeConnectionKeyboardFocusChanged: _focus];
        [_connection pointerLockTargetMayHaveChanged];
        break;
    }

    case WP_KEYBOARD_EV_LEAVE: {
        CGSWaylandInputForgetKeyEchoes();
        [self releaseHeldHotKeys];
        _focus = NULL;
        [_connection keyboardLeftSurface: (struct wl_proxy *) args[1].o];
        [self stopKeyRepeat];
        // The compositor sends the releases to the surface with the keyboard focus only: the keys down now stay
        // down in the key state tables for ever if the focus is not given back before they are let go. A key held
        // until the next enter is in the array of that event, and is reported down by the fallback of -isKeyDown:.
        [self forgetKeys];
        if ([observer respondsToSelector: @selector(nativeConnectionKeyboardFocusChanged:)])
            [observer nativeConnectionKeyboardFocusChanged: NULL];
        // The focus leaving a surface that the process unmapped or destroyed (its last window was closed or
        // hidden) did not go to another client: the process stays the front process, as when the focus is
        // nowhere on X11. A surface destroyed in the meantime reaches the event as NULL.
        if (_unmappedFocus != NULL && (args[1].o == NULL || _unmappedFocus == (struct wl_proxy *) args[1].o)) {
            _unmappedFocus = NULL;
            break;
        }
        _unmappedFocus = NULL;
        // The focus moving from one surface of the process to another arrives as a leave and an enter in
        // the same dispatch; a leave that no enter follows means another client has the focus.
#if __BLOCKS__
        CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{
            [self reportFocusLostIfNoKeyboardFocus];
        });
#else
        [_connection performAfterDispatchTarget: self
                                         action: @selector(reportFocusLostIfNoKeyboardFocus)
                                         object: nil
                                          other: nil];
#endif
        break;
    }

    case WP_KEYBOARD_EV_KEY: {
        if (![_keymap isUsable] || _focus == NULL)
            break;
        [self flushPendingModifier];
        uint32_t keycode = args[2].u + 8;
        BOOL pressed = args[3].u == WP_KEYBOARD_KEY_STATE_PRESSED;
        uint32_t serial = args[0].u;
        [self setKeyDown: keycode pressed: pressed];
        if (serial != 0)
            [_connection inputPressedWithSerial: serial];
        if (pressed && [observer respondsToSelector: @selector(nativeConnectionKeyPressedWithSerial:)])
            [observer nativeConnectionKeyPressedWithSerial: serial];

        NSNumber *held = [_heldKeyIdentities objectForKey: [NSNumber numberWithUnsignedInt: keycode]];
        int modifier = held != nil ? [held intValue] : [_keymap modifierKeyCodeForKeycode: keycode];
        if (pressed) {
            [_heldKeyIdentities setObject: [NSNumber numberWithInt: modifier]
                                   forKey: [NSNumber numberWithUnsignedInt: keycode]];
            unsigned short carbon = modifier >= 0
                    ? (unsigned short) modifier
                    : carbonKeyCodeForKeycode(_keymap, keycode);
            [self pressCarbonKeyCode: carbon forKeycode: keycode];
        } else {
            [_heldKeyIdentities removeObjectForKey: [NSNumber numberWithUnsignedInt: keycode]];
        }
        CGEventRef posted = NULL;
        BOOL echo = CGSWaylandInputTakeEcho(args[2].u, [_keymap keysymForKeycode: keycode], pressed, args[1].u, &posted);
        if (echo && modifier < 0)
            _CGSEventStreamBeginEcho(posted, pressed ? kCGEventKeyDown : kCGEventKeyUp);
        do {
            if (modifier >= 0) {
                _modifierKeycode = modifier;
                _hasModifierKeycode = YES;
                _modifierIsEcho = echo;
                _modifierPosted = posted;
                posted = NULL;
                // A mask-changing key is followed by modifiers; an overlapping modifier need not be. A
                // sync drains the compositor's already queued events even across socket reads before the
                // idle fallback. It is not a keyboard frame or a fence for future input events.
                union wl_argument syncArgs[1] = {{.o = NULL}};
                _modifierSync = [_connection createObject: (struct wl_proxy *) _connection->_wlDisplay
                                                   opcode: WP_DISPLAY_SYNC
                                                interface: &wl_callback_interface
                                                arguments: syncArgs
                                                     kind: CGSWaylandObjectKeyboardSync
                                                   object: self];
                [_connection flush];
                break; // Modifiers are neither text nor repeatable keys.
            }
            if ([self takeKeyAsHotKey: keycode pressed: pressed])
                break;

            // A dead key or the Compose key is not delivered: what the sequence produces is, as the characters of
            // the key that completes it, and the release of a key that was not delivered is not either.
            NSString *composed = nil;
            if (pressed) {
                if ([_keymap composeKeycode: keycode text: &composed] == CGSKeyComposeConsumed) {
                    [_composingKeys addObject: [NSNumber numberWithUnsignedInt: keycode]];
                    break;
                }
            } else if ([_composingKeys containsObject: [NSNumber numberWithUnsignedInt: keycode]]) {
                [_composingKeys removeObject: [NSNumber numberWithUnsignedInt: keycode]];
                break;
            }
            [self postKeyEventForKeycode: keycode pressed: pressed repeat: NO serial: pressed ? serial : 0 text: composed];
            if (pressed && _repeatRate > 0 && [_keymap keyRepeats: keycode])
                [self startKeyRepeat: keycode];
            else if (!pressed && keycode == _repeatKeycode)
                [self stopKeyRepeat];
        } while (0);
        if (echo && modifier < 0)
            _CGSEventStreamEndEcho();
        if (posted != NULL)
            CFRelease(posted);
        if (!pressed)
            [self releaseCarbonKeyCodeForKeycode: keycode];
        break;
    }

    case WP_KEYBOARD_EV_MODIFIERS: {
        uint64_t oldFlags = [self modifierFlags];
        if ([_keymap isUsable]) {
            [_keymap updateDepressed: args[1].u latched: args[2].u locked: args[3].u group: args[4].u];
            if (_classifyHeldKeys)
                [self classifyHeldKeys];
        }
        if (_hasModifierKeycode)
            [self flushPendingModifier];
        else if (_syncModifierFlags || [self modifierFlags] != oldFlags)
            [self postModifierKeycode: 0xFFFF];
        _syncModifierFlags = NO;
        break;
    }

    case WP_KEYBOARD_EV_REPEAT_INFO:
        @synchronized(self) {
            _repeatRate = args[0].i;
            _repeatDelay = args[1].i;
        }
        if (_repeatRate <= 0)
            [self stopKeyRepeat];
        break;
    }
}

- (void) modifierSyncDone: (struct wl_proxy *) proxy {
    if (proxy == _modifierSync)
        [self flushPendingModifier];
}

- (void) keymapInstalled {
    [self stopKeyRepeat];
    [self cancelPendingModifier];
    // Preserve press-time identities through keymap changes until release. Only keys the enter
    // event seeded need classification under the current group.
    _syncModifierFlags = _focus != NULL;
}

- (void) stop {
    [self releaseHeldHotKeys];
    [self stopKeyRepeat];
    [self resetComposition];
    [self cancelPendingModifier];
    // The seat can take the keyboard away with no leave before.
    [self forgetKeys];
    _focus = NULL;
    _hasPendingTimestamp = NO;
}

- (void) surfaceUnmapped: (struct wl_proxy *) surface {
    if (surface != NULL && surface == _focus)
        _unmappedFocus = surface;
}

- (void) surfaceDestroyed: (struct wl_proxy *) surface {
    if (_focus == NULL || surface != _focus)
        return;
    _unmappedFocus = surface;
    [self releaseHeldHotKeys];
    _focus = NULL;
    [self stopKeyRepeat];
    [self forgetKeys];
}

// The keys down now are not heard of any more: their releases go elsewhere.
- (void) forgetKeys {
    [self resetKeyboardModifiers];
    [self clearKeysDown];
    const uint8_t none[32] = { 0 };
    _CGSEventStreamSyncKeys(none);
}

@end
