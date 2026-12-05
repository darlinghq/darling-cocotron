/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2009 Markus Hitter <mah@jump-ing.de>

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

#import <AppKit/NSApplication.h>
#import <AppKit/NSDocument.h>
#import <AppKit/NSDocumentController.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSOpenPanel.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSWindowController.h>
#import <Foundation/NSUserDefaults.h>
#import <objc/runtime.h>

@interface _NSUnsupportedDocument : NSObject

- (instancetype) initWithType: (NSString *) type error: (NSError **) error;
- (instancetype) initWithContentsOfURL: (NSURL *) url
                                ofType: (NSString *) typeName
                                 error: (NSError *_Nullable *) outError;
- (id) initWithContentsOfURL: (NSURL *) url ofType: (NSString *) typeName;
- (id) initWithContentsOfFile: (NSString *) absolutePath
                       ofType: (NSString *) typeName;

@end

@implementation _NSUnsupportedDocument

- (instancetype) initWithType: (NSString *) type error: (NSError **) error {
    *error = [NSError errorWithDomain: NSCocoaErrorDomain
                                 code: NSFeatureUnsupportedError
                             userInfo: nil];
    [self release];
    return nil;
}

- (instancetype) initWithContentsOfURL: (NSURL *) url
                                ofType: (NSString *) typeName
                                 error: (NSError *_Nullable *) outError
{

    if (outError) {
        *outError = [NSError errorWithDomain: NSCocoaErrorDomain
                                        code: NSFeatureUnsupportedError
                                    userInfo: nil];
    }

    [self release];
    return nil;
}

- (id) initWithContentsOfURL: (NSURL *) url ofType: (NSString *) typeName {
    [self release];
    return nil;
}

- (id) initWithContentsOfFile: (NSString *) absolutePath
                       ofType: (NSString *) typeName
{
    [self release];
    return nil;
}

@end

@interface NSDocument (private)
- (void) _setUntitledNumber: (int) number;
@end

@interface NSDocumentController (forward)
- (void) _updateRecentDocumentsMenu;
@end

@interface NSMenu (private)
- (NSMenu *) _menuWithName: (NSString *) name;
@end

@implementation NSDocumentController

static NSDocumentController *shared = nil;

+ sharedDocumentController {
    if (shared == nil) {
        // NOTE: it is important that this is `self` and not `NSDocumentController` directly;
        //       Xcode subclasses NSDocumentController and invokes this class method on said subclass,
        //       expecting the shared controller to be allocated as that subclass instead of `NSDocumentController`.
        shared = [[self alloc] init];
        [shared _updateRecentDocumentsMenu];
    }

    return shared;
}

- init {
    if (shared == nil)
        shared = self;

    _documents = [NSMutableArray new];
    _fileTypes = [[[[NSBundle mainBundle] infoDictionary]
            objectForKey: @"CFBundleDocumentTypes"] retain];
    _autosavingDelay = 0;
    return self;
}

- (void) dealloc {
    [_documents release];
    [_fileTypes release];
    [super dealloc];
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ requires a keyed coder",
                            [self class]];

    self = [self init];
    if (self != nil) {
        NSArray *documents = [coder decodeObjectForKey: @"NSDocuments"];
        NSArray *fileTypes = [coder decodeObjectForKey: @"NSFileTypes"];
        if (documents != nil) {
            [_documents release];
            _documents = [documents mutableCopy];
        }
        if (fileTypes != nil) {
            [_fileTypes release];
            _fileTypes = [fileTypes copy];
        }
        _autosavingDelay = [coder decodeDoubleForKey: @"NSAutosavingDelay"];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ requires a keyed coder",
                            [self class]];

    [coder encodeObject: _documents forKey: @"NSDocuments"];
    [coder encodeObject: _fileTypes forKey: @"NSFileTypes"];
    [coder encodeDouble: _autosavingDelay forKey: @"NSAutosavingDelay"];
}

- (NSString *) defaultType {
    if ([_fileTypes count] == 0)
        return nil;

    return [(NSDictionary *) [_fileTypes objectAtIndex: 0]
            objectForKey: @"CFBundleTypeName"];
}

