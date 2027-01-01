// CFLAGS: -framework Foundation -framework AppKit
/*
 * A TextKit 2 text view does not send -layoutManager to its text container: Apple Notes' container
 * forbids it. A container in a TextKit 1 stack is still asked, and lays the text out.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
}

// -setLayoutManager: calls on the container are printed, not asserted: Darling's UIFoundation makes them, macOS does not.
static int calls, sets, replaces;
static id asked;

@interface ForbiddingContainer : NSTextContainer
@end
@implementation ForbiddingContainer
- (NSLayoutManager *)layoutManager { calls++; asked = self; return nil; }
- (void)setLayoutManager:(NSLayoutManager *)manager { sets++; [super setLayoutManager:manager]; }
- (void)replaceLayoutManager:(NSLayoutManager *)manager { replaces++; [super replaceLayoutManager:manager]; }
@end

@interface CountingContainer : NSTextContainer
@end
@implementation CountingContainer
- (NSLayoutManager *)layoutManager { calls++; return [super layoutManager]; }
- (void)setLayoutManager:(NSLayoutManager *)manager { sets++; [super setLayoutManager:manager]; }
- (void)replaceLayoutManager:(NSLayoutManager *)manager { replaces++; [super replaceLayoutManager:manager]; }
@end

static void report(const char *tag, const char *name)
{
    printf("count %s %s: %d, set %d, replace %d\n", tag, name, calls, sets, replaces);
    calls = sets = replaces = 0;
}

static void step(const char *tag, const char *name)
{
    char what[128];
    snprintf(what, sizeof what, "%s: %s sends no -layoutManager to the container", tag, name);
    if (tag[2] == '2')
        expect(calls == 0, what);
    report(tag, name);
}

static void exercise(const char *tag, NSTextView *view)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:NO];
    [window setReleasedWhenClosed:NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
    [scroll setHasVerticalScroller:YES];
    [view setVerticallyResizable:YES];
    [view setMaxSize:NSMakeSize(1e7, 1e7)];
    [view setAutoresizingMask:NSViewWidthSizable];
    calls = 0;
    [scroll setDocumentView:view];
    [[window contentView] addSubview:scroll];
    step(tag, "into scroll view");
    [scroll tile];
    [scroll setFrame:NSMakeRect(0, 0, 260, 160)];
    [scroll tile];
    step(tag, "tile");
    [view sizeToFit];
    step(tag, "sizeToFit");
    NSMutableString *text = [NSMutableString string];
    for (int i = 0; i < 40; i++)
        [text appendFormat:@"line %d\n", i];
    [view setString:text];
    [view sizeToFit];
    step(tag, "set text");
    [window makeFirstResponder:view];
    [view setSelectedRange:NSMakeRange(2, 9)];
    [view setSelectedRange:NSMakeRange(3, 0)];
    step(tag, "select");
    [view insertText:@"x" replacementRange:NSMakeRange(NSNotFound, 0)];
    [view moveDown:nil];
    [view moveToEndOfLine:nil];
    [view scrollRangeToVisible:[view selectedRange]];
    step(tag, "type and move");
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:[view visibleRect]];
    [view cacheDisplayInRect:[view visibleRect] toBitmapImageRep:rep];
    step(tag, "draw");
    [view drawInsertionPointInRect:NSMakeRect(5, 0, 1, 14) color:[NSColor blackColor] turnedOn:YES];
    [view characterIndexForInsertionAtPoint:NSMakePoint(10, 10)];
    step(tag, "insertion point");
    [view setTextContainerInset:NSMakeSize(3, 3)];
    step(tag, "inset");
    expect([view frame].size.height > 300, "the view grew to hold the text");
    [window close];
}

static NSTextContainer *textKit2ContainerOfClass(Class class)
{
    NSTextContentStorage *content = [[NSTextContentStorage alloc] init];
    NSTextLayoutManager *layout = [[NSTextLayoutManager alloc] init];
    NSTextContainer *container = [[class alloc] initWithContainerSize:NSMakeSize(300, 1e7)];
    [container setWidthTracksTextView:YES];
    calls = sets = replaces = 0;
    [content addTextLayoutManager:layout];
    [layout setTextContainer:container];
    report("TK2", "build stack");
    return container;
}

static NSTextContainer *textKit2Container(void)
{
    return textKit2ContainerOfClass([ForbiddingContainer class]);
}

static NSTextView *textViewOn(NSTextContainer *container)
{
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:container];
    [view setMaxSize:NSMakeSize(1e7, 1e7)];
    [view setVerticallyResizable:YES];
    return view;
}

static NSString *longText(void)
{
    NSMutableString *text = [NSMutableString string];
    for (int i = 0; i < 40; i++)
        [text appendFormat:@"line %d\n", i];
    return text;
}

// Whether the view draws any dark pixel near its top left corner.
static BOOL drawsText(NSTextView *view)
{
    NSRect rect = NSMakeRect(0, 0, 100, 60);
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:rect];
    [view cacheDisplayInRect:rect toBitmapImageRep:rep];
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
        for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
            NSColor *color = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
            if ([color alphaComponent] > 0.5 && [color redComponent] < 0.5)
                return YES;
        }
    return NO;
}

// The client moves the container of its TextKit 2 view to a layout manager of its own.
static void checkMoved(BOOL replace)
{
    const char *name = replace ? "replaceLayoutManager:" : "addTextContainer:";
    NSTextContainer *container = textKit2ContainerOfClass([CountingContainer class]);
    NSTextView *view = textViewOn(container);
    NSTextStorage *clients = [view textStorage];
    NSTextContentStorage *content = (NSTextContentStorage *) [[container textLayoutManager] textContentManager];
    NSTextStorage *storage = [[NSTextStorage alloc] init];
    NSLayoutManager *layout = [[NSLayoutManager alloc] init];
    calls = sets = replaces = 0;
    if (replace) {
        [container replaceLayoutManager:layout];
    } else {
        [storage addLayoutManager:layout];
        [layout addTextContainer:container];
    }
    report("TK2", name);
    [view setString:longText()];
    [view sizeToFit];
    report("TK2", "text after it");
    printf("after %s text layout manager %d, storage is the client's %d, the new one %d, height %g\n", name,
           [view textLayoutManager] != nil, [view textStorage] == clients, [view textStorage] == storage,
           [view frame].size.height);
    expect([view layoutManager] == layout, "the view's layout manager is the one the client moved to");
    expect([view frame].size.height > 300, "and the view is sized from it");
    expect([view textLayoutManager] == nil, "the view leaves TextKit 2");
    NSTextStorage *moved = replace ? clients : storage;
    [view setBackgroundColor:[NSColor whiteColor]];
    [view setTextColor:[NSColor blackColor]];
    expect([view textStorage] == moved && drawsText(view), "the view draws the text of the storage it moved to");
    [view replaceTextContainer:[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(300, 1e7)]];
    printf("after %s and replaceTextContainer: manager %d, same storage %d, draws %d\n", name, [view textLayoutManager] != nil,
           [view textStorage] == moved, drawsText(view));
    expect([view textLayoutManager] == nil && [view textStorage] == moved && drawsText(view),
           "replaceTextContainer: after the move keeps the new text");
    NSTextStorage *later = [[NSTextStorage alloc] initWithString:@"later"];
    [content setTextStorage:later];
    printf("after %s and a new storage in the old content storage: view has it %d\n", name, [view textStorage] == later);
    expect([view textStorage] == moved, "the old content storage no longer reaches the view");
}

// A TextKit 2 view takes another container, bare or of another stack: it keeps its text layout manager.
static void checkReplaceWith(NSTextContainer *replaced, const char *name)
{
    NSTextContainer *old = textKit2Container();
    NSTextLayoutManager *manager = [old textLayoutManager];
    NSTextView *view = textViewOn(old);
    asked = nil;
    calls = sets = replaces = 0;
    [view replaceTextContainer:replaced];
    [view sizeToFit];
    printf("replaceTextContainer: %s: asked the new one %d, container is new %d, manager %d, the view's old one %d, "
           "its container is new %d\n",
           name, asked == replaced, [view textContainer] == replaced, [view textLayoutManager] != nil,
           [view textLayoutManager] == manager, [manager textContainer] == replaced);
    expect(asked != replaced, "replaceTextContainer: does not ask the new container");
    expect([view textContainer] == replaced, "replaceTextContainer: the view has the new container");
    expect([view textLayoutManager] == manager && [manager textContainer] == replaced,
           "replaceTextContainer: the view's text layout manager takes the new container");
    // macOS asks the old container once here, so no count is demanded.
    report("TK2", "replaceTextContainer:");
}

// A TextKit 1 view takes a TextKit 2 container.
static void checkReplaceWithTextKit2(void)
{
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
    [view setMaxSize:NSMakeSize(1e7, 1e7)];
    [view setVerticallyResizable:YES];
    NSTextStorage *storage = [[view textStorage] retain];
    NSLayoutManager *layout = [[view layoutManager] retain];
    NSTextContainer *container = textKit2ContainerOfClass([CountingContainer class]);
    NSTextLayoutManager *client = [container textLayoutManager];
    [view replaceTextContainer:container];
    report("TK2", "replaceTextContainer: on a TK1 view");
    NSMutableString *text = [NSMutableString string];
    for (int i = 0; i < 200; i++)
        [text appendString:@"word "];
    [view setString:text];
    [view sizeToFit];
    CGFloat wide = [view frame].size.height;
    [view setFrameSize:NSMakeSize(60, wide)];
    [view sizeToFit];
    report("TK2", "width change");
    BOOL inOld = [[layout textContainers] indexOfObjectIdenticalTo:container] != NSNotFound;
    printf("TK1 view given a TK2 container: text layout manager %d, its stack's %d, in the old TK1 manager %d, "
           "height %g then %g\n", [view textLayoutManager] != nil, [view textLayoutManager] == client, inOld, wide,
           [view frame].size.height);
    expect([view textContainer] == container && [view textLayoutManager] == nil && [view textStorage] == storage,
           "a TK1 view given a TextKit 2 container stays on TextKit 1");
    expect(inOld, "the container is put in the view's layout manager");
    expect([view frame].size.height > wide, "a width change reaches that layout manager");
    [layout release];
    [storage release];
}

static NSTextContainer *textKit1Container(void)
{
    NSTextStorage *storage = [[NSTextStorage alloc] init];
    NSLayoutManager *layout = [[NSLayoutManager alloc] init];
    NSTextContainer *container = [[CountingContainer alloc] initWithContainerSize:NSMakeSize(300, 1e7)];
    [container setWidthTracksTextView:YES];
    [storage addLayoutManager:layout];
    [layout addTextContainer:container];
    calls = 0;
    return container;
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (![NSTextContainer instancesRespondToSelector:@selector(textLayoutManager)]) {
            puts("SKIP: NSTextContainer has no -textLayoutManager");
            return 0;
        }
        NSTextContainer *first = textKit2Container();
        NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:first];
        step("TK2", "init");
        exercise("TK2", view);

        NSTextContainer *set = textKit2Container();
        [view setTextContainer:set];
        [view sizeToFit];
        step("TK2", "setTextContainer:");
        expect([view textLayoutManager] == [set textLayoutManager], "setTextContainer: the view is on the new stack");

        checkReplaceWith(textKit2Container(), "another stack's");
        checkReplaceWith([[ForbiddingContainer alloc] initWithContainerSize:NSMakeSize(300, 1e7)], "a bare one");

        NSTextContainer *plain = textKit1Container();
        NSTextView *old = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:plain];
        step("TK1", "init");
        exercise("TK1", old);
        NSLayoutManager *layout = [old layoutManager];
        [layout ensureLayoutForTextContainer:plain];
        expect(layout != nil && [layout usedRectForTextContainer:plain].size.height > 300, "TK1: the text is laid out");

        NSTextView *switching = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:textKit2Container()];
        calls = 0;
        NSTextContainer *back = textKit1Container();
        [switching setTextContainer:back];
        [switching setString:@"back"];
        [switching sizeToFit];
        step("TK1", "switch from TK2");
        expect([switching textLayoutManager] == nil && [[[switching textStorage] string] isEqualToString:@"back"],
               "a TextKit 1 container takes the view back to TextKit 1");
        NSTextContainer *again = textKit2Container();
        [switching setTextContainer:again];
        [switching sizeToFit];
        step("TK2", "switch from TK1");

        NSTextView *queried = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200) textContainer:textKit2Container()];
        calls = sets = replaces = 0;
        (void)[queried layoutManager];
        report("TK2", "view -layoutManager");
        checkMoved(YES);
        checkMoved(NO);
        checkReplaceWithTextKit2();
    }
    printf(failures ? "%d failures\n" : "all passed\n", failures);
    return failures ? 1 : 0;
}
