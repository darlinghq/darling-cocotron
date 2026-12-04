#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdio.h>

static int raisedInconsistency(void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *ex) {
        return [[ex name] isEqualToString: NSInternalInconsistencyException];
    }
    return 0;
}

#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface SegueTracker : NSObject {
    int *_deallocCount;
}
- (instancetype) initWithDeallocCounter: (int *) counter;
@end

@implementation SegueTracker
- (instancetype) initWithDeallocCounter: (int *) counter {
    if ((self = [super init]) != nil)
        _deallocCount = counter;
    return self;
}
- (void) dealloc {
    if (_deallocCount != NULL)
        (*_deallocCount)++;
    [super dealloc];
}
@end

@interface DummySeguePerformer : NSObject <NSSeguePerforming> {
    BOOL _allowSegue;
    NSString *_lastPreparedIdentifier;
    NSString *_lastPerformedIdentifier;
}
@property(nonatomic) BOOL allowSegue;
@property(nonatomic, copy) NSString *lastPreparedIdentifier;
@property(nonatomic, copy) NSString *lastPerformedIdentifier;
@end

@implementation DummySeguePerformer
@synthesize allowSegue = _allowSegue;
@synthesize lastPreparedIdentifier = _lastPreparedIdentifier;
@synthesize lastPerformedIdentifier = _lastPerformedIdentifier;
- (void) dealloc {
    [_lastPreparedIdentifier release];
    [_lastPerformedIdentifier release];
    [super dealloc];
}
- (BOOL) shouldPerformSegueWithIdentifier: (NSStoryboardSegueIdentifier) identifier sender: (id) sender {
    return _allowSegue;
}
- (void) prepareForSegue: (NSStoryboardSegue *) segue sender: (id) sender {
    self.lastPreparedIdentifier = segue.identifier;
}
- (void) performSegueWithIdentifier: (NSStoryboardSegueIdentifier) identifier sender: (id) sender {
    self.lastPerformedIdentifier = identifier;
}
@end

static NSStoryboardSegue *makeSegueWithStackBlock(NSString *ident, id src, id dst, SegueTracker *captured, int *calls) {
    return [NSStoryboardSegue segueWithIdentifier: ident
                                           source: src
                                      destination: dst
                                   performHandler: ^{
        (void) captured;
        (*calls)++;
    }];
}

