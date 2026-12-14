// Copyright (C) 2026 Lubos Dolezel
//
// Which main-menu key equivalents work during a modal session (documented AppKit behaviour): an item stays
// usable only when its action lands in the modal window, that is its target is nil and the action resolves
// through the modal window's responder chain, or its target returns YES from -worksWhenModal. Any other item
// does not fire, and the main window gets no key equivalent.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int gCount;
static NSWindow* gWin;
static NSString* gKey;

@interface Counter : NSObject
- (void)hit:(id)s;
@end
@implementation Counter
- (void)hit:(id)s { gCount++; }
@end

@interface ModalCounter : Counter
@end
@implementation ModalCounter
- (BOOL)worksWhenModal { return YES; }
@end

@interface ActionView : NSView
- (void)kill:(id)s;
@end
@implementation ActionView
- (BOOL)acceptsFirstResponder { return YES; }
- (void)kill:(id)s { gCount++; }
@end

@interface H : NSObject
- (void)press:(id)s;
- (void)stop:(id)s;
@end
@implementation H
static NSEvent* keyDown(void)
{
	return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:[gWin windowNumber] context:nil characters:gKey charactersIgnoringModifiers:gKey isARepeat:NO keyCode:0];
}
- (void)press:(id)s { [NSApp postEvent:keyDown() atStart:NO]; }
- (void)stop:(id)s { [NSApp stopModal]; }
@end

static int run(const char* name, NSString* key, id target, SEL action, BOOL firstResponder, BOOL modal, int expected)
{
	NSMenu* main = [[NSMenu alloc] initWithTitle:@"Main"];
	NSMenuItem* top = [main addItemWithTitle:@"File" action:NULL keyEquivalent:@""];
	NSMenu* sub = [[NSMenu alloc] initWithTitle:@"File"];
	NSMenuItem* item = [sub addItemWithTitle:@"Item" action:action keyEquivalent:key];
	[item setTarget:target];
	[top setSubmenu:sub];
	[NSApp setMainMenu:main];

	gWin = [[NSWindow alloc] initWithContentRect:NSMakeRect(200, 200, 300, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
	[gWin setReleasedWhenClosed:NO];
	if (firstResponder) {
		ActionView* v = [[ActionView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
		[[gWin contentView] addSubview:v];
		[gWin makeFirstResponder:v];
	}
	gKey = key;
	gCount = 0;
	H* h = [H new];
	if (modal) {
		NSArray* modes = @[ NSModalPanelRunLoopMode, NSDefaultRunLoopMode ];
		[h performSelector:@selector(press:) withObject:nil afterDelay:0.3 inModes:modes];
		[h performSelector:@selector(stop:) withObject:nil afterDelay:1.0 inModes:modes];
		[NSApp runModalForWindow:gWin];
		[NSObject cancelPreviousPerformRequestsWithTarget:h];
	} else {
		[gWin makeKeyAndOrderFront:nil];
		[NSApp sendEvent:keyDown()];
	}
	BOOL ok = gCount == expected;
	printf("%s %s: count %d (expected %d)\n", ok ? "PASS" : "FAIL", name, gCount, expected);
	[gWin orderOut:nil];
	return ok ? 0 : 1;
}

int main(void)
{
	int failures = 0;
	@autoreleasepool {
		[NSApplication sharedApplication];
		[NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
		Counter* plain = [Counter new];
		failures += run("(a) plain target under modal does not fire", @"o", plain, @selector(hit:), NO, YES, 0);
		failures += run("(b) plain target without modal fires", @"o", plain, @selector(hit:), NO, NO, 1);
		failures += run("(c) nil target resolved by modal first responder fires", @"k", nil, @selector(kill:), YES, YES, 1);
		failures += run("(d) target with worksWhenModal fires", @"o", [ModalCounter new], @selector(hit:), NO, YES, 1);
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	fflush(stdout);
	return failures ? 1 : 0;
}
