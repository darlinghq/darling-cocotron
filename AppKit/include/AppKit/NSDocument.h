/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSUserInterfaceValidation.h>
#import <Foundation/Foundation.h>

@class NSWindow, NSWindowController, NSSavePanel, NSMenuItem, NSFileWrapper,
        NSPrintOperation, NSPrintInfo, NSPageLayout, NSView;

@class NSCloseCommand, NSScriptCommand, NSSharingService, NSSharingServicePicker, NSUserActivity;

typedef enum NSDocumentChangeType : NSUInteger {
    NSChangeDone,
    NSChangeUndone,
    NSChangeCleared,
    NSChangeReadOtherContents,
    NSChangeAutosaved,
    NSChangeRedone,
    NSChangeDiscardable = 256,
} NSDocumentChangeType;

typedef NS_ENUM(NSUInteger, NSSaveOperationType) {
    NSSaveOperation,
    NSSaveAsOperation,
    NSSaveToOperation,
    NSAutosaveElsewhereOperation,
    NSAutosaveInPlaceOperation,
    NSAutosaveAsOperation,
    // The old name; the AppKit release notes give both the value 3.
    NSAutosaveOperation = NSAutosaveElsewhereOperation,
};

// Legacy ObjC ABI (i386): instance size must stay 0x34, Apple's; the ivars
// before the extras sit at Apple's offsets. Add new state to the extra
// struct, never as an ivar.
@interface NSDocument : NSObject <NSFilePresenter> {
    NS_LEGACY_IVAR_PAD(_NSDocumentReserved1, 44)
    NS_EXTRA_IVARS_BEGIN(NSDocument)
        NSMutableArray *_windowControllers;
        NSURL *_fileURL;
        NSString *_fileType;
        NSDate *_fileModificationDate;
        NSString *_lastComponentOfFileName;
        NSURL *_autosavedContentsFileURL;
        NSPrintInfo *_printInfo;
        int _changeCount;
        unsigned _untitledNumber;
        NSUndoManager *_undoManager;
        BOOL _hasUndoManager;
        NSMutableArray *_activeEditors; // registered via NSEditorRegistration
        BOOL _draft;
        BOOL _autosaveScheduled;
        BOOL _closedDocument; // -close ran and nothing has shown the document since
        BOOL _closing;        // inside -close
        NSString *_displayName;
        BOOL _displayNameReset;
        NSString *_duplicateBaseName; // the name a duplicate's copies are numbered from
        BOOL _removesAutosavedContents; // autosavedContentsFileURL is a temporary file of -duplicateAndReturnError:
        NSOperationQueue *_presenterQueue; // made when first asked for: -presentedItemOperationQueue
        BOOL _autosaveFailureReported; // the user was told that autosaving fails
        BOOL _discardingUndoActions;
        NSUndoManager *_revertedInUndo; // not retained: reverted while it was undoing or redoing
        BOOL _savedForClosing;
        NSError *_oldWriterError; // from the default old writing methods
        NSDate *_recordedFileDate; // the file's date at the last load or save, or failed write of ours
        BOOL _wroteAside; // the last save wrote beside the file, not into it
        NSDate *_agreedFileDate; // the date of the version the user agreed to overwrite
    NS_EXTRA_IVARS_END(NSDocument)
}

+ (NSArray *) readableTypes;
+ (NSArray *) writableTypes;

+ (BOOL) isNativeType: (NSString *) type;

- init;
- initWithType: (NSString *) type error: (NSError **) error;
- initWithContentsOfURL: (NSURL *) url
                 ofType: (NSString *) type
                  error: (NSError **) error;
- initForURL: (NSURL *) url
        withContentsOfURL: (NSURL *) contentsURL
                   ofType: (NSString *) type
                    error: (NSError **) error;

@property(nonatomic, copy) NSURL *autosavedContentsFileURL;
@property(nonatomic, retain) NSDate *fileModificationDate;
@property(nonatomic, copy) NSURL *fileURL;
@property(nonatomic, retain) NSPrintInfo *printInfo;
@property(nonatomic, copy) NSString *fileType;
@property(nonatomic) BOOL hasUndoManager;
@property(nonatomic, retain) NSUndoManager *undoManager;


