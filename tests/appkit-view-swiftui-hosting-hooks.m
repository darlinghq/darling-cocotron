/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * SwiftUI-hosted views are sent private NSView selectors: _wantsConstraintBasedLayout,
 * _setWantsToHostAutolayoutEngine:, _setVibrantBlendingStyleForSubtree: and set_glassMaterialContext:.
 * The setters store and the getters return; _wantsConstraintBasedLayout is NO for a view that never
 * opted in.
 *
 * Usage: appkit-view-swiftui-hosting-hooks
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

static BOOL (*getBool)(id, SEL) = (BOOL (*)(id, SEL))objc_msgSend;
static void (*setBool)(id, SEL, BOOL) = (void (*)(id, SEL, BOOL))objc_msgSend;
static NSInteger (*getInt)(id, SEL) = (NSInteger (*)(id, SEL))objc_msgSend;
static void (*setInt)(id, SEL, NSInteger) = (void (*)(id, SEL, NSInteger))objc_msgSend;

int main(void)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

	SEL wantsCB = sel_registerName("_wantsConstraintBasedLayout");
	SEL setHost = sel_registerName("_setWantsToHostAutolayoutEngine:");
	SEL getHost = sel_registerName("_wantsToHostAutolayoutEngine");
	SEL setVib = sel_registerName("_setVibrantBlendingStyleForSubtree:");
	SEL getVib = sel_registerName("_vibrantBlendingStyleForSubtree");
	SEL setGlass = sel_registerName("set_glassMaterialContext:");
	SEL getGlass = sel_registerName("_glassMaterialContext");
	SEL all[] = {wantsCB, setHost, getHost, setVib, getVib, setGlass, getGlass};

	NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
	NSProgressIndicator *bar = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
	BOOL responds = YES;
	for (int i = 0; i < 7; i++)
		responds = responds && [view respondsToSelector: all[i]] && [bar respondsToSelector: all[i]];
	expect(responds, "NSView and NSProgressIndicator respond to all SwiftUI hosting selectors");
	if (!responds) {
		printf("FAIL\n");
		return 1;
	}

	expect(!getBool(view, wantsCB) && !getBool(bar, wantsCB) && ![NSView requiresConstraintBasedLayout], "_wantsConstraintBasedLayout follows +requiresConstraintBasedLayout (NO)");

	expect(!getBool(view, getHost), "_wantsToHostAutolayoutEngine defaults to NO");
	setBool(view, setHost, YES);
	expect(getBool(view, getHost), "_setWantsToHostAutolayoutEngine:YES round trips");
	expect(!getBool(bar, getHost), "the flag is per view");
	setBool(view, setHost, NO);
	expect(!getBool(view, getHost), "_setWantsToHostAutolayoutEngine:NO round trips");

	expect(getInt(bar, getVib) == 0, "_vibrantBlendingStyleForSubtree defaults to 0");
	setInt(bar, setVib, 2);
	expect(getInt(bar, getVib) == 2, "_setVibrantBlendingStyleForSubtree: round trips");
	expect(getInt(view, getVib) == 0, "the vibrant blending style is per view");
	setInt(bar, setVib, 0);
	expect(getInt(bar, getVib) == 0, "_setVibrantBlendingStyleForSubtree:0 resets it");

	// The glass material context is an object (macOS 26.7.3: set_glassMaterialContext: takes id, _glassMaterialContext
	// answers id and is nil for a new view); a scalar passed there would crash on macOS.
	id (*getObj)(id, SEL) = (id (*)(id, SEL))objc_msgSend;
	void (*setObj)(id, SEL, id) = (void (*)(id, SEL, id))objc_msgSend;
	NSString *context = [NSString stringWithFormat: @"glass-%d", 3];
	expect(getObj(view, getGlass) == nil, "_glassMaterialContext defaults to nil");
	setObj(view, setGlass, context);
	expect(getObj(view, getGlass) == context, "set_glassMaterialContext: round trips the object");
	expect(getObj(bar, getGlass) == nil, "the glass material context is per view");
	setObj(view, setGlass, nil);
	expect(getObj(view, getGlass) == nil, "set_glassMaterialContext:nil resets it");

	[pool drain];
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures != 0;
}
