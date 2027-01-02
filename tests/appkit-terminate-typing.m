// Typing after a document has answered a quit is asked about again: while another document's question is open, and while
// the delegate has answered NSTerminateLater. Needs a window server (it makes windows, which it does not show). Prints
// PASS, or the failures with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
static NSMutableArray *events;

static void expect(NSString *label, NSString *wanted) {
    NSString *got = [events componentsJoinedByString: @","];

    if (![got isEqualToString: wanted]) {
        printf("FAIL %s: got \"%s\", wanted \"%s\"\n", [label UTF8String], [got UTF8String], [wanted UTF8String]);
        failures++;
    }
    [events removeAllObjects];
}

@interface Doc : NSDocument <NSTextViewDelegate> {
  @public
    NSString *name;
    NSTextView *text;
    BOOL refuses, defers;
    id asker;
    SEL askerSelector;
    void *askerInfo;
}
- (void) answerLater;
@end
@implementation Doc
- (NSUndoManager *) undoManagerForTextView: (NSTextView *) view { return [self undoManager]; }
// A "don't save" answer: the document may close and stays edited.
- (void) canCloseDocumentWithDelegate: delegate shouldCloseSelector: (SEL) selector contextInfo: (void *) info {
    [events addObject: [@"ask " stringByAppendingString: name]];
    asker = delegate;
    askerSelector = selector;
    askerInfo = info;
    if (!defers)
        [self answerLater];
}
- (void) answerLater {
    void (*answer)(id, SEL, id, BOOL, void *) = (void *) [asker methodForSelector: askerSelector];

    answer(asker, askerSelector, self, !refuses, askerInfo);
}
@end

@interface Delegate : NSObject <NSApplicationDelegate> {
  @public
    NSApplicationTerminateReply answer;
    Doc *typedInto;
}
@end
@implementation Delegate
- (NSApplicationTerminateReply) applicationShouldTerminate: (NSApplication *) app {
    [events addObject: @"shouldTerminate"];
    if (answer == NSTerminateLater)
        [self performSelector: @selector(reply)
                   withObject: nil
                   afterDelay: 0.1
                      inModes: [NSArray arrayWithObject: NSModalPanelRunLoopMode]];
    return answer;
}
- (void) reply {
    [events addObject: @"reply"];
    [typedInto->text insertText: @"z"];
    // Refusing the new question keeps the test running.
    typedInto->refuses = YES;
    [NSApp replyToApplicationShouldTerminate: YES];
}
- (void) applicationWillTerminate: (NSNotification *) note {
    printf("FAIL quit with unasked typing: %s\n", [[events componentsJoinedByString: @","] UTF8String]);
    fflush(stdout);
    _exit(1);
}
@end

static Doc *document(NSString *name) {
    Doc *doc = [[Doc alloc] init];
    NSRect frame = NSMakeRect(0, 0, 200, 100);
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: YES];

    doc->name = name;
    doc->text = [[NSTextView alloc] initWithFrame: frame];
    [doc->text setAllowsUndo: YES];
    [doc->text setDelegate: doc];
    [[window contentView] addSubview: doc->text];
    [doc addWindowController: [[[NSWindowController alloc] initWithWindow: window] autorelease]];
    [[NSDocumentController sharedDocumentController] addDocument: doc];
    return doc;
}

int main(void) {
    @autoreleasepool {
        alarm(60);
        setvbuf(stdout, NULL, _IONBF, 0);
        events = [[NSMutableArray alloc] init];
        [NSApplication sharedApplication];
        Delegate *delegate = [[Delegate alloc] init];
        [NSApp setDelegate: delegate];
        // Asked in the reverse order: a first.
        Doc *b = document(@"b"), *a = document(@"a");

        [a->text insertText: @"x"];
        // The default mode ends the event's undo group, which counts the change. The timer keeps the run loop running.
        [NSTimer scheduledTimerWithTimeInterval: 0.05 target: a selector: @selector(self) userInfo: nil repeats: NO];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
        if (![a isDocumentEdited]) {
            printf("FAIL typing was not counted\n");
            failures++;
        }

        // Typing that goes on after the answer, which would join the action before it.
        delegate->answer = NSTerminateCancel;
        b->defers = YES;
        [NSApp terminate: nil];
        [a->text insertText: @"y"];
        b->defers = NO;
        [b answerLater];
        expect(@"typing goes on", @"ask a,ask b,ask a,shouldTerminate");

        // Typing into a saved document during the wait, where no event group ends by itself.
        [a updateChangeCount: NSChangeCleared];
        delegate->answer = NSTerminateLater;
        delegate->typedInto = a;
        [NSApp terminate: nil];
        expect(@"typing during the wait", @"ask a,ask b,shouldTerminate,reply,ask a");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
