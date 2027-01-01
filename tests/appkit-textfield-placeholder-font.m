// Copyright (C) 2027 Lubos Dolezel
//
// Guest test: a string placeholder is drawn in the cell's font and alignment, where the same
// text as a value is drawn (observed on macOS 10.14.4). Needs a window server.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

@interface WhiteView : NSView
@end

@implementation WhiteView
- (void)drawRect:(NSRect)rect
{
	[[NSColor whiteColor] setFill];
	NSRectFill(rect);
}
@end

// Left and right edge of what the field draws on the white view.
static NSRange inkColumns(NSTextField *field)
{
	NSView *content = field.superview;
	NSBitmapImageRep *rep = [content bitmapImageRepForCachingDisplayInRect:content.bounds];
	[content cacheDisplayInRect:content.bounds toBitmapImageRep:rep];
	NSInteger first = rep.pixelsWide, last = -1;
	for (NSInteger y = 0; y < rep.pixelsHigh; y++) {
		for (NSInteger x = 0; x < rep.pixelsWide; x++) {
			NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
			if (c.redComponent < 0.9) {
				first = MIN(first, x);
				last = MAX(last, x);
			}
		}
	}
	return last < 0 ? NSMakeRange(0, 0) : NSMakeRange(first, last + 1 - first);
}

static void check(NSView *content, CGFloat size, NSTextAlignment alignment, const char *name)
{
	NSTextField *field = [[NSTextField alloc] initWithFrame:content.bounds];
	field.bordered = NO;
	field.bezeled = NO;
	field.drawsBackground = NO;
	field.font = [NSFont systemFontOfSize:size];
	field.alignment = alignment;
	[content addSubview:field];

	[field.cell setPlaceholderString:@"Search"];
	NSRange placeholder = inkColumns(field);
	field.stringValue = @"Search";
	NSRange value = inkColumns(field);
	// one pixel either way: the lighter colour loses faint edge pixels
	BOOL ok = value.length != 0 && labs((long) placeholder.location - (long) value.location) <= 1
		&& labs((long) NSMaxRange(placeholder) - (long) NSMaxRange(value)) <= 1;
	printf("%s: %s placeholder %s, value %s\n", ok ? "PASS" : "FAIL", name,
		NSStringFromRange(placeholder).UTF8String, NSStringFromRange(value).UTF8String);
	failures += !ok;
	[field removeFromSuperview];
	[field release];
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSRect bounds = NSMakeRect(0, 0, 200, 40);
		NSWindow *window = [[NSWindow alloc] initWithContentRect:bounds styleMask:NSWindowStyleMaskBorderless
			backing:NSBackingStoreBuffered defer:NO];
		window.contentView = [[[WhiteView alloc] initWithFrame:bounds] autorelease];
		check(window.contentView, 13, NSTextAlignmentLeft, "13 point");
		check(window.contentView, 24, NSTextAlignmentLeft, "24 point");
		check(window.contentView, 24, NSTextAlignmentCenter, "24 point centred");
	}
	return failures != 0;
}
