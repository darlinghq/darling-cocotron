// Copyright (C) 2027 Lubos Dolezel
//
// A window controller belongs to one NSDocument at a time: -addWindowController:
// moves it, -removeWindowController: on a document that does not have it does
// nothing, and -close takes every controller away from its document.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(c)                                                                 \
    do {                                                                         \
        if (!(c)) {                                                              \
            printf("FAIL line %d: %s\n", __LINE__, #c);                          \
            failures++;                                                          \
        }                                                                        \
    } while (0)

@interface TestDocument : NSDocument
@end
@implementation TestDocument
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSDocumentController *documents = [NSDocumentController sharedDocumentController];
        NSDocument *a = [[TestDocument alloc] init];
        NSDocument *b = [[TestDocument alloc] init];
        [documents addDocument: a];
        [documents addDocument: b];
        NSWindowController *c = [[NSWindowController alloc] initWithWindow: nil];

        [a addWindowController: c];
        [a addWindowController: c];
        CHECK([c document] == a);
        CHECK([[a windowControllers] count] == 1);

        [b addWindowController: c];
        CHECK([c document] == b);
        CHECK([[a windowControllers] count] == 0);
        CHECK([[b windowControllers] count] == 1);

        [a removeWindowController: c];
        CHECK([c document] == b);
        CHECK([[b windowControllers] count] == 1);

        [b removeWindowController: c];
        CHECK([c document] == nil);
        CHECK([[b windowControllers] count] == 0);

        [a addWindowController: c];
        [a close];
        CHECK([c document] == nil);
        CHECK([[a windowControllers] count] == 0);

        [b addWindowController: c];
        CHECK([c document] == b);
        CHECK([[b windowControllers] count] == 1);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