- (NSArray *) documentClassNames {
    NSMutableSet *result = [NSMutableSet set];
    int i, count = [_fileTypes count];

    for (i = 0; i < count; i++)
        [result addObject: [(NSDictionary *) [_fileTypes objectAtIndex: i]
                                   objectForKey: @"NSDocumentClass"]];

    return [result allObjects];
}

- (NSTimeInterval) autosavingDelay {
    return _autosavingDelay;
}

- (NSDictionary *) _infoForType: (NSString *) type {
    int i, count = [_fileTypes count];

    for (i = 0; i < count; i++) {
        NSDictionary *check = [_fileTypes objectAtIndex: i];
        NSString *name = [check objectForKey: @"CFBundleTypeName"];

        if ([name isEqualToString: type])
            return check;
    }
    return nil;
}

- (NSString *) displayNameForType: (NSString *) type {
    NSDictionary *info = [self _infoForType: type];
    NSString *result = [info objectForKey: @"CFBundleTypeName"];

    return (result == nil) ? type : result;
}

- (Class) documentClassForType: (NSString *) type {
    NSString *result = nil;
    for (NSDictionary *fileType in _fileTypes) {
        if ([type isEqualToString: [fileType objectForKey: @"CFBundleTypeName"]]) {
            result = [fileType objectForKey: @"NSDocumentClass"];
            break;
        }
    }

    return (result == nil) ? nil : NSClassFromString(result);
}

- (NSArray *) fileExtensionsFromType: (NSString *) type {
    NSDictionary *info = [self _infoForType: type];

    return [info objectForKey: @"CFBundleTypeExtensions"];
}

- (NSArray *) _allFileExtensions {
    NSMutableSet *set = [NSMutableSet set];
    int i, count = [_fileTypes count];

    for (i = 0; i < count; i++) {
        NSArray *add = [(NSDictionary *) [_fileTypes objectAtIndex: i]
                objectForKey: @"CFBundleTypeExtensions"];
        [set addObjectsFromArray: add];
    }

    return [set allObjects];
}

- (NSString *) typeFromFileExtension: (NSString *) extension {
    extension = [extension lowercaseString];
    for (NSDictionary *fileType in _fileTypes)
        for (NSString *name in
             [fileType objectForKey: @"CFBundleTypeExtensions"]) {
            if ([[name lowercaseString] isEqual: extension] ||
                [name isEqual: @"*"])
                return [fileType objectForKey: @"CFBundleTypeName"];
        }

    return nil;
}

- (void) setAutosavingDelay: (NSTimeInterval) value {
    _autosavingDelay = value;
}

- (NSArray *) documents {
    return _documents;
}

- (void) addDocument: (NSDocument *) document {
    [_documents addObject: document];
}

- (void) removeDocument: (NSDocument *) document {
    [_documents removeObjectIdenticalTo: document];
}

- documentForURL: (NSURL *) url {
    int i, count = [_documents count];

    for (i = 0; i < count; i++) {
        NSDocument *document = [_documents objectAtIndex: i];
        NSURL *check = [document fileURL];

        if (check != nil && [check isEqual: url])
            return document;
    }

    return nil;
}

- currentDocument {
    return [[[NSApp mainWindow] windowController] document];
}

- (NSString *) currentDirectory {
    NSDocument *current = [self currentDocument];
    NSURL *url = [current fileURL];

    if (url != nil && [url isFileURL]) {
        NSString *check = [[url path] stringByDeletingLastPathComponent];
        BOOL isDirectory;

        if ([[NSFileManager defaultManager] fileExistsAtPath: check
                                                 isDirectory: &isDirectory])
            if (isDirectory)
                return check;
    }

    NSString *lastOpenPanelDirectory = [[NSUserDefaults standardUserDefaults]
            stringForKey: @"NSNavLastRootDirectory"];
    if (lastOpenPanelDirectory != nil)
        return lastOpenPanelDirectory;

    return NSHomeDirectory();
}

- (BOOL) hasEditedDocuments {
    int count = [_documents count];

    while (--count)
        if ([[_documents objectAtIndex: count] isDocumentEdited])
            return YES;

    return NO;
}

- documentForWindow: (NSWindow *) window {
    return [[window windowController] document];
}

