/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/NSView.h>
#import <AppKit/NSOpenPanel.h>
#import <AppKit/NSTextField.h>
#import <Foundation/NSScriptCommand.h>

#import "NSKeyValueBinding/NSObject+BindingSupport.h"
#import "NSDocumentTypeName.h"
#import <AppKit/NSAlert.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSDocument.h>
#import <AppKit/NSDocumentController.h>
#import <AppKit/NSFileWrapper.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPageLayout.h>
#import <AppKit/NSPrintInfo.h>
#import <AppKit/NSPrintOperation.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSSavePanel.h>
#import <AppKit/NSWindowController.h>
#import <CoreServices/CoreServices.h>
#import <dispatch/dispatch.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <errno.h>
#include <limits.h>
#include <stdlib.h>
#include <sys/stat.h>
#if __BLOCKS__
#include <sys/stdio.h>
#endif
#include <unistd.h>
#include "darling-ustring.h"
#if __BLOCKS__
#include "NSDocumentWorkQueue.h"
#endif

@interface NSPrintOperation (DocumentPDF)
- (NSData *) _documentPDFData;
@end

@interface _NSDocumentPDFExport : NSDocument {
    NSData *_pdfData;
}
- (id) initWithPDFData: (NSData *) data;
@end

@implementation _NSDocumentPDFExport

- (id) initWithPDFData: (NSData *) data {
    if ((self = [super init]) != nil)
        _pdfData = [data retain];
    return self;
}

- (void) dealloc {
    [_pdfData release];
    [super dealloc];
}

- (NSData *) dataOfType: (NSString *) type error: (NSError **) error {
    return _pdfData;
}

@end

// Private: set on the document -duplicateAndReturnError: makes.
@interface NSDocument (NSDocumentDuplicationPrivate)
- (void) _setDuplicateBaseName: (NSString *) name contentsURL: (NSURL *) url;
@end

#if __BLOCKS__
// A subclass may call a completion handler on any thread; what follows can show
// an alert, which needs the main one.
static void onMainThread(void (^work)(void)) {
    if ([NSThread isMainThread])
        work();
    else
        dispatch_async(dispatch_get_main_queue(), work);
}
#endif /* __BLOCKS__ */

// The path with its symbolic links resolved, so that what a link points at is
// written and the link stays. A path that does not exist stays as it is.
static NSString *resolvedPath(NSString *path) {
    char buffer[PATH_MAX];

    if (path == nil ||
        realpath([path fileSystemRepresentation], buffer) == NULL)
        return path;
    return [[NSFileManager defaultManager]
            stringWithFileSystemRepresentation: buffer
                                        length: strlen(buffer)];
}

// Applications that override the old writing methods are given an autosave as
// Save To. AppKit release notes, OS X 10.8:
// https://developer.apple.com/library/archive/releasenotes/AppKit/RN-AppKitOlderNotes/
static NSSaveOperationType operationForOldWriter(NSSaveOperationType operation) {
    if (operation == NSAutosaveInPlaceOperation ||
        operation == NSAutosaveElsewhereOperation ||
        operation == NSAutosaveAsOperation)
        return NSSaveToOperation;
    return operation;
}

static NSError *fileError(NSInteger code, NSString *reason, NSString *path) {
    return [NSError
            errorWithDomain: NSCocoaErrorDomain
                       code: code
                   userInfo: [NSDictionary dictionaryWithObjectsAndKeys:
                                     reason, NSLocalizedDescriptionKey, path,
                                     NSFilePathErrorKey, nil]];
}

// A system call's failure as a Cocoa error of writing the file; the text is ours.
static NSError *writeError(int code, NSString *path) {
    NSBundle *bundle = [NSBundle bundleForClass: [NSDocument class]];
    NSInteger cocoaCode = NSFileWriteUnknownError;
    NSString *reason = NSLocalizedStringFromTableInBundle(
            @"The document could not be saved.", nil, bundle, @"");

    if (code == EACCES || code == EPERM) {
        cocoaCode = NSFileWriteNoPermissionError;
        reason = NSLocalizedStringFromTableInBundle(
                @"The document could not be saved because the file does not "
                @"allow writing.",
                nil, bundle, @"");
    } else if (code == EROFS) {
        cocoaCode = NSFileWriteVolumeReadOnlyError;
        reason = NSLocalizedStringFromTableInBundle(
                @"The document could not be saved because its volume is read "
                @"only.",
                nil, bundle, @"");
    } else if (code == ENOSPC || code == EDQUOT) {
        cocoaCode = NSFileWriteOutOfSpaceError;
        reason = NSLocalizedStringFromTableInBundle(
                @"The document could not be saved because there is not enough "
                @"space.",
                nil, bundle, @"");
    } else if (code == EISDIR) {
        cocoaCode = NSFileWriteFileExistsError;
        reason = NSLocalizedStringFromTableInBundle(
                @"The document could not be saved because a folder with that "
                @"name exists.",
                nil, bundle, @"");
    } else if (code == ENOENT) {
        cocoaCode = NSFileNoSuchFileError;
    }

    return fileError(cocoaCode, reason, path);
}

// A folder that is no package: replacing it removes everything in it.
static BOOL isPlainFolder(NSString *path) {
    struct stat info;
    NSNumber *isPackage = nil;

    return stat([path fileSystemRepresentation], &info) == 0 &&
           S_ISDIR(info.st_mode) &&
           !([[NSURL fileURLWithPath: path isDirectory: YES]
                     getResourceValue: &isPackage
                               forKey: NSURLIsPackageKey
                                error: NULL] &&
             [isPackage boolValue]);
}

// Whether two paths name one file, through links and whatever the file system
// makes of their case.
static BOOL isSameFile(NSString *path, NSString *other) {
    struct stat first, second;

    return path != nil && other != nil &&
           stat([path fileSystemRepresentation], &first) == 0 &&
           stat([other fileSystemRepresentation], &second) == 0 &&
           first.st_dev == second.st_dev && first.st_ino == second.st_ino;
}

static NSError *documentFeatureUnavailable(void) {
    return [NSError errorWithDomain: NSCocoaErrorDomain code: NSFeatureUnsupportedError userInfo: nil];
}

static void onDocumentMainThread(NSDocument *document, SEL selector, id argument) {
    if ([NSThread isMainThread])
        [document performSelector: selector withObject: argument];
    else
        [document performSelectorOnMainThread: selector withObject: argument waitUntilDone: NO];
}

#if __BLOCKS__
static bool documentWorkOnMainThread(void) {
    return [NSThread isMainThread];
}

@interface _NSDocumentMainTaskRunner : NSObject
+ (void) runNext;
@end

typedef struct DocumentBlockTask {
    DocumentMainTask task;
    void (^block)(void);
} DocumentBlockTask;

@implementation _NSDocumentMainTaskRunner

+ (void) runNext {
    documentMainTaskRunNext();
}

@end

// Also while a modal panel or a menu is open.
static void documentWorkWakeMainThread(void) {
    [_NSDocumentMainTaskRunner performSelectorOnMainThread: @selector(runNext)
                                          withObject: nil
                                       waitUntilDone: NO
                                               modes: [NSArray arrayWithObjects: NSDefaultRunLoopMode,
                                                                                 NSModalPanelRunLoopMode,
                                                                                 NSEventTrackingRunLoopMode, nil]];
}

static void runDocumentBlockTask(DocumentMainTask *task) {
    DocumentBlockTask *blockTask = (DocumentBlockTask *) task;
    void (^block)(void) = blockTask->block;

    free(blockTask);
    @try {
        block();
    } @finally {
        [block release];
    }
}

// Runs the block on the main thread, in order with all other work of documents
// there, also while the main thread waits for such work.
static void addDocumentMainTask(void (^block)(void)) {
    DocumentBlockTask *task = malloc(sizeof(DocumentBlockTask));

    task->task.run = runDocumentBlockTask;
    task->block = [block copy];
    documentMainTaskAdd(&task->task);
}

// The queues of one document.
@interface _NSDocumentWorkQueues : NSObject {
@public
    DocumentWorkQueue activities;
    DocumentWorkQueue fileAccess;
    // Only its address is used: the scope of -continueActivityUsingBlock:.
    char continuation;
}
@end

@implementation _NSDocumentWorkQueues
@end

static const char documentWorkQueuesKey;

static _NSDocumentWorkQueues *documentQueues(NSDocument *document) {
    @synchronized(document) {
        _NSDocumentWorkQueues *queues = objc_getAssociatedObject(document, &documentWorkQueuesKey);
        if (queues == nil) {
            queues = [[_NSDocumentWorkQueues alloc] init];
            objc_setAssociatedObject(document, &documentWorkQueuesKey, queues, OBJC_ASSOCIATION_RETAIN);
            [queues release];
        }
        return queues;
    }
}

static void insideDocumentScope(const void *owner, void (NS_NOESCAPE ^block)(void)) {
    DocumentWorkScope scope;

    documentWorkEnter(&scope, owner);
    @try {
        block();
    } @finally {
        documentWorkLeave(&scope);
    }
}

@interface _NSDocumentWork : NSObject {
@public
    DocumentWork work;
    NSDocument *document;
    void (^body)(void (^finished)(void));
}
- (void) run;
- (void) end;
@end

static void runDocumentWork(DocumentWork *work);
static void endDocumentWork(DocumentWork *work);

// Maps the structure back to the object that holds it.
static _NSDocumentWork *documentWorkObject(DocumentWork *work) {
    return (_NSDocumentWork *) ((char *) work -
                                ivar_getOffset(class_getInstanceVariable([_NSDocumentWork class], "work")));
}

@implementation _NSDocumentWork

- (void) run {
    // Released by -end, which the body can reach before it returns.
    [[self retain] autorelease];
    BOOL returned = NO;
    @try {
        insideDocumentScope(work.queue, ^{
            // The application can keep this block, and call it more than once:
            // it holds on to the object.
            body(^{
                documentWorkFinish(&work, true);
            });
        });
        returned = YES;
    } @finally {
        // Nobody is going to call the completion function after an exception.
        if (!returned)
            documentWorkFinish(&work, true);
        documentWorkFinish(&work, false);
    }
}

- (void) end {
    // The last reference to a document must not go on another thread.
    if (![NSThread isMainThread])
        [document performSelectorOnMainThread: @selector(self) withObject: nil waitUntilDone: NO];
    [document release];
    document = nil;
    [body release];
    body = nil;
    [self release];
}

@end

static void runDocumentWork(DocumentWork *work) {
    [documentWorkObject(work) run];
}

static void endDocumentWork(DocumentWork *work) {
    [documentWorkObject(work) end];
}

static void submitDocumentWork(NSDocument *document, DocumentWorkQueue *queue, DocumentWorkMode mode,
                               void (^body)(void (^finished)(void))) {
    _NSDocumentWork *request = [[_NSDocumentWork alloc] init];

    request->document = [document retain];
    request->body = [body copy];
    request->work.run = runDocumentWork;
    request->work.dispose = endDocumentWork;
    documentWorkSubmit(queue, &request->work, mode);
}

// A save whose writer runs in the background.
@interface _NSDocumentBackgroundSave : NSObject {
@public
    // The main thread may go on: the writer has what it needs, or has ended.
    bool unblocked;
    // The document knows the result.
    bool finished;
    int changeCount;
    BOOL changedMeanwhile;
}
@end

@implementation _NSDocumentBackgroundSave
@end

static const char documentBackgroundSaveKey;

// Those of all documents that have not finished.
static NSMutableArray *documentBackgroundSaves;
#endif

@implementation NSDocument

static int untitled_document_number = 0;

+ (NSArray *) readableTypes {
    NSArray *knownDocTypes =
            [[[NSBundle mainBundle] infoDictionary] objectForKey: @"CFBundleDocumentTypes"];
    NSMutableArray *readableTypes = [NSMutableArray array];

    for (NSDictionary *typeDict in knownDocTypes) {
        NSString *typeRole = [typeDict objectForKey: @"CFBundleTypeRole"];
        Class documentClass =
                NSClassFromString((NSString *) [typeDict objectForKey: @"NSDocumentClass"]);
        if (documentClass == self && ([typeRole isEqualToString: @"Viewer"] ||
                                      [typeRole isEqualToString: @"Editor"])) {
            [readableTypes addObjectsFromArray: NSDocumentTypeNamesForInfo(typeDict)];
        }
    }

    return [NSArray arrayWithArray: readableTypes];
}

+ (NSArray *) writableTypes {
    NSArray *knownDocTypes =
            [[[NSBundle mainBundle] infoDictionary] objectForKey: @"CFBundleDocumentTypes"];
    NSMutableArray *writableTypes = [NSMutableArray array];

    for (NSDictionary *typeDict in knownDocTypes) {
        NSString *typeRole = [typeDict objectForKey: @"CFBundleTypeRole"];
        Class documentClass =
                NSClassFromString((NSString *) [typeDict objectForKey: @"NSDocumentClass"]);
        if (documentClass == self && [typeRole isEqualToString: @"Editor"]) {
            [writableTypes addObjectsFromArray: NSDocumentTypeNamesForInfo(typeDict)];
        }
    }

    return [NSArray arrayWithArray: writableTypes];
}

+ (BOOL) isNativeType: (NSString *) type {
    BOOL result = NO;
    NSArray *knownDocTypes =
            [[[NSBundle mainBundle] infoDictionary] objectForKey: @"CFBundleDocumentTypes"];

    for (NSDictionary *typeDict in knownDocTypes) {
        NSString *typeRole = [typeDict objectForKey: @"CFBundleTypeRole"];
        Class documentClass =
                NSClassFromString((NSString *) [typeDict objectForKey: @"NSDocumentClass"]);
        result |= documentClass == self &&
                  [typeRole isEqualToString: @"Editor"] &&
                  NSDocumentInfoHasTypeName(typeDict, type);
    }

    return result;
}

- (BOOL) _isSelectorOverridden: (SEL) selector {
    IMP mine = [NSDocument instanceMethodForSelector: selector];
    IMP theirs = [self methodForSelector: selector];

    return mine != theirs;
}

- (instancetype) init {
    self = [super init];
    if (self) {
        NS_EXTRA(NSDocument, self)->_windowControllers = [NSMutableArray new];
        NS_EXTRA(NSDocument, self)->_untitledNumber = untitled_document_number++;
        NS_EXTRA(NSDocument, self)->_hasUndoManager = YES;
        NS_EXTRA(NSDocument, self)->_activeEditors = [NSMutableArray new];
    }
    return self;
}

- (instancetype) initWithType: (NSString *) type error: (NSError **) error {
    [self init];
    [self setFileType: type];
    return self;
}

- (NSDate *) _dateOfFile {
    NSString *path = [NS_EXTRA(NSDocument, self)->_fileURL path];
    return [[[NSFileManager defaultManager] fileAttributesAtPath: path
                                                    traverseLink: YES]
            objectForKey: NSFileModificationDate];
}

// Called after each load and save.
- (void) _updateFileModificationDate {
    if (NS_EXTRA(NSDocument, self)->_fileURL == nil)
        return;
    [self _recordFileModificationDate: [self _dateOfFile]];
}

- (void) _recordFileModificationDate: (NSDate *) date {
    [self setFileModificationDate: date];
    [NS_EXTRA(NSDocument, self)->_recordedFileDate release];
    NS_EXTRA(NSDocument, self)->_recordedFileDate = [date copy];
    [NS_EXTRA(NSDocument, self)->_agreedFileDate release];
    NS_EXTRA(NSDocument, self)->_agreedFileDate = nil;
}

// Whether another program changed the file since the document last read or
// wrote it, by its modification date: it has neither the date in
// -fileModificationDate, which an application may set, nor the one recorded at
// the last load or save. This is derived from four cases on macOS 26.7.3 (hosted
// runs 53085100681 to 53086373980), not documented. With no
// -fileModificationDate there is nothing to compare with.
// https://developer.apple.com/documentation/appkit/nsdocument/filemodificationdate
- (BOOL) _isFileChangedByAnotherProcess {
    NSDate *date = [self _dateOfFile];

    return NS_EXTRA(NSDocument, self)->_fileModificationDate != nil &&
           date != nil &&
           ![date isEqualToDate: NS_EXTRA(NSDocument, self)->_fileModificationDate] &&
           ![date isEqualToDate: NS_EXTRA(NSDocument, self)->_recordedFileDate];
}

// The code macOS fails with when an autosave in place or an explicit save meets a
// file another program changed (macOS 26.7.3, public API; hosted runs
// 53085100681 and 53085780783). It has no public name. The text is ours.
enum { ChangedByAnotherProcessErrorCode = 67000 };

- (NSError *) _changedByAnotherProcessError {
    NSString *reason = NSLocalizedStringFromTableInBundle(
            @"The document could not be saved because another "
            @"program has changed its file.",
            nil, [NSBundle bundleForClass: [NSDocument class]], @"");

    return [NSError
            errorWithDomain: NSCocoaErrorDomain
                       code: ChangedByAnotherProcessErrorCode
                   userInfo: [NSDictionary
                                     dictionaryWithObject: reason
                                                   forKey: NSLocalizedDescriptionKey]];
}

// A document that autosaves in place does not overwrite another program's
// changes to its own file, unless the user agreed in
// -saveDocumentWithDelegate:... to lose the version they were asked about. macOS
// writes an explicit save for any other document (hosted run 53086373980).
- (BOOL) _refusesSaveOperation: (NSSaveOperationType) operation
                        toPath: (NSString *) path
{
    if (operation != NSSaveOperation && operation != NSAutosaveInPlaceOperation)
        return NO;

    NSString *own = [[NS_EXTRA(NSDocument, self)->_fileURL path]
            stringByResolvingSymlinksInPath];
    if (![[self class] autosavesInPlace] ||
        ![[path stringByResolvingSymlinksInPath] isEqualToString: own] ||
        ![self _isFileChangedByAnotherProcess])
        return NO;

    return operation != NSSaveOperation ||
           ![[self _dateOfFile]
                   isEqualToDate: NS_EXTRA(NSDocument, self)->_agreedFileDate];
}

