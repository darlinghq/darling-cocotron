// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A toolbar item with a custom view is not validated by the toolbar: its view decides whether it is enabled. An item whose view
// is a button with an action and no target stays enabled when no responder implements the action, and its target's
// validateToolbarItem: is not asked. A standard item (no view) whose action nobody implements is still disabled by
// -validateVisibleItems. An item whose autovalidates is NO is not validated by the toolbar, and autovalidates is YES for a new
// item. Source: the NSToolbarItem documentation (-validate: "If the toolbar item has a custom view, subclass and override this
// method"; NSToolbarItemValidation -validateToolbarItem: "is called only if the item isn't a custom view item"; autovalidates:
// items validate automatically unless it is set to NO).
// Not yet compared with macOS 26.7.3.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static int validatorCalls;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface Validator : NSObject <NSToolbarItemValidation>
@end

@implementation Validator
- (void) validatedAction: (id) sender {
}
- (BOOL) validateToolbarItem: (NSToolbarItem *) item {
    validatorCalls++;
    return NO;
}
@end

@interface Delegate : NSObject <NSToolbarDelegate> {
@public
    Validator *validator;
}
@end

@implementation Delegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"button", @"validated", @"standard", @"manual" ];
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarDefaultItemIdentifiers: toolbar];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier
    willBeInsertedIntoToolbar: (BOOL) flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
    [item setLabel: identifier];
    if ([identifier isEqualToString: @"button"]) {
        NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 40, 24)] autorelease];
        [button setTitle: @"Run"];
        [item setView: button];
        [item setAction: @selector(nobodyImplementsThis:)];
        [item setTarget: nil];
    } else if ([identifier isEqualToString: @"validated"]) {
        NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 40, 24)] autorelease];
        [item setView: button];
        [item setAction: @selector(validatedAction:)];
        [item setTarget: validator];
    } else {
        [item setAction: @selector(nobodyImplementsThis:)];
        if ([identifier isEqualToString: @"manual"])
            [item setAutovalidates: NO];
    }
    return item;
}
@end

// Stands in for an item in a keyed archive: it encodes only the autovalidates flag, or no key at all.
@interface ArchivedItem : NSObject <NSCoding> {
@public
    BOOL encodeKey;
}
@end
@implementation ArchivedItem
- (void) encodeWithCoder: (NSCoder *) coder {
    if (encodeKey)
        [coder encodeBool: NO forKey: @"NSToolbarItemAutovalidates"];
}
- (id) initWithCoder: (NSCoder *) coder {
    return [super init];
}
@end

static NSToolbarItem *decodedItem(BOOL encodeKey)
{
    ArchivedItem *stand = [[[ArchivedItem alloc] init] autorelease];
    stand->encodeKey = encodeKey;
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [archiver encodeObject: stand forKey: @"root"];
    [archiver finishEncoding];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
    [unarchiver setClass: [NSToolbarItem class] forClassName: @"ArchivedItem"];
    return [unarchiver decodeObjectForKey: @"root"];
}

static void spin(NSTimeInterval seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSToolbarItem *itemNamed(NSToolbar *toolbar, NSString *identifier)
{
    for (NSToolbarItem *item in [toolbar items])
        if ([[item itemIdentifier] isEqualToString: identifier])
            return item;
    return nil;
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    Delegate *delegate = [[Delegate alloc] init];
    delegate->validator = [[Validator alloc] init];
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"custom-view-validation"];
    [toolbar setDelegate: delegate];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 200)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setToolbar: toolbar];
    [window orderFront: nil];
    spin(1);

    NSToolbarItem *button = itemNamed(toolbar, @"button");
    NSToolbarItem *validated = itemNamed(toolbar, @"validated");
    NSToolbarItem *standard = itemNamed(toolbar, @"standard");
    NSToolbarItem *manual = itemNamed(toolbar, @"manual");
    expect(button != nil && validated != nil && standard != nil && manual != nil, "the four items exist");
    expect([standard autovalidates] && ![manual autovalidates], "a new item autovalidates unless it is set not to");
    expect([[toolbar visibleItems] containsObject: button] && [[toolbar visibleItems] containsObject: standard],
        "the items are visible");

    [toolbar validateVisibleItems];
    spin(0.5);
    [toolbar validateVisibleItems];
    expect([button isEnabled], "a custom view item whose action has no target and no responder stays enabled");
    expect([(NSButton *) [button view] isEnabled], "its view stays enabled");
    expect([validated isEnabled], "a custom view item with a target that validates NO stays enabled");
    expect(validatorCalls == 0, "the target's validateToolbarItem: is not asked for a custom view item");
    expect(![standard isEnabled], "a standard item whose action nobody implements is disabled");
    expect([manual isEnabled], "an item with autovalidates NO is not validated, so it stays enabled");

    expect([decodedItem(YES) autovalidates] == NO, "an item decoded with autovalidates NO does not autovalidate");
    expect([decodedItem(NO) autovalidates] == YES, "an item decoded from an archive without the key autovalidates");

    [window setToolbar: nil];
    [window release];
    [toolbar release];
    [delegate->validator release];
    [delegate release];
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    [pool release];
    return failures != 0;
}