- (NSString *) typeForContentsOfURL: (NSURL *) url error: (NSError **) error {
    if (![url isFileURL])
        return nil;

    NSString *extension = [[url path] pathExtension];
    if (extension == nil)
        return nil;

    NSString *UTI;

    BOOL success = [url getResourceValue: &UTI
                                  forKey: NSURLTypeIdentifierKey
                                   error: error];
    if (!success) {
        return nil;
    }

    for(NSDictionary *fileType in _fileTypes) {
        if ([[fileType objectForKey: @"LSItemContentTypes"] containsObject: UTI]) {
            return [fileType objectForKey: @"CFBundleTypeName"];
        }
    }
    return nil;
}

- makeDocumentWithContentsOfFile: (NSString *) path ofType: (NSString *) type {
    id result;
    Class class = [self documentClassForType: type];

    result = [[[class alloc] initWithContentsOfFile: path
                                             ofType: type] autorelease];

    return result;
}

- makeDocumentWithContentsOfURL: (NSURL *) url
                         ofType: (NSString *) type
                          error: (NSError **) error
{
    id result;
    Class class = [self documentClassForType: type];

    result = [[[class alloc] initWithContentsOfURL: url
                                            ofType: type] autorelease];
    return result;
}

- makeDocumentForURL: (NSURL *) url
        withContentsOfURL: (NSURL *) contentsURL
                   ofType: (NSString *) type
                    error: (NSError **) error
{
    id result = nil;
    Class class = [self documentClassForType: type];

    result = [[[class alloc] initForURL: url
                      withContentsOfURL: contentsURL
                                 ofType: type
                                  error: error] autorelease];

    return result;
}

- (id) makeUntitledDocumentOfType: (NSString *) type {
    static int nextUntitledNumber = 1;
    id result = nil;
    Class class = [self documentClassForType: type];

    NSError *error = nil;
    result = [[[class alloc] initWithType: type error: &error] autorelease];
    if (result)
        [result _setUntitledNumber: nextUntitledNumber++];
    else
        [self presentError: error];

    return result;
}

- (id) makeUntitledDocumentOfType: (NSString *) type
                            error: (NSError **) outError
{
    /* Cocoa documentation says:
         "For backward binary compatibility with Mac OS X v10.3 and earlier,
          the default implementation of this method instead invokes
       makeUntitledDocumentOfType: if it is overridden." Hence we need to check
       if this class is a subclass that has this method overridden.
    */
    IMP mine = [NSDocumentController
            instanceMethodForSelector: @selector(makeUntitledDocumentOfType:)];
    IMP theirs =
            [self methodForSelector: @selector(makeUntitledDocumentOfType:)];
    if (mine != theirs) {
        return [self makeUntitledDocumentOfType: type];
    }

    static int nextUntitledNumber = 1;
    id result = nil;
    Class class = [self documentClassForType: type];

    NSError *error = nil;
    result = [[[class alloc] initWithType: type error: &error] autorelease];
    if (result)
        [result _setUntitledNumber: nextUntitledNumber++];
    else {
        if (outError)
            *outError = error;
        else
            [self presentError: error];
    }

    return result;
}

- openUntitledDocumentOfType: (NSString *) type display: (BOOL) display {
    NSDocument *result = [self makeUntitledDocumentOfType: type error: NULL];

    if (result != nil)
        [self addDocument: result];

    [result makeWindowControllers];

    if (display)
        [result showWindows];

    return result;
}

- openUntitledDocumentAndDisplay: (BOOL) display error: (NSError **) error {
    NSString *type = [self defaultType];
    /* Cocoa documentation says:
         "For backward binary compatibility with Mac OS X v10.3 and earlier,
          the default implementation of this method instead invokes
       openUntitledDocumentOfType:display: if it is overridden." Hence we need
       to check if this class is a subclass that has this method overridden.
    */
    IMP mine = [NSDocumentController instanceMethodForSelector: @selector
                                     (openUntitledDocumentOfType:display:)];
    IMP theirs = [self
            methodForSelector: @selector(openUntitledDocumentOfType:display:)];
    if (mine != theirs) {
        return [self openUntitledDocumentOfType: type display: display];
    }

    NSDocument *result = [self makeUntitledDocumentOfType: type error: error];

    if (result != nil)
        [self addDocument: result];

    [result makeWindowControllers];

    if (display)
        [result showWindows];

    return result;
}

