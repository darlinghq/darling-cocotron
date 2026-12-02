// Copyright (C) 2026 Lubos Dolezel
//
// Polling the keyboard and the pointer buttons: the way applications read the keyboard (Carbon GetKeys() asks for
// all 128 key codes, one CGEventSourceKeyState query each, and games repeat that many times per frame) must not
// cost a round trip to the window system per query. 300 maps of 128 keys and 20000 button queries have to finish in
// well under the time of that many round trips; with a keyboard that has no key down every query answers "up".
//
// Needs a window system session (DISPLAY on X11); without one in Darling it prints SKIP.
#include <ApplicationServices/ApplicationServices.h>
#include <Carbon/Carbon.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>

static int g_failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } } while (0)

static double now(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec + t.tv_nsec / 1e9;
}

int main(void)
{
	setbuf(stdout, NULL);
	// Darling needs the display of a window system; macOS has its own session
	if (access("/Volumes/SystemRoot", F_OK) == 0 && !getenv("DISPLAY") && !getenv("WAYLAND_DISPLAY"))
	{
		printf("SKIP no window system session\n");
		return 0;
	}

	// the first query makes the connection to the window system
	CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, 0);

	int down = 0;
	double start = now();
	for (int round = 0; round < 300; round++)
	{
		for (int key = 0; key < 128; key++)
			if (CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, (CGKeyCode) key))
				down++;
	}
	double keysTime = now() - start;
	CHECK(down == 0);
	CHECK(keysTime < 0.2);

	int buttons = 0;
	start = now();
	for (int i = 0; i < 20000; i++)
		if (CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft))
			buttons++;
	double buttonsTime = now() - start;
	CHECK(buttons == 0);
	CHECK(buttonsTime < 0.12);

	// GetKeys fills the same map: no key is down
	KeyMap map;
	GetKeys(map);
	CHECK(map[0] == 0 && map[1] == 0 && map[2] == 0 && map[3] == 0);

	if (g_failures)
		printf("FAILED %d checks (keys %.3f s, buttons %.3f s)\n", g_failures, keysTime, buttonsTime);
	else
		printf("PASS cgevent_source_key_state_polling (keys %.3f s, buttons %.3f s)\n", keysTime, buttonsTime);
	return g_failures != 0;
}
