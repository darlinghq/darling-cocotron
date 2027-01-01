/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// SPDX-License-Identifier: GPL-3.0-only

// What the connection posts for the scroll and key actions of the decoder: -postScrollAction:forWindow: and
// -postKeyAction:forWindow: of CGSConnectionMacOS.m (post.inc, cut out by run.sh) compiled against stand-ins for the
// CGEvent calls, which record every event that is posted: its type, key code, flags, characters, unmodified character,
// repeat, window, time, place and deltas.

#import <Foundation/Foundation.h>
#include <stdint.h>
#include <string.h>
#include "CGSMacOSEvent.h"
#pragma clang diagnostic ignored "-Wunused-function" // a mutant may leave a stand-in unused

typedef uint16_t UniChar;
typedef uint16_t CGKeyCode;
typedef uint64_t CGEventFlags;
enum { kCGEventKeyDown = 10, kCGEventKeyUp = 11, kCGEventFlagsChanged = 12 };
enum { kCGEventFlagMaskNumericPad = 0x200000, kCGEventFlagMaskSecondaryFn = 0x800000 };
enum { kCGScrollEventUnitLine = 1 };
enum { kCGKeyboardEventAutorepeat = 1, kCGSKeyboardEventUnmodifiedUnicode, kCGSKeyboardEventUnmodifiedLength,
       kCGSKeyboardEventUnmodifiedKeyCode, kCGSTouchWindowNumber, kFieldCount };

typedef struct Rec {
    int type;
    int key_code, down;
    int64_t flags;
    int64_t field[kFieldCount];
    UniChar chars[4];
    unsigned nchars;
    int set_string, no_chars;
    uint64_t time;
    CGPoint loc;
    int64_t dy, dx; // the scroll amounts as the event was made
    int scroll;
} Rec;
typedef Rec *CGEventRef;

static Rec posted[8];
static unsigned nposted;
static uint64_t created_flags; // what CGEventCreateKeyboardEvent puts in the flags of the event it makes
static unsigned synced;
static uint8_t synced_bitmap[32];
static int freed;
static unsigned seq, post_at[8], sync_at; // the order of the calls

static CGEventRef CGEventCreateScrollWheelEvent2(void *source, int unit, uint32_t n, int32_t dy, int32_t dx, int32_t z) {
    Rec *r = calloc(1, sizeof *r);
    r->scroll = 1;
    r->type = 22;
    r->dy = dy;
    r->dx = dx;
    return r;
}
static CGEventRef CGEventCreateKeyboardEvent(void *source, CGKeyCode code, bool down) {
    Rec *r = calloc(1, sizeof *r);
    r->key_code = code;
    r->down = down;
    r->type = (code >= 54 && code <= 63) ? kCGEventFlagsChanged : down ? kCGEventKeyDown : kCGEventKeyUp;
    r->flags = (int64_t) created_flags;
    return r;
}
static void CGEventSetLocation(CGEventRef e, CGPoint p) { e->loc = p; }
static void CGEventSetFlags(CGEventRef e, CGEventFlags f) { e->flags = (int64_t) f; }
static CGEventFlags CGEventGetFlags(CGEventRef e) { return (CGEventFlags) e->flags; }
static void CGEventSetIntegerValueField(CGEventRef e, int f, int64_t v) { e->field[f] = v; }
static void CGEventSetTimestamp(CGEventRef e, uint64_t t) { e->time = t; }
static void CGEventSetType(CGEventRef e, int t) { e->type = t; }
static void CGEventKeyboardSetUnicodeString(CGEventRef e, unsigned n, const UniChar *s) {
    e->set_string = 1;
    e->nchars = n;
    memcpy(e->chars, s, n * sizeof *s);
}
static void _CGEventKeyboardSetNoCharacters(CGEventRef e) { e->no_chars = 1; }
static void _CGSEventStreamPost(CGEventRef e) {
    // The event is copied: the poster sets the type of the same event again for the key up of a TEXT.
    post_at[nposted] = ++seq;
    posted[nposted++] = *e;
}
static void _CGSEventStreamSyncKeys(const uint8_t bitmap[32]) {
    synced++;
    sync_at = ++seq;
    memcpy(synced_bitmap, bitmap, 32);
}
static void release_event(CGEventRef e) { free(e); freed++; }
#define CFRelease(e) release_event((CGEventRef) (e))

@interface CGSWindowMacOS : NSObject {
@public
    uint32_t id;
}
- (uint32_t) windowId;
@end
@implementation CGSWindowMacOS
- (uint32_t) windowId { return id; }
@end