- openDocumentWithContentsOfFile: (NSString *) path display: (BOOL) display {
    NSString *extension = [path pathExtension];
    NSString *type = [self typeFromFileExtension: extension];
    NSDocument *result = [self makeDocumentWithContentsOfFile: path
                                                       ofType: type];

    if (result != nil)
        [self addDocument: result];

    [result makeWindowControllers];

    if (display)
        [result showWindows];

    [self noteNewRecentDocument: result];

    return result;
}

- openDocumentWithContentsOfURL: (NSURL *) url
                        display: (BOOL) display
                          error: (NSError **) error
{
    IMP mine = [NSDocumentController instanceMethodForSelector: @selector
                                     (openDocumentWithContentsOfFile:display:)];
    IMP theirs = [self methodForSelector: @selector
                       (openDocumentWithContentsOfFile:display:)];

    if ([url isFileURL] && mine != theirs)
        return [self openDocumentWithContentsOfFile: [url path]
                                            display: display];
    else
        return [self _openDocumentWithContentsOfURL: url
                                            display: display
                                              error: error];
}

// Opens the document the way -openDocumentWithContentsOfURL:display:
// completionHandler: does, without the deprecated synchronous methods that
// subclasses may override (Xcode's IDEDocumentController asserts that
// -openDocumentWithContentsOfURL:display:error: is never called).
- (NSDocument *) _openDocumentWithContentsOfURL: (NSURL *) url
                                        display: (BOOL) display
                                          error: (NSError **) error
{
    NSDocument *result = [self documentForURL: url];

    if (result == nil) {
        NSError *type_error = nil;
        NSString *type = [self typeForContentsOfURL: url
                                              error: &type_error];

        if (type == nil || type_error != nil) {
            if (error) {
                *error = type_error;
            }
            return nil;
        }

        result = [self makeDocumentWithContentsOfURL: url
                                              ofType: type
                                               error: error];
        if (result != nil) {
            [self addDocument: result];
            [result makeWindowControllers];
            [self noteNewRecentDocument: result];
        }
    }
    if (display)
        [result showWindows];

    return result;
}

- (void) openDocumentWithContentsOfURL: (NSURL *) url
                               display: (BOOL) displayDocument
                     completionHandler: (void (^)(NSDocument *document,
                                                  BOOL documentWasAlreadyOpen,
                                                  NSError *error)) completionHandler
{
    BOOL alreadyOpen = [self documentForURL: url] != nil;
    NSError *error = nil;
    NSDocument *document = [self _openDocumentWithContentsOfURL: url
                                                        display: displayDocument
                                                          error: &error];

    if (completionHandler != nil)
        completionHandler(document, alreadyOpen, document == nil ? error : nil);
}

- openDocumentWithContentsOfURL: (NSURL *) url display: (BOOL) display {
    NSError *error = nil;

    return [self openDocumentWithContentsOfURL: url
                                       display: display
                                         error: &error];
}

- (void) beginOpenPanelWithCompletionHandler: (void (^)(NSArray *urls)) handler {
    NSArray *urls = [self URLsFromRunningOpenPanel];

    if (handler != nil)
        handler([urls count] > 0 ? urls : nil);
}

- (BOOL) reopenDocumentForURL: (NSURL *) url
            withContentsOfURL: (NSURL *) contentsUL
                        error: (NSError **) error
{
    if (contentsUL == nil) {
        if (error != NULL)
            *error = [NSError errorWithDomain: NSCocoaErrorDomain
                                          code: NSFeatureUnsupportedError
                                      userInfo: [NSDictionary dictionaryWithObject:
                                              @"A contents URL is required to reopen a document."
                                                                 forKey:
                                              NSLocalizedDescriptionKey]];
        return NO;
    }

    NSError *typeError = nil;
    NSString *type = nil;
    if (url != nil)
        type = [self typeForContentsOfURL: url error: &typeError];
    if (type == nil)
        type = [self typeForContentsOfURL: contentsUL error: &typeError];
    if (type == nil)
        type = [self typeFromFileExtension: [[(url != nil ? url : contentsUL) path]
                                                      pathExtension]];
    if (type == nil && url == nil)
        type = [self defaultType];
    if (type == nil) {
        if (error != NULL)
            *error = typeError != nil ? typeError :
                    [NSError errorWithDomain: NSCocoaErrorDomain
                                         code: NSFeatureUnsupportedError
                                     userInfo: nil];
        return NO;
    }

    NSDocument *document = (url != nil) ? [self documentForURL: url] : nil;
    if (document != nil) {
        if (![document revertToContentsOfURL: contentsUL
                                      ofType: type
                                       error: error])
            return NO;
    } else {
        document = [self makeDocumentForURL: url
                          withContentsOfURL: contentsUL
                                     ofType: type
                                      error: error];
        if (document == nil)
            return NO;
        [self addDocument: document];
        [document makeWindowControllers];
    }

    [document setFileType: type];
    [document setAutosavedContentsFileURL: contentsUL];
    if (url == nil || ![url isEqual: contentsUL])
        [document updateChangeCount: NSChangeReadOtherContents];
    [document showWindows];
    return YES;
}

