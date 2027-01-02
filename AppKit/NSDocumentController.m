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

#import <objc/runtime.h>
#if __BLOCKS__
#import <dispatch/dispatch.h>
#endif

#import "NSDocumentTypeName.h"
#import <AppKit/NSAlert.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSDocument.h>
#import <AppKit/NSDocumentController.h>
#import <AppKit/NSLinkedOnOrAfter.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSOpenPanel.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSWindowController.h>
#import <AppKit/NSWorkspace.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>

// UTType, when the application has loaded UniformTypeIdentifiers.
@interface NSObject (NSDocumentControllerContentTypes)
+ (id) typeWithIdentifier: (NSString *) identifier;
+ (id) typeWithFilenameExtension: (NSString *) extension;
+ (NSArray *) typesWithTag: (NSString *) tag
                  tagClass: (NSString *) tagClass
          conformingToType: (id) supertype;
- (NSString *) identifier;
- (NSString *) preferredFilenameExtension;
@end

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

@interface NSDocumentController ()
- (NSArray *) _allOpenableTypes;
- (void) _reviewChangesWithDelegate: delegate didReviewAllSelector: (SEL) selector contextInfo: (void *) info;
- (void) _reviewNextDocument: (NSDictionary *) context;
- (void) _reportToDelegateOfContext: (NSDictionary *) context result: (BOOL) result;
@end

// What each document that said it may close looked like when it did, and the generation of the reviews still wanted.
static NSMapTable *reviewAnswers;
static NSUInteger reviewGeneration;

// Ends the undo group of the last event, which counts its changes, as the run loop does only in the default mode and so
// not while a NSTerminateLater reply is waited for. YES when actions are left in a group that the application holds
// open (with -setGroupsByEvent: NO the document's first group never ends): they are not in the change count.
static BOOL closeEventGroup(NSDocument *document) {
    if (![document hasUndoManager])
        return NO;

    NSUndoManager *undoManager = [document undoManager];

    if ([undoManager groupsByEvent] && [undoManager groupingLevel] == 1)
        [undoManager endUndoGrouping];
    return [undoManager groupingLevel] > 0 && [undoManager canUndo];
}

// Typing that is joined to an earlier undo action is not counted as a change.
static void breakCoalescingInView(NSView *view) {
    if ([view isKindOfClass: [NSTextView class]])
        [(NSTextView *) view breakUndoCoalescing];
    for (NSView *subview in [view subviews])
        breakCoalescingInView(subview);
}

static void breakCoalescing(NSDocument *document) {
    for (NSWindowController *controller in [document windowControllers]) {
        NSWindow *window = [controller isWindowLoaded] ? [controller window] : nil;
        NSView *content = [window contentView];

        breakCoalescingInView([content superview] != nil ? [content superview] : content);
        breakCoalescingInView((NSView *) [window fieldEditor: NO forObject: nil]);
    }
}

static id fileDate(NSDocument *document) {
    NSDate *date = [document fileModificationDate];

    return date != nil ? (id) date : (id) [NSNull null];
}

// NSNull without unsaved changes; a held group counts as one. The count alone repeats after a save; the file date then
// differs.
static id changeState(NSDocument *document) {
    BOOL held = closeEventGroup(document);

    if (![document isDocumentEdited] && !held)
        return [NSNull null];
    return [NSArray arrayWithObjects: [NSNumber numberWithBool: held],
                                      [document changeCountTokenForSaveOperation: NSSaveOperation],
                                      [document fileModificationDate], nil];
}

@interface _NSDocumentControllerSyncCallback : NSObject {
    BOOL _done;
    BOOL _result;
    BOOL _checksGeneration;
    NSUInteger _expectedGeneration;
}
- (void) setExpectedGeneration: (NSUInteger) generation;
- (void) documentController: (NSDocumentController *) controller
        didFinishWithResult: (BOOL) result
                contextInfo: (void *) info;
- (BOOL) waitForResult;
@end

@implementation _NSDocumentControllerSyncCallback

- (void) setExpectedGeneration: (NSUInteger) generation {
    _checksGeneration = YES;
    _expectedGeneration = generation;
}

- (void) documentController: (NSDocumentController *) controller
        didFinishWithResult: (BOOL) result
                contextInfo: (void *) info
{
    _result = result;
    _done = YES;
}

- (BOOL) waitForResult {
    while (!_done) {
        if (_checksGeneration && reviewGeneration != _expectedGeneration)
            return NO;
        NSAutoreleasePool *iterPool = [[NSAutoreleasePool alloc] init];
        BOOL ran = [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                                            beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        [iterPool drain];
        if (!ran)
            break;
    }
    return _result;
}

@end

@implementation NSDocumentController

static NSDocumentController *shared = nil;

+ sharedDocumentController {
    @synchronized([NSDocumentController class]) {
        if (shared == nil) {
            // NOTE: it is important that this is `self` and not `NSDocumentController` directly;
            //       Xcode subclasses NSDocumentController and invokes this class method on said subclass,
            //       expecting the shared controller to be allocated as that subclass instead of `NSDocumentController`.
            [[[self alloc] init] release]; // init makes it the shared controller
            [shared _updateRecentDocumentsMenu];
        }
    }

    return shared;
}

- init {
    // The first controller made becomes the shared one, however it was made
    // (an application can make its own subclass instance early, and releases
    // it), so the shared controller owns itself.
    if (shared == nil)
        shared = [self retain];

    _documents = [NSMutableArray new];
    id docTypes = [[[NSBundle mainBundle] infoDictionary]
            objectForKey: @"CFBundleDocumentTypes"];
    _fileTypes = [docTypes isKindOfClass: [NSArray class]]
                         ? [docTypes retain]
                         : nil;
    _autosavingDelay = 0;

    // A controller made before the main menu was set (by the main nib, say)
    // could not list the recent documents yet; list them once launched.
    [[NSNotificationCenter defaultCenter]
            addObserver: self
               selector: @selector(_applicationDidFinishLaunching:)
                   name: NSApplicationDidFinishLaunchingNotification
                 object: nil];
    return self;
}

- (void) _applicationDidFinishLaunching: (NSNotification *) note {
    [self _updateRecentDocumentsMenu];
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_documents release];
    [_fileTypes release];
    [super dealloc];
}

- initWithCoder: (NSCoder *) coder {
    NSUnimplementedMethod();
    return nil;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    NSUnimplementedMethod();
}

static NSString *MatchingUTICaseInsensitive(id contentTypes, NSString *uti);

static NSString *SafeDocumentTypeNameForInfo(NSDictionary *info) {
    id contentTypes = [info objectForKey: @"LSItemContentTypes"];
    if ([contentTypes isKindOfClass: [NSArray class]] && [contentTypes count] > 0) {
        for (id item in contentTypes) {
            if ([item isKindOfClass: [NSString class]] && [item length] > 0)
                return item;
        }
        return nil;
    }
    id name = [info objectForKey: @"CFBundleTypeName"];
    return [name isKindOfClass: [NSString class]] ? name : nil;
}

