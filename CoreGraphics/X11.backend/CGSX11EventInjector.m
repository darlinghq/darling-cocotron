/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// See CGSX11EventInjector.h. libXtst is loaded at run time: only programs that post events need it.
#import "CGSX11EventInjector.h"
#import "CGSConnectionX11.h"
#include "CarbonKeys.h"
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <CoreGraphics/CGSKeySymToUnicodePrivate.h>

#include <X11/XKBlib.h>
#include <X11/keysym.h>
#include <elfcalls.h>
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

extern struct elf_calls *_elfcalls;

static int (*g_fakeKey)(Display *, unsigned int, Bool, unsigned long);
static int (*g_fakeButton)(Display *, unsigned int, Bool, unsigned long);
static int (*g_fakeMotion)(Display *, int, int, int, unsigned long);
static Bool (*g_query)(Display *, int *, int *, int *, int *);

// The number of points a wheel step scrolls, and that a line of a line-based scroll event stands for.
#define kPointsPerStep 10
// Keycodes without symbols used to type characters that are on no key.
#define kSpareKeys 24
// A borrowed keycode gets its symbols back this long after it was last typed with. Programs look a key up in the
// keyboard mapping when they read the event, so it cannot be taken back at once.
#define kSpareIdleNanoseconds 2000000000ull
#define kExitGraceNanoseconds 300000000ull

// An event the server was asked for, which is to come back to a window of this process (an echo).
typedef struct Expected {
	struct Expected *next;
	unsigned long serial; // of the request that makes the event
	int type;             // the X event type
	unsigned int detail;  // the keycode or button
	int x, y;             // where, for a motion
	CGEventRef posted;    // retained, NULL for the second and further events of one posted event
	CGEventType eventType;
} Expected;

// What the process holds down on the server, so that it can be let go when the process ends.
static uint8_t g_heldKeys[32];
static uint32_t g_heldButtons;
static pthread_mutex_t g_mutex = PTHREAD_MUTEX_INITIALIZER;
static Expected *g_expected; // oldest first
static KeyCode g_spare[kSpareKeys];
static KeySym g_spareSymbol[kSpareKeys];
static int g_spareCount, g_spareNext;
static uint64_t g_spareUsed;
static BOOL g_spareThread;
static Display *g_display;

static uint64_t now(void) {
	struct timespec time;
	clock_gettime(CLOCK_MONOTONIC, &time);
	return (uint64_t) time.tv_sec * 1000000000ull + time.tv_nsec;
}

static void *hostSymbol(void *library, const char *name) {
	void *raw = ELFCALL(_elfcalls, dlsym)(library, name);
	return raw == NULL ? NULL : ELFCALLS_SIGN(raw);
}

static BOOL loadLibrary(void) {
	static BOOL tried, loaded;
	if (!tried) {
		tried = YES;
		void *library = _elfcalls != NULL ? ELFCALL(_elfcalls, dlopen)("libXtst.so.6") : NULL;
		if (library != NULL) {
			g_query = hostSymbol(library, "XTestQueryExtension");
			g_fakeKey = hostSymbol(library, "XTestFakeKeyEvent");
			g_fakeButton = hostSymbol(library, "XTestFakeButtonEvent");
			g_fakeMotion = hostSymbol(library, "XTestFakeMotionEvent");
			loaded = g_query && g_fakeKey && g_fakeButton && g_fakeMotion;
		}
	}
	return loaded;
}

// Gives the borrowed keycodes no symbols again, except those still held down. Called with g_mutex held and the
// display locked.
static void restoreSpares(Display *display) {
	KeySym none = NoSymbol;
	for (int i = 0; i < g_spareCount; i++) {
		if (g_spareSymbol[i] != NoSymbol && !(g_heldKeys[g_spare[i] / 8] & (1 << (g_spare[i] % 8)))) {
			XChangeKeyboardMapping(display, g_spare[i], 1, &none, 1);
			g_spareSymbol[i] = NoSymbol;
		}
	}
	XSync(display, False);
}

