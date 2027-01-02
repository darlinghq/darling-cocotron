/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// SPDX-License-Identifier: GPL-3.0-only

// What a window does with the events of the host: -hostEvent:, -postAction:, -releaseHeldKeys, -hostWindowGone,
// -releaseHeldButtons, -invalidate and -recreateWithWidth:... of CGSWindowMacOS.m (window.inc, cut out by run.sh),
// compiled against stand-ins for the connection (which records what is posted, in order), the host window and the UI layer.

#import <Foundation/Foundation.h>
#include <stdint.h>
#include <string.h>
#include "CGSMacOSEvent.h"
#pragma clang diagnostic ignored "-Wunused-function"

const CGRect CGRectNull = {{INFINITY, INFINITY}, {0, 0}};
static bool rectIsNull(CGRect r) { return r.origin.x == INFINITY && r.origin.y == INFINITY; }
const CGRect CGRectZero = {{0, 0}, {0, 0}};
typedef uint32_t CGSWindowID;
typedef int CGError;
enum { kCGSErrorSuccess = 0 };
enum { kCGSToplevelEventCloseRequested, kCGSToplevelEventBackingScaleChanged, kCGSToplevelEventFrameChanged,
       kCGSToplevelEventFocusGained, kCGSToplevelEventFocusLost };
typedef enum {
    kCGSWindowEventCloseRequested = 1,
    kCGSWindowEventActivated = 2,
    kCGSWindowEventDeactivated = 3,
    kCGSWindowEventBounds = 4,
} CGSWindowEventKind;
typedef struct {
    int kind;
    CGRect rect;
    double oldScale;
    bool resized;
} CGSToplevelEvent;
typedef struct { int handle; } cgs_hwin;
typedef struct { int unused; } CGSMacOSDoorbell;
enum { kCGSOrderOut };

// What happened, in order: a letter for each call.
static char trace[512];
static unsigned ntrace;
static cgs_action keys[CGS_KEY_CODE_MAX * 4];
static unsigned nkeys, nmouse, nscroll;
static cgs_action mouse[40];
static cgs_action scrolls[4];
static int toplevel[16];
static unsigned ntoplevel;
static int carbonKinds[16];
static CGRect carbonRects[16];
static unsigned ncarbon;
static int resizedCount;
static int destroyed, freed, hostMade;
static int32_t nextTitleStatus, nextFrameStatus, nextShowStatus;
static void note(char c) { trace[ntrace++] = c; trace[ntrace] = 0; }
#define TITLE_MAX_BYTES 512
static int cgs_host_status_is_loss(int32_t s) { return s == DH_E_DISCONNECTED || s == DH_E_PROVIDER_GONE; }
static int32_t cgs_hwin_set(cgs_hwin *win, uint32_t what, const dh_window_desc *d, const void *utf8, uint32_t bytes) {
    (void) win;
    (void) d;
    (void) utf8;
    (void) bytes;
    if (what == DH_WSET_TITLE) {
        note('P');
        int32_t st = nextTitleStatus;
        nextTitleStatus = DH_OK;
        return st;
    }
    if (what == DH_WSET_FRAME) {
        note('F');
        int32_t st = nextFrameStatus;
        nextFrameStatus = DH_OK;
        return st;
    }
    if (what == DH_WSET_SHOW) {
        note('S');
        int32_t st = nextShowStatus;
        nextShowStatus = DH_OK;
        return st;
    }
    return DH_OK;
}
static void cgs_hwin_free(cgs_hwin *h) { freed++; free(h); }
static void _CGSPostWindowEvent(CGSWindowEventKind kind, CGSWindowID window, CGRect rect) {
    (void) window;
    if (ncarbon < 16) {
        carbonKinds[ncarbon] = kind;
        carbonRects[ncarbon] = rect;
    }
    ncarbon++;
}

@interface CGSConnectionMacOS : NSObject
- (void) postMouseAction: (const cgs_action *) a forWindow: (id) w;
- (void) postScrollAction: (const cgs_action *) a forWindow: (id) w;
- (void) postKeyAction: (const cgs_action *) a forWindow: (id) w;
- (void) removeDoorbell: (CGSMacOSDoorbell *) d;
- (void) handleLoss;
- (void) orderWindowID: (uint32_t) i mode: (int) m relativeTo: (uint32_t) r;
- (void) noteStatus: (int32_t) status call: (const char *) call;
@end
@implementation CGSConnectionMacOS
- (void) postMouseAction: (const cgs_action *) a forWindow: (id) w { note('m'); mouse[nmouse++] = *a; }
- (void) postScrollAction: (const cgs_action *) a forWindow: (id) w { note('s'); scrolls[nscroll++] = *a; }
- (void) postKeyAction: (const cgs_action *) a forWindow: (id) w { note('k'); keys[nkeys++] = *a; }
- (void) removeDoorbell: (CGSMacOSDoorbell *) d { note('d'); }
- (void) handleLoss { note('l'); }
- (void) orderWindowID: (uint32_t) i mode: (int) m relativeTo: (uint32_t) r { note('o'); }
- (void) noteStatus: (int32_t) status call: (const char *) call { (void) status; (void) call; note('N'); }
@end

