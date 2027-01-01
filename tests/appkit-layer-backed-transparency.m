/*
 * Copyright (C) 2026 Lubos Dolezel
 * Copyright (C) 2026 Marco Rolappe
 *
 * Layer-backed views are composited over the window: where a layer-backed
 * view draws nothing, or draws a clear or partly transparent color, the
 * window's content beneath shows through, as for a view without a layer
 * (layers with transparent contents are blended with what is under them).
 *
 * A borderless window with a red background holds three layer-backed views:
 * one that draws nothing, one that fills itself with the clear color and one
 * that fills itself with blue at 50% opacity. The screen must show red, red
 * and an even mix of red and blue.
 *
 * -[CALayer opaque] does not change that: a layer that says it is opaque and
 * draws nothing shows the window, and one with a half transparent background
 * colour or half transparent contents is blended with it.
 *
 * Needs a display (X11 or Wayland) and PIXEL_GRAB, a command taking the window
 * title and "label x y" triples (window points, top-left origin) and printing
 * "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * (with SWAYSOCK set for Wayland). No ARC. Prints PASS/FAIL lines.
 *
 * On macOS, build with -DOWN_WINDOW_CAPTURE -framework ScreenCaptureKit: the
 * program then reads its own window and needs neither PIXEL_GRAB nor the
 * Screen Recording permission.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef OWN_WINDOW_CAPTURE
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#endif

#define TITLE "layer-backed-transparency"

static int failures;

@interface ClearView : NSView
@end
@implementation ClearView
- (void)drawRect:(NSRect)rect
{
	[[NSColor clearColor] setFill];
	NSRectFill(rect);
}
@end

@interface HalfBlueView : NSView
@end
@implementation HalfBlueView
- (void)drawRect:(NSRect)rect
{
	[[NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:0.5] setFill];
	/* bounds, not rect: since macOS 14 a view does not clip to its bounds by default */
	NSRectFillUsingOperation([self bounds], NSCompositingOperationSourceOver);
}
@end

static const struct {
	const char *label;
	int x;
	unsigned expected;
	const char *what;
} checks[] = {
	{"empty", 50, 0xFF0000, "a layer-backed view that draws nothing shows the window"},
	{"clear", 150, 0xFF0000, "a layer-backed view filled with the clear color shows the window"},
	{"half", 250, 0x800080, "a half transparent layer-backed view is blended with the window"},
	{"opaque-empty", 350, 0xFF0000, "an opaque layer that draws nothing shows the window"},
	{"opaque-half", 450, 0x800080, "an opaque layer with a half transparent background is blended with the window"},
	{"opaque-full", 550, 0x0000FF, "an opaque layer with an opaque background shows it"},
	{"opaque-image", 650, 0x800080, "an opaque layer with half transparent contents is blended with the window"},
};
enum { CHECKS = sizeof checks / sizeof checks[0], WIDTH = CHECKS * 100 };

#ifdef OWN_WINDOW_CAPTURE
static void readPixels(const char *grab, NSWindow *window, unsigned *values, BOOL *seen)
{
	__block BOOL done = NO;
	[SCShareableContent getCurrentProcessShareableContentWithCompletionHandler:^(SCShareableContent *content, NSError *error) {
		SCWindow *mine = nil;
		for (SCWindow *candidate in content.windows)
			if (candidate.windowID == (CGWindowID) window.windowNumber)
				mine = candidate;
		if (mine == nil) {
			printf("own window not offered: %s\n", error.description.UTF8String ?: "no error");
			done = YES;
			return;
		}
		SCStreamConfiguration *config = [[[SCStreamConfiguration alloc] init] autorelease];
		config.width = WIDTH;
		config.height = 100;
		config.showsCursor = NO;
		config.ignoreShadowsSingleWindow = YES;
		/* without it the pixels are in the colour space of the display */
		config.colorSpaceName = kCGColorSpaceSRGB;
		[SCScreenshotManager
		    captureImageWithFilter:[[[SCContentFilter alloc] initWithDesktopIndependentWindow:mine] autorelease]
		             configuration:config
		         completionHandler:^(CGImageRef image, NSError *failure) {
			         if (image == NULL) {
				         printf("capture failed: %s\n", failure.description.UTF8String);
			         } else {
				         NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage:image] autorelease];
				         for (int i = 0; i < CHECKS; i++) {
					         NSColor *color = [rep colorAtX:checks[i].x y:50];
					         values[i] = (unsigned) lround(color.redComponent * 255) << 16 |
					                     (unsigned) lround(color.greenComponent * 255) << 8 |
					                     (unsigned) lround(color.blueComponent * 255);
					         seen[i] = YES;
				         }
			         }
			         done = YES;
		         }];
	}];
	for (int i = 0; i < 100 && !done; i++)
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
}
#else
static void readPixels(const char *grab, NSWindow *window, unsigned *values, BOOL *seen)
{
	char command[1024];
	int length = snprintf(command, sizeof command, "%s %s", grab, TITLE);
	for (int i = 0; i < CHECKS && length < (int) sizeof command; i++)
		length += snprintf(command + length, sizeof command - length, " %s %d 50", checks[i].label, checks[i].x);
	FILE *pipe = popen(command, "r");
	char line[256];
	while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
		char label[32];
		unsigned value;
		if (sscanf(line, "pixel %31s %x", label, &value) != 2)
			continue;
		for (int i = 0; i < CHECKS; i++)
			if (strcmp(label, checks[i].label) == 0) {
				values[i] = value;
				seen[i] = YES;
			}
	}
	if (pipe != NULL)
		pclose(pipe);
}
#endif

