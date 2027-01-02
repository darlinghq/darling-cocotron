// Tests synchronous NSDocumentController methods:
// -reopenDocumentForURL:withContentsOfURL:error:,
// -closeAllDocuments, and
// -reviewUnsavedDocumentsWithAlertTitle:cancellable:.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <unistd.h>

static int failures = 0;

static void check(int cond, const char *label) {
    if (cond) {
        printf("PASS: %s\n", label);
    } else {
        printf("FAIL: %s\n", label);
        failures++;
    }
}

@interface NSDocumentController (PrivateReviewTesting)
- (void) _abandonReviews;
@end

@interface TestDoc : NSDocument {
@public
    BOOL allowClose;
    BOOL ignoreClose;
    BOOL readdOnClose;
    BOOL asyncClose;
    BOOL abandonOnAsk;
    BOOL closed;
    NSInteger askCount;
    NSInteger makeWindowControllersCount;
    NSInteger showWindowsCount;
    NSURL *loadedContentsURL;
}
- (void) _finishPendingClose: (NSDictionary *) info;
@end

@implementation TestDoc

- (id) init {
    self = [super init];
    if (self != nil)
        allowClose = YES;
    return self;
}

- (void) dealloc {
    [loadedContentsURL release];
    [super dealloc];
}

- (void) makeWindowControllers {
    makeWindowControllersCount++;
}

- (void) showWindows {
    showWindowsCount++;
}

- (void) close {
    if (ignoreClose)
        return;
    closed = YES;
    [super close];
    if (readdOnClose) {
        readdOnClose = NO;
        [[NSDocumentController sharedDocumentController] addDocument: self];
    }
}

- (void) _finishPendingClose: (NSDictionary *) info {
    id delegate = [info objectForKey: @"delegate"];
    SEL sel = NSSelectorFromString([info objectForKey: @"sel"]);
    void *ctx = [[info objectForKey: @"ctx"] pointerValue];
    void (*fn)(id, SEL, id, BOOL, void *) =
            (void (*)(id, SEL, id, BOOL, void *)) [delegate methodForSelector: sel];
    fn(delegate, sel, self, allowClose, ctx);
}

- (void) canCloseDocumentWithDelegate: (id) delegate
                  shouldCloseSelector: (SEL) shouldCloseSelector
                          contextInfo: (void *) contextInfo
{
    askCount++;
    if (abandonOnAsk) {
        abandonOnAsk = NO;
        [(NSDocumentController *) delegate _abandonReviews];
    }
    if (asyncClose) {
        NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
                              delegate, @"delegate",
                              NSStringFromSelector(shouldCloseSelector), @"sel",
                              [NSValue valueWithPointer: contextInfo], @"ctx", nil];
        [self performSelector: @selector(_finishPendingClose:)
                   withObject: info
                   afterDelay: 0.01];
        return;
    }
    void (*fn)(id, SEL, id, BOOL, void *) =
            (void (*)(id, SEL, id, BOOL, void *)) [delegate methodForSelector: shouldCloseSelector];
    fn(delegate, shouldCloseSelector, self, allowClose, contextInfo);
}

@end

@interface TestDocController : NSDocumentController {
@public
    BOOL createUI;
    BOOL returnNilType;
    BOOL setStaleTypeError;
    BOOL returnNilWithoutError;
    NSError *typeError;
    NSError *customError;
    TestDoc *lastMadeDoc;
}
@end

@implementation TestDocController

- (id) init {
    self = [super init];
    if (self != nil)
        createUI = YES;
    return self;
}

- (void) dealloc {
    [typeError release];
    [customError release];
    [super dealloc];
}

- (BOOL) shouldCreateUI {
    return createUI;
}

- (NSString *) typeForContentsOfURL: (NSURL *) url error: (NSError **) error {
    if (returnNilType) {
        if (error != NULL)
            *error = typeError;
        return nil;
    }
    if (setStaleTypeError && error != NULL)
        *error = [NSError errorWithDomain: @"StaleTypeDomain" code: 99 userInfo: nil];
    return @"public.plain-text";
}

- (id) makeDocumentForURL: (NSURL *) urlOrNil
        withContentsOfURL: (NSURL *) contentsURL
                   ofType: (NSString *) typeName
                    error: (NSError **) outError
{
    if (customError != nil) {
        if (outError != NULL)
            *outError = customError;
        return nil;
    }
    if (returnNilWithoutError)
        return nil;
    TestDoc *doc = [[[TestDoc alloc] init] autorelease];
    [doc setFileURL: urlOrNil];
    doc->loadedContentsURL = [contentsURL retain];
    lastMadeDoc = doc;
    return doc;
}

