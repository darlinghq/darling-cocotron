// Copyright (C) 2026 Lubos Dolezel
//
// Which main-menu key equivalents work during a modal session (documented AppKit behaviour): an item of the main
// menu stays usable only when its action lands in the modal window (or a sheet on it), that is its target is nil and
// the action resolves through that window's responder chain, or its target belongs to that window or returns YES
// from -worksWhenModal. Any other item does not fire, and the main window gets no key equivalent. Menus inside the
// modal window (pop up buttons) are not affected.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int gCount, gMainKeyEquivalents;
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

// The application delegate: the only receiver of -open:.
@interface Delegate : NSObject
- (void)open:(id)s;
@end
@implementation Delegate
- (void)open:(id)s { gCount++; }
@end

@interface ActionView : NSView
- (void)kill:(id)s;
@end
@implementation ActionView
- (BOOL)acceptsFirstResponder { return YES; }
- (void)kill:(id)s { gCount++; }
@end

@interface SpyView : NSView
@end
@implementation SpyView
- (BOOL)performKeyEquivalent:(NSEvent*)e { gMainKeyEquivalents++; return NO; }
@end

typedef enum { Press, Popup } Probe;

typedef struct {
	const char* name;
	NSString* key;
	id target;
	SEL action;
	BOOL autoenables, modal, firstResponder, sheet, mainWindow;
	Probe probe;
	int expected, expectedMain;
} Case;

static const Case* gCase;