// A thread that lives while keycodes are borrowed. A plain thread: the PowerPC build of the backend has neither
// blocks nor libdispatch.
static void *restoreIdleSpares(void *context) {
	pthread_mutex_lock(&g_mutex);
	while (g_display != NULL && now() - g_spareUsed < kSpareIdleNanoseconds) {
		uint64_t left = kSpareIdleNanoseconds - (now() - g_spareUsed);
		pthread_mutex_unlock(&g_mutex);
		usleep(left / 1000 + 1);
		pthread_mutex_lock(&g_mutex);
	}
	if (g_display != NULL) {
		XLockDisplay(g_display);
		restoreSpares(g_display);
		XUnlockDisplay(g_display);
	}
	g_spareThread = NO;
	pthread_mutex_unlock(&g_mutex);
	return NULL;
}

// Restores the borrowed keycodes once they have been idle, so that a process that is killed later leaves none.
// Called with g_mutex held.
static void restoreSparesWhenIdle(void) {
	pthread_t thread;
	if (!g_spareThread && pthread_create(&thread, NULL, restoreIdleSpares, NULL) == 0) {
		pthread_detach(thread);
		g_spareThread = YES;
	}
}

// Takes back what the process changed on the server: held keys and buttons, and the borrowed keycodes.
static void restoreServer(void) {
	pthread_mutex_lock(&g_mutex);
	Display *display = g_display;
	if (display != NULL) {
		XLockDisplay(display);
		for (unsigned int code = 0; code < 256; code++) {
			if (g_heldKeys[code / 8] & (1 << (code % 8)))
				g_fakeKey(display, code, False, 0);
		}
		for (unsigned int button = 1; button < 32; button++) {
			if (g_heldButtons & (1u << button))
				g_fakeButton(display, button, False, 0);
		}
		memset(g_heldKeys, 0, sizeof(g_heldKeys));
		g_heldButtons = 0;
		XSync(display, False);
		BOOL borrowed = NO;
		for (int i = 0; i < g_spareCount; i++)
			borrowed |= g_spareSymbol[i] != NoSymbol;
		// A program that types a string and ends must not take the characters away before they were read.
		if (borrowed && now() - g_spareUsed < kExitGraceNanoseconds)
			usleep((kExitGraceNanoseconds - (now() - g_spareUsed)) / 1000);
		restoreSpares(display);
		XUnlockDisplay(display);
	}
	pthread_mutex_unlock(&g_mutex);
}

// Called with g_mutex held.
static void expect(unsigned long serial, int type, unsigned int detail, int x, int y, CGEventRef posted, CGEventType eventType) {
	Expected *expected = malloc(sizeof(Expected)), **end = &g_expected;
	*expected = (Expected){ NULL, serial, type, detail, x, y, posted != NULL ? (CGEventRef) CFRetain(posted) : NULL, eventType };
	while (*end != NULL)
		end = &(*end)->next;
	*end = expected;
}

static BOOL isKey(int type) {
	return type == KeyPress || type == KeyRelease;
}

@implementation CGSX11EventInjector

- (instancetype) initWithConnection: (CGSConnectionX11 *) connection {
	self = [super init];
	int opcode, event, error, major, minor;
	Display *display = connection->_display;

	if (self == nil || !loadLibrary() || XQueryExtension(display, "XWAYLAND", &opcode, &event, &error) ||
		!g_query(display, &event, &error, &major, &minor)) {
		[self release];
		return nil;
	}
	_connection = connection;

	pthread_mutex_lock(&g_mutex);
	if (g_display == NULL)
		atexit(restoreServer);
	g_display = display;
	pthread_mutex_unlock(&g_mutex);
	return self;
}

- (void) dealloc {
	restoreServer();
	pthread_mutex_lock(&g_mutex);
	g_display = NULL;
	pthread_mutex_unlock(&g_mutex);
	[super dealloc];
}

// Presses or releases a key. `posted` goes with it when an echo is to be expected. Called with g_mutex held.
- (void) key: (unsigned int) code down: (BOOL) down echo: (BOOL) echo posted: (CGEventRef) posted type: (CGEventType) type {
	Display *display = _connection->_display;
	if (code == 0 || code > 255)
		return;
	if (echo)
		expect(NextRequest(display), down ? KeyPress : KeyRelease, code, 0, 0, posted, type);
	g_fakeKey(display, code, down, 0);
	if (down)
		g_heldKeys[code / 8] |= 1 << (code % 8);
	else
		g_heldKeys[code / 8] &= ~(1 << (code % 8));
}