int main(void) {
    int failures = 0;

    @autoreleasepool {
        // 1. NSWindowController _moreVars ivar (present and exported on OBJC2, initialized to nil)
#if __OBJC2__
        Ivar moreVarsIvar = class_getInstanceVariable([NSWindowController class], "_moreVars");
        CHECK(moreVarsIvar != NULL);
        NSWindowController *wc = [[NSWindowController alloc] init];
        CHECK(wc != nil);
        if (moreVarsIvar != NULL) {
            CHECK(object_getIvar(wc, moreVarsIvar) == nil);
            NSString *marker = @"marker";
            object_setIvar(wc, moreVarsIvar, marker);
            CHECK(object_getIvar(wc, moreVarsIvar) == marker);
            object_setIvar(wc, moreVarsIvar, nil);
        }
        [wc release];
#endif

        // 2. NSProgressIndicator font / setFont:
        NSProgressIndicator *pi = [[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 120, 20)];
        CHECK(pi != nil);
        CHECK([pi respondsToSelector: @selector(font)]);
        CHECK([pi respondsToSelector: @selector(setFont:)]);
        CHECK([pi font] == nil);

        NSFont *font1 = [[NSFont systemFontOfSize: 13.0] retain];
        NSFont *font2 = [[NSFont systemFontOfSize: 16.0] retain];
        NSUInteger baseCount1 = [font1 retainCount];
        NSUInteger baseCount2 = [font2 retainCount];
        [pi setFont: font1];
        CHECK([pi font] == font1);
        CHECK(pi.font == font1);
        CHECK([font1 retainCount] == baseCount1 + 1);

        // Replacing font releases previous font and retains new font
        [pi setFont: font2];
        CHECK([pi font] == font2);
        CHECK([font1 retainCount] == baseCount1);
        CHECK([font2 retainCount] == baseCount2 + 1);

        [pi setFont: nil];
        CHECK([pi font] == nil);
        CHECK([font2 retainCount] == baseCount2);

        pi.font = font1;
        CHECK([pi font] == font1);
        CHECK([font1 retainCount] == baseCount1 + 1);
        [pi release];
        CHECK([font1 retainCount] == baseCount1);
        [font1 release];
        [font2 release];

        // 3. NSTextContentTypeOneTimeCode
        CHECK([NSTextContentTypeOneTimeCode isKindOfClass: [NSString class]]);
        CHECK([NSTextContentTypeOneTimeCode isEqualToString: @"one-time-code"]);
        CHECK(![NSTextContentTypeOneTimeCode isEqualToString: NSTextContentTypeUsername]);
        CHECK(![NSTextContentTypeOneTimeCode isEqualToString: NSTextContentTypePassword]);
        NSTextContentType otc = NSTextContentTypeOneTimeCode;
        CHECK(otc == NSTextContentTypeOneTimeCode);
        void *sym = dlsym(RTLD_DEFAULT, "NSTextContentTypeOneTimeCode");
        CHECK(sym != NULL);

        // 4. NSStoryboardSegue & NSSeguePerforming
        CHECK(NSClassFromString(@"NSStoryboardSegue") == [NSStoryboardSegue class]);
        CHECK(objc_getProtocol("NSSeguePerforming") != NULL);

        // The instance size is the one macOS has (matters to subclasses built for the legacy 32-bit runtime)
        CHECK(class_getInstanceSize([NSStoryboardSegue class]) == 6 * sizeof(void *));

        // Plain -init (the designated initializer is not called) leaves every property nil, and a segue without a
        // handler cannot be performed
        NSStoryboardSegue *defaultSegue = [[NSStoryboardSegue alloc] init];
        CHECK(defaultSegue != nil);
        CHECK(defaultSegue.identifier == nil);
        CHECK(defaultSegue.sourceController == nil);
        CHECK(defaultSegue.destinationController == nil);
        [defaultSegue release];

        // The initializer needs a source and a destination, the factory also a handler; an identifier may be nil
        NSStoryboardSegueIdentifier nilIdent = nil;
        id nilCtrl = nil;
        CHECK(raisedInconsistency(^{
            [[[NSStoryboardSegue alloc] initWithIdentifier: @"I" source: nilCtrl destination: @"dst"] release];
        }));
        CHECK(raisedInconsistency(^{
            [[[NSStoryboardSegue alloc] initWithIdentifier: @"I" source: @"src" destination: nilCtrl] release];
        }));
        void (^nilHandler)(void) = nil;
        CHECK(raisedInconsistency(^{
            [NSStoryboardSegue segueWithIdentifier: @"I" source: @"src" destination: @"dst" performHandler: nilHandler];
        }));
        CHECK(raisedInconsistency(^{
            [NSStoryboardSegue segueWithIdentifier: @"I" source: @"src" destination: nilCtrl performHandler: ^{}];
        }));
        NSStoryboardSegue *nilIdentSegue = [[NSStoryboardSegue alloc] initWithIdentifier: nilIdent
                                                                                  source: @"src"
                                                                             destination: @"dst"];
        CHECK(nilIdentSegue != nil && nilIdentSegue.identifier == nil);
        [nilIdentSegue release];
        NSStoryboardSegue *nilHandlerSegue = [NSStoryboardSegue segueWithIdentifier: @"NilHandler"
                                                                             source: @"src"
                                                                        destination: @"dst"
                                                                     performHandler: ^{}];
        CHECK([nilHandlerSegue.identifier isEqualToString: @"NilHandler"]);

        int srcDeallocs = 0, dstDeallocs = 0, blockCapDeallocs = 0;
        SegueTracker *src = [[SegueTracker alloc] initWithDeallocCounter: &srcDeallocs];
        SegueTracker *dst = [[SegueTracker alloc] initWithDeallocCounter: &dstDeallocs];
        NSMutableString *mutableIdent = [NSMutableString stringWithString: @"ShowDetail"];

        NSStoryboardSegue *plainSegue = [[NSStoryboardSegue alloc] initWithIdentifier: mutableIdent
                                                                               source: src
                                                                          destination: dst];
        [mutableIdent appendString: @"-mutated"];
        @autoreleasepool {
            CHECK([plainSegue.identifier isEqualToString: @"ShowDetail"]);
            CHECK(plainSegue.sourceController == src);
            CHECK(plainSegue.destinationController == dst);
            CHECK(raisedInconsistency(^{ [plainSegue perform]; })); // no handler and not overridden
        }

        [src release];
        [dst release];
        CHECK(srcDeallocs == 0);
        CHECK(dstDeallocs == 0);
        [plainSegue release];
        CHECK(srcDeallocs == 1);
        CHECK(dstDeallocs == 1);

        srcDeallocs = 0;
        dstDeallocs = 0;
        int performCalls = 0;
        @autoreleasepool {
            SegueTracker *src2 = [[[SegueTracker alloc] initWithDeallocCounter: &srcDeallocs] autorelease];
            SegueTracker *dst2 = [[[SegueTracker alloc] initWithDeallocCounter: &dstDeallocs] autorelease];
            SegueTracker *cap = [[[SegueTracker alloc] initWithDeallocCounter: &blockCapDeallocs] autorelease];
            NSStoryboardSegue *handlerSegue = makeSegueWithStackBlock(@"HandlerSegue", src2, dst2, cap, &performCalls);
            CHECK([handlerSegue.identifier isEqualToString: @"HandlerSegue"]);
            CHECK(handlerSegue.sourceController == src2);
            CHECK(handlerSegue.destinationController == dst2);
            [handlerSegue perform];
            [handlerSegue perform];
            CHECK(performCalls == 2);
        }
        CHECK(srcDeallocs == 1);
        CHECK(dstDeallocs == 1);
        CHECK(blockCapDeallocs == 1);

        // Self-lifetime during -perform when the handler drops the last external reference
        srcDeallocs = 0;
        dstDeallocs = 0;
        __block int aliveAfterDrop = 0;
        @autoreleasepool {
            __block NSStoryboardSegue *heldSegue = nil;
            @autoreleasepool {
                SegueTracker *src3 = [[SegueTracker alloc] initWithDeallocCounter: &srcDeallocs];
                SegueTracker *dst3 = [[SegueTracker alloc] initWithDeallocCounter: &dstDeallocs];
                heldSegue = [[NSStoryboardSegue segueWithIdentifier: @"DropSelf"
                                                             source: src3
                                                        destination: dst3
                                                     performHandler: ^{
                    [heldSegue release];
                    heldSegue = nil;
                    // Segue must remain alive until -perform returns
                    aliveAfterDrop = (srcDeallocs == 0 && dstDeallocs == 0) ? 1 : 0;
                }] retain];
                [src3 release];
                [dst3 release];
            }
            // Factory autorelease has drained; heldSegue now has retainCount == 1
            [heldSegue perform];
            CHECK(aliveAfterDrop == 1);
            CHECK(srcDeallocs == 0 && dstDeallocs == 0);
        }
        CHECK(srcDeallocs == 1);
        CHECK(dstDeallocs == 1);

        // NSSeguePerforming protocol conformance on NSViewController, NSWindowController, and custom adopter
        CHECK([NSViewController conformsToProtocol: @protocol(NSSeguePerforming)]);
        CHECK([NSWindowController conformsToProtocol: @protocol(NSSeguePerforming)]);

        NSViewController *vc = [[NSViewController alloc] init];
        NSWindowController *wc2 = [[NSWindowController alloc] init];
        CHECK([vc conformsToProtocol: @protocol(NSSeguePerforming)]);
        CHECK([wc2 conformsToProtocol: @protocol(NSSeguePerforming)]);
        CHECK([vc shouldPerformSegueWithIdentifier: @"Any" sender: nil] == YES);
        CHECK([wc2 shouldPerformSegueWithIdentifier: @"Any" sender: nil] == YES);
        [vc prepareForSegue: nilHandlerSegue sender: nil];
        [wc2 prepareForSegue: nilHandlerSegue sender: nil];

        // No segue matches: the controllers return without raising, for a missing and a nil identifier
        BOOL raised = NO;
        @try {
            [vc performSegueWithIdentifier: @"Missing" sender: nil];
            [vc performSegueWithIdentifier: nil sender: nil];
            [wc2 performSegueWithIdentifier: @"Missing" sender: nil];
            [wc2 performSegueWithIdentifier: nil sender: nil];
        } @catch (NSException *ex) {
            raised = YES;
        }
        CHECK(!raised);
        [vc release];
        [wc2 release];

        DummySeguePerformer *performer = [[DummySeguePerformer alloc] init];
        CHECK([performer conformsToProtocol: @protocol(NSSeguePerforming)]);
        performer.allowSegue = YES;
        CHECK([performer shouldPerformSegueWithIdentifier: @"ShowDetail" sender: performer]);
        NSStoryboardSegue *prepSegue = [NSStoryboardSegue segueWithIdentifier: @"Prep"
                                                                       source: performer
                                                                  destination: performer
                                                               performHandler: ^{}];
        [performer prepareForSegue: prepSegue sender: nil];
        [performer performSegueWithIdentifier: @"Prep" sender: nil];
        CHECK([performer.lastPreparedIdentifier isEqualToString: @"Prep"]);
        CHECK([performer.lastPerformedIdentifier isEqualToString: @"Prep"]);
        [performer release];
    }

    if (failures == 0)
        printf("PASS: wc _moreVars, progress indicator font, text content one-time-code, storyboard segue\n");
    return failures ? 1 : 0;
}
