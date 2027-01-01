// -[NSApplication terminate:] with documents: they are asked whether they may close, then the delegate is asked, and
// they close only when the application quits. No window or panel is shown. Prints PASS, or the failures with a
// non-zero status.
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

// A window controller and its window in one, with a sheet up.
@interface Sheeted : NSObject
@end
@implementation Sheeted
- (BOOL) isWindowLoaded { return YES; }
- (id) window { return self; }
- (BOOL) isVisible { return YES; }
- (BOOL) isMiniaturized { return NO; }
- (id) attachedSheet { return self; }
- (void) makeKeyAndOrderFront: (id) sender { [events addObject: @"front"]; }
@end

@interface Doc : NSDocument {
  @public
    NSString *name;
    BOOL refuses, sheeted, defers;
    // The question a deferring document has not answered yet, as one with a sheet up.
    id asker;
    SEL askerSelector;
    void *askerInfo;
}
- (void) answerLater;
@end
@implementation Doc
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
- (NSArray *) windowControllers {
    return sheeted ? [NSArray arrayWithObject: [[[Sheeted alloc] init] autorelease]] : [NSArray array];
}
- (void) close {
    [events addObject: [@"close " stringByAppendingString: name]];
    [super close];
}
@end

@interface Delegate : NSObject <NSApplicationDelegate> {
  @public
    NSApplicationTerminateReply answer;
    BOOL laterReply, raises;
    Doc *editWhileWaiting;
}
@end
@implementation Delegate
- (NSApplicationTerminateReply) applicationShouldTerminate: (NSApplication *) app {
    [events addObject: @"shouldTerminate"];
    if (raises)
        [NSException raise: NSGenericException format: @"from the delegate"];
    if (answer == NSTerminateLater)
        [self performSelector: @selector(reply)
                   withObject: nil
                   afterDelay: 0.1
                      inModes: [NSArray arrayWithObject: NSModalPanelRunLoopMode]];
    return answer;
}
- (void) reply {
    [events addObject: @"reply"];
    // A second request while the first one waits.
    [NSApp terminate: nil];
    [editWhileWaiting updateChangeCount: NSChangeDone];
    [NSApp replyToApplicationShouldTerminate: laterReply];
}
- (void) applicationWillTerminate: (NSNotification *) note {
    [events addObject: @"willTerminate"];
    expect(@"quit", @"ask b,ask a,shouldTerminate,reply,ask a,close a,close b,willTerminate");
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    fflush(stdout);
    _exit(failures != 0);
}
- (void) controller: (NSDocumentController *) controller didReview: (BOOL) all contextInfo: (void *) info {
    [events addObject: all ? @"reviewed YES" : @"reviewed NO"];
}
@end

static void review(NSDocumentController *controller, Delegate *delegate) {
    [controller reviewUnsavedDocumentsWithAlertTitle: nil
                                         cancellable: YES
                                            delegate: delegate
                                didReviewAllSelector: @selector(controller:didReview:contextInfo:)
                                         contextInfo: NULL];
}

int main(void) {
    @autoreleasepool {
        alarm(60);
        setvbuf(stdout, NULL, _IONBF, 0);
        events = [[NSMutableArray alloc] init];
        [NSApplication sharedApplication];
        Delegate *delegate = [[Delegate alloc] init];
        [NSApp setDelegate: delegate];
        NSDocumentController *controller = [NSDocumentController sharedDocumentController];

        Doc *a = [[Doc alloc] init], *b = [[Doc alloc] init];
        a->name = @"a";
        b->name = @"b";
        [controller addDocument: a];
        [controller addDocument: b];
        [a updateChangeCount: NSChangeDone];
        [b updateChangeCount: NSChangeDone];

        // The last document asked refuses: the one before it stays open, and the delegate is not asked.
        delegate->answer = NSTerminateNow;
        a->refuses = YES;
        [NSApp terminate: nil];
        expect(@"a document cancels", @"ask b,ask a");
        a->refuses = NO;

        b->sheeted = YES;
        [NSApp terminate: nil];
        expect(@"sheet up", @"front");
        b->sheeted = NO;

        delegate->answer = NSTerminateCancel;
        [NSApp terminate: nil];
        expect(@"delegate cancels", @"ask b,ask a,shouldTerminate");

        // Actions in a group that stays open are never counted: asked once, and the answer holds.
        NSUndoManager *undoManager = [a undoManager];
        [undoManager setGroupsByEvent: NO];
        [undoManager beginUndoGrouping];
        [undoManager registerUndoWithTarget: a selector: @selector(self) object: nil];
        [NSApp terminate: nil];
        expect(@"held undo group", @"ask b,ask a,shouldTerminate");
        [undoManager endUndoGrouping];
        [undoManager setGroupsByEvent: YES];

        delegate->answer = NSTerminateLater;
        delegate->laterReply = NO;
        [NSApp terminate: nil];
        expect(@"later, NO", @"ask b,ask a,shouldTerminate,reply");

        // b answers and is changed while a's question is open: after "don't save", then after being saved. It is
        // asked again, before the delegate is.
        delegate->answer = NSTerminateCancel;
        a->defers = YES;
        [NSApp terminate: nil];
        [b updateChangeCount: NSChangeDone];
        a->defers = NO;
        [a answerLater];
        expect(@"changed after its answer", @"ask b,ask a,ask b,shouldTerminate");
        [b updateChangeCount: NSChangeCleared];
        a->defers = YES;
        [NSApp terminate: nil];
        [b updateChangeCount: NSChangeDone];
        a->defers = NO;
        [a answerLater];
        expect(@"clean at its answer, then changed", @"ask b,ask a,ask b,shouldTerminate");

        // A question that is never answered does not block the next request, and its late answer does nothing.
        a->defers = YES;
        [NSApp terminate: nil];
        void *unanswered = a->askerInfo;
        a->defers = NO;
        [NSApp terminate: nil];
        expect(@"asked anew", @"ask b,ask a,ask b,ask a,shouldTerminate");
        a->askerInfo = unanswered;
        [a answerLater];
        expect(@"late answer", @"");

        // An exception after the request returned does not leave it pending.
        delegate->raises = YES;
        a->defers = YES;
        [NSApp terminate: nil];
        a->defers = NO;
        @try {
            [a answerLater];
        } @catch (NSException *exception) {
            [events addObject: @"raised"];
        }
        delegate->raises = NO;
        [NSApp terminate: nil];
        expect(@"after an exception", @"ask b,ask a,shouldTerminate,raised,ask b,ask a,shouldTerminate");

        // Last of the cancelled ones: it uses the selector that did not exist before.
        review(controller, delegate);
        expect(@"review", @"ask b,ask a,reviewed YES");
        a->refuses = YES;
        review(controller, delegate);
        expect(@"review refused", @"ask b,ask a,reviewed NO");
        a->refuses = NO;
        [controller removeDocument: a];
        [controller removeDocument: b];
        review(controller, delegate);
        expect(@"review without documents", @"reviewed YES");
        [controller addDocument: a];
        [controller addDocument: b];

        // a is saved by now and then edited while the delegate makes up its mind: it is asked again.
        [a updateChangeCount: NSChangeCleared];
        delegate->answer = NSTerminateLater;
        delegate->editWhileWaiting = a;
        delegate->laterReply = YES;
        if ([[controller documents] count] != 2) {
            printf("FAIL documents were closed\n");
            failures++;
        }
        [NSApp terminate: nil];
        printf("FAIL still running: %s\n", [[events componentsJoinedByString: @","] UTF8String]);
    }
    return 1;
}
