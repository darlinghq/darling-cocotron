// Copyright (C) 2026 Lubos Dolezel
//
// How a modal session started with runModalForWindow: ends: stopModal, stopModalWithCode:, abortModal and
// (QUIRK, black-box observation on macOS 10.14.4 i386) endSheet:returnCode: for the modal window itself.
// Ordering the window out or closing it does not end the session.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static NSWindow* gWin;
static int gVariant;
static BOOL gSafety;

@interface H : NSObject
- (void)act:(id)s;
- (void)poke:(id)s;
- (void)safety:(id)s;
@end

@implementation H
- (void)act:(id)s
{
	switch (gVariant) {
	case 0: [gWin orderOut:nil]; break;
	case 1: [gWin close]; break;
	case 2: [NSApp endSheet:gWin returnCode:7]; break;
	case 3: [gWin orderOut:nil]; [NSApp endSheet:gWin returnCode:7]; break;
	case 4: [NSApp stopModalWithCode:5]; break;
	case 5: [NSApp abortModal]; break;
	case 6: [gWin orderOut:nil]; [NSApp stopModal]; break;
	case 7: [NSApp endSheet:gWin]; break;
	}
}
// The action of a button arrives with further events behind it; the end of the session is noticed with the next event.
- (void)poke:(id)s
{
	[NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}
- (void)safety:(id)s
{
	gSafety = YES;
	[NSApp stopModalWithCode:-99];
}
@end

int main(void)
{
	static const struct { const char* name; BOOL ends; long result; } expect[] = {
		{ "orderOut", NO, -99 },
		{ "close", NO, -99 },
		{ "endSheet:returnCode: (test_quirk_endsheet_ends_modal_session)", YES, 7 },
		{ "orderOut + endSheet:returnCode: (test_quirk_endsheet_ends_modal_session)", YES, 7 },
		{ "stopModalWithCode:5", YES, 5 },
		{ "abortModal", YES, -1001 },
		{ "orderOut + stopModal", YES, -1000 },
		{ "endSheet: (test_quirk_endsheet_ends_modal_session)", YES, -1000 },
	};
	int failures = 0;

	@autoreleasepool {
		[NSApplication sharedApplication];
		[NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
		H* h = [H new];
		for (gVariant = 0; gVariant < 8; gVariant++) {
			gSafety = NO;
			gWin = [[NSWindow alloc] initWithContentRect:NSMakeRect(200, 200, 300, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
			[gWin setReleasedWhenClosed:NO];
			NSArray* modes = @[ NSModalPanelRunLoopMode, NSDefaultRunLoopMode ];
			[h performSelector:@selector(act:) withObject:nil afterDelay:0.4 inModes:modes];
			[h performSelector:@selector(poke:) withObject:nil afterDelay:0.8 inModes:modes];
			[h performSelector:@selector(safety:) withObject:nil afterDelay:3.0 inModes:modes];
			NSInteger r = [NSApp runModalForWindow:gWin];
			[NSObject cancelPreviousPerformRequestsWithTarget:h];
			BOOL ended = !gSafety;
			BOOL ok = ended == expect[gVariant].ends && r == expect[gVariant].result;
			printf("%s %s: session %s, result %ld (expected %s, %ld)\n", ok ? "PASS" : "FAIL", expect[gVariant].name, ended ? "ended" : "kept running", (long)r, expect[gVariant].ends ? "ended" : "kept running", expect[gVariant].result);
			if (!ok)
				failures++;
			[gWin orderOut:nil];
		}
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	fflush(stdout);
	return failures ? 1 : 0;
}