// The keycode of a Mac virtual key: the modifier keys by their symbol, which follows remapped keyboards, the
// others by where they are, so that the server's layout gives them their characters.
- (unsigned int) keycodeForVirtualKey: (CGKeyCode) virtualKey {
	KeySym symbol = NoSymbol;
	switch (virtualKey) {
		case kVK_Shift: symbol = XK_Shift_L; break;
		case kVK_RightShift: symbol = XK_Shift_R; break;
		case kVK_Control: symbol = XK_Control_L; break;
		case kVK_RightControl: symbol = XK_Control_R; break;
		case kVK_Option: symbol = XK_Alt_L; break;
		case kVK_RightOption: symbol = XK_Alt_R; break;
		case kVK_Command: symbol = XK_Super_L; break;
		case kVK_RightCommand: symbol = XK_Super_R; break;
		case kVK_CapsLock: symbol = XK_Caps_Lock; break;
	}
	unsigned int code = symbol != NoSymbol ? XKeysymToKeycode(_connection->_display, symbol) : 0;
	if (code != 0)
		return code;
	return virtualKey < sizeof(carbonToX11) / sizeof(carbonToX11[0]) ? carbonToX11[virtualKey] : 0;
}

// Presses the modifier keys the flags ask for and the server does not have down; `pressed` gets their keycodes.
// Returns how many. Called with g_mutex held.
- (int) pressModifiers: (CGEventFlags) flags pressed: (unsigned int *) pressed echo: (BOOL) echo {
	static const struct {
		CGEventFlags flag;
		KeySym left, right;
	} modifiers[] = {
		{ kCGEventFlagMaskShift, XK_Shift_L, XK_Shift_R },
		{ kCGEventFlagMaskControl, XK_Control_L, XK_Control_R },
		{ kCGEventFlagMaskAlternate, XK_Alt_L, XK_Alt_R },
		{ kCGEventFlagMaskCommand, XK_Super_L, XK_Super_R },
	};
	Display *display = _connection->_display;
	char down[32];
	int count = 0;

	XQueryKeymap(display, down);
	for (int i = 0; i < 4; i++) {
		if (!(flags & modifiers[i].flag))
			continue;
		unsigned int left = XKeysymToKeycode(display, modifiers[i].left);
		unsigned int right = XKeysymToKeycode(display, modifiers[i].right);
		if ((left != 0 && (down[left / 8] & (1 << (left % 8)))) || (right != 0 && (down[right / 8] & (1 << (right % 8)))))
			continue;
		if (left == 0)
			continue;
		[self key: left down: YES echo: echo posted: NULL type: kCGEventFlagsChanged];
		pressed[count++] = left;
	}
	return count;
}

- (void) releaseModifiers: (unsigned int *) pressed count: (int) count echo: (BOOL) echo {
	while (count > 0)
		[self key: pressed[--count] down: NO echo: echo posted: NULL type: kCGEventFlagsChanged];
}

// The character the key types in the server's layout, with shift or without.
- (uint32_t) characterOfKeycode: (unsigned int) code shift: (BOOL) shift {
	XkbStateRec state = { 0 };
	XkbGetState(_connection->_display, XkbUseCoreKbd, &state);
	KeySym symbol = XkbKeycodeToKeysym(_connection->_display, code, state.group, shift ? 1 : 0);
	return symbol == NoSymbol ? 0 : CGSKeySymToUnicode((uint32_t) symbol);
}

// A keycode that types `symbol`, borrowed from those without symbols. Each character keeps its keycode until the
// borrowed ones run out, so that a client that looks the key up late still finds it. Called with g_mutex held.
- (unsigned int) spareKeycodeFor: (KeySym) symbol {
	Display *display = _connection->_display;
	g_spareUsed = now();
	restoreSparesWhenIdle();
	if (g_spareCount == 0) {
		int first, last;
		XDisplayKeycodes(display, &first, &last);
		for (int code = last; code >= first && g_spareCount < kSpareKeys; code--) {
			BOOL used = NO;
			for (int group = 0; group < XkbNumKbdGroups && !used; group++) {
				for (int level = 0; level < 4 && !used; level++)
					used = XkbKeycodeToKeysym(display, code, group, level) != NoSymbol;
			}
			if (!used)
				g_spare[g_spareCount++] = code;
		}
		if (g_spareCount == 0)
			return 0;
	}
	for (int i = 0; i < g_spareCount; i++) {
		if (g_spareSymbol[i] == symbol)
			return g_spare[i];
	}
	int i = g_spareNext;
	g_spareNext = (g_spareNext + 1) % g_spareCount;
	g_spareSymbol[i] = symbol;
	// Both levels, so that a held shift does not change what the key types.
	KeySym symbols[2] = { symbol, symbol };
	XChangeKeyboardMapping(display, g_spare[i], 2, symbols, 1);
	XSync(display, False);
	return g_spare[i];
}

