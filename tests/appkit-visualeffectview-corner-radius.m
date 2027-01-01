/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSVisualEffectView _setCornerRadius:] and -_cornerRadius are private selectors.
 * Darling stores the radius via an associated object (store-only, no rendering effect).
 *
 * Usage: appkit-visualeffectview-corner-radius
 * Build against AppKit and libobjc (pass -DDARLING for Darling-only guesses).
 * Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
 */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

@interface NSVisualEffectView (CornerRadiusTest)
- (void) _setCornerRadius: (CGFloat) radius;
#ifdef DARLING
- (CGFloat) _cornerRadius;
#endif
@end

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

	NSVisualEffectView *view = [[[NSVisualEffectView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
	SEL setter = @selector(_setCornerRadius:);

	BOOL hasSetter = [view respondsToSelector: setter];
	expect(hasSetter, "NSVisualEffectView responds to _setCornerRadius:");
	expect(![NSObject instancesRespondToSelector: setter], "NSObject does not implement _setCornerRadius:");

	Class cls = [NSVisualEffectView class];
	Method setMethod = class_getInstanceMethod(cls, setter);
	expect(setMethod != NULL, "NSVisualEffectView implements -_setCornerRadius:");

	if (setMethod != NULL) {
		Dl_info info = {0};
		int ok = dladdr((const void *) method_getImplementation(setMethod), &info) != 0;
		expect(ok && info.dli_fname != NULL && strstr(info.dli_fname, "AppKit.framework") != NULL,
			"-_setCornerRadius: resides in AppKit.framework");
#ifdef DARLING
		char retType[16] = {0}, argType[16] = {0};
		method_getReturnType(setMethod, retType, sizeof(retType));
		method_getArgumentType(setMethod, 2, argType, sizeof(argType));
		expect(strcmp(retType, @encode(void)) == 0 && method_getNumberOfArguments(setMethod) == 3
			&& strcmp(argType, @encode(CGFloat)) == 0,
			"-_setCornerRadius: signature is void(self, _cmd, CGFloat)");
#endif
	}

#ifdef DARLING
	// Unmeasured on macOS: paired -_cornerRadius getter, CGFloat encoding, default value, and storage.
	SEL getter = @selector(_cornerRadius);
	BOOL hasGetter = [view respondsToSelector: getter];
	expect(hasGetter, "NSVisualEffectView responds to _cornerRadius");
	expect(![NSObject instancesRespondToSelector: getter], "NSObject does not implement _cornerRadius");

	Method getMethod = class_getInstanceMethod(cls, getter);
	expect(getMethod != NULL, "NSVisualEffectView implements -_cornerRadius");
	if (getMethod != NULL) {
		Dl_info info = {0};
		int ok = dladdr((const void *) method_getImplementation(getMethod), &info) != 0;
		expect(ok && info.dli_fname != NULL && strstr(info.dli_fname, "AppKit.framework") != NULL,
			"-_cornerRadius resides in AppKit.framework");
		char retType[16] = {0};
		method_getReturnType(getMethod, retType, sizeof(retType));
		expect(strcmp(retType, @encode(CGFloat)) == 0 && method_getNumberOfArguments(getMethod) == 2,
			"-_cornerRadius signature is CGFloat(self, _cmd)");
	}

	if (hasSetter && hasGetter) {
		NSVisualEffectView *other = [[[NSVisualEffectView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
		expect([view _cornerRadius] == 0.0, "a new view's corner radius defaults to 0.0");
		[view _setCornerRadius: 8.5];
		expect([view _cornerRadius] == 8.5, "corner radius round-trips 8.5");
		expect([other _cornerRadius] == 0.0, "corner radius is per-instance");
		[view _setCornerRadius: 0.0];
		expect([view _cornerRadius] == 0.0, "corner radius resets to 0.0");
	}
#endif

	[pool drain];
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures != 0;
}
