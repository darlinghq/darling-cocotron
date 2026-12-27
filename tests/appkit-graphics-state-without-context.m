/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// +[NSGraphicsContext saveGraphicsState] saves the current context, also when there is none, and +restoreGraphicsState makes
// the saved one current again (documentation of the two methods). Makes no window. All checks pass on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(const char* what, NSGraphicsContext* wanted)
{
	BOOL ok = [NSGraphicsContext currentContext] == wanted;

	printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
	failures += !ok;
}

static NSGraphicsContext* context(void)
{
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef bitmap = CGBitmapContextCreate(NULL, 8, 8, 8, 32, space, kCGImageAlphaPremultipliedLast);
	NSGraphicsContext* result = [[NSGraphicsContext graphicsContextWithCGContext: bitmap flipped: NO] retain];

	CGContextRelease(bitmap);
	CGColorSpaceRelease(space);
	return result;
}

int main(void)
{
	@autoreleasepool
	{
		[NSApplication sharedApplication];
		NSGraphicsContext* first = context();
		NSGraphicsContext* second = context();

		expect("no context at the start", nil);
		[NSGraphicsContext saveGraphicsState];
		[NSGraphicsContext setCurrentContext: first];
		[NSGraphicsContext restoreGraphicsState];
		expect("a state saved without a context restores to none", nil);

		[NSGraphicsContext setCurrentContext: first];
		[NSGraphicsContext saveGraphicsState];
		[NSGraphicsContext setCurrentContext: nil];
		[NSGraphicsContext saveGraphicsState];
		[NSGraphicsContext setCurrentContext: second];
		[NSGraphicsContext restoreGraphicsState];
		expect("the inner restore gives back none", nil);
		[NSGraphicsContext restoreGraphicsState];
		expect("the outer restore gives back the first context", first);

		[NSGraphicsContext saveGraphicsState];
		[NSGraphicsContext setCurrentContext: second];
		[NSGraphicsContext restoreGraphicsState];
		expect("a context is given back over another one", first);
		[NSGraphicsContext setCurrentContext: nil];
	}
	printf("%d failed\n", failures);
	return failures != 0;
}