static BOOL SafeDocumentInfoHasTypeName(NSDictionary *info, NSString *type) {
    if ([type length] == 0)
        return NO;
    id contentTypes = [info objectForKey: @"LSItemContentTypes"];
    if ([contentTypes isKindOfClass: [NSArray class]] && [contentTypes count] > 0)
        return MatchingUTICaseInsensitive(contentTypes, type) != nil;
    id name = [info objectForKey: @"CFBundleTypeName"];
    return [name isKindOfClass: [NSString class]] && [name isEqual: type];
}

static NSString *MatchingUTICaseInsensitive(id contentTypes, NSString *uti) {
    if (![contentTypes isKindOfClass: [NSArray class]] || [uti length] == 0)
        return nil;
    for (id item in contentTypes) {
        if ([item isKindOfClass: [NSString class]] &&
            [item caseInsensitiveCompare: uti] == NSOrderedSame)
            return item;
    }
    return nil;
}

- (NSString *) defaultType {
    // The type new documents are made of is the first one the application can edit; an application
    // that declares none has no default.
    if (![_fileTypes isKindOfClass: [NSArray class]])
        return nil;
    for (id fileType in _fileTypes) {
        if (![fileType isKindOfClass: [NSDictionary class]])
            continue;
        // GUESS: an Editor entry that has neither a content type nor a name cannot be the default
        // (there is no type name to return), so the search goes on to the next Editor entry.
        NSString *name = SafeDocumentTypeNameForInfo(fileType);
        if (name != nil && [[fileType objectForKey: @"CFBundleTypeRole"] isEqual: @"Editor"])
            return name;
    }

    return nil;
}

- (NSArray *) documentClassNames {
    NSMutableSet *result = [NSMutableSet set];

    if ([_fileTypes isKindOfClass: [NSArray class]]) {
        for (id fileType in _fileTypes) {
            if (![fileType isKindOfClass: [NSDictionary class]])
                continue;
            // An entry that declares no document class has no name to list.
            id className = [fileType objectForKey: @"NSDocumentClass"];
            if ([className isKindOfClass: [NSString class]])
                [result addObject: className];
        }
    }

    return [result allObjects];
}

- (NSTimeInterval) autosavingDelay {
    return _autosavingDelay;
}

// The CFBundleDocumentTypes entry for a type name: one of its LSItemContentTypes, or its
// CFBundleTypeName when it declares none.
- (NSDictionary *) _infoForType: (NSString *) type {
    if (type == nil || ![_fileTypes isKindOfClass: [NSArray class]])
        return nil;
    for (id check in _fileTypes) {
        if ([check isKindOfClass: [NSDictionary class]] &&
            SafeDocumentInfoHasTypeName(check, type))
            return check;
    }
    return nil;
}

- (NSString *) displayNameForType: (NSString *) type {
    NSDictionary *info = [self _infoForType: type];
    id result = [info objectForKey: @"CFBundleTypeName"];

    return [result isKindOfClass: [NSString class]] ? result : type;
}

- (Class) documentClassForType: (NSString *) type {
    id result = [[self _infoForType: type] objectForKey: @"NSDocumentClass"];

    return [result isKindOfClass: [NSString class]]
                   ? NSClassFromString(result)
                   : nil;
}

// The type declarations of the main bundle that name file name extensions: pairs of the UTI and its extensions.
static NSArray *MainBundleUTIDeclarations(void) {
    NSMutableArray *result = [NSMutableArray array];
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    if (![info isKindOfClass: [NSDictionary class]])
        return result;
    for (NSString *key in [NSArray arrayWithObjects: @"UTExportedTypeDeclarations", @"UTImportedTypeDeclarations", nil]) {
        id decls = [info objectForKey: key];
        if (![decls isKindOfClass: [NSArray class]])
            continue;
        for (id decl in decls) {
            if (![decl isKindOfClass: [NSDictionary class]])
                continue;
            id uti = [decl objectForKey: @"UTTypeIdentifier"];
            id tags = [decl objectForKey: @"UTTypeTagSpecification"];
            if (![uti isKindOfClass: [NSString class]] || [uti length] == 0 ||
                ![tags isKindOfClass: [NSDictionary class]])
                continue;
            id rawExts = [tags objectForKey: @"public.filename-extension"];
            NSMutableArray *exts = [NSMutableArray array];
            if ([rawExts isKindOfClass: [NSString class]] && [rawExts length] > 0) {
                [exts addObject: rawExts];
            } else if ([rawExts isKindOfClass: [NSArray class]]) {
                for (id ext in rawExts) {
                    if ([ext isKindOfClass: [NSString class]] && [ext length] > 0)
                        [exts addObject: ext];
                }
            }
            if ([exts count] > 0)
                [result addObject: [NSArray arrayWithObjects: uti, exts, nil]];
        }
    }
    return result;
}

static NSArray *BundleDeclaredUTIsForExtension(NSString *extension) {
    if ([extension length] == 0)
        return nil;
    NSMutableArray *matches = [NSMutableArray array];
    for (NSArray *declaration in MainBundleUTIDeclarations()) {
        NSString *uti = [declaration objectAtIndex: 0];
        for (NSString *ext in [declaration objectAtIndex: 1]) {
            if ([ext caseInsensitiveCompare: extension] == NSOrderedSame) {
                if (![matches containsObject: uti])
                    [matches addObject: uti];
                break;
            }
        }
    }
    return [matches count] > 0 ? matches : nil;
}

static NSArray *BundleDeclaredExtensionsForUTI(NSString *identifier) {
    if ([identifier length] == 0)
        return nil;
    NSMutableArray *matches = [NSMutableArray array];
    for (NSArray *declaration in MainBundleUTIDeclarations()) {
        if ([[declaration objectAtIndex: 0] caseInsensitiveCompare: identifier] == NSOrderedSame) {
            for (NSString *ext in [declaration objectAtIndex: 1]) {
                if (![matches containsObject: ext])
                    [matches addObject: ext];
            }
        }
    }
    return [matches count] > 0 ? matches : nil;
}

