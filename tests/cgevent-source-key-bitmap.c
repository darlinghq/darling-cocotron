// Copyright (C) 2026 Lubos Dolezel
//
// The state of all the keys in one question (_CGEventSourceGetKeyBitmap, the private call Carbon's GetKeys() is built
// on) tells what CGEventSourceKeyState() tells for every key code from 0 to 255: bit n of the 256 bit map, from the
// lowest bit of the first byte, is set while the key n is down. The keys here are the keys of posted events, which the
// state tables follow, so the test needs no keyboard and no window system; the bits of the hardware keyboard are
// compared with the per-key answers by tests/carbon_getkeys.sh (darling) and cgevent-source-key-state-no-runloop.
//
// Behaviour of the combined and the private state, the order of the bits (the same on little and big endian hosts),
// the keys of the high key codes (the last 16 bytes of the map) and the keys that go up again.
#include <ApplicationServices/ApplicationServices.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern void _CGEventSourceGetKeyBitmap(CGEventSourceStateID stateID, uint8_t bitmap[32]);

static int g_failed;

#define CHECK(cond, ...) do { if (!(cond)) { g_failed++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static void post(CGEventSourceRef source, CGKeyCode key, bool down)
{
    CGEventRef event = CGEventCreateKeyboardEvent(source, key, down);

    CGEventPost(kCGSessionEventTap, event);
    CFRelease(event);
}

static int bit(const uint8_t* map, int key)
{
    return (map[key >> 3] >> (key & 7)) & 1;
}

// How many of the 256 key codes the map and the single questions disagree about
static int mismatches(CGEventSourceStateID state)
{
    uint8_t map[32];
    int count = 0;

    _CGEventSourceGetKeyBitmap(state, map);
    for (int key = 0; key < 256; key++)
    {
        if (bit(map, key) != (CGEventSourceKeyState(state, (CGKeyCode) key) ? 1 : 0))
            count++;
    }
    return count;
}

static void test_posted_keys(void)
{
    const CGKeyCode keys[] = { 0, 7, 8, 55, 59, 63, 64, 127, 128, 200, 255 };
    uint8_t map[32];

    for (unsigned i = 0; i < sizeof keys / sizeof keys[0]; i++)
        post(NULL, keys[i], true);

    _CGEventSourceGetKeyBitmap(kCGEventSourceStateCombinedSessionState, map);
    for (int key = 0; key < 256; key++)
    {
        int want = 0;

        for (unsigned i = 0; i < sizeof keys / sizeof keys[0]; i++)
            want |= keys[i] == key;
        CHECK(bit(map, key) == want, "key %d: bit %d, want %d", key, bit(map, key), want);
    }
    // the layout, byte by byte: the key 0 is the lowest bit of the first byte, 7 and 8 straddle two bytes
    CHECK(map[0] == 0x81, "byte 0 is 0x%02x", map[0]);
    CHECK(map[1] == 0x01, "byte 1 is 0x%02x", map[1]);
    CHECK(map[6] == 0x80, "byte 6 is 0x%02x", map[6]);
    CHECK(map[7] == 0x88, "byte 7 is 0x%02x", map[7]);
    CHECK(map[8] == 0x01, "byte 8 is 0x%02x", map[8]);
    CHECK(map[15] == 0x80, "byte 15 is 0x%02x", map[15]);
    CHECK(map[16] == 0x01, "byte 16 is 0x%02x", map[16]);
    CHECK(map[25] == 0x01, "byte 25 is 0x%02x", map[25]);
    CHECK(map[31] == 0x80, "byte 31 is 0x%02x", map[31]);
    CHECK(mismatches(kCGEventSourceStateCombinedSessionState) == 0, "the map and the questions agree");

    // the keys that go up are not in the map
    for (unsigned i = 0; i < sizeof keys / sizeof keys[0]; i += 2)
        post(NULL, keys[i], false);
    _CGEventSourceGetKeyBitmap(kCGEventSourceStateCombinedSessionState, map);
    CHECK(bit(map, 0) == 0 && bit(map, 8) == 0 && bit(map, 59) == 0, "released keys are up");
    CHECK(bit(map, 7) == 1 && bit(map, 55) == 1 && bit(map, 200) == 1, "other keys stay down");
    CHECK(mismatches(kCGEventSourceStateCombinedSessionState) == 0, "the map and the questions agree after releases");

    for (unsigned i = 0; i < sizeof keys / sizeof keys[0]; i++)
        post(NULL, keys[i], false);
    _CGEventSourceGetKeyBitmap(kCGEventSourceStateCombinedSessionState, map);
    for (int i = 0; i < 32; i++)
        CHECK(map[i] == 0, "byte %d is 0x%02x with every key up", i, map[i]);
}

static void test_private_state(void)
{
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
    CGEventSourceStateID state = CGEventSourceGetSourceStateID(source);
    uint8_t map[32];

    // A key down made by a private source is in its own state, and in the map of that state
    post(source, 40, true);
    _CGEventSourceGetKeyBitmap(state, map);
    CHECK(bit(map, 40) == 1, "the key is down in the private state");
    CHECK(mismatches(state) == 0, "the map and the questions agree in the private state");
    post(source, 40, false);
    _CGEventSourceGetKeyBitmap(state, map);
    CHECK(bit(map, 40) == 0, "the key is up in the private state");
    CFRelease(source);
}

int main(void)
{
    test_posted_keys();
    test_private_state();
    if (g_failed)
        printf("FAILED %d checks\n", g_failed);
    else
        printf("PASS cgevent_source_key_bitmap\n");
    return g_failed != 0;
}