+ (BOOL) autosavesInPlace;
- (BOOL) hasUnautosavedChanges;
- (void) scheduleAutosaving;
- (NSString *) autosavingFileType;

- (void) setLastComponentOfFileName: (NSString *) name;

- (NSString *) windowNibName;
- (void) setWindow: (NSWindow *) window;
- (void) windowControllerDidLoadNib: (NSWindowController *) controller;
- (void) windowControllerWillLoadNib: (NSWindowController *) controller;

- (void) showWindows;
- (void) makeWindowControllers;
- (NSArray *) windowControllers;
- (void) addWindowController: (NSWindowController *) controller;
- (void) removeWindowController: (NSWindowController *) controller;

- (NSString *) displayName;
- (void) setDisplayName: (NSString *) displayNameOrNil;
- (NSWindow *) windowForSheet;

- (BOOL) isDocumentEdited;
@property(nonatomic, getter=isDraft) BOOL draft;
- (void) updateChangeCount: (NSDocumentChangeType) changeType;
- (id) changeCountTokenForSaveOperation: (NSSaveOperationType) saveOperation;
- (void) updateChangeCountWithToken: (id) changeCountToken
                   forSaveOperation: (NSSaveOperationType) saveOperation;

- (BOOL) readFromData: (NSData *) data
               ofType: (NSString *) type
                error: (NSError **) error;
- (BOOL) readFromFileWrapper: (NSFileWrapper *) fileWrapper
                      ofType: (NSString *) type
                       error: (NSError **) error;
- (BOOL) readFromURL: (NSURL *) url
              ofType: (NSString *) type
               error: (NSError **) error;
- (BOOL) revertToContentsOfURL: (NSURL *) ul
                        ofType: (NSString *) type
                         error: (NSError **) error;

- (NSData *) dataOfType: (NSString *) type error: (NSError **) error;
- (NSFileWrapper *) fileWrapperOfType: (NSString *) type
                                error: (NSError **) error;

- (BOOL) writeToURL: (NSURL *) url
             ofType: (NSString *) type
              error: (NSError **) error;
- (BOOL) writeToURL: (NSURL *) url
                     ofType: (NSString *) type
           forSaveOperation: (NSSaveOperationType) operation
        originalContentsURL: (NSURL *) contentsURL
                      error: (NSError **) error;
- (BOOL) writeSafelyToURL: (NSURL *) url
                   ofType: (NSString *) type
         forSaveOperation: (NSSaveOperationType) operation
                    error: (NSError **) error;
- (NSDictionary *) fileAttributesToWriteToURL: (NSURL *) url
                                       ofType: (NSString *) type
                             forSaveOperation: (NSSaveOperationType) operation
                          originalContentsURL: (NSURL *) contentsURL
                                        error: (NSError **) error;

- (BOOL) keepBackupFile;

- (void) autosaveDocumentWithDelegate: delegate
                  didAutosaveSelector: (SEL) selector
                          contextInfo: (void *) info;

- (NSError *) willPresentError: (NSError *) error;
- (BOOL) presentError: (NSError *) error;
- (void) presentError: (NSError *) error
            modalForWindow: (NSWindow *) window
                  delegate: delegate
        didPresentSelector: (SEL) selector
               contextInfo: (void *) info;

- (NSArray *) writableTypesForSaveOperation: (NSSaveOperationType) operation;
// The extension to append to a base file name for a type: the preferred
// extension when the type is a content type identifier, otherwise the first
// extension -[NSDocumentController fileExtensionsFromType:] lists. nil when
// there is none.
- (NSString *) fileNameExtensionForType: (NSString *) typeName
                          saveOperation: (NSSaveOperationType) saveOperation;
