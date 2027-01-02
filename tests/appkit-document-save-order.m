// Copyright (C) 2027 Lubos Dolezel
// guest test: how the activities of an NSDocument, the access to its file and its saves wait for each other, and
// which method calls which. The expected order was observed on macOS 10.14.4, 26.7.3 and 27.3. Where Darling
// does something else on purpose the check says so.
// Build: clang -framework AppKit appkit-document-save-order.m
// https://developer.apple.com/documentation/appkit/nsdocument/performactivity(withsynchronouswaiting:using:)
// https://developer.apple.com/documentation/appkit/nsdocument/performasynchronousfileaccess(_:)
// https://developer.apple.com/documentation/appkit/nsdocument/canasynchronouslywrite(to:oftype:for:)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

// Some checks are about what Darling does on purpose where macOS hangs, loses changes or ends the process. They are
// left out of a run there.
static BOOL onDarling(void) {
    return access("/usr/libexec/darling", F_OK) == 0;
}

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static NSString *const Type = @"public.plain-text";
static NSMutableString *journal;
static NSURL *folder;

static void note(NSString *what) {
    @synchronized(journal) {
        if ([journal length] != 0)
            [journal appendString: @" "];
        [journal appendString: what];
    }
}

static BOOL journalIs(NSString *expected) {
    BOOL same;
    @synchronized(journal) {
        same = [journal isEqualToString: expected];
        if (!same)
            fprintf(stderr, "  expected \"%s\"\n  but got  \"%s\"\n", [expected UTF8String], [journal UTF8String]);
        [journal setString: @""];
    }
    return same;
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

// Waits for it: a save takes longer on some hosts than on others.
static BOOL becomes(NSString *expected) {
    for (int i = 0; i < 200; i++) {
        @synchronized(journal) {
            if ([journal length] >= [expected length])
                break;
        }
        spin(.05);
    }
    // For what must not come.
    spin(.1);
    return journalIs(expected);
}

static void later(NSTimeInterval seconds, void (^block)(void)) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t) (seconds * NSEC_PER_SEC)),
                   dispatch_get_global_queue(0, 0), block);
}

@interface Plain : NSDocument {
@public
    NSString *text;
    BOOL journals;
}
@end

