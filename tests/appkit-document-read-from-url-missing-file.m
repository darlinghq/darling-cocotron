// Copyright (C) 2026 Lubos Dolezel
//
// -[NSDocument readFromURL:ofType:error:] creates its NSFileWrapper with
// -initWithURL:options:error: and returns NO with the wrapper error when the
// wrapper cannot be created, without calling -readFromFileWrapper:ofType:error:
// or -readFromData:ofType:error: with nil.
//
// Documented: https://developer.apple.com/documentation/appkit/nsdocument/read(from:oftype:)-22v3a
// For 10.3 compatibility, file: URLs dispatch to -readFromFile:ofType: when a subclass overrides it;
// otherwise, -readFromURL:ofType:error: allocates an NSFileWrapper via -initWithURL:options:error:
// and forwards it to -readFromFileWrapper:ofType:error:.
//
// Build: clang -framework AppKit appkit-document-read-from-url-missing-file.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
#define CHECK(cond) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); \
            failures++; \
        } \
    } while (0)

@interface DataProbeDocument : NSDocument {
@public
    int _readDataCalls;
    BOOL _sawNilData;
    NSData *_lastData;
}
@end

@implementation DataProbeDocument
- (void) dealloc {
    [_lastData release];
    [super dealloc];
}
- (BOOL) readFromData: (NSData *) data ofType: (NSString *) type error: (NSError **) outError {
    (void) type;
    (void) outError;
    _readDataCalls++;
    if (data == nil)
        _sawNilData = YES;
    [_lastData autorelease];
    _lastData = [data retain];
    return data != nil;
}
@end

@interface WrapperProbeDocument : NSDocument {
@public
    int _readWrapperCalls;
    BOOL _sawNilWrapper;
    NSFileWrapper *_lastWrapper;
}
@end

@implementation WrapperProbeDocument
- (void) dealloc {
    [_lastWrapper release];
    [super dealloc];
}
- (BOOL) readFromFileWrapper: (NSFileWrapper *) fileWrapper
                      ofType: (NSString *) type
                       error: (NSError **) outError
{
    (void) type;
    (void) outError;
    _readWrapperCalls++;
    if (fileWrapper == nil)
        _sawNilWrapper = YES;
    [_lastWrapper autorelease];
    _lastWrapper = [fileWrapper retain];
    return fileWrapper != nil;
}
@end

@interface LegacyFileProbeDocument : NSDocument {
@public
    int _readFileCalls;
    NSString *_lastPath;
}
@end