- (NSArray *) fileExtensionsFromType: (NSString *) type {
    NSDictionary *info = [self _infoForType: type];
    id extensions = [info objectForKey: @"CFBundleTypeExtensions"];
    if ([extensions isKindOfClass: [NSArray class]] && [extensions count] > 0)
        return extensions;

    // Types named only by content type identifiers list no extensions; UTType knows them,
    // or the main bundle's type declarations do when LaunchServices has not indexed them.
    id identifiers = [info objectForKey: @"LSItemContentTypes"];
    if (![identifiers isKindOfClass: [NSArray class]] && type != nil)
        identifiers = [NSArray arrayWithObject: type];
    if (![identifiers isKindOfClass: [NSArray class]])
        return nil;
    Class contentType = NSClassFromString(@"UTType");
    NSMutableArray *result = [NSMutableArray array];
    for (id identifier in identifiers) {
        if (![identifier isKindOfClass: [NSString class]])
            continue;
        NSString *extension = [[contentType typeWithIdentifier: identifier]
                preferredFilenameExtension];
        if ([extension length] > 0) {
            if (![result containsObject: extension])
                [result addObject: extension];
        } else {
            for (NSString *declared in BundleDeclaredExtensionsForUTI(identifier)) {
                if (![result containsObject: declared])
                    [result addObject: declared];
            }
        }
    }
    return [result count] > 0 ? result : nil;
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

- (NSString *) _matchingDeclaredContentType: (NSString *) identifier {
    if (![_fileTypes isKindOfClass: [NSArray class]] || [identifier length] == 0)
        return nil;
    for (id fileType in _fileTypes) {
        if (![fileType isKindOfClass: [NSDictionary class]])
            continue;
        NSString *matched = MatchingUTICaseInsensitive(
                [fileType objectForKey: @"LSItemContentTypes"], identifier);
        if (matched != nil)
            return matched;
    }
    return nil;
}

- (NSString *) typeFromFileExtension: (NSString *) extension {
    extension = [extension lowercaseString];
    if (![_fileTypes isKindOfClass: [NSArray class]])
        return nil;
    for (id fileType in _fileTypes) {
        if (![fileType isKindOfClass: [NSDictionary class]])
            continue;
        id extensions = [fileType objectForKey: @"CFBundleTypeExtensions"];
        if (![extensions isKindOfClass: [NSArray class]])
            continue;
        for (id name in extensions) {
            if ([name isKindOfClass: [NSString class]] &&
                ([[name lowercaseString] isEqual: extension] ||
                 [name isEqual: @"*"]))
                return SafeDocumentTypeNameForInfo(fileType);
        }
    }

    // Modern bundles may declare only LSItemContentTypes. Keep explicit
    // extensions (including the legacy wildcard) ahead of registry lookup.
    if ([extension length] == 0)
        return nil;
    Class contentType = NSClassFromString(@"UTType");
    if ([contentType respondsToSelector: @selector(typesWithTag:tagClass:conformingToType:)]) {
        NSArray *utTypes = [contentType typesWithTag: extension
                                            tagClass: @"public.filename-extension"
                                    conformingToType: nil];
        for (id utType in utTypes) {
            NSString *matched = [self _matchingDeclaredContentType: [utType identifier]];
            if (matched != nil)
                return matched;
        }
    }
    if ([contentType respondsToSelector: @selector(typeWithFilenameExtension:)]) {
        NSString *identifier = [[contentType typeWithFilenameExtension: extension] identifier];
        NSString *matched = [self _matchingDeclaredContentType: identifier];
        if (matched != nil)
            return matched;
    }
    for (NSString *declared in BundleDeclaredUTIsForExtension(extension)) {
        NSString *matched = [self _matchingDeclaredContentType: declared];
        if (matched != nil)
            return matched;
    }
    return nil;
}

// Documents that autosave in place are autosaved this long after an edit (see -[NSDocument updateChangeCount:]).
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

- (id) documentForFileName: (NSString *) fileName {
    if (fileName == nil) return nil;
    return [self documentForURL: [NSURL fileURLWithPath: fileName]];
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
    for (NSDocument *document in _documents)
        if ([document isDocumentEdited])
            return YES;

    return NO;
}

- documentForWindow: (NSWindow *) window {
    return [[window windowController] document];
}

// A URL that is not a file URL has no contents to look at here: nil with an error. The error code is
// not observed (GUESS: NSFileReadUnknownError, the one this controller uses for a file that cannot be
// read); the only observed failure is a missing file, which NSFileReadNoSuchFileError describes.
static NSError *TypeLookupError(NSURL *url, NSInteger code) {
    return [NSError errorWithDomain: NSCocoaErrorDomain
                               code: code
                           userInfo: url != nil ? [NSDictionary dictionaryWithObject: url forKey: NSURLErrorKey] : nil];
}

- (NSString *) typeForContentsOfURL: (NSURL *) url error: (NSError **) error {
    if (![url isFileURL]) {
        if (error != NULL)
            *error = TypeLookupError(url, NSFileReadUnknownError);
        return nil;
    }

    // Observed on macOS 26.7.3 and 10.14.4 (black-box test): a file that exists always has a type,
    // whether or not the application declares it (a type identifier derived from the extension, or
    // public.data without one, public.folder for a directory), and only a missing file gives
    // nil, with NSCocoaErrorDomain code 260 (NSFileReadNoSuchFileError).
    // Test: appkit-document-controller-type-for-contents.m
    BOOL isDirectory = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath: [url path] isDirectory: &isDirectory]) {
        if (error != NULL)
            *error = TypeLookupError(url, NSFileReadNoSuchFileError);
        return nil;
    }

    NSString *extension = [[url path] pathExtension];

    NSString *UTI = nil;
    NSError *resourceError = nil;

    BOOL success = [url getResourceValue: &UTI
                                  forKey: NSURLTypeIdentifierKey
                                   error: &resourceError];
    if (!success && resourceError != nil) {
        if (error != NULL)
            *error = resourceError;
        return nil;
    }

    if (error != NULL)
        *error = nil;
    if (success && UTI != nil) {
        NSString *matched = [self _matchingDeclaredContentType: UTI];
        if (matched != nil)
            return matched;
    }
    BOOL isPackage = isDirectory &&
                     [[NSWorkspace sharedWorkspace] isFilePackageAtPath: [url path]];
    NSString *type = (!isDirectory || isPackage) ? [self typeFromFileExtension: extension] : nil;
    if (type == nil && (!isDirectory || isPackage))
        type = [BundleDeclaredUTIsForExtension(extension) firstObject];
    if (type == nil)
        type = UTI;
    if (type == nil)
        type = isDirectory ? @"public.folder" : @"public.data";
    return type;
}

- makeDocumentWithContentsOfFile: (NSString *) path ofType: (NSString *) type {
    id result;
    Class class = [self documentClassForType: type];

    result = [[[class alloc] initWithContentsOfFile: path
                                             ofType: type] autorelease];

    return result;
}

// The error shown to the user for a document that could not be opened although its class reported none.
// The same construction (Cocoa domain, NSFileReadUnknownError, the URL under NSURLErrorKey) is what
// siliconforest patch 0351 uses for the error of its type lookup. NSFileReadUnknownError (256) is what
// macOS 26.7.3 reports in the completion handler of -openDocumentWithContentsOfURL:display:completionHandler:
// when the class returned nil without an error (black-box observation).
static NSError *DocumentOpenFailureError(NSURL *url) {
    return [NSError errorWithDomain: NSCocoaErrorDomain
                               code: NSFileReadUnknownError
                           userInfo: url != nil ? [NSDictionary dictionaryWithObject: url forKey: NSURLErrorKey] : nil];
}

