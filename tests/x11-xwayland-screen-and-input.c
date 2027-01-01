// Copyright (C) 2026 Darling contributors
//
// Reads a corner of the screen and posts a movement of the pointer to 300,200, on the X server of $DISPLAY.
// x11-xwayland-screen-and-input.sh runs it on Xwayland servers of both kinds and checks what became of it.
//
// Build: clang -arch x86_64 -framework ApplicationServices -o x11-xwayland-screen-and-input x11-xwayland-screen-and-input.c
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>

int main(void)
{
	CGImageRef image = CGDisplayCreateImageForRect(CGMainDisplayID(), CGRectMake(10, 10, 4, 4));
	uint32_t pixel = 0;

	if (image == NULL)
	{
		puts("picture none");
	}
	else
	{
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		CGContextRef context = CGBitmapContextCreate(&pixel, 1, 1, 8, 4, space,
			kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Host);
		CGContextDrawImage(context, CGRectMake(0, 0, 1, 1), image);
		printf("picture %06x\n", pixel & 0xffffff);
		CGContextRelease(context);
		CGColorSpaceRelease(space);
		CGImageRelease(image);
	}

	CGEventRef event = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, CGPointMake(300, 200), 0);
	CGEventPost(kCGHIDEventTap, event);
	CFRelease(event);
	return 0;
}