static void checkPixels(const char *grab, NSWindow *window)
{
	unsigned values[CHECKS];
	BOOL seen[CHECKS] = {NO};
	readPixels(grab, window, values, seen);
	for (int i = 0; i < CHECKS; i++) {
		BOOL match = seen[i];
		for (int shift = 0; match && shift < 24; shift += 8)
			if (abs((int) ((values[i] >> shift) & 0xFF) - (int) ((checks[i].expected >> shift) & 0xFF)) > 8)
				match = NO;
		if (seen[i])
			printf("%s %s: %06X (expected %06X)\n", match ? "PASS" : "FAIL", checks[i].what, values[i],
			       checks[i].expected);
		else
			printf("FAIL %s: no pixel read\n", checks[i].what);
		if (!match)
			failures++;
	}
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		const char *grab = getenv("PIXEL_GRAB");
#ifndef OWN_WINDOW_CAPTURE
		if (grab == NULL) {
			printf("SKIP PIXEL_GRAB is not set\n");
			return 0;
		}
#endif
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, WIDTH, 100)
		                                               styleMask:NSWindowStyleMaskBorderless
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		[window setTitle:@TITLE];
		[window setBackgroundColor:[NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1]];
		NSView *views[3] = {
			[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease],
			[[[ClearView alloc] initWithFrame:NSMakeRect(100, 0, 100, 100)] autorelease],
			[[[HalfBlueView alloc] initWithFrame:NSMakeRect(200, 0, 100, 100)] autorelease],
		};
		/* the last one has half transparent contents instead of a background colour */
		NSView *opaqueViews[4];
		const CGFloat blueAlpha[4] = {0, 0.5, 1, 0};
		for (int i = 0; i < 3; i++) {
			[views[i] setWantsLayer:YES];
			[[window contentView] addSubview:views[i]];
		}
		for (int i = 0; i < 4; i++) {
			opaqueViews[i] = [[[NSView alloc] initWithFrame:NSMakeRect(300 + 100 * i, 0, 100, 100)] autorelease];
			/* the view with contents hosts its layer: AppKit would replace those of a layer of its own */
			if (i == 3)
				[opaqueViews[i] setLayer:[CALayer layer]];
			[opaqueViews[i] setWantsLayer:YES];
			[[window contentView] addSubview:opaqueViews[i]];
		}
		[window orderFront:nil];
		[window display];
		/* set only now: AppKit resets the background colour of a layer it has just taken over */
		for (int i = 0; i < 4; i++) {
			[[opaqueViews[i] layer] setOpaque:YES];
			if (blueAlpha[i] > 0) {
				NSColor *blue = [NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:blueAlpha[i]];
				[[opaqueViews[i] layer] setBackgroundColor:[blue CGColor]];
			}
		}
		CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
		CGContextRef bitmap = CGBitmapContextCreate(NULL, 100, 100, 8, 0, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
		CGContextSetFillColorWithColor(bitmap, [[NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:0.5] CGColor]);
		CGContextFillRect(bitmap, CGRectMake(0, 0, 100, 100));
		CGImageRef image = CGBitmapContextCreateImage(bitmap);
		[[opaqueViews[3] layer] setContents:(id) image];
		CGImageRelease(image);
		CGContextRelease(bitmap);
		CGColorSpaceRelease(space);
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
		checkPixels(grab, window);
		[window orderOut:nil];
		[window release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