@interface H : NSObject
- (void)press:(id)s;
- (void)openSheet:(id)s;
- (void)probePopup:(id)s;
- (void)stop:(id)s;
@end
@implementation H
static NSEvent* keyDown(void)
{
	return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:[gWin windowNumber] context:nil characters:gKey charactersIgnoringModifiers:gKey isARepeat:NO keyCode:0];
}
- (void)press:(id)s { [NSApp postEvent:keyDown() atStart:NO]; }
- (void)openSheet:(id)s
{
	NSWindow* sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 80) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
	[sheet setReleasedWhenClosed:NO];
	ActionView* v = [[ActionView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
	[[sheet contentView] addSubview:v];
	[sheet makeFirstResponder:v];
	[v release];
	[gWin beginSheet:sheet completionHandler:nil];
	[sheet makeKeyAndOrderFront:nil];
}
// Pop up buttons live in the modal window; their items target the cell and must stay enabled.
- (void)probePopup:(id)s
{
	for (NSView* v in [[gWin contentView] subviews]) {
		if ([v isKindOfClass:[NSPopUpButton class]]) {
			NSMenu* m = [(NSPopUpButton*)v menu];
			[m update];
			for (NSMenuItem* i in [m itemArray])
				if ([i isEnabled])
					gCount++;
		}
	}
}
- (void)stop:(id)s { [NSApp stopModal]; }
@end

static int run(const Case* c)
{
	gCase = c;
	NSMenu* main = [[NSMenu alloc] initWithTitle:@"Main"];
	NSMenuItem* top = [main addItemWithTitle:@"File" action:NULL keyEquivalent:@""];
	NSMenu* sub = [[NSMenu alloc] initWithTitle:@"File"];
	[sub setAutoenablesItems:c->autoenables];
	NSMenuItem* item = [sub addItemWithTitle:@"Item" action:c->action keyEquivalent:c->mainWindow ? @"" : c->key];
	[item setTarget:c->target];
	[item setEnabled:YES];
	[top setSubmenu:sub];
	[NSApp setMainMenu:main];

	NSWindow* mainWin = nil;
	if (c->mainWindow) {
		mainWin = [[NSWindow alloc] initWithContentRect:NSMakeRect(500, 500, 200, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
		[mainWin setReleasedWhenClosed:NO];
		SpyView* spy = [[SpyView alloc] initWithFrame:NSMakeRect(0, 0, 100, 50)];
		[mainWin setContentView:spy];
		[spy release];
		[mainWin makeKeyAndOrderFront:nil];
		[mainWin makeMainWindow];
	}

	// With a main window the modal window is a panel, which cannot become main, so the main window stays main.
	gWin = [[(c->mainWindow ? [NSPanel class] : [NSWindow class]) alloc] initWithContentRect:NSMakeRect(200, 200, 300, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
	[gWin setReleasedWhenClosed:NO];
	if (c->firstResponder) {
		ActionView* v = [[ActionView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
		[[gWin contentView] addSubview:v];
		[gWin makeFirstResponder:v];
		[v release];
	}
	if (c->probe == Popup) {
		NSPopUpButton* p = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(10, 10, 120, 24) pullsDown:NO];
		[p addItemsWithTitles:@[ @"One", @"Two" ]];
		[[gWin contentView] addSubview:p];
		[p release];
	}
	gKey = c->key;
	gCount = 0;
	gMainKeyEquivalents = 0;
	H* h = [H new];
	if (c->modal) {
		NSArray* modes = @[ NSModalPanelRunLoopMode, NSDefaultRunLoopMode ];
		if (c->sheet)
			[h performSelector:@selector(openSheet:) withObject:nil afterDelay:0.1 inModes:modes];
		[h performSelector:c->probe == Popup ? @selector(probePopup:) : @selector(press:) withObject:nil afterDelay:0.4 inModes:modes];
		[h performSelector:@selector(stop:) withObject:nil afterDelay:1.0 inModes:modes];
		[NSApp runModalForWindow:gWin];
		[NSObject cancelPreviousPerformRequestsWithTarget:h];
	} else {
		[gWin makeKeyAndOrderFront:nil];
		[NSApp sendEvent:keyDown()];
	}
	BOOL ok = gCount == c->expected && gMainKeyEquivalents == c->expectedMain;
	printf("%s %s: count %d (expected %d), main window key equivalents %d (expected %d)\n", ok ? "PASS" : "FAIL", c->name, gCount, c->expected, gMainKeyEquivalents, c->expectedMain);
	if ([gWin attachedSheet])
		[gWin endSheet:[gWin attachedSheet]];
	[gWin orderOut:nil];
	[mainWin orderOut:nil];
	[gWin release];
	[mainWin release];
	[h release];
	[NSApp setMainMenu:nil];
	[main release];
	[sub release];
	return ok ? 0 : 1;
}

int main(void)
{
	int failures = 0;
	@autoreleasepool {
		[NSApplication sharedApplication];
		[NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
		Counter* plain = [Counter new];
		Delegate* delegate = [Delegate new];
		ModalCounter* works = [ModalCounter new];
		const Case cases[] = {
			{ "(a) plain target under modal does not fire", @"o", plain, @selector(hit:), YES, YES, NO, NO, NO, Press, 0, 0 },
			{ "(b) plain target without modal fires", @"o", plain, @selector(hit:), YES, NO, NO, NO, NO, Press, 1, 0 },
			{ "(c) nil target resolved by modal first responder fires", @"k", nil, @selector(kill:), YES, YES, YES, NO, NO, Press, 1, 0 },
			{ "(d) target with worksWhenModal fires", @"o", works, @selector(hit:), YES, YES, NO, NO, NO, Press, 1, 0 },
			{ "(e1) nil target only the app delegate implements: not under modal", @"o", nil, @selector(open:), YES, YES, NO, NO, NO, Press, 0, 0 },
			{ "(e2) same without modal fires", @"o", nil, @selector(open:), YES, NO, NO, NO, NO, Press, 1, 0 },
			{ "(f) non-modal main window gets no key equivalent under modal (no menu item has the key)", @"z", plain, @selector(hit:), YES, YES, NO, NO, YES, Press, 0, 0 },
			{ "(g) pop up button items in the modal window stay enabled", @"o", plain, @selector(hit:), YES, YES, NO, NO, NO, Popup, 2, 0 },
			{ "(h) nil target resolved by a sheet's first responder fires", @"k", nil, @selector(kill:), YES, YES, NO, YES, NO, Press, 1, 0 },
			{ "(i) autoenablesItems NO with the app delegate target under modal", @"o", delegate, @selector(open:), NO, YES, NO, NO, NO, Press, 0, 0 },
		};
		for (size_t i = 0; i < sizeof cases / sizeof cases[0]; i++) {
			[NSApp setDelegate:cases[i].action == @selector(open:) ? delegate : nil];
			failures += run(&cases[i]);
		}
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	fflush(stdout);
	return failures ? 1 : 0;
}
