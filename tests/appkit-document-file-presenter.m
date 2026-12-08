/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * NSDocument conforms to NSFilePresenter (documented). The protocol requires -presentedItemURL and
 * -presentedItemOperationQueue; code that registers a document as a file presenter sends them.
 *
 * Test: the document conforms; its presented item is its file URL (nil without one, and it follows -setFileURL:);
 * its queue is not nil, is serial, and is the same object each time it is asked for; and registering a document
 * that has a file URL with NSFileCoordinator and removing it again does not raise.
 *
 * The URL of the presented item is not documented: that is an inference (tier 3), stated by the first two checks.
 *
 * No display needed. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    [NSApplication sharedApplication];

    NSDocument *document = [[[NSDocument alloc] init] autorelease];
    NSURL *url = [NSURL fileURLWithPath: @"/tmp/appkit-document-file-presenter-test.txt"];

    expect([NSDocument conformsToProtocol: @protocol(NSFilePresenter)], "NSDocument conforms to NSFilePresenter");
    expect([document conformsToProtocol: @protocol(NSFilePresenter)], "a document conforms to NSFilePresenter");
    if (![document respondsToSelector: @selector(presentedItemURL)] ||
        ![document respondsToSelector: @selector(presentedItemOperationQueue)]) {
        expect(NO, "a document answers presentedItemURL and presentedItemOperationQueue");
        return 1;
    }
    expect([document presentedItemURL] == nil, "INFERENCE: a document without a file has no presented item URL");
    [document setFileURL: url];
    expect([[document presentedItemURL] isEqual: url], "INFERENCE: the presented item URL is the file URL");

    NSOperationQueue *queue = [document presentedItemOperationQueue];
    expect(queue != nil, "presentedItemOperationQueue is not nil");
    expect([queue maxConcurrentOperationCount] == 1, "the queue is serial");
    expect([document presentedItemOperationQueue] == queue, "the queue is the same object each time");
    expect([[[NSDocument new] autorelease] presentedItemOperationQueue] != queue, "another document has its own queue");

    @try {
        [NSFileCoordinator addFilePresenter: document];
        [NSFileCoordinator removeFilePresenter: document];
        expect(YES, "registering and removing a document as a file presenter does not raise");
    } @catch (NSException *e) {
        printf("raised %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        expect(NO, "registering and removing a document as a file presenter does not raise");
    }

    [pool release];
    return failures ? 1 : 0;
}