- (void) _closeDocumentsStartingWith: (NSDocument *) document
                         shouldClose: (BOOL) shouldClose
                     closeAllContext: (NSDictionary *) context
{
    // This is a recursive callback method. Start it by passing in a document of
    // nil.
    void (*delegateMethod)(id, SEL, id, BOOL, void *);

    if (shouldClose) {
        [document close];
        if ([_documents count] > 0) {
            [[_documents lastObject]
                    canCloseDocumentWithDelegate: self
                             shouldCloseSelector: @selector
                             (_closeDocumentsStartingWith:
                                              shouldClose:closeAllContext:)
                                     contextInfo: context];
            return;
        }
    }

    // Inform our closeAllDocuments delegate of the results.
    id delegate = [context objectForKey: @"delegate"];
    SEL selector = NSSelectorFromString([context objectForKey: @"selector"]);
    void *info = [[context objectForKey: @"contextInfo"] pointerValue];
    [context release];
    if ([delegate respondsToSelector: selector]) {
        void (*delegateMethod)(id, SEL, id, BOOL, void *);
        delegateMethod =
                (void (*)(id, SEL, id, BOOL,
                          void *)) [delegate methodForSelector: selector];
        delegateMethod(delegate, selector, self, ([_documents count] == 0),
                       info);
    }
}

- (void) closeAllDocumentsWithDelegate: delegate
                   didCloseAllSelector: (SEL) selector
                           contextInfo: (void *) info
{
    NSDictionary *closeAllContext = [[NSDictionary alloc]
            initWithObjectsAndKeys: delegate, @"delegate",
                                    NSStringFromSelector(selector), @"selector",
                                    [NSValue valueWithPointer: info],
                                    @"contextInfo", nil];
    [self _closeDocumentsStartingWith: nil
                          shouldClose: YES
                      closeAllContext: closeAllContext];
}

- (void) _reviewNextUnsavedDocument: (NSDocument *) document
                       shouldClose: (BOOL) shouldClose
                           context: (NSMutableDictionary *) context
{
    // Recursive callback: start it with a nil document.
    NSMutableArray *pending = [context objectForKey: @"pending"];
    BOOL finished = NO;
    BOOL reviewedAll = YES;

    if (document != nil && !shouldClose) {
        finished = YES;
        reviewedAll = NO;
    }

    while (!finished) {
        NSDocument *next = nil;

        while ([pending count] > 0) {
            NSDocument *candidate = [[pending objectAtIndex: 0] retain];
            [pending removeObjectAtIndex: 0];
            if ([_documents containsObject: candidate] &&
                [candidate isDocumentEdited])
                next = [candidate autorelease];
            else
                [candidate release];
            if (next != nil)
                break;
        }
        if (next == nil) {
            finished = YES;
            break;
        }
        [next canCloseDocumentWithDelegate: self
                       shouldCloseSelector: @selector
                       (_reviewNextUnsavedDocument:shouldClose:context:)
                               contextInfo: context];
        return;
    }

    id delegate = [context objectForKey: @"delegate"];
    SEL selector = NSSelectorFromString([context objectForKey: @"selector"]);
    void *info = [[context objectForKey: @"contextInfo"] pointerValue];
    [context retain];
    [context release];
    if (delegate != nil && [delegate respondsToSelector: selector]) {
        void (*delegateMethod)(id, SEL, id, BOOL, void *);
        delegateMethod =
                (void (*)(id, SEL, id, BOOL,
                          void *)) [delegate methodForSelector: selector];
        delegateMethod(delegate, selector, self, reviewedAll, info);
    }
}

