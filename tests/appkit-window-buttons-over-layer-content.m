/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The close, miniaturize and zoom buttons of a window whose content extends under a transparent title
 * bar stay above the content, also when a layer-backed or an OpenGL view covers them. On macOS the
 * buttons float over the content. Here the root layer of a view and an OpenGL context have native
 * windows of their own, which cover what views without a layer draw, so the buttons have to be given
 * layers too.
 *
 * The automatic checks look at Darling's own structure (macOS composites every window and needs no
 * such thing): each button has a layer when such a view is in the
 * content, whether it got there before or after the buttons were shown, and none in a window without
 * one. They need a display (X11 or Wayland). The result on screen and real clicks are checked with
 * "clicks <kind>" (kind: plain, drawn, layer, subview, late, opengl): the window stays open and each
 * click prints "close", "miniaturize" or "zoom" (the window itself does nothing). No ARC.
 */
#define GL_SILENCE_DEPRECATION 1
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <string.h>

static int failures;

@interface ClickedWindow : NSWindow
@end
@implementation ClickedWindow
- (void)_close:(id)sender { puts("close"); fflush(stdout); } // what the close button sends
- (void)performClose:(id)sender { puts("close"); fflush(stdout); }
- (void)miniaturize:(id)sender { puts("miniaturize"); fflush(stdout); }
- (void)performMiniaturize:(id)sender { puts("miniaturize"); fflush(stdout); }
- (void)zoom:(id)sender { puts("zoom"); fflush(stdout); }
- (void)performZoom:(id)sender { puts("zoom"); fflush(stdout); }
- (void)toggleFullScreen:(id)sender { puts("zoom"); fflush(stdout); }
@end

@interface RedView : NSView
@end
@implementation RedView
- (void)drawRect:(NSRect)rect
{
	[[NSColor redColor] setFill];
	NSRectFill([self bounds]);
}
@end

@interface RedGLView : NSOpenGLView
@end
@implementation RedGLView
- (void)drawRect:(NSRect)rect
{
	[[self openGLContext] makeCurrentContext];
	glClearColor(1, 0, 0, 1);
	glClear(GL_COLOR_BUFFER_BIT);
	[[self openGLContext] flushBuffer];
}
@end

static void spin(void)
{
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
}

static NSWindow *makeWindow(NSString *kind)
{
	NSWindow *window = [[ClickedWindow alloc]
		initWithContentRect:NSMakeRect(300, 300, 400, 300)
		          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
		                    NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
		            backing:NSBackingStoreBuffered
		              defer:NO];
	[window setReleasedWhenClosed:NO];
	[window setTitlebarAppearsTransparent:YES];
	[window setTitleVisibility:NSWindowTitleHidden];
	NSRect all = NSMakeRect(0, 0, 400, 300);
	if ([kind isEqual:@"drawn"]) {
		[window setContentView:[[[RedView alloc] initWithFrame:all] autorelease]];
	} else if ([kind isEqual:@"layer"]) {
		NSView *view = [[[NSView alloc] initWithFrame:all] autorelease];
		[view setWantsLayer:YES];
		[[view layer] setBackgroundColor:CGColorGetConstantColor(kCGColorBlack)];
		[window setContentView:view];
	} else if ([kind isEqual:@"subview"]) {
		RedView *view = [[[RedView alloc] initWithFrame:all] autorelease];
		[view setWantsLayer:YES];
		[[window contentView] addSubview:view];
	} else if ([kind isEqual:@"opengl"]) {
		[[window contentView] addSubview:[[[RedGLView alloc] initWithFrame:all] autorelease]];
	}
	[window makeKeyAndOrderFront:nil];
	[window display];
	if ([kind isEqual:@"late"]) {
		// The view gets its layer after the window and its buttons are shown.
		spin();
		RedView *view = [[[RedView alloc] initWithFrame:all] autorelease];
		[[window contentView] addSubview:view];
		[view setWantsLayer:YES];
		[window display];
	}
	spin();
	return window;
}

static void checkKind(NSString *kind, BOOL layered)
{
	NSWindow *window = makeWindow(kind);
	for (NSWindowButton b = NSWindowCloseButton; b <= NSWindowZoomButton; b++) {
		BOOL has = [[window standardWindowButton:b] layer] != nil;
		printf("%s %s content: button %d %s\n", has == layered ? "PASS" : "FAIL", [kind UTF8String], (int) b,
		       has ? "has a layer" : "has no layer");
		if (has != layered)
			failures++;
	}
	[window orderOut:nil];
	[window release];
}

int main(int argc, char **argv)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		[NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
		if (argc == 3 && strcmp(argv[1], "clicks") == 0) {
			makeWindow(@(argv[2]));
			[NSApp activateIgnoringOtherApps:YES];
			[NSApp run];
			return 0;
		}
		checkKind(@"plain", NO);
		checkKind(@"drawn", NO);
		checkKind(@"subview", YES);
		checkKind(@"late", YES);
		checkKind(@"opengl", YES);
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