// The keysym that types a character.
static KeySym symbolOfCharacter(uint32_t character) {
	if (character == '\r' || character == '\n')
		return XK_Return;
	if (character == '\t')
		return XK_Tab;
	if (character == 8 || character == 0x7f)
		return XK_BackSpace;
	if (character == 0x1b)
		return XK_Escape;
	return character < 0x100 ? character : 0x01000000 | character;
}

// The key up of a typed string: nothing is held, so only a window of this process is told, by a release sent to it
// behind the events the server has for it. Called with g_mutex held.
- (void) endString: (unsigned int) code event: (CGEventRef) event {
	Display *display = _connection->_display;
	XEvent release = { 0 };
	int revert;

	XGetInputFocus(display, &release.xkey.window, &revert);
	if (release.xkey.window <= PointerRoot)
		return;
	release.xkey.type = KeyRelease;
	release.xkey.root = DefaultRootWindow(display);
	release.xkey.keycode = code;
	release.xkey.same_screen = True;
	expect(NextRequest(display), KeyRelease, code, 0, 0, event, kCGEventKeyUp);
	XSendEvent(display, release.xkey.window, True, KeyReleaseMask, &release);
}

// A keyboard event whose characters are not those of its key: each is typed on a borrowed keycode, pressed and
// released when the key down is posted. The server would repeat a key left down, and ignore a second press of it,
// while a key up need not be posted for a string. Called with g_mutex held.
- (void) typeString: (const UniChar *) string length: (UniCharCount) length event: (CGEventRef) event echo: (BOOL) echo {
	BOOL down = CGEventGetType(event) == kCGEventKeyDown;
	CGEventRef posted = event;
	for (UniCharCount i = 0; i < length; i++) {
		uint32_t character = string[i];
		if (character >= 0xD800 && character < 0xDC00 && i + 1 < length && string[i + 1] >= 0xDC00 && string[i + 1] < 0xE000)
			character = 0x10000 + ((character - 0xD800) << 10) + (string[++i] - 0xDC00);
		unsigned int code = [self spareKeycodeFor: symbolOfCharacter(character)];
		if (down) {
			[self key: code down: YES echo: echo posted: posted type: kCGEventKeyDown];
			[self key: code down: NO echo: echo posted: NULL type: kCGEventKeyUp];
		} else if (i + 1 >= length && echo && code != 0) {
			[self endString: code event: event];
		}
		posted = NULL;
	}
}

- (void) postKeyEvent: (CGEventRef) event {
	CGEventType type = CGEventGetType(event);
	CGKeyCode virtualKey = (CGKeyCode) CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
	CGEventFlags flags = CGEventGetFlags(event);
	BOOL echo = [_connection _keyboardFocusIsOwnWindow];
	unsigned int code = [self keycodeForVirtualKey: virtualKey];

	// A modifier key, whether posted as flags changed or as key down and up: the server's event for it comes
	// back as flags changed.
	CGEventFlags flag = 0;
	switch (virtualKey) {
		case kVK_Shift: case kVK_RightShift: flag = kCGEventFlagMaskShift; break;
		case kVK_Control: case kVK_RightControl: flag = kCGEventFlagMaskControl; break;
		case kVK_Option: case kVK_RightOption: flag = kCGEventFlagMaskAlternate; break;
		case kVK_Command: case kVK_RightCommand: flag = kCGEventFlagMaskCommand; break;
		case kVK_CapsLock:
			// The key toggles: the flag says on or off, the server is given one stroke.
			if (type == kCGEventKeyUp)
				return;
			[self key: code down: YES echo: echo posted: event type: kCGEventFlagsChanged];
			[self key: code down: NO echo: echo posted: NULL type: kCGEventFlagsChanged];
			return;
	}
	if (flag != 0) {
		BOOL down = type == kCGEventFlagsChanged ? (flags & flag) != 0 : type == kCGEventKeyDown;
		[self key: code down: down echo: echo posted: event type: kCGEventFlagsChanged];
		return;
	}
	if (type == kCGEventFlagsChanged)
		return;

	if (_CGSEventHasSetString(event)) {
		UniChar string[32];
		UniCharCount length = 0;
		CGEventKeyboardGetUnicodeString(event, 32, &length, string);
		// The string of the key itself (a client that posts again what it received) is typed with the key.
		if (length > 0 && !(length == 1 && code != 0 &&
				string[0] == [self characterOfKeycode: code shift: (flags & kCGEventFlagMaskShift) != 0])) {
			[self typeString: string length: length event: event echo: echo];
			return;
		}
	}

	unsigned int pressed[4];
	int count = [self pressModifiers: flags pressed: pressed echo: echo];
	[self key: code down: type == kCGEventKeyDown echo: echo posted: event type: type];
	[self releaseModifiers: pressed count: count echo: echo];
}

