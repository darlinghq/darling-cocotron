// CFLAGS: -framework Foundation -framework CoreGraphics -framework IOKit
// Copyright (C) 2026 Lubos Dolezel
//
// The keys the window system's input holds down on the built-in keyboard (CGSVirtualHID.m): the state has
// a bit for every usage a key can have, the modifier keys (usages 0xe0 .. 0xe7) among them, and the keys
// that are held when the window loses the keyboard focus, the modifier keys too, are released.
//
// The implementation is included, with the connection to the device replaced by one that records the
// frames posted to it, so that this tests this checkout rather than an installed CoreGraphics, and does
// not need the built-in devices. A bit past the end of the state is memory of the next variable of the
// file: it is compared before and after every usage is set and cleared.
#import <CoreGraphics/CoreGraphics.h>
#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <string.h>

typedef struct {
	uint32_t usagePage;
	uint32_t usage;
	int32_t value;
} RecordedValue;

static int g_failures;
#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } } while (0)

static RecordedValue g_frames[512];
static size_t g_frameCount;

static kern_return_t recordFrame(mach_port_t connection, uint32_t selector, const void* input, size_t inputSize, void* output, size_t* outputSize);

#define IOConnectCallStructMethod recordFrame
#define _CGSVirtualHIDPost VirtualHIDPostUnderTest
#define _CGSVirtualHIDReleaseAll VirtualHIDReleaseAllUnderTest
#include "../CoreGraphics/CGSVirtualHID.m"

static kern_return_t recordFrame(mach_port_t connection, uint32_t selector, const void* input, size_t inputSize, void* output, size_t* outputSize)
{
	size_t count = inputSize / sizeof(FeedValue);

	// The device takes at most this many values in a call
	EXPECT(count <= kFeedMaxValues);

	for (size_t i = 0; i < count && g_frameCount < sizeof(g_frames) / sizeof(g_frames[0]); i++) {
		const FeedValue* value = &((const FeedValue*) input)[i];

		g_frames[g_frameCount++] = (RecordedValue) { value->usagePage, value->usage, value->value };
	}
	return KERN_SUCCESS;
}

static void keyEvent(CGEventType type, int64_t keyCode, CGEventFlags flags)
{
	Input input;

	memset(&input, 0, sizeof(input));
	input.type = type;
	input.keyCode = keyCode;
	input.flags = flags;
	handle(&input);
}

static BOOL stateIsClear(void)
{
	for (size_t i = 0; i < sizeof(g_keysDown); i++)
		if (g_keysDown[i] != 0)
			return NO;
	return YES;
}