- (BOOL) shouldRunSavePanelWithAccessoryView;
- (BOOL) prepareSavePanel: (NSSavePanel *) panel;
- (BOOL) fileNameExtensionWasHiddenInLastRunSavePanel;
- (NSString *) fileTypeFromLastRunSavePanel;
- (void) runModalSavePanelForSaveOperation: (NSSaveOperationType) operation
                                  delegate: delegate
                           didSaveSelector: (SEL) selector
                               contextInfo: (void *) info;
- (void) saveDocumentWithDelegate: delegate
                  didSaveSelector: (SEL) selector
                      contextInfo: (void *) info;
- (BOOL) saveToURL: (NSURL *) url
                  ofType: (NSString *) type
        forSaveOperation: (NSSaveOperationType) operation
                   error: (NSError **) error;
- (void) saveToURL: (NSURL *) url
                  ofType: (NSString *) type
        forSaveOperation: (NSSaveOperationType) operation
                delegate: delegate
         didSaveSelector: (SEL) selector
             contextInfo: (void *) info;

- (BOOL) preparePageLayout: (NSPageLayout *) pageLayout;
- (BOOL) shouldChangePrintInfo: (NSPrintInfo *) printInfo;
- (void) runModalPageLayoutWithPrintInfo: (NSPrintInfo *) printInfo
                                delegate: delegate
                          didRunSelector: (SEL) selector
                             contextInfo: (void *) info;
- (void) runModalPrintOperation: (NSPrintOperation *) printOperation
                       delegate: delegate
                 didRunSelector: (SEL) selector
                    contextInfo: (void *) info;
- (NSPrintOperation *) printOperationWithSettings: (NSDictionary *) settings
                                            error: (NSError **) error;
- (void) printDocumentWithSettings: (NSDictionary *) settings
                    showPrintPanel: (BOOL) showPanel
                          delegate: delegate
                  didPrintSelector: (SEL) selector
                       contextInfo: (void *) info;

- (void) close;
- (void) canCloseDocumentWithDelegate: delegate
                  shouldCloseSelector: (SEL) selector
                          contextInfo: (void *) info;
- (void) shouldCloseWindowController: (NSWindowController *) controller
                            delegate: delegate
                 shouldCloseSelector: (SEL) selector
                         contextInfo: (void *) info;

// Creates a new, unsaved document with the same contents, named after the
// receiver, added to the document controller. Returns nil with an error when
// the contents cannot be written or read back.
- (NSDocument *) duplicateAndReturnError: (NSError **) outError;
- (void) duplicateDocumentWithDelegate: delegate
                  didDuplicateSelector: (SEL) selector
                           contextInfo: (void *) info;
- (void) duplicateDocument: sender;

// The default has no document-specific reason to refuse: YES, without an error.
- (BOOL) checkAutosavingSafetyAndReturnError: (NSError **) outError;

- (void) revertDocumentToSaved: sender;
- (void) saveDocument: sender;
- (void) saveDocumentAs: sender;
- (void) saveDocumentTo: sender;
- (void) printDocument: sender;
- (void) runPageLayout: sender;

- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item;

- (void) objectDidBeginEditing: editor;
- (void) objectDidEndEditing: editor;

// deprecated

- (BOOL) validateMenuItem: (NSMenuItem *) item;
- (BOOL) canCloseDocument;
- (NSData *) dataRepresentationOfType: (NSString *) type;
- (NSDictionary *) fileAttributesToWriteToFile: (NSString *) path
                                        ofType: (NSString *) type
                                 saveOperation: (NSSaveOperationType) operation;
@property(nonatomic, copy) NSString *fileName;
- (NSString *) fileNameFromRunningSavePanelForSaveOperation:
        (NSSaveOperationType) operation;
- (NSFileWrapper *) fileWrapperRepresentationOfType: (NSString *) type;
- initWithContentsOfFile: (NSString *) path ofType: (NSString *) type;
- (id) initWithContentsOfURL: (NSURL *) url ofType: (NSString *) type;
- (BOOL) loadDataRepresentation: (NSData *) data ofType: (NSString *) type;
- (BOOL) loadFileWrapperRepresentation: (NSFileWrapper *) wrapper
                                ofType: (NSString *) type;
