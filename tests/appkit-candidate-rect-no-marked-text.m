// Build: clang -fno-objc-arc -framework AppKit -framework Foundation tests/appkit-candidate-rect-no-marked-text.m -o appkit-candidate-rect-no-marked-text
// Verifies that becoming first responder does not invoke
// -[NSTextInputClient firstRectForCharacterRange:actualRange:] when the client
// has no marked text, and checks Darling's NSTextInputContext
// -candidateRectOnScreen guards when the backend input-method SPI is present.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static void report(int cond, const char *desc) {
    if (cond) {
        printf("PASS: %s\n", desc);
    } else {
        printf("FAIL: %s\n", desc);
        failures++;
    }
}

@interface GuardedInputClient : NSView <NSTextInputClient> {
@public
    BOOL hasMarked;
    NSRange marked;
    NSRange selected;
    NSRect rectToReturn;
    int firstRectCalls;
    NSRange lastRange;
    BOOL lastActualWasNonNull;
    BOOL throwWhenUnmarked;
}
@end

@implementation GuardedInputClient

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) != nil) {
        marked = NSMakeRange(NSNotFound, 0);
        selected = NSMakeRange(0, 0);
        rectToReturn = NSMakeRect(42, 84, 2, 16);
    }
    return self;
}

- (BOOL) acceptsFirstResponder {
    return YES;
}

- (void) insertText: (id) string replacementRange: (NSRange) range {
    (void) string;
    (void) range;
    hasMarked = NO;
    marked = NSMakeRange(NSNotFound, 0);
}

- (void) doCommandBySelector: (SEL) selector {
    (void) selector;
}

- (void) setMarkedText: (id) string selectedRange: (NSRange) selectedRange replacementRange: (NSRange) replacementRange {
    (void) selectedRange;
    (void) replacementRange;
    NSString *plain = [string isKindOfClass: [NSAttributedString class]] ? [(NSAttributedString *) string string] : (NSString *) string;
    if ([plain length] > 0) {
        hasMarked = YES;
        if (marked.location == NSNotFound)
            marked = NSMakeRange(0, [plain length]);
        else
            marked.length = [plain length];
    } else {
        hasMarked = NO;
        marked = NSMakeRange(NSNotFound, 0);
    }
}

- (void) unmarkText {
    hasMarked = NO;
    marked = NSMakeRange(NSNotFound, 0);
}

- (NSRange) selectedRange {
    return selected;
}

- (NSRange) markedRange {
    return marked;
}

- (BOOL) hasMarkedText {
    return hasMarked;
}

- (NSAttributedString *) attributedSubstringForProposedRange: (NSRange) range actualRange: (NSRangePointer) actualRange {
    (void) range;
    (void) actualRange;
    return nil;
}

- (NSArray *) validAttributesForMarkedText {
    return [NSArray array];
}

- (NSRect) firstRectForCharacterRange: (NSRange) range actualRange: (NSRangePointer) actualRange {
    firstRectCalls++;
    lastRange = range;
    lastActualWasNonNull = (actualRange != NULL);
    if (throwWhenUnmarked && !hasMarked) {
        [NSException raise: NSInternalInconsistencyException
                    format: @"firstRectForCharacterRange: called without marked text"];
    }
    if (actualRange != NULL)
        *actualRange = range;
    return rectToReturn;
}

- (NSUInteger) characterIndexForPoint: (NSPoint) point {
    (void) point;
    return NSNotFound;
}

@end

@interface NSTextInputContext (TestBackendSPI)
+ (NSTextInputContext *) inputContextForWindow: (NSWindow *) window;
- (void) updateComposition: (NSString *) text selection: (NSRange) selection;
- (NSRect) candidateRectOnScreen;
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];

    GuardedInputClient *client = [[GuardedInputClient alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
    client->throwWhenUnmarked = YES;
    [[window contentView] addSubview: client];

    BOOL became = NO;
    BOOL threw = NO;
    @try {
        became = [window makeFirstResponder: client];
    } @catch (NSException *ex) {
        (void) ex;
        threw = YES;
    }
    report(!threw, "makeFirstResponder does not throw when client rejects unmarked firstRect");
    report(became, "makeFirstResponder succeeds");
    report(client->firstRectCalls == 0, "makeFirstResponder does not call firstRectForCharacterRange without marked text");

    if ([NSTextInputContext respondsToSelector: @selector(inputContextForWindow:)] &&
        [NSTextInputContext instancesRespondToSelector: @selector(candidateRectOnScreen)] &&
        [NSTextInputContext instancesRespondToSelector: @selector(updateComposition:selection:)]) {
        NSTextInputContext *ctx = [NSTextInputContext inputContextForWindow: window];
        report(ctx != nil, "inputContextForWindow returns context for NSTextInputClient");

        NSRect r = [ctx candidateRectOnScreen];
        report(NSEqualRects(r, NSZeroRect), "candidateRectOnScreen returns NSZeroRect when unmarked");
        report(client->firstRectCalls == 0, "candidateRectOnScreen does not call firstRect when unmarked");

        // Active composition with markedRange = {5, 3} and selection at offset 2 -> queries {7, 0}
        client->marked = NSMakeRange(5, 3);
        [ctx updateComposition: @"abc" selection: NSMakeRange(2, 0)];
        client->firstRectCalls = 0;
        r = [ctx candidateRectOnScreen];
        report(client->firstRectCalls == 1, "candidateRectOnScreen queries client once when marked");
        report(NSEqualRects(r, client->rectToReturn), "candidateRectOnScreen returns client rect when marked");
        report(client->lastRange.location == 7 && client->lastRange.length == 0,
               "candidateRectOnScreen queries markedRange.location + caretOffset");
        report(client->lastActualWasNonNull, "candidateRectOnScreen passes non-NULL actualRange");

        // Marked flag set but markedRange is NSNotFound: must not overflow NSNotFound + caretOffset
        client->marked = NSMakeRange(NSNotFound, 3);
        client->firstRectCalls = 0;
        r = [ctx candidateRectOnScreen];
        report(NSEqualRects(r, NSZeroRect), "candidateRectOnScreen returns NSZeroRect on NSNotFound markedRange");
        report(client->firstRectCalls == 0, "candidateRectOnScreen skips client on NSNotFound markedRange");

        // markedRange near NSNotFound where location + caretOffset would reach/exceed NSNotFound
        client->marked = NSMakeRange(NSNotFound - 1, 3);
        client->firstRectCalls = 0;
        r = [ctx candidateRectOnScreen];
        report(NSEqualRects(r, NSZeroRect), "candidateRectOnScreen returns NSZeroRect on location + caretOffset overflow");
        report(client->firstRectCalls == 0, "candidateRectOnScreen skips client on location + caretOffset overflow");

        // Caret offset beyond markedRange.length is clamped to markedRange.length
        client->marked = NSMakeRange(5, 1);
        client->firstRectCalls = 0;
        r = [ctx candidateRectOnScreen];
        report(client->firstRectCalls == 1, "candidateRectOnScreen queries client when clamping caretOffset");
        report(client->lastRange.location == 6 && client->lastRange.length == 0,
               "candidateRectOnScreen clamps caretOffset to markedRange.length");
    } else {
        printf("SKIP: backend input-method SPI not present on this platform\n");
    }

    [window close];
    [client release];
    [window release];
    [pool drain];
    return failures == 0 ? 0 : 1;
}