// A failed autosave leaves the document edited and keeps failing, so the user is
// told, once until the file's date is recorded again (a save or a revert): not at
// every autosave.
- (void) _reportFailedAutosave: (NSError *) error {
    if (NS_EXTRA(NSDocument, self)->_autosaveFailureReported ||
        ([[error domain] isEqualToString: NSCocoaErrorDomain] &&
         [error code] == NSUserCancelledError))
        return;

    // Not on top of a sheet, which may be the question asked on closing.
    NSInteger count = (NSInteger) [NS_EXTRA(NSDocument, self)->_windowControllers count];
    while (--count >= 0) {
        NSWindowController *controller =
                [NS_EXTRA(NSDocument, self)->_windowControllers objectAtIndex: count];
        if ([controller isWindowLoaded] && [[controller window] attachedSheet] != nil)
            return;
    }

    // Recorded first: presenting runs the event loop.
    NS_EXTRA(NSDocument, self)->_autosaveFailureReported = YES;

    NSLog(@"%@: %@", [self displayName], [error localizedDescription]);
    [self presentError: error];
}

// Once the document has been read again, an action registered before would change
// the fresh contents, count as undoing a change and be autosaved into the file.
// macOS empties the stack, groups still open included (hosted run 53104916576);
// -removeAllActions keeps those here, so they are closed first, without counting
// as changes: an old revert method may already have cleared the count.
//
// Reverting from inside an undo or redo action leaves the groups to the manager,
// which closes its own when the action returns. What the action registers until
// then is removed once the manager has finished.
- (void) _discardUndoActions {
    NSUndoManager *undoManager = [self undoManager];
    if ([undoManager isUndoing] || [undoManager isRedoing]) {
        [self _setRevertedInUndoManager: undoManager];
    } else {
        [self _setRevertedInUndoManager: nil];
        // No more rounds than there are groups now: an observer can open a new
        // one each time one closes.
        NSInteger rounds = [undoManager groupingLevel];
        NS_EXTRA(NSDocument, self)->_discardingUndoActions = YES;
        @try {
            while (rounds-- > 0 && [undoManager groupingLevel] > 0)
                [undoManager endUndoGrouping];
        } @finally {
            NS_EXTRA(NSDocument, self)->_discardingUndoActions = NO;
        }
    }
    [undoManager removeAllActions];
    // Where -removeAllActions ends an undo that an exception left unfinished, that undo never
    // reports that it is done, and the next one is to count.
    if (![undoManager isUndoing] && ![undoManager isRedoing])
        [self _setRevertedInUndoManager: nil];
}

// The manager that was undoing or redoing at a revert, and the observers that
// tell when it is done. The document's own manager is observed already.
- (void) _setRevertedInUndoManager: (NSUndoManager *) undoManager {
    NSUndoManager *previous = NS_EXTRA(NSDocument, self)->_revertedInUndo;
    NSUndoManager *own = NS_EXTRA(NSDocument, self)->_undoManager;
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    if (undoManager == previous)
        return;

    if (previous != nil && previous != own) {
        [center removeObserver: self
                          name: NSUndoManagerDidUndoChangeNotification
                        object: previous];
        [center removeObserver: self
                          name: NSUndoManagerDidRedoChangeNotification
                        object: previous];
    }
    if (undoManager != nil && undoManager != own) {
        [center addObserver: self
                   selector: @selector(_undoManagerDidUndoChange:)
                       name: NSUndoManagerDidUndoChangeNotification
                     object: undoManager];
        [center addObserver: self
                   selector: @selector(_undoManagerDidRedoChange:)
                       name: NSUndoManagerDidRedoChangeNotification
                     object: undoManager];
    }
    NS_EXTRA(NSDocument, self)->_revertedInUndo = undoManager;
}

// The end of an undo or redo during which the document was reverted: nothing of
// it is kept, and it does not count as a change.
- (BOOL) _finishRevertInUndoManager: (NSUndoManager *) undoManager {
    if (undoManager != NS_EXTRA(NSDocument, self)->_revertedInUndo)
        return NO;

    [self _setRevertedInUndoManager: nil];
    [undoManager removeAllActions];
    return YES;
}

// For a revert that failed without saying why.
- (NSError *) _revertFailedError {
    NSString *reason = NSLocalizedStringFromTableInBundle(
            @"The document could not be reverted.", nil,
            [NSBundle bundleForClass: [NSDocument class]], @"");

    return [NSError
            errorWithDomain: NSCocoaErrorDomain
                       code: NSFileReadUnknownError
                   userInfo: [NSDictionary
                                     dictionaryWithObject: reason
                                                   forKey: NSLocalizedDescriptionKey]];
}

// A cancelled save says nothing.
- (void) _presentSaveError: (NSError *) error {
    if ([[error domain] isEqualToString: NSCocoaErrorDomain] && [error code] == NSUserCancelledError)
        [self willNotPresentError: error];
    else
        [self presentError: error];
}

// The old writing methods answer only yes or no: what the default ones know
// about a failure is kept for whoever called them.
- (void) _setOldWriterError: (NSError *) error {
    [error retain];
    [NS_EXTRA(NSDocument, self)->_oldWriterError release];
    NS_EXTRA(NSDocument, self)->_oldWriterError = error;
}

- (BOOL) _runOldWriterOnFile: (NSString *) path
                      ofType: (NSString *) type
               saveOperation: (NSSaveOperationType) operation
                       error: (NSError **) error
{
    [self _setOldWriterError: nil];
    if ([self writeWithBackupToFile: path
                             ofType: type
                      saveOperation: operation])
        return YES;
    if (error != NULL) {
        NSError *known = [[NS_EXTRA(NSDocument, self)->_oldWriterError retain]
                autorelease];
        *error = known != nil ? known : [self _saveFailedError];
    }
    return NO;
}

// For a save that failed without saying why.
- (NSError *) _saveFailedError {
    NSString *reason = NSLocalizedStringFromTableInBundle(
            @"The document could not be saved.", nil,
            [NSBundle bundleForClass: [NSDocument class]], @"");

    return [NSError
            errorWithDomain: NSCocoaErrorDomain
                       code: NSFileWriteUnknownError
                   userInfo: [NSDictionary
                                     dictionaryWithObject: reason
                                                   forKey: NSLocalizedDescriptionKey]];
}

- (instancetype) initWithContentsOfURL: (NSURL *) url
                                ofType: (NSString *) type
                                 error: (NSError **) error
{
    if ([self _isSelectorOverridden: @selector(initWithContentsOfFile:
                                                               ofType:)]) {
        if ([self initWithContentsOfFile: [url path] ofType: type] == nil)
            return nil;
    } else {
        [self init];
        [self setFileURL: url];
        [self setFileType: type];
        if (![self readFromURL: url ofType: type error: error]) {
            [self dealloc];
            return nil;
        }
    }
    [self _updateFileModificationDate];
    return self;
}

- (instancetype) initForURL: (NSURL *) url
          withContentsOfURL: (NSURL *) contentsURL
                     ofType: (NSString *) type
                      error: (NSError **) error
{
    [self init];
    [self setFileURL: url];
    [self setFileType: type];
    if (contentsURL != nil) {
        if (![self readFromURL: contentsURL ofType: type error: error]) {
            [self dealloc];
            return nil;
        }
    }
    [self _updateFileModificationDate];
    return self;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];

    // A controller that outlives a document it still has must not keep pointing at it.
    for (NSWindowController *controller in NS_EXTRA(NSDocument, self)->_windowControllers)
        if ([controller document] == self)
            [controller setDocument: nil];

    [NS_EXTRA(NSDocument, self)->_windowControllers release];
    [NS_EXTRA(NSDocument, self)->_fileURL release];
    [NS_EXTRA(NSDocument, self)->_fileType release];
    [NS_EXTRA(NSDocument, self)->_fileModificationDate release];
    [NS_EXTRA(NSDocument, self)->_recordedFileDate release];
    [NS_EXTRA(NSDocument, self)->_agreedFileDate release];
    [NS_EXTRA(NSDocument, self)->_oldWriterError release];
    [NS_EXTRA(NSDocument, self)->_lastComponentOfFileName release];
    [NS_EXTRA(NSDocument, self)->_autosavedContentsFileURL release];
    [NS_EXTRA(NSDocument, self)->_printInfo release];
    // An undo action of its own can free the document, as above.
    [NS_EXTRA(NSDocument, self)->_undoManager autorelease];
    [NS_EXTRA(NSDocument, self)->_activeEditors release];
    [NS_EXTRA(NSDocument, self)->_displayName release];
    [NS_EXTRA(NSDocument, self)->_duplicateBaseName release];
    [NS_EXTRA(NSDocument, self)->_presenterQueue release];

    NS_EXTRA_FREE(NSDocument, self);
    [super dealloc];
}

// NSDocument conforms to NSFilePresenter (documented). The protocol requires these two; the other methods are
// optional. QUIRK: the presented item is the document's file URL (nil for a document that has none). Not documented.
// The queue is serial: the protocol says only that the presenter must provide one for its notifications.
// Test: appkit-document-file-presenter
- (NSURL *) presentedItemURL {
    @synchronized(self) {
        return [[NS_EXTRA(NSDocument, self)->_fileURL retain] autorelease];
    }
}

- (NSOperationQueue *) presentedItemOperationQueue {
    @synchronized(self) {
        if (NS_EXTRA(NSDocument, self)->_presenterQueue == nil) {
            NS_EXTRA(NSDocument, self)->_presenterQueue = [[NSOperationQueue alloc] init];
            [NS_EXTRA(NSDocument, self)->_presenterQueue setMaxConcurrentOperationCount: 1];
        }
        return NS_EXTRA(NSDocument, self)->_presenterQueue;
    }
}

- (NSURL *) autosavedContentsFileURL {
    return NS_EXTRA(NSDocument, self)->_autosavedContentsFileURL;
}

- (NSDate *) fileModificationDate {
    return NS_EXTRA(NSDocument, self)->_fileModificationDate;
}

- (NSURL *) fileURL {
    return NS_EXTRA(NSDocument, self)->_fileURL;
}

- (NSPrintInfo *) printInfo {
    return NS_EXTRA(NSDocument, self)->_printInfo ? NS_EXTRA(NSDocument, self)->_printInfo : [NSPrintInfo sharedPrintInfo];
}

- (NSString *) fileType {
    NSString *result = NS_EXTRA(NSDocument, self)->_fileType;

    if (result == nil) {
        // when `_fileType` is `nil`, it seems this method returns the first element of `[self writableTypesForSaveOperation: NSSaveOperation]`.
        // i initially thought that `_fileType` was merely initialized to this value in `init`, but it turns out that setting it to `nil` and then
        // querying it returns the default value again. checking for it here is simpler than initializing it in `init` + resetting it in `setFileType:`.
        // plus, it seems that certain programs (Xcode, of course) depend on this being checked here rather than in `init` (and without ever calling `setFileType:`).
        result = [self writableTypesForSaveOperation: NSSaveOperation].firstObject;
    }

    return [[result retain] autorelease];
}

- (BOOL) hasUndoManager {
    return NS_EXTRA(NSDocument, self)->_hasUndoManager;
}

- (NSUndoManager *) undoManager {
    if (NS_EXTRA(NSDocument, self)->_undoManager == nil && NS_EXTRA(NSDocument, self)->_hasUndoManager == YES) {
        [self setUndoManager: [[NSUndoManager new] autorelease]];
    }

    return NS_EXTRA(NSDocument, self)->_undoManager;
}

- (void) setAutosavedContentsFileURL: (NSURL *) url {
    url = [url copy];
    [NS_EXTRA(NSDocument, self)->_autosavedContentsFileURL release];
    NS_EXTRA(NSDocument, self)->_autosavedContentsFileURL = url;
}

- (void) setFileModificationDate: (NSDate *) value {
    value = [value copy];
    [NS_EXTRA(NSDocument, self)->_fileModificationDate release];
    NS_EXTRA(NSDocument, self)->_fileModificationDate = value;
    NS_EXTRA(NSDocument, self)->_autosaveFailureReported = NO;
}

- (void) setFileURL: (NSURL *) url {
    url = [url copy];
    // A presenter's queue reads the URL through -presentedItemURL while this runs on the main thread.
    @synchronized(self) {
        [NS_EXTRA(NSDocument, self)->_fileURL release];
        NS_EXTRA(NSDocument, self)->_fileURL = url;
    }
    // QUIRK: assigning a file URL (or nil) discards a name given with
    // -setDisplayName:, so the name derived from the file shows again.
    // Not documented. Evidence: black-box observation on macOS 26.7.3 and
    // 10.14.4 (tier 2, see the test).
    // Test: appkit-document-display-name (set name, then setFileURL:)
    [NS_EXTRA(NSDocument, self)->_displayName release];
    NS_EXTRA(NSDocument, self)->_displayName = nil;
    NS_EXTRA(NSDocument, self)->_displayNameReset = NO;
    [NS_EXTRA(NSDocument, self)->_windowControllers makeObjectsPerformSelector: @selector
                        (synchronizeWindowTitleWithDocumentName)];
}

- (void) setPrintInfo: (NSPrintInfo *) value {
    value = [value copy];
    [NS_EXTRA(NSDocument, self)->_printInfo release];
    NS_EXTRA(NSDocument, self)->_printInfo = value;
}

- (void) setFileType: (NSString *) type {
    type = [type copy];
    [NS_EXTRA(NSDocument, self)->_fileType release];
    NS_EXTRA(NSDocument, self)->_fileType = type;
}

- (void) setHasUndoManager: (BOOL) flag {
    NS_EXTRA(NSDocument, self)->_hasUndoManager = flag;
    if (flag == YES && NS_EXTRA(NSDocument, self)->_undoManager == nil)
        [self undoManager];
    else if (flag == NO && NS_EXTRA(NSDocument, self)->_undoManager != nil)
        [self setUndoManager: nil];
    // Also where -undoManager is overridden and there is none of our own.
    if (flag == NO)
        [self _setRevertedInUndoManager: nil];
}

- (void) setUndoManager: (NSUndoManager *) undoManager {
    // A manager that is replaced may never report that it is done.
    if (undoManager != NS_EXTRA(NSDocument, self)->_undoManager)
        [self _setRevertedInUndoManager: nil];

    // Before the old one is released: they may be the same object.
    [undoManager retain];

    if (NS_EXTRA(NSDocument, self)->_undoManager != nil) {
        [[NSNotificationCenter defaultCenter]
                removeObserver: self
                          name: NSUndoManagerDidUndoChangeNotification
                        object: NS_EXTRA(NSDocument, self)->_undoManager];
        [[NSNotificationCenter defaultCenter]
                removeObserver: self
                          name: NSUndoManagerDidRedoChangeNotification
                        object: NS_EXTRA(NSDocument, self)->_undoManager];
        [[NSNotificationCenter defaultCenter]
                removeObserver: self
                          name: NSUndoManagerWillCloseUndoGroupNotification
                        object: NS_EXTRA(NSDocument, self)->_undoManager];
        // Not released at once: an action of that manager may be what replaces it, and the
        // manager is still in its -undo then.
        [NS_EXTRA(NSDocument, self)->_undoManager autorelease];
    }

    NS_EXTRA(NSDocument, self)->_undoManager = undoManager;

    if (undoManager) {
        // Only add observers if we have an undoManager we're concerned about
        [[NSNotificationCenter defaultCenter]
                addObserver: self
                   selector: @selector(_undoManagerDidUndoChange:)
                       name: NSUndoManagerDidUndoChangeNotification
                     object: NS_EXTRA(NSDocument, self)->_undoManager];
        [[NSNotificationCenter defaultCenter]
                addObserver: self
                   selector: @selector(_undoManagerDidRedoChange:)
                       name: NSUndoManagerDidRedoChangeNotification
                     object: NS_EXTRA(NSDocument, self)->_undoManager];
        [[NSNotificationCenter defaultCenter]
                addObserver: self
                   selector: @selector(_undoManagerDidCloseGroup:)
                       name: NSUndoManagerWillCloseUndoGroupNotification
                     object: NS_EXTRA(NSDocument, self)->_undoManager];
    }
}

- (NSUndoManager *) windowWillReturnUndoManager: (NSWindow *) window {
    if (NS_EXTRA(NSDocument, self)->_hasUndoManager)
        return [self undoManager];

    return nil;
}

// There's no separate autosave state: unsaved edits are unautosaved.
- (BOOL) hasUnautosavedChanges {
    return [self isDocumentEdited];
}

- (NSString *) autosavingFileType {
    return [self fileType];
}

- (void) setLastComponentOfFileName: (NSString *) name {
    name = [name copy];
    [NS_EXTRA(NSDocument, self)->_lastComponentOfFileName release];
    NS_EXTRA(NSDocument, self)->_lastComponentOfFileName = name;
}

- (NSString *) windowNibName {
    return nil;
}

- (void) setWindow: (NSWindow *) window {
    [[NS_EXTRA(NSDocument, self)->_windowControllers objectAtIndex: 0] setWindow: window];
}

- (void) windowControllerDidLoadNib: (NSWindowController *) controller {
    // do nothing
}

- (void) windowControllerWillLoadNib: (NSWindowController *) controller {
    // do nothing
}