static void cgs_hwin_destroy(cgs_hwin *h) { destroyed++; note('D'); }

@interface CGSWindow : NSObject
- (void) invalidate;
@end
@implementation CGSWindow
- (void) invalidate { note('I'); }
@end

@interface CGSWindowMacOS : CGSWindow {
@public
    cgs_hwin *_hwin;
    cgs_evwin _ev;
    CGRect _frame;
    NSString *_title;
    uint32_t _scalePct, _windowId;
    BOOL _invalidated, _lostClosePosted;
    BOOL _carbonWindow, _hostShown;
    NSMutableArray<NSValue *> *_retired;
    CGSMacOSDoorbell *_doorbell;
    CGSConnectionMacOS *conn;
}
- (void) releaseHeldKeys;
- (void) releaseHeldButtons;
- (void) hostEvent: (const dh_event *) event;
- (void) postAction: (const cgs_action *) action;
- (void) hostWindowGone;
- (void) invalidateHost;
@end

static uint32_t sLoggedWindowEventTypes;

@implementation CGSWindowMacOS
- (CGSConnectionMacOS *) macConnection { return conn; }
- (void) postToplevelEvent: (CGSToplevelEvent *) e { note('T'); toplevel[ntoplevel++] = e->kind; }
- (void) cancelRetryTimer { note('c'); }
- (void) invalidateHost { note('H'); }
- (void) setProperty: (id) k value: (id) v { note('P'); }
- (void) resizeContentsTo: (CGSize) size { (void) size; resizedCount++; }
- (void) notifySurfacesSizeAndScale {}
- (CGError) getRect: (CGRect *) outRect {
    *outRect = CGRectMake(_frame.origin.x, _ev.main_max_y - _frame.origin.y - _frame.size.height,
                          _frame.size.width, _frame.size.height);
    return kCGSErrorSuccess;
}
- (cgs_hwin *) makeHostWindowWidth: (uint32_t) w height: (uint32_t) h maxW: (uint32_t) mw maxH: (uint32_t) mh doorbell: (CGSMacOSDoorbell **) d {
    hostMade++;
    *d = calloc(1, sizeof **d);
    return calloc(1, sizeof(cgs_hwin));
}
#include "window.inc"
@end

static int bad;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "%s:%d: check failed: %s\n", __FILE__, __LINE__, #c); bad = 1; } } while (0)

static CGSWindowMacOS *fresh(void) {
    memset(trace, 0, sizeof trace);
    ntrace = nkeys = nmouse = nscroll = ntoplevel = ncarbon = 0;
    resizedCount = destroyed = freed = hostMade = 0;
    nextTitleStatus = nextFrameStatus = nextShowStatus = DH_OK;
    CGSWindowMacOS *w = [CGSWindowMacOS new];
    w->conn = [CGSConnectionMacOS new];
    w->_windowId = 5;
    w->_ev.frame = (cgs_rect){100, 300, 256, 192};
    w->_ev.main_max_y = 900;
    w->_ev.scale_pct = 200;
    w->_ev.max_w = 1024;
    w->_ev.max_h = 768;
    w->_hwin = calloc(1, sizeof(cgs_hwin));
    return w;
}

static dh_event ev(uint32_t type, uint32_t code, uint32_t x, uint32_t y, uint32_t mods) {
    dh_event e;
    memset(&e, 0, sizeof e);
    e.type = type;
    e.code = code;
    e.x = x;
    e.y = y;
    e.mods = mods;
    return e;
}

