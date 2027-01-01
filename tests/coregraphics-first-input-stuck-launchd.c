// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// Copyright (C) 2026 Lubos Dolezel
//
// Posting the window system's first key and button events must not wait for launchd: CoreGraphics looks for the
// built-in HID devices then, and launchd can be busy for seconds (it waits for the disk). The bootstrap port is
// replaced by a port that nobody answers, so every look-up blocks for good.
#include <CoreGraphics/CoreGraphics.h>
#include <mach/mach.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

extern mach_port_t bootstrap_port;
// What the window system backends call with each event they receive
extern void _CGSEventStreamPost(CGEventRef event);

static void stuck(int sig)
{
	static const char message[] = "FAIL posting an event waited for launchd\n";
	write(1, message, sizeof(message) - 1);
	_exit(1);
}

int main(void)
{
	mach_port_t silent = MACH_PORT_NULL;

	if (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &silent) != KERN_SUCCESS
		|| mach_port_insert_right(mach_task_self(), silent, silent, MACH_MSG_TYPE_MAKE_SEND) != KERN_SUCCESS)
		return 2;
	CGEventRef key = CGEventCreateKeyboardEvent(NULL, 0, true);
	CGEventRef button = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, CGPointMake(10, 10), kCGMouseButtonLeft);
	if (key == NULL || button == NULL)
		return 2;
	bootstrap_port = silent;

	signal(SIGALRM, stuck);
	alarm(10);
	_CGSEventStreamPost(key);
	_CGSEventStreamPost(button);
	alarm(0);
	printf("PASS posting the first key and button events returned\n");
	fflush(stdout);
	// The thread that looks for the devices is still waiting
	_exit(0);
}
