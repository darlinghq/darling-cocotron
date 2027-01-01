// Standalone regression test: Go to Folder with a package path in an NSOpenPanel.
// With treatsFilePackagesAsDirectories NO (the default) a package is one file to the panel, so Go to Folder
// shows its parent with the package selected and Return opens it; with YES it is entered like a folder; a plain
// folder is always entered. Inferred from the documented package semantics (treatsFilePackagesAsDirectories),
// not from a Mac probe of Go to Folder itself (unverified).
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures = 0;

#define CHECK(cond, msg)                                                       \
    do {                                                                       \
        int ok_ = (cond) ? 1 : 0;                                              \
        printf("%s line %d: %s\n", ok_ ? "ok" : "FAIL", __LINE__, (msg));      \
        fflush(stdout);                                                        \
        if (!ok_)                                                              \
            failures++;                                                        \
    } while (0)

@interface _NSSavePanelNavigation : NSObject
+ (_NSSavePanelNavigation *) navigationForPanel: (NSSavePanel *) panel;
- (void) panelWillShow;
- (void) showGoToFolderWithText: (NSString *) text;
@end

static void SpinRunLoop(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSEvent *ReturnKeyEvent(NSWindow *window) {
    NSString *ret = [NSString stringWithCharacters: (unichar[]){0x0D} length: 1];
    return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                        windowNumber: [window windowNumber] context: nil characters: ret
         charactersIgnoringModifiers: ret isARepeat: NO keyCode: 36];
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

static NSString *SelectedName(NSSavePanel *panel) {
    NSOutlineView *list = FindOutlineView([panel contentView]);
    NSInteger row = [list selectedRow];
    return row < 0 ? nil : [[list itemAtRow: row] lastPathComponent];
}

// Opens a fresh panel on `start`, types `path` in Go to Folder and presses Return in the sheet.
static NSSavePanel *GoToIn(NSSavePanel *panel, NSString *start, NSString *path, BOOL packagesAsFolders) {
    [panel setTreatsFilePackagesAsDirectories: packagesAsFolders];
    [panel setDirectory: start];
    _NSSavePanelNavigation *nav = [_NSSavePanelNavigation navigationForPanel: panel];
    [nav panelWillShow];
    [panel makeKeyAndOrderFront: nil];
    SpinRunLoop(0.2);
    [nav showGoToFolderWithText: path];
    SpinRunLoop(0.2);
    NSWindow *sheet = [panel attachedSheet];
    CHECK(sheet != nil, "Go to Folder sheet attached");
    if (sheet != nil) {
        [sheet sendEvent: ReturnKeyEvent(sheet)];
        SpinRunLoop(0.25);
        if ([panel attachedSheet] != nil) {
            [NSApp endSheet: sheet returnCode: NSCancelButton];
            SpinRunLoop(0.2);
        }
    }
    return panel;
}

static NSOpenPanel *GoTo(NSString *start, NSString *path, BOOL packagesAsFolders) {
    return (NSOpenPanel *) GoToIn([NSOpenPanel openPanel], start, path, packagesAsFolders);
}

static BOOL SamePath(NSString *a, NSString *b) {
    return [[a stringByResolvingSymlinksInPath] isEqualToString: [b stringByResolvingSymlinksInPath]];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [[NSTemporaryDirectory() stringByResolvingSymlinksInPath]
            stringByAppendingPathComponent: [NSString stringWithFormat: @"gotopkg-%d", getpid()]];
    NSString *parent = [root stringByAppendingPathComponent: @"parent"];
    NSString *package = [parent stringByAppendingPathComponent: @"Probe.bundle"];
    NSString *folder = [parent stringByAppendingPathComponent: @"plain"];
    [fm removeItemAtPath: root error: NULL];
    CHECK([fm createDirectoryAtPath: package withIntermediateDirectories: YES attributes: nil error: NULL], "create package");
    CHECK([fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL], "create folder");
    CHECK([@"x" writeToFile: [package stringByAppendingPathComponent: @"inside.txt"] atomically: NO
                   encoding: NSUTF8StringEncoding error: NULL], "create file in package");
    CHECK([[NSWorkspace sharedWorkspace] isFilePackageAtPath: package], "Probe.bundle is a package");

    // 1. Flag NO: the parent is shown with the package selected, and Return opens the package.
    NSOpenPanel *panel = GoTo(root, package, NO);
    CHECK(SamePath([panel directory], parent), "package path shows its parent folder");
    CHECK([SelectedName(panel) isEqualToString: @"Probe.bundle"], "package path selects the package");
    [panel sendEvent: ReturnKeyEvent(panel)];
    SpinRunLoop(0.25);
    NSArray *urls = [panel URLs];
    CHECK([urls count] == 1 && SamePath([[urls firstObject] path], package), "Return opens the package URL");
    [panel orderOut: nil];

    // 2. Flag YES: the package is entered like a folder.
    panel = GoTo(root, package, YES);
    CHECK(SamePath([panel directory], package), "with packages as folders the package is entered");
    [panel orderOut: nil];

    // 3. A plain folder is entered.
    panel = GoTo(root, folder, NO);
    CHECK(SamePath([panel directory], folder), "a plain folder is entered");
    [panel orderOut: nil];

    // 4. A save panel shares the sheet: it shows the parent, and as it cannot select a package nothing is selected.
    NSSavePanel *save = GoToIn([NSSavePanel savePanel], root, package, NO);
    CHECK(SamePath([save directory], parent) && SelectedName(save) == nil,
          "save panel: package path shows its parent with nothing selected");
    [save orderOut: nil];

    [fm removeItemAtPath: root error: NULL];
    [pool release];
    printf("%s (%d failures)\nrc=%d\n", failures ? "FAIL" : "PASS", failures, failures ? 1 : 0);
    fflush(stdout);
    return failures ? 1 : 0;
}