- (void) showWindows {
    NS_EXTRA(NSDocument, self)->_closedDocument = NO;
    [NS_EXTRA(NSDocument, self)->_windowControllers makeObjectsPerformSelector: @selector(showWindow:)
                                        withObject: self];
}

// Private: in Preview 26, Preview's own code sends it, from a main queue block
// during launch, to an object that did not respond. GUESS: the object is an
// NSDocument, the message is a notice that the windows were shown, there is
// nothing to do for it in Darling, and -showWindows does not send it (if an app
// sends it itself, an override would run twice).
// Test: tests/appkit-document-windows-did-show.m
- (void) _windowsDidShow {
}

- (void) makeWindowControllers {
    NSString *nibName = [self windowNibName];

    if (nibName != nil) {
        NSWindowController *controller = [[[NSWindowController alloc]
                initWithWindowNibName: nibName
                                owner: self] autorelease];

        [self addWindowController: controller];
    }
}

- (NSArray *) windowControllers {
    return NS_EXTRA(NSDocument, self)->_windowControllers;
}

// A window controller belongs to one document: adding it here takes it away from
// the document it had.
- (void) addWindowController: (NSWindowController *) controller {
    NS_EXTRA(NSDocument, self)->_closedDocument = NO;
    [controller retain];

    if ([controller document] != self)
        [[controller document] removeWindowController: controller];

    NSMutableArray *controllers = NS_EXTRA(NSDocument, self)->_windowControllers;
    if ([controllers indexOfObjectIdenticalTo: controller] == NSNotFound)
        [controllers addObject: controller];
    if ([controller document] != self)
        [controller setDocument: self];
    [controller release];
}

- (void) removeWindowController: (NSWindowController *) controller {
    NSMutableArray *controllers = NS_EXTRA(NSDocument, self)->_windowControllers;

    // Another document's controller is left alone.
    if ([controllers indexOfObjectIdenticalTo: controller] == NSNotFound)
        return;

    [controller retain];
    [controllers removeObjectIdenticalTo: controller];
    [controller setDocument: nil];
    [controller release];
}

// NSDocument.h: the name the document is given for presentation; nil goes back
// to the default name.
- (void) setDisplayName: (NSString *) displayNameOrNil {
    NSString *name = [displayNameOrNil copy];

    [NS_EXTRA(NSDocument, self)->_displayName release];
    NS_EXTRA(NSDocument, self)->_displayName = name;
    // QUIRK: setting nil makes -displayName answer the "Untitled" default even when the document
    // has a file URL, until a file URL is assigned again. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 and 10.14.4 (tier 2).
    // Test: tests/appkit-document-display-name.m (nil after a file URL)
    NS_EXTRA(NSDocument, self)->_displayNameReset = (name == nil);
}

- (NSString *) displayName {
    if (NS_EXTRA(NSDocument, self)->_displayName != nil)
        return NS_EXTRA(NSDocument, self)->_displayName;
    if (NS_EXTRA(NSDocument, self)->_fileURL == nil || NS_EXTRA(NSDocument, self)->_displayNameReset) {
        NSString *untitledName = NSLocalizedStringFromTableInBundle(
                @"Untitled", nil, [NSBundle bundleForClass: [NSDocument class]],
                @"The name of a untitled document");
        if (NS_EXTRA(NSDocument, self)->_untitledNumber != 0)
            return [NSString
                    stringWithFormat: @"%@ %d", untitledName, NS_EXTRA(NSDocument, self)->_untitledNumber];
        else
            return untitledName;
    } else {
        return [[NSFileManager defaultManager]
                displayNameAtPath: [NS_EXTRA(NSDocument, self)->_fileURL path]];
    }
}

- (NSWindow *) windowForSheet {
    if ([NS_EXTRA(NSDocument, self)->_windowControllers count] > 0) {
        NSWindow *check = [[NS_EXTRA(NSDocument, self)->_windowControllers objectAtIndex: 0] window];

        if (check != nil)
            return check;
    }

    return [NSApp mainWindow];
}

- (BOOL) isDocumentEdited {
    return NS_EXTRA(NSDocument, self)->_changeCount != 0 || [NS_EXTRA(NSDocument, self)->_activeEditors count] > 0;
}

- (BOOL) isDraft {
    return NS_EXTRA(NSDocument, self)->_draft;
}

- (void) setDraft: (BOOL) value {
    NS_EXTRA(NSDocument, self)->_draft = value;
}

// https://developer.apple.com/documentation/appkit/nsdocument/autosavesinplace
// Subclasses override it to autosave in place; the default is NO.
+ (BOOL) autosavesInPlace {
    return NO;
}

- (void) updateChangeCount: (NSDocumentChangeType) changeType {
    int count = [NS_EXTRA(NSDocument, self)->_windowControllers count];

#if __BLOCKS__
    _NSDocumentBackgroundSave *save = objc_getAssociatedObject(self, &documentBackgroundSaveKey);
    if (save != nil)
        save->changedMeanwhile = YES;
#endif

    // GUESS: NSChangeDiscardable is a flag that combines with the other types ("Done | Discardable"); it is taken as the type
    // alone here, the documentation of what makes a change discardable is not applied.
    switch ((NSDocumentChangeType) (changeType & ~NSChangeDiscardable)) {
    case NSChangeDone:
        NS_EXTRA(NSDocument, self)->_changeCount++;
        break;

    case NSChangeUndone:
        NS_EXTRA(NSDocument, self)->_changeCount--;
        break;

    case NSChangeCleared:
        NS_EXTRA(NSDocument, self)->_changeCount = 0;
        break;

    // Autosaving does not change what the document holds, and there is no separate autosaved state here (see
    // -hasUnautosavedChanges), so nothing is rescheduled either: the document would be autosaved again every delay.
    case NSChangeAutosaved:
        return;

    case NSChangeReadOtherContents:
        NSUnimplementedMethod();
        break;

    case NSChangeRedone:
        NS_EXTRA(NSDocument, self)->_changeCount++; //Opposite of Undo - this may be wrong
        break;
    }

    BOOL edited = [self isDocumentEdited];
    while (--count >= 0)
        [[NS_EXTRA(NSDocument, self)->_windowControllers objectAtIndex: count] setDocumentEdited: edited];

    [self scheduleAutosaving];
}

// https://developer.apple.com/documentation/appkit/nsdocument/scheduleautosaving()
// "The default implementation of this method checks to see if autosaving is turned on and, if so and if
// [self hasUnautosavedChanges] returns true, schedules an NSTimer to invoke
// autosave(withDelegate:didAutosave:contextInfo:) in the future. If [self hasUnautosavedChanges] returns false it
// unschedules any previously scheduled timer. It takes care not to cause [the autosave] to be invoked before a previous
// invocation caused by it has finished. [...] You can override this method to control when exactly periodic autosaving
// happens. It is invoked by updateChangeCount(_:) and updateChangeCount(withToken:for:)."
// Autosaving is on when the document controller's autosavingDelay is above 0. The timer invokes the private
// _autosaveAfterDelay, which autosaves through -autosaveWithImplicitCancellability:completionHandler: because
// -autosaveDocumentWithDelegate:didAutosaveSelector:contextInfo: is not implemented here.
- (void) scheduleAutosaving {
    NSTimeInterval delay = [[NSDocumentController sharedDocumentController] autosavingDelay];
    // The change count must also be non-zero: an active editor keeps -hasUnautosavedChanges true after a save, which would
    // reschedule an autosave after every save.
    // A closed document is not autosaved: an application that ends text editing
    // while the windows close would otherwise write what was just discarded.
    BOOL wanted = !NS_EXTRA(NSDocument, self)->_closedDocument && delay > 0 &&
                  [self hasUnautosavedChanges] &&
                  NS_EXTRA(NSDocument, self)->_changeCount != 0;

    if (wanted && !NS_EXTRA(NSDocument, self)->_autosaveScheduled) {
        NS_EXTRA(NSDocument, self)->_autosaveScheduled = YES;
        [self performSelector: @selector(_autosaveAfterDelay) withObject: nil afterDelay: delay];
    } else if (!wanted && NS_EXTRA(NSDocument, self)->_autosaveScheduled) {
        NS_EXTRA(NSDocument, self)->_autosaveScheduled = NO;
        [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(_autosaveAfterDelay) object: nil];
    }
}

// Save To exports a copy and autosaving elsewhere writes a side file: neither
// saves the document, so its file, its modification date and its unsaved
// changes stay as they are.
// https://developer.apple.com/documentation/appkit/nsdocument/saveoperationtype
static BOOL writesACopy(NSSaveOperationType operation) {
    return operation == NSSaveToOperation ||
           operation == NSAutosaveElsewhereOperation;
}

// A copy can be written onto the document's own file, which then holds what the
// document wrote: its new date is not another program's. Whether macOS also
// clears the edits then is not measured, so they stay.
- (void) _recordDateIfOwnFile: (NSString *) path {
    if (isSameFile(path, [NS_EXTRA(NSDocument, self)->_fileURL path]))
        [self _updateFileModificationDate];
}

// Whether a save to the path writes the document's own file while nobody else
// has changed it, and which item that file is before the write.
- (BOOL) _isWriteOfUnchangedFile: (NSString *) path info: (struct stat *) info {
    NSString *own = [NS_EXTRA(NSDocument, self)->_fileURL path];

    NS_EXTRA(NSDocument, self)->_wroteAside = NO;
    return isSameFile(path, own) && ![self _isFileChangedByAnotherProcess] &&
           stat([own fileSystemRepresentation], info) == 0;
}

// A writer that fails half way can have written into that file. The date it then
// has is the document's doing and must not stop the next save. Another program
// that replaced the file meanwhile is still noticed, by the new item; one that
// wrote into the same item during the failed write cannot be told apart.
- (void) _recordDateOfFailedWrite: (const struct stat *) before {
    struct stat after;
    NSString *own = [NS_EXTRA(NSDocument, self)->_fileURL path];

    // A save that wrote beside the file left it alone: the date is not ours.
    if (NS_EXTRA(NSDocument, self)->_wroteAside ||
        stat([own fileSystemRepresentation], &after) != 0 ||
        after.st_dev != before->st_dev || after.st_ino != before->st_ino)
        return;
    [NS_EXTRA(NSDocument, self)->_recordedFileDate release];
    NS_EXTRA(NSDocument, self)->_recordedFileDate = [[self _dateOfFile] copy];
}

- (id) changeCountTokenForSaveOperation: (NSSaveOperationType) saveOperation {
    (void) saveOperation;
    return [NSNumber numberWithInt: NS_EXTRA(NSDocument, self)->_changeCount];
}

- (void) updateChangeCountWithToken: (id) changeCountToken
                   forSaveOperation: (NSSaveOperationType) saveOperation
{
    if (writesACopy(saveOperation))
        return;

    if (saveOperation == NSAutosaveInPlaceOperation ||
        saveOperation == NSAutosaveAsOperation) {
        [self _updateFileModificationDate];
        return;
    }

    if ([changeCountToken isKindOfClass: [NSNumber class]]) {
        NS_EXTRA(NSDocument, self)->_changeCount -= [changeCountToken intValue];
    } else {
        NS_EXTRA(NSDocument, self)->_changeCount = 0;
    }
    [self _updateFileModificationDate];

    BOOL edited = [self isDocumentEdited];
    NSInteger count = (NSInteger) [NS_EXTRA(NSDocument, self)->_windowControllers count];
    while (--count >= 0)
        [[NS_EXTRA(NSDocument, self)->_windowControllers objectAtIndex: count] setDocumentEdited: edited];

    [self scheduleAutosaving];
}

- (void) _autosaveAfterDelay {
    NS_EXTRA(NSDocument, self)->_autosaveScheduled = NO;
    // Autosave is implicit: it leaves the document edited when it fails, and the
    // failure is reported once. The method takes a block, so a slice without
    // Blocks has none to call.
#if __BLOCKS__
    [self autosaveWithImplicitCancellability: YES
                           completionHandler: ^(NSError *error) {
                               if (error != nil)
                                   onMainThread(^{
                                       [self _reportFailedAutosave: error];
                                   });
                           }];
#endif /* __BLOCKS__ */
}

- (BOOL) readFromData: (NSData *) data
               ofType: (NSString *) type
                error: (NSError **) error
{
    if ([self _isSelectorOverridden: @selector(loadDataRepresentation:ofType:)])
        return [self loadDataRepresentation: data ofType: type];
    else {
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[%@ %s]", [self class], sel_getName(_cmd)];
        return NO;
    }
}

- (BOOL) readFromFileWrapper: (NSFileWrapper *) fileWrapper
                      ofType: (NSString *) type
                       error: (NSError **) error
{
    if ([self _isSelectorOverridden: @selector(loadFileWrapperRepresentation:
                                                                      ofType:)])
        return [self loadFileWrapperRepresentation: fileWrapper ofType: type];
    else {
        // nil for a file that cannot be read. A reader given nil may take it
        // for an empty file and drop what the document holds.
        NSData *data = [fileWrapper isSymbolicLink]
                ? nil
                : [fileWrapper regularFileContents];
        if (data == nil) {
            if (error != NULL) {
                NSString *reason = NSLocalizedStringFromTableInBundle(
                        @"The file could not be read.", nil,
                        [NSBundle bundleForClass: [NSDocument class]], @"");
                *error = [NSError
                        errorWithDomain: NSCocoaErrorDomain
                                   code: NSFileReadUnknownError
                               userInfo: [NSDictionary
                                                 dictionaryWithObject: reason
                                                               forKey: NSLocalizedDescriptionKey]];
            }
            return NO;
        }
        return [self readFromData: data ofType: type error: error];
    }
}

// https://developer.apple.com/documentation/appkit/nsdocument/read(from:oftype:)-22v3a
// For 10.3 compatibility, invokes -readFromFile:ofType: when that method is overridden and the URL uses the file: scheme;
// otherwise creates an NSFileWrapper with -initWithURL:options:error: and passes a non-nil wrapper to -readFromFileWrapper:ofType:error:.
//
// QUIRK: a URL that is not a file: URL raises NSInternalInconsistencyException (a subclass has to override this method to
// read such URLs), also when -readFromFile:ofType: is overridden. Not documented. Evidence: black-box observation on
// macOS 26.7.3 and 10.14.4 (tier 2): a document whose class overrides -readFromData:ofType:error:,
// -readFromFileWrapper:ofType:error: or -readFromFile:ofType: raises for an https URL on both.
// Test: appkit-document-read-from-url-missing-file (test_quirk_non_file_url_raises)
- (BOOL) readFromURL: (NSURL *) url
              ofType: (NSString *) type
               error: (NSError **) error
{
    if (![url isFileURL])
        [NSException raise: NSInternalInconsistencyException
                    format: @"-readFromURL:ofType:error: must be overridden to support URLs that are not file: URLs"];

    if ([self _isSelectorOverridden: @selector(readFromFile:ofType:)])
        return [self readFromFile: [url path] ofType: type];

    // A reader that takes data follows a symbolic link, as on macOS (hosted run
    // 53105258827): the wrapper of the link itself has no contents.
    NSURL *source = url;
    if (![self _isSelectorOverridden: @selector(readFromFileWrapper:
                                                            ofType:error:)] &&
        ![self _isSelectorOverridden: @selector(loadFileWrapperRepresentation:
                                                                      ofType:)])
        source = [NSURL fileURLWithPath: resolvedPath([url path])];

    NSFileWrapper *fileWrapper = [[[NSFileWrapper alloc]
            initWithURL: source
                options: 0
                  error: error] autorelease];
    if (fileWrapper == nil)
        return NO;

    return [self readFromFileWrapper: fileWrapper
                              ofType: type
                               error: error];
}

- (BOOL) revertToContentsOfURL: (NSURL *) url
                        ofType: (NSString *) type
                         error: (NSError **) error
{
    // The file is about to be replaced by what the document holds now.
    if (![self _waitForBackgroundSave]) {
        if (error != NULL)
            *error = [self _revertFailedError];
        return NO;
    }

    if (![self readFromURL: url ofType: type error: error])
        return NO;

    [self _discardUndoActions];
    [self _updateFileModificationDate];
    [self updateChangeCount: NSChangeCleared];
    return YES;
}

- (NSData *) dataOfType: (NSString *) type error: (NSError **) error {
    if ([self _isSelectorOverridden: @selector(dataRepresentationOfType:)])
        return [self dataRepresentationOfType: type];

    [NSException raise: NSInternalInconsistencyException
                format: @"-[%@ %s]", [self class], sel_getName(_cmd)];
    return nil;
}

- (NSFileWrapper *) fileWrapperOfType: (NSString *) type
                                error: (NSError **) error
{
    if ([self _isSelectorOverridden: @selector
                (fileWrapperRepresentationOfType:)])
        return [self fileWrapperRepresentationOfType: type];
    else {
        NSData *data = [self dataOfType: type error: error];

        if (data == nil)
            return nil;

        return [[[NSFileWrapper alloc] initRegularFileWithContents: data]
                autorelease];
    }
}

- (BOOL) writeToURL: (NSURL *) url
             ofType: (NSString *) type
              error: (NSError **) error
{
    if ([self _isSelectorOverridden: @selector(writeToFile:ofType:)]) {
        return [self writeToFile: [url path] ofType: type];
    } else {
        NSFileWrapper *wrapper = [self fileWrapperOfType: type error: error];

        if (wrapper == nil)
            return NO;

        // A subclass of the old kind, and any package on a slice without
        // Blocks, has only the old method.
        if (![wrapper respondsToSelector: @selector(writeToURL:options:
                                                    originalContentsURL:error:)])
            return [wrapper writeToFile: [url path]
                             atomically: YES
                        updateFilenames: YES];

        return [wrapper writeToURL: url
                           options: NSFileWrapperWritingAtomic |
                                    NSFileWrapperWritingWithNameUpdating
               originalContentsURL: nil
                             error: error];
    }
}

