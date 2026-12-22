// Standalone regression test for dismissing the NSSavePanel Go to Folder sheet
// on Escape while editing its path field, and for opening a symlinked folder.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures = 0;

#define CHECK(cond, msg)                                                       \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, (msg));            \
            failures++;                                                        \
        }                                                                      \
    } while (0)

@interface _NSSavePanelNavigation : NSObject
+ (_NSSavePanelNavigation *) navigationForPanel: (NSSavePanel *) panel;
- (void) panelWillShow;
- (void) showGoToFolderWithText: (NSString *) text;
@end

static void SpinRunLoop(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop]
            runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSEvent *EscapeKeyEvent(NSWindow *window) {
    NSString *esc = [NSString stringWithCharacters: (unichar[]){0x1B} length: 1];
    return [NSEvent keyEventWithType: NSKeyDown
                            location: NSZeroPoint
                       modifierFlags: 0
                           timestamp: 0
                        windowNumber: [window windowNumber]
                             context: nil
                          characters: esc
         charactersIgnoringModifiers: esc
                           isARepeat: NO
                             keyCode: 53];
}

static NSEvent *ReturnKeyEvent(NSWindow *window) {
    NSString *ret = [NSString stringWithCharacters: (unichar[]){0x0D} length: 1];
    return [NSEvent keyEventWithType: NSKeyDown
                            location: NSZeroPoint
                       modifierFlags: 0
                           timestamp: 0
                        windowNumber: [window windowNumber]
                             context: nil
                          characters: ret
         charactersIgnoringModifiers: ret
                           isARepeat: NO
                             keyCode: 36];
}

static NSButton *FindButtonTitled(NSView *root, NSString *title) {
    if ([root isKindOfClass: [NSButton class]] &&
        [[(NSButton *) root title] isEqualToString: title])
        return (NSButton *) root;
    for (NSView *sub in [root subviews]) {
        NSButton *found = FindButtonTitled(sub, title);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSOutlineView *FindOutlineView(NSView *root) {
    if ([root isKindOfClass: [NSOutlineView class]])
        return (NSOutlineView *) root;
    for (NSView *sub in [root subviews]) {
        NSOutlineView *found = FindOutlineView(sub);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSInteger RowNamed(NSOutlineView *list, NSString *name) {
    for (NSInteger i = 0; i < [list numberOfRows]; i++) {
        id item = [list itemAtRow: i];
        if ([[item lastPathComponent] isEqualToString: name])
            return i;
    }
    return -1;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *tmpRoot = [[NSTemporaryDirectory() stringByResolvingSymlinksInPath]
            stringByAppendingPathComponent:
                    [NSString stringWithFormat: @"gototest-%d", getpid()]];
    NSString *realDir = [tmpRoot stringByAppendingPathComponent: @"realdir"];
    NSString *probeFile = [realDir stringByAppendingPathComponent: @"probe.txt"];
    NSString *linkDir = [tmpRoot stringByAppendingPathComponent: @"linkdir"];

    [fm removeItemAtPath: tmpRoot error: NULL];
    CHECK([fm createDirectoryAtPath: realDir
                withIntermediateDirectories: YES
                                 attributes: nil
                                      error: NULL],
          "create realdir");
    CHECK([@"ok" writeToFile: probeFile
                  atomically: NO
                    encoding: NSUTF8StringEncoding
                       error: NULL],
          "create probe.txt");
    CHECK([fm createSymbolicLinkAtPath: linkDir
                   withDestinationPath: @"realdir"
                                 error: NULL],
          "create linkdir symlink");

    NSOpenPanel *panel = [NSOpenPanel openPanel];
    _NSSavePanelNavigation *nav = [_NSSavePanelNavigation navigationForPanel: panel];
    CHECK(nav != nil, "open panel has _NSSavePanelNavigation");
    if (nav != nil) {
        [panel setDirectory: tmpRoot];
        [nav panelWillShow];
        [panel makeKeyAndOrderFront: nil];
        SpinRunLoop(0.2);

        // 1. Escape while editing _goToField dismisses only the Go to Folder sheet.
        [nav showGoToFolderWithText: @"/tmp"];
        SpinRunLoop(0.2);

        NSWindow *sheet = [panel attachedSheet];
        CHECK(sheet != nil, "Go to Folder sheet attached");
        if (sheet != nil) {
            id fr = [sheet firstResponder];
            CHECK([fr isKindOfClass: [NSText class]] && [fr isFieldEditor],
                  "field editor is active before Escape");

            [sheet sendEvent: EscapeKeyEvent(sheet)];
            SpinRunLoop(0.25);

            CHECK([panel attachedSheet] == nil,
                  "Escape while editing dismisses Go to Folder sheet");
            CHECK([panel isVisible],
                  "Escape in Go to Folder sheet keeps parent panel open");

            // Clean up a stuck sheet on unpatched builds so the symlink check can still run.
            if ([panel attachedSheet] != nil) {
                [NSApp endSheet: sheet returnCode: NSCancelButton];
                SpinRunLoop(0.2);
            }
        }

        // 2. Return while editing confirms the Go to Folder sheet.
        [nav showGoToFolderWithText: realDir];
        SpinRunLoop(0.2);

        NSWindow *returnSheet = [panel attachedSheet];
        CHECK(returnSheet != nil, "Return test Go to Folder sheet attached");
        if (returnSheet != nil) {
            id fr = [returnSheet firstResponder];
            CHECK([fr isKindOfClass: [NSText class]] && [fr isFieldEditor],
                  "field editor is active before Return");

            [returnSheet sendEvent: ReturnKeyEvent(returnSheet)];
            SpinRunLoop(0.25);

            CHECK([panel attachedSheet] == nil,
                  "Return while editing confirms Go to Folder sheet");
            CHECK([[[panel directory] stringByStandardizingPath]
                          isEqualToString: [realDir stringByStandardizingPath]],
                  "Return in Go to Folder sheet sets the panel directory");

            if ([panel attachedSheet] != nil) {
                [NSApp endSheet: returnSheet returnCode: NSCancelButton];
                SpinRunLoop(0.2);
            }
        }

        // 3. Navigating to a symlinked directory populates the file list.
        [nav showGoToFolderWithText: linkDir];
        SpinRunLoop(0.2);

        NSWindow *sheet2 = [panel attachedSheet];
        CHECK(sheet2 != nil, "second Go to Folder sheet attached");
        if (sheet2 != nil) {
            NSButton *goButton = FindButtonTitled([sheet2 contentView], @"Go");
            CHECK(goButton != nil, "Go button found in sheet");
            if (goButton != nil)
                [goButton performClick: nil];
            SpinRunLoop(0.25);

            CHECK([panel attachedSheet] == nil, "Go button dismissed sheet");
            CHECK([[[panel directory] stringByResolvingSymlinksInPath]
                          isEqualToString: [realDir stringByResolvingSymlinksInPath]],
                  "panel directory resolves to realdir");

            NSOutlineView *list = FindOutlineView([panel contentView]);
            CHECK(list != nil, "panel has outline view");
            if (list != nil) {
                CHECK([list numberOfRows] >= 1,
                      "symlinked directory has at least one row");
                CHECK(RowNamed(list, @"probe.txt") >= 0,
                      "symlinked directory lists probe.txt");
            }
        }
    }

    [panel orderOut: nil];
    [panel close];
    [fm removeItemAtPath: tmpRoot error: NULL];
    [pool release];

    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
