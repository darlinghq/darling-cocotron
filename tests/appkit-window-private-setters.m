/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Xcode sends the private -_setKeyViewSelectionDirection:, -_setIsPerformingRestoration: and
 * -_setFrameFromString:preferActiveDisplay: to its windows. The direction is what the public
 * -keyViewSelectionDirection answers, the restoration flag reads back, and the frame string moves
 * the window like -setFrameFromString:.
 *
 * Usage: appkit-window-private-setters
 * Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
 */
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

int main(void)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

	NSWindow *w = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
	                                           styleMask: NSWindowStyleMaskTitled
	                                             backing: NSBackingStoreBuffered
	                                               defer: YES] autorelease];

	SEL setDir = @selector(_setKeyViewSelectionDirection:);
	if ([w respondsToSelector: setDir]) {
		expect([w keyViewSelectionDirection] == NSDirectSelection, "direction starts direct");
		((void (*)(id, SEL, NSSelectionDirection)) objc_msgSend)(w, setDir, NSSelectingPrevious);
		expect([w keyViewSelectionDirection] == NSSelectingPrevious, "_setKeyViewSelectionDirection: is read by keyViewSelectionDirection");
		((void (*)(id, SEL, NSSelectionDirection)) objc_msgSend)(w, setDir, NSDirectSelection);
		expect([w keyViewSelectionDirection] == NSDirectSelection, "direction can be reset to direct");
	} else
		expect(NO, "responds to _setKeyViewSelectionDirection:");

	SEL setRest = @selector(_setIsPerformingRestoration:);
	SEL getRest = @selector(_isPerformingRestoration);
	if ([w respondsToSelector: setRest] && [w respondsToSelector: getRest]) {
		expect(!((BOOL (*)(id, SEL)) objc_msgSend)(w, getRest), "not performing restoration by default");
		((void (*)(id, SEL, BOOL)) objc_msgSend)(w, setRest, YES);
		expect(((BOOL (*)(id, SEL)) objc_msgSend)(w, getRest), "_setIsPerformingRestoration: YES reads back");
		((void (*)(id, SEL, BOOL)) objc_msgSend)(w, setRest, NO);
		expect(!((BOOL (*)(id, SEL)) objc_msgSend)(w, getRest), "_setIsPerformingRestoration: NO reads back");
	} else
		expect(NO, "responds to _setIsPerformingRestoration: and _isPerformingRestoration");

	SEL setFrame = @selector(_setFrameFromString:preferActiveDisplay:);
	if ([w respondsToSelector: setFrame]) {
		// The private setter does what -setFrameFromString: does, on any window (the saved size is only applied to a
		// resizable window, and the origin may be adjusted to the screen, so the result is compared with the public call
		// on an identical window, not with the donor's frame).
		NSWindowStyleMask mask = NSWindowStyleMaskTitled | NSWindowStyleMaskResizable;
		NSWindow *donor = [[[NSWindow alloc] initWithContentRect: NSMakeRect(10, 20, 300, 200)
		                                               styleMask: mask
		                                                 backing: NSBackingStoreBuffered
		                                                   defer: YES] autorelease];
		NSWindow *viaPrivate = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
		                                                    styleMask: mask
		                                                      backing: NSBackingStoreBuffered
		                                                        defer: YES] autorelease];
		NSWindow *viaPublic = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
		                                                   styleMask: mask
		                                                     backing: NSBackingStoreBuffered
		                                                       defer: YES] autorelease];
		NSString *saved = [donor stringWithSavedFrame];
		((void (*)(id, SEL, NSString *, BOOL)) objc_msgSend)(viaPrivate, setFrame, saved, YES);
		[viaPublic setFrameFromString: saved];
		expect(NSEqualRects([viaPrivate frame], [viaPublic frame]), "_setFrameFromString:preferActiveDisplay: sets the frame like -setFrameFromString:");
		expect(!NSEqualRects([viaPrivate frame], NSMakeRect(100, 100, 400, 300)), "the frame changed");
	} else
		expect(NO, "responds to _setFrameFromString:preferActiveDisplay:");

	[pool drain];
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures != 0;
}
