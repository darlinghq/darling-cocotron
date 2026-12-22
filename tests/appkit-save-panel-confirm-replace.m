// Copyright (C) 2026 Lubos Dolezel
//
// The built-in NSSavePanel asks before it ends with OK for a name that is taken, after the allowed extension has
// been added: "taken" with type "txt" asks about taken.txt. Declining keeps the panel up, a second OK while the
// question is open does not ask twice, and cancelling the panel closes the question. A dangling symbolic link
// counts as taken. Run as a sheet, modally and modeless. Darling only: it reaches the question through
// -attachedSheet and the panel's OK through -ok:. Needs a display. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
static NSString *directory;
static NSInteger result;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL click(NSView *view, NSString *title) {
    if ([view isKindOfClass: [NSButton class]] && [[(NSButton *) view title] isEqualToString: title]) {
        [(NSButton *) view performClick: nil];
        return YES;
    }
    for (NSView *subview in [view subviews]) {
        if (click(subview, title))
            return YES;
    }
    return NO;
}

static void ok(NSSavePanel *panel, NSString *name) {
    [panel setNameFieldStringValue: name];
    [panel ok: nil];
}

@interface Script : NSObject
@end

@implementation Script
+ (void) run: (NSSavePanel *) panel {
    ok(panel, @"taken");
    NSWindow *question = [panel attachedSheet];
    CHECK(question != nil && result == -1);
    [panel ok: nil];
    CHECK([panel attachedSheet] == question);
    CHECK(click([question contentView], @"Cancel"));
    CHECK([panel attachedSheet] == nil && [panel isVisible] && result == -1);

    ok(panel, @"dangling.txt");
    CHECK([panel attachedSheet] != nil && result == -1);
    CHECK(click([[panel attachedSheet] contentView], @"Cancel"));

    ok(panel, @"taken");
    CHECK(click([[panel attachedSheet] contentView], @"Replace"));
}

+ (void) abort: (NSSavePanel *) panel {
    ok(panel, @"taken");
    CHECK([panel attachedSheet] != nil);
    [NSApp abortModal];
}
@end

static NSSavePanel *newPanel(void) {
    NSSavePanel *panel = [NSSavePanel savePanel];
    [panel setDirectoryURL: [NSURL fileURLWithPath: directory]];
    [panel setAllowedFileTypes: @[ @"txt" ]];
    result = -1;
    return panel;
}

static void expectReplaced(NSSavePanel *panel) {
    CHECK(result == NSModalResponseOK);
    CHECK([[[panel URL] lastPathComponent] isEqualToString: @"taken.txt"]);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        char temp[] = "/tmp/darling-save-replace-XXXXXX";
        if (!mkdtemp(temp))
            return 2;
        directory = [NSString stringWithUTF8String: temp];
        NSString *taken = [directory stringByAppendingPathComponent: @"taken.txt"];
        [@"old" writeToFile: taken atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        symlink("nowhere", [[directory stringByAppendingPathComponent: @"dangling.txt"] fileSystemRepresentation]);

        NSSavePanel *panel = newPanel();
        [Script performSelector: @selector(run:) withObject: panel afterDelay: 0.5
                        inModes: @[ NSModalPanelRunLoopMode, NSDefaultRunLoopMode ]];
        result = [panel runModal];
        expectReplaced(panel);

        // A modal loop stopped by the app closes an open question.
        panel = newPanel();
        [Script performSelector: @selector(abort:) withObject: panel afterDelay: 0.5
                        inModes: @[ NSModalPanelRunLoopMode, NSDefaultRunLoopMode ]];
        CHECK([panel runModal] == NSModalResponseAbort);
        CHECK([panel attachedSheet] == nil);

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 400)
                                                        styleMask: NSTitledWindowMask
                                                          backing: NSBackingStoreBuffered
                                                            defer: NO];
        [window makeKeyAndOrderFront: nil];
        panel = newPanel();
        [panel beginSheetModalForWindow: window completionHandler: ^(NSModalResponse r) { result = r; }];
        [Script run: panel];
        expectReplaced(panel);

        panel = newPanel();
        [panel beginWithCompletionHandler: ^(NSModalResponse r) { result = r; }];
        [Script run: panel];
        expectReplaced(panel);

        // A free name is not asked about; cancelling the panel closes an open question.
        panel = newPanel();
        [panel beginWithCompletionHandler: ^(NSModalResponse r) { result = r; }];
        ok(panel, @"free");
        CHECK([panel attachedSheet] == nil && result == NSModalResponseOK);
        panel = newPanel();
        [panel beginWithCompletionHandler: ^(NSModalResponse r) { result = r; }];
        ok(panel, @"taken");
        [panel cancel: nil];
        CHECK([panel attachedSheet] == nil && result == NSModalResponseCancel);

        [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}
