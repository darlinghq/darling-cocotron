// A save panel asks before it takes the name of an existing file or folder. Expected behaviour as observed on
// macOS 10.14.4: a sheet with Replace (Command-R) and Cancel (the default), a panel that stays up after Cancel,
// and panel:validateURL:error: only after Replace. The test works in a folder it creates in /tmp.
//
// Build: clang -fobjc-arc appkit-save-panel-replace-confirmation.m -framework AppKit -framework Foundation
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

@interface NSSavePanel (Confirming)
- (void) ok: (id) sender;
@end

static int failures;
static int validated;

static void expect(BOOL ok, NSString *what) {
    if (!ok) {
        printf("FAIL: %s\n", [what UTF8String]);
        failures++;
    }
}

@interface Delegate : NSObject <NSOpenSavePanelDelegate>
@end
@implementation Delegate
- (BOOL) panel: (id) sender validateURL: (NSURL *) url error: (NSError **) error {
    validated++;
    return YES;
}
@end

static void after(NSTimeInterval delay, void (^block)(void)) {
    NSTimer *timer = [NSTimer timerWithTimeInterval: delay repeats: NO block: ^(NSTimer *t) { block(); }];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSDefaultRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSModalPanelRunLoopMode];
}

static NSButton *buttonTitled(NSView *view, NSString *title) {
    if ([view isKindOfClass: [NSButton class]] && [[(NSButton *) view title] isEqual: title])
        return (NSButton *) view;
    for (NSView *subview in [view subviews]) {
        NSButton *button = buttonTitled(subview, title);
        if (button)
            return button;
    }
    return nil;
}

// Accepts the name, then answers the question with the button titled answer; nil: no question is expected.
static void run(NSString *directory, NSString *name, NSArray *types, NSString *answer, NSString *expected) {
    NSString *label = [NSString stringWithFormat: @"%@ %@", name, answer ? answer : @"(no question)"];
    NSSavePanel *panel = [NSSavePanel savePanel];
    Delegate *delegate = [Delegate new];
    __block BOOL asked = NO;
    [panel setDirectoryURL: [NSURL fileURLWithPath: directory]];
    [panel setNameFieldStringValue: name];
    [panel setAllowedFileTypes: types];
    [panel setDelegate: delegate];
    validated = 0;

    after(0.5, ^{ [panel ok: nil]; });
    after(1.5, ^{
        NSWindow *sheet = [panel attachedSheet];
        if (sheet == nil)
            return;
        asked = YES;
        expect(validated == 0, [label stringByAppendingString: @": validated before the answer"]);
        NSButton *cancel = buttonTitled([sheet contentView], @"Cancel");
        NSButton *replace = buttonTitled([sheet contentView], @"Replace");
        expect(cancel != nil && [sheet defaultButtonCell] == [cancel cell],
               [label stringByAppendingString: @": Cancel is not the default button"]);
        expect([[replace keyEquivalent] isEqual: @"r"] &&
                       [replace keyEquivalentModifierMask] == NSCommandKeyMask,
               [label stringByAppendingString: @": Replace is not Command-R"]);
        if (buttonTitled([sheet contentView], answer)) {
            [buttonTitled([sheet contentView], answer) performClick: nil];
        } else {
            // the keys that mean Cancel
            unichar character = [answer isEqual: @"Escape"] ? 0x1b : '\r';
            NSString *characters = [NSString stringWithCharacters: &character length: 1];
            [sheet sendEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0
                    timestamp: 0 windowNumber: [sheet windowNumber] context: nil characters: characters
                    charactersIgnoringModifiers: characters isARepeat: NO
                    keyCode: character == 0x1b ? 53 : 36]];
        }
    });
    __block BOOL stayed = NO;
    after(2.5, ^{
        if ([panel isVisible]) {
            stayed = YES;
            [panel cancel: nil];
        }
    });

    NSModalResponse response = [panel runModal];
    expect(asked == (answer != nil), [label stringByAppendingString: asked ? @": asked" : @": did not ask"]);
    BOOL replaced = answer == nil || [answer isEqual: @"Replace"];
    expect(stayed == !replaced, [label stringByAppendingString: @": panel up or closed wrongly"]);
    expect((response == NSModalResponseOK) == replaced, [label stringByAppendingString: @": wrong response"]);
    expect(validated == (replaced ? 1 : 0), [label stringByAppendingString: @": validation count"]);
    if (replaced)
        expect([[[panel URL] lastPathComponent] isEqual: expected], [label stringByAppendingString: @": name"]);
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
}

// The same for a panel that is itself a sheet.
static void runSheet(NSString *directory) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 700, 500)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    [window makeKeyAndOrderFront: nil];
    NSSavePanel *panel = [NSSavePanel savePanel];
    [panel setDirectoryURL: [NSURL fileURLWithPath: directory]];
    [panel setNameFieldStringValue: @"a.txt"];
    __block NSInteger response = -1;
    [panel beginSheetModalForWindow: window completionHandler: ^(NSModalResponse code) { response = code; }];
    after(0.5, ^{ [panel ok: nil]; });
    after(1.5, ^{ [buttonTitled([[panel attachedSheet] contentView], @"Replace") performClick: nil]; });
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 4];
    while (response == -1 && [end timeIntervalSinceNow] > 0)
        [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]
                              inMode: NSDefaultRunLoopMode dequeue: YES];
    expect(response == NSModalResponseOK && [window attachedSheet] == nil, @"panel as a sheet: not replaced");
    [window close];
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp activateIgnoringOtherApps: YES];

        char template[] = "/tmp/save-panel-replace.XXXXXX";
        if (!mkdtemp(template))
            return 2;
        NSString *directory = [NSString stringWithUTF8String: template];
        NSFileManager *manager = [NSFileManager defaultManager];
        [manager createDirectoryAtPath: [directory stringByAppendingPathComponent: @"folder"]
           withIntermediateDirectories: NO attributes: nil error: NULL];
        [[NSData data] writeToFile: [directory stringByAppendingPathComponent: @"a.txt"] atomically: NO];
        if (symlink("nowhere", [[directory stringByAppendingPathComponent: @"dangling.txt"] fileSystemRepresentation]) != 0)
            return 2;

        run(directory, @"a.txt", nil, @"Cancel", nil);
        run(directory, @"a.txt", nil, @"Replace", @"a.txt");
        run(directory, @"dangling.txt", nil, @"Cancel", nil);
        run(directory, @"dangling.txt", nil, @"Replace", @"dangling.txt");
        run(directory, @"a", @[ @"txt" ], @"Cancel", nil);
        run(directory, @"a", @[ @"txt" ], @"Replace", @"a.txt");
        run(directory, @"a.txt", nil, @"Return", nil);
        run(directory, @"a.txt", nil, @"Escape", nil);
        run(directory, @"folder", nil, @"Cancel", nil);
        run(directory, @"new.txt", nil, nil, @"new.txt");
        runSheet(directory);

        [manager removeItemAtPath: directory error: NULL];
        if (failures)
            printf("%d failures\n", failures);
        else
            printf("PASS\n");
    }
    return failures != 0;
}
