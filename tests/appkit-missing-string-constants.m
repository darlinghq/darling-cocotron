/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
//
// Regression test: AppKit exports string constants that the public SDK headers declare and that
// Xcode-era clients import. Without them the executable does not link or load (missing symbol).
// Expected values were observed at runtime by printing each constant on macOS's own AppKit in a test guest.
// Build as a Darwin executable linked against CoreFoundation, Foundation and AppKit, then run inside Darling.

#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;

extern NSString *const NSUserActivityDocumentURLKey;
extern NSNotificationName NSViewDidUpdateTrackingAreasNotification;
extern NSString *const NSWorkspaceDesktopImageFillColorKey;

static void checkValue(const char *name, NSString *actual, NSString *expected)
{
	if (![actual isEqualToString: expected]) {
		printf("FAIL %s\n", name);
		failures++;
	}
}

int main(void)
{
	@autoreleasepool {
		checkValue("NSUserActivityDocumentURLKey", NSUserActivityDocumentURLKey, @"NSUserActivityDocumentURL");
		checkValue("NSViewDidUpdateTrackingAreasNotification", NSViewDidUpdateTrackingAreasNotification, @"NSViewDidUpdateTrackingAreasNotification");
		checkValue("NSWorkspaceDesktopImageFillColorKey", NSWorkspaceDesktopImageFillColorKey, @"NSWorkspaceDesktopImageFillColorKey");
	}
	printf(failures ? "FAILED\n" : "PASSED\n");
	return failures != 0;
}