- (void) reviewUnsavedDocumentsWithAlertTitle: (NSString *) title
                                  cancellable: (BOOL) cancellable
                                     delegate: delegate
                         didReviewAllSelector: (SEL) selector
                                  contextInfo: (void *) info
{
    NSMutableArray *pending = [NSMutableArray array];
    NSDocument *document;

    for (document in _documents) {
        if ([document isDocumentEdited])
            [pending addObject: document];
    }

    NSMutableDictionary *context = [NSMutableDictionary dictionary];
    [context setObject: pending forKey: @"pending"];
    if (delegate != nil)
        [context setObject: delegate forKey: @"delegate"];
    if (selector != NULL)
        [context setObject: NSStringFromSelector(selector) forKey: @"selector"];
    [context setObject: [NSValue valueWithPointer: info] forKey: @"contextInfo"];
    [context setObject: [NSNumber numberWithBool: cancellable]
                forKey: @"cancellable"];
    if (title != nil)
        [context setObject: title forKey: @"title"];

    [self _reviewNextUnsavedDocument: nil shouldClose: YES context: context];
}

- (NSError *) willPresentError: (NSError *) error {
    // do nothing
    return error;
}

- (BOOL) presentError: (NSError *) error {
    return [NSApp presentError: [self willPresentError: error]];
}

- (void) presentError: (NSError *) error
            modalForWindow: (NSWindow *) window
                  delegate: delegate
        didPresentSelector: (SEL) selector
               contextInfo: (void *) info
{
    [NSApp presentError: [self willPresentError: error]
                modalForWindow: window
                      delegate: delegate
            didPresentSelector: selector
                   contextInfo: info];
}

- (int) runModalOpenPanel: (NSOpenPanel *) openPanel
                 forTypes: (NSArray *) extensions
{
    int result = [openPanel runModalForDirectory: [self currentDirectory]
                                            file: nil
                                           types: extensions];
    if (result)
        [[NSUserDefaults standardUserDefaults]
                setObject: [openPanel directory]
                   forKey: @"NSNavLastRootDirectory"];
    return result;
}

// Private AppKit hook: subclasses (Xcode's IDEDocumentController) override it,
// call super and customise the panel (e.g. setCanChooseDirectories:YES).
- (NSOpenPanel *) _setupOpenPanel {
    NSOpenPanel *openPanel = [NSOpenPanel openPanel];

    [openPanel setCanChooseFiles: YES];
    [openPanel setAllowsMultipleSelection: YES];
    return openPanel;
}

- (NSOpenPanel *) _runOpenPanel {
    NSOpenPanel *openPanel = [self _setupOpenPanel];

    if ([self runModalOpenPanel: openPanel
                       forTypes: [self _allFileExtensions]]) {
        return openPanel;
    }

    return nil;
}

- (NSArray *) fileNamesFromRunningOpenPanel {
    return [[self _runOpenPanel] filenames];
}

- (NSArray *) URLsFromRunningOpenPanel {
    return [[self _runOpenPanel] URLs];
}

- (NSMutableArray *) _recentDocumentPaths {
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSMutableArray *paths = [NSMutableArray
            arrayWithArray: [[NSUserDefaults standardUserDefaults]
                                    arrayForKey: @"NSRecentDocumentPaths"]];
    int i, count = [paths count];

    for (i = count - 1; i >= 0; i--)
        if (![fileManager fileExistsAtPath: [paths objectAtIndex: i]])
            [paths removeObjectAtIndex: i];

    if ([paths count] != count)
        [[NSUserDefaults standardUserDefaults]
                setObject: paths
                   forKey: @"NSRecentDocumentPaths"];

    return paths;
}