// A type with no document class gives nil with the generic error, unlike a class that returns nil without one
// (see -makeDocumentWithContentsOfURL:ofType:error:). The documentation says an error is returned whenever the
// document cannot be made, and a missing class is the same case for documentClassForType: whether the type has no
// NSDocumentClass entry or names a class that does not exist; only the latter was observed.
// QUIRK: observed on macOS 26.7.3 and Mac OS X 10.14.4 (docclass.m, identical, tier 2) and on 26.1 (arm64), probe 669.make: "NoClass makeDocumentWithContentsOfURL:ofType:error:
// -> doc=nil ; error=NSCocoaErrorDomain/256 ... ; calls=[(none)]" and the same for
// makeDocumentForURL:withContentsOfURL:ofType:error:, for a type whose NSDocumentClass names a class that does
// not exist (documentClassForType: is nil there). The documentation does not give the domain or code. Only the
// domain and the code were observed, not the userInfo.
// Test: tests/appkit-document-controller-make-document-errors.m
static BOOL ReportMissingDocumentClass(Class class, NSURL *url, NSError **error) {
    if (class != Nil)
        return NO;
    if (error != NULL)
        *error = DocumentOpenFailureError(url);
    return YES;
}

- makeDocumentWithContentsOfURL: (NSURL *) url
                         ofType: (NSString *) type
                          error: (NSError **) error
{
    Class class = [self documentClassForType: type];

    if (ReportMissingDocumentClass(class, url, error))
        return nil;
    NSError *initError = nil;
    id result = [[[class alloc] initWithContentsOfURL: url
                                               ofType: type
                                                error: &initError] autorelease];

    // The error is what the initialiser reported. When it returns nil without one, the error stays nil:
    // observed on macOS 26.7.3 and 10.14.4 (black-box test, class reading nil with no error) and pinned by
    // appkit-document-controller-make-document-errors.m.
    if (result == nil && error != NULL)
        *error = initError;
    return result;
}

- makeDocumentForURL: (NSURL *) url
        withContentsOfURL: (NSURL *) contentsURL
                   ofType: (NSString *) type
                    error: (NSError **) error
{
    id result = nil;
    Class class = [self documentClassForType: type];

    if (ReportMissingDocumentClass(class, contentsURL, error))
        return nil;
    result = [[[class alloc] initForURL: url
                      withContentsOfURL: contentsURL
                                 ofType: type
                                  error: error] autorelease];

    return result;
}

// A type with no document class gives nil with NSCocoaErrorDomain NSFileReadUnknownError (256, empty userInfo),
// also for a nil, empty or unknown type, and an error already in the caller's variable is replaced. Observed by
// black-box test on macOS 26.7.3 and 10.14.4 (identical); pinned by appkit-document-controller-make-untitled-error.m.
static NSError *UntitledDocumentError(void) {
    return [NSError errorWithDomain: NSCocoaErrorDomain code: NSFileReadUnknownError userInfo: nil];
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
        [self presentError: error != nil ? error : UntitledDocumentError()];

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
        // A type with no document class has no initialiser to report anything.
        if (error == nil)
            error = UntitledDocumentError();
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

    if ([self shouldCreateUI]) {
        [result makeWindowControllers];
        if (display)
            [result showWindows];
    }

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

    if ([self shouldCreateUI]) {
        [result makeWindowControllers];
        if (display)
            [result showWindows];
    }

    return result;
}

- openDocumentWithContentsOfFile: (NSString *) path display: (BOOL) display {
    NSString *extension = [path pathExtension];
    NSString *type = [self typeFromFileExtension: extension];
    NSDocument *result = [self makeDocumentWithContentsOfFile: path
                                                       ofType: type];

    if (result != nil)
        [self addDocument: result];

    if ([self shouldCreateUI]) {
        [result makeWindowControllers];
        if (display)
            [result showWindows];
    }

    [self noteNewRecentDocument: result];

    return result;
}

// The open every entry point shares: the document already open for the URL, else one made from the contents, then shown.
- (NSDocument *) _openDocumentWithContentsOfURL: (NSURL *) url
                                        display: (BOOL) display
                                          error: (NSError **) error
{
    NSDocument *result = [self documentForURL: url];

    if (result == nil) {
        NSError *type_error = nil;
        NSString *type = [self typeForContentsOfURL: url
                                              error: &type_error];

        if (type_error) {
            if (error) {
                *error = type_error;
            }
            return result;
        }

        result = [self makeDocumentWithContentsOfURL: url
                                              ofType: type
                                               error: error];
        if (result != nil) {
            [self addDocument: result];
            if ([self shouldCreateUI])
                [result makeWindowControllers];
            [self noteNewRecentDocument: result];
        }
    }
    if (display && [self shouldCreateUI])
        [result showWindows];

    return result;
}

// Kept for callers of the deprecated method. -openDocumentWithContentsOfFile:display: is the Mac OS 10.3 hook and wins when a
// subclass overrides it.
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
    return [self _openDocumentWithContentsOfURL: url display: display error: error];
}

#if __BLOCKS__
static BOOL DocumentControllerOverrides(NSDocumentController *controller, SEL selector) {
    return [controller methodForSelector: selector] !=
           [NSDocumentController instanceMethodForSelector: selector];
}

// https://developer.apple.com/documentation/appkit/nsdocumentcontroller/opendocument(withcontentsof:display:completionhandler:)
// For 10.6 compatibility, delegates to -openDocumentWithContentsOfURL:display:error: only when a subclass
// overrides that method or -openDocumentWithContentsOfFile:display: without overriding this method, and only
// for programs linked against an SDK older than 10.7 (GUESS from the 10.6 wording in Apple's documentation).
// Test: tests/appkit-document-controller-async-open-skips-sync-variant.m, both sides.
- (void) openDocumentWithContentsOfURL: (NSURL *) url
                               display: (BOOL) display
                     completionHandler: (void (^)(NSDocument *document, BOOL documentWasAlreadyOpen, NSError *error)) completionHandler
{
    BOOL wasAlreadyOpen = url != nil && [self documentForURL: url] != nil;
    BOOL legacyOverridden = !NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_10_7) && (
            DocumentControllerOverrides(self, @selector(openDocumentWithContentsOfURL:display:error:)) ||
            DocumentControllerOverrides(self, @selector(openDocumentWithContentsOfFile:display:)));
    BOOL thisOverridden = DocumentControllerOverrides(self, _cmd);
    NSError *error = nil;
    NSDocument *document;

    if (legacyOverridden && !thisOverridden)
        document = [self openDocumentWithContentsOfURL: url display: display error: &error];
    else
        document = [self _openDocumentWithContentsOfURL: url display: display error: &error];
    if (document == nil && error == nil)
        error = DocumentOpenFailureError(url);
    if (completionHandler)
        completionHandler(document, document != nil && wasAlreadyOpen,
                          document != nil ? nil : error);
}