- (void) printShowingPrintPanel: (BOOL) flag;
- (BOOL) readFromFile: (NSString *) path ofType: (NSString *) type;
- (BOOL) readFromURL: (NSURL *) url ofType: (NSString *) type;
- (BOOL) revertToSavedFromFile: (NSString *) path ofType: (NSString *) type;
- (BOOL) revertToSavedFromURL: (NSURL *) url ofType: (NSString *) type;
- (int) runModalSavePanel: (NSSavePanel *) savePanel
        withAccessoryView: (NSView *) accessoryView;
- (int) runModalPageLayoutWithPrintInfo: (NSPrintInfo *) printInfo;
- (void) saveToFile: (NSString *) path
          saveOperation: (NSSaveOperationType) operation
               delegate: delegate
        didSaveSelector: (SEL) selector
            contextInfo: (void *) info;
- (BOOL) shouldCloseWindowController: (NSWindowController *) controller;
- (BOOL) writeToFile: (NSString *) path ofType: (NSString *) type;
- (BOOL) writeToFile: (NSString *) path
               ofType: (NSString *) type
         originalFile: (NSString *) original
        saveOperation: (NSSaveOperationType) operation;
- (BOOL) writeToURL: (NSURL *) url ofType: (NSString *) type;
- (BOOL) writeWithBackupToFile: (NSString *) path
                        ofType: (NSString *) type
                 saveOperation: (NSSaveOperationType) operation;

#if __BLOCKS__
- (void)saveToURL: (NSURL *) url 
           ofType: (NSString *) typeName 
 forSaveOperation: (NSSaveOperationType) saveOperation 
completionHandler: (void (^)(NSError *errorOrNil)) completionHandler;
#endif /* __BLOCKS__ */

#if __BLOCKS__
- (void)autosaveWithImplicitCancellability: (BOOL) autosavingIsImplicitlyCancellable 
                         completionHandler: (void (^)(NSError *errorOrNil)) completionHandler;
#endif /* __BLOCKS__ */

// Accesses to the file run one after another, in order. One that is made inside
// the block of another runs at once.
#if __BLOCKS__
- (void) performSynchronousFileAccessUsingBlock: (void (NS_NOESCAPE ^)(void)) block;
#endif /* __BLOCKS__ */

#if __BLOCKS__
- (void) continueActivityUsingBlock: (void (^)(void)) block;
#endif /* __BLOCKS__ */
#if __BLOCKS__
- (void) performActivityWithSynchronousWaiting: (BOOL) waitSynchronously
                                    usingBlock: (void (^)(void (^activityCompletionHandler)(void))) block;
#endif /* __BLOCKS__ */
#if __BLOCKS__
- (void) performAsynchronousFileAccessUsingBlock: (void (^)(void (^fileAccessCompletionHandler)(void))) block;
#endif /* __BLOCKS__ */

// An opted-in writer calls this once the document has a stable snapshot.
- (void) unblockUserInteraction;
// Runs the block on the main thread, also while that waits for an activity, for
// an access to the file or for a save.
#if __BLOCKS__
- (void) continueAsynchronousWorkOnMainThreadUsingBlock: (void (^)(void)) block;
#endif /* __BLOCKS__ */

// Does nothing: there are no document versions to browse.
- (void) browseDocumentVersions: (id) sender;
// Does nothing: Cocotron doesn't restore state.
- (void) invalidateRestorableState;

// State restoration: nothing is saved, so the encode/restore hooks do nothing.
@property(class, readonly, copy) NSArray *restorableStateKeyPaths;
- (void) encodeRestorableStateWithCoder: (NSCoder *) coder;
- (void) encodeRestorableStateWithCoder: (NSCoder *) coder backgroundQueue: (NSOperationQueue *) queue;
- (void) restoreStateWithCoder: (NSCoder *) coder;
// Calls the handler with the document window whose identifier matches, or nil and an error.
#if __BLOCKS__
- (void) restoreDocumentWindowWithIdentifier: (NSString *) identifier
                                       state: (NSCoder *) state
                           completionHandler: (void (^)(NSWindow *window, NSError *error)) completionHandler;