// Moves the pointer. With `always` the server is told even when the pointer is there already, as a posted
// movement is an event of its own. A movement that comes back to a window of this process is the posted event,
// or, with a NULL one, dropped: a click moves the pointer on its way.
- (void) moveTo: (CGPoint) location always: (BOOL) always posted: (CGEventRef) posted type: (CGEventType) type {
	Display *display = _connection->_display;
	int x, y, rootX, rootY, winX, winY;
	Window root, child;
	unsigned int mask;

	[_connection _getRootX: &x y: &y forPoint: location];
	if (!always && XQueryPointer(display, DefaultRootWindow(display), &root, &child, &rootX, &rootY, &winX, &winY, &mask) &&
		rootX == x && rootY == y)
		return;
	unsigned long serial = NextRequest(display);
	g_fakeMotion(display, -1, x, y, 0);
	XSync(display, False);
	// Ours when the pointer is now in a window of this process, or a button pressed in one still holds it. The
	// thread that reads the event waits for g_mutex, which we hold, so it is not too late to say what to expect.
	if ([_connection _pointerIsOverOwnWindow] || g_heldButtons != 0)
		expect(serial, MotionNotify, 0, x, y, posted, type);
}

- (void) postMouseEvent: (CGEventRef) event {
	Display *display = _connection->_display;
	CGEventType type = CGEventGetType(event);
	CGPoint location = CGEventGetLocation(event);
	unsigned int number = (unsigned int) CGEventGetIntegerValueField(event, kCGMouseEventButtonNumber);
	BOOL down = type == kCGEventLeftMouseDown || type == kCGEventRightMouseDown || type == kCGEventOtherMouseDown;
	BOOL button = down || type == kCGEventLeftMouseUp || type == kCGEventRightMouseUp || type == kCGEventOtherMouseUp;
	unsigned int detail = 0;

	if (type == kCGEventLeftMouseDown || type == kCGEventLeftMouseUp)
		detail = 1;
	else if (type == kCGEventRightMouseDown || type == kCGEventRightMouseUp)
		detail = 3;
	else if (button)
		// Buttons 4 to 7 of X are the wheel.
		detail = number == 2 ? 2 : number >= 3 && number < 26 ? number + 5 : 0;

	if (!button) {
		[self moveTo: location always: YES posted: event type: type];
		return;
	}
	// The motion first: a click happens where the event says.
	[self moveTo: location always: NO posted: NULL type: kCGEventMouseMoved];
	// Ours, now that the pointer is there, or because a button we pressed in a window of ours holds the pointer.
	BOOL echo = [_connection _pointerIsOverOwnWindow] || g_heldButtons != 0;
	if (detail == 0)
		return;

	unsigned int pressed[4];
	int count = [self pressModifiers: CGEventGetFlags(event) pressed: pressed echo: [_connection _keyboardFocusIsOwnWindow]];
	if (echo)
		expect(NextRequest(display), down ? ButtonPress : ButtonRelease, detail, 0, 0, event, type);
	g_fakeButton(display, detail, down, 0);
	if (down)
		g_heldButtons |= 1u << detail;
	else
		g_heldButtons &= ~(1u << detail);
	[self releaseModifiers: pressed count: count echo: [_connection _keyboardFocusIsOwnWindow]];
}