int main(void)
{
	setbuf(stdout, NULL);
	// A connection that is there: nothing looks for the devices
	g_keyboard = 1;
	g_pointer = 2;

	// Every usage of a uint8_t has a bit, and setting one touches nothing but its bit
	EXPECT(sizeof(g_keysDown) * 8 > UINT8_MAX);
	{
		uint8_t before[64], after[64];
		const uint8_t* beyond = g_keysDown + sizeof(g_keysDown);

		memcpy(before, beyond, sizeof(before));
		for (int usage = 0; usage <= UINT8_MAX; usage++)
			setKeyDown((uint8_t) usage, YES);
		memcpy(after, beyond, sizeof(after));
		EXPECT(memcmp(before, after, sizeof(before)) == 0);
		for (int usage = 0; usage <= UINT8_MAX; usage++)
			EXPECT(isKeyDown((uint8_t) usage));
		for (int usage = 0; usage <= UINT8_MAX; usage++)
			setKeyDown((uint8_t) usage, NO);
		memcpy(after, beyond, sizeof(after));
		EXPECT(memcmp(before, after, sizeof(before)) == 0);
		EXPECT(stateIsClear());
	}

	// Each modifier key goes down and up as the window system reports it: Left Control, Left Shift, Left Alt,
	// Left Command, Right Control, Right Shift, Right Alt, Right Command, and the Caps Lock
	static const struct { int64_t keyCode; uint32_t usage; CGEventFlags flag; } modifiers[] = {
		{ 0x3b, 0xe0, kCGEventFlagMaskControl }, { 0x38, 0xe1, kCGEventFlagMaskShift },
		{ 0x3a, 0xe2, kCGEventFlagMaskAlternate }, { 0x37, 0xe3, kCGEventFlagMaskCommand },
		{ 0x3e, 0xe4, kCGEventFlagMaskControl }, { 0x3c, 0xe5, kCGEventFlagMaskShift },
		{ 0x3d, 0xe6, kCGEventFlagMaskAlternate }, { 0x36, 0xe7, kCGEventFlagMaskCommand },
		{ 0x39, 0x39, kCGEventFlagMaskAlphaShift },
	};
	for (size_t i = 0; i < sizeof(modifiers) / sizeof(modifiers[0]); i++) {
		g_frameCount = 0;
		keyEvent(kCGEventFlagsChanged, modifiers[i].keyCode, modifiers[i].flag);
		EXPECT(isKeyDown((uint8_t) modifiers[i].usage));
		EXPECT(g_frameCount == 1 && g_frames[0].usagePage == 0x07 && g_frames[0].usage == modifiers[i].usage && g_frames[0].value == 1);
		keyEvent(kCGEventFlagsChanged, modifiers[i].keyCode, 0);
		EXPECT(!isKeyDown((uint8_t) modifiers[i].usage));
		EXPECT(g_frameCount == 2 && g_frames[1].usage == modifiers[i].usage && g_frames[1].value == 0);
		EXPECT(stateIsClear());
	}

	// With the other key of a pair down, the flag stays on when one of them is let go
	g_frameCount = 0;
	keyEvent(kCGEventFlagsChanged, 0x38, kCGEventFlagMaskShift);
	keyEvent(kCGEventFlagsChanged, 0x3c, kCGEventFlagMaskShift);
	keyEvent(kCGEventFlagsChanged, 0x38, kCGEventFlagMaskShift);
	EXPECT(!isKeyDown(0xe1) && isKeyDown(0xe5));
	EXPECT(g_frameCount == 3 && g_frames[2].usage == 0xe1 && g_frames[2].value == 0);
	keyEvent(kCGEventFlagsChanged, 0x3c, 0);
	EXPECT(stateIsClear());

	// Nothing is held: nothing is released
	g_frameCount = 0;
	releaseAll();
	EXPECT(g_frameCount == 0);

	// Keys and modifier keys that are held when the window loses the keyboard focus are all released, once
	g_frameCount = 0;
	keyEvent(kCGEventKeyDown, 0x00, 0);
	keyEvent(kCGEventFlagsChanged, 0x37, kCGEventFlagMaskCommand);
	keyEvent(kCGEventFlagsChanged, 0x3c, kCGEventFlagMaskShift);
	keyEvent(kCGEventKeyDown, 0x7b, 0);
	EXPECT(g_frameCount == 4);
	g_frameCount = 0;
	releaseAll();
	EXPECT(stateIsClear());
	EXPECT(g_frameCount == 4);
	{
		static const uint32_t released[4] = { 0x04, 0x50, 0xe3, 0xe5 };

		for (size_t i = 0; i < g_frameCount && i < 4; i++)
			EXPECT(g_frames[i].usagePage == 0x07 && g_frames[i].usage == released[i] && g_frames[i].value == 0);
	}
	g_frameCount = 0;
	releaseAll();
	EXPECT(g_frameCount == 0);

	// More keys than one frame takes are released in several frames, each of them once
	g_frameCount = 0;
	for (int usage = 1; usage <= 200; usage++)
		setKeyDown((uint8_t) usage, YES);
	releaseAll();
	EXPECT(stateIsClear());
	EXPECT(g_frameCount == 200);

	if (g_failures)
		printf("FAILED %d checks\n", g_failures);
	else
		printf("PASS coregraphics_virtualhid_key_state\n");
	return g_failures != 0;
}
