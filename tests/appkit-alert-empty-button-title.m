// A button of an alert or alert panel whose title is empty is not shown and takes no room. It stays in -[NSAlert
// buttons]. Checked on macOS 10.14.4.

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

    if (failures == 0)
        puts("PASS");
    [pool drain];
    return failures != 0;
}
