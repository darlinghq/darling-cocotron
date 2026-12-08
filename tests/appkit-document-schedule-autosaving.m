// Link with candidate AppKit; no windows are needed.
// https://developer.apple.com/documentation/appkit/nsdocument/scheduleautosaving()
// -scheduleAutosaving "schedules periodic autosaving for the purpose of crash protection". The default implementation
// "checks to see if autosaving is turned on" (NSDocumentController's autosavingDelay is above 0) "and, if so and if
// [self hasUnautosavedChanges] returns true, schedules an NSTimer to invoke [the autosave] in the future. If
// [self hasUnautosavedChanges] returns false it unschedules any previously scheduled timer. It takes care not to cause [the
// autosave] to be invoked before a previous invocation caused by it has finished. [...] You can override this method to
// control when exactly periodic autosaving happens. It is invoked by updateChangeCount(_:) and
// updateChangeCount(withToken:for:)."
// NSChangeAutosaved is a no-op and the discardable flag combines with a change type (GUESS for the flag).
// The autosave is observed through the public -autosaveWithImplicitCancellability:completionHandler: of a subclass.
#import <AppKit/NSDocument.h>
#import <AppKit/NSDocumentController.h>
#include <stdlib.h>

static int autosaves;
static int schedules;

static void expect(BOOL condition, NSString *message) {
    if (!condition) { NSLog(@"FAIL: %@", message); exit(1); }
}

@interface AutosaveDocument : NSDocument
@end
@implementation AutosaveDocument
- (void)autosaveWithImplicitCancellability:(BOOL)cancellable completionHandler:(void (^)(NSError *))handler {
    autosaves++;
    if (handler != nil)
        handler(nil);
}
@end

// Counts the calls of -scheduleAutosaving, and still schedules.
@interface CountingDocument : AutosaveDocument
@end
@implementation CountingDocument
- (void)scheduleAutosaving {
    schedules++;
    [super scheduleAutosaving];
}
@end

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void) {
    @autoreleasepool {
        NSDocumentController *controller = [NSDocumentController sharedDocumentController];
        AutosaveDocument *document = [AutosaveDocument new];
        expect([document respondsToSelector:@selector(scheduleAutosaving)], @"NSDocument answers -scheduleAutosaving");

        // Autosaving off (the default delay is 0): nothing is scheduled.
        expect([controller autosavingDelay] == 0, @"autosaving is off by default");
        [document updateChangeCount:NSChangeDone];
        spin(0.4);
        expect(autosaves == 0, @"no autosave while the delay is 0");

        // On: a change schedules one autosave, however many changes come before it.
        [controller setAutosavingDelay:0.2];
        [document updateChangeCount:NSChangeDone];
        [document updateChangeCount:NSChangeDone];
        [document scheduleAutosaving];
        [document scheduleAutosaving];
        expect(autosaves == 0, @"the autosave comes after the delay");
        spin(0.6);
        expect(autosaves == 1, @"one autosave for the changes made before it");

        // No unautosaved changes: a scheduled autosave is withdrawn.
        AutosaveDocument *undone = [AutosaveDocument new];
        autosaves = 0;
        [undone updateChangeCount:NSChangeDone];
        [undone updateChangeCount:NSChangeUndone];
        [undone scheduleAutosaving];
        spin(0.6);
        expect(autosaves == 0, @"an autosave scheduled for changes that were undone is withdrawn");

        // A document that was never changed schedules nothing when asked to.
        AutosaveDocument *clean = [AutosaveDocument new];
        [clean scheduleAutosaving];
        spin(0.6);
        expect(autosaves == 0, @"nothing is scheduled without changes");

        // The change count updates invoke -scheduleAutosaving; an override decides when to autosave.
        CountingDocument *counting = [CountingDocument new];
        schedules = 0;
        [counting updateChangeCount:NSChangeDone];
        expect(schedules == 1, @"-updateChangeCount: invokes -scheduleAutosaving");
        [counting updateChangeCountWithToken:[counting changeCountTokenForSaveOperation:NSSaveOperation]
                            forSaveOperation:NSSaveOperation];
        // The documentation says the token variant invokes it too. macOS 26.7.3 and 10.14.4 do so only when the autosaving
        // delay is 0 and a change was made before (one call), and not at all with a delay above 0 or without a prior change,
        // so only that it never invokes it twice is pinned here.
        expect(schedules >= 1 && schedules <= 2, @"-updateChangeCountWithToken:forSaveOperation: invokes -scheduleAutosaving at most once");
        spin(0.6);
        expect(autosaves == 0, @"saving cleared the change, so the autosave was withdrawn");
        // A report that the document was autosaved, or an autosave operation, schedules nothing more.
        AutosaveDocument *saved = [AutosaveDocument new];
        [controller setAutosavingDelay:0.2];
        autosaves = 0;
        [saved updateChangeCount:NSChangeDone];
        spin(0.6);
        expect(autosaves == 1, @"the change is autosaved");
        [saved updateChangeCount:NSChangeAutosaved];
        [saved updateChangeCountWithToken:[saved changeCountTokenForSaveOperation:NSAutosaveInPlaceOperation]
                         forSaveOperation:NSAutosaveInPlaceOperation];
        spin(0.6);
        expect(autosaves == 1, @"an autosave does not schedule the next one");

        // Autosaving turned off withdraws a scheduled autosave.
        AutosaveDocument *turnedOff = [AutosaveDocument new];
        autosaves = 0;
        [turnedOff updateChangeCount:NSChangeDone];
        [controller setAutosavingDelay:0];
        [turnedOff scheduleAutosaving];
        spin(0.6);
        expect(autosaves == 0, @"a delay of 0 withdraws the scheduled autosave");

        // The change types: NSChangeAutosaved leaves the document as it is, and the discardable flag combines with a type.
        AutosaveDocument *types = [AutosaveDocument new];
        [controller setAutosavingDelay:0];
        [types updateChangeCount:NSChangeAutosaved];
        expect(![types isDocumentEdited], @"NSChangeAutosaved changes nothing");
        [types updateChangeCount:NSChangeDone | NSChangeDiscardable];
        expect([types isDocumentEdited], @"NSChangeDone with the discardable flag is a change");
        [types updateChangeCount:NSChangeUndone | NSChangeDiscardable];
        expect(![types isDocumentEdited], @"NSChangeUndone with the discardable flag undoes it");
        expect(![[NSDocument class] autosavesInPlace], @"documents do not autosave in place by default");
        NSLog(@"PASS: -scheduleAutosaving schedules, withdraws and is invoked by the change count updates");
    }
    return 0;
}