- (BOOL) writeToURL: (NSURL *) url
                     ofType: (NSString *) type
           forSaveOperation: (NSSaveOperationType) operation
        originalContentsURL: (NSURL *) contentsURL
                      error: (NSError **) error
{
    BOOL status = NO;
    if ([self _isSelectorOverridden: @selector
                (writeToFile:ofType:originalFile:saveOperation:)]) {
        [self _setOldWriterError: nil];
        status = [self writeToFile: [url path]
                            ofType: type
                      originalFile: [contentsURL path]
                     saveOperation: operationForOldWriter(operation)];
        if (!status && error != NULL)
            *error = [[NS_EXTRA(NSDocument, self)->_oldWriterError retain]
                    autorelease];
    } else {
        status = [self writeToURL: url ofType: type error: error];
    }
    return status;
}

// The document's file, or what it was last autosaved to.
- (BOOL) _isOwnItem: (NSString *) target {
    return [target isEqualToString:
                   resolvedPath([NS_EXTRA(NSDocument, self)->_fileURL path])] ||
           [target isEqualToString:
                   resolvedPath([NS_EXTRA(NSDocument, self)->_autosavedContentsFileURL path])];
}

// What may not be written is refused before any writer runs. Saving over the
// document's own file needs write permission on it, as on macOS; another file
// that is overwritten does not (hosted run 53089321108). A locked file
// (chflags) is never replaced; Darling stores the flag without enforcing it,
// and access() does not look at it. A folder that is not a
// package or the document's own is never replaced: everything in it would be
// removed. macOS replaces it (same run); we differ.
- (BOOL) _mayWriteFile: (NSString *) path
      forSaveOperation: (NSSaveOperationType) operation
                 error: (NSError **) error
{
    NSString *target = resolvedPath(path);
    BOOL own = [target isEqualToString:
            resolvedPath([NS_EXTRA(NSDocument, self)->_fileURL path])];
    int failure = 0;

    struct stat info;

    if (![self _isOwnItem: target] && isPlainFolder(target))
        failure = EISDIR;
    else if (stat([target fileSystemRepresentation], &info) == 0 &&
             (info.st_flags & (UF_IMMUTABLE | SF_IMMUTABLE)) != 0)
        failure = EPERM;
    else if (own &&
             (operation == NSSaveOperation ||
              operation == NSAutosaveInPlaceOperation) &&
             access([target fileSystemRepresentation], W_OK) != 0 &&
             (errno == EACCES || errno == EPERM || errno == EROFS))
        failure = errno;

    if (failure == 0)
        return YES;
    if (error != NULL)
        *error = writeError(failure, path);
    return NO;
}

// The document is written to a new item beside the file, which then takes its
// place in one step: a writer that fails or stops half way leaves the file as it
// was.
- (BOOL) _writeSafelyToURL: (NSURL *) url
                    ofType: (NSString *) type
          forSaveOperation: (NSSaveOperationType) operation
                     error: (NSError **) error
{
    if (![url isFileURL])
        return [self writeToURL: url
                             ofType: type
                   forSaveOperation: operation
                originalContentsURL: url
                              error: error];

    NS_EXTRA(NSDocument, self)->_wroteAside = YES;
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *target = resolvedPath([url path]);
    NSString *original = resolvedPath([NS_EXTRA(NSDocument, self)->_fileURL path]);
    if (original != nil && ![fileManager fileExistsAtPath: original])
        original = nil;
    if (![self _mayWriteFile: target forSaveOperation: operation error: error])
        return NO;

    // Beside the target, so that it is on the same volume.
    NSString *pattern = [[target stringByDeletingLastPathComponent]
            stringByAppendingPathComponent: @".darling-save.XXXXXX"];
    char directory[PATH_MAX];
    strlcpy(directory, [pattern fileSystemRepresentation], sizeof(directory));
    if (mkdtemp(directory) == NULL) {
        if (error == NULL)
            return NO;
        // macOS: 513 for a folder that cannot be written into (same run).
        if (errno == EACCES || errno == EPERM)
            *error = fileError(
                    NSFileWriteNoPermissionError,
                    NSLocalizedStringFromTableInBundle(
                            @"The document could not be saved because its "
                            @"folder does not allow writing.",
                            nil, [NSBundle bundleForClass: [NSDocument class]],
                            @""),
                    [target stringByDeletingLastPathComponent]);
        else
            *error = writeError(errno, target);
        return NO;
    }
    NSString *folder = [fileManager
            stringWithFileSystemRepresentation: directory
                                        length: strlen(directory)];
    NSString *item = [folder
            stringByAppendingPathComponent: [target lastPathComponent]];
    NSURL *itemURL = [NSURL fileURLWithPath: item];
    // The document's URL as it is, a link not resolved, as macOS gives it.
    NSURL *originalURL = original != nil
            ? [[NS_EXTRA(NSDocument, self)->_fileURL retain] autorelease]
            : nil;
    NSError *failure = nil;
    BOOL written = NO;

    @try {
        struct stat info;
        NSDictionary *attributes = nil;

        written = [self writeToURL: itemURL
                               ofType: type
                     forSaveOperation: operation
                  originalContentsURL: originalURL
                                error: &failure];
        if (written && lstat([item fileSystemRepresentation], &info) != 0) {
            failure = writeError(errno, target);
            written = NO;
        }
        if (written) {
            attributes = [self fileAttributesToWriteToURL: url
                                                   ofType: type
                                         forSaveOperation: operation
                                      originalContentsURL: originalURL
                                                    error: &failure];
            written = attributes != nil;
        }
        if (written) {
            // The document's own file keeps its metadata; anything else that
            // is overwritten keeps nothing.
            BOOL own = [target isEqualToString: original];
            if (!own && [attributes count] != 0 &&
                ![fileManager changeFileAttributes: attributes atPath: item]) {
                failure = writeError(errno, target);
                written = NO;
            } else if (isPlainFolder(target) &&
                       !([self _isOwnItem: target] &&
                         lstat([item fileSystemRepresentation], &info) == 0 &&
                         S_ISDIR(info.st_mode))) {
                // Looked at again: the writer or another program can have put a
                // folder there, also where the document's own file was. Only
                // the document's own folder gives way, to a folder. What appears
                // between this and the replacement is not noticed.
                failure = writeError(EISDIR, target);
                written = NO;
            } else {
                written = [fileManager
                        replaceItemAtURL: [NSURL fileURLWithPath: target]
                           withItemAtURL: itemURL
                          backupItemName: nil
                                 options: own ? 0 : NSFileManagerItemReplacementUsingNewMetadataOnly
                        resultingItemURL: NULL
                                   error: &failure];
                // After the replacement, which copies the old permissions.
                if (written && own && [attributes count] != 0 &&
                    ![fileManager changeFileAttributes: attributes atPath: target])
                    NSLog(@"%@: saved, but the file's attributes were not set",
                          [self displayName]);
            }
        }
    } @finally {
        [fileManager removeItemAtPath: folder error: NULL];
    }

    if (!written && error != NULL)
        *error = failure != nil ? failure : [self _saveFailedError];
    return written;
}

- (BOOL) writeSafelyToURL: (NSURL *) url
                   ofType: (NSString *) type
         forSaveOperation: (NSSaveOperationType) operation
                    error: (NSError **) error
{
    // Documented for subclasses that override the old method.
    if ([url isFileURL] &&
        [self _isSelectorOverridden: @selector(writeWithBackupToFile:
                                                             ofType:saveOperation:)]) {
        if (![self _mayWriteFile: [url path]
                forSaveOperation: operation
                           error: error])
            return NO;
        return [self _runOldWriterOnFile: [url path]
                                  ofType: type
                           saveOperation: operationForOldWriter(operation)
                                   error: error];
    }

    return [self _writeSafelyToURL: url
                            ofType: type
                  forSaveOperation: operation
                             error: error];
}

- (NSDictionary *) fileAttributesToWriteToURL: (NSURL *) url
                                       ofType: (NSString *) type
                             forSaveOperation: (NSSaveOperationType) operation
                          originalContentsURL: (NSURL *) contentsURL
                                        error: (NSError **) error
{
    NSMutableDictionary *result = [NSMutableDictionary dictionary];

    return result;
}

- (BOOL) keepBackupFile {
    return NO;
}

- (void) autosaveDocumentWithDelegate: delegate
                  didAutosaveSelector: (SEL) selector
                          contextInfo: (void *) info
{
    NSError *error;

    if (![self writeToURL: [self autosavedContentsFileURL]
                             ofType: [self autosavingFileType]
                   forSaveOperation: NSAutosaveOperation
                originalContentsURL: [self fileURL]
                              error: &error]) {
    }

    NSUnimplementedMethod();
}

- (NSError *) willPresentError: (NSError *) error {
    // do nothing
    return error;
}

- (BOOL) presentError: (NSError *) error {
    return [[NSDocumentController sharedDocumentController]
            presentError: [self willPresentError: error]];
}

- (void) presentError: (NSError *) error
            modalForWindow: (NSWindow *) window
                  delegate: delegate
        didPresentSelector: (SEL) selector
               contextInfo: (void *) info
{
    [[NSDocumentController sharedDocumentController]
                  presentError: [self willPresentError: error]
                modalForWindow: window
                      delegate: delegate
            didPresentSelector: selector
                   contextInfo: info];
}

- (NSArray *) writableTypesForSaveOperation: (NSSaveOperationType) operation {
    NSArray *result = [[self class] writableTypes];

    if (operation == NSSaveToOperation) {
        NSMutableArray *filtered = [NSMutableArray array];
        int i, count = [result count];

        for (i = 0; i < count; i++) {
            NSString *check = [result objectAtIndex: i];

            if ([[self class] isNativeType: check])
                [filtered addObject: check];
        }
        result = filtered;
    }

    return result;
}

- (BOOL) shouldRunSavePanelWithAccessoryView {
    return YES;
}

- (BOOL) prepareSavePanel: (NSSavePanel *) savePanel {
    return YES;
}

- (BOOL) fileNameExtensionWasHiddenInLastRunSavePanel {
    NSUnimplementedMethod();
    return 0;
}

- (NSString *) fileTypeFromLastRunSavePanel {
    NSUnimplementedMethod();
    return nil;
}

- (void) runModalSavePanelForSaveOperation: (NSSaveOperationType) operation
                                  delegate: delegate
                           didSaveSelector: (SEL) selector
                               contextInfo: (void *) context
{
    NSString *path = [NS_EXTRA(NSDocument, self)->_fileURL path];
    NSString *extension = [path pathExtension];
    if ([extension length] == 0)
        extension = [self fileNameExtensionForType: [self fileType] saveOperation: operation];
    NSSavePanel *savePanel = [NSSavePanel savePanel];
    [savePanel setRequiredFileType: extension];
    // Suggest a name before prepareSavePanel:, which may replace it.
    if (NS_EXTRA(NSDocument, self)->_fileURL) {
        // Suggest saving alongside the original file
        [savePanel setDirectory: [path stringByDeletingLastPathComponent]];
        [savePanel setNameFieldStringValue: [path lastPathComponent]];
    } else {
        [savePanel setNameFieldStringValue: [self displayName]];
    }

#if 0
    // setAllowedFileTypes: is unimplemented - so don't call it.
    NSArray* writableTypes = [self writableTypesForSaveOperation: operation];
    [savePanel setAllowedFileTypes: writableTypes];
#endif

    // A panel the subclass could not prepare is answered like a cancelled one:
    // whoever asked, a quitting application too, waits for an answer.
    NSInteger saveResult =
            [self prepareSavePanel: savePanel] ? [savePanel runModal] : 0;
    if (saveResult) {
        NSString *savePath = [savePanel filename];
        NSString *extension = [savePath pathExtension];
        NSString *fileType = [[NSDocumentController sharedDocumentController]
                typeFromFileExtension: extension];
        // Types named only by content type identifiers list no extensions to match; like macOS, which takes the
        // type from the panel rather than the extension, keep the document's type.
        if (fileType == nil)
            fileType = [self fileType];

        [[NSUserDefaults standardUserDefaults]
                setObject: [savePath stringByDeletingLastPathComponent]
                   forKey: @"NSNavLastRootDirectory"];

        // Try the various saving methods that can be implemented by the
        // document subclass
        if ([self _isSelectorOverridden: @selector
                    (saveToFile:
                            saveOperation:delegate:didSaveSelector:contextInfo
                                         :)]) {
            [self saveToFile: savePath
                      saveOperation: operation
                           delegate: delegate
                    didSaveSelector: selector
                        contextInfo: context];
        } else {
            [self saveToURL: [savePanel URL]
                              ofType: fileType
                    forSaveOperation: operation
                            delegate: delegate
                     didSaveSelector: selector
                         contextInfo: context];
        }
    } else {
        // User cancelled the save panel...
        if ([delegate respondsToSelector: selector]) {
            // Tell delegate that file couldn't be saved.
            void (*delegateMethod)(id, SEL, id, BOOL, void *);
            delegateMethod =
                    (void (*)(id, SEL, id, BOOL,
                              void *)) [delegate methodForSelector: selector];
            delegateMethod(delegate, selector, self, NO, context);
        }
    }
}

// Applies what an editor, such as a bound text field, still holds. NO if one
// refuses, for a value it cannot accept.
- (BOOL) _commitActiveEditors {
    for (id editor in [[NS_EXTRA(NSDocument, self)->_activeEditors copy] autorelease]) {
        if (![editor commitEditing])
            return NO;
    }
    return YES;
}

- (void) saveDocumentWithDelegate: delegate
                  didSaveSelector: (SEL) selector
                      contextInfo: (void *) info
{
    // The date of the file is not recorded before its save has ended.
    [self _waitForBackgroundSave];

    // First make sure there are no uncommitted changes. A value that cannot be
    // accepted is not left out: nothing is saved.
    if (![self _commitActiveEditors]) {
        if ([delegate respondsToSelector: selector]) {
            void (*delegateMethod)(id, SEL, id, BOOL, void *);
            delegateMethod = (void (*)(id, SEL, id, BOOL, void *))
                    [delegate methodForSelector: selector];
            delegateMethod(delegate, selector, self, NO, info);
        }
        return;
    }

    // Do we already have a file on disk for this document?
    if (NS_EXTRA(NSDocument, self)->_fileURL != nil) {

        // An earlier consent does not outlive the next question.
        [NS_EXTRA(NSDocument, self)->_agreedFileDate release];
        NS_EXTRA(NSDocument, self)->_agreedFileDate = nil;

        if ([self _isFileChangedByAnotherProcess]) {
            // Read before the alert: nobody has seen a later change.
            NSDate *seen = [self _dateOfFile];
            int result = NSRunAlertPanel(
                    [self displayName],
                    NSLocalizedStringFromTableInBundle(
                            @"Another user or process has changed this "
                            @"document's file "
                            @"on disk.\n\nIf you save now, those changes will "
                            @"be lost. "
                            @"Save anyway?",
                            nil, [NSBundle bundleForClass: [NSDocument class]],
                            @""),
                    NSLocalizedStringFromTableInBundle(
                            @"Don't Save", nil,
                            [NSBundle bundleForClass: [NSDocument class]], @""),
                    NSLocalizedStringFromTableInBundle(
                            @"Save", nil,
                            [NSBundle bundleForClass: [NSDocument class]], @""),
                    nil);
            if (result == NSAlertDefaultReturn) {
                // The user canceled the save operation.
                if ([delegate respondsToSelector: selector]) {
                    void (*delegateMethod)(id, SEL, id, BOOL, void *);
                    delegateMethod = (void (*)(id, SEL, id, BOOL, void *))
                            [delegate methodForSelector: selector];
                    delegateMethod(delegate, selector, self, NO, info);
                }
                return;
            }
            // Not recorded as the file's date: if the save fails, the change
            // must still be noticed.
            NS_EXTRA(NSDocument, self)->_agreedFileDate = [seen copy];
        }

        if ([self _isSelectorOverridden: @selector
                    (saveToFile:
                            saveOperation:delegate:didSaveSelector:contextInfo
                                         :)]) {
            [self saveToFile: [NS_EXTRA(NSDocument, self)->_fileURL path]
                      saveOperation: NSSaveOperation
                           delegate: delegate
                    didSaveSelector: selector
                        contextInfo: info];
        } else {
            [self saveToURL: NS_EXTRA(NSDocument, self)->_fileURL
                              ofType: [self fileType]
                    forSaveOperation: NSSaveOperation
                            delegate: delegate
                     didSaveSelector: selector
                         contextInfo: info];
        }
    } else {
        // A document without a file is saved as a new one.
        [self runModalSavePanelForSaveOperation: NSSaveAsOperation
                                       delegate: delegate
                                didSaveSelector: selector
                                    contextInfo: info];
    }
}

// Autosave As clears the change count like Save, though the AppKit release notes
// for OS X 10.8 say it stays edited: macOS 26.7.3 clears it (public API, hosted
// run 53086373980).
- (void) _updateChangesAfterSaving {
    [self _updateFileModificationDate];
#if __BLOCKS__
    _NSDocumentBackgroundSave *save = objc_getAssociatedObject(self, &documentBackgroundSaveKey);
    if (save != nil && save->changedMeanwhile) {
        // What changed since the writer started is not in the file. macOS
        // clears these changes too, which loses them when the document closes;
        // we differ.
        int left = NS_EXTRA(NSDocument, self)->_changeCount - save->changeCount;
        // An undo and another change: as many, but not the same.
        NS_EXTRA(NSDocument, self)->_changeCount = left - 1;
        [self updateChangeCount: left != 0 ? NSChangeDone : NSChangeUndone];
        return;
    }
#endif
    [self updateChangeCount: NSChangeCleared];
}