- (void) _openRecentDocument: sender {
    NSArray *paths = [self _recentDocumentPaths];
    NSMenuItem *item = sender;
    int tag = [item tag];

    if (tag >= 0 && tag < [paths count]) {
        NSError *error = nil;
        NSURL *url = [NSURL fileURLWithPath: [paths objectAtIndex: tag]];

        if (![self openDocumentWithContentsOfURL: url
                                         display: YES
                                           error: &error] ||
            error) {
            if ([url isFileURL]) {
                NSObject<NSApplicationDelegate> *appDelegate = [NSApp delegate];
                if ([appDelegate respondsToSelector: @selector(application:
                                                                 openFiles:)]) {
                    [appDelegate
                            application: NSApp
                              openFiles: [NSArray arrayWithObject: [url path]]];
                } else if ([appDelegate respondsToSelector: @selector
                                        (application:openFile:)]) {
                    [appDelegate application: NSApp openFile: [url path]];
                }
            }
        }
    }
}

- (void) _removeAllRecentDocumentsFromMenu: (NSMenu *) menu {
    int count = [[menu itemArray] count];

    while (--count >= 0) {
        NSMenuItem *check = [[menu itemArray] objectAtIndex: count];

        if (sel_isEqual([check action], @selector(_openRecentDocument:))) {
            [menu removeItemAtIndex: count];
        }
    }
}

- (void) _updateRecentDocumentsMenu {
    NSMenu *menu = [[NSApp mainMenu] _menuWithName: @"_NSRecentDocumentsMenu"];
    NSArray *array = [self _recentDocumentPaths];
    int i, j, count = [array count];
    NSMutableArray *lastPathArray = [[NSMutableArray alloc] init];

    [self _removeAllRecentDocumentsFromMenu: menu];

    if ([[menu itemArray] count] > 0) {
        if ([array count] == 0) {
            if ([[[menu itemArray] objectAtIndex: 0] isSeparatorItem])
                [menu removeItemAtIndex: 0];
        } else {
            if (![[[menu itemArray] objectAtIndex: 0] isSeparatorItem])
                [menu insertItem: [NSMenuItem separatorItem] atIndex: 0];
        }
    }

    // Shorten entries to the last path component, but not for then-duplicates.
    for (i = 0; i < count; i++) {
        NSString *lastPath =
                [(NSString *) [array objectAtIndex: i] lastPathComponent];
        NSInteger occurences = 0;

        for (j = 0; j < count; j++) {
            if ([[(NSString *) [array objectAtIndex: j] lastPathComponent]
                        isEqualToString: lastPath])
                occurences++;
        }
        if (occurences > 1)
            [lastPathArray addObject: [array objectAtIndex: i]];
        else
            [lastPathArray addObject: lastPath];
    }

    while (--count >= 0) {
        NSString *path = [lastPathArray objectAtIndex: count];
        NSMenuItem *item = [[[NSMenuItem alloc]
                initWithTitle: path
                       action: @selector(_openRecentDocument:)
                keyEquivalent: nil] autorelease];

        [item setTag: count];
        [menu insertItem: item atIndex: 0];
    }
    [lastPathArray release];
}

- (NSArray *) recentDocumentURLs {
    NSArray *paths = [self _recentDocumentPaths];
    int i, count = [paths count];
    NSMutableArray *result = [NSMutableArray arrayWithCapacity: count];

    for (i = 0; i < count; i++)
        [result addObject: [NSURL fileURLWithPath: [paths objectAtIndex: i]]];

    return result;
}

// Private per-key recent document lists that Xcode's IDEDocumentController uses
// (one list for editor documents, one for workspaces). Kept in memory; there is
// no sharedfilelist backend to persist or resolve them.
static NSMutableDictionary *_NSRecentDocumentLists(void) {
    static NSMutableDictionary *lists = nil;
    @synchronized([NSDocumentController class]) {
        if (lists == nil)
            lists = [[NSMutableDictionary alloc] init];
    }
    return lists;
}

- (NSArray *) _recentDocumentURLsForKey: (NSString *) key {
    NSMutableDictionary *lists = _NSRecentDocumentLists();

    @synchronized(lists) {
        NSArray *urls = [lists objectForKey: key];

        return (urls == nil) ? [NSArray array] : [[urls copy] autorelease];
    }
}

