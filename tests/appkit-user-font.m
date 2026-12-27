// Copyright (C) 2026 Lubos Dolezel
//
// The user font, the fixed pitch user font and the user defaults that replace them, as observed on macOS 10.14.4 and
// 27.3 (see the QUIRK comments in NSFont.m).
#import <AppKit/AppKit.h>
#include <stdio.h>

extern uint32_t dyld_get_program_sdk_version(void);

static int failures;

static void checkFont(const char *what, NSFont *font, NSString *name, CGFloat size) {
	BOOL ok = font != nil && (name == nil || [[font fontName] isEqualToString: name]) && [font pointSize] == size;
	printf("%s: %s is %s %g\n", ok ? "PASS" : "FAIL", what, [[font fontName] UTF8String], [font pointSize]);
	failures += !ok;
}

static void defaults(NSDictionary *values) {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d removeVolatileDomainForName: NSArgumentDomain];
	[d setVolatileDomain: values forName: NSArgumentDomain];
}

static NSTextView *textView(void) {
	return [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
}

int main(void) {
	@autoreleasepool {
		[NSApplication sharedApplication];
		defaults(@{});
		checkFont("userFontOfSize:0", [NSFont userFontOfSize: 0], @"Helvetica", 12);
		checkFont("userFontOfSize:-1", [NSFont userFontOfSize: -1], @"Helvetica", 12);
		checkFont("userFontOfSize:9", [NSFont userFontOfSize: 9], @"Helvetica", 9);
		checkFont("userFontOfSize:13", [NSFont userFontOfSize: 13], @"Helvetica", 13);
		BOOL menlo = dyld_get_program_sdk_version() >= 0x000a0800;
		checkFont("userFixedPitchFontOfSize:0", [NSFont userFixedPitchFontOfSize: 0], nil, menlo ? 11 : 10);
		checkFont("userFixedPitchFontOfSize:12", [NSFont userFixedPitchFontOfSize: 12], nil, 12);
		NSTextView *view = textView();
		checkFont("typing font of a new text view", [[view typingAttributes] objectForKey: NSFontAttributeName],
		      @"Helvetica", 12);

		defaults(@{ @"NSFont": @"Times-Roman", @"NSFontSize": @"17", @"NSFixedPitchFont": @"Courier-Bold",
		            @"NSFixedPitchFontSize": @"14" });
		checkFont("userFontOfSize:0 with the defaults set", [NSFont userFontOfSize: 0], @"Times-Roman", 17);
		checkFont("userFontOfSize:9 with the defaults set", [NSFont userFontOfSize: 9], @"Times-Roman", 9);
		checkFont("userFixedPitchFontOfSize:0 with the defaults set", [NSFont userFixedPitchFontOfSize: 0], nil, 14);
		checkFont("userFixedPitchFontOfSize:12 with the defaults set", [NSFont userFixedPitchFontOfSize: 12], nil, 12);
		checkFont("typing font with the defaults set", [[textView() typingAttributes] objectForKey: NSFontAttributeName],
		      @"Times-Roman", 17);

		defaults(@{ @"NSFont": @"NoSuchFontAnywhere" });
		checkFont("userFontOfSize:0 with a name of no font", [NSFont userFontOfSize: 0], @"Helvetica", 12);
		defaults(@{});
	}
	printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
	return failures != 0;
}
