// Copyright (C) 2026 Lubos Dolezel
//
// -[NSDocumentController hasEditedDocuments] is NO without documents, and YES when any open document is edited, also
// when it is the first one. Prints PASS, or the failures with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSDocumentController *controller = [NSDocumentController sharedDocumentController];
        NSDocument *first = [[NSDocument alloc] init], *second = [[NSDocument alloc] init];

        CHECK(![controller hasEditedDocuments], "no documents");
        [controller addDocument: first];
        CHECK(![controller hasEditedDocuments], "one unedited document");
        [controller addDocument: second];
        [first updateChangeCount: NSChangeDone];
        CHECK([controller hasEditedDocuments], "the first document is edited");
        [first updateChangeCount: NSChangeCleared];
        [second updateChangeCount: NSChangeDone];
        CHECK([controller hasEditedDocuments], "the second document is edited");
        [controller removeDocument: first];
        [controller removeDocument: second];
        CHECK(![controller hasEditedDocuments], "documents removed");
        [first release];
        [second release];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
