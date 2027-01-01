/*
 * Internal NSTextView paths must not send the public -layoutManager selector to
 * self on TextKit 2 views. A TextKit 2 client may override -layoutManager to
 * forbid or assert on TextKit 1 fallback; calling it from NSTextView's own
 * drawing, sizing, selection, input, undo, hit-testing or spelling code fires
 * that override even when the client never asked for a TextKit 1 layout manager.
 *
 * Exercises client-built TextKit 2 stacks, +textViewUsingTextLayoutManager:YES,
 * and a TextKit 1 subclass whose container returns nil from -layoutManager.
 * Client-stack case requires -[NSTextContainer textLayoutManager]; otherwise SKIP.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
}

@interface NoLayoutManagerContainer : NSTextContainer
@end
@implementation NoLayoutManagerContainer
- (NSLayoutManager *)layoutManager { return nil; }
@end

@interface RestrictedTK2TextView : NSTextView {
@public
    int layoutManagerCalls;
}
@end
@implementation RestrictedTK2TextView
- (NSLayoutManager *)layoutManager { layoutManagerCalls++; return nil; }
@end

@interface CustomTK1TextView : NSTextView {
@public
    int layoutManagerCalls;
    NSLayoutManager *customLayoutManager;
}
@end
@implementation CustomTK1TextView
- (void)dealloc { [customLayoutManager release]; [super dealloc]; }
- (NSLayoutManager *)layoutManager { layoutManagerCalls++; return customLayoutManager; }
@end

static void drawInsertionPointHeadless(NSTextView *view)
{
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:240 pixelsHigh:80
                   bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                  colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0] autorelease];
    NSGraphicsContext *prev = [[NSGraphicsContext currentContext] retain];
    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    @try {
        [NSGraphicsContext setCurrentContext:ctx];
        [view drawInsertionPointInRect:NSMakeRect(4, 4, 1, 16) color:[NSColor blackColor] turnedOn:YES];
    } @finally {
        [NSGraphicsContext setCurrentContext:prev];
        [prev release];
    }
}

static void exerciseView(const char *tag, RestrictedTK2TextView *view, NSTextStorage *replacementStorage)
{
    char what[256];
#define EXPECT(ok, msg) do { snprintf(what, sizeof(what), "%s: %s", tag, msg); expect((ok), what); } while (0)
    view->layoutManagerCalls = 0;

    [view setFrame:NSMakeRect(0, 0, 240, 80)];
    [view setEditable:YES];
    [view setSelectable:YES];
    [view setAllowsUndo:YES];
    [view setVerticallyResizable:YES];
    [view setHorizontallyResizable:NO];
    [view setDrawsBackground:YES];
    [view setBackgroundColor:[NSColor whiteColor]];
    [view setTextColor:[NSColor blackColor]];
    [view setFont:[NSFont userFixedPitchFontOfSize:14]];

    EXPECT([view textLayoutManager] != nil, "textLayoutManager is non-nil");
    EXPECT([view textContentStorage] != nil, "textContentStorage is non-nil");

    NSWindow *window = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 240, 80) styleMask:NSBorderlessWindowMask
                    backing:NSBackingStoreBuffered defer:NO];
    [[window contentView] addSubview:view];
    [window makeFirstResponder:view];

    [view setSelectedRange:NSMakeRange(0, 0)];
    [view insertText:@"First line\nSecond line" replacementRange:NSMakeRange(NSNotFound, 0)];
    EXPECT([[view string] isEqualToString:@"First line\nSecond line"], "insertText updates text");

    [view setSelectedRange:NSMakeRange(5, 0)];
    [view moveToBeginningOfLine:nil];
    EXPECT([view selectedRange].location == 0, "moveToBeginningOfLine moves to 0");
    [view moveToEndOfLine:nil];
    EXPECT([view selectedRange].location >= 10, "moveToEndOfLine advances to end of line");
    [view moveDown:nil];
    [view moveUp:nil];

    [view setMarkedText:@"mark" selectedRange:NSMakeRange(4, 0) replacementRange:NSMakeRange(NSNotFound, 0)];
    EXPECT([view hasMarkedText], "setMarkedText marks text");
    [view unmarkText];
    EXPECT(![view hasMarkedText], "unmarkText clears marked text");

    [view sizeToFit];
    EXPECT([view frame].size.height > 0, "sizeToFit keeps non-zero height");

    CGFloat fraction = 0;
    (void)[view glyphIndexForPoint:NSMakePoint(8, 8) fractionOfDistanceThroughGlyph:&fraction];
    EXPECT([view characterIndexForInsertionAtPoint:NSMakePoint(8, 8)] <= [[view string] length],
           "characterIndexForInsertionAtPoint returns valid index");

    NSRange actual = NSMakeRange(0, 0);
    [view firstRectForCharacterRange:NSMakeRange(0, 1) actualRange:&actual];
    [view rectsForCharacterRange:NSMakeRange(0, 1)];
    [view setSpellingState:1 range:NSMakeRange(0, 4)];
    [view setContinuousSpellCheckingEnabled:NO];

    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:[view bounds]];
    [view cacheDisplayInRect:[view bounds] toBitmapImageRep:rep];
    drawInsertionPointHeadless(view);

    // Exercise NSUndoTyping and NSUndoSetAttributes without triggering -layoutManager.
    NSUndoManager *undo = [view undoManager];
    if (undo != nil) {
        [undo beginUndoGrouping];
        NSEvent *key = [NSEvent keyEventWithType:NSKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                    windowNumber:[window windowNumber] context:nil characters:@"!"
                     charactersIgnoringModifiers:@"!" isARepeat:NO keyCode:18];
        [view keyDown:key];
        [view setTextColor:[NSColor redColor] range:NSMakeRange(0, 1)];
        [undo endUndoGrouping];
        if ([undo canUndo]) [undo undo];
    }

    [view replaceTextStorage:replacementStorage];
    if (view->layoutManagerCalls != 0)
        printf("     %s: layoutManagerCalls=%d\n", tag, view->layoutManagerCalls);
    EXPECT(view->layoutManagerCalls == 0, "internal operations never called -layoutManager");

    [view removeFromSuperview];
    [window release];
#undef EXPECT
}

static void checkFactoryTextKit2(void)
{
    @autoreleasepool {
        RestrictedTK2TextView *view = [RestrictedTK2TextView textViewUsingTextLayoutManager:YES];
        NSTextStorage *replacement = [[[NSTextStorage alloc] initWithString:@"Replaced"] autorelease];
        exerciseView("factory TK2", view, replacement);
    }
}

static void checkClientTextKit2(void)
{
    if (![NSTextContainer instancesRespondToSelector:@selector(textLayoutManager)]) {
        puts("SKIP client TK2: NSTextContainer has no -textLayoutManager");
        return;
    }
    @autoreleasepool {
        NSTextContentStorage *content = [[[NSTextContentStorage alloc] init] autorelease];
        [content setTextStorage:[[[NSTextStorage alloc] initWithString:@""] autorelease]];
        NSTextLayoutManager *tlm = [[[NSTextLayoutManager alloc] init] autorelease];
        [content addTextLayoutManager:tlm];
        NoLayoutManagerContainer *container = [[[NoLayoutManagerContainer alloc]
            initWithContainerSize:NSMakeSize(240, 1e6)] autorelease];
        [tlm setTextContainer:container];
        RestrictedTK2TextView *view = [[[RestrictedTK2TextView alloc]
            initWithFrame:NSMakeRect(0, 0, 240, 80) textContainer:container] autorelease];
        NSTextStorage *replacement = [[[NSTextStorage alloc] initWithString:@"Replaced"] autorelease];
        exerciseView("client TK2", view, replacement);
        expect([content textStorage] == replacement, "client TK2: replaceTextStorage updates content storage");
        BOOL raisedNil = NO;
        @try { [view replaceTextStorage:nil]; }
        @catch (NSException *e) { raisedNil = [[e name] isEqualToString:NSInvalidArgumentException]; }
        expect(raisedNil && [content textStorage] == replacement, "client TK2: replaceTextStorage:nil raises and preserves storage");
    }
}

static void checkTextKit1OverrideStillRespected(void)
{
    @autoreleasepool {
        NSTextStorage *storage = [[[NSTextStorage alloc] initWithString:@"Hello"] autorelease];
        NSLayoutManager *lm = [[NSLayoutManager alloc] init];
        [storage addLayoutManager:lm];
        NoLayoutManagerContainer *container = [[[NoLayoutManagerContainer alloc]
            initWithContainerSize:NSMakeSize(240, 1e6)] autorelease];
        [lm addTextContainer:container];
        CustomTK1TextView *view = [[[CustomTK1TextView alloc]
            initWithFrame:NSMakeRect(0, 0, 240, 80) textContainer:container] autorelease];
        view->customLayoutManager = lm;
        view->layoutManagerCalls = 0;

        NSArray *rects = [view rectsForCharacterRange:NSMakeRange(0, 1)];
        expect(view->layoutManagerCalls > 0, "TK1 subclass override is still consulted when container returns nil");
        expect([rects count] > 0, "TK1 subclass returns rects via overridden layoutManager");
    }
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        checkFactoryTextKit2();
        checkClientTextKit2();
        checkTextKit1OverrideStillRespected();
    }
    printf(failures ? "%d failures\n" : "all passed\n", failures);
    return failures ? 1 : 0;
}
