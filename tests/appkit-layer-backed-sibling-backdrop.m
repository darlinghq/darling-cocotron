/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A view that is drawn over a layer-backed sibling shows that sibling through its transparent parts. On macOS the
 * views of a window are composited in one layer tree. Here the root layer of a view has a native window of its own,
 * and the view in front (layer-backed too, see appkit-layer-backed-sibling-overlap.m) gets one as well. On X11 a
 * child window is opaque and blends with nothing, so its layer tree is drawn over the pixels beneath it, which have
 * to include what the sibling's window shows there and not only the window's backing store. The close, miniaturize
 * and zoom buttons of a window whose layer-backed content fills its transparent title bar showed their discs on
 * squares of the window background colour.
 *
 * Two windows:
 *   - a borderless window with a red background holds a layer-backed white view, and over it, added after it, a
 *     view that draws a black disc in its middle and nothing in its corners: the corners must be white, the middle
 *     black;
 *   - a titled window with a full-size content view and a transparent, untitled title bar whose content view is
 *     layer-backed and dark grey: beside the close button's disc, inside the button, the pixels must be dark grey.
 * Not measured on macOS: the expected pixels follow from the subview order and the transparency of the views.
 *
 * Needs a display (X11 or Wayland) and PIXEL_GRAB, as appkit-layer-backed-sibling-overlap.m describes (without it,
 * only the structure is checked, and a SKIP line says so). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define DISC_TITLE "layer-backed-sibling-backdrop"
#define BUTTONS_TITLE "layer-backed-sibling-backdrop-buttons"

static int failures;

@interface DiscView : NSView
@end
@implementation DiscView
- (void)drawRect:(NSRect)rect
{
	NSRect bounds = [self bounds];
	[[NSColor blackColor] setFill];
	[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMidX(bounds) - 10, NSMidY(bounds) - 10, 20, 20)] fill];
}
@end

struct check {
	const char *label;
	int x, y;
	unsigned expected;
	const char *what;
};

static BOOL near(unsigned value, unsigned expected)
{
	for (int shift = 0; shift < 24; shift += 8)
		if (abs((int) ((value >> shift) & 0xFF) - (int) ((expected >> shift) & 0xFF)) > 12)
			return NO;
	return YES;
}

static void checkPixels(const char *grab, const char *title, const struct check *checks, int count)
{
	char command[1024];
	int used = snprintf(command, sizeof command, "%s %s", grab, title);
	for (int i = 0; i < count && used < (int) sizeof command; i++)
		used += snprintf(command + used, sizeof command - used, " %s %d %d", checks[i].label, checks[i].x, checks[i].y);
	FILE *pipe = popen(command, "r");
	unsigned values[8];
	BOOL seen[8] = {NO};
	char line[256];
	while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
		char label[32];
		unsigned value;
		if (sscanf(line, "pixel %31s %x", label, &value) != 2)
			continue;
		for (int i = 0; i < count; i++)
			if (strcmp(label, checks[i].label) == 0) {
				values[i] = value;
				seen[i] = YES;
			}
	}
	if (pipe != NULL)
		pclose(pipe);
	for (int i = 0; i < count; i++) {
		BOOL match = seen[i] && near(values[i], checks[i].expected);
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

		NSWindow *discs = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 100, 100)
		                                              styleMask:NSWindowStyleMaskBorderless
		                                                backing:NSBackingStoreBuffered
		                                                  defer:NO];
		[discs setTitle:@DISC_TITLE];
		[discs setBackgroundColor:[NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1]];
		NSView *white = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
		[white setWantsLayer:YES];
		[[white layer] setBackgroundColor:[[NSColor whiteColor] CGColor]];
		NSView *disc = [[[DiscView alloc] initWithFrame:NSMakeRect(30, 30, 40, 40)] autorelease];
		[[discs contentView] addSubview:white];
		[[discs contentView] addSubview:disc];
		[discs orderFront:nil];

		const NSWindowStyleMask mask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
		                               NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable |
		                               NSWindowStyleMaskFullSizeContentView;
		NSWindow *buttons = [[NSWindow alloc] initWithContentRect:NSMakeRect(300, 100, 200, 100)
		                                                styleMask:mask
		                                                  backing:NSBackingStoreBuffered
		                                                    defer:NO];
		[buttons setTitle:@BUTTONS_TITLE];
		[buttons setTitlebarAppearsTransparent:YES];
		[buttons setTitleVisibility:NSWindowTitleHidden];
		NSView *content = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)] autorelease];
		[content setWantsLayer:YES];
		[[content layer] setBackgroundColor:[[NSColor colorWithSRGBRed:0.25 green:0.25 blue:0.25 alpha:1] CGColor]];
		[buttons setContentView:content];
		[buttons orderFront:nil];
		[discs display];
		[buttons display];

		BOOL layered = [disc layer] != nil;
		printf("%s the view over the layer-backed sibling is layer-backed\n", layered ? "PASS" : "FAIL");
		if (!layered)
			failures++;
		NSButton *close = [buttons standardWindowButton:NSWindowCloseButton];
		BOOL closeShown = close != nil && ![close isHidden] && [close superview] != nil;
		printf("%s the close button is shown\n", closeShown ? "PASS" : "FAIL");
		if (!closeShown)
			failures++;

		const char *grab = getenv("PIXEL_GRAB");
		if (grab == NULL) {
			printf("SKIP pixel checks: PIXEL_GRAB is not set\n");
		} else {
			[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
			// window points from the top-left corner
			const struct check discChecks[] = {
				{"corner", 32, 32, 0xFFFFFF, "a transparent corner of the view shows the layer-backed sibling"},
				{"middle", 50, 50, 0x000000, "the view's own drawing shows over the sibling"},
			};
			checkPixels(grab, DISC_TITLE, discChecks, 2);
			// The button's top-left corner, outside its disc. The content view fills the window, whose size a
			// tiling window manager may have changed.
			NSRect frame = [[close superview] convertRect:[close frame] toView:nil];
			int x = (int) NSMinX(frame) + 1, y = (int) (NSHeight([content frame]) - NSMaxY(frame)) + 1;
			const struct check buttonChecks[] = {
				{"button", x, y, 0x404040, "the close button shows the content beside its disc"},
			};
			checkPixels(grab, BUTTONS_TITLE, buttonChecks, 1);
		}
		[discs orderOut:nil];
		[buttons orderOut:nil];
		[discs release];
		[buttons release];
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
