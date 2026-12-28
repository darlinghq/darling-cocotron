// Copyright (C) 2026 Darling contributors
// Host test of CoreGraphics/CGSInputState.h, fed by hand and without a display: what is known and for how long.
// usage: cc -pthread -o cg-input-state tests/cg-input-state.c && ./cg-input-state
#include "../CoreGraphics/CGSInputState.h"

#include <stdio.h>

static int failures;
#define CHECK(what) do { if (!(what)) { printf("FAIL line %d: %s\n", __LINE__, #what); failures++; } } while (0)

static const uint64_t start = 1000000000, age = CGS_INPUT_STATE_MAX_AGE;
static CGSInputState state;

static void *feed(void *unused) {
    CGSInputStateFeedPointer(&state, 5, 6);
    return NULL;
}

static void *forget(void *unused) {
    CGSInputStateForget(&state, CGSInputAll);
    return NULL;
}

// Another thread does something between a question and its reply; this would hang if the question held the lock.
static void meanwhile(void *(*what)(void *)) {
    pthread_t thread;
    pthread_create(&thread, NULL, what, NULL);
    pthread_join(thread, NULL);
}

static void testReplies(void) {
    double x, y;
    uint32_t buttons = 9;
    uint8_t keys[32] = { 0 }, down[32] = { 2 };
    uint64_t modifiers = 0;
    CGSInputStateInit(&state);
    CHECK(!CGSInputStateReadPosition(&state, start, &x, &y) && x == 0 && y == 0);
    CHECK(!CGSInputStateReadButtons(&state, start, &buttons) && buttons == 0);
    CHECK(!CGSInputStateReadKeys(&state, start, keys));
    CHECK(!CGSInputStateReadModifiers(&state, start, &modifiers));

    uint64_t generation = CGSInputStateGeneration(&state);
    CGSInputStateStorePointer(&state, generation, start, 1, 2, 4);
    CGSInputStateStoreKeys(&state, generation, start, down);
    CGSInputStateStoreModifiers(&state, generation, start, 7);
    CHECK(CGSInputStateReadPosition(&state, start + age - 1, &x, &y) && x == 1 && y == 2);
    CHECK(CGSInputStateReadButtons(&state, start + age - 1, &buttons) && buttons == 4);
    CHECK(CGSInputStateReadKeys(&state, start + age - 1, keys) && keys[0] == 2);
    CHECK(CGSInputStateReadModifiers(&state, start + age - 1, &modifiers) && modifiers == 7);
    // A millisecond old: not valid, with the last value.
    x = y = buttons = modifiers = keys[0] = 0;
    CHECK(!CGSInputStateReadPosition(&state, start + age, &x, &y) && x == 1 && y == 2);
    CHECK(!CGSInputStateReadButtons(&state, start + age, &buttons) && buttons == 4);
    CHECK(!CGSInputStateReadKeys(&state, start + age, keys) && keys[0] == 2);
    CHECK(!CGSInputStateReadModifiers(&state, start + age, &modifiers) && modifiers == 7);
    // So does a forgotten one, which a source that cannot ask goes on with.
    CGSInputStateForget(&state, CGSInputAll);
    x = y = buttons = modifiers = keys[0] = 0;
    CHECK(!CGSInputStateReadPosition(&state, start, &x, &y) && x == 1 && y == 2);
    CHECK(!CGSInputStateReadButtons(&state, start, &buttons) && buttons == 4);
    CHECK(!CGSInputStateReadKeys(&state, start, keys) && keys[0] == 2);
    CHECK(!CGSInputStateReadModifiers(&state, start, &modifiers) && modifiers == 7);
}

static void testForget(void) {
    double x, y;
    uint32_t buttons;
    uint8_t keys[32] = { 0 };
    uint64_t modifiers;
    for (unsigned what = 1; what < CGSInputAll; what <<= 1) {
        CGSInputStateInit(&state);
        CGSInputStateStorePointer(&state, 0, start, 1, 2, 4);
        CGSInputStateStoreKeys(&state, 0, start, keys);
        CGSInputStateStoreModifiers(&state, 0, start, 7);
        CGSInputStateForget(&state, what);
        CHECK(CGSInputStateReadPosition(&state, start, &x, &y) == (what != CGSInputPointer));
        CHECK(CGSInputStateReadButtons(&state, start, &buttons) == (what != CGSInputPointer));
        CHECK(CGSInputStateReadKeys(&state, start, keys) == (what != CGSInputKeys));
        CHECK(CGSInputStateReadModifiers(&state, start, &modifiers) == (what != CGSInputModifiers));
    }
}

static void testStream(void) {
    double x, y;
    uint32_t buttons = 9;
    CGSInputStateInit(&state);
    CGSInputStateStorePointer(&state, 0, start, 1, 2, 4);
    CGSInputStateFeedPointer(&state, 3, 4);
    // The position of an event holds until it is forgotten; the buttons are the reply's.
    CHECK(CGSInputStateReadPosition(&state, start + 100 * age, &x, &y) && x == 3 && y == 4);
    CHECK(CGSInputStateReadButtons(&state, start, &buttons) && buttons == 4);
    CHECK(!CGSInputStateReadButtons(&state, start + age, &buttons));
    // A reply does not take the place of what the events say.
    CGSInputStateStorePointer(&state, CGSInputStateGeneration(&state), start, 8, 9, 1);
    CHECK(CGSInputStateReadPosition(&state, start + age, &x, &y) && x == 3 && y == 4);
    CHECK(CGSInputStateReadButtons(&state, start, &buttons) && buttons == 1);
    CGSInputStateForget(&state, CGSInputPointer);
    CHECK(!CGSInputStateReadPosition(&state, start, &x, &y) && x == 3 && y == 4);
    CHECK(!CGSInputStateReadButtons(&state, start, &buttons));
}

static void testLateReply(void) {
    double x, y;
    uint32_t buttons;
    uint8_t keys[32] = { 0 };
    uint64_t modifiers;
    CGSInputStateInit(&state);
    uint64_t generation = CGSInputStateGeneration(&state);
    meanwhile(feed);
    CGSInputStateStorePointer(&state, generation, start, 1, 2, 4);
    CHECK(!CGSInputStateReadButtons(&state, start, &buttons));
    CHECK(CGSInputStateReadPosition(&state, start, &x, &y) && x == 5 && y == 6);
    generation = CGSInputStateGeneration(&state);
    meanwhile(forget);
    CGSInputStateStorePointer(&state, generation, start, 1, 2, 4);
    CGSInputStateStoreKeys(&state, generation, start, keys);
    CGSInputStateStoreModifiers(&state, generation, start, 7);
    CHECK(!CGSInputStateReadPosition(&state, start, &x, &y));
    CHECK(!CGSInputStateReadKeys(&state, start, keys));
    CHECK(!CGSInputStateReadModifiers(&state, start, &modifiers));
}

int main(void) {
    testReplies();
    testForget();
    testStream();
    testLateReply();
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