- (void) postScrollEvent: (CGEventRef) event {
	static int64_t remainder[2];
	Display *display = _connection->_display;
	BOOL continuous = CGEventGetIntegerValueField(event, kCGScrollWheelEventIsContinuous) != 0;
	BOOL echo = [_connection _pointerIsOverOwnWindow];
	CGEventRef posted = event;

	for (int axis = 0; axis < 2; axis++) {
		int64_t steps;
		if (continuous) {
			remainder[axis] += CGEventGetIntegerValueField(event,
				axis == 0 ? kCGScrollWheelEventPointDeltaAxis1 : kCGScrollWheelEventPointDeltaAxis2);
			steps = remainder[axis] / kPointsPerStep;
			remainder[axis] -= steps * kPointsPerStep;
		} else {
			steps = CGEventGetIntegerValueField(event, axis == 0 ? kCGScrollWheelEventDeltaAxis1 : kCGScrollWheelEventDeltaAxis2);
		}
		// Positive is up, or to the left.
		unsigned int detail = axis == 0 ? (steps > 0 ? 4 : 5) : (steps > 0 ? 6 : 7);
		for (int64_t i = 0; i < llabs(steps) && i < 100; i++) {
			if (echo)
				expect(NextRequest(display), ButtonPress, detail, 0, 0, posted, kCGEventScrollWheel);
			posted = NULL;
			g_fakeButton(display, detail, True, 0);
			g_fakeButton(display, detail, False, 0);
		}
	}
}

- (BOOL) postEvent: (CGEventRef) event {
	Display *display = _connection->_display;
	BOOL taken = YES;

	pthread_mutex_lock(&g_mutex);
	XLockDisplay(display);
	switch (CGEventGetType(event)) {
		case kCGEventKeyDown: case kCGEventKeyUp: case kCGEventFlagsChanged:
			[self postKeyEvent: event];
			break;
		case kCGEventLeftMouseDown: case kCGEventLeftMouseUp: case kCGEventRightMouseDown: case kCGEventRightMouseUp:
		case kCGEventOtherMouseDown: case kCGEventOtherMouseUp: case kCGEventMouseMoved: case kCGEventLeftMouseDragged:
		case kCGEventRightMouseDragged: case kCGEventOtherMouseDragged:
			[self postMouseEvent: event];
			break;
		case kCGEventScrollWheel:
			[self postScrollEvent: event];
			break;
		default:
			taken = NO;
			break;
	}
	XFlush(display);
	XUnlockDisplay(display);
	pthread_mutex_unlock(&g_mutex);
	[_connection _forgetInputState];
	return taken;
}

// An event carries the serial of the last request the server had processed when it was sent, so the echo of a request
// never has a lower one. It can have a higher one: a window manager that holds the pointer back while it looks at a click
// lets the events go later. The events of the keyboard, and those of the pointer, stay in order though: once one that was
// made after a request is here, no echo that comes before it is still on its way.
- (BOOL) takeEchoOfEvent: (XEvent *) event posted: (CGEventRef *) posted type: (CGEventType *) type {
	unsigned int detail = 0;
	switch (event->type) {
		case KeyPress: case KeyRelease: detail = event->xkey.keycode; break;
		case ButtonRelease:
			// The wheel has no echo of its release.
			if (event->xbutton.button >= 4 && event->xbutton.button <= 7)
				return NO;
			// fall through
		case ButtonPress: detail = event->xbutton.button; break;
		case MotionNotify: break;
		default: return NO;
	}

	pthread_mutex_lock(&g_mutex);
	Expected *found = g_expected;
	while (found != NULL && (found->type != event->type || (long) (event->xany.serial - found->serial) < 0 ||
			found->detail != detail ||
			(event->type == MotionNotify && (found->x != event->xmotion.x_root || found->y != event->xmotion.y_root))))
		found = found->next;

	for (Expected **link = &g_expected, *expected; (expected = *link) != NULL;) {
		if (expected == found) {
			*link = expected->next;
			break;
		}
		if (isKey(expected->type) != isKey(event->type) || (long) (event->xany.serial - expected->serial) <= 0) {
			link = &expected->next;
			continue;
		}
		*link = expected->next;
		if (expected->posted != NULL)
			CFRelease(expected->posted);
		free(expected);
	}
	pthread_mutex_unlock(&g_mutex);

	if (found == NULL)
		return NO;
	*posted = found->posted;
	*type = found->eventType;
	free(found);
	return YES;
}

@end