// Waits until a writer in the background has ended and the document knows the
// result. NO for what is called by that save itself, which cannot wait for it.
- (BOOL) _waitForBackgroundSave {
#if __BLOCKS__
    _NSDocumentBackgroundSave *save =
            [[objc_getAssociatedObject(self, &documentBackgroundSaveKey) retain] autorelease];
    if (save == nil)
        return YES;
    if (documentWorkIsInside(&documentQueues(self)->fileAccess))
        return NO;
    documentWorkWaitFor(&save->finished);
#endif
    return YES;
}

// Before the process ends: a document can have been closed while its file was
// still being written.
+ (void) _waitForBackgroundSaves {
#if __BLOCKS__
    for (;;) {
        _NSDocumentBackgroundSave *save;

        @synchronized([_NSDocumentBackgroundSave class]) {
            save = [[documentBackgroundSaves lastObject] retain];
        }
        if (save == nil)
            return;
        documentWorkWaitFor(&save->finished);
        @synchronized([_NSDocumentBackgroundSave class]) {
            [documentBackgroundSaves removeObjectIdenticalTo: save];
        }
        [save release];
    }
#endif
}

- (void) _finishSaveToURL: (NSURL *) url
                   ofType: (NSString *) type
         forSaveOperation: (NSSaveOperationType) operation
{
    // AppKit release notes: a successful autosave elsewhere is reported
    // as NSChangeAutosaved.
    // https://developer.apple.com/library/archive/releasenotes/AppKit/RN-AppKitOlderNotes/
    if (operation == NSAutosaveElsewhereOperation)
        [self updateChangeCount: NSChangeAutosaved];
    if (writesACopy(operation)) {
        [self _recordDateIfOwnFile: [url path]];
        return;
    }

    [self setFileURL: url];
    [self setFileType: type];
    [self _updateChangesAfterSaving];
    // A document saved under a new name is a recent document, however
    // a subclass writes its contents.
    if (operation == NSSaveAsOperation)
        [[NSDocumentController sharedDocumentController]
                noteNewRecentDocument: self];
}

- (BOOL) saveToURL: (NSURL *) url
                  ofType: (NSString *) type
        forSaveOperation: (NSSaveOperationType) operation
                   error: (NSError **) error
{
    return [self _saveOnThisThreadToURL: url
                                 ofType: type
                       forSaveOperation: operation
                                  error: error];
}

- (BOOL) _saveOnThisThreadToURL: (NSURL *) url
                         ofType: (NSString *) type
               forSaveOperation: (NSSaveOperationType) operation
                          error: (NSError **) error
{
    // The older contents must not replace what is written here.
    if (![self _waitForBackgroundSave]) {
        if (error != NULL)
            *error = [self _saveFailedError];
        return NO;
    }

    if (url == nil) {
        return NO;
    } else if ([self _refusesSaveOperation: operation toPath: [url path]]) {
        // As macOS does: fail and keep the other program's file. The document
        // stays edited; Save in the menu or on closing asks (our design).
        if (error != NULL)
            *error = [self _changedByAnotherProcessError];
        return NO;
    } else {
        struct stat before;
        BOOL unchanged = [self _isWriteOfUnchangedFile: [url path]
                                                  info: &before];
        BOOL success = [self writeSafelyToURL: url
                                       ofType: type
                             forSaveOperation: operation
                                        error: error];

        if (!success && unchanged)
            [self _recordDateOfFailedWrite: &before];
        if (success)
            [self _finishSaveToURL: url ofType: type forSaveOperation: operation];
        return success;
    }
}

- (void) _saveDidEnd: (BOOL) success
               error: (NSError *) error
            delegate: delegate
     didSaveSelector: (SEL) selector
         contextInfo: (void *) info
{
    if (!success)
        [self _presentSaveError: error != nil ? error : [self _saveFailedError]];

    if ([delegate respondsToSelector: selector]) {
        void (*delegateMethod)(id, SEL, id, BOOL, void *);
        delegateMethod =
                (void (*)(id, SEL, id, BOOL,
                          void *)) [delegate methodForSelector: selector];
        delegateMethod(delegate, selector, self, success, info);
    }
}

// Goes through the method with the completion handler, as on macOS (10.14.4,
// 26.7.3, 27.3): a subclass can override it, and the writer can run in the
// background.
- (void) saveToURL: (NSURL *) url
                  ofType: (NSString *) type
        forSaveOperation: (NSSaveOperationType) operation
                delegate: delegate
         didSaveSelector: (SEL) selector
             contextInfo: (void *) info
{
#if __BLOCKS__
    [self saveToURL: url
                       ofType: type
             forSaveOperation: operation
            completionHandler: ^(NSError *error) {
                [self _saveDidEnd: error == nil
                             error: error
                          delegate: delegate
                   didSaveSelector: selector
                       contextInfo: info];
            }];
#else
    NSError *error = nil;
    BOOL success = [self saveToURL: url
                            ofType: type
                  forSaveOperation: operation
                             error: &error];
    [self _saveDidEnd: success
                 error: error
              delegate: delegate
       didSaveSelector: selector
           contextInfo: info];
#endif
}

- (BOOL) preparePageLayout: (NSPageLayout *) pageLayout {
    // do nothing
    return YES;
}

- (BOOL) shouldChangePrintInfo: (NSPrintInfo *) printInfo {
    // do nothing
    return YES;
}

- (void) runModalPageLayoutWithPrintInfo: (NSPrintInfo *) printInfo
                                delegate: delegate
                          didRunSelector: (SEL) selector
                             contextInfo: (void *) info
{
    int button = [[NSPageLayout pageLayout] runModalWithPrintInfo: printInfo];
    if ([delegate respondsToSelector: selector]) {
        // Tell delegate if the print info was updated.
        void (*delegateMethod)(id, SEL, id, BOOL, void *);
        delegateMethod =
                (void (*)(id, SEL, id, BOOL,
                          void *)) [delegate methodForSelector: selector];
        delegateMethod(delegate, selector, self, button == NSOKButton, info);
    }
}

- (void) runModalPrintOperation: (NSPrintOperation *) printOperation
                       delegate: delegate
                 didRunSelector: (SEL) selector
                    contextInfo: (void *) info
{
    NSWindow *docWindow = [self windowForSheet];
    [printOperation runOperationModalForWindow: docWindow
                                      delegate: delegate
                                didRunSelector: selector
                                   contextInfo: info];
}

- (NSPrintOperation *) printOperationWithSettings: (NSDictionary *) settings
                                            error: (NSError **) error
{
    NSLog(@"Implement %s in your subclass %@ of NSDocument to enable printing",
          sel_getName(_cmd), [self class]);
    return nil;
}

- (void) printDocumentWithSettings: (NSDictionary *) settings
                    showPrintPanel: (BOOL) showPrintPanel
                          delegate: delegate
                  didPrintSelector: (SEL) selector
                       contextInfo: (void *) contextInfo
{
    if ([self _isSelectorOverridden: @selector(printShowingPrintPanel:)]) {
        [self printShowingPrintPanel: showPrintPanel];
        if (delegate != nil && selector != NULL) {
            void (*cb)(id, SEL, NSDocument *, BOOL, void *) =
                    (void (*)(id, SEL, NSDocument *, BOOL, void *)) objc_msgSend;
            cb(delegate, selector, self, YES, contextInfo);
        }
    } else {
        NSError *error = nil;
        NSPrintOperation *operation = [self printOperationWithSettings: settings
                                                                 error: &error];

        if (operation == nil) {
            if (delegate != nil && selector != NULL) {
                void (*cb)(id, SEL, NSDocument *, BOOL, void *) =
                        (void (*)(id, SEL, NSDocument *, BOOL, void *)) objc_msgSend;
                cb(delegate, selector, self, NO, contextInfo);
            }
            return;
        }
        [operation setShowsPrintPanel: showPrintPanel];
        [self runModalPrintOperation: operation
                            delegate: delegate
                      didRunSelector: selector
                         contextInfo: contextInfo];
    }
}

- (void) close {
    // A window that closes below asks its document to close again.
    if (NS_EXTRA(NSDocument, self)->_closing)
        return;
    NS_EXTRA(NSDocument, self)->_closing = YES;

    // Before the windows close: nothing is scheduled from here on.
    NS_EXTRA(NSDocument, self)->_closedDocument = YES;
    if (NS_EXTRA(NSDocument, self)->_autosaveScheduled) {
        NS_EXTRA(NSDocument, self)->_autosaveScheduled = NO;
        [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(_autosaveAfterDelay) object: nil];
    }

    NSArray *controllers = [NS_EXTRA(NSDocument, self)->_windowControllers copy];

    for (NSWindowController *controller in controllers) {
        [controller setShouldCloseDocument: NO];
        [controller close];
        [self removeWindowController: controller];
    }

    [controllers release];

    // The temporary file a duplicate was made from is not the user's.
    if (NS_EXTRA(NSDocument, self)->_removesAutosavedContents) {
        NS_EXTRA(NSDocument, self)->_removesAutosavedContents = NO;
        [[NSFileManager defaultManager] removeItemAtURL: NS_EXTRA(NSDocument, self)->_autosavedContentsFileURL
                                                  error: NULL];
    }

    [[NSDocumentController sharedDocumentController] removeDocument: self];
    NS_EXTRA(NSDocument, self)->_closing = NO;
}

// Tells the delegate of -canCloseDocumentWithDelegate:shouldCloseSelector:contextInfo: what was decided.
static void NSDocumentCanCloseDecided(NSDocument *document, id delegate, SEL selector, BOOL shouldClose, void *info) {
    if ([delegate respondsToSelector: selector]) {
        void (*delegateMethod)(id, SEL, id, BOOL, void *);
        delegateMethod = (void (*)(id, SEL, id, BOOL, void *)) [delegate methodForSelector: selector];
        delegateMethod(delegate, selector, document, shouldClose, info);
    }
}

// The question whether to save a document that is to close: who is told the answer.
enum CloseQuestionKind {
    AsksToSave,       // Save, Cancel, Don't Save
    AsksAfterFailure, // Save As, Cancel, Don't Save
    AsksAfterRefusal, // Cancel, Don't Save
};

struct CloseQuestion {
    id delegate;
    SEL selector;
    void *info;
    enum CloseQuestionKind kind;
};

// The answer: save (elsewhere, after a failed save), then tell the delegate whether it was saved, or tell it at once whether the document may close.
- (void) _closeQuestion: (struct CloseQuestion *) question decided: (NSModalResponse) response {
    if (question->kind == AsksAfterRefusal) {
        NSDocumentCanCloseDecided(self, question->delegate, question->selector,
                                  response == NSAlertSecondButtonReturn,
                                  question->info);
    } else if (response == NSAlertFirstButtonReturn &&
               question->kind == AsksAfterFailure) {
        if ([self _commitActiveEditors])
            [self runModalSavePanelForSaveOperation: NSSaveAsOperation
                                           delegate: question->delegate
                                    didSaveSelector: question->selector
                                        contextInfo: question->info];
        else
            [self _askAfterRefusedEditor: question->delegate
                     shouldCloseSelector: question->selector
                             contextInfo: question->info];
    } else if (response == NSAlertFirstButtonReturn)
        [self saveDocumentWithDelegate: question->delegate didSaveSelector: question->selector contextInfo: question->info];
    else
        NSDocumentCanCloseDecided(self, question->delegate, question->selector, response == NSAlertThirdButtonReturn,
                                  question->info);
}

- (void) _closeAlertDidEnd: (NSAlert *) alert returnCode: (NSModalResponse) response contextInfo: (void *) info {
    struct CloseQuestion *question = info;

    [self _closeQuestion: question decided: response];
    [question->delegate release];
    free(question);
    [self release];
}

// The question is a sheet of the document window, or a panel when there is no window to show it on.
- (void) _askCloseQuestion: (NSAlert *) alert
                      kind: (enum CloseQuestionKind) kind
                  delegate: delegate
       shouldCloseSelector: (SEL) selector
               contextInfo: (void *) info
{
    NSWindow *window = [self windowForSheet];
    // A second sheet would take the first one's place, whose callback would then
    // never run.
    if (window != nil && [window isVisible] && [window attachedSheet] == nil) {
        // The document and the delegate are kept until the sheet ends.
        struct CloseQuestion *question = malloc(sizeof(struct CloseQuestion));
        question->delegate = [delegate retain];
        question->selector = selector;
        question->info = info;
        question->kind = kind;
        [self retain];
        [alert beginSheetModalForWindow: window
                          modalDelegate: self
                         didEndSelector: @selector(_closeAlertDidEnd:returnCode:contextInfo:)
                            contextInfo: question];
    } else {
        struct CloseQuestion question = { delegate, selector, info, kind };
        [self _closeQuestion: &question decided: [alert runModal]];
    }
}

// An editor that keeps refusing would otherwise leave no way to close: Cancel,
// to correct the value, or close without saving.
- (void) _askAfterRefusedEditor: delegate
            shouldCloseSelector: (SEL) selector
                    contextInfo: (void *) info
{
    NSBundle *bundle = [NSBundle bundleForClass: [NSDocument class]];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText: [NSString stringWithFormat:
                                             NSLocalizedStringFromTableInBundle(
                                                     DARLING_USTR("The changes to “%@” cannot be saved."), nil,
                                                     bundle, @""),
                                             [self displayName]]];
    [alert setInformativeText: NSLocalizedStringFromTableInBundle(
                                       DARLING_USTR("A field holds a value that cannot be accepted. Cancel to correct it, "
                                       "or close without saving."),
                                       nil, bundle, @"")];
    [[alert addButtonWithTitle: NSLocalizedStringFromTableInBundle(@"Cancel", nil, bundle, @"")] setKeyEquivalent: @"\e"];
    [alert addButtonWithTitle: NSLocalizedStringFromTableInBundle(DARLING_USTR("Don’t Save"), nil, bundle, @"")];
    [self _askCloseQuestion: alert
                       kind: AsksAfterRefusal
                   delegate: delegate
        shouldCloseSelector: selector
                contextInfo: info];
}

// Without this a document whose save fails could be neither closed nor, with its
// application, quit: Save As, Cancel, or close without saving.
- (void) _askAfterFailedSave: (NSError *) error
                    delegate: delegate
         shouldCloseSelector: (SEL) selector
                 contextInfo: (void *) info
{
    if ([[error domain] isEqualToString: NSCocoaErrorDomain] &&
        [error code] == NSUserCancelledError) {
        NSDocumentCanCloseDecided(self, delegate, selector, NO, info);
        return;
    }

    NSBundle *bundle = [NSBundle bundleForClass: [NSDocument class]];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText: [NSString stringWithFormat:
                                             NSLocalizedStringFromTableInBundle(
                                                     DARLING_USTR("Saving “%@” did not succeed."), nil,
                                                     bundle, @""),
                                             [self displayName]]];
    [alert setInformativeText: [error localizedDescription]];
    [alert addButtonWithTitle: NSLocalizedStringFromTableInBundle(DARLING_USTR("Save As…"), nil, bundle, @"")];
    [[alert addButtonWithTitle: NSLocalizedStringFromTableInBundle(@"Cancel", nil, bundle, @"")] setKeyEquivalent: @"\e"];
    [alert addButtonWithTitle: NSLocalizedStringFromTableInBundle(DARLING_USTR("Don’t Save"), nil, bundle, @"")];
    [self _askCloseQuestion: alert
                       kind: AsksAfterFailure
                   delegate: delegate
        shouldCloseSelector: selector
                contextInfo: info];
}

- (void) canCloseDocumentWithDelegate: delegate
                  shouldCloseSelector: (SEL) selector
                          contextInfo: (void *) info
{
    // Nothing to ask about if a save that is still writing holds the changes.
    if ([self isDocumentEdited])
        [self _waitForBackgroundSave];

    if (![self isDocumentEdited]) {
        NSDocumentCanCloseDecided(self, delegate, selector, YES, info);
        return;
    }

    BOOL autosavesInPlace = [[self class] autosavesInPlace];
    // When another program changed the file, closing asks as for a document that
    // does not autosave in place (our choice). Save then asks before it
    // overwrites, and the document can be closed without saving.
    BOOL changedElsewhere =
            autosavesInPlace && [self _isFileChangedByAnotherProcess];
    NSString *name = [self displayName];
    if (name == nil)
        name = [self fileName];

#if __BLOCKS__
    // A document that autosaves in place and has its file is saved there when it closes, without asking.
    // (+autosavesInPlace is not in the API of a slice without Blocks.)
    if (autosavesInPlace && [self fileURL] != nil && !changedElsewhere) {
        // What is still being typed belongs in the file.
        if (![self _commitActiveEditors]) {
            [self _askAfterRefusedEditor: delegate
                     shouldCloseSelector: selector
                             contextInfo: info];
            return;
        }
        [self autosaveWithImplicitCancellability: NO
                               completionHandler: ^(NSError *error) {
                                   onMainThread(^{
                                       if (error == nil)
                                           NSDocumentCanCloseDecided(self, delegate, selector, YES, info);
                                       else
                                           [self _askAfterFailedSave: error
                                                            delegate: delegate
                                                 shouldCloseSelector: selector
                                                         contextInfo: info];
                                   });
                               }];
        return;
    }
#endif /* __BLOCKS__ */

    NSBundle *bundle = [NSBundle bundleForClass: [NSDocument class]];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    // A new document of an application that autosaves in place is kept or deleted; any other is saved or not.
    BOOL keepOrDelete = autosavesInPlace && !changedElsewhere;
    if (keepOrDelete) {
        [alert setMessageText: [NSString stringWithFormat:
                                                 NSLocalizedStringFromTableInBundle(
                                                         DARLING_USTR("Do you want to keep this new document “%@”?"), nil,
                                                         bundle, @""),
                                                 name]];
        [alert setInformativeText: NSLocalizedStringFromTableInBundle(
                                           DARLING_USTR("You can choose to save your changes, or delete this document "
                                           "immediately. You can’t undo this action."),
                                           nil, bundle, @"")];
    } else {
        [alert setMessageText: [NSString stringWithFormat:
                                                 NSLocalizedStringFromTableInBundle(
                                                         DARLING_USTR("Do you want to save the changes made to the document "
                                                         "“%@”?"),
                                                         nil, bundle, @""),
                                                 name]];
        [alert setInformativeText: NSLocalizedStringFromTableInBundle(
                                           DARLING_USTR("Your changes will be lost if you don’t save them."), nil, bundle, @"")];
    }
    // The buttons from the right: save (the default), cancel, and the one that drops the changes
    [alert addButtonWithTitle: NSLocalizedStringFromTableInBundle([self fileURL] == nil ? DARLING_USTR("Save…") : @"Save",
                                                                  nil, bundle, @"")];
    [[alert addButtonWithTitle: NSLocalizedStringFromTableInBundle(@"Cancel", nil, bundle, @"")] setKeyEquivalent: @"\e"];
    [alert addButtonWithTitle: NSLocalizedStringFromTableInBundle(keepOrDelete ? @"Delete" : DARLING_USTR("Don’t Save"),
                                                                  nil, bundle, @"")];

    [self _askCloseQuestion: alert
                 kind: AsksToSave
                   delegate: delegate
        shouldCloseSelector: selector
                contextInfo: info];
}