// Opens through the public completion-handler method, so that a subclass's own override of it (or, for a legacy subclass, of
// the synchronous method) is what runs. The default implementation calls the handler before it returns, which gives the
// result synchronously.
// Design choice of this private helper, not an observed behaviour of an Apple API: NSDocumentController has no public
// -application:openFile: (it is not even answered by the macOS class), so no contract says what a caller gets while an
// open is still in flight. The helper returns YES then, so that -application:openFile: does not report a failure for a
// file that is still being opened; the failure block runs when the handler reports one.
// Test: tests/appkit-document-controller-open-without-sync-method.m (async case).
- (BOOL) _openDocumentAtURL: (NSURL *) url
                    display: (BOOL) display
                    failure: (void (^)(NSError *error)) failure
{
    __block BOOL finished = NO;
    __block BOOL opened = NO;

    [self openDocumentWithContentsOfURL: url
                                display: display
                      completionHandler: ^(NSDocument *document, BOOL wasAlreadyOpen, NSError *error) {
                        finished = YES;
                        opened = document != nil;
                        if (document == nil && failure != nil)
                            failure(error);
                      }];
    return finished ? opened : YES;
}
#endif /* __BLOCKS__ */

- (NSDocument *) _reopenDocumentForURL: (NSURL *) url
                     withContentsOfURL: (NSURL *) contentsURL
                               display: (BOOL) display
                        wasAlreadyOpen: (BOOL *) outAlreadyOpen
                                 error: (NSError **) outError
{
    NSDocument *document = url != nil ? [self documentForURL: url] : nil;
    BOOL alreadyOpen = document != nil;
    NSError *error = nil;

    if (document == nil && contentsURL != nil && ![contentsURL isFileURL]) {
        error = [NSError errorWithDomain: NSCocoaErrorDomain
                                    code: NSFileReadUnsupportedSchemeError
                                userInfo: [NSDictionary dictionaryWithObject: contentsURL
                                                                      forKey: NSURLErrorKey]];
    } else if (document == nil && contentsURL != nil) {
        NSString *type = [self typeForContentsOfURL: contentsURL error: &error];
        if (type != nil) {
            error = nil;
            document = [self makeDocumentForURL: url
                              withContentsOfURL: contentsURL
                                         ofType: type
                                          error: &error];
        }
        if (document != nil) {
            // Its contents are in no file of its own.
            if (url == nil && ![document isDocumentEdited])
                [document updateChangeCount: NSChangeDone];
            [self addDocument: document];
            if ([self shouldCreateUI])
                [document makeWindowControllers];
        }
    }
    if (display && [self shouldCreateUI])
        [document showWindows];
    if (outAlreadyOpen != NULL)
        *outAlreadyOpen = alreadyOpen;
    if (outError != NULL)
        *outError = document != nil ? nil : (error != nil ? error : DocumentOpenFailureError(contentsURL));
    return document;
}

- (BOOL) reopenDocumentForURL: (NSURL *) url
            withContentsOfURL: (NSURL *) contentsURL
                        error: (NSError **) error
{
    BOOL alreadyOpen = NO;
    NSDocument *document = [self _reopenDocumentForURL: url
                                     withContentsOfURL: contentsURL
                                               display: YES
                                        wasAlreadyOpen: &alreadyOpen
                                                 error: error];
    return document != nil;
}

