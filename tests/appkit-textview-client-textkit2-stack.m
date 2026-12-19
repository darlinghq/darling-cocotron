/*
 * A text view made with -initWithFrame:textContainer: on a TextKit 2 stack that a client built (a content storage, a text
 * layout manager and a container the layout manager works on, as Apple Notes builds its editor) uses that stack: its
 * textLayoutManager, textContentStorage and textContainer are the client's, its textStorage is the content storage's, and
 * it follows the content storage when the client gives it another storage, so typing reaches the client's storage. A
 * container without a text layout manager makes a TextKit 1 view as before. Before, the view took the storage of the
 * container's -layoutManager (nil for a container that answers none), so it had no text storage and no TextKit 2 objects.
 *
 * Shapes and results: macOS 26.1 black-box probe P37, cases 3 (empty content storage) and 4 (a storage already set),
 * and probe P43 (moving the layout manager between content storages via removeTextLayoutManager:, addTextLayoutManager:
 * and replaceTextContentManager:, plus empty string when textStorage is nil).
 * Darling's own choices, not probed on macOS: the notes shape (a container subclass whose -layoutManager is nil, observed
 * with KVO), a nil storage on the content storage, setTextContainer: with a container without a layout manager, the
 * view's -layoutManager when the container answers none, releasing the content storage while the view holds the layout
 * manager, moving to a plain NSTextContentManager, and direct addTextLayoutManager: across content storages.
 *
 * The cases need -[NSTextContainer textLayoutManager] (UIFoundation); without it they print SKIP.
 */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
}

// A container that answers no layout manager, as the one Notes makes, with a KVO observer on it.
@interface NotesContainer : NSTextContainer
@end
@implementation NotesContainer
- (NSLayoutManager *)layoutManager { return nil; }
@end

@interface Observer : NSObject {
@public
    int textDidChangeCount;
}
- (void)textDidChange:(NSNotification *)note;
@end
@implementation Observer
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {}
- (void)textDidChange:(NSNotification *)note { textDidChangeCount++; }
@end

// Set on a storage (as an associated object) to learn when the storage is deallocated.
static int storagesFreed;
@interface FreedFlag : NSObject
@end
@implementation FreedFlag
- (void)dealloc { storagesFreed++; [super dealloc]; }
@end
static const char flagKey;

// Storages freed since `before` is `delta`. Each step that frees a storage runs in its own autorelease pool: a getter on the
// way (-[NSLayoutManager textStorage] returns the storage retained and autoreleased) would otherwise keep it alive to the
// end of main's pool and look like a leak.
static void expectFreed(int before, int delta, const char *what)
{
    int freed = storagesFreed - before;
    if (freed != delta)
        printf("     storages freed since the start of the case: %d, expected %d\n", freed, delta);
    expect(freed == delta, what);
}