- (void) shouldCloseWindowController: (NSWindowController *) controller
                            delegate: delegate
                 shouldCloseSelector: (SEL) selector
                         contextInfo: (void *) info
{
    if ([controller shouldCloseDocument] || [NS_EXTRA(NSDocument, self)->_windowControllers count] <= 1) {
        [self canCloseDocumentWithDelegate: delegate
                       shouldCloseSelector: selector
                               contextInfo: info];
    } else if ([delegate respondsToSelector: selector]) {
        void (*delegateMethod)(id, SEL, id, BOOL, void *);
        delegateMethod =
                (void (*)(id, SEL, id, BOOL,
                          void *)) [delegate methodForSelector: selector];
        delegateMethod(delegate, selector, self, YES, info);
    }
}

- (void) revertDocumentToSaved: sender {
    // Nothing to read.
    if ([self fileURL] == nil)
        return;

    int result = NSRunAlertPanel(
            nil,
            NSLocalizedStringFromTableInBundle(
                    @"%@ has been edited. Are you sure you want to undo "
                    @"changes?",
                    nil, [NSBundle bundleForClass: [NSDocument class]], @""),
            NSLocalizedStringFromTableInBundle(
                    @"Revert", nil,
                    [NSBundle bundleForClass: [NSDocument class]], @""),
            NSLocalizedStringFromTableInBundle(
                    @"Cancel", nil,
                    [NSBundle bundleForClass: [NSDocument class]], @""),
            nil, [self displayName]);

    if (result == NSAlertDefaultReturn) {
        for (id editor in [[NS_EXTRA(NSDocument, self)->_activeEditors copy] autorelease])
            [editor discardEditing];
        // The documented method, which reads with the reader the document has.
        // An override of the old one is used where this one is not overridden.
        NSError *error = nil;
        BOOL reverted;
        if ([self _isSelectorOverridden: @selector(revertToSavedFromFile:
                                                                      ofType:)] &&
            ![self _isSelectorOverridden: @selector(revertToContentsOfURL:
                                                                      ofType:
                                                                       error:)]) {
            // It need not call super; an unrecorded date would look like
            // another program's change at the next save. Taken before it
            // runs, so that a change made meanwhile is still noticed.
            NSDate *date = [self _dateOfFile];
            reverted = [self revertToSavedFromFile: [self fileName]
                                            ofType: [self fileType]];
            if (reverted) {
                [self _discardUndoActions];
                [self _recordFileModificationDate: date];
            }
        } else {
            reverted = [self revertToContentsOfURL: [self fileURL]
                                            ofType: [self fileType]
                                             error: &error];
        }
        if (!reverted &&
            !([[error domain] isEqualToString: NSCocoaErrorDomain] &&
              [error code] == NSUserCancelledError))
            [self presentError: error != nil ? error : [self _revertFailedError]];
    }
}

- (void) saveDocument: sender {
    [self saveDocumentWithDelegate: nil
                   didSaveSelector: NULL
                       contextInfo: NULL];
}

- (void) saveDocumentAs: sender {
    [self runModalSavePanelForSaveOperation: NSSaveAsOperation
                                   delegate: nil
                            didSaveSelector: NULL
                                contextInfo: NULL];
}

- (void) saveDocumentTo: sender {
    [self runModalSavePanelForSaveOperation: NSSaveToOperation
                                   delegate: nil
                            didSaveSelector: NULL
                                contextInfo: NULL];
}

- (void) printDocument: sender {
    [self printDocumentWithSettings: nil
                     showPrintPanel: YES
                           delegate: nil
                   didPrintSelector: NULL
                        contextInfo: NULL];
}

- (void) runPageLayout: sender {
    [[NSPageLayout pageLayout] runModal];
}

- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    if (sel_isEqual([item action], @selector(revertDocumentToSaved:)))
        return (NS_EXTRA(NSDocument, self)->_fileURL != nil) ? YES : NO;
    if (sel_isEqual([item action], @selector(saveDocument:)))
        return YES;
    if ([self respondsToSelector: [item action]])
        return YES;

    return NO;
}

- (void) objectDidBeginEditing: editor {
    [NS_EXTRA(NSDocument, self)->_activeEditors addObject: editor];

    BOOL edited = [self isDocumentEdited];
    for (NSWindowController *wc in NS_EXTRA(NSDocument, self)->_windowControllers)
        [wc setDocumentEdited: edited];
}

- (void) objectDidEndEditing: editor {
    [NS_EXTRA(NSDocument, self)->_activeEditors removeObject: editor];

    BOOL edited = [self isDocumentEdited];
    for (NSWindowController *wc in NS_EXTRA(NSDocument, self)->_windowControllers)
        [wc setDocumentEdited: edited];
}

- (BOOL) validateMenuItem: (NSMenuItem *) item {
    if (sel_isEqual([item action], @selector(revertDocumentToSaved:)))
        return (NS_EXTRA(NSDocument, self)->_fileURL != nil) ? YES : NO;
    if (sel_isEqual([item action], @selector(saveDocument:)))
        return YES;
    if ([self respondsToSelector: [item action]])
        return YES;

    return NO;
}

- (BOOL) canCloseDocument {
    return YES;
}

- (NSData *) dataRepresentationOfType: (NSString *) type {
    [NSException raise: NSInternalInconsistencyException
                format: @"-[%@ %s]", [self class], sel_getName(_cmd)];
    return nil;
}

- (NSDictionary *) fileAttributesToWriteToFile: (NSString *) path
                                        ofType: (NSString *) type
                                 saveOperation: (NSSaveOperationType) operation
{
    return [NSDictionary dictionary];
}

- (NSString *) fileName {
    return [NS_EXTRA(NSDocument, self)->_fileURL path];
}

- (NSString *) fileNameFromRunningSavePanelForSaveOperation:
        (NSSaveOperationType) operation
{
    NSUnimplementedMethod();
    return nil;
}

- (NSFileWrapper *) fileWrapperRepresentationOfType: (NSString *) type {
    NSData *data = [self dataRepresentationOfType: type];

    if (data == nil)
        return nil;

    return [[[NSFileWrapper alloc] initRegularFileWithContents: data]
            autorelease];
}

- initWithContentsOfFile: (NSString *) path ofType: (NSString *) type {
    NSURL *url = [NSURL fileURLWithPath: path];
    NSError *error;

    [self init];

    [self setFileName: path];
    [self setFileType: type];

    error = nil;
    if (![self readFromURL: url ofType: type error: &error]) {
        NSRunAlertPanel(
                nil,
                NSLocalizedStringFromTableInBundle(
                        @"Can't open file '%@'. Error = %@", nil,
                        [NSBundle bundleForClass: [NSDocument class]], @""),
                NSLocalizedStringFromTableInBundle(
                        @"OK", nil,
                        [NSBundle bundleForClass: [NSDocument class]], @""),
                nil, nil, path, error);
        [self dealloc];
        return nil;
    }
    [self _updateFileModificationDate];

    return self;
}

- (id) initWithContentsOfURL: (NSURL *) url ofType: (NSString *) type {
    NSError *error;
    [self init];

    error = nil;
    [self setFileURL: url];
    [self setFileType: type];
    if (![self readFromURL: url ofType: type error: &error]) {
        NSRunAlertPanel(
                nil,
                NSLocalizedStringFromTableInBundle(
                        @"Can't open file '%@'. Error = %@", nil,
                        [NSBundle bundleForClass: [NSDocument class]], @""),
                NSLocalizedStringFromTableInBundle(
                        @"OK", nil,
                        [NSBundle bundleForClass: [NSDocument class]], @""),
                nil, nil, url, error);
        [self dealloc];
        return nil;
    }
    [self _updateFileModificationDate];

    return self;
}


- (BOOL) loadDataRepresentation: (NSData *) data ofType: (NSString *) type {
    [NSException raise: NSInternalInconsistencyException
                format: @"-[%@ %s]", [self class], sel_getName(_cmd)];
    return NO;
}

- (BOOL) loadFileWrapperRepresentation: (NSFileWrapper *) fileWrapper
                                ofType: (NSString *) type
{

    NSData *data = [fileWrapper isRegularFile]
            ? [fileWrapper regularFileContents]
            : nil;
    if (data != nil)
        return [self loadDataRepresentation: data ofType: type];

    return NO;
}

- (void) printShowingPrintPanel: (BOOL) flag {
    // do nothing
}

- (BOOL) readFromFile: (NSString *) path ofType: (NSString *) type {
    NSData *data = [[NSData alloc] initWithContentsOfFile: path];

    if (data == nil)
        return NO;

    if (![self loadDataRepresentation: data ofType: type]) {
        [data release];
        return NO;
    }

    [data release];
    return YES;
}

- (BOOL) readFromURL: (NSURL *) url ofType: (NSString *) type {
    return [self readFromFile: [url path] ofType: type];
}

- (BOOL) revertToSavedFromFile: (NSString *) path ofType: (NSString *) type {
    // Reads with -readFromFile:ofType: where that is overridden, and with the
    // reader the document has otherwise.
    if (path != nil &&
        [self readFromURL: [NSURL fileURLWithPath: path]
                   ofType: type
                    error: NULL]) {
        [self _discardUndoActions];
        [self _updateFileModificationDate];
        [self updateChangeCount: NSChangeCleared];
        return YES;
    }

    return NO;
}

- (BOOL) revertToSavedFromURL: (NSURL *) url ofType: (NSString *) type {
    if (url == nil)
        return NO;

    if ([self _isSelectorOverridden: @selector(readFromURL:ofType:)]
                ? [self readFromURL: url ofType: type]
                : [self readFromURL: url ofType: type error: NULL]) {
        [self _discardUndoActions];
        [self _updateFileModificationDate];
        [self updateChangeCount: NSChangeCleared];
        return YES;
    }

    return NO;
}

- (int) runModalSavePanel: (NSSavePanel *) savePanel
        withAccessoryView: (NSView *) accessoryView
{
    NSUnimplementedMethod();
    return 0;
}

- (int) runModalPageLayoutWithPrintInfo: (NSPrintInfo *) printInfo {
    return [[NSPageLayout pageLayout] runModalWithPrintInfo: printInfo];
}

- (void) setFileName: (NSString *) path {
    if (path != nil)
        [self setFileURL: [NSURL fileURLWithPath: path]];
    else
        [self setFileURL: nil];
}

- (void) saveToFile: (NSString *) path
          saveOperation: (NSSaveOperationType) operation
               delegate: delegate
        didSaveSelector: (SEL) selector
            contextInfo: (void *) context
{
    if (path != nil) {
        BOOL success = NO;
        NSError *failure = nil;
        if ([self _refusesSaveOperation: operation toPath: path])
            failure = [self _changedByAnotherProcessError];
        else if ([self _mayWriteFile: path
                    forSaveOperation: operation
                               error: &failure]) {
            struct stat before;
            BOOL unchanged = [self _isWriteOfUnchangedFile: path info: &before];

            success = [self _runOldWriterOnFile: path
                                         ofType: NS_EXTRA(NSDocument, self)->_fileType
                                  saveOperation: operationForOldWriter(operation)
                                          error: &failure];
            if (!success && unchanged)
                [self _recordDateOfFailedWrite: &before];
        }
        // This method has no error to return.
        if (!success)
            [self _presentSaveError: failure];

        if (success && operation == NSAutosaveElsewhereOperation)
            [self updateChangeCount: NSChangeAutosaved];
        if (success && writesACopy(operation))
            [self _recordDateIfOwnFile: path];

        if (success && !writesACopy(operation)) {
            [self setFileName: path];
            [self _updateChangesAfterSaving];
        }

        if ([delegate respondsToSelector: selector]) {
            void (*delegateMethod)(id, SEL, id, BOOL, void *);
            delegateMethod =
                    (void (*)(id, SEL, id, BOOL,
                              void *)) [delegate methodForSelector: selector];
            delegateMethod(delegate, selector, self, success, context);
        }
    }
}

- (BOOL) shouldCloseWindowController: (NSWindowController *) controller {
    if (![controller shouldCloseDocument])
        return NO;

    [self canCloseDocumentWithDelegate: nil
                   shouldCloseSelector: NULL
                           contextInfo: NULL];
    return YES;
}

- (BOOL) writeToFile: (NSString *) path ofType: (NSString *) type {
    NSData *data;

    if ([self _isSelectorOverridden: @selector(dataRepresentationOfType:)])
        data = [self dataRepresentationOfType: type];
    else
        data = [self dataOfType: type error: NULL];

    return [data writeToFile: path atomically: YES];
}

// For an override that calls super.
- (BOOL) writeToFile: (NSString *) path
               ofType: (NSString *) type
         originalFile: (NSString *) original
        saveOperation: (NSSaveOperationType) operation
{
    NSError *error = nil;
    BOOL written = [self writeToURL: [NSURL fileURLWithPath: path]
                             ofType: type
                              error: &error];
    [self _setOldWriterError: error];
    return written;
}

- (BOOL) writeToURL: (NSURL *) url ofType: (NSString *) type {
    NSUnimplementedMethod();
    return 0;
}

// Not -writeSafelyToURL:, which calls this when it is overridden: an override
// that calls super would come back here without end.
- (BOOL) writeWithBackupToFile: (NSString *) path
                        ofType: (NSString *) type
                 saveOperation: (NSSaveOperationType) operation
{
    NSError *error = nil;
    BOOL written = [self _writeSafelyToURL: [NSURL fileURLWithPath: path]
                                    ofType: type
                          forSaveOperation: operation
                                     error: &error];
    [self _setOldWriterError: error];
    return written;
}

- (void) _setUntitledNumber: (int) number {
    NS_EXTRA(NSDocument, self)->_untitledNumber = number;
}

- (void) _undoManagerDidUndoChange: (NSNotification *) note {
    if (![self _finishRevertInUndoManager: [note object]])
        [self updateChangeCount: NSChangeUndone];
}

- (void) _undoManagerDidRedoChange: (NSNotification *) note {
    if (![self _finishRevertInUndoManager: [note object]])
        [self updateChangeCount: NSChangeDone];
}

- (void) _undoManagerDidCloseGroup: (NSNotification *) note {
    // A group of undoable actions that closes is a change of the document, as
    // the undo manager of a document is what counts the changes of an
    // application that registers undo actions and never calls
    // -updateChangeCount: itself. Undoing and redoing are counted by their own
    // notifications. Applications keep what they register while reading a
    // document out of the count by disabling undo registration then.
    NSUndoManager *undoManager = [note object];
    if (NS_EXTRA(NSDocument, self)->_discardingUndoActions ||
        [undoManager isUndoing] || [undoManager isRedoing])
        return;

    [self updateChangeCount: NSChangeDone];
}

- (void) _document: (NSDocument *) document
        didSaveBeforeClosing: (BOOL) saved
                 contextInfo: (void *) info
{
    NS_EXTRA(NSDocument, self)->_savedForClosing = saved;
}

// -saveDocument: tells nothing back, and a window closed after a save that
// failed takes the changes with it. A save that has not answered counts as
// failed.
- (BOOL) _saveBeforeClosing {
    NS_EXTRA(NSDocument, self)->_savedForClosing = NO;
    [self saveDocumentWithDelegate: self
                   didSaveSelector: @selector(_document:
                                           didSaveBeforeClosing:contextInfo:)
                       contextInfo: NULL];
#if __BLOCKS__
    // The save can be queued, or still be writing.
    if (!documentWorkIsInside(&documentQueues(self)->fileAccess))
        [self performSynchronousFileAccessUsingBlock: ^{
        }];
#endif
    return NS_EXTRA(NSDocument, self)->_savedForClosing;
}