@implementation LegacyFileProbeDocument
- (void) dealloc {
    [_lastPath release];
    [super dealloc];
}
- (BOOL) readFromFile: (NSString *) fileName ofType: (NSString *) type {
    (void) type;
    _readFileCalls++;
    [_lastPath autorelease];
    _lastPath = [fileName copy];
    return YES;
}
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    char tmpl[] = "/tmp/nsdoc-read-url.XXXXXX";
    if (mkdtemp(tmpl) == NULL) {
        fprintf(stderr, "FAIL: mkdtemp\n");
        [pool drain];
        return 1;
    }
    NSString *dir = [NSString stringWithUTF8String: tmpl];
    NSString *missingPath = [dir stringByAppendingPathComponent: @"does-not-exist.txt"];
    NSURL *missingURL = [NSURL fileURLWithPath: missingPath];

    // Missing file URL with a -readFromData:ofType:error: subclass.
    {
        DataProbeDocument *doc = [[[DataProbeDocument alloc] init] autorelease];
        NSError *error = nil;
        BOOL ok = [doc readFromURL: missingURL ofType: @"public.plain-text" error: &error];
        CHECK(!ok);
        CHECK(error != nil);
        CHECK([[error domain] isEqualToString: NSCocoaErrorDomain] && [error code] == NSFileReadNoSuchFileError);
        CHECK(doc->_readDataCalls == 0);
        CHECK(!doc->_sawNilData);

        // NULL outError is accepted and still avoids calling -readFromData:.
        BOOL okNull = [doc readFromURL: missingURL ofType: @"public.plain-text" error: NULL];
        CHECK(!okNull);
        CHECK(doc->_readDataCalls == 0);
    }

    // Missing file URL with a -readFromFileWrapper:ofType:error: subclass and -initWithContentsOfURL:ofType:error:.
    {
        WrapperProbeDocument *doc = [[[WrapperProbeDocument alloc] init] autorelease];
        NSError *error = nil;
        BOOL ok = [doc readFromURL: missingURL ofType: @"public.plain-text" error: &error];
        CHECK(!ok);
        CHECK(error != nil);
        CHECK([[error domain] isEqualToString: NSCocoaErrorDomain] && [error code] == NSFileReadNoSuchFileError);
        CHECK(doc->_readWrapperCalls == 0);
        CHECK(!doc->_sawNilWrapper);

        NSError *initError = nil;
        WrapperProbeDocument *fromInit = [[[WrapperProbeDocument alloc]
                initWithContentsOfURL: missingURL
                               ofType: @"public.plain-text"
                                error: &initError] autorelease];
        CHECK(fromInit == nil);
        CHECK(initError != nil);
        CHECK([[initError domain] isEqualToString: NSCocoaErrorDomain]);
    }

    // QUIRK test (test_quirk_non_file_url_raises): a URL that is not a file: URL raises
    // NSInternalInconsistencyException (macOS 26.7.3 and 10.14.4), and no read method is called.
    {
        NSURL *nonFileURL = [NSURL URLWithString: @"https://example.invalid/document.txt"];
        WrapperProbeDocument *doc = [[[WrapperProbeDocument alloc] init] autorelease];
        NSError *error = nil;
        BOOL raised = NO;
        @try {
            (void) [doc readFromURL: nonFileURL ofType: @"public.plain-text" error: &error];
        } @catch (NSException *e) {
            raised = [[e name] isEqualToString: NSInternalInconsistencyException];
        }
        CHECK(raised);
        CHECK(doc->_readWrapperCalls == 0);
    }

    // Legacy 10.3 -readFromFile:ofType: override is used for file: URLs; a non-file URL raises even then.
    {
        LegacyFileProbeDocument *doc = [[[LegacyFileProbeDocument alloc] init] autorelease];
        NSError *error = nil;
        BOOL ok = [doc readFromURL: missingURL ofType: @"public.plain-text" error: &error];
        CHECK(ok);
        CHECK(doc->_readFileCalls == 1);
        CHECK([doc->_lastPath isEqualToString: missingPath]);

        BOOL raisedNonFile = NO;
        @try {
            (void) [doc readFromURL: [NSURL URLWithString: @"https://example.invalid/document.txt"]
                             ofType: @"public.plain-text"
                              error: NULL];
        } @catch (NSException *e) {
            raisedNonFile = [[e name] isEqualToString: NSInternalInconsistencyException];
        }
        CHECK(raisedNonFile);
        CHECK(doc->_readFileCalls == 1);
    }

    // Existing regular file: a non-nil NSFileWrapper is forwarded through
    // -readFromFileWrapper:ofType:error: to -readFromData:ofType:error:, and
    // -readFromURL:ofType:error: reads the file end to end.
    {
        NSString *existingPath = [dir stringByAppendingPathComponent: @"hello.txt"];
        NSData *expected = [@"hello" dataUsingEncoding: NSUTF8StringEncoding];
        CHECK([expected writeToFile: existingPath atomically: NO]);

        NSFileWrapper *memWrapper = [[[NSFileWrapper alloc] initRegularFileWithContents: expected] autorelease];
        CHECK(memWrapper != nil);
        WrapperProbeDocument *fwDoc = [[[WrapperProbeDocument alloc] init] autorelease];
        NSError *fwErr = nil;
        CHECK([fwDoc readFromFileWrapper: memWrapper ofType: @"public.plain-text" error: &fwErr]);
        CHECK(fwErr == nil && fwDoc->_readWrapperCalls == 1 && fwDoc->_lastWrapper == memWrapper);

        DataProbeDocument *fdDoc = [[[DataProbeDocument alloc] init] autorelease];
        NSError *fdErr = nil;
        CHECK([fdDoc readFromFileWrapper: memWrapper ofType: @"public.plain-text" error: &fdErr]);
        CHECK(fdErr == nil && fdDoc->_readDataCalls == 1 && [fdDoc->_lastData isEqualToData: expected]);

        NSURL *existingURL = [NSURL fileURLWithPath: existingPath];
        WrapperProbeDocument *wdoc = [[[WrapperProbeDocument alloc] init] autorelease];
        NSError *werr = nil;
        CHECK([wdoc readFromURL: existingURL ofType: @"public.plain-text" error: &werr]);
        CHECK(werr == nil && wdoc->_readWrapperCalls == 1 && wdoc->_lastWrapper != nil);

        DataProbeDocument *ddoc = [[[DataProbeDocument alloc] init] autorelease];
        NSError *derr = nil;
        CHECK([ddoc readFromURL: existingURL ofType: @"public.plain-text" error: &derr]);
        CHECK(derr == nil && ddoc->_readDataCalls == 1 && [ddoc->_lastData isEqualToData: expected]);
    }

    [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
    [pool drain];

    if (failures == 0)
        printf("PASS appkit-document-read-from-url-missing-file\n");
    return failures != 0;
}