- (void) _closeDocumentsStartingWith: (NSDocument *) document
                         shouldClose: (BOOL) shouldClose
                     closeAllContext: (NSDictionary *) context
{
    // This is a recursive callback method. Start it by passing in a document of
    // nil.
    void (*delegateMethod)(id, SEL, id, BOOL, void *);

    if (shouldClose) {
        if (document != nil) {
            [document retain];
            [document close];
            BOOL stillOpen = [_documents indexOfObjectIdenticalTo: document] != NSNotFound;
            [document release];
            if (stillOpen) {
                [self _reportToDelegateOfContext: context result: NO];
                return;
            }
        }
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
    [self _reportToDelegateOfContext: context result: [_documents count] == 0];
}

// Calls the delegate that closeAllDocuments or the review was given, and releases the context.
- (void) _reportToDelegateOfContext: (NSDictionary *) context result: (BOOL) result {
    id delegate = [context objectForKey: @"delegate"];
    SEL selector = NSSelectorFromString([context objectForKey: @"selector"]);
    void *info = [[context objectForKey: @"contextInfo"] pointerValue];
    [context autorelease];
    if ([delegate respondsToSelector: selector]) {
        void (*delegateMethod)(id, SEL, id, BOOL, void *);
        delegateMethod =
                (void (*)(id, SEL, id, BOOL,
                          void *)) [delegate methodForSelector: selector];
        delegateMethod(delegate, selector, self, result, info);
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

- (void) reviewUnsavedDocumentsWithAlertTitle: (NSString *) title
                                  cancellable: (BOOL) cancellable
                                     delegate: delegate
                         didReviewAllSelector: (SEL) selector
                                  contextInfo: (void *) info
{
    // Assumption: no review-or-discard alert comes first; each document asks for itself, so nothing is dropped
    // without its own answer, and `cancellable` changes nothing.
    [self _forgetAnswers];
    [self _reviewChangesWithDelegate: delegate didReviewAllSelector: selector contextInfo: info];
}

- (void) _forgetAnswers {
    if (reviewAnswers == nil) {
        reviewAnswers = [[NSMapTable alloc]
                initWithKeyOptions: NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
                      valueOptions: NSPointerFunctionsStrongMemory
                          capacity: 0];
        // Undoing lowers the change count, which can then repeat with other contents.
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(_forgetAnswerAfterUndo:)
                                                     name: NSUndoManagerDidUndoChangeNotification
                                                   object: nil];
    }
    [reviewAnswers removeAllObjects];
}

- (void) _forgetAnswerAfterUndo: (NSNotification *) note {
    for (NSDocument *document in _documents) {
        if ([document hasUndoManager] && [document undoManager] == [note object])
            [reviewAnswers removeObjectForKey: document];
    }
}

// The reviews under way are given up: their documents' late answers do nothing.
- (void) _abandonReviews {
    reviewGeneration++;
}

// A document that has not been asked, or has unsaved changes it was not asked about.
- (NSDocument *) _unansweredDocument {
    for (NSDocument *document in [_documents reverseObjectEnumerator]) {
        id state = changeState(document);
        id answered = [reviewAnswers objectForKey: document];

        if (answered == nil || (state != [NSNull null] && ![answered isEqual: state]))
            return document;
    }
    return nil;
}

- (BOOL) _hasUnansweredChanges {
    return [self _unansweredDocument] != nil;
}

- (void) _reviewChangesWithDelegate: delegate didReviewAllSelector: (SEL) selector contextInfo: (void *) info {
    NSMutableDictionary *context = [[NSMutableDictionary alloc]
            initWithObjectsAndKeys: [NSCountedSet set], @"asked",
                                    [NSNumber numberWithUnsignedInteger: reviewGeneration], @"generation",
                                    [NSValue valueWithPointer: info], @"contextInfo",
                                    NSStringFromSelector(selector), @"selector",
                                    delegate, @"delegate", nil];
    [self _reviewNextDocument: context];
}

// Asks the documents one at a time whether they may close, and closes none: a later Cancel keeps every window.
- (void) _reviewNextDocument: (NSDictionary *) context {
    NSDocument *document = [self _unansweredDocument];

    if (document == nil) {
        [self _reportToDelegateOfContext: context result: YES];
        return;
    }

    // Sheets are not queued: the question would drop the one that is up, and what it was about to do.
    if ([document isDocumentEdited]) {
        for (NSWindowController *controller in [document windowControllers]) {
            NSWindow *window = [controller isWindowLoaded] ? [controller window] : nil;

            if (([window isVisible] || [window isMiniaturized]) && [window attachedSheet] != nil) {
                [window makeKeyAndOrderFront: nil];
                NSBeep();
                [self _reportToDelegateOfContext: context result: NO];
                return;
            }
        }
    }

    // Asking cannot settle a document whose state never compares equal: stop quitting instead.
    NSCountedSet *asked = [context objectForKey: @"asked"];

    [asked addObject: document];
    if ([asked countForObject: document] > 3) {
        [self _reportToDelegateOfContext: context result: NO];
        return;
    }
    breakCoalescing(document);
    [(NSMutableDictionary *) context setObject: fileDate(document) forKey: @"date"];

    [document canCloseDocumentWithDelegate: self
                       shouldCloseSelector: @selector(_reviewedDocument:shouldClose:context:)
                               contextInfo: context];
}

- (void) _reviewedDocument: (NSDocument *) document shouldClose: (BOOL) shouldClose context: (void *) info {
    NSDictionary *context = info;

    if ([[context objectForKey: @"generation"] unsignedIntegerValue] != reviewGeneration) {
        [context autorelease];
        return;
    }
    if (!shouldClose) {
        [self _reportToDelegateOfContext: context result: NO];
        return;
    }
    // Counts the last event's changes before they are looked at.
    closeEventGroup(document);
    // Still changed after a save (the count is not zero): the changes made during it have no answer yet.
    BOOL saved = ![fileDate(document) isEqual: [context objectForKey: @"date"]];

    if (!saved || ![document isDocumentEdited] ||
        [[document changeCountTokenForSaveOperation: NSSaveOperation] isEqual: [NSNumber numberWithInt: 0]])
        [reviewAnswers setObject: changeState(document) forKey: document];
    breakCoalescing(document);
    [self _reviewNextDocument: context];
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

- (NSOpenPanel *) _runOpenPanel {
    NSOpenPanel *openPanel = [NSOpenPanel openPanel];

    [openPanel setAllowsMultipleSelection: YES];

    if ([self runModalOpenPanel: openPanel
                       forTypes: [self _allOpenableTypes]]) {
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

// The types an open panel offers: the content type identifiers and extensions of every document
// type, or nil (all files) when a type accepts any extension.
- (NSArray *) _allOpenableTypes {
    if (![_fileTypes isKindOfClass: [NSArray class]])
        return nil;
    NSMutableArray *types = [NSMutableArray array];

    for (id fileType in _fileTypes) {
        if (![fileType isKindOfClass: [NSDictionary class]])
            continue;
        for (NSString *key in [NSArray arrayWithObjects: @"LSItemContentTypes", @"CFBundleTypeExtensions", nil]) {
            id list = [fileType objectForKey: key];
            if (![list isKindOfClass: [NSArray class]])
                continue;
            for (id type in list) {
                if (![type isKindOfClass: [NSString class]])
                    continue;
                if ([type isEqual: @"*"])
                    return nil;
                if (![types containsObject: type])
                    [types addObject: type];
            }
        }
    }

    // An application that declares no types offers every file.
    return [types count] > 0 ? types : nil;
}

#if __BLOCKS__
- (void) beginOpenPanel: (NSOpenPanel *) openPanel
               forTypes: (NSArray *) types
      completionHandler: (void (^)(NSInteger result)) completionHandler
{
    NSString *directory = [self currentDirectory];
    if (directory != nil)
        [openPanel setDirectoryURL: [NSURL fileURLWithPath: directory isDirectory: YES]];
    if (types != nil)
        [openPanel setAllowedFileTypes: types];

    [openPanel beginWithCompletionHandler: ^(NSModalResponse result) {
      if (result == NSModalResponseOK)
          [[NSUserDefaults standardUserDefaults] setObject: [[openPanel directoryURL] path]
                                                    forKey: @"NSNavLastRootDirectory"];
      if (completionHandler != nil)
          completionHandler(result);
    }];
}

- (void) beginOpenPanelWithCompletionHandler: (void (^)(NSArray<NSURL *> *urls)) completionHandler {
    NSOpenPanel *openPanel = [NSOpenPanel openPanel];
    [openPanel setAllowsMultipleSelection: YES];
    NSArray *types = [self _allOpenableTypes];

    IMP begin = [NSDocumentController instanceMethodForSelector: @selector(beginOpenPanel:forTypes:completionHandler:)];
    IMP modal = [NSDocumentController instanceMethodForSelector: @selector(runModalOpenPanel:forTypes:)];
    BOOL beginOverridden = [self methodForSelector: @selector(beginOpenPanel:forTypes:completionHandler:)] != begin;
    BOOL modalOverridden = [self methodForSelector: @selector(runModalOpenPanel:forTypes:)] != modal;

    // Documented compatibility rule: a subclass that overrides only the application-modal
    // method has that method used.
    if (modalOverridden && !beginOverridden) {
        NSInteger result = [self runModalOpenPanel: openPanel forTypes: types];
        if (completionHandler != nil)
            completionHandler(result == NSModalResponseOK ? [openPanel URLs] : nil);
        return;
    }

    [self beginOpenPanel: openPanel
                forTypes: types
       completionHandler: ^(NSInteger result) {
         if (completionHandler != nil)
             completionHandler(result == NSModalResponseOK ? [openPanel URLs] : nil);
       }];
}
#endif /* __BLOCKS__ */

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

// Tells the user why a document could not be opened. GUESS: the documentation says nothing about who
// presents a failure to open (the legacy initialiser used to show an alert itself). An error that says
// the user cancelled is not presented; that is this method's own rule (Darling's -presentError: does
// not skip such errors).
- (void) _presentOpenError: (NSError *) error forURL: (NSURL *) url {
    // A failure that reported no error is still told to the user, with the generic error.
    if (error == nil)
        error = DocumentOpenFailureError(url);
    if ([[error domain] isEqual: NSCocoaErrorDomain] && [error code] == NSUserCancelledError)
        return;
    [self presentError: error];
}

- (void) _openRecentDocument: sender {
    NSArray *paths = [self _recentDocumentPaths];
    NSMenuItem *item = sender;
    int tag = [item tag];

    if (tag >= 0 && tag < [paths count]) {
        NSURL *url = [NSURL fileURLWithPath: [paths objectAtIndex: tag]];

#if __BLOCKS__
        [self _openDocumentAtURL: url
                         display: YES
                         failure: ^(NSError *error) {
                           NSObject<NSApplicationDelegate> *appDelegate = [NSApp delegate];
                           if ([appDelegate respondsToSelector: @selector(application:
                                                                            openFiles:)]) {
                               [appDelegate
                                       application: NSApp
                                         openFiles: [NSArray arrayWithObject: [url path]]];
                           } else if ([appDelegate respondsToSelector: @selector
                                                   (application:openFile:)]) {
                               [appDelegate application: NSApp openFile: [url path]];
                           } else {
                               [self _presentOpenError: error forURL: url];
                           }
                         }];
#else
        NSError *error = nil;
        if ([self openDocumentWithContentsOfURL: url display: YES error: &error] == nil) {
            NSObject<NSApplicationDelegate> *appDelegate = [NSApp delegate];
            if ([appDelegate respondsToSelector: @selector(application:openFiles:)]) {
                [appDelegate application: NSApp openFiles: [NSArray arrayWithObject: [url path]]];
            } else if ([appDelegate respondsToSelector: @selector(application:openFile:)]) {
                [appDelegate application: NSApp openFile: [url path]];
            } else {
                [self _presentOpenError: error forURL: url];
            }
        }
#endif /* __BLOCKS__ */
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
    NSMenu *mainMenu = [NSApp mainMenu];
    if (mainMenu == nil)
        return;
    NSMenu *menu = [mainMenu _menuWithName: @"_NSRecentDocumentsMenu"];
    if (menu == nil)
        return;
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
                keyEquivalent: @""] autorelease];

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

- (NSArray *) _recentDocumentURLsForKey: (NSString *) key {
    if (key == nil) key = @"NSRecentDocumentPaths";

    NSArray *paths = [[NSUserDefaults standardUserDefaults] arrayForKey: key];
    if (paths == nil)
        paths = [self _recentDocumentPaths];

    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [paths count]];
    for (id item in paths) {
        if ([item isKindOfClass: [NSURL class]])
            [result addObject: item];
        else if ([item isKindOfClass: [NSString class]])
            [result addObject: [NSURL fileURLWithPath: item]];
    }
    return result;
}

#if __BLOCKS__
// QUIRK: private AppKit SPI that takes a defaults key and an updater block. It returns an object (type encoding
// @32@0:8@16@?24), and that object is an empty array, returned immediately. The updater is not called before the
// method returns: it runs later, on the main thread, with an array. Not documented. Evidence: black-box observation
// on macOS 26.1 (tier 2), for the keys NSRecentDocuments, NSRecentDocumentPaths and an unset key: the return value was
// an empty NSArray, the block had not run when the call returned, and it ran once on the main thread within 3 s of run
// loop time, with an empty array in that probe (also when recentDocumentURLs held 2 URLs; the contents of the
// NSRecent* defaults keys were not recorded). For a custom key holding 2 path strings the block did not run at all in
// that probe. Here the array holds the resolved recent document URLs and the block always runs: that is our choice
// (the observation only shows empty arrays), not an observed behavior.
// Test: tests/appkit-keybinding-alert-doc.m
- (NSArray *) _resolveRecentDocumentsForKey: (NSString *) key
                        asynchronousUpdater: (void (^)(NSArray *)) updater
{
    if (updater == nil)
        return [NSArray array];
    NSArray *urls = [self _recentDocumentURLsForKey: key];
    void (^block)(NSArray *) = [updater copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        block(urls);
        [block release];
    });
    return [NSArray array];
}
#endif /* __BLOCKS__ */

- (unsigned) maximumRecentDocumentCount {
    NSString *value = [[NSUserDefaults standardUserDefaults]
            stringForKey: @"NSRecentDocumentMaximum"];

    if (value != nil)
        return [value intValue];

    // QUIRK: the "Recent items" setting of System Preferences is the MaxAmount of the Documents
    // dictionary of the com.apple.recentitems preferences domain (0 keeps none).
    // Evidence: the domain and the MaxAmount key are reported by several independent public scripts for the
    // Applications list (`defaults write com.apple.recentitems Applications -dict MaxAmount 0`, with 0, 5, 10,
    // 15, 20, 30 and 50 as the values the pane offers; tier 4:
    // https://gist.github.com/kipyegonmark/5e9fc40b1b76712b6521, https://gist.github.com/midore/9271077).
    // That the Documents list is kept the same way is an inference from that sibling list and from the pane
    // having one popup for applications, documents and servers (tier 5, no public source names the Documents
    // key); it needs maintainer approval. The pane offers the count in System Preferences > General.
    // Test: tests/appkit-recent-documents-limit.m (test_quirk_recentitems_max_amount)
    CFPreferencesAppSynchronize(CFSTR("com.apple.recentitems"));
    CFPropertyListRef documents = CFPreferencesCopyAppValue(CFSTR("Documents"), CFSTR("com.apple.recentitems"));
    unsigned count = 10;
    if (documents != NULL) {
        if (CFGetTypeID(documents) == CFDictionaryGetTypeID()) {
            CFTypeRef amount = CFDictionaryGetValue((CFDictionaryRef) documents, CFSTR("MaxAmount"));
            int number;
            if (amount != NULL && CFGetTypeID(amount) == CFNumberGetTypeID() && CFNumberGetValue(amount, kCFNumberIntType, &number) && number >= 0)
                count = number;
        }
        CFRelease(documents);
    }
    return count;
}

- (void) _noteNewRecentDocumentURL: (NSURL *) url forKey: (NSString *) key {
    if (url == nil) return;
    if (key == nil) key = @"NSRecentDocumentPaths";
    NSString *path = [url path];
    if (path == nil) return;

    NSArray *existing = [[NSUserDefaults standardUserDefaults] arrayForKey: key];
    NSMutableArray *array = existing ? [[existing mutableCopy] autorelease] : [NSMutableArray array];

    [array removeObject: path];
    [array insertObject: path atIndex: 0];

    while ([array count] > [self maximumRecentDocumentCount])
        [array removeLastObject];

    [[NSUserDefaults standardUserDefaults] setObject: array forKey: key];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self _updateRecentDocumentsMenu];
}

- (void) noteNewRecentDocumentURL: (NSURL *) url {
    [self _noteNewRecentDocumentURL: url forKey: @"NSRecentDocumentPaths"];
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
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self _updateRecentDocumentsMenu];
}

- (void) newDocument: sender {
    [self openUntitledDocumentAndDisplay: YES error: NULL];
}

- (void) openDocument: sender {
    IMP legacy = [self methodForSelector: @selector(fileNamesFromRunningOpenPanel)];
    if (legacy != [NSDocumentController instanceMethodForSelector: @selector(fileNamesFromRunningOpenPanel)]) {
        // Documented compatibility rule: an override of the Mac OS 10.3 method is used instead.
        NSArray *files = [self fileNamesFromRunningOpenPanel];
        for (NSString *file in files) {
            NSURL *url = [NSURL fileURLWithPath: file];

#if __BLOCKS__
            [self _openDocumentAtURL: url
                             display: YES
                             failure: ^(NSError *error) {
                               [self _presentOpenError: error forURL: url];
                             }];
#else
            NSError *error = nil;
            if ([self openDocumentWithContentsOfURL: url display: YES error: &error] == nil)
                [self _presentOpenError: error forURL: url];
#endif /* __BLOCKS__ */
        }
        return;
    }

#if __BLOCKS__
    [self beginOpenPanelWithCompletionHandler: ^(NSArray<NSURL *> *urls) {
      for (NSURL *url in urls) {
          [self _openDocumentAtURL: url
                           display: YES
                           failure: ^(NSError *error) {
                             [self _presentOpenError: error forURL: url];
                           }];
      }
    }];
#else
    // the modal panel of Mac OS X 10.4
    [self _openDocumentsWithContentsOfURLs: [self URLsFromRunningOpenPanel]];
#endif /* __BLOCKS__ */
}

- (void) _openDocumentsWithContentsOfURLs: (NSArray *) urls {
    for (NSURL *url in urls) {
        NSError *error = nil;

        if ([self openDocumentWithContentsOfURL: url display: YES error: &error] == nil)
            [self _presentOpenError: error forURL: url];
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
    NSURL *url = [NSURL fileURLWithPath: path];

#if __BLOCKS__
    return [self _openDocumentAtURL: url
                            display: YES
                            failure: ^(NSError *error) {
                              [self _presentOpenError: error forURL: url];
                            }];
#else
    NSError *error = nil;
    if ([self openDocumentWithContentsOfURL: url display: YES error: &error] == nil) {
        [self _presentOpenError: error forURL: url];
        return NO;
    }
    return YES;
#endif /* __BLOCKS__ */
}

- (BOOL) closeAllDocuments {
    _NSDocumentControllerSyncCallback *callback =
            [[_NSDocumentControllerSyncCallback alloc] init];
    [self closeAllDocumentsWithDelegate: callback
                    didCloseAllSelector: @selector(documentController:didFinishWithResult:contextInfo:)
                            contextInfo: NULL];
    BOOL result = [callback waitForResult];
    [callback release];
    return result;
}

- (BOOL) reviewUnsavedDocumentsWithAlertTitle: (NSString *) title
                                  cancellable: (BOOL) cancellable
{
    _NSDocumentControllerSyncCallback *callback =
            [[_NSDocumentControllerSyncCallback alloc] init];
    [callback setExpectedGeneration: reviewGeneration];
    [self reviewUnsavedDocumentsWithAlertTitle: title
                                   cancellable: cancellable
                                      delegate: callback
                          didReviewAllSelector: @selector(documentController:didFinishWithResult:contextInfo:)
                                   contextInfo: NULL];
    BOOL result = [callback waitForResult];
    [callback release];
    return result;
}

// Private AppKit class method that Print Center calls. Apple documents nothing
// about it. The public side of "modern documents" is the 10.7 document model
// (autosaving in place, Versions), which an app opts into per NSDocument
// subclass, not through the controller. The controller has no mode of its own
// to switch here, so the call is accepted and changes nothing: no document is
// saved, moved or autosaved by it.
+ (void) _setUsingModernDocuments: (BOOL) flag {
}

// Private AppKit instance method called by macOS apps (for example Preview)
// to locate the user's Autosave Information directory.
- (NSURL *) _autosaveDirectoryURLCreateIfNecessary: (BOOL) createIfNecessary {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *url = [fm URLForDirectory: NSAutosavedInformationDirectory
                            inDomain: NSUserDomainMask
                   appropriateForURL: nil
                              create: createIfNecessary
                               error: NULL];
    NSString *path = [url path];
    if (path == nil || [path length] == 0) {
        return nil;
    }
    if (createIfNecessary) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath: path isDirectory: &isDir] || !isDir) {
            return nil;
        }
    }
    return [NSURL fileURLWithPath: path isDirectory: YES];
}