static NSTextStorage *newStorage(NSString *string)
{
    NSTextStorage *storage = [[NSTextStorage alloc] initWithString:string];
    FreedFlag *flag = [[FreedFlag alloc] init];
    objc_setAssociatedObject(storage, &flagKey, flag, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [flag release];
    return storage;
}

static void typeInto(NSTextView *view)
{
    [view setEditable:YES];
    [view setSelectedRange:NSMakeRange(3, 0)];
    [view insertText:@"x" replacementRange:NSMakeRange(NSNotFound, 0)];
}

static void checkStack(const char *tag, Class containerClass, BOOL preset, BOOL observed)
{
    char what[200];
#define EXPECT(ok, ...) do { snprintf(what, sizeof what, "%s: " __VA_ARGS__, tag); expect(ok, what); } while (0)
    NSTextContentStorage *content = [[[NSTextContentStorage alloc] init] autorelease];
    NSTextStorage *presetStorage = nil;
    if (preset) {
        presetStorage = newStorage(@"pre");
        [content setTextStorage:presetStorage];
        [presetStorage release]; // the content storage holds it
    }
    NSTextLayoutManager *layout = [[[NSTextLayoutManager alloc] init] autorelease];
    [content addTextLayoutManager:layout];
    NSTextContainer *container = [[[containerClass alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    Observer *observer = [[[Observer alloc] init] autorelease];
    if (observed)
        [container addObserver:observer forKeyPath:@"lineFragmentPadding" options:0 context:NULL];
    [layout setTextContainer:container];

    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:container];
    EXPECT([view textLayoutManager] == layout, "the view's text layout manager is the client's");
    EXPECT([view textContentStorage] == content, "the view's content storage is the client's");
    EXPECT([view textContainer] == container, "the view's container is the client's");
    EXPECT([view textStorage] == [content textStorage], "the view's text storage is the content storage's");
    if (preset) {
        EXPECT([view textStorage] == presetStorage, "the storage set before the view exists is the view's");
        EXPECT([[view string] isEqualToString:@"pre"], "and its text is the view's string");
    }
    EXPECT([view layoutManager] != nil, "the view has a layout manager");

    // The client gives the content storage another storage: the view follows (P37: tv.textStorage==S).
    NSTextStorage *storage = newStorage(@"abc");
    [content setTextStorage:storage];
    EXPECT([view textStorage] == storage, "the view follows the content storage's new storage");
    EXPECT([[view string] isEqualToString:@"abc"], "and shows its text");
    EXPECT([view textStorage] == storage && [content textStorage] == storage, "reading the view's storage keeps the content storage's");
    EXPECT([view textLayoutManager] == layout, "the text layout manager is still the client's");

    // Typing reaches the client's storage (P37: 'abcx', selection {4, 0}, then 'abcxy').
    typeInto(view);
    EXPECT([[storage string] isEqualToString:@"abcx"], "insertText:replacementRange: writes into the client's storage");
    EXPECT(NSEqualRanges([view selectedRange], NSMakeRange(4, 0)), "the insertion point is after the typed text");
    [view insertText:@"y"];
    EXPECT([[storage string] isEqualToString:@"abcxy"], "insertText: writes into the client's storage");

    // A window gives the view a place on the screen: the character under a point near the top left is found.
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                      backing:NSBackingStoreBuffered defer:YES];
    [[window contentView] addSubview:view];
    [view setFrame:NSMakeRect(0, 0, 300, 200)];
    NSPoint onScreen = [window convertBaseToScreen:[view convertPoint:NSMakePoint(8, 8) toView:nil]];
    NSUInteger index = [view characterIndexForPoint:onScreen];
    EXPECT(index != NSNotFound && index <= [storage length], "characterIndexForPoint: finds a character");

    // Darling's choice: a storage the client takes away leaves the view without text; drawing and typing do not crash.
    [content setTextStorage:nil];
    EXPECT([view textStorage] == nil, "the view has no storage when the content storage has none");
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:[view bounds]];
    [view cacheDisplayInRect:[view bounds] toBitmapImageRep:rep];
    observer->textDidChangeCount = 0;
    [[NSNotificationCenter defaultCenter] addObserver:observer
                                             selector:@selector(textDidChange:)
                                                 name:NSTextDidChangeNotification
                                               object:view];
    [view insertText:@"z"];
    EXPECT(NSEqualRanges([view selectedRange], NSMakeRange(0, 0)), "insertText: without a storage keeps selectedRange at {0, 0}");
    [view insertText:@"z" replacementRange:NSMakeRange(NSNotFound, 0)];
    EXPECT(NSEqualRanges([view selectedRange], NSMakeRange(0, 0)), "insertText:replacementRange: (NSNotFound) without a storage keeps selectedRange at {0, 0}");
    [view insertText:@"z" replacementRange:NSMakeRange(0, 0)];
    EXPECT(NSEqualRanges([view selectedRange], NSMakeRange(0, 0)), "insertText:replacementRange: ({0, 0}) without a storage keeps selectedRange at {0, 0}");
    [view setMarkedText:@"m" selectedRange:NSMakeRange(0, 1) replacementRange:NSMakeRange(NSNotFound, 0)];
    EXPECT(![view hasMarkedText], "setMarkedText: without a storage leaves hasMarkedText NO");
    EXPECT(NSEqualRanges([view selectedRange], NSMakeRange(0, 0)), "setMarkedText: without a storage keeps selectedRange at {0, 0}");
    [[NSNotificationCenter defaultCenter] removeObserver:observer name:NSTextDidChangeNotification object:view];
    EXPECT(observer->textDidChangeCount == 0, "editing without a storage posts no NSTextDidChangeNotification");
    EXPECT(YES, "drawing and typing without a storage do not crash");
    EXPECT([[storage string] isEqualToString:@"abcxy"], "and do not reach the old storage");

    [view removeFromSuperview];
    [window release];
    if (observed)
        [container removeObserver:observer forKeyPath:@"lineFragmentPadding"];
    [view release];
    [storage release];
#undef EXPECT
}

// The view keeps the storage it follows, whatever the client does with it, and lets go of it.
static void checkStorageLifetime(void)
{
    NSTextContentStorage *content = [[[NSTextContentStorage alloc] init] autorelease];
    NSTextLayoutManager *layout = [[[NSTextLayoutManager alloc] init] autorelease];
    [content addTextLayoutManager:layout];
    NSTextContainer *container = [[[NotesContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    [layout setTextContainer:container];
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:container];

    int before = storagesFreed;
    @autoreleasepool {
        NSTextStorage *first = newStorage(@"first");
        [content setTextStorage:first];
        [first release]; // the client lets go; the content storage and the view hold it
    }
    @autoreleasepool {
        expect([[view string] isEqualToString:@"first"], "a storage the client released is still the view's text");
    }
    @autoreleasepool {
        NSTextStorage *second = newStorage(@"second");
        [content setTextStorage:second];
        [second release];
        expect([[view string] isEqualToString:@"second"], "the view follows the second storage");
    }
    expectFreed(before, 1, "the first storage is freed once the content storage and the view let go of it");
    @autoreleasepool {
        [content setTextStorage:nil];
    }
    expectFreed(before, 2, "the view lets go of a storage the content storage gave up");

    // A view that is released lets go of its storage.
    @autoreleasepool {
        NSTextStorage *third = newStorage(@"third");
        [content setTextStorage:third];
        [third release];
    }
    @autoreleasepool {
        [view release];
    }
    expectFreed(before, 2, "the content storage still holds the storage after the view is gone");
    @autoreleasepool {
        [content setTextStorage:nil];
    }
    expectFreed(before, 3, "the view did not keep the storage after it was released");
}

// What the view retains is its own: the content storage can drop a storage without telling the view (the container no
// longer names it), and the view's text is still there; it is freed with the view.
static void checkRetainedStorage(void)
{
    NSTextContentStorage *content = [[[NSTextContentStorage alloc] init] autorelease];
    NSTextLayoutManager *layout = [[[NSTextLayoutManager alloc] init] autorelease];
    [content addTextLayoutManager:layout];
    NSTextContainer *container = [[[NotesContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    [layout setTextContainer:container];
    int before = storagesFreed;
    NSTextView *view;
    @autoreleasepool {
        NSTextStorage *held = newStorage(@"held");
        [content setTextStorage:held];
        [held release];
        view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:container];
        [container setTextView:nil];
        NSTextStorage *other = newStorage(@"other");
        [content setTextStorage:other];
        [other release];
    }
    expectFreed(before, 0, "the view keeps the storage the content storage dropped");
    if (storagesFreed == before) {
        @autoreleasepool {
            expect([[view string] isEqualToString:@"held"], "and still reads it");
        }
    }
    @autoreleasepool {
        [view release];
    }
    expectFreed(before, 1, "the storage is freed with the view");
    @autoreleasepool {
        [content setTextStorage:nil];
    }
}

// A client stack adopted by -setTextContainer:, on a TextKit 1 view and on a view made for TextKit 2.
static void checkSetTextContainer(void)
{
    NSTextContentStorage *content = [[[NSTextContentStorage alloc] init] autorelease];
    NSTextLayoutManager *layout = [[[NSTextLayoutManager alloc] init] autorelease];
    [content addTextLayoutManager:layout];
    NSTextContainer *container = [[[NotesContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    [layout setTextContainer:container];
    NSTextStorage *storage = newStorage(@"set");
    [content setTextStorage:storage];
    [storage release];

    NSTextView *plain = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
    expect([plain textLayoutManager] == nil, "setTextContainer: a TextKit 1 view starts without a text layout manager");
    [plain setTextContainer:container];
    [container setTextView:plain];
    expect([plain textLayoutManager] == layout && [plain textContentStorage] == content, "setTextContainer: adopts the client's layout manager and content storage");
    expect([plain textStorage] == storage && [[plain string] isEqualToString:@"set"], "setTextContainer: takes the content storage's storage");
    NSTextStorage *next = newStorage(@"next");
    [content setTextStorage:next];
    expect([plain textStorage] == next, "setTextContainer: the view follows the content storage");
    [plain setTextContainer:[[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease]];
    expect([plain textLayoutManager] == nil, "setTextContainer: a container without a layout manager ends it");
    [content setTextStorage:nil];
    [next release];

    // A view made for TextKit 2 gives up its own objects for the client's, and does not make them again after it leaves.
    NSTextView *factory = [NSTextView textViewUsingTextLayoutManager:YES];
    NSTextLayoutManager *own = [factory textLayoutManager];
    expect(own != nil && own != layout, "a view made for TextKit 2 starts with its own layout manager");
    [factory setTextContainer:container];
    expect([factory textLayoutManager] == layout, "it adopts the client's layout manager");
    NSTextContainer *bare = [[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    [factory setTextContainer:bare];
    expect([factory textLayoutManager] == nil && [factory textContentStorage] == nil, "and has none after it leaves, not its own again");
}

// A container without a text layout manager makes (or leaves the view as) a TextKit 1 view.
static void checkBareContainer(void)
{
    NSTextStorage *bareStorage = [[[NSTextStorage alloc] initWithString:@"bare"] autorelease];
    NSLayoutManager *bareLayout = [[[NSLayoutManager alloc] init] autorelease];
    [bareStorage addLayoutManager:bareLayout];
    NSTextContainer *bare = [[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    [bareLayout addTextContainer:bare];
    NSTextView *view = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:bare] autorelease];
    expect([view textLayoutManager] == nil && [view textContentStorage] == nil, "a bare container makes a TextKit 1 view");
    expect([view textStorage] == bareStorage && [view layoutManager] == bareLayout, "with the container's layout manager and storage");
    [view setEditable:YES];
    [view setSelectedRange:NSMakeRange(4, 0)];
    [view insertText:@"!" replacementRange:NSMakeRange(NSNotFound, 0)];
    expect([[bareStorage string] isEqualToString:@"bare!"], "and typing reaches that storage");

    if (![NSTextContainer instancesRespondToSelector:@selector(textLayoutManager)])
        return;
    // Leaving client mode (Darling's choice): the view goes back to TextKit 1 on the bare container.
    NSTextContentStorage *content = [[[NSTextContentStorage alloc] init] autorelease];
    NSTextLayoutManager *layout = [[[NSTextLayoutManager alloc] init] autorelease];
    [content addTextLayoutManager:layout];
    NSTextContainer *container = [[[NotesContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    [layout setTextContainer:container];
    NSTextView *clientView;
    int before = storagesFreed;
    @autoreleasepool {
        NSTextStorage *client = newStorage(@"client");
        [content setTextStorage:client];
        [client release];
        clientView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:container];
    }
    expect([clientView textLayoutManager] == layout, "the view starts on the client's stack");
    @autoreleasepool {
        [clientView setTextContainer:bare];
        [bare setTextView:clientView];
    }
    expect([clientView textLayoutManager] == nil && [clientView textContentStorage] == nil, "leaving: no text layout manager and no content storage");
    expect([clientView textStorage] == bareStorage && [clientView layoutManager] == bareLayout, "leaving: the bare container's storage and layout manager");
    expectFreed(before, 0, "leaving: the content storage still holds the client's storage");
    // The old stack no longer reaches the view (Darling's choice).
    @autoreleasepool {
        NSTextStorage *later = newStorage(@"q");
        [content setTextStorage:later];
        [later release];
    }
    expect([clientView textStorage] == bareStorage, "leaving: a new storage in the old content storage does not reach the view");
    expectFreed(before, 1, "leaving: the view let go of the client's storage");
    @autoreleasepool {
        [content setTextStorage:nil];
    }
    expectFreed(before, 2, "leaving: the old content storage let go of the new one");
    [clientView release];
}

// Moving the layout manager across content storages (Notes note switch: macOS 26.1 probe P43).
static void checkSwitchContentStorage(void)
{
    NSTextContentStorage *a = [[NSTextContentStorage alloc] init];
    NSTextContentStorage *b = [[NSTextContentStorage alloc] init];
    NSTextContentStorage *c = [[NSTextContentStorage alloc] init];
    NSTextLayoutManager *tlm = [[NSTextLayoutManager alloc] init];
    NSTextContainer *container = [[NotesContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)];
    Observer *observer = [[Observer alloc] init];
    [container addObserver:observer forKeyPath:@"lineFragmentPadding" options:0 context:NULL];

    int before = storagesFreed;
    NSTextView *view = nil;
    @autoreleasepool {
        NSTextStorage *s1 = newStorage(@"abc");
        [a setTextStorage:s1];
        [s1 release];
        [a addTextLayoutManager:tlm];
        [tlm setTextContainer:container];
        view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:container];
        expect([view textLayoutManager] == tlm, "P43 A1: view.textLayoutManager == tlm");
        expect([view textContentStorage] == a, "P43 A2: view.textContentStorage == a");
        expect([view textStorage] == s1, "P43 A3: view.textStorage == s1");
        expect([[view string] isEqualToString:@"abc"], "P43 A3: view.string == abc");
    }

    @autoreleasepool {
        [a removeTextLayoutManager:tlm];
        expect([tlm textContentManager] == nil, "P43 B1: remove clears tlm.textContentManager");
        expect([view textLayoutManager] == tlm, "P43 B2: remove keeps view.textLayoutManager");
        expect([view textContentStorage] == nil, "P43 B2: remove clears view.textContentStorage");
        expect([view textStorage] == nil, "P43 B2: remove clears view.textStorage");
        expect([view string] != nil && [[view string] isEqualToString:@""], "P43 B2: remove leaves view.string empty");
        [a setTextStorage:nil];
    }
    expectFreed(before, 1, "P43 B2: view released s1 when tlm was removed from a");

    // Re-attach to a with s1b, then move to b with s2 so typing checks both s2 mutated and s1b untouched.
    NSTextStorage *s1b = newStorage(@"abc");
    NSTextStorage *s2 = newStorage(@"xyz");
    @autoreleasepool {
        [a setTextStorage:s1b];
        [a addTextLayoutManager:tlm];
        [a removeTextLayoutManager:tlm];
        [b setTextStorage:s2];
        [b addTextLayoutManager:tlm];
        expect([tlm textContentManager] == b, "P43 C1: add sets tlm.textContentManager to b");
        expect([view textLayoutManager] == tlm, "P43 C2: add keeps view.textLayoutManager");
        expect([view textContentStorage] == b, "P43 C3: add updates view.textContentStorage to b");
        expect([view textStorage] == s2, "P43 C4: add updates view.textStorage to s2");
        expect([[view string] isEqualToString:@"xyz"], "P43 C5: add updates view.string to xyz");

        [view setEditable:YES];
        [view setSelectedRange:NSMakeRange(3, 0)];
        [view insertText:@"!" replacementRange:NSMakeRange(NSNotFound, 0)];
        expect([[s2 string] isEqualToString:@"xyz!"], "P43 C6: insertText writes into s2");
        expect([[s1b string] isEqualToString:@"abc"], "P43 C6: old storage s1b is untouched");
    }

    @autoreleasepool {
        NSTextStorage *s3 = newStorage(@"q");
        [c setTextStorage:s3];
        [s3 release];
        [tlm replaceTextContentManager:c];
        expect([tlm textContentManager] == c, "P43 D1: replaceTextContentManager sets tlm.textContentManager to c");
        expect([view textContentStorage] == c, "P43 D1: replaceTextContentManager updates view.textContentStorage to c");
        expect([view textStorage] == s3, "P43 D1: replaceTextContentManager updates view.textStorage to s3");
        expect([[view string] isEqualToString:@"q"], "P43 D2: replaceTextContentManager updates view.string to q");

        // Darling's choice: direct addTextLayoutManager: while still attached to b moves cleanly and clamps selection.
        [b addTextLayoutManager:tlm];
        [view setSelectedRange:NSMakeRange(4, 0)];
        [c addTextLayoutManager:tlm];
        expect([tlm textContentManager] == c && [[b textLayoutManagers] indexOfObjectIdenticalTo:tlm] == NSNotFound,
               "Darling's choice: direct addTextLayoutManager: detaches tlm from b");
        expect([view textContentStorage] == c && [view textStorage] == s3 && [[view string] isEqualToString:@"q"],
               "Darling's choice: direct addTextLayoutManager: moves view to c and s3");
        expect([view selectedRange].location <= 1 && [view selectedRange].length == 0,
               "Darling's choice: direct addTextLayoutManager: clamps selection to shorter storage");
    }

    int beforeC = storagesFreed;
    @autoreleasepool {
        [c release];
        c = nil;
    }
    expectFreed(beforeC, 1, "Darling's choice: releasing c while view holds tlm frees s3");
    @autoreleasepool {
        expect([tlm textContentManager] == nil, "Darling's choice: releasing c clears tlm.textContentManager");
        expect([view textContentStorage] == nil, "Darling's choice: releasing c clears view.textContentStorage");
        expect([view textStorage] == nil, "Darling's choice: releasing c clears view.textStorage");
        expect([view string] != nil && [[view string] isEqualToString:@""], "Darling's choice: releasing c leaves view.string empty");

        // Darling's choice: moving to a plain NSTextContentManager (not an NSTextContentStorage) clears view storage.
        [b addTextLayoutManager:tlm];
        NSTextContentManager *plain = [[NSTextContentManager alloc] init];
        [plain addTextLayoutManager:tlm];
        expect([tlm textContentManager] == plain, "Darling's choice: plain NSTextContentManager sets tlm.textContentManager");
        expect([view textContentStorage] == nil && [view textStorage] == nil,
               "Darling's choice: plain NSTextContentManager clears view.textContentStorage and view.textStorage");
        expect([view string] != nil && [[view string] isEqualToString:@""],
               "Darling's choice: plain NSTextContentManager leaves view.string empty");
        [plain release];
    }

    [container removeObserver:observer forKeyPath:@"lineFragmentPadding"];
    [view release];
    [observer release];
    [container release];
    [tlm release];
    [s2 release];
    [b release];
    [s1b release];
    [a release];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        checkBareContainer();
        if (![NSTextContainer instancesRespondToSelector:@selector(textLayoutManager)]) {
            puts("SKIP client stack cases: NSTextContainer has no -textLayoutManager");
        } else {
            checkStack("P37 case 3 (plain container)", [NSTextContainer class], NO, NO);
            checkStack("P37 case 4 (storage preset)", [NSTextContainer class], YES, NO);
            checkStack("notes shape (no -layoutManager, KVO)", [NotesContainer class], NO, YES);
            checkStack("notes shape with a preset storage", [NotesContainer class], YES, YES);
            checkStorageLifetime();
            checkRetainedStorage();
            checkSetTextContainer();
            checkSwitchContentStorage();
        }
    }
    printf(failures ? "%d failures\n" : "all passed\n", failures);
    return failures ? 1 : 0;
}