int main(void) {
    CGSWindowMacOS *w = fresh();

    // The host's events reach the connection: a key, a text, a scroll and a button, each once.
    dh_event e = ev(DH_EV_KEY_DOWN, 0, 'a', 'a', 0);
    [w hostEvent: &e];
    CHECK(strcmp(trace, "k") == 0 && keys[0].kind == CGS_ACTION_KEY && keys[0].key_code == 0 && keys[0].chars[0] == 'a');
    e = ev(DH_EV_KEY_UP, 0, 0, 0, 0);
    [w hostEvent: &e];
    CHECK(strcmp(trace, "kk") == 0 && !keys[1].down && keys[1].chars[0] == 'a');
    e = ev(DH_EV_TEXT, 'x', 0, 0, 0);
    [w hostEvent: &e];
    CHECK(strcmp(trace, "kkk") == 0 && keys[2].text_only);
    e = ev(DH_EV_SCROLL, DH_SCROLL_CODE(2, -3), 0, 0, 0);
    [w hostEvent: &e];
    CHECK(strcmp(trace, "kkks") == 0 && scrolls[0].scroll_dx == 2 && scrolls[0].scroll_dy == -3);
    e = ev(DH_EV_FOCUS, 0, 0, 0, 0);
    e.flags = 0;
    [w hostEvent: &e];
    CHECK(ntoplevel == 1 && toplevel[0] == kCGSToplevelEventFocusLost);
    e.code = 1;
    e.x = 1;
    [w hostEvent: &e];
    CHECK(ntoplevel == 2 && strchr(trace, 'T') != NULL);

    // Everything held is released when the window is gone: the keys by code, then the buttons, then the close, once.
    w = fresh();
    e = ev(DH_EV_KEY_DOWN, 56, 0, 0, DH_MOD_SHIFT);
    [w hostEvent: &e];
    e = ev(DH_EV_KEY_DOWN, 0, 'A', 'a', DH_MOD_SHIFT);
    [w hostEvent: &e];
    e = ev(DH_EV_KEY_DOWN, 123, 0, 0, DH_MOD_SHIFT);
    [w hostEvent: &e];
    e = ev(DH_EV_MOUSE_DOWN, 0, 10, 10, 0);
    [w hostEvent: &e];
    nkeys = 0;
    ntrace = 0;
    trace[0] = 0;
    [w hostWindowGone];
    CHECK(nkeys == 3 && keys[0].key_code == 0 && keys[1].key_code == 56 && keys[2].key_code == 123);
    CHECK(!keys[0].down && !keys[1].down && !keys[2].down && keys[0].chars[0] == 'A');
    CHECK(strcmp(trace, "kkkmT") == 0 && nmouse >= 1 && toplevel[ntoplevel - 1] == kCGSToplevelEventCloseRequested);
    [w hostWindowGone];
    CHECK(strcmp(trace, "kkkmT") == 0); // once
    [w releaseHeldKeys];
    CHECK(nkeys == 3); // nothing is held any more

    // All 128 key codes held: all are released but Caps Lock, which is a state.
    w = fresh();
    for (uint32_t k = 0; k <= CGS_KEY_CODE_MAX; k++) {
        e = ev(DH_EV_KEY_DOWN, k, 'a', 'a', 0);
        [w hostEvent: &e];
    }
    nkeys = 0;
    [w releaseHeldKeys];
    CHECK(nkeys == CGS_KEY_CODE_MAX && keys[CGS_KEY_CODE_MAX - 1].key_code == CGS_KEY_CODE_MAX); // all but Caps Lock (57)

    // A window that is destroyed by the program (closed with a key down) lets go of the keys and buttons before the host.
    w = fresh();
    e = ev(DH_EV_KEY_DOWN, 13, 'w', 'w', DH_MOD_CMD);
    [w hostEvent: &e];
    e = ev(DH_EV_MOUSE_DOWN, 0, 10, 10, 0);
    [w hostEvent: &e];
    ntrace = 0;
    trace[0] = 0;
    [w invalidate];
    CHECK(strcmp(trace, "kmHoI") == 0);
    CHECK(w->_invalidated);
    ntrace = 0;
    trace[0] = 0;
    [w invalidate]; // a second time does nothing of it, and only passes on
    CHECK(strcmp(trace, "I") == 0);

    // A window made again (it was enlarged) loses its queue: the keys and buttons of the old one are released.
    w = fresh();
    e = ev(DH_EV_KEY_DOWN, 0, 'a', 'a', 0);
    [w hostEvent: &e];
    e = ev(DH_EV_MOUSE_DOWN, 0, 10, 10, 0);
    [w hostEvent: &e];
    nkeys = nmouse = 0;
    CHECK([w recreateWithWidth: 400 height: 300 maxW: 2048 maxH: 2048]);
    CHECK(hostMade == 1 && destroyed == 1 && nkeys == 1 && !keys[0].down && nmouse >= 1 && w->_ev.max_w == 2048);
    CHECK(strchr(trace, 'k') != NULL && strchr(trace, 'm') != NULL && strchr(trace, 'k') < strchr(trace, 'm'));
    nkeys = 0;
    [w releaseHeldKeys];
    CHECK(nkeys == 0);

    // Shown recreate: TITLE, FRAME, SHOW all run on the new window before destroying the old one.
    w = fresh();
    w->_hostShown = YES;
    w->_title = @"Mines";
    cgs_hwin *oldShown = w->_hwin;
    dh_window_desc fd = {20, 40, 1200, 800, 2400, 1600, 0, 200, 0, 0};
    CHECK([w recreateWithWidth: 1200 height: 800 maxW: 2400 maxH: 1600 frame: &fd]);
    CHECK(w->_hwin != oldShown && w->_hostShown && destroyed == 1 && freed == 0);
    CHECK(w->_ev.max_w == 2400 && w->_ev.max_h == 1600);
    const char *tp = strchr(trace, 'P'), *tf = strchr(trace, 'F'), *ts = strchr(trace, 'S'), *td = strchr(trace, 'D');
    CHECK(tp != NULL && tf != NULL && ts != NULL && td != NULL && tp < tf && tf < ts && ts < td);

    // Hidden recreate: FRAME runs, SHOW does not.
    w = fresh();
    w->_hostShown = NO;
    CHECK([w recreateWithWidth: 1200 height: 800 maxW: 2400 maxH: 1600 frame: &fd]);
    CHECK(strchr(trace, 'F') != NULL && strchr(trace, 'S') == NULL && !w->_hostShown && destroyed == 1 && freed == 0);

    // Failed FRAME on the new window aborts recreate and keeps the old window intact.
    w = fresh();
    w->_hostShown = YES;
    cgs_hwin *orig = w->_hwin;
    nextFrameStatus = DH_E_INVAL;
    CHECK(![w recreateWithWidth: 1200 height: 800 maxW: 2400 maxH: 1600 frame: &fd]);
    CHECK(w->_hwin == orig && w->_hostShown && destroyed == 1 && freed == 1 && strchr(trace, 'S') == NULL);

    // Loss during TITLE aborts recreate, frees the new window, and calls noteStatus: after destroy.
    w = fresh();
    w->_hostShown = YES;
    w->_title = @"Mines";
    orig = w->_hwin;
    nextTitleStatus = DH_E_DISCONNECTED;
    CHECK(![w recreateWithWidth: 1200 height: 800 maxW: 2400 maxH: 1600 frame: &fd]);
    CHECK(w->_hwin == orig && w->_hostShown && destroyed == 1 && freed == 1);
    CHECK(strchr(trace, 'F') == NULL && strchr(trace, 'S') == NULL);
    CHECK(strchr(trace, 'D') != NULL && strchr(trace, 'N') != NULL && strchr(trace, 'D') < strchr(trace, 'N'));

    // Loss during SHOW aborts recreate, frees the new window, and calls noteStatus: after destroy.
    w = fresh();
    w->_hostShown = YES;
    orig = w->_hwin;
    nextShowStatus = DH_E_PROVIDER_GONE;
    CHECK(![w recreateWithWidth: 1200 height: 800 maxW: 2400 maxH: 1600 frame: &fd]);
    CHECK(w->_hwin == orig && w->_hostShown && destroyed == 1 && freed == 1);
    CHECK(strchr(trace, 'D') != NULL && strchr(trace, 'N') != NULL && strchr(trace, 'D') < strchr(trace, 'N'));

    // Timeout during SHOW aborts recreate so the old visible window stays on screen.
    w = fresh();
    w->_hostShown = YES;
    orig = w->_hwin;
    nextShowStatus = DH_E_TIMEOUT;
    CHECK(![w recreateWithWidth: 1200 height: 800 maxW: 2400 maxH: 1600 frame: &fd]);
    CHECK(w->_hwin == orig && w->_hostShown && destroyed == 1 && freed == 1);

    // DH_E_HANDLE from SHOW on the new window marks it hidden and triggers hostWindowGone.
    w = fresh();
    w->_hostShown = YES;
    nextShowStatus = DH_E_HANDLE;
    CHECK([w recreateWithWidth: 1200 height: 800 maxW: 2400 maxH: 1600 frame: &fd]);
    CHECK(!w->_hostShown && ntoplevel == 1 && toplevel[0] == kCGSToplevelEventCloseRequested);

    // The action kinds each reach their call; a scale is remembered; a log line and an unknown kind reach none.
    w = fresh();
    cgs_action a;
    memset(&a, 0, sizeof a);
    a.kind = CGS_ACTION_MOUSE;
    [w postAction: &a];
    a.kind = CGS_ACTION_SCROLL;
    [w postAction: &a];
    a.kind = CGS_ACTION_KEY;
    [w postAction: &a];
    CHECK(strcmp(trace, "msk") == 0);
    a.kind = CGS_ACTION_CLOSE;
    [w postAction: &a];
    a.kind = CGS_ACTION_FOCUS;
    a.focused = 1;
    [w postAction: &a];
    a.focused = 0;
    [w postAction: &a];
    a.kind = CGS_ACTION_SCALE;
    a.scale_pct = 150;
    a.old_scale_pct = 200;
    [w postAction: &a];
    CHECK(ntoplevel == 4 && toplevel[0] == kCGSToplevelEventCloseRequested && toplevel[1] == kCGSToplevelEventFocusGained &&
          toplevel[2] == kCGSToplevelEventFocusLost && toplevel[3] == kCGSToplevelEventBackingScaleChanged && w->_scalePct == 150);
    a.kind = CGS_ACTION_LOG;
    a.log_type = 99;
    [w postAction: &a];
    a.kind = CGS_ACTION_NONE;
    [w postAction: &a];
    CHECK(ntoplevel == 4 && strcmp(trace, "mskTTTT") == 0);
    // The user's resizing: the size in points at the window's scale, the top left corner unmoved.
    w->_frame = CGRectMake(10, 500, 200, 100);
    a.kind = CGS_ACTION_SIZE;
    a.size_w = 450;
    a.size_h = 300;
    [w postAction: &a];
    CHECK(ntoplevel == 5 && toplevel[4] == kCGSToplevelEventFrameChanged &&
          w->_frame.origin.x == 10 && w->_frame.origin.y == 400 && w->_frame.size.width == 300 && w->_frame.size.height == 200);
    CHECK(w->_ev.frame.x == 10 && w->_ev.frame.y == 400 && w->_ev.frame.w == 300 && w->_ev.frame.h == 200);
    // The user's moving: the size stays, y counts from the top of the main display.
    w->_ev.main_max_y = 1000;
    a.kind = CGS_ACTION_MOVE;
    a.move_x = 40;
    a.move_y = 150;
    [w postAction: &a];
    CHECK(w->_frame.origin.x == 40 && w->_frame.origin.y == 650 && w->_frame.size.width == 300 && w->_frame.size.height == 200);
    CHECK(w->_ev.frame.x == 40 && w->_ev.frame.y == 650);
    CHECK(ncarbon == 0 && resizedCount == 0); // AppKit toplevel window does not post Carbon window events

    // Carbon/HIToolbox window (_carbonWindow = YES): forwards close, focus, size (with resizeContentsTo:), move, and loss.
    w = fresh();
    w->_carbonWindow = YES;
    w->_scalePct = 100;
    w->_ev.main_max_y = 1000;
    w->_frame = CGRectMake(10, 500, 200, 100);
    memset(&a, 0, sizeof a);
    a.kind = CGS_ACTION_CLOSE;
    [w postAction: &a];
    a.kind = CGS_ACTION_FOCUS;
    a.focused = 1;
    [w postAction: &a];
    a.focused = 0;
    [w postAction: &a];
    a.kind = CGS_ACTION_SIZE;
    a.size_w = 320;
    a.size_h = 240;
    [w postAction: &a];
    a.kind = CGS_ACTION_MOVE;
    a.move_x = 40;
    a.move_y = 150;
    [w postAction: &a];
    [w hostWindowGone];
    CHECK(ncarbon == 6 && resizedCount == 1);
    CHECK(carbonKinds[0] == kCGSWindowEventCloseRequested && rectIsNull(carbonRects[0]));
    CHECK(carbonKinds[1] == kCGSWindowEventActivated && rectIsNull(carbonRects[1]));
    CHECK(carbonKinds[2] == kCGSWindowEventDeactivated && rectIsNull(carbonRects[2]));
    CHECK(carbonKinds[3] == kCGSWindowEventBounds && carbonRects[3].size.width == 320 && carbonRects[3].size.height == 240);
    CHECK(carbonKinds[4] == kCGSWindowEventBounds && carbonRects[4].origin.x == 40 && carbonRects[4].origin.y == 150 &&
          carbonRects[4].size.width == 320 && carbonRects[4].size.height == 240);
    CHECK(carbonKinds[5] == kCGSWindowEventCloseRequested && rectIsNull(carbonRects[5]));
    return bad;
}
