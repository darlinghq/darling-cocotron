// A button of an alert or alert panel whose title is empty is not shown and takes no room; NSGetAlertPanel() and its
// relatives show no button at all for a nil default title. It stays in -[NSAlert
// buttons]. A function that runs or begins a panel shows "OK" for a nil or empty default title all the same. Return
// and Escape do not reach a button that is not shown. Checked on macOS 10.14.4.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static void collect(NSView *view, NSMutableArray *titles) {
    if ([view isKindOfClass: [NSButton class]] && ![view isHidden])
        [titles addObject: [(NSButton *) view title]];
    for (NSView *child in [view subviews])
        collect(child, titles);
}

static NSString *shown(NSView *view) {
    NSMutableArray *titles = [NSMutableArray array];
    collect(view, titles);
    [titles sortUsingSelector: @selector(compare:)];
    return [titles componentsJoinedByString: @","];
}

static NSString *shownInAlert(NSAlert *alert) {
    [alert layout];
    return shown([[alert window] contentView]);
}

static NSString *shownInPanel(id panel) {
    NSString *titles = shown([panel contentView]);
    NSReleaseAlertPanel(panel);
    return titles;
}

@interface Looker : NSObject {
@public
    NSString *titles;
}
@end
@implementation Looker
- (void) look {
    titles = [shown([[NSApp modalWindow] contentView]) retain];
    [NSApp stopModal];
}
@end

static Looker *looker;

static NSString *lookWhileRunning(void) {
    [looker performSelector: @selector(look) withObject: nil afterDelay: 0.5
                    inModes: [NSArray arrayWithObjects: NSModalPanelRunLoopMode, NSDefaultRunLoopMode, nil]];
    return @"";
}

// The response a press of the key ends the modal session with, 0 when it goes on.
static NSInteger press(NSWindow *window, NSString *characters, unsigned short keyCode) {
    NSEvent *event = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
            windowNumber: [window windowNumber] context: nil characters: characters
            charactersIgnoringModifiers: characters isARepeat: NO keyCode: keyCode];
    NSModalSession session = [NSApp beginModalSessionForWindow: window];
    [NSApp runModalSession: session];
    [window makeKeyAndOrderFront: nil];
    if (![window performKeyEquivalent: event])
        [window sendEvent: event];
    NSModalResponse response = [NSApp runModalSession: session];
    [NSApp endModalSession: session];
    [window orderOut: nil];
    return response == NSModalResponseContinue ? 0 : response;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IONBF, 0);
    [NSApplication sharedApplication];

    NSAlert *alert = [NSAlert alertWithMessageText: @"t" defaultButton: @"OK" alternateButton: @""
                                       otherButton: @"Other" informativeTextWithFormat: @"m"];
    EXPECT([shownInAlert(alert) isEqualToString: @"OK,Other"]);
    EXPECT([[alert buttons] count] == 3);

    alert = [[[NSAlert alloc] init] autorelease];
    [alert addButtonWithTitle: @"OK"];
    [alert addButtonWithTitle: @""];
    EXPECT([shownInAlert(alert) isEqualToString: @"OK"]);
    EXPECT([[alert buttons] count] == 2);

    alert = [NSAlert alertWithMessageText: @"t" defaultButton: @"" alternateButton: nil otherButton: nil
                informativeTextWithFormat: @"m"];
    EXPECT([shownInAlert(alert) isEqualToString: @""]);

    EXPECT([shownInPanel(NSGetAlertPanel(@"t", @"m", @"OK", @"", @"")) isEqualToString: @"OK"]);
    EXPECT([shownInPanel(NSGetCriticalAlertPanel(@"t", @"m", @"OK", @"", @"Other")) isEqualToString: @"OK,Other"]);
    EXPECT([shownInPanel(NSGetAlertPanel(@"t", @"m", @"", nil, nil)) isEqualToString: @""]);
    EXPECT([shownInPanel(NSGetAlertPanel(@"t", @"m", nil, nil, nil)) isEqualToString: @""]);
    EXPECT([shownInPanel(NSGetInformationalAlertPanel(@"t", @"m", nil, nil, @"Other")) isEqualToString: @""]);
    EXPECT([shownInPanel(NSGetAlertPanel(@"t", @"m", nil, @"Alt", nil)) isEqualToString: @""]);
    EXPECT([shownInPanel(NSGetInformationalAlertPanel(@"t", @"m", @"OK", nil, @"Other")) isEqualToString: @"OK,Other"]);
    EXPECT([shownInPanel(NSGetCriticalAlertPanel(@"t", @"m", nil, nil, nil)) isEqualToString: @""]);

    looker = [[Looker alloc] init];
    lookWhileRunning();
    NSRunAlertPanel(@"t", @"m", nil, nil, nil);
    EXPECT([looker->titles isEqualToString: @"OK"]);
    lookWhileRunning();
    NSRunAlertPanel(@"t", @"m", @"", nil, @"Other");
    EXPECT([looker->titles isEqualToString: @"OK,Other"]);
    lookWhileRunning();
    NSRunCriticalAlertPanel(@"t", @"m", @"", @"", @"");
    EXPECT([looker->titles isEqualToString: @"OK"]);

    NSWindow *parent = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 300)
            styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
    [parent orderFront: nil];
    NSBeginAlertSheet(@"t", @"", @"", @"", parent, nil, NULL, NULL, NULL, @"m");
    NSWindow *sheet = [parent attachedSheet];
    EXPECT(sheet != nil);
    printf("sheet with empty titles: '%s'\n", [shown([sheet contentView]) UTF8String]);
    EXPECT([shown([sheet contentView]) isEqualToString: @"OK"]);
    [NSApp endSheet: sheet];
    [sheet orderOut: nil];

    // With a button that is shown, the keys work; with a hidden one they do nothing.
    id panel = NSGetAlertPanel(@"t", @"m", @"OK", @"", @"");
    EXPECT(press(panel, @"\r", 36) == NSAlertDefaultReturn);
    EXPECT(press(panel, @"\e", 53) == 0);
    panel = NSGetAlertPanel(@"t", @"m", @"", nil, nil);
    EXPECT(press(panel, @"\r", 36) == 0);
    EXPECT(press(panel, @"\e", 53) == 0);

    alert = [[[NSAlert alloc] init] autorelease];
    [alert addButtonWithTitle: @""];
    [alert addButtonWithTitle: @"Other"];
    [alert layout];
    EXPECT(press([alert window], @"\r", 36) == 0);
    EXPECT(press([alert window], @"\e", 53) == 0);

    alert = [[[NSAlert alloc] init] autorelease];
    [alert addButtonWithTitle: @"OK"];
    [[alert addButtonWithTitle: @""] setKeyEquivalent: @"\e"];
    [alert layout];
    EXPECT(press([alert window], @"\e", 53) == 0);
    EXPECT(press([alert window], @"\r", 36) == NSAlertFirstButtonReturn);

    if (failures == 0)
        puts("PASS");
    [pool drain];
    return failures != 0;
}