@interface CGSConnectionMacOS : NSObject {
@public
    void *_eventSource;
    BOOL _hasMouseLocation;
    CGPoint _mouseLocation;
    uint64_t _modifierFlagsValue;
    unsigned accumulated;
    double adx, ady;
}
- (void) postScrollAction: (const cgs_action *) action forWindow: (CGSWindowMacOS *) window;
- (void) postKeyAction: (const cgs_action *) action forWindow: (CGSWindowMacOS *) window;
@end
@implementation CGSConnectionMacOS
- (void) accumulateMouseDeltaX: (double) dx y: (double) dy {
    accumulated++;
    adx += dx;
    ady += dy;
}
#include "post.inc"
@end

static int bad;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "%s:%d: check failed: %s\n", __FILE__, __LINE__, #c); bad = 1; } } while (0)

static void reset(void) {
    memset(posted, 0, sizeof posted);
    nposted = 0;
    created_flags = 0;
    synced = 0;
    freed = 0;
    seq = sync_at = 0;
}

static cgs_action key_action(uint32_t code, int down) {
    cgs_action a;
    memset(&a, 0, sizeof a);
    a.kind = CGS_ACTION_KEY;
    a.key_code = code;
    a.down = down;
    a.cg_type = down ? CGS_CGEVENT_KEY_DOWN : CGS_CGEVENT_KEY_UP;
    return a;
}

