// Copyright (C) 2026 Lubos Dolezel
// guest test: -[NSDocument changeCountTokenForSaveOperation:] and -updateChangeCountWithToken:forSaveOperation:.
// The token is opaque (https://developer.apple.com/documentation/appkit/nsdocument/changecounttoken(forsaveoperation:));
// updating with it takes away the changes the save has written, so the document stays edited if it changed
// after the token was made, and a save to another place (NSSaveToOperation) or an autosave leaves it edited.
// Checked on macOS 10.14.4 and 26.7.3.
// Build: clang -framework AppKit appkit-document-changecount-token.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

@interface TokenTestWindowController : NSWindowController {
@public
    BOOL _edited;
}
@end

@implementation TokenTestWindowController
- (void) setDocumentEdited: (BOOL) flag {
    _edited = flag;
}
@end

int main(void) {
    @autoreleasepool {
        NSDocument *doc = [[NSDocument alloc] init];
        TokenTestWindowController *wc = [[TokenTestWindowController alloc] init];
        [doc addWindowController: wc];

        id cleanToken = [doc changeCountTokenForSaveOperation: NSSaveOperation];
        CHECK(cleanToken != nil);
        CHECK(![doc isDocumentEdited]);

        // Two changes, then a token.
        [doc updateChangeCount: NSChangeDone];
        [doc updateChangeCount: NSChangeDone];
        CHECK([doc isDocumentEdited]);
        id token2 = [doc changeCountTokenForSaveOperation: NSSaveOperation];
        CHECK(token2 != nil);

        // A save to another place leaves the document as it was.
        [doc updateChangeCountWithToken: token2 forSaveOperation: NSSaveToOperation];
        CHECK([doc isDocumentEdited]);

        // Autosaves leave the changes of the user.
        NSSaveOperationType autosaveOps[] = {
            NSAutosaveInPlaceOperation,
            NSAutosaveElsewhereOperation,
            NSAutosaveAsOperation,
        };
        for (size_t i = 0; i < sizeof(autosaveOps) / sizeof(autosaveOps[0]); i++) {
            [doc updateChangeCountWithToken: token2 forSaveOperation: autosaveOps[i]];
            CHECK([doc isDocumentEdited]);
        }

        // A change made while the save was in flight stays.
        [doc updateChangeCount: NSChangeDone];
        [doc updateChangeCountWithToken: token2 forSaveOperation: NSSaveOperation];
        CHECK([doc isDocumentEdited]);
        CHECK(wc->_edited == YES);

        // A save with a token of the current state leaves nothing to save.
        id token1 = [doc changeCountTokenForSaveOperation: NSSaveAsOperation];
        [doc updateChangeCountWithToken: token1 forSaveOperation: NSSaveAsOperation];
        CHECK(![doc isDocumentEdited]);
        CHECK(wc->_edited == NO);

        // An undo while the save is in flight leaves the document edited, a redo makes it as saved.
        [doc updateChangeCount: NSChangeDone];
        [doc updateChangeCount: NSChangeDone];
        id inflight = [doc changeCountTokenForSaveOperation: NSSaveOperation];
        [doc updateChangeCount: NSChangeUndone];
        [doc updateChangeCountWithToken: inflight forSaveOperation: NSSaveOperation];
        CHECK([doc isDocumentEdited]);
        [doc updateChangeCount: NSChangeRedone];
        CHECK(![doc isDocumentEdited]);

        [doc removeWindowController: wc];
        [wc release];
        [doc release];
    }
    if (failures == 0)
        printf("PASS appkit-document-changecount-token\n");
    return failures != 0;
}