- (void) _noteNewRecentDocumentURL: (NSURL *) url forKey: (NSString *) key {
    NSMutableDictionary *lists = _NSRecentDocumentLists();

    if (url == nil || key == nil)
        return;

    @synchronized(lists) {
        NSMutableArray *urls = [lists objectForKey: key];

        if (urls == nil) {
            urls = [NSMutableArray array];
            [lists setObject: urls forKey: key];
        }
        [urls removeObject: url];
        [urls insertObject: url atIndex: 0];
        while ([urls count] > [self maximumRecentDocumentCount])
            [urls removeLastObject];
    }
}

- (NSArray *) _resolveRecentDocumentsForKey: (NSString *) key
                        asynchronousUpdater: (void (^)(NSArray *)) updater {
    // The records AppKit hands back are resolved from sandbox bookmarks, which do
    // not exist here: report no recent documents and never call the updater.
    return [NSArray array];
}

- (unsigned) maximumRecentDocumentCount {
    NSString *value = [[NSUserDefaults standardUserDefaults]
            stringForKey: @"NSRecentDocumentMaximum"];

    return (value == nil) ? 10 : [value intValue];
}

- (void) noteNewRecentDocumentURL: (NSURL *) url {
    NSString *path = [url path];
    NSMutableArray *array = [self _recentDocumentPaths];

    [array removeObject: path];
    [array insertObject: path atIndex: 0];

    while ([array count] > [self maximumRecentDocumentCount])
        [array removeLastObject];

    [[NSUserDefaults standardUserDefaults] setObject: array
                                              forKey: @"NSRecentDocumentPaths"];
    [self _updateRecentDocumentsMenu];
}

- (void) noteNewRecentDocument: (NSDocument *) document {
    NSURL *url = [document fileURL];

    if (url != nil)
        [self noteNewRecentDocumentURL: url];
}

- (void) clearRecentDocuments: sender {
    NSArray *array = [NSArray array];

    [[NSUserDefaults standardUserDefaults] setObject: array
                                              forKey: @"NSRecentDocumentPaths"];
    [self _updateRecentDocumentsMenu];
}

- (void) newDocument: sender {
    [self openUntitledDocumentAndDisplay: YES error: NULL];
}

- (void) openDocument: sender {
    NSArray *files = [self fileNamesFromRunningOpenPanel];
    int i, count = [files count];

    for (i = 0; i < count; i++) {
        NSError *error = nil;
        NSURL *url = [NSURL fileURLWithPath: [files objectAtIndex: i]];

        [self openDocumentWithContentsOfURL: url display: YES error: &error];
    }
}

- (void) saveAllDocuments: sender {
    int i, count = [_documents count];

    while (--count >= 0) {
        NSDocument *document = [_documents objectAtIndex: count];

        if ([document isDocumentEdited])
            [document saveDocument: sender];
    }
}

static BOOL actionIsDocumentController(SEL selector) {
    if (sel_isEqual(selector, @selector(saveAllDocuments:)))
        return YES;
    if (sel_isEqual(selector, @selector(openDocument:)))
        return YES;
    if (sel_isEqual(selector, @selector(newDocument:)))
        return YES;
    if (sel_isEqual(selector, @selector(clearRecentDocuments:)))
        return YES;
    if (sel_isEqual(selector, @selector(_openRecentDocument:)))
        return YES;

    return NO;
}

- (BOOL) validateMenuItem: (NSMenuItem *) item {
    return (actionIsDocumentController([item action]) ||
            [self respondsToSelector: [item action]]);
}

- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    return (actionIsDocumentController([item action]) ||
            [self respondsToSelector: [item action]]);
}

- (BOOL) application: sender openFile: (NSString *) path {
    NSError *error = nil;
    NSURL *url = [NSURL fileURLWithPath: path];
    NSDocument *document = [self openDocumentWithContentsOfURL: url
                                                       display: YES
                                                         error: &error];

    return (document != nil) ? YES : NO;
}

- (BOOL) closeAllDocuments {
    [self closeAllDocumentsWithDelegate: nil
                    didCloseAllSelector: NULL
                            contextInfo: NULL];
    return [_documents count] == 0;
}

- (BOOL) reviewUnsavedDocumentsWithAlertTitle: (NSString *) title
                                  cancellable: (BOOL) cancellable
{
    (void) title;
    (void) cancellable;
    return [self closeAllDocuments];
}

@end