int main(void) {
    CGSConnectionMacOS *c = [CGSConnectionMacOS new];
    CGSWindowMacOS *w = [CGSWindowMacOS new];
    w->id = 77;
    cgs_action a;

    // A scroll: dy is the vertical amount (the first axis), dx the horizontal one, and the window, place, flags, time.
    memset(&a, 0, sizeof a);
    a.kind = CGS_ACTION_SCROLL;
    a.scroll_dx = 3;
    a.scroll_dy = -5;
    a.x = 40;
    a.y = 90;
    a.flags = 0x20000;
    a.time_ns = 123456789;
    reset();
    [c postScrollAction: &a forWindow: w];
    CHECK(nposted == 1 && posted[0].scroll && posted[0].dy == -5 && posted[0].dx == 3);
    CHECK(posted[0].loc.x == 40 && posted[0].loc.y == 90 && posted[0].flags == 0x20000 && posted[0].time == 123456789);
    CHECK(posted[0].field[kCGSTouchWindowNumber] == 77);
    CHECK(c->_hasMouseLocation && c->_mouseLocation.x == 40 && c->_mouseLocation.y == 90 && c->_modifierFlagsValue == 0x20000);
    CHECK(c->accumulated == 0 && freed == 1); // no pointer was known: no movement
    a.x = 43;
    a.y = 100;
    a.time_ns = 0;
    a.scroll_dx = 0;
    a.scroll_dy = 1;
    reset();
    [c postScrollAction: &a forWindow: w];
    CHECK(posted[0].dy == 1 && posted[0].dx == 0 && posted[0].time == 0);
    CHECK(c->accumulated == 1 && c->adx == 3 && c->ady == 10); // the move the wheel made is in the deltas

    // A key with characters: the characters, the one without modifiers, repeat, the time, the window.
    a = key_action(0, 1);
    a.flags = 0x20102;
    a.chars[0] = 'A';
    a.chars_len = 1;
    a.unmod[0] = 'a';
    a.unmod_len = 1;
    a.repeat = 1;
    a.time_ns = 5000;
    reset();
    [c postKeyAction: &a forWindow: w];
    CHECK(nposted == 1 && posted[0].type == kCGEventKeyDown && posted[0].key_code == 0 && posted[0].down);
    CHECK(posted[0].flags == 0x20102 && posted[0].set_string && posted[0].nchars == 1 && posted[0].chars[0] == 'A');
    CHECK(!posted[0].no_chars);
    CHECK(posted[0].field[kCGKeyboardEventAutorepeat] == 1 && posted[0].time == 5000);
    CHECK(posted[0].field[kCGSKeyboardEventUnmodifiedUnicode] == 'a' && posted[0].field[kCGSKeyboardEventUnmodifiedLength] == 1 &&
          posted[0].field[kCGSKeyboardEventUnmodifiedKeyCode] == 0);
    CHECK(posted[0].field[kCGSTouchWindowNumber] == 77 && c->_modifierFlagsValue == 0x20102 && !synced && freed == 1);

    // Two units, and the code the unmodified character belongs to.
    a = key_action(12, 1);
    a.chars[0] = 0xD83D;
    a.chars[1] = 0xDE00;
    a.chars_len = 2;
    a.unmod[0] = 0xD83D;
    a.unmod[1] = 0xDE00;
    a.unmod_len = 2;
    reset();
    [c postKeyAction: &a forWindow: w];
    CHECK(posted[0].nchars == 2 && posted[0].chars[1] == 0xDE00);
    CHECK(posted[0].field[kCGSKeyboardEventUnmodifiedUnicode] == (0xDE00ll << 16 | 0xD83D) &&
          posted[0].field[kCGSKeyboardEventUnmodifiedLength] == 2 && posted[0].field[kCGSKeyboardEventUnmodifiedKeyCode] == 12);

    // No characters of the host: a dead key gets none (not the ones of the key code); an arrow keeps the derived ones.
    a = key_action(14, 1);
    a.no_chars = 1;
    reset();
    [c postKeyAction: &a forWindow: w];
    CHECK(posted[0].no_chars && !posted[0].set_string && posted[0].field[kCGSKeyboardEventUnmodifiedLength] == 0);
    a = key_action(123, 1);
    reset();
    [c postKeyAction: &a forWindow: w];
    CHECK(!posted[0].no_chars && !posted[0].set_string);
    // A character wins over no_chars being set.
    a = key_action(0, 1);
    a.no_chars = 1;
    a.chars[0] = 'q';
    a.chars_len = 1;
    reset();
    [c postKeyAction: &a forWindow: w];
    CHECK(posted[0].set_string && !posted[0].no_chars);

    // The key up: type, and the characters of its down.
    a = key_action(0, 0);
    a.chars[0] = 'A';
    a.chars_len = 1;
    a.unmod[0] = 'a';
    a.unmod_len = 1;
    reset();
    [c postKeyAction: &a forWindow: w];
    CHECK(posted[0].type == kCGEventKeyUp && !posted[0].down && posted[0].nchars == 1 && posted[0].field[kCGSKeyboardEventUnmodifiedUnicode] == 'a');
    CHECK(posted[0].field[kCGKeyboardEventAutorepeat] == 0);

    // The flags of the numeric pad and fn that the key carries are kept on a key event, and never put on a modifier event.
    a = key_action(82, 1);
    a.flags = 0x20000;
    reset();
    created_flags = kCGEventFlagMaskNumericPad;
    [c postKeyAction: &a forWindow: w];
    CHECK(posted[0].flags == (0x20000 | kCGEventFlagMaskNumericPad));
    a = key_action(123, 1);
    a.flags = 0;
    reset();
    created_flags = kCGEventFlagMaskNumericPad | kCGEventFlagMaskSecondaryFn;
    [c postKeyAction: &a forWindow: w];
    CHECK(posted[0].flags == (kCGEventFlagMaskNumericPad | kCGEventFlagMaskSecondaryFn));
    a = key_action(56, 1);
    a.cg_type = CGS_CGEVENT_FLAGS_CHANGED;
    a.flags = 0x20002;
    a.chars[0] = 'x';
    a.chars_len = 1;
    a.unmod[0] = 'x';
    a.unmod_len = 1;
    a.repeat = 1;
    reset();
    created_flags = kCGEventFlagMaskNumericPad | kCGEventFlagMaskSecondaryFn;
    [c postKeyAction: &a forWindow: w];
    CHECK(posted[0].type == kCGEventFlagsChanged && posted[0].flags == 0x20002); // flags only
    CHECK(!posted[0].set_string && !posted[0].no_chars && posted[0].field[kCGSKeyboardEventUnmodifiedLength] == 0 &&
          posted[0].field[kCGKeyboardEventAutorepeat] == 0);
    CHECK(posted[0].field[kCGSTouchWindowNumber] == 77);

    // A modifier event synchronises the key state with the keys held: the bitmap, bit n of byte n/8.
    a.sync_keys = 1;
    a.held[0] = 1u << 3;
    a.held[1] = (1u << (56 - 32)) | (1u << (60 - 32));
    a.held[3] = 1u << (127 - 96);
    reset();
    [c postKeyAction: &a forWindow: w];
    CHECK(synced == 1 && synced_bitmap[0] == 8 && synced_bitmap[7] == 0x11 && synced_bitmap[15] == 0x80 && synced_bitmap[1] == 0);
    CHECK(nposted == 1);
    CHECK(post_at[0] == 1 && sync_at == 2); // the event first: the synchronisation is of the state it made

    // A TEXT is a key down and then a key up of the code that no key has, with the characters, and once each.
    a = key_action(CGS_KEY_CODE_TEXT, 1);
    a.text_only = 1;
    a.chars[0] = 'z';
    a.chars_len = 1;
    a.repeat = 1;
    a.time_ns = 99;
    reset();
    [c postKeyAction: &a forWindow: w];
    CHECK(nposted == 2 && posted[0].type == kCGEventKeyDown && posted[0].field[kCGKeyboardEventAutorepeat] == 1);
    CHECK(posted[1].type == kCGEventKeyUp && posted[1].field[kCGKeyboardEventAutorepeat] == 0 && posted[1].nchars == 1 &&
          posted[1].chars[0] == 'z' && posted[1].time == 99 && posted[1].field[kCGSTouchWindowNumber] == 77);
    CHECK(posted[0].key_code == CGS_KEY_CODE_TEXT && posted[1].key_code == CGS_KEY_CODE_TEXT && freed == 1);
    a.text_only = 0;
    reset();
    [c postKeyAction: &a forWindow: w];
    CHECK(nposted == 1);
    return bad;
}