- (BOOL) windowShouldClose: sender {
    if ([[NSUserDefaults standardUserDefaults] boolForKey: @"useSheets"]) {
        NSBeginAlertSheet(
                nil,
                NSLocalizedStringFromTableInBundle(
                        @"Yes", nil,
                        [NSBundle bundleForClass: [NSDocument class]], @""),
                NSLocalizedStringFromTableInBundle(
                        @"No", nil,
                        [NSBundle bundleForClass: [NSDocument class]], @""),
                NSLocalizedStringFromTableInBundle(
                        @"Cancel", nil,
                        [NSBundle bundleForClass: [NSDocument class]], @""),
                sender, self,
                @selector(didEndShouldCloseSheet:returnCode:contextInfo:), NULL,
                sender,
                NSLocalizedStringFromTableInBundle(
                        @"Save changes to %@?", nil,
                        [NSBundle bundleForClass: [NSDocument class]], @""),
                [self displayName]);

        return NO;
    } else {
        if (![self isDocumentEdited])
            return YES;
        else {
            int result = NSRunAlertPanel(
                    nil,
                    NSLocalizedStringFromTableInBundle(
                            @"Save changes to %@?", nil,
                            [NSBundle bundleForClass: [NSDocument class]], @""),
                    NSLocalizedStringFromTableInBundle(
                            @"Yes", nil,
                            [NSBundle bundleForClass: [NSDocument class]], @""),
                    NSLocalizedStringFromTableInBundle(
                            @"No", nil,
                            [NSBundle bundleForClass: [NSDocument class]], @""),
                    NSLocalizedStringFromTableInBundle(
                            @"Cancel", nil,
                            [NSBundle bundleForClass: [NSDocument class]], @""),
                    [self displayName]);

            switch (result) {
            case NSAlertDefaultReturn:
                return [self _saveBeforeClosing];

            case NSAlertAlternateReturn:
                // Let's prep the document to close cleanly.
                for (id editor in [[NS_EXTRA(NSDocument, self)->_activeEditors copy] autorelease]) {
                    [editor discardEditing];
                }
                [self updateChangeCount: NSChangeCleared];
                return YES;

            case NSAlertOtherReturn:
            default:
                return NO;
            }
        }
    }
}

- (void) didEndShouldCloseSheet: (NSWindow *) sheet
                     returnCode: (int) returnCode
                    contextInfo: (void *) contextInfo
{
    NSWindow *window = (NSWindow *) contextInfo;

    switch (returnCode) {
    case NSAlertDefaultReturn:
        if ([self _saveBeforeClosing])
            [window close];
        break;

    case NSAlertAlternateReturn:
        [window close];
        break;

    case NSAlertOtherReturn:
    default:
        break;
    }
}

#if 0
-(void)windowWillClose:(NSNotification *)note {
   NSWindow *window=[note object];
   int       count=[_windowControllers count];

   while(--count>=0){
    NSWindowController *controller=[_windowControllers objectAtIndex:count];

    if([controller isWindowLoaded] && window==[controller window]){
     BOOL closeMe = [controller shouldCloseDocument]; 
     [_windowControllers removeObjectAtIndex:count]; 
     if (closeMe) 
      [self close]; 
     return; 
    }
   }
}
#endif

- (void) textDidChange: (NSNotification *) aNotification {
    [self updateChangeCount: NSChangeDone];
}

#if __BLOCKS__
- (void) performSynchronousFileAccessUsingBlock: (void (NS_NOESCAPE ^)(void)) block {
    if (block == nil)
        return;
    DocumentWorkQueue *queue = &documentQueues(self)->fileAccess;
    submitDocumentWork(self, queue, documentWorkIsInside(queue) ? DocumentWorkJoins : DocumentWorkWaits,
                       ^(void (^finished)(void)) {
                           block();
                           finished();
                       });
}
#endif /* __BLOCKS__ */

- (NSString *) fileNameExtensionForType: (NSString *) typeName
                          saveOperation: (NSSaveOperationType) saveOperation
{
    if ([typeName length] == 0)
        return nil;

    CFStringRef preferred = UTTypeCopyPreferredTagWithClass((CFStringRef) typeName, kUTTagClassFilenameExtension);
    if (preferred != NULL)
        return [(NSString *) preferred autorelease];

    // A type that is not a content type identifier is a document type name.
    return [[[NSDocumentController sharedDocumentController] fileExtensionsFromType: typeName] firstObject];
}

- (BOOL) checkAutosavingSafetyAndReturnError: (NSError **) outError {
    // The checks of macOS (a document untouched for a long time, a folder where
    // users do not usually edit) are not made: no error is ever signalled.
    return YES;
}

// The name copies of a duplicate are made from: a document with a file is named
// without its extension, a duplicate keeps the name it was made from.
- (NSString *) _duplicateBaseName {
    if (NS_EXTRA(NSDocument, self)->_duplicateBaseName != nil)
        return NS_EXTRA(NSDocument, self)->_duplicateBaseName;
    NSString *name = [self displayName];
    if (NS_EXTRA(NSDocument, self)->_fileURL != nil)
        name = [name stringByDeletingPathExtension];
    return name;
}

- (void) _setDuplicateBaseName: (NSString *) name contentsURL: (NSURL *) url {
    [NS_EXTRA(NSDocument, self)->_duplicateBaseName release];
    NS_EXTRA(NSDocument, self)->_duplicateBaseName = [name copy];
    [self setAutosavedContentsFileURL: url];
    NS_EXTRA(NSDocument, self)->_removesAutosavedContents = (url != nil);
}

- (NSDocument *) duplicateAndReturnError: (NSError **) outError {
    NSString *type = [self autosavingFileType];
    NSString *extension = [self fileNameExtensionForType: type saveOperation: NSAutosaveElsewhereOperation];
    NSString *fileName = [NSString stringWithFormat: @"Duplicate %@", [[NSProcessInfo processInfo] globallyUniqueString]];
    if ([extension length] > 0)
        fileName = [fileName stringByAppendingPathExtension: extension];
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent: fileName]];

    // The copy is made from a file holding the current contents, as a file of
    // the autosaved kind: it is not the document's own file.
    if (![self writeSafelyToURL: url ofType: type forSaveOperation: NSAutosaveElsewhereOperation error: outError])
        return nil;

    NSString *baseName = [self _duplicateBaseName];
    NSDocument *copy = [[NSDocumentController sharedDocumentController] duplicateDocumentWithContentsOfURL: url
                                                                                                  copying: NO
                                                                                              displayName: baseName
                                                                                                    error: outError];
    if (copy == nil) {
        [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
        return nil;
    }
    [copy _setDuplicateBaseName: baseName contentsURL: url];
    return copy;
}

- (void) duplicateDocumentWithDelegate: delegate
                  didDuplicateSelector: (SEL) selector
                           contextInfo: (void *) info
{
    // First make sure there are no uncommitted changes
    for (id editor in [[NS_EXTRA(NSDocument, self)->_activeEditors copy] autorelease])
        [editor commitEditing];

    NSError *error = nil;
    BOOL duplicated = [self duplicateAndReturnError: &error] != nil;
    if (!duplicated && error != nil)
        [self presentError: error];

    if ([delegate respondsToSelector: selector]) {
        void (*delegateMethod)(id, SEL, id, BOOL, void *) =
                (void (*)(id, SEL, id, BOOL, void *)) [delegate methodForSelector: selector];
        delegateMethod(delegate, selector, self, duplicated, info);
    }
}

- (void) duplicateDocument: sender {
    [self duplicateDocumentWithDelegate: nil didDuplicateSelector: NULL contextInfo: NULL];
}

#if __BLOCKS__
// Only inside an access to the file.
- (void) _saveInBackgroundToURL: (NSURL *) url
                         ofType: (NSString *) type
               forSaveOperation: (NSSaveOperationType) operation
              completionHandler: (void (^)(NSError *)) completionHandler
{
    if ([self _refusesSaveOperation: operation toPath: [url path]]) {
        completionHandler([self _changedByAnotherProcessError]);
        return;
    }

    struct stat before = {0};
    BOOL unchanged = [self _isWriteOfUnchangedFile: [url path] info: &before];
    const void *access = &documentQueues(self)->fileAccess;
    __block _NSDocumentBackgroundSave *save = [[_NSDocumentBackgroundSave alloc] init];
    save->changeCount = NS_EXTRA(NSDocument, self)->_changeCount;
    objc_setAssociatedObject(self, &documentBackgroundSaveKey, save, OBJC_ASSOCIATION_RETAIN);
    @synchronized([_NSDocumentBackgroundSave class]) {
        if (documentBackgroundSaves == nil)
            documentBackgroundSaves = [NSMutableArray new];
        [documentBackgroundSaves addObject: save];
    }

    __block BOOL saved = NO;
    __block NSError *failure = nil;
    // Made here and released on the main thread: it keeps the document, which
    // must not go away on another one. The writer's block keeps nothing.
    __block NSDocument *document = self;
    __block void (^finish)(void) = [^{
        insideDocumentScope(access, ^{
            NSError *error = [failure autorelease];
            @try {
                if (saved)
                    [self _finishSaveToURL: url ofType: type forSaveOperation: operation];
                else if (unchanged)
                    [self _recordDateOfFailedWrite: &before];
            } @finally {
                objc_setAssociatedObject(self, &documentBackgroundSaveKey, nil, OBJC_ASSOCIATION_RETAIN);
                @try {
                    completionHandler(saved ? nil : error != nil ? error : [self _saveFailedError]);
                } @finally {
                    documentWorkSetFlag(&save->finished);
                    @synchronized([_NSDocumentBackgroundSave class]) {
                        [documentBackgroundSaves removeObjectIdenticalTo: save];
                    }
                    [save release];
                }
            }
        });
    } copy];

    [save retain];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        insideDocumentScope(access, ^{
            NSError *error = nil;
            @try {
                saved = [document writeSafelyToURL: url ofType: type forSaveOperation: operation error: &error];
            } @catch (NSException *exception) {
                // It ends the process on macOS, with the document unsaved.
                NSLog(@"%@ was not saved: %@", [url path], exception);
                saved = NO;
                error = nil;
            }
            failure = [error retain];
        });
        [pool drain];
        documentWorkSetFlag(&save->unblocked);
        addDocumentMainTask(finish);
    });
    documentWorkWaitFor(&save->unblocked);
    [save release];
}

- (void) saveToURL: (NSURL *) url
            ofType: (NSString *) typeName
  forSaveOperation: (NSSaveOperationType) saveOperation
 completionHandler: (void (^)(NSError *errorOrNil)) completionHandler
{
    [self performAsynchronousFileAccessUsingBlock: ^(void (^finished)(void)) {
        void (^complete)(NSError *) = ^(NSError *error) {
            finished();
            if (completionHandler != nil)
                onMainThread(^{
                    completionHandler(error);
                });
        };
        // A subclass from before this method, which overrides only the one that
        // returns an error, is asked through it, on this thread. One that
        // overrides both is not (macOS 10.14.4, 26.7.3, 27.3).
        BOOL old = [self _isSelectorOverridden: @selector(saveToURL:ofType:forSaveOperation:error:)] &&
                   ![self _isSelectorOverridden: @selector(saveToURL:ofType:forSaveOperation:completionHandler:)];
        if (!old && [url isFileURL] &&
            objc_getAssociatedObject(self, &documentBackgroundSaveKey) == nil &&
            [self canAsynchronouslyWriteToURL: url ofType: typeName forSaveOperation: saveOperation]) {
            [self _saveInBackgroundToURL: url
                                  ofType: typeName
                        forSaveOperation: saveOperation
                       completionHandler: complete];
        } else {
            NSError *error = nil;
            BOOL saved = old
                    ? [self saveToURL: url ofType: typeName forSaveOperation: saveOperation error: &error]
                    : [self _saveOnThisThreadToURL: url
                                            ofType: typeName
                                  forSaveOperation: saveOperation
                                             error: &error];
            complete(saved ? nil : error != nil ? error : [self _saveFailedError]);
        }
    }];
}

- (void) autosaveWithImplicitCancellability: (BOOL) autosavingIsImplicitlyCancellable
                          completionHandler: (void (^)(NSError *errorOrNil)) completionHandler
{
    // Autosaves in place only. For classes that do not autosave in place, or
    // with nothing to save, there is no autosave location and nothing is written.
    BOOL (^wanted)(void) = ^BOOL {
        return [self hasUnautosavedChanges] && [self fileURL] != nil &&
               [[self class] autosavesInPlace];
    };
    if (!wanted()) {
        if (completionHandler != nil)
            completionHandler(nil);
        return;
    }

    [self performAsynchronousFileAccessUsingBlock: ^(void (^finished)(void)) {
        void (^complete)(NSError *) = ^(NSError *error) {
            finished();
            if (completionHandler != nil)
                completionHandler(error);
        };
        // An earlier save can have written everything.
        if (!wanted()) {
            complete(nil);
            return;
        }
        const void *key = @selector(autosavingIsImplicitlyCancellable);
        objc_setAssociatedObject(self, key, [NSNumber numberWithBool: autosavingIsImplicitlyCancellable],
                                 OBJC_ASSOCIATION_RETAIN);
        [self saveToURL: [self fileURL]
                           ofType: [self autosavingFileType]
                 forSaveOperation: NSAutosaveInPlaceOperation
                completionHandler: ^(NSError *error) {
                    objc_setAssociatedObject(self, key, nil, OBJC_ASSOCIATION_RETAIN);
                    complete(error);
                }];
    }];
}
#endif /* __BLOCKS__ */

// Block_private.h: the block's type encoding, or NULL when it has none.
extern const char *_Block_signature(void *block);

// The type encoding of a block returning void and taking one BOOL (B on arm64,
// c where BOOL is a char), with the frame offsets removed.
static BOOL blockTakesOneBOOL(const char *signature) {
    char stripped[32];
    size_t length = 0;

    for (; signature != NULL && *signature != '\0'; signature++) {
        if (*signature >= '0' && *signature <= '9')
            continue;
        if (length + 1 >= sizeof(stripped))
            return NO;
        stripped[length++] = *signature;
    }
    stripped[length] = '\0';
    return strcmp(stripped, "v@?B") == 0 || strcmp(stripped, "v@?c") == 0;
}

#if __BLOCKS__
// Private AppKit entry point that apps call on their document subclasses (seen
// from Automator's AMDocument). Its signature is not documented. It is taken to
// mean "check that autosaving is safe, then continue": the argument is a block
// taking a BOOL, called with the answer of the documented
// -checkAutosavingSafetyAndReturnError:. Nothing is saved here. A block of
// another shape raises instead of being called with the wrong arguments.
- (void) _checkAutosavingThenContinue: (void (^)(BOOL proceed)) continuation {
    if (continuation != nil) {
        const char *signature = _Block_signature((void *) continuation);

        if (!blockTakesOneBOOL(signature)) {
            NSLog(@"-[NSDocument _checkAutosavingThenContinue:] got a block with signature \"%s\"; expected v@?B",
                  signature != NULL ? signature : "(none)");
            [NSException raise: NSInvalidArgumentException
                        format: @"-[%@ _checkAutosavingThenContinue:] expects a block taking one BOOL", [self class]];
        }
    }

    NSError *error = nil;
    BOOL safe = [self checkAutosavingSafetyAndReturnError: &error];

    if (!safe && error != nil)
        NSLog(@"Autosaving %@ is not safe: %@", [self displayName], error);
    if (continuation != nil)
        continuation(safe);
}

- (void) continueActivityUsingBlock: (void (^)(void)) block {
    if (block == nil)
        return;
    // Activities that the block starts do not wait for the current one.
    insideDocumentScope(&documentQueues(self)->continuation, block);
}
#endif /* __BLOCKS__ */

- (void) unblockUserInteraction {
#if __BLOCKS__
    _NSDocumentBackgroundSave *save =
            [[objc_getAssociatedObject(self, &documentBackgroundSaveKey) retain] autorelease];
    if (save != nil)
        documentWorkSetFlag(&save->unblocked);
#endif
}

#if __BLOCKS__
- (void) continueAsynchronousWorkOnMainThreadUsingBlock: (void (^)(void)) block {
    if (block == nil)
        return;

    const void *access = &documentQueues(self)->fileAccess;
    if (documentWorkIsInside(access)) {
        // Still part of that access: what the block does to the file does not
        // wait for it.
        void (^work)(void) = block;
        block = ^{
            insideDocumentScope(access, work);
        };
    }
    addDocumentMainTask(block);
}

// QUIRK: waiting synchronously only makes a difference for a document that
// autosaves in place. Any other one runs the block at once even if an earlier
// activity has not completed. Without synchronous waiting the block never runs
// before the method returns, but later on the main thread. Not documented. Evidence: black-box
// observation on macOS 10.14.4, 26.7.3 and 27.3 (tier 2).
// Test: tests/appkit-document-save-order.m (test_quirk_activity_waiting)
- (void) performActivityWithSynchronousWaiting: (BOOL) waitSynchronously
                                    usingBlock: (void (^)(void (^activityCompletionHandler)(void))) block
{
    if (block == nil)
        return;

    _NSDocumentWorkQueues *queues = documentQueues(self);
    DocumentWorkMode mode = DocumentWorkFollows;
    // Waiting inside the block of an activity would wait for itself. macOS
    // hangs there without -continueActivityUsingBlock:; here the block runs.
    if (documentWorkIsInside(&queues->continuation) ||
        (waitSynchronously && (![[self class] autosavesInPlace] || documentWorkIsInside(&queues->activities))))
        mode = DocumentWorkJoins;
    else if (waitSynchronously)
        mode = DocumentWorkWaits;
    submitDocumentWork(self, &queues->activities, mode, block);
}