#endif /* __BLOCKS__ */

+ (nullable NSArray<Class> *) allowedClassesForRestorableStateKeyPath: (NSString *) keyPath;
@property(class, readonly) BOOL autosavesDrafts;
+ (BOOL) canConcurrentlyReadDocumentsOfType: (NSString *) typeName;
@property(class, readonly) BOOL preservesVersions;
@property(class, readonly) BOOL usesUbiquitousStorage;
@property(readonly, nullable, strong) NSPrintOperation *PDFPrintOperation;
@property(readonly) BOOL allowsDocumentSharing API_AVAILABLE(macos(10.13));
@property(readonly) BOOL autosavingIsImplicitlyCancellable;
@property(readonly, nullable, copy) NSURL *backupFileURL;
- (BOOL) canAsynchronouslyWriteToURL: (NSURL *) url ofType: (NSString *) typeName
                  forSaveOperation: (NSSaveOperationType) saveOperation;
@property(readonly, copy) NSString *defaultDraftName;
- (nullable id) handleCloseScriptCommand: (NSCloseCommand *) command;
- (nullable id) handlePrintScriptCommand: (NSScriptCommand *) command;
- (nullable id) handleSaveScriptCommand: (NSScriptCommand *) command;
@property(readonly, getter=isBrowsingVersions) BOOL browsingVersions;
@property(readonly, getter=isEntireFileLoaded) BOOL entireFileLoaded;
@property(readonly, getter=isLocked) BOOL locked;
@property(readonly, copy) NSString *lastComponentOfFileName;
- (IBAction) lockDocument: (nullable id) sender;
- (IBAction) moveDocument: (nullable id) sender;
- (IBAction) moveDocumentToUbiquityContainer: (nullable id) sender;
- (IBAction) renameDocument: (nullable id) sender;
- (IBAction) saveDocumentToPDF: (nullable id) sender;
- (IBAction) unlockDocument: (nullable id) sender;
- (void) prepareSharingServicePicker: (NSSharingServicePicker *) picker API_AVAILABLE(macos(10.13));
@property(nullable, copy) NSArray *previewRepresentableActivityItems API_AVAILABLE(macos(12.0));
@property(nullable, strong) NSUserActivity *userActivity API_AVAILABLE(macos(10.10));
- (void) updateUserActivityState: (NSUserActivity *) activity API_AVAILABLE(macos(10.10));
@property(readonly) BOOL savePanelShowsFileFormatsControl;
- (void) willNotPresentError: (NSError *) error;
#if __BLOCKS__
- (void) lockDocumentWithCompletionHandler: (nullable void (^)(BOOL)) completionHandler;
- (void) lockWithCompletionHandler: (nullable void (^)(NSError *_Nullable)) completionHandler;
- (void) moveDocumentWithCompletionHandler: (nullable void (^)(BOOL)) completionHandler;
- (void) moveToURL: (NSURL *) url completionHandler: (nullable void (^)(NSError *_Nullable)) completionHandler;
- (void) shareDocumentWithSharingService: (NSSharingService *) service completionHandler: (nullable void (^)(NSError *_Nullable)) completionHandler API_AVAILABLE(macos(10.13));
- (void) stopBrowsingVersionsWithCompletionHandler: (nullable void (^)(void)) completionHandler;
- (void) unlockDocumentWithCompletionHandler: (nullable void (^)(BOOL)) completionHandler;
- (void) unlockWithCompletionHandler: (nullable void (^)(NSError *_Nullable)) completionHandler;
#endif
@end

@interface NSDocument (NSDocumentViewingAndSaveType)
// Always NO: there are no document versions to view.
- (BOOL) isInViewingMode;
// Private AppKit action of the save panel's file format pop-up. Does nothing:
// Cocotron's save panel has no such pop-up.
- (void) changeSaveType: (id) sender;
@end