+ (BOOL) shouldCreateUI {
    return [[self sharedDocumentController] shouldCreateUI];
}

- (BOOL) shouldCreateUI {
    NSNumber *setting = objc_getAssociatedObject(self, @selector(shouldCreateUI));
    return setting != nil ? [setting boolValue] : YES;
}

- (void) setShouldCreateUI: (BOOL) flag {
    objc_setAssociatedObject(self, @selector(shouldCreateUI), [NSNumber numberWithBool: flag],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (NSDocument *) makeDocumentWithContentsOfURL: (NSURL *) url ofType: (NSString *) type {
    return [self makeDocumentWithContentsOfURL: url ofType: type error: NULL];
}

- (NSDocument *) openDocumentWithContentsOfURL: (NSURL *) url display: (BOOL) display {
    return [self openDocumentWithContentsOfURL: url display: display error: NULL];
}

- (BOOL) allowsAutomaticShareMenu {
    return NO;
}

- (NSMenuItem *) standardShareMenuItem {
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"Share" action: NULL
                                         keyEquivalent: @""] autorelease];
    [item setEnabled: NO];
    return item;
}

#if __BLOCKS__
- (void) reopenDocumentForURL: (NSURL *) url
            withContentsOfURL: (NSURL *) contentsURL
                      display: (BOOL) display
            completionHandler: (void (^)(NSDocument *, BOOL, NSError *)) handler {
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL alreadyOpen = NO;
        NSError *error = nil;
        NSDocument *document = [self _reopenDocumentForURL: url
                                         withContentsOfURL: contentsURL
                                                   display: display
                                            wasAlreadyOpen: &alreadyOpen
                                                     error: &error];
        if (handler != nil)
            handler(document, alreadyOpen, error);
    });
}
#endif

