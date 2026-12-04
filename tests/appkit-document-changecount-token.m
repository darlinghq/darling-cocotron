#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <utime.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

@interface TokenTestWindowController : NSWindowController {
@public
    BOOL _edited;
    int _setEditedCalls;
}
@end

@implementation TokenTestWindowController
- (void) setDocumentEdited: (BOOL) flag {
    _edited = flag;
    _setEditedCalls++;
}
- (BOOL) isDocumentEdited {
    return _edited;
}
@end

int main(void) {
    @autoreleasepool {
        char pathBuf[] = "/tmp/doc-token-test-XXXXXX";
        int fd = mkstemp(pathBuf);
        CHECK(fd >= 0);
        if (fd >= 0) {
            write(fd, "hello", 5);
            close(fd);
        }
        struct utimbuf t1 = { .actime = 1700000000, .modtime = 1700000000 };
        utime(pathBuf, &t1);

        NSURL *url = [NSURL fileURLWithPath: [NSString stringWithUTF8String: pathBuf]];
        NSDocument *doc = [[NSDocument alloc] init];
        [doc setFileURL: url];
        [doc setFileModificationDate: [NSDate dateWithTimeIntervalSince1970: 1700000000]];

        TokenTestWindowController *wc = [[TokenTestWindowController alloc] init];
        [doc addWindowController: wc];

        id zeroToken = [doc changeCountTokenForSaveOperation: NSSaveOperation];
        CHECK([zeroToken isKindOfClass: [NSNumber class]]);
        CHECK([zeroToken intValue] == 0);
        CHECK(![doc isDocumentEdited]);

        // Dirty twice -> changeCount == 2.
        [doc updateChangeCount: NSChangeDone];
        [doc updateChangeCount: NSChangeDone];
        CHECK([doc isDocumentEdited]);
        CHECK(wc->_edited == YES);

        id token2 = [doc changeCountTokenForSaveOperation: NSSaveOperation];
        CHECK([token2 isKindOfClass: [NSNumber class]]);
        CHECK([token2 intValue] == 2);

        // NSSaveToOperation leaves changeCount and fileModificationDate unchanged.
        struct utimbuf t2 = { .actime = 1700000100, .modtime = 1700000100 };
        utime(pathBuf, &t2);
        int callsBefore = wc->_setEditedCalls;
        [doc updateChangeCountWithToken: token2 forSaveOperation: NSSaveToOperation];
        CHECK([doc isDocumentEdited]);
        CHECK([[doc fileModificationDate] timeIntervalSince1970] == 1700000000);
        CHECK(wc->_setEditedCalls == callsBefore);

        // Autosave operations update fileModificationDate without clearing user edits.
        NSSaveOperationType autosaveOps[] = {
            NSAutosaveInPlaceOperation,
            NSAutosaveElsewhereOperation,
            NSAutosaveAsOperation,
            NSAutosaveOperation,
        };
        for (size_t i = 0; i < sizeof(autosaveOps) / sizeof(autosaveOps[0]); i++) {
            time_t ts = (time_t)(1700000200 + i * 10);
            struct utimbuf ta = { .actime = ts, .modtime = ts };
            utime(pathBuf, &ta);
            [doc updateChangeCountWithToken: token2 forSaveOperation: autosaveOps[i]];
            CHECK([doc isDocumentEdited]);
            CHECK((time_t)[[doc fileModificationDate] timeIntervalSince1970] == ts);
        }

        // Concurrent edit after capturing token2 leaves net delta = 1 (still edited).
        [doc updateChangeCount: NSChangeDone];
        struct utimbuf t3 = { .actime = 1700000300, .modtime = 1700000300 };
        utime(pathBuf, &t3);
        [doc updateChangeCountWithToken: token2 forSaveOperation: NSSaveOperation];
        CHECK([doc isDocumentEdited]);
        CHECK(wc->_edited == YES);
        CHECK((time_t)[[doc fileModificationDate] timeIntervalSince1970] == 1700000300);
        CHECK([[doc changeCountTokenForSaveOperation: NSSaveOperation] intValue] == 1);

        // Matching save clears remaining delta -> not edited and refreshes window controllers.
        id token1 = [doc changeCountTokenForSaveOperation: NSSaveAsOperation];
        CHECK([token1 intValue] == 1);
        [doc updateChangeCountWithToken: token1 forSaveOperation: NSSaveAsOperation];
        CHECK(![doc isDocumentEdited]);
        CHECK(wc->_edited == NO);

        // Undo while save is in flight leaves signed non-zero delta -> still edited.
        [doc updateChangeCount: NSChangeDone];
        [doc updateChangeCount: NSChangeDone];
        id inflight = [doc changeCountTokenForSaveOperation: NSSaveOperation];
        [doc updateChangeCount: NSChangeUndone];
        [doc updateChangeCountWithToken: inflight forSaveOperation: NSSaveOperation];
        CHECK([doc isDocumentEdited]);
        CHECK([[doc changeCountTokenForSaveOperation: NSSaveOperation] intValue] == -1);
        [doc updateChangeCount: NSChangeRedone];
        CHECK(![doc isDocumentEdited]);

        // Non-number token clears change count and refreshes window controllers.
        [doc updateChangeCount: NSChangeDone];
        CHECK([doc isDocumentEdited]);
        [doc updateChangeCountWithToken: @"opaque" forSaveOperation: NSSaveOperation];
        CHECK(![doc isDocumentEdited]);
        CHECK(wc->_edited == NO);

        [doc removeWindowController: wc];
        [wc release];
        [doc release];
        unlink(pathBuf);
    }
    if (failures == 0)
        printf("PASS appkit-document-changecount-token\n");
    return failures != 0;
}
