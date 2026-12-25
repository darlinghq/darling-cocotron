// Link with candidate AppKit; no windows are needed.
// https://developer.apple.com/documentation/appkit/nsdocumentcontroller/opendocument(withcontentsof:display:completionhandler:)
// The default implementation makes the document itself. It calls -openDocumentWithContentsOfURL:display:error: only "for backward
// binary compatibility with OS X v10.6 and earlier", when that method is overridden and the asynchronous one is not. A program
// built for a later SDK that overrides the synchronous method (a subclass that fails it as unreachable, for example) is not
// called from the asynchronous default. GUESS: the SDK condition, read from the 10.6 wording of the documentation.
// The expectation follows the SDK this binary was linked against (a binary linked for 10.6 or earlier gets the legacy call), so
// building it with and without -Wl,-sdk_version,15.0 checks both sides.
#import <AppKit/NSDocument.h>
#import <AppKit/NSDocumentController.h>
#include <stdint.h>
#include <stdlib.h>

// The SDK the program was built against, as recorded by dyld.
extern uint32_t dyld_get_program_sdk_version(void);

@interface OpenController : NSDocumentController {
    NSInteger _syncCalls;
}
@property(assign) NSInteger syncCalls;
- (void)setTypes:(NSArray *)types;
@end
@implementation OpenController
@synthesize syncCalls = _syncCalls;
- (void)setTypes:(NSArray *)types {
    [_fileTypes release];
    _fileTypes = [types copy];
}
- (void)dealloc {
    [_fileTypes release];
    [super dealloc];
}
- (NSString *)typeForContentsOfURL:(NSURL *)url error:(NSError **)error {
    return @"Plain";
}
// The synchronous variant, overridden and never meant to be reached.
- (id)openDocumentWithContentsOfURL:(NSURL *)url display:(BOOL)display error:(NSError **)error {
    self.syncCalls++;
    if (error != NULL)
        *error = [NSError errorWithDomain:@"test" code:1 userInfo:nil];
    return nil;
}
@end

// Overrides the asynchronous method too, so the documented legacy call does not apply whatever SDK the program was built for.
#if __BLOCKS__
@interface SuperController : OpenController
@end
@implementation SuperController
- (void)openDocumentWithContentsOfURL:(NSURL *)url display:(BOOL)display completionHandler:(void (^)(NSDocument *, BOOL, NSError *))handler {
    [super openDocumentWithContentsOfURL:url display:display completionHandler:handler];
}
@end
#endif /* __BLOCKS__ */

@interface PlainDocument : NSDocument
@end
@implementation PlainDocument
- (BOOL)readFromURL:(NSURL *)url ofType:(NSString *)type error:(NSError **)error { return YES; }
- (void)makeWindowControllers {}
@end

static void expect(BOOL condition, NSString *message) {
    if (!condition) { NSLog(@"FAIL: %@", message); exit(1); }
}

int main(void) {
    @autoreleasepool {
#if __BLOCKS__
        OpenController *controller = [OpenController new];
        [controller setTypes:@[
            @{@"CFBundleTypeName": @"Plain", @"CFBundleTypeRole": @"Editor", @"NSDocumentClass": @"PlainDocument"},
        ]];
        NSURL *url = [NSURL fileURLWithPath:@"/nonexistent/a.plain"];
        __block NSDocument *got = nil;
        __block BOOL already = YES;
        __block NSError *gotError = nil;
        __block int handlerCalls = 0;

        [controller openDocumentWithContentsOfURL:url display:NO completionHandler:^(NSDocument *document, BOOL wasOpen, NSError *error) {
            got = [document retain];
            already = wasOpen;
            gotError = [error retain];
            handlerCalls++;
        }];
        expect(handlerCalls == 1, @"the completion handler runs once");
        BOOL legacy = dyld_get_program_sdk_version() < 0x000a0700;
        if (legacy) {
            expect(controller.syncCalls == 1, @"a program built for 10.6 or earlier gets the legacy call into the synchronous variant");
            expect(got == nil && gotError != nil, @"the legacy call's failure reaches the handler");
            NSLog(@"PASS: legacy SDK: the synchronous override is called, as documented");
        } else {
            expect(controller.syncCalls == 0, @"the asynchronous open does not call the overridden synchronous variant");
            expect(got != nil && gotError == nil, @"the document is made and opened");
            expect([got isKindOfClass:[PlainDocument class]], @"it is the registered document class");
            expect(!already, @"it was not open before");
            expect([[controller documents] containsObject:got], @"the controller records it");

            // Opened again: the document already open comes back, flagged.
            [controller openDocumentWithContentsOfURL:url display:NO completionHandler:^(NSDocument *document, BOOL wasOpen, NSError *error) {
                already = wasOpen;
                expect(document == got, @"the open document is returned");
            }];
            expect(already, @"an already open document is reported as such");
            expect(controller.syncCalls == 0, @"still no synchronous call");
            NSLog(@"PASS: the asynchronous open makes the document itself");
        }
        [got release];
        [gotError release];
        [controller release];

        // An override of the asynchronous method (calling super) is the document-making path on every SDK.
        SuperController *viaSuper = [SuperController new];
        [viaSuper setTypes:@[
            @{@"CFBundleTypeName": @"Plain", @"CFBundleTypeRole": @"Editor", @"NSDocumentClass": @"PlainDocument"},
        ]];
        __block NSDocument *superGot = nil;
        __block int superHandlerCalls = 0;
        [viaSuper openDocumentWithContentsOfURL:url display:NO completionHandler:^(NSDocument *document, BOOL wasOpen, NSError *error) {
            superGot = [document retain];
            superHandlerCalls++;
        }];
        expect(superHandlerCalls == 1 && viaSuper.syncCalls == 0 && superGot != nil,
               @"with the asynchronous method overridden the synchronous one is not called, on any SDK");
        [superGot release];
        [viaSuper release];
        NSLog(@"PASS: an overridden asynchronous method gets the document made");
#else
        NSLog(@"SKIP: built without blocks");
#endif /* __BLOCKS__ */
    }
    return 0;
}
