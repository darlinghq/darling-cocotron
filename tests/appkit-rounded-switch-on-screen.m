/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * An NSSwitch in a window on the screen shows its track and its knob (X11 and Wayland): the knob is white on the left when off and on
 * the right when on, the track is 10 percent black when off and the accent color when on, the disabled switch is half as strong, and
 * the area around the 38 x 21 track shows the window.
 *
 * Needs a display (X11 or Wayland) and PIXEL_GRAB, a command taking the window title and "label x y" triples (window points, top-left
 * origin) and printing "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * (with SWAYSOCK set for Wayland). No ARC. Prints PASS/FAIL lines. Window background 808080.
 */
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TITLE "switch-on-screen"

static int failures;

@interface GrayView : NSView
@end
@implementation GrayView
- (void)drawRect:(NSRect)rect
{
	[[NSColor colorWithCalibratedWhite:128.0 / 255 alpha:1] setFill];
	NSRectFill([self bounds]);
}
@end

@interface SwitchWindow : NSWindow
@end
@implementation SwitchWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

static unsigned pixelAt(const char *grab, int x, int y)
{
	char command[1024];
	snprintf(command, sizeof command, "%s %s probe %d %d", grab, TITLE, x, y);
	FILE *pipe = popen(command, "r");
	unsigned value = 0xFFFFFFFF;
	char line[256];
	while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
		char label[32];
		unsigned v;
		if (sscanf(line, "pixel %31s %x", label, &v) == 2 && strcmp(label, "probe") == 0)
			value = v;
	}
	if (pipe != NULL)
		pclose(pipe);
	return value;
}

static void expectPixel(const char *grab, int x, int y, unsigned expected, int tolerance, const char *what)
{
	unsigned value = pixelAt(grab, x, y);
	BOOL match = value != 0xFFFFFFFF;
	for (int shift = 0; match && shift < 24; shift += 8)
		if (abs((int) ((value >> shift) & 0xFF) - (int) ((expected >> shift) & 0xFF)) > tolerance)
			match = NO;
	printf("%s %s: %06X (expected %06X)\n", match ? "PASS" : "FAIL", what, value, expected);
	if (!match)
		failures++;
}

// The accent color that the switch draws with, as the window shows it.
static unsigned accentOver(NSColor *accent, double alpha)
{
	NSColor *c = [accent colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
	unsigned r = (unsigned) round(255 * ([c redComponent] * alpha + 0.5 * (1 - alpha)));
	unsigned g = (unsigned) round(255 * ([c greenComponent] * alpha + 0.5 * (1 - alpha)));
	unsigned b = (unsigned) round(255 * ([c blueComponent] * alpha + 0.5 * (1 - alpha)));
	return (r << 16) | (g << 8) | b;
}

static void settle(NSWindow *window)
{
	[window display];
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		const char *grab = getenv("PIXEL_GRAB");
		if (grab == NULL) {
			printf("SKIP PIXEL_GRAB is not set\n");
			return 0;
		}
		NSWindow *window = [[SwitchWindow alloc] initWithContentRect:NSMakeRect(100, 100, 120, 60)
		                                                   styleMask:NSWindowStyleMaskBorderless
		                                                     backing:NSBackingStoreBuffered
		                                                       defer:NO];
		[window setTitle:@TITLE];
		[window setContentView:[[[GrayView alloc] initWithFrame:NSMakeRect(0, 0, 120, 60)] autorelease]];
		NSSwitch *control = [[[NSSwitch alloc] initWithFrame:NSMakeRect(41, 19, 38, 22)] autorelease];
		[[window contentView] addSubview:control];
		[window makeKeyAndOrderFront:nil];
		[NSApp activateIgnoringOtherApps:YES];
		settle(window);

		// The track fills the 38 x 22 frame minus a point at the bottom: x 41...79, from the top y 19...40 (frame top is at y 19).
		// Sample the left half (x 50), the right half (x 70), the middle row (y 30) and the area beside the track (x 30).
		expectPixel(grab, 30, 30, 0x808080, 4, "beside the switch the window shows");
		expectPixel(grab, 70, 30, 0x737373, 6, "off: the track on the right is 10 percent black");
		expectPixel(grab, 50, 30, 0xFFFFFF, 4, "off: the knob on the left is white");
		[control setState:NSControlStateValueOn];
		settle(window);
		expectPixel(grab, 45, 24, accentOver([NSColor controlAccentColor], 1), 6, "on: the track on the left is the accent color");
		expectPixel(grab, 70, 30, 0xFFFFFF, 4, "on: the knob on the right is white");
		[control setEnabled:NO];
		settle(window);
		expectPixel(grab, 45, 24, accentOver([NSColor controlAccentColor], 0.5), 8, "disabled and on: the track is half as strong");
		[window orderOut:nil];
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