@end

@implementation NSDocumentController (NSDocumentDuplication)

- (id) duplicateDocumentWithContentsOfURL: (NSURL *) url
                                  copying: (BOOL) duplicateByCopying
                              displayName: (NSString *) displayNameOrNil
                                    error: (NSError **) error
{
    NSString *type = [self typeForContentsOfURL: url error: error];
    NSDocument *document = nil;
    if (type != nil)
        document = [self makeDocumentForURL: nil
                          withContentsOfURL: url
                                     ofType: type
                                      error: error];
    if (document == nil) {
        if (error != NULL && *error == nil)
            *error = [NSError errorWithDomain: NSCocoaErrorDomain
                                         code: NSFileReadUnknownError
                                     userInfo: nil];
        return nil;
    }
    if (displayNameOrNil != nil)
        [document setDisplayName: [self _copyNameForDisplayName: displayNameOrNil]];
    // A duplicate is an unsaved document that already has changes to save.
    [document setDraft: YES];
    [document updateChangeCount: NSChangeDone];
    [self addDocument: document];
    [document makeWindowControllers];
    [document showWindows];
    return document;
}

// "name copy", or "name copy 2", "name copy 3" ... when the name is taken by an open document.
- (NSString *) _copyNameForDisplayName: (NSString *) name {
    NSBundle *bundle = [NSBundle bundleForClass: [NSDocumentController class]];
    NSString *candidate = [NSString stringWithFormat: NSLocalizedStringFromTableInBundle(@"%@ copy", nil, bundle, @"Name of a duplicated document"), name];

    for (NSInteger number = 2;; number++) {
        BOOL taken = NO;
        for (NSDocument *document in _documents) {
            if ([[document displayName] isEqualToString: candidate]) {
                taken = YES;
                break;
            }
        }
        if (!taken)
            return candidate;
        candidate = [NSString stringWithFormat: NSLocalizedStringFromTableInBundle(@"%@ copy %ld", nil, bundle, @"Name of another duplicated document"), name, (long) number];
    }
}

@end