@implementation Plain
+ (BOOL) autosavesInPlace { return NO; }
- (NSData *) dataOfType: (NSString *) type error: (NSError **) error {
    return [text dataUsingEncoding: NSUTF8StringEncoding];
}
- (BOOL) readFromData: (NSData *) data ofType: (NSString *) type error: (NSError **) error {
    [text release];
    text = [[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding];
    return YES;
}
- (BOOL) writeSafelyToURL: (NSURL *) url ofType: (NSString *) type forSaveOperation: (NSSaveOperationType) operation
                    error: (NSError **) error {
    if (journals)
        note([NSThread isMainThread] ? @"writeSafely" : @"writeSafely(background)");
    return [super writeSafelyToURL: url ofType: type forSaveOperation: operation error: error];
}
- (BOOL) presentError: (NSError *) error {
    note([NSString stringWithFormat: @"present:%ld", (long) [error code]]);
    return NO;
}
- (void) document: (NSDocument *) document didSave: (BOOL) saved info: (void *) info {
    note(saved ? @"saved" : @"notSaved");
}
- (void) document: (NSDocument *) document shouldClose: (BOOL) close info: (void *) info {
    note(close ? @"mayClose" : @"mayNotClose");
}
- (void) dealloc {
    CHECK([NSThread isMainThread]);
    [text release];
    [super dealloc];
}
@end

@interface NewSave : Plain
@end
@implementation NewSave
- (void) saveToURL: (NSURL *) url ofType: (NSString *) type forSaveOperation: (NSSaveOperationType) operation
 completionHandler: (void (^)(NSError *)) handler {
    if (journals)
        note(@"saveWithHandler");
    [super saveToURL: url ofType: type forSaveOperation: operation completionHandler: handler];
}
- (BOOL) saveToURL: (NSURL *) url ofType: (NSString *) type forSaveOperation: (NSSaveOperationType) operation
             error: (NSError **) error {
    note(@"saveWithError");
    return [super saveToURL: url ofType: type forSaveOperation: operation error: error];
}
@end

@interface InPlace : Plain
@end
@implementation InPlace
+ (BOOL) autosavesInPlace { return YES; }
@end

@interface OldSave : Plain
@end
@implementation OldSave
- (BOOL) canAsynchronouslyWriteToURL: (NSURL *) url ofType: (NSString *) type
                    forSaveOperation: (NSSaveOperationType) operation { return YES; }
- (BOOL) saveToURL: (NSURL *) url ofType: (NSString *) type forSaveOperation: (NSSaveOperationType) operation
             error: (NSError **) error {
    note(@"saveWithError");
    return [super saveToURL: url ofType: type forSaveOperation: operation error: error];
}
@end

// Writes in the background, for as long as the test wants.
@interface Background : Plain {
@public
    dispatch_semaphore_t gate;
    BOOL waits, fails, raises, usesMainThread;
    BOOL started; // the writer has the text
}
@end
@implementation Background
- (BOOL) canAsynchronouslyWriteToURL: (NSURL *) url ofType: (NSString *) type
                    forSaveOperation: (NSSaveOperationType) operation { return YES; }
- (BOOL) writeToURL: (NSURL *) url ofType: (NSString *) type forSaveOperation: (NSSaveOperationType) operation
originalContentsURL: (NSURL *) original error: (NSError **) error {
    CHECK(![NSThread isMainThread]);
    __block NSData *snapshot = nil;
    if (usesMainThread) {
        // The main thread waits for this writer, and runs the block all the same.
        dispatch_semaphore_t taken = dispatch_semaphore_create(0);
        [self continueAsynchronousWorkOnMainThreadUsingBlock: ^{
            CHECK([NSThread isMainThread]);
            // Part of the running access: it does not wait for it.
            [self performSynchronousFileAccessUsingBlock: ^{
                snapshot = [[text dataUsingEncoding: NSUTF8StringEncoding] retain];
            }];
            dispatch_semaphore_signal(taken);
        }];
        CHECK(dispatch_semaphore_wait(taken, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
        dispatch_release(taken);
    } else {
        snapshot = [[text dataUsingEncoding: NSUTF8StringEncoding] retain];
    }
    started = YES;
    [self unblockUserInteraction];
    if (waits)
        CHECK(dispatch_semaphore_wait(gate, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0);
    note(@"written");
    if (raises)
        [NSException raise: NSGenericException format: @"writer"];
    if (fails) {
        [[@"partial" dataUsingEncoding: NSUTF8StringEncoding] writeToURL: url atomically: NO];
        if (error != NULL)
            *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFileWriteOutOfSpaceError userInfo: nil];
        [snapshot release];
        return NO;
    }
    BOOL done = [snapshot writeToURL: url options: 0 error: error];
    [snapshot release];
    return done;
}
@end

@interface BackgroundInPlace : Background
@end
@implementation BackgroundInPlace
+ (BOOL) autosavesInPlace { return YES; }
@end

static NSString *contents(NSURL *url) {
    return [NSString stringWithContentsOfURL: url encoding: NSUTF8StringEncoding error: NULL];
}

static id open_(Class cls) {
    static int number;
    NSURL *url = [folder URLByAppendingPathComponent: [NSString stringWithFormat: @"%d.txt", ++number]];
    [@"old" writeToURL: url atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    Plain *document = [[[cls alloc] initWithContentsOfURL: url ofType: Type error: NULL] autorelease];
    CHECK(document != nil);
    if ([document isKindOfClass: [Background class]])
        ((Background *) document)->gate = dispatch_semaphore_create(0);
    return document;
}

static void edit(Plain *document, NSString *text) {
    [document->text release];
    document->text = [text copy];
    [document updateChangeCount: NSChangeDone];
}

static void save(Plain *document, NSString *name) {
    [document saveToURL: [document fileURL] ofType: Type forSaveOperation: NSSaveOperation completionHandler: ^(NSError *error) {
        CHECK([NSThread isMainThread]);
        note(error == nil ? name : [NSString stringWithFormat: @"%@:%ld", name, (long) [error code]]);
    }];
}

// A document that autosaves in place starts to save after the method has returned.
static void saveAndWaitForWriter(Background *document, NSString *name) {
    document->started = NO;
    save(document, name);
    for (int i = 0; i < 500 && !document->started; i++)
        spin(.01);
    CHECK(document->started);
}

// An activity that never ends, such as a sheet whose completion the application forgets: saving, reverting and
// closing do not wait for it.
static void testOpenActivity(Class cls) {
    Plain *document = open_(cls);
    [document performActivityWithSynchronousWaiting: NO usingBlock: ^(void (^done)(void)) {
        note(@"activity");
    }];
    CHECK(journalIs(@""));
    spin(.05);
    [document performSynchronousFileAccessUsingBlock: ^{ note(@"sync"); }];
    edit(document, @"one");
    save(document, @"save");
    spin(.1);
    CHECK(journalIs(@"activity sync save"));
    CHECK([contents([document fileURL]) isEqualToString: @"one"] && ![document isDocumentEdited]);
    edit(document, @"two");
    CHECK([document saveToURL: [document fileURL] ofType: Type forSaveOperation: NSSaveOperation error: NULL]);
    CHECK([contents([document fileURL]) isEqualToString: @"two"]);
    edit(document, @"three");
    CHECK([document revertToContentsOfURL: [document fileURL] ofType: Type error: NULL]);
    CHECK([document->text isEqualToString: @"two"] && ![document isDocumentEdited]);
    // macOS waits for the activity here if the document autosaves in place, and hangs.
    if ([cls autosavesInPlace] && !onDarling())
        return;
    [document canCloseDocumentWithDelegate: document shouldCloseSelector: @selector(document:shouldClose:info:)
                               contextInfo: NULL];
    CHECK(journalIs(@"mayClose"));
}

// A save from the callback of a sheet, while the activity that shows the sheet is open.
static void testSaveInsideActivity(Class cls) {
    Plain *document = open_(cls);
    [document performActivityWithSynchronousWaiting: YES usingBlock: ^(void (^done)(void)) {
        void (^finished)(void) = [[done copy] autorelease];
        note(@"sheet");
        dispatch_async(dispatch_get_main_queue(), ^{
            note(@"callback");
            edit(document, @"new");
            [document continueActivityUsingBlock: ^{
                [document saveToURL: [document fileURL] ofType: Type forSaveOperation: NSSaveOperation
                           delegate: document didSaveSelector: @selector(document:didSave:info:) contextInfo: NULL];
            }];
            finished();
            finished(); // means nothing
        });
    }];
    // Only an activity that others wait for keeps them back: any other document runs it meanwhile.
    if ([cls autosavesInPlace])
        [document performActivityWithSynchronousWaiting: NO usingBlock: ^(void (^done)(void)) {
        note(@"next");
        done();
    }];
    CHECK(journalIs(@"sheet"));
    if ([cls autosavesInPlace]) {
        // Two queues: the order of the last two means nothing.
        CHECK(becomes(onDarling() ? @"callback saved next" : @"callback next saved"));
    } else {
        CHECK(becomes(@"callback saved"));
    }
    CHECK([contents([document fileURL]) isEqualToString: @"new"]);
}

static void test_quirk_activity_waiting(void) {
    Plain *document = open_([Plain class]);
    __block void (^finish)(void) = nil;
    [document performActivityWithSynchronousWaiting: NO usingBlock: ^(void (^done)(void)) {
        note(@"1");
        finish = [done copy];
    }];
    spin(.05);
    [document performActivityWithSynchronousWaiting: NO usingBlock: ^(void (^done)(void)) { note(@"2"); done(); }];
    [document performActivityWithSynchronousWaiting: YES usingBlock: ^(void (^done)(void)) { note(@"3"); done(); }];
    spin(.1);
    CHECK(journalIs(@"1 3"));
    finish();
    [finish release];
    CHECK(journalIs(@""));
    spin(.1);
    CHECK(journalIs(@"2"));

    // A document that autosaves in place waits, with its main thread; what was queued before goes first.
    document = open_([InPlace class]);
    [document performActivityWithSynchronousWaiting: NO usingBlock: ^(void (^done)(void)) {
        note(@"1");
        later(.2, [[done copy] autorelease]);
    }];
    [document performActivityWithSynchronousWaiting: NO usingBlock: ^(void (^done)(void)) { note(@"2"); done(); }];
    [document performActivityWithSynchronousWaiting: YES usingBlock: ^(void (^done)(void)) { note(@"3"); done(); }];
    CHECK(journalIs(@"1 2 3"));

    // Inside an activity: at once where the application says so, and after it otherwise.
    [document performActivityWithSynchronousWaiting: YES usingBlock: ^(void (^done)(void)) {
        [document performActivityWithSynchronousWaiting: NO usingBlock: ^(void (^inner)(void)) { note(@"after"); inner(); }];
        [document continueActivityUsingBlock: ^{
            [document performActivityWithSynchronousWaiting: YES usingBlock: ^(void (^inner)(void)) { note(@"inside"); inner(); }];
        }];
        // Hangs on macOS.
        if (onDarling())
            [document performActivityWithSynchronousWaiting: YES usingBlock: ^(void (^inner)(void)) { note(@"nested"); inner(); }];
        else
            note(@"nested");
        note(@"end");
        done();
    }];
    spin(.1);
    CHECK(journalIs(@"inside nested end after"));
}

static void test_quirk_file_access_waiting(void) {
    for (int inPlace = 0; inPlace < 2; inPlace++) {
        Plain *document = open_(inPlace ? [InPlace class] : [Plain class]);
        [document performAsynchronousFileAccessUsingBlock: ^(void (^done)(void)) {
            note(@"1");
            [document performSynchronousFileAccessUsingBlock: ^{ note(@"nested"); }];
            later(.2, [[done copy] autorelease]);
        }];
        CHECK(journalIs(inPlace ? @"" : @"1 nested"));
        // Activities do not wait for the file.
        [document performActivityWithSynchronousWaiting: YES usingBlock: ^(void (^done)(void)) { note(@"activity"); done(); }];
        [document performAsynchronousFileAccessUsingBlock: ^(void (^done)(void)) { note(@"2"); done(); }];
        CHECK(journalIs(inPlace ? @"activity" : @"activity 2"));
        [document performSynchronousFileAccessUsingBlock: ^{ note(@"3"); }];
        CHECK(journalIs(inPlace ? @"1 nested 2 3" : @"3"));
    }

    // An access that is never completed: what does not go through it still works.
    Plain *document = open_([Plain class]);
    [document performAsynchronousFileAccessUsingBlock: ^(void (^done)(void)) {}];
    edit(document, @"new");
    CHECK([document saveToURL: [document fileURL] ofType: Type forSaveOperation: NSSaveOperation error: NULL]);
    CHECK([document revertToContentsOfURL: [document fileURL] ofType: Type error: NULL]);
    [document canCloseDocumentWithDelegate: document shouldCloseSelector: @selector(document:shouldClose:info:)
                               contextInfo: NULL];
    [document close];
    CHECK(journalIs(@"mayClose"));
}

static void testOtherThreads(void) {
    Plain *document = open_([Plain class]);
    dispatch_semaphore_t end = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        [document performActivityWithSynchronousWaiting: NO usingBlock: ^(void (^done)(void)) {
            note([NSThread isMainThread] ? @"later" : @"wrong");
            done();
        }];
        [document performSynchronousFileAccessUsingBlock: ^{ note([NSThread isMainThread] ? @"wrong" : @"here"); }];
        [document performAsynchronousFileAccessUsingBlock: ^(void (^done)(void)) {
            note([NSThread isMainThread] ? @"wrong" : @"here");
            done();
        }];
        dispatch_semaphore_signal(end);
    });
    dispatch_semaphore_wait(end, DISPATCH_TIME_FOREVER);
    dispatch_release(end);
    CHECK(journalIs(@"here here"));
    spin(.1);
    CHECK(journalIs(@"later"));

    // Accesses from several threads come one at a time.
    __block int inside = 0, most = 0, count = 0;
    dispatch_apply(200, dispatch_get_global_queue(0, 0), ^(size_t i) {
        [document performSynchronousFileAccessUsingBlock: ^{
            if (++inside > most)
                most = inside;
            count++;
            inside--;
        }];
    });
    CHECK(most == 1 && count == 200);
}

static void testCallOrder(void) {
    SEL didSave = @selector(document:didSave:info:);
    Plain *document = open_([NewSave class]);
    document->journals = YES;
    edit(document, @"1");
    [document saveDocumentWithDelegate: document didSaveSelector: didSave contextInfo: NULL];
    CHECK(journalIs(@"saveWithHandler writeSafely saved"));
    [document saveToURL: [document fileURL] ofType: Type forSaveOperation: NSSaveOperation
               delegate: document didSaveSelector: didSave contextInfo: NULL];
    CHECK(journalIs(@"saveWithHandler writeSafely saved"));
    CHECK([document saveToURL: [document fileURL] ofType: Type forSaveOperation: NSSaveOperation error: NULL]);
    CHECK(journalIs(@"saveWithError writeSafely"));

    // A subclass from before the completion handler is asked as ever, on the main thread.
    // It does not override the new method, so that one leaves no note.
    OldSave *old = open_([OldSave class]);
    old->journals = YES;
    edit(old, @"1");
    [old saveDocumentWithDelegate: old didSaveSelector: didSave contextInfo: NULL];
    CHECK(journalIs(@"saveWithError writeSafely saved"));
    CHECK([contents([old fileURL]) isEqualToString: @"1"]);

    Background *background = open_([Background class]);
    background->journals = YES;
    edit(background, @"1");
    [background saveDocumentWithDelegate: background didSaveSelector: didSave contextInfo: NULL];
    CHECK(becomes(@"writeSafely(background) written saved"));
}

static void testBackgroundSave(Class cls) {
    Background *document = open_(cls);
    NSURL *url = [document fileURL];
    document->waits = YES;
    // macOS does not run that block before -unblockUserInteraction.
    document->usesMainThread = onDarling();
    edit(document, @"1");
    saveAndWaitForWriter(document, @"first");
    CHECK(journalIs(@""));
    CHECK([contents(url) isEqualToString: @"old"] && [document isDocumentEdited]);
    // Changed while it is written: not in the file, so the document stays edited.
    // (macOS clears that too with a plain save.)
    edit(document, @"2");
    // The second save starts after the first one has told its result.
    later(.1, ^{
        dispatch_semaphore_signal(document->gate);
        dispatch_semaphore_signal(document->gate);
    });
    save(document, @"second");
    CHECK(becomes(@"written first written second"));
    CHECK([contents(url) isEqualToString: @"2"] && ![document isDocumentEdited]);

    edit(document, @"3");
    saveAndWaitForWriter(document, @"third");
    edit(document, @"4");
    dispatch_semaphore_signal(document->gate);
    CHECK(becomes(@"written third"));
    if (onDarling()) {
        CHECK([contents(url) isEqualToString: @"3"] && [document isDocumentEdited]);
        // And an undo of that change leaves what is in the file.
        [document updateChangeCount: NSChangeUndone];
        CHECK(![document isDocumentEdited]);
        // An undo and another change are two changes.
        edit(document, @"5");
        saveAndWaitForWriter(document, @"fourth");
        [document updateChangeCount: NSChangeUndone];
        edit(document, @"6");
        dispatch_semaphore_signal(document->gate);
        CHECK(becomes(@"written fourth"));
        CHECK([document isDocumentEdited]);

        // The older text does not replace what the synchronous method writes, and is not read back by a revert.
        edit(document, @"7");
        saveAndWaitForWriter(document, @"fifth");
        edit(document, @"8");
        later(.1, ^{ dispatch_semaphore_signal(document->gate); });
        document->waits = NO;
        Plain *plain = (Plain *) document;
        CHECK([plain revertToContentsOfURL: url ofType: Type error: NULL]);
        CHECK([plain->text isEqualToString: @"7"] && ![plain isDocumentEdited]);
        CHECK(journalIs(@"written fifth"));
    }
}

static void testCloseDuringSave(Class cls) {
    Background *document;
    if (onDarling()) {
        // The question whether to save comes after the result: nothing is left to ask.
        // macOS does not get here: it asks, or waits for good.
        document = open_(cls);
        document->waits = YES;
        edit(document, @"1");
        saveAndWaitForWriter(document, @"save");
        later(.1, ^{ dispatch_semaphore_signal(document->gate); });
        [document canCloseDocumentWithDelegate: document shouldCloseSelector: @selector(document:shouldClose:info:)
                                   contextInfo: NULL];
        CHECK(becomes(@"written save mayClose"));
        [document close];
    }

    // Closed while it is written: the save completes, and the document lives until then.
    document = open_(cls);
    NSURL *url = [document fileURL];
    document->waits = YES;
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    edit(document, @"1");
    save(document, @"save");
    [document close];
    [pool drain];
    dispatch_semaphore_signal(document->gate);
    CHECK(becomes(@"written save"));
    CHECK([contents(url) isEqualToString: @"1"]);
}

static void testBackgroundFailure(void) {
    Background *document = open_([Background class]);
    document->fails = YES;
    edit(document, @"1");
    save(document, @"save");
    // macOS asks the writer a second time.
    CHECK(becomes(onDarling() ? @"written save:640" : @"written written save:640"));
    CHECK([contents([document fileURL]) isEqualToString: @"old"] && [document isDocumentEdited]);
    [document saveDocumentWithDelegate: document didSaveSelector: @selector(document:didSave:info:) contextInfo: NULL];
    CHECK(becomes(onDarling() ? @"written present:640 notSaved" : @"written written present:640 notSaved"));
    if (onDarling()) {
        // An exception of the writer ends the process on macOS.
        document->raises = YES;
        save(document, @"save");
        CHECK(becomes(@"written save:512"));
        CHECK([contents([document fileURL]) isEqualToString: @"old"] && [document isDocumentEdited]);
    }
    // None of this stands in the way of the next save.
    document->fails = document->raises = NO;
    save(document, @"save");
    CHECK(becomes(@"written save"));
    CHECK([contents([document fileURL]) isEqualToString: @"1"] && ![document isDocumentEdited]);
}

// Autosaving while the user's save is still writing: after it, and only if something is left to write.
static void testAutosaveDuringSave(void) {
    BackgroundInPlace *document = open_([BackgroundInPlace class]);
    document->waits = YES;
    edit(document, @"1");
    saveAndWaitForWriter(document, @"save");
    edit(document, @"2");
    [document autosaveWithImplicitCancellability: YES completionHandler: ^(NSError *error) {
        note(error == nil ? @"autosave" : @"failed");
    }];
    CHECK(journalIs(@""));
    dispatch_semaphore_signal(document->gate);
    dispatch_semaphore_signal(document->gate);
    // macOS clears the change with the first save, and the autosave then has nothing to write.
    if (!onDarling())
        return;
    CHECK(becomes(@"written save written autosave"));
    CHECK([contents([document fileURL]) isEqualToString: @"2"] && ![document isDocumentEdited]);
}

// The program quits while the file of a document that is closed already is still being written.
static void testQuitDuringSave(const char *program) {
    NSURL *url = [folder URLByAppendingPathComponent: @"quit.txt"];
    CHECK([@"old" writeToURL: url atomically: NO encoding: NSUTF8StringEncoding error: NULL]);
    NSTask *task = [NSTask launchedTaskWithLaunchPath: [NSString stringWithUTF8String: program]
                                            arguments: [NSArray arrayWithObject: [url path]]];
    [task waitUntilExit];
    CHECK([task terminationStatus] == 0);
    CHECK([contents(url) isEqualToString: @"new"]);
}

static void quitDuringSave(const char *path) {
    NSURL *url = [NSURL fileURLWithPath: [NSString stringWithUTF8String: path]];
    Background *document = [[Background alloc] initWithContentsOfURL: url ofType: Type error: NULL];
    document->gate = dispatch_semaphore_create(0);
    document->waits = YES;
    edit(document, @"new");
    save(document, @"save");
    [document close];
    later(.5, ^{ dispatch_semaphore_signal(document->gate); });
    [NSApp terminate: nil];
    spin(20); // the answers of the documents can come later
    exit(1);
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    alarm(100);
    journal = [NSMutableString new];
    if (argc > 1)
        quitDuringSave(argv[1]);
    char path[] = "/tmp/appkit-document-save-order.XXXXXX";
    CHECK(mkdtemp(path) != NULL);
    folder = [[NSURL alloc] initFileURLWithPath: [[NSString stringWithUTF8String: path] stringByResolvingSymlinksInPath] isDirectory: YES];

    Class classes[] = { [Plain class], [InPlace class] };
    for (int i = 0; i < 2; i++) {
        testOpenActivity(classes[i]);
        testSaveInsideActivity(classes[i]);
    }
    test_quirk_activity_waiting();
    test_quirk_file_access_waiting();
    testOtherThreads();
    testCallOrder();
    testBackgroundSave([Background class]);
    testBackgroundSave([BackgroundInPlace class]);
    testCloseDuringSave([Background class]);
    testCloseDuringSave([BackgroundInPlace class]);
    testBackgroundFailure();
    testAutosaveDuringSave();
    if (onDarling())
        testQuitDuringSave(argv[0]);

    [pool drain];
    [[NSFileManager defaultManager] removeItemAtPath: [NSString stringWithUTF8String: path] error: NULL];
    if (failures == 0)
        printf("PASS appkit-document-save-order\n");
    return failures != 0;
}