@end

int main(void) {
    alarm(20);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    TestDocController *dc = [[TestDocController alloc] init];
    NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent: @"cocotron-doccontroller-reopen.txt"];
    NSURL *contentsURL = [NSURL fileURLWithPath: tmpPath];
    NSURL *docURL = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent: @"cocotron-doccontroller-target.txt"]];

    NSError *err = nil;
    check(![dc reopenDocumentForURL: nil withContentsOfURL: nil error: &err],
          "reopen with nil urls returns NO");
    check(err != nil && [[err domain] isEqual: NSCocoaErrorDomain] &&
          [err code] == NSFileReadUnknownError,
          "reopen with nil urls sets NSFileReadUnknownError");
    check(![dc reopenDocumentForURL: nil withContentsOfURL: nil error: NULL],
          "reopen failure with NULL error pointer returns NO");

    err = nil;
    NSURL *httpURL = [NSURL URLWithString: @"https://example.com/test.txt"];
    check(![dc reopenDocumentForURL: nil withContentsOfURL: httpURL error: &err],
          "reopen with non-file contentsURL returns NO");
    check(err != nil && [[err domain] isEqual: NSCocoaErrorDomain] &&
          [err code] == NSFileReadUnsupportedSchemeError &&
          [[[err userInfo] objectForKey: NSURLErrorKey] isEqual: httpURL],
          "reopen with non-file contentsURL sets NSFileReadUnsupportedSchemeError");

    err = nil;
    dc->returnNilType = YES;
    dc->typeError = [[NSError errorWithDomain: @"TypeDomain" code: 7 userInfo: nil] retain];
    check(![dc reopenDocumentForURL: docURL withContentsOfURL: contentsURL error: &err],
          "reopen returns NO when typeForContentsOfURL returns nil");
    check(err != nil && [[err domain] isEqual: @"TypeDomain"] && [err code] == 7,
          "reopen preserves error from typeForContentsOfURL");
    dc->returnNilType = NO;
    [dc->typeError release];
    dc->typeError = nil;

    err = nil;
    dc->setStaleTypeError = YES;
    dc->returnNilWithoutError = YES;
    check(![dc reopenDocumentForURL: docURL withContentsOfURL: contentsURL error: &err],
          "reopen returns NO when makeDocumentForURL returns nil");
    check(err != nil && [[err domain] isEqual: NSCocoaErrorDomain] &&
          [err code] == NSFileReadUnknownError &&
          [[[err userInfo] objectForKey: NSURLErrorKey] isEqual: contentsURL],
          "reopen clears stale type error and sets DocumentOpenFailureError");
    dc->setStaleTypeError = NO;
    dc->returnNilWithoutError = NO;

    err = nil;
    dc->customError = [[NSError errorWithDomain: @"TestDomain" code: 42 userInfo: nil] retain];
    check(![dc reopenDocumentForURL: docURL withContentsOfURL: contentsURL error: &err],
          "reopen returns NO when makeDocument sets custom error");
    check(err != nil && [[err domain] isEqual: @"TestDomain"] && [err code] == 42,
          "reopen preserves custom error from makeDocument");
    [dc->customError release];
    dc->customError = nil;

    // Untitled reopen (url == nil) with UI enabled
    dc->createUI = YES;
    err = [NSError errorWithDomain: @"Stale" code: 1 userInfo: nil];
    check([dc reopenDocumentForURL: nil withContentsOfURL: contentsURL error: &err],
          "reopen untitled with valid contentsURL returns YES");
    TestDoc *untitled = [dc->lastMadeDoc retain];
    check(err == nil, "reopen clears outError on success");
    check(untitled != nil && [untitled fileURL] == nil, "reopened untitled doc has nil fileURL");
    check(untitled != nil && [untitled isDocumentEdited], "reopened untitled doc is marked edited");
    check(untitled != nil && [untitled->loadedContentsURL isEqual: contentsURL],
          "reopened untitled doc loaded contentsURL");
    check(untitled != nil && untitled->makeWindowControllersCount == 1 &&
          untitled->showWindowsCount == 1,
          "reopen creates and shows windows when shouldCreateUI is YES");

    // Clean up untitled doc via closeAllDocuments
    check([dc closeAllDocuments], "closeAllDocuments closes untitled doc");
    check([[dc documents] count] == 0 && untitled->closed, "documents empty and doc closed");
    check([dc closeAllDocuments], "closeAllDocuments with 0 docs returns YES");
    [untitled release];

    // Reopen with url != nil, shouldCreateUI == NO, and NULL error pointer
    dc->createUI = NO;
    check([dc reopenDocumentForURL: docURL withContentsOfURL: contentsURL error: NULL],
          "reopen with url, shouldCreateUI NO, and NULL error returns YES");
    TestDoc *savedDoc = [dc->lastMadeDoc retain];
    check(savedDoc != nil && [[savedDoc fileURL] isEqual: docURL],
          "reopened doc has target fileURL");
    check(savedDoc != nil && savedDoc->makeWindowControllersCount == 0 &&
          savedDoc->showWindowsCount == 0,
          "reopen skips window creation when shouldCreateUI is NO");

    // Reopen already-open url
    dc->createUI = YES;
    dc->lastMadeDoc = nil;
    err = nil;
    check([dc reopenDocumentForURL: docURL withContentsOfURL: contentsURL error: &err],
          "reopen already-open url returns YES");
    check(dc->lastMadeDoc == nil && [[dc documents] count] == 1,
          "reopen already-open url does not duplicate document");
    check(savedDoc->showWindowsCount == 1,
          "reopen already-open url shows existing windows");

    // Add a second document and test closeAllDocuments refusal
    TestDoc *d2 = [[TestDoc alloc] init];
    [dc addDocument: d2];
    d2->allowClose = NO;
    check(![dc closeAllDocuments], "closeAllDocuments returns NO when a doc refuses");
    check([[dc documents] count] == 2 && !d2->closed, "refusing doc stays open");

    // Test closeAllDocuments non-closing override guard (no infinite recursion)
    d2->allowClose = YES;
    d2->ignoreClose = YES;
    check(![dc closeAllDocuments], "closeAllDocuments returns NO if close does not remove doc");
    check([[dc documents] count] == 2, "doc still open after ignored close");

    // Test closeAllDocuments remove-and-readd guard
    d2->ignoreClose = NO;
    d2->readdOnClose = YES;
    check(![dc closeAllDocuments], "closeAllDocuments returns NO if close re-adds doc");
    check([[dc documents] count] == 2, "re-added doc still open after guarded close");

    // Test reviewUnsavedDocumentsWithAlertTitle:cancellable:
    d2->allowClose = NO;
    check(![dc reviewUnsavedDocumentsWithAlertTitle: @"Review" cancellable: YES],
          "reviewUnsavedDocuments returns NO when a doc refuses");
    check([[dc documents] count] == 2, "reviewUnsavedDocuments closes no docs on refusal");

    // Verify calling reviewUnsavedDocuments twice re-asks edited doc (no stale cache)
    [d2 updateChangeCount: NSChangeDone];
    d2->allowClose = YES;
    d2->askCount = 0;
    check([dc reviewUnsavedDocumentsWithAlertTitle: @"Review" cancellable: YES],
          "first reviewUnsavedDocuments on edited doc returns YES");
    check(d2->askCount == 1, "first review asked edited doc once");
    check([dc reviewUnsavedDocumentsWithAlertTitle: @"Review" cancellable: YES],
          "second reviewUnsavedDocuments on edited doc returns YES");
    check(d2->askCount == 2, "second review forgot cached answer and asked edited doc again");

    // Verify abandoned review returns NO promptly without hanging
    d2->abandonOnAsk = YES;
    check(![dc reviewUnsavedDocumentsWithAlertTitle: @"Review" cancellable: YES],
          "abandoned reviewUnsavedDocuments returns NO without hanging");

    // Async review
    d2->asyncClose = YES;
    check([dc reviewUnsavedDocumentsWithAlertTitle: @"Review" cancellable: YES],
          "reviewUnsavedDocuments returns YES asynchronously when all approve");
    check([[dc documents] count] == 2, "reviewUnsavedDocuments closes no docs on approval");

    // Async closeAllDocuments
    check([dc closeAllDocuments], "closeAllDocuments succeeds with async doc");
    check([[dc documents] count] == 0 && d2->closed && savedDoc->closed,
          "all docs closed after async closeAllDocuments");
    check([dc reviewUnsavedDocumentsWithAlertTitle: @"Review" cancellable: NO],
          "reviewUnsavedDocuments with 0 docs returns YES");

    [savedDoc release];
    [d2 release];
    [dc release];
    [pool drain];

    if (failures > 0) {
        printf("TOTAL FAILURES: %d\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