// QUIRK: on the main thread, the block of a document that autosaves in place
// always runs later. Any other document runs it at once, and waits first while
// another access to the file has not completed. Inside the block of an access it
// runs at once in both cases. Not documented.
// Evidence: black-box observation on macOS 10.14.4, 26.7.3 and 27.3 (tier 2).
// Test: tests/appkit-document-save-order.m (test_quirk_file_access_waiting)
- (void) performAsynchronousFileAccessUsingBlock: (void (^)(void (^fileAccessCompletionHandler)(void))) block {
    if (block == nil)
        return;

    DocumentWorkQueue *queue = &documentQueues(self)->fileAccess;
    DocumentWorkMode mode = DocumentWorkWaits;
    if (documentWorkIsInside(queue))
        mode = DocumentWorkJoins;
    else if ([NSThread isMainThread] && [[self class] autosavesInPlace])
        mode = DocumentWorkFollows;
    submitDocumentWork(self, queue, mode, block);
}
#endif /* __BLOCKS__ */

- (void) browseDocumentVersions: (id) sender {
}

- (void) invalidateRestorableState {
}

+ (NSArray *) restorableStateKeyPaths {
    return [NSArray array];
}

- (void) encodeRestorableStateWithCoder: (NSCoder *) coder {
}

- (void) encodeRestorableStateWithCoder: (NSCoder *) coder backgroundQueue: (NSOperationQueue *) queue {
    [self encodeRestorableStateWithCoder: coder];
}

- (void) restoreStateWithCoder: (NSCoder *) coder {
}

#if __BLOCKS__
- (void) restoreDocumentWindowWithIdentifier: (NSString *) identifier
                                       state: (NSCoder *) state
                           completionHandler: (void (^)(NSWindow *window, NSError *error)) completionHandler
{
    if ([[self windowControllers] count] == 0) {
        [self makeWindowControllers];
    }
    for (NSWindowController *controller in [self windowControllers]) {
        NSWindow *window = [controller window];
        if ([[window identifier] isEqualToString: identifier]) {
            completionHandler(window, nil);
            return;
        }
    }
    completionHandler(nil, [NSError errorWithDomain: NSCocoaErrorDomain code: NSFeatureUnsupportedError userInfo: nil]);
}
#endif /* __BLOCKS__ */

+ (NSArray *) allowedClassesForRestorableStateKeyPath: (NSString *) keyPath {
    // The base class declares no restorable key paths.
    return [NSArray array];
}

// Both default to what +autosavesInPlace answers.
// https://developer.apple.com/documentation/appkit/nsdocument/autosavesdrafts
// https://developer.apple.com/documentation/appkit/nsdocument/preservesversions
// Darling keeps neither: untitled documents are not autosaved, and there is no
// store for versions.
+ (BOOL) autosavesDrafts {
    return [self autosavesInPlace];
}

+ (BOOL) canConcurrentlyReadDocumentsOfType: (NSString *) typeName {
    return NO;
}

+ (BOOL) preservesVersions {
    return [self autosavesInPlace];
}

+ (BOOL) usesUbiquitousStorage {
    return NO;
}

- (NSPrintOperation *) PDFPrintOperation {
    NSPrintOperation *printing = [self printOperationWithSettings: nil error: NULL];
    NSView *view = [printing view];
    if (view == nil)
        return nil;
    return [NSPrintOperation PDFOperationWithView: view insideRect: [view bounds]
                                           toData: [NSMutableData data] printInfo: [printing printInfo]];
}

- (BOOL) allowsDocumentSharing {
    return NO;
}

- (BOOL) autosavingIsImplicitlyCancellable {
    return [objc_getAssociatedObject(self, @selector(autosavingIsImplicitlyCancellable)) boolValue];
}

// Where a writer may keep the previous contents: beside the file, with a tilde
// before the extension.
// The name is an observation on macOS 10.14.4, 26.7.3 and 27.3.
- (NSURL *) backupFileURL {
    NSURL *url = [self fileURL];
    if (![url isFileURL])
        return nil;

    NSString *name = [[url lastPathComponent] stringByDeletingPathExtension];
    NSString *extension = [url pathExtension];
    name = [name stringByAppendingString: @"~"];
    if ([extension length] != 0)
        name = [name stringByAppendingPathExtension: extension];
    return [[url URLByDeletingLastPathComponent] URLByAppendingPathComponent: name];
}

- (BOOL) canAsynchronouslyWriteToURL: (NSURL *) url ofType: (NSString *) typeName
                  forSaveOperation: (NSSaveOperationType) saveOperation {
    return NO;
}

- (NSString *) defaultDraftName {
    return NSLocalizedStringFromTableInBundle(@"Untitled", nil, [NSBundle bundleForClass: [NSDocument class]], @"");
}

- (void) _rejectScriptCommand: (NSScriptCommand *) command {
    // The scripting bridge does not supply the save options or suspension
    // needed to safely complete these commands.
    [command setScriptErrorNumber: errAEEventNotHandled];
}

- (id) handleCloseScriptCommand: (NSCloseCommand *) command {
    [self _rejectScriptCommand: command];
    return nil;
}

- (id) handlePrintScriptCommand: (NSScriptCommand *) command {
    [self _rejectScriptCommand: command];
    return nil;
}

- (id) handleSaveScriptCommand: (NSScriptCommand *) command {
    [self _rejectScriptCommand: command];
    return nil;
}

- (BOOL) isBrowsingVersions {
    return NO;
}

- (BOOL) isEntireFileLoaded {
    // The base readers load the complete contents before returning.
    return YES;
}

- (BOOL) isLocked {
    struct stat info;

    return stat([[[self fileURL] path] fileSystemRepresentation], &info) == 0 && (info.st_flags & UF_IMMUTABLE) != 0;
}

- (NSString *) lastComponentOfFileName {
    NSString *name = [[self fileURL] lastPathComponent];
    return name != nil ? name : [self displayName];
}

- (void) lockDocument: (id) sender {
#if __BLOCKS__
    [self lockDocumentWithCompletionHandler: nil];
#else
    [self presentError: documentFeatureUnavailable()];
#endif
}

- (void) unlockDocument: (id) sender {
#if __BLOCKS__
    [self unlockDocumentWithCompletionHandler: nil];
#else
    [self presentError: documentFeatureUnavailable()];
#endif
}

- (void) moveDocument: (id) sender {
#if __BLOCKS__
    [self moveDocumentWithCompletionHandler: nil];
#else
    [self presentError: documentFeatureUnavailable()];
#endif
}

- (void) renameDocument: (id) sender {
#if __BLOCKS__
    NSURL *source = [[[self fileURL] retain] autorelease];
    if (![source isFileURL]) {
        [self presentError: documentFeatureUnavailable()];
        return;
    }
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText: NSLocalizedString(@"Rename Document", nil)];
    [alert addButtonWithTitle: NSLocalizedString(@"Rename", nil)];
    [alert addButtonWithTitle: NSLocalizedString(@"Cancel", nil)];
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 260, 24)] autorelease];
    [field setStringValue: [source lastPathComponent]];
    [alert setAccessoryView: field];
    if ([alert runModal] != NSAlertFirstButtonReturn)
        return;
    NSString *name = [field stringValue];
    if ([name length] == 0 || ![name isEqualToString: [name lastPathComponent]] ||
        [name isEqualToString: @"."] || [name isEqualToString: @".."]) {
        [self presentError: fileError(NSFileWriteInvalidFileNameError, @"The name is not a file name.", [source path])];
        return;
    }
    NSURL *url = [[source URLByDeletingLastPathComponent] URLByAppendingPathComponent: name];
    [self _moveToURL: url replacing: NO completionHandler: ^(NSError *error) {
        if (error != nil)
            [self presentError: error];
    }];
#else
    [self presentError: documentFeatureUnavailable()];
#endif
}

- (void) moveDocumentToUbiquityContainer: (id) sender {
    [self presentError: documentFeatureUnavailable()];
}

- (NSSet *) observedPresentedItemUbiquityAttributes {
    return [NSSet set];
}

- (void) prepareSharingServicePicker: (NSSharingServicePicker *) picker {
    // No system sharing services are available for documents.
}

- (void) presentedItemDidChange {
    // The safe-save path checks for external changes before replacing the
    // file. The base class cannot roll back a subclass's partial read.
}

- (void) presentedItemDidMoveToURL: (NSURL *) url {
    onDocumentMainThread(self, @selector(setFileURL:), url);
}

- (void) presentedItemDidChangeUbiquityAttributes: (NSSet *) attributes {
    // There is no ubiquitous storage.
}

- (void) presentedItemDidGainVersion: (NSFileVersion *) version {
    // There is no version store.
}

- (void) presentedItemDidLoseVersion: (NSFileVersion *) version {
    // There is no version store.
}

- (void) presentedItemDidResolveConflictVersion: (NSFileVersion *) version {
    // There is no version store.
}

- (void) saveDocumentToPDF: (id) sender {
    NSPrintOperation *operation = [self PDFPrintOperation];
    NSData *data = [operation _documentPDFData];
    if (data == nil) {
        [self presentError: documentFeatureUnavailable()];
        return;
    }

    NSSavePanel *panel = [NSSavePanel savePanel];
    [panel setAllowedFileTypes: [NSArray arrayWithObject: @"pdf"]];
    NSString *name = [[self displayName] stringByDeletingPathExtension];
    [panel setNameFieldStringValue: [name stringByReplacingOccurrencesOfString: @"/" withString: @"-"]];
    if ([panel runModal] != NSModalResponseOK)
        return;

    NSURL *url = [panel URL];
    if (url == nil || isSameFile([url path], [[self fileURL] path]) ||
        [[url path] isEqualToString: [[self fileURL] path]]) {
        [self presentError: fileError(NSFileWriteFileExistsError,
                @"The PDF destination is the document's own file.", [url path])];
        return;
    }
    [operation setShowsPrintPanel: NO];
    if (![operation runOperation] || [data length] == 0) {
        [self presentError: [self _saveFailedError]];
        return;
    }
    _NSDocumentPDFExport *export = [[_NSDocumentPDFExport alloc] initWithPDFData: data];
    NSError *error = nil;
    BOOL saved = [export writeSafelyToURL: url ofType: @"com.adobe.pdf"
                        forSaveOperation: NSSaveToOperation error: &error];
    [export release];
    if (!saved)
        [self presentError: error != nil ? error : [self _saveFailedError]];
}

- (BOOL) savePanelShowsFileFormatsControl {
    return YES;
}

- (void) updateUserActivityState: (NSUserActivity *) activity {
    // Subclasses add document-specific activity data.
}

- (void) willNotPresentError: (NSError *) error {
    // Subclasses can observe a discarded presentation.
}
- (NSArray *) previewRepresentableActivityItems {
    return objc_getAssociatedObject(self, @selector(previewRepresentableActivityItems));
}

- (void) setPreviewRepresentableActivityItems: (NSArray *) value {
    objc_setAssociatedObject(self, @selector(previewRepresentableActivityItems), value, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

- (NSUserActivity *) userActivity {
    return objc_getAssociatedObject(self, @selector(userActivity));
}

- (void) setUserActivity: (NSUserActivity *) value {
    objc_setAssociatedObject(self, @selector(userActivity), value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#if __BLOCKS__
- (void) _setLock: (BOOL) locked completionHandler: (void (^)(NSError *)) handler {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self performAsynchronousFileAccessUsingBlock: ^(void (^finished)(void)) {
            NSURL *url = [self fileURL];
            NSError *error = nil;
            const char *path = [[url path] fileSystemRepresentation];
            struct stat info;
            if ([url isFileURL]) {
                if (stat(path, &info) != 0 ||
                    chflags(path, locked ? info.st_flags | UF_IMMUTABLE : info.st_flags & ~UF_IMMUTABLE) != 0)
                    error = writeError(errno, [url path]);
                // A file system without these flags.
                else if ([self isLocked] != locked)
                    error = documentFeatureUnavailable();
            }
            finished();
            if (handler != nil)
                handler(error);
        }];
    });
}

- (void) lockWithCompletionHandler: (void (^)(NSError *)) handler {
    [self _setLock: YES completionHandler: handler];
}

- (void) unlockWithCompletionHandler: (void (^)(NSError *)) handler {
    [self _setLock: NO completionHandler: handler];
}

- (void) lockDocumentWithCompletionHandler: (void (^)(BOOL)) handler {
    [self lockWithCompletionHandler: ^(NSError *error) {
        if (error != nil)
            [self presentError: error];
        if (handler != nil)
            handler(error == nil);
    }];
}

- (void) unlockDocumentWithCompletionHandler: (void (^)(BOOL)) handler {
    [self unlockWithCompletionHandler: ^(NSError *error) {
        if (error != nil)
            [self presentError: error];
        if (handler != nil)
            handler(error == nil);
    }];
}

// An item at the new place is replaced, as on macOS (10.14.4, 26.7.3, 27.3).
- (void) moveToURL: (NSURL *) url completionHandler: (void (^)(NSError *)) handler {
    [self _moveToURL: url replacing: YES completionHandler: handler];
}

static BOOL moveFile(NSString *source, NSString *target, BOOL replacing, NSError **error) {
    const char *from = [source fileSystemRepresentation];
    const char *to = [target fileSystemRepresentation];
    if (renamex_np(from, to, replacing ? 0 : RENAME_EXCL) == 0)
        return YES;
    if (errno != EXDEV) {
        *error = errno == EEXIST ? fileError(NSFileWriteFileExistsError, @"The destination already exists.", target)
                                 : writeError(errno, target);
        return NO;
    }

    // Another volume: copied beside the target first, so that a copy that
    // stops half way changes nothing.
    NSFileManager *manager = [NSFileManager defaultManager];
    NSString *name = [NSString stringWithFormat: @".darling-move.%@", [[NSUUID UUID] UUIDString]];
    NSString *copy = [[target stringByDeletingLastPathComponent] stringByAppendingPathComponent: name];
    if ([manager copyItemAtPath: source toPath: copy error: error]) {
        if (renamex_np([copy fileSystemRepresentation], to, replacing ? 0 : RENAME_EXCL) == 0) {
            [manager removeItemAtPath: source error: NULL];
            return YES;
        }
        *error = writeError(errno, target);
    }
    [manager removeItemAtPath: copy error: NULL];
    return NO;
}

- (void) _moveToURL: (NSURL *) url
            replacing: (BOOL) replacing
    completionHandler: (void (^)(NSError *)) handler
{
    onMainThread(^{
        [self performAsynchronousFileAccessUsingBlock: ^(void (^finished)(void)) {
            NSURL *source = [self fileURL];
            NSError *error = nil;
            if (![url isFileURL] || (source != nil && ![source isFileURL]))
                error = documentFeatureUnavailable();
            else if (source == nil) {
                // A document without a file is saved there.
                finished();
                [self saveToURL: url ofType: [self fileType] forSaveOperation: NSSaveAsOperation
                        completionHandler: handler];
                return;
            } else if ([source isEqual: url] ||
                     moveFile([source path], [url path], replacing, &error))
                [self setFileURL: url];
            finished();
            if (handler != nil)
                handler(error);
        }];
    });
}

- (void) moveDocumentWithCompletionHandler: (void (^)(BOOL)) handler {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSURL *source = [[[self fileURL] retain] autorelease];
        if (![source isFileURL]) {
            [self presentError: documentFeatureUnavailable()];
            if (handler != nil)
                handler(NO);
            return;
        }
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        [panel setCanChooseDirectories: YES];
        [panel setCanChooseFiles: NO];
        [panel setAllowsMultipleSelection: NO];
        [panel setDirectoryURL: [source URLByDeletingLastPathComponent]];
        [panel beginSheetModalForWindow: [self windowForSheet] completionHandler: ^(NSModalResponse result) {
            if (result != NSModalResponseOK || [panel URL] == nil) {
                if (handler != nil)
                    handler(NO);
                return;
            }
            NSURL *target = [[panel URL] URLByAppendingPathComponent: [source lastPathComponent]];
            [self _moveToURL: target replacing: NO completionHandler: ^(NSError *error) {
                if (error != nil)
                    [self presentError: error];
                if (handler != nil)
                    handler(error == nil);
            }];
        }];
    });
}

- (void) accommodatePresentedItemDeletionWithCompletionHandler: (void (^)(NSError *)) handler {
    // The document stays open with what it holds.
    if (handler != nil)
        dispatch_async(dispatch_get_main_queue(), ^{ handler(nil); });
}

// A document that does not autosave in place keeps its changes to itself; the
// answer is no error all the same (macOS 10.14.4, 26.7.3, 27.3).
- (void) savePresentedItemChangesWithCompletionHandler: (void (^)(NSError *)) handler {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self autosaveWithImplicitCancellability: NO completionHandler: ^(NSError *error) {
            if (handler != nil)
                handler(error);
        }];
    });
}

// The reader does not say when it is done, so nothing waits for it.
- (void) relinquishPresentedItemToReader: (void (^)(void (^)(void))) reader {
    if (reader != nil)
        addDocumentMainTask(^{ reader(nil); });
}

- (void) relinquishPresentedItemToWriter: (void (^)(void (^)(void))) writer {
    if (writer != nil)
        addDocumentMainTask(^{ [self performAsynchronousFileAccessUsingBlock: writer]; });
}

- (void) shareDocumentWithSharingService: (NSSharingService *) service
                      completionHandler: (void (^)(NSError *)) handler {
    if (handler != nil)
        dispatch_async(dispatch_get_main_queue(), ^{ handler(documentFeatureUnavailable()); });
}

- (void) stopBrowsingVersionsWithCompletionHandler: (void (^)(void)) handler {
    if (handler != nil)
        dispatch_async(dispatch_get_main_queue(), handler);
}
#endif

@end

@implementation NSDocument (NSDocumentViewingAndSaveType)

- (BOOL) isInViewingMode {
    return NO;
}

// NSDocument here never turns an edit into a duplicate.
- (BOOL) editingShouldAutomaticallyDuplicate {
    return NO;
}

- (void) changeSaveType: (id) sender {
}

@end
