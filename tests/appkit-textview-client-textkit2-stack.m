/*
 * A text view made with -initWithFrame:textContainer: on a TextKit 2 stack that a client built (a content storage, a text
 * layout manager and a container the layout manager works on, as Apple Notes builds its editor) uses that stack: its
 * textLayoutManager, textContentStorage and textContainer are the client's, its textStorage is the content storage's, and
 * it follows the content storage when the client gives it another storage, so typing reaches the client's storage. A
 * container without a text layout manager makes a TextKit 1 view as before. Before, the view took the storage of the
 * container's -layoutManager (nil for a container that answers none), so it had no text storage and no TextKit 2 objects.
 *
 * Shapes and results: macOS 26.1 black-box probe P37, cases 3 (empty content storage) and 4 (a storage already set).
 * Darling's own choices, not probed on macOS: the notes shape (a container subclass whose -layoutManager is nil, observed
 * with KVO), a nil storage on the content storage, setTextContainer: with a container without a layout manager, and the
 * view's -layoutManager when the container answers none.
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

@interface Observer : NSObject
@end
@implementation Observer
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {}
@end

// Set on a storage (as an associated object) to learn when the storage is deallocated.
static int storagesFreed;
@interface FreedFlag : NSObject
@end
@implementation FreedFlag
- (void)dealloc { storagesFreed++; [super dealloc]; }
@end
static const char flagKey;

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
    [view insertText:@"z"];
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
    NSTextStorage *first = newStorage(@"first");
    [content setTextStorage:first];
    [first release]; // the client lets go; the content storage and the view hold it
    expect([[view string] isEqualToString:@"first"], "a storage the client released is still the view's text");
    NSTextStorage *second = newStorage(@"second");
    [content setTextStorage:second];
    [second release];
    expect([[view string] isEqualToString:@"second"], "the view follows the second storage");
    expect(storagesFreed == before + 1, "the first storage is freed once the content storage and the view let go of it");
    [content setTextStorage:nil];
    expect(storagesFreed == before + 2, "the view lets go of a storage the content storage gave up");

    // A view that is released lets go of its storage.
    NSTextStorage *third = newStorage(@"third");
    [content setTextStorage:third];
    [third release];
    [view release];
    expect(storagesFreed == before + 2, "the content storage still holds the storage after the view is gone");
    [content setTextStorage:nil];
    expect(storagesFreed == before + 3, "the view did not keep the storage after it was released");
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
    NSTextStorage *client = newStorage(@"client");
    [content setTextStorage:client];
    [client release];
    NSTextView *clientView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:container];
    expect([clientView textLayoutManager] == layout, "the view starts on the client's stack");
    int before = storagesFreed;
    [clientView setTextContainer:bare];
    expect([clientView textLayoutManager] == nil && [clientView textContentStorage] == nil, "leaving: no text layout manager and no content storage");
    expect([clientView textStorage] == bareStorage && [clientView layoutManager] == bareLayout, "leaving: the bare container's storage and layout manager");
    [content setTextStorage:nil];
    expect(storagesFreed == before + 1, "leaving: the view let go of the client's storage");
    [clientView release];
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
        }
    }
    printf(failures ? "%d failures\n" : "all passed\n", failures);
    return failures ? 1 : 0;
}
