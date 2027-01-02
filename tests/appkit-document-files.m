// Copyright (C) 2027 Lubos Dolezel
// guest test: what an NSDocument answers about its file, moving, locking and duplicating files, requests of a file
// coordinator, and that a save or a revert that fails keeps the file and the changes. Expected values were
// observed on macOS 10.14.4, 26.7.3 and 27.3 unless a check says otherwise.
// Build: clang -framework AppKit appkit-document-files.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

// Some checks are about what Darling does on purpose where macOS does something else.
static BOOL onDarling(void) {
    return access("/usr/libexec/darling", F_OK) == 0;
}

static NSString *const Type = @"public.plain-text";
static NSURL *folder;
static BOOL writerFails, readerFails;

@interface TextDocument : NSDocument {
@public
    NSString *text;
}
@end
@implementation TextDocument
+ (BOOL) autosavesInPlace { return NO; }
- (NSData *) dataOfType: (NSString *) type error: (NSError **) error { return [text dataUsingEncoding: NSUTF8StringEncoding]; }
- (BOOL) readFromData: (NSData *) data ofType: (NSString *) type error: (NSError **) error {
    if (readerFails) {
        if (error != NULL)
            *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFileReadCorruptFileError userInfo: nil];
        return NO;
    }
    [text release];
    text = [[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding];
    return YES;
}
- (BOOL) writeToURL: (NSURL *) url ofType: (NSString *) type forSaveOperation: (NSSaveOperationType) operation
originalContentsURL: (NSURL *) original error: (NSError **) error {
    if (!writerFails)
        return [super writeToURL: url ofType: type forSaveOperation: operation originalContentsURL: original error: error];
    [@"par" writeToURL: url atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    if (error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFileWriteOutOfSpaceError userInfo: nil];
    return NO;
}
@end

@interface InPlaceDocument : TextDocument
@end
@implementation InPlaceDocument
+ (BOOL) autosavesInPlace { return YES; }
@end

static NSURL *put(NSString *name, NSString *text) {
    NSURL *url = [folder URLByAppendingPathComponent: name];
    CHECK([text writeToURL: url atomically: NO encoding: NSUTF8StringEncoding error: NULL]);
    return url;
}
static NSString *contents(NSURL *url) {
    return [NSString stringWithContentsOfURL: url encoding: NSUTF8StringEncoding error: NULL];
}
static id document(Class cls, NSURL *url) {
    return [[[cls alloc] initWithContentsOfURL: url ofType: Type error: NULL] autorelease];
}
static void edit(TextDocument *document, NSString *text) {
    [document->text release];
    document->text = [text copy];
    [document updateChangeCount: NSChangeDone];
}
static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

// Runs the request until its handler is called; the code of its error, 0 without one.
static NSInteger answer(void (^request)(void (^handler)(NSError *))) {
    __block NSInteger code = -1;
    request(^(NSError *error) {
        CHECK([NSThread isMainThread]);
        code = [error code];
    });
    for (int i = 0; i < 500 && code == -1; i++)
        spin(.02);
    return code;
}

static void checkDefaults(void) {
    TextDocument *untitled = [[TextDocument new] autorelease];
    CHECK([[untitled lastComponentOfFileName] isEqualToString: @"Untitled"] && [[untitled defaultDraftName] isEqualToString: @"Untitled"]);
    CHECK([untitled backupFileURL] == nil && ![untitled isLocked] && ![untitled isBrowsingVersions] && [untitled isEntireFileLoaded]);
    CHECK(![untitled allowsDocumentSharing] && ![untitled autosavingIsImplicitlyCancellable]);
    // New in macOS 15
    if ([untitled respondsToSelector: @selector(savePanelShowsFileFormatsControl)])
        CHECK([untitled savePanelShowsFileFormatsControl]);
    CHECK(![untitled canAsynchronouslyWriteToURL: put(@"x", @"") ofType: Type forSaveOperation: NSSaveOperation]);
    CHECK(![TextDocument autosavesDrafts] && ![TextDocument preservesVersions] && ![TextDocument usesUbiquitousStorage]);
    CHECK([InPlaceDocument autosavesDrafts] && [InPlaceDocument preservesVersions]);
    CHECK(![NSDocument canConcurrentlyReadDocumentsOfType: Type]);
    if ([NSDocument respondsToSelector: @selector(allowedClassesForRestorableStateKeyPath:)])
        CHECK([[NSDocument allowedClassesForRestorableStateKeyPath: @"any"] count] == 0);

    NSURL *url = put(@"b.txt", @"");
    CHECK([[[document([TextDocument class], url) backupFileURL] lastPathComponent] isEqualToString: @"b~.txt"]);
    CHECK([[document([TextDocument class], url) lastComponentOfFileName] isEqualToString: @"b.txt"]);
    CHECK([[[document([InPlaceDocument class], url) backupFileURL] lastPathComponent] isEqualToString: @"b~.txt"]);
}

static void checkFailures(void) {
    NSURL *url = put(@"kept.txt", @"old");
    TextDocument *doc = document([TextDocument class], url);
    edit(doc, @"new");
    writerFails = YES;
    NSError *error = nil;
    CHECK(![doc saveToURL: url ofType: Type forSaveOperation: NSSaveOperation error: &error]);
    CHECK([error code] == NSFileWriteOutOfSpaceError);
    NSInteger code = answer(^(void (^handler)(NSError *)) {
        [doc saveToURL: url ofType: Type forSaveOperation: NSSaveOperation completionHandler: handler];
    });
    CHECK(code == NSFileWriteOutOfSpaceError);
    CHECK([contents(url) isEqualToString: @"old"] && [doc isDocumentEdited]);
    writerFails = NO;

    readerFails = YES;
    CHECK(![doc revertToContentsOfURL: url ofType: Type error: &error] && [error code] == NSFileReadCorruptFileError);
    CHECK([doc isDocumentEdited] && [doc->text isEqualToString: @"new"] && [contents(url) isEqualToString: @"old"]);
    readerFails = NO;

    // A folder that does not allow writing. Not for root, who may always write.
    if (geteuid() != 0) {
        NSURL *locked = [folder URLByAppendingPathComponent: @"locked"];
        mkdir([[locked path] fileSystemRepresentation], 0755);
        url = put(@"locked/a.txt", @"old");
        doc = document([TextDocument class], url);
        edit(doc, @"new");
        chmod([[locked path] fileSystemRepresentation], 0555);
        CHECK(![doc saveToURL: url ofType: Type forSaveOperation: NSSaveOperation error: &error]);
        CHECK([error code] == NSFileWriteNoPermissionError);
        chmod([[locked path] fileSystemRepresentation], 0755);
        CHECK([contents(url) isEqualToString: @"old"] && [doc isDocumentEdited]);
    }

    // Another program changed the file: overwritten, as the document does not autosave in place.
    url = put(@"changed.txt", @"old");
    doc = document([TextDocument class], url);
    edit(doc, @"mine");
    [@"theirs" writeToURL: url atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    struct timeval times[2] = { { time(NULL) + 100, 0 }, { time(NULL) + 100, 0 } };
    utimes([[url path] fileSystemRepresentation], times);
    CHECK([doc saveToURL: url ofType: Type forSaveOperation: NSSaveOperation error: NULL]);
    CHECK([contents(url) isEqualToString: @"mine"] && ![doc isDocumentEdited]);

    // A link stays one. macOS refuses to save through a relative link.
    url = put(@"target.txt", @"old");
    NSURL *link = [folder URLByAppendingPathComponent: @"link.txt"];
    CHECK(symlink("target.txt", [[link path] fileSystemRepresentation]) == 0);
    doc = document([TextDocument class], link);
    edit(doc, @"new");
    BOOL throughLink = [doc saveToURL: link ofType: Type forSaveOperation: NSSaveOperation error: NULL];
    CHECK(throughLink || !onDarling());
    struct stat info;
    CHECK(lstat([[link path] fileSystemRepresentation], &info) == 0 && S_ISLNK(info.st_mode));
    CHECK([contents(url) isEqualToString: throughLink ? @"new" : @"old"]);
}

static NSInteger move(NSDocument *doc, NSURL *url) {
    return answer(^(void (^handler)(NSError *)) { [doc moveToURL: url completionHandler: handler]; });
}

static void checkMoving(void) {
    NSURL *from = put(@"from.txt", @"text"), *to = [folder URLByAppendingPathComponent: @"to.txt"];
    TextDocument *doc = document([TextDocument class], from);
    CHECK(move(doc, to) == 0);
    CHECK([[[doc fileURL] lastPathComponent] isEqualToString: @"to.txt"] && contents(from) == nil && [contents(to) isEqualToString: @"text"]);
    // Still its own file: a save is not taken for another program's change.
    edit(doc, @"after");
    CHECK([doc saveToURL: [doc fileURL] ofType: Type forSaveOperation: NSSaveOperation error: NULL]);
    CHECK([contents(to) isEqualToString: @"after"]);
    CHECK(move(doc, [folder URLByAppendingPathComponent: @"missing/to.txt"]) == NSFileNoSuchFileError);
    CHECK([[[doc fileURL] lastPathComponent] isEqualToString: @"to.txt"] && [contents(to) isEqualToString: @"after"]);
    CHECK(move(doc, to) == 0 && [contents(to) isEqualToString: @"after"]);
    // What is at the new place is replaced.
    NSURL *other = put(@"other.txt", @"other");
    CHECK(move(doc, other) == 0 && [contents(other) isEqualToString: @"after"] && contents(to) == nil);
    // A document without a file is saved there.
    TextDocument *untitled = [[TextDocument new] autorelease];
    [untitled setFileType: Type];
    edit(untitled, @"first");
    CHECK(move(untitled, [folder URLByAppendingPathComponent: @"new.txt"]) == 0);
    CHECK([[[untitled fileURL] lastPathComponent] isEqualToString: @"new.txt"] && ![untitled isDocumentEdited]);
    CHECK([contents([untitled fileURL]) isEqualToString: @"first"]);
}

static void checkLocking(void) {
    NSURL *url = put(@"lock.txt", @"old");
    TextDocument *doc = document([TextDocument class], url);
    CHECK(answer(^(void (^handler)(NSError *)) { [doc lockWithCompletionHandler: handler]; }) == 0);
    struct stat info;
    CHECK(stat([[url path] fileSystemRepresentation], &info) == 0 && (info.st_flags & UF_IMMUTABLE) != 0);
    edit(doc, @"new");
    NSInteger code = answer(^(void (^handler)(NSError *)) {
        [doc saveToURL: url ofType: Type forSaveOperation: NSSaveOperation completionHandler: handler];
    });
    CHECK(code == NSFileWriteNoPermissionError && [contents(url) isEqualToString: @"old"]);
    // macOS reports success and leaves the flag; the documentation says it is taken away.
    CHECK(answer(^(void (^handler)(NSError *)) { [doc unlockWithCompletionHandler: handler]; }) == 0);
    if (onDarling()) {
        CHECK(stat([[url path] fileSystemRepresentation], &info) == 0 && (info.st_flags & UF_IMMUTABLE) == 0);
        CHECK([doc saveToURL: url ofType: Type forSaveOperation: NSSaveOperation error: NULL]);
    }
    TextDocument *untitled = [[TextDocument new] autorelease];
    CHECK(answer(^(void (^handler)(NSError *)) { [untitled lockWithCompletionHandler: handler]; }) == 0);
}

static void checkPresenter(void) {
    NSURL *url = put(@"presented.txt", @"old");
    for (int inPlace = 0; inPlace < 2; inPlace++) {
        TextDocument *doc = document(inPlace ? [InPlaceDocument class] : [TextDocument class], url);
        edit(doc, @"new");
        CHECK(answer(^(void (^handler)(NSError *)) { [doc savePresentedItemChangesWithCompletionHandler: handler]; }) == 0);
        CHECK([contents(url) isEqualToString: inPlace ? @"new" : @"old"]);
    }
    TextDocument *doc = document([TextDocument class], url);
    CHECK(answer(^(void (^handler)(NSError *)) { [doc accommodatePresentedItemDeletionWithCompletionHandler: handler]; }) == 0);
    CHECK([doc fileURL] != nil);
    __block int calls = 0;
    [doc relinquishPresentedItemToReader: ^(void (^reacquirer)(void)) {
        CHECK(reacquirer == nil);
        calls++;
    }];
    [doc relinquishPresentedItemToWriter: ^(void (^reacquirer)(void)) {
        CHECK(reacquirer != nil);
        calls++;
        if (reacquirer != nil)
            reacquirer();
    }];
    spin(.1);
    CHECK(calls == 2);
    __block BOOL stopped = NO;
    [doc stopBrowsingVersionsWithCompletionHandler: ^{ stopped = YES; }];
    spin(.1);
    CHECK(stopped);
}

static NSString *duplicate(NSString *name, NSInteger expectedError) {
    __block NSString *copy = nil;
    NSURL *url = [folder URLByAppendingPathComponent: name];
    NSInteger code = answer(^(void (^handler)(NSError *)) {
        [[NSWorkspace sharedWorkspace] duplicateURLs: [NSArray arrayWithObject: url]
                                   completionHandler: ^(NSDictionary *urls, NSError *error) {
            copy = [[[urls objectForKey: url] lastPathComponent] copy];
            handler(error);
        }];
    });
    CHECK(code == expectedError);
    return [copy autorelease];
}

static void checkDuplicates(void) {
    put(@"dup.txt", @"text");
    put(@"dup.tar.gz", @"text");
    mkdir([[[folder path] stringByAppendingPathComponent: @"plain.dir"] fileSystemRepresentation], 0755);
    mkdir([[[folder path] stringByAppendingPathComponent: @"fol.app"] fileSystemRepresentation], 0755);
    CHECK([duplicate(@"dup.txt", 0) isEqualToString: @"dup copy.txt"]);
    CHECK([duplicate(@"dup.txt", 0) isEqualToString: @"dup copy 2.txt"]);
    CHECK([duplicate(@"dup copy.txt", 0) isEqualToString: @"dup copy 3.txt"]);
    CHECK([duplicate(@"dup.tar.gz", 0) isEqualToString: @"dup.tar copy.gz"]);
    CHECK([duplicate(@"plain.dir", 0) isEqualToString: @"plain.dir copy"]);
    CHECK([duplicate(@"fol.app", 0) isEqualToString: @"fol copy.app"]);
    CHECK(duplicate(@"missing", NSFileReadNoSuchFileError) == nil);
}

@interface CountingDocument : TextDocument
@end
static int controllersMade;
@implementation CountingDocument
- (void) makeWindowControllers { controllersMade++; }
@end

@interface Controller : NSDocumentController
@end
@implementation Controller
- (Class) documentClassForType: (NSString *) type { return [CountingDocument class]; }
- (NSString *) defaultType { return Type; }
@end

static void checkController(void) {
    NSDocumentController *controller = [NSDocumentController sharedDocumentController];
    NSURL *url = put(@"open.txt", @"text");
    CHECK([controller isKindOfClass: [Controller class]] && [controller shouldCreateUI]);
    NSDocument *doc = [controller openDocumentWithContentsOfURL: url display: YES error: NULL];
    CHECK(doc != nil && controllersMade == 1);
    [doc close];
    [controller setShouldCreateUI: NO];
    doc = [controller openDocumentWithContentsOfURL: url display: YES error: NULL];
    CHECK(doc != nil && controllersMade == 1);
    [doc close];
    doc = [controller openUntitledDocumentAndDisplay: YES error: NULL];
    CHECK(doc != nil && controllersMade == 1);
    [doc close];
    [controller setShouldCreateUI: YES];

    __block int calls = 0;
    [controller reopenDocumentForURL: url withContentsOfURL: url display: NO
                   completionHandler: ^(NSDocument *opened, BOOL wasOpen, NSError *error) {
        CHECK(opened != nil && !wasOpen && error == nil && [[opened fileURL] isEqual: url] && ![opened isDocumentEdited]);
        [opened close];
        calls++;
    }];
    CHECK(calls == 0);
    spin(.3);
    [controller reopenDocumentForURL: nil withContentsOfURL: url display: NO
                   completionHandler: ^(NSDocument *opened, BOOL wasOpen, NSError *error) {
        CHECK(opened != nil && !wasOpen && [opened fileURL] == nil && [opened isDocumentEdited]);
        [opened close];
        calls++;
    }];
    spin(.3);
    CHECK(calls == 2);
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    alarm(120);
    [[[Controller alloc] init] autorelease];
    [NSApplication sharedApplication];
    char path[] = "/tmp/appkit-document-files.XXXXXX";
    CHECK(mkdtemp(path) != NULL);
    folder = [[NSURL alloc] initFileURLWithPath: [[NSString stringWithUTF8String: path] stringByResolvingSymlinksInPath] isDirectory: YES];
    checkDefaults();
    checkFailures();
    checkMoving();
    checkLocking();
    checkPresenter();
    checkDuplicates();
    checkController();
    [[NSFileManager defaultManager] removeItemAtPath: [NSString stringWithUTF8String: path] error: NULL];
    [pool drain];
    if (failures == 0)
        printf("PASS appkit-document-files\n");
    return failures != 0;
}
