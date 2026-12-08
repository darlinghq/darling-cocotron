// Requires a display server (calls beginModalSessionForWindow: / makeKeyAndOrderFront:).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expectTrue(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface SubclassApplication : NSApplication {
    BOOL _denyCustomViaUIItem;
}
@property BOOL denyCustomViaUIItem;
- (void) customAppAction: (id) sender;
@end

@implementation SubclassApplication
@synthesize denyCustomViaUIItem = _denyCustomViaUIItem;

- (void) customAppAction: (id) sender {
}

- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    if ([item action] == @selector(customAppAction:))
        return !_denyCustomViaUIItem;
    return [super validateUserInterfaceItem: item];
}
@end

@interface ModalTerminationWindow : NSWindow {
    BOOL _allowTermination;
}
@property BOOL allowTermination;
@end

@implementation ModalTerminationWindow
@synthesize allowTermination = _allowTermination;
- (BOOL) preventsApplicationTerminationWhenModal {
    return !_allowTermination;
}
@end

@interface DummyValidationItem : NSObject <NSValidatedUserInterfaceItem> {
    SEL _action;
    NSInteger _tag;
}
- (instancetype) initWithAction: (SEL) action;
@end

@implementation DummyValidationItem
- (instancetype) initWithAction: (SEL) action {
    if ((self = [super init])) {
        _action = action;
    }
    return self;
}
- (NSInteger) tag { return _tag; }
- (SEL) action { return _action; }
@end

int main(void) {
    @autoreleasepool {
        SubclassApplication *app = (SubclassApplication *) [SubclassApplication sharedApplication];

        expectTrue([NSApplication conformsToProtocol: @protocol(NSMenuItemValidation)],
                   "NSApplication conforms to NSMenuItemValidation");
        expectTrue([NSApplication conformsToProtocol: @protocol(NSUserInterfaceValidations)],
                   "NSApplication conforms to NSUserInterfaceValidations");

        NSMenuItem *terminateItem = [[[NSMenuItem alloc] initWithTitle: @"Quit"
                                                                action: @selector(terminate:)
                                                         keyEquivalent: @"q"] autorelease];
        expectTrue([app validateMenuItem: terminateItem],
                   "terminate: validates YES when no modal window is active");
        expectTrue([app validateUserInterfaceItem: terminateItem],
                   "validateUserInterfaceItem: validates terminate: YES");

        DummyValidationItem *uiTerminate = [[[DummyValidationItem alloc] initWithAction: @selector(terminate:)] autorelease];
        expectTrue([app validateUserInterfaceItem: uiTerminate],
                   "non-NSMenuItem NSValidatedUserInterfaceItem validates terminate: YES");

        NSMenuItem *nullActionItem = [[[NSMenuItem alloc] initWithTitle: @"None"
                                                                 action: NULL
                                                          keyEquivalent: @""] autorelease];
        expectTrue([app validateMenuItem: nullActionItem],
                   "NULL action validates YES");

        NSMenuItem *unknownItem = [[[NSMenuItem alloc] initWithTitle: @"Copy"
                                                              action: @selector(copy:)
                                                       keyEquivalent: @"c"] autorelease];
        expectTrue([app validateMenuItem: unknownItem],
                   "unimplemented selector validates YES");
        expectTrue([app validateMenuItem: (NSMenuItem *) nil],
                   "nil menu item validates YES");
        expectTrue([app validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) nil],
                   "nil UI item validates YES");

        NSMenuItem *hideItem = [[[NSMenuItem alloc] initWithTitle: @"Hide"
                                                           action: @selector(hide:)
                                                    keyEquivalent: @"h"] autorelease];
        NSMenuItem *unhideItem = [[[NSMenuItem alloc] initWithTitle: @"Show All"
                                                             action: @selector(unhide:)
                                                      keyEquivalent: @""] autorelease];
        // test_quirk_hide_validates_only_while_active: hide: follows isActive, unhide: validates YES in any state
        // (macOS 26.7.3 and 10.14.4: an inactive process gets hide: NO and unhide: YES, an active application YES and YES).
        expectTrue([app validateMenuItem: hideItem] == [app isActive], "hide: validates YES exactly while the application is active");
        expectTrue([app validateMenuItem: unhideItem], "unhide: validates YES");
        expectTrue([app validateUserInterfaceItem: hideItem] == [app isActive],
                   "validateUserInterfaceItem: gives the same answer for hide:");

        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Main"] autorelease];
        [menu setAutoenablesItems: YES];
        NSMenuItem *explicitTargetTerminate = [[[NSMenuItem alloc] initWithTitle: @"Quit"
                                                                          action: @selector(terminate:)
                                                                   keyEquivalent: @"q"] autorelease];
        [explicitTargetTerminate setTarget: app];
        NSMenuItem *nilTargetTerminate = [[[NSMenuItem alloc] initWithTitle: @"Quit Nil"
                                                                     action: @selector(terminate:)
                                                              keyEquivalent: @""] autorelease];
        NSMenuItem *customItem = [[[NSMenuItem alloc] initWithTitle: @"Custom"
                                                             action: @selector(customAppAction:)
                                                      keyEquivalent: @""] autorelease];
        [menu addItem: explicitTargetTerminate];
        [menu addItem: nilTargetTerminate];
        [menu addItem: customItem];
        [menu update];
        expectTrue([explicitTargetTerminate isEnabled] && [nilTargetTerminate isEnabled],
                   "NSMenu -update enables terminate: for explicit NSApp target and nil target");
        expectTrue([customItem isEnabled],
                   "NSMenu -update routes through validateMenuItem: to subclass validateUserInterfaceItem:");

        app.denyCustomViaUIItem = YES;
        [menu update];
        expectTrue(![customItem isEnabled],
                   "subclass validateUserInterfaceItem: disables item during NSMenu -update");

        ModalTerminationWindow *outerModal = [[[ModalTerminationWindow alloc]
                initWithContentRect: NSMakeRect(0, 0, 200, 100)
                          styleMask: NSWindowStyleMaskTitled
                            backing: NSBackingStoreBuffered
                              defer: NO] autorelease];
        outerModal.releasedWhenClosed = NO;
        ModalTerminationWindow *innerModal = [[[ModalTerminationWindow alloc]
                initWithContentRect: NSMakeRect(0, 0, 150, 80)
                          styleMask: NSWindowStyleMaskTitled
                            backing: NSBackingStoreBuffered
                              defer: NO] autorelease];
        innerModal.releasedWhenClosed = NO;

        NSModalSession outerSession = [app beginModalSessionForWindow: outerModal];
        [menu update];
        expectTrue([app validateMenuItem: terminateItem],
                   "terminate: validates YES while modal window is active");

        [app endModalSession: outerSession];
        [innerModal close];
        [outerModal close];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
