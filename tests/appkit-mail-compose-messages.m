// Copyright (C) 2026 Lubos Dolezel
//
// Messages that Mail sends to AppKit while it makes the window of a new message. Their meaning is inferred from the
// names: each value set is answered again. The values of a new object are Darling's and were not compared with macOS.
// Prints PASS or FAIL lines; exit status 0 when all pass.

#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSWindow (MailSPI)
- (id)inspectorBar;
- (void)setInspectorBar:(id)bar;
- (BOOL)_canJoinActiveFullScreenSpace;
@end
@interface NSObject (InspectorBarSPI)
- (BOOL)isVisible;
- (void)setVisible:(BOOL)flag;
@end
@interface NSButton (MailSPI)
- (id)representedObject;
- (void)setRepresentedObject:(id)object;
- (BOOL)isGuarded;
- (void)setGuarded:(BOOL)flag;
@end
@interface NSSegmentedControl (MailSPI)
- (NSString *)accessibilityIdentifierForSegment:(NSInteger)segment;
- (void)setAccessibilityIdentifier:(NSString *)identifier forSegment:(NSInteger)segment;
@end

static BOOL barDeallocated;
@interface TestBar : NSObject
@end
@implementation TestBar
- (void)dealloc { barDeallocated = YES; [super dealloc]; }
@end

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 150)
		                                               styleMask:NSWindowStyleMaskTitled
		                                                 backing:NSBackingStoreBuffered
		                                                   defer:NO];
		TestBar *bar = [[TestBar alloc] init];
		@autoreleasepool {
			CHECK([window inspectorBar] == nil);
			[window setInspectorBar:bar];
			[bar release];
			CHECK(!barDeallocated && [window inspectorBar] == bar);
			[window setInspectorBar:bar];
			CHECK(!barDeallocated && [window inspectorBar] == bar);
			CHECK(![window _canJoinActiveFullScreenSpace]);
			[window setInspectorBar:nil];
			CHECK([window inspectorBar] == nil);
		}
		CHECK(barDeallocated);

		// A window that goes away lets go of its bar.
		barDeallocated = NO;
		@autoreleasepool {
			TestBar *last = [[TestBar alloc] init];
			[window setInspectorBar:last];
			[last release];
			[window release];
		}
		// NSApplication keeps its windows until it looks for released ones between events.
		NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
		while (!barDeallocated && [deadline timeIntervalSinceNow] > 0) {
			@autoreleasepool {
				[NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]
				                      inMode:NSDefaultRunLoopMode dequeue:YES];
			}
		}
		CHECK(barDeallocated);

		id inspector = [[[NSClassFromString(@"NSInspectorBar") alloc] init] autorelease];
		CHECK(inspector != nil && ![inspector isVisible]);
		[inspector setVisible:YES];
		CHECK([inspector isVisible]);

		NSButton *button = [[[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)] autorelease];
		CHECK([button representedObject] == nil && ![button isGuarded]);
		[button setRepresentedObject:@"object"];
		[button setGuarded:YES];
		CHECK([[button representedObject] isEqual:@"object"] && [[[button cell] representedObject] isEqual:@"object"]);
		CHECK([button isGuarded]);

		NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)] autorelease];
		field.allowsCharacterPickerTouchBarItem = YES;
		CHECK(field.allowsCharacterPickerTouchBarItem);
		field.allowsCharacterPickerTouchBarItem = NO;
		CHECK(!field.allowsCharacterPickerTouchBarItem);

		NSSegmentedControl *control = [[[NSSegmentedControl alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)] autorelease];
		control.segmentCount = 2;
		[control setAccessibilityIdentifier:@"second" forSegment:1];
		CHECK([control accessibilityIdentifierForSegment:0] == nil);
		CHECK([[control accessibilityIdentifierForSegment:1] isEqual:@"second"]);
	}
	printf(failures ? "FAILED\n" : "PASS\n");
	return failures != 0;
}
