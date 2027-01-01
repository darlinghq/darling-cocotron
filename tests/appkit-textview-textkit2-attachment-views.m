/*
 * NSTextView TextKit 2 attachment view placement: attachment view providers reported by visible layout fragments are added
 * as subviews of NSTextView at textContainerOrigin + fragmentFrame.origin + attFrame.origin with the attachment's size,
 * updated in place when edits shift their position, and removed when the attachment is replaced or the view leaves its
 * TextKit 2 stack, while leaving app-owned sibling subviews untouched.
 *
 * Ground truth: macOS 26.1 black-box probe P45b (Case 2) for an NSTextAttachment subclass overriding
 * -viewProviderForParentView:location:textContainer: (provider creation, 180x72 fragment sizing,
 * textAttachmentViewProviders, frameForTextAttachmentAtLocation:, and placing the provider's view in the text view).
 * Darling's choices (differing from or not probed on macOS): placing [provider view] directly as a subview of NSTextView
 * (macOS uses an internal _NSTextViewportElementView container at fragment origin), immediate removal when an attachment
 * leaves the viewport or is replaced with plain text, and immediate removal when leaving TextKit 2 via -setTextContainer:.
 *
 * Skips cleanly when UIFoundation lacks -[NSTextLayoutFragment textAttachmentViewProviders] or
 * -[NSTextContainer textLayoutManager].
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

@interface NSTextAttachmentViewProvider : NSObject
- (instancetype)initWithTextAttachment:(NSTextAttachment *)textAttachment
                            parentView:(NSView *)parentView
                     textLayoutManager:(NSTextLayoutManager *)textLayoutManager
                              location:(id<NSTextLocation>)location;
- (void)loadView;
@property(retain) NSView *view;
@property(readonly, retain) id<NSTextLocation> location;
@property BOOL tracksTextAttachmentViewBounds;
@end

@interface NSTextLayoutFragment : NSObject
- (CGRect)layoutFragmentFrame;
- (NSArray *)textAttachmentViewProviders;
- (CGRect)frameForTextAttachmentAtLocation:(id<NSTextLocation>)location;
@end

@interface NSTextContainer (TestClientTextKit2)
- (NSTextLayoutManager *)textLayoutManager;
@end

@interface NSTextLayoutManager (TestAttachmentFragments)
- (id<NSTextLocation>)enumerateTextLayoutFragmentsFromLocation:(id<NSTextLocation>)location
                                                       options:(NSUInteger)options
                                                    usingBlock:(BOOL (^)(NSTextLayoutFragment *fragment))block;
@end

enum { ensuresLayout = 1 << 2 };

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static BOOL rectNear(NSRect a, NSRect b)
{
    return fabs(a.origin.x - b.origin.x) < 0.5 &&
           fabs(a.origin.y - b.origin.y) < 0.5 &&
           fabs(a.size.width - b.size.width) < 0.5 &&
           fabs(a.size.height - b.size.height) < 0.5;
}

@interface NotesContainer : NSTextContainer
@end
@implementation NotesContainer
- (NSLayoutManager *)layoutManager { return nil; }
@end

@interface TestAttachmentView : NSView {
@public
    int viewWillDrawCount;
}
@end
@implementation TestAttachmentView
- (void)viewWillDraw
{
    viewWillDrawCount++;
    [super viewWillDraw];
}
@end

static int providerLoadViewCount;

@interface TestAttachmentViewProvider : NSTextAttachmentViewProvider
@end
@implementation TestAttachmentViewProvider
- (void)loadView
{
    providerLoadViewCount++;
    TestAttachmentView *v = [[[TestAttachmentView alloc] initWithFrame:NSZeroRect] autorelease];
    [self setView:v];
}
@end

@interface TestAttachment : NSTextAttachment {
@public
    NSSize desiredSize;
}
@end
@implementation TestAttachment
- (CGRect)attachmentBoundsForAttributes:(NSDictionary *)attributes
                               location:(id<NSTextLocation>)location
                          textContainer:(NSTextContainer *)textContainer
                   proposedLineFragment:(CGRect)proposedLineFragment
                               position:(CGPoint)position
{
    return CGRectMake(0, 0, desiredSize.width, desiredSize.height);
}

- (NSTextAttachmentViewProvider *)viewProviderForParentView:(NSView *)parentView
                                                   location:(id<NSTextLocation>)location
                                              textContainer:(NSTextContainer *)textContainer
{
    NSTextLayoutManager *tlm = [textContainer respondsToSelector:@selector(textLayoutManager)]
                                   ? [textContainer textLayoutManager]
                                   : nil;
    return [[[TestAttachmentViewProvider alloc] initWithTextAttachment:self
                                                            parentView:parentView
                                                     textLayoutManager:tlm
                                                              location:location] autorelease];
}
@end

static NSAttributedString *attributedStringWithAttachment(NSString *prefix, TestAttachment *att, NSString *suffix)
{
    NSMutableAttributedString *str = [[[NSMutableAttributedString alloc] initWithString:prefix] autorelease];
    unichar ch = (unichar)NSAttachmentCharacter;
    NSString *attStr = [NSString stringWithCharacters:&ch length:1];
    NSDictionary *attrs = [NSDictionary dictionaryWithObject:att forKey:NSAttachmentAttributeName];
    NSAttributedString *attPart = [[[NSAttributedString alloc] initWithString:attStr attributes:attrs] autorelease];
    [str appendAttributedString:attPart];
    if ([suffix length] > 0)
        [str appendAttributedString:[[[NSAttributedString alloc] initWithString:suffix] autorelease]];
    return str;
}

static BOOL findFirstAttachmentViewAndExpectedFrame(NSTextView *textView,
                                                    NSView **outView,
                                                    NSRect *outExpected)
{
    __block NSView *foundView = nil;
    __block NSRect foundExpected = NSZeroRect;
    NSPoint origin = [textView textContainerOrigin];
    NSTextLayoutManager *tlm = [textView textLayoutManager];
    [tlm enumerateTextLayoutFragmentsFromLocation:nil
                                          options:ensuresLayout
                                       usingBlock:^BOOL(NSTextLayoutFragment *fragment) {
        NSArray *providers = [fragment textAttachmentViewProviders];
        if ([providers count] == 0)
            return YES;
        NSTextAttachmentViewProvider *provider = [providers objectAtIndex:0];
        CGRect fragFrame = [fragment layoutFragmentFrame];
        CGRect attFrame = [fragment frameForTextAttachmentAtLocation:[provider location]];
        foundView = [provider view];
        foundExpected = NSMakeRect(origin.x + fragFrame.origin.x + attFrame.origin.x,
                                   origin.y + fragFrame.origin.y + attFrame.origin.y,
                                   attFrame.size.width,
                                   attFrame.size.height);
        return NO;
    }];
    if (outView != NULL)
        *outView = foundView;
    if (outExpected != NULL)
        *outExpected = foundExpected;
    return foundView != nil;
}

static void renderView(NSTextView *view, NSRect rect)
{
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:rect];
    [view cacheDisplayInRect:rect toBitmapImageRep:rep];
}

static void checkClientStack(void)
{
    NSTextContentStorage *content = [[[NSTextContentStorage alloc] init] autorelease];
    NSTextLayoutManager *tlm = [[[NSTextLayoutManager alloc] init] autorelease];
    [content addTextLayoutManager:tlm];
    NotesContainer *container = [[[NotesContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    [tlm setTextContainer:container];

    TestAttachment *att = [[[TestAttachment alloc] initWithData:nil ofType:nil] autorelease];
    att->desiredSize = NSMakeSize(180, 72);
    NSTextStorage *storage = [[[NSTextStorage alloc] initWithAttributedString:
        attributedStringWithAttachment(@"Header\n", att, @"\nFooter")] autorelease];
    [content setTextStorage:storage];

    NSTextView *view = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 300) textContainer:container] autorelease];
    [view setTextContainerInset:NSMakeSize(8, 6)];
    NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 300)
                                                    styleMask:NSWindowStyleMaskTitled
                                                      backing:NSBackingStoreBuffered
                                                        defer:YES] autorelease];
    [[window contentView] addSubview:view];

    NSRect siblingFrame = NSMakeRect(10, 240, 40, 20);
    NSView *sibling = [[[NSView alloc] initWithFrame:siblingFrame] autorelease];
    [view addSubview:sibling];

    providerLoadViewCount = 0;
    [view setNeedsDisplay:YES];
    [view viewWillDraw];

    NSView *av = nil;
    NSRect expected = NSZeroRect;
    BOOL found = findFirstAttachmentViewAndExpectedFrame(view, &av, &expected);
    av = [[av retain] autorelease];
    expect(found, "client stack: fragment reports attachment view provider");
    expect(av != nil && [av superview] == view,
           "client stack (Darling's choice): provider view added directly as subview of NSTextView after viewWillDraw");
    expect(fabs(expected.size.width - 180.0) < 0.5 && fabs(expected.size.height - 72.0) < 0.5,
           "client stack (P45b): attachment frame has provider size 180x72");
    expect(av != nil && rectNear([av frame], expected),
           "client stack: provider view frame matches textContainerOrigin + fragFrame.origin + attFrame.origin");
    expect([av isKindOfClass:[TestAttachmentView class]] && ((TestAttachmentView *)av)->viewWillDrawCount >= 1,
           "client stack: newly added attachment subview receives viewWillDraw on pass 1");
    expect([sibling superview] == view && NSEqualRects([sibling frame], siblingFrame),
           "client stack: app-owned sibling subview is untouched after viewWillDraw");

    // Partial dirty rect above the attachment must not evict visible attachment views below it.
    renderView(view, NSMakeRect(0, 0, 300, 12));
    expect(av != nil && [av superview] == view,
           "client stack: partial dirty-rect redraw keeps visible attachment view attached");

    // Editing text above the attachment shifts its frame without recreating the view.
    CGFloat oldY = av != nil ? [av frame].origin.y : 0;
    int loadsBefore = providerLoadViewCount;
    NSAttributedString *inserted = [[[NSAttributedString alloc] initWithString:@"Line 1\nLine 2\n"] autorelease];
    [storage insertAttributedString:inserted atIndex:0];
    [view setNeedsDisplay:YES];
    [view viewWillDraw];

    NSView *avAfterEdit = nil;
    NSRect expectedAfterEdit = NSZeroRect;
    findFirstAttachmentViewAndExpectedFrame(view, &avAfterEdit, &expectedAfterEdit);
    expect(av != nil && avAfterEdit == av && providerLoadViewCount == loadsBefore,
           "client stack: editing above attachment reuses the same NSView instance without recreating it");
    expect(av != nil && [av superview] == view && [av frame].origin.y > oldY + 10.0,
           "client stack: editing above attachment shifts attachment view frame downward");
    expect(av != nil && rectNear([av frame], expectedAfterEdit),
           "client stack: shifted attachment view frame matches updated layout geometry");
    expect([sibling superview] == view && NSEqualRects([sibling frame], siblingFrame),
           "client stack: app-owned sibling subview stays untouched after edit");

    // Replacing the attachment character with plain text and redrawing removes the old attachment view.
    unichar ch = (unichar)NSAttachmentCharacter;
    NSRange attRange = [[storage string] rangeOfString:[NSString stringWithCharacters:&ch length:1]];
    expect(attRange.location != NSNotFound, "client stack: attachment character found before replacement");
    if (attRange.location != NSNotFound) {
        [storage replaceCharactersInRange:attRange withString:@"plain"];
        [view setNeedsDisplay:YES];
        [view viewWillDraw];
    }
    expect(av != nil && [av superview] == nil,
           "client stack (Darling's choice): replacing attachment with plain text removes old attachment view");
    expect([sibling superview] == view && NSEqualRects([sibling frame], siblingFrame),
           "client stack: app-owned sibling subview stays untouched after attachment removal");

    [view removeFromSuperview];
}

static void checkFactoryView(void)
{
    NSTextView *view = [NSTextView textViewUsingTextLayoutManager:YES];
    [view setFrame:NSMakeRect(0, 0, 300, 300)];
    [view setTextContainerInset:NSMakeSize(6, 4)];
    [[view textContainer] setContainerSize:NSMakeSize(300, 1e6)];

    NSRect siblingFrame = NSMakeRect(12, 230, 50, 18);
    NSView *sibling = [[[NSView alloc] initWithFrame:siblingFrame] autorelease];
    [view addSubview:sibling];

    TestAttachment *att = [[[TestAttachment alloc] initWithData:nil ofType:nil] autorelease];
    att->desiredSize = NSMakeSize(180, 72);
    [[view textStorage] setAttributedString:attributedStringWithAttachment(@"Intro\n", att, @"")];

    // Direct cacheDisplayInRect: fallback (without calling viewWillDraw first).
    providerLoadViewCount = 0;
    renderView(view, [view bounds]);

    NSView *av = nil;
    NSRect expected = NSZeroRect;
    BOOL found = findFirstAttachmentViewAndExpectedFrame(view, &av, &expected);
    av = [[av retain] autorelease];
    expect(found && av != nil && [av superview] == view,
           "factory view (Darling's choice): cacheDisplayInRect: adds provider view directly as subview");
    expect(av != nil && rectNear([av frame], expected) &&
           fabs([av frame].size.width - 180.0) < 0.5 && fabs([av frame].size.height - 72.0) < 0.5,
           "factory view: provider view frame matches textContainerOrigin + fragFrame.origin + attFrame.origin (180x72)");
    expect([sibling superview] == view && NSEqualRects([sibling frame], siblingFrame),
           "factory view: app-owned sibling subview untouched after cacheDisplayInRect:");

    // Edit above attachment, verify reuse and shift.
    CGFloat oldY = av != nil ? [av frame].origin.y : 0;
    int loadsBefore = providerLoadViewCount;
    [[view textStorage] insertAttributedString:[[[NSAttributedString alloc] initWithString:@"Top 1\nTop 2\n"] autorelease]
                                       atIndex:0];
    renderView(view, [view bounds]);
    NSView *avAfterEdit = nil;
    NSRect expectedAfterEdit = NSZeroRect;
    findFirstAttachmentViewAndExpectedFrame(view, &avAfterEdit, &expectedAfterEdit);
    expect(av != nil && avAfterEdit == av && providerLoadViewCount == loadsBefore,
           "factory view: editing above attachment keeps the same NSView instance");
    expect(av != nil && [av frame].origin.y > oldY + 10.0 && rectNear([av frame], expectedAfterEdit),
           "factory view: editing above attachment shifts view to updated geometry");

    // Replacing text storage container with a container from another storage drops factory TextKit 2 and removes tracked views.
    NSTextStorage *otherStorage = [[[NSTextStorage alloc] initWithString:@"other"] autorelease];
    NSLayoutManager *otherLM = [[[NSLayoutManager alloc] init] autorelease];
    [otherStorage addLayoutManager:otherLM];
    NSTextContainer *otherContainer = [[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    [otherLM addTextContainer:otherContainer];
    [view setTextContainer:otherContainer];
    expect([view textLayoutManager] == nil,
           "factory view: replacing container with another storage's container drops textLayoutManager");
    expect(av != nil && [av superview] == nil,
           "factory view (Darling's choice): dropping factory TextKit 2 removes tracked attachment view");
    expect([sibling superview] == view && NSEqualRects([sibling frame], siblingFrame),
           "factory view: app-owned sibling subview survives container replacement");
}

static void checkLeaveClientStack(void)
{
    NSTextContentStorage *content = [[[NSTextContentStorage alloc] init] autorelease];
    NSTextLayoutManager *tlm = [[[NSTextLayoutManager alloc] init] autorelease];
    [content addTextLayoutManager:tlm];
    NotesContainer *container = [[[NotesContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    [tlm setTextContainer:container];

    TestAttachment *att = [[[TestAttachment alloc] initWithData:nil ofType:nil] autorelease];
    att->desiredSize = NSMakeSize(180, 72);
    NSTextStorage *storage = [[[NSTextStorage alloc] initWithAttributedString:
        attributedStringWithAttachment(@"Note\n", att, @"")] autorelease];
    [content setTextStorage:storage];

    NSTextView *view = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 300) textContainer:container] autorelease];
    NSRect siblingFrame = NSMakeRect(4, 250, 30, 16);
    NSView *sibling = [[[NSView alloc] initWithFrame:siblingFrame] autorelease];
    [view addSubview:sibling];

    [view setNeedsDisplay:YES];
    [view viewWillDraw];

    NSView *av = nil;
    findFirstAttachmentViewAndExpectedFrame(view, &av, NULL);
    av = [[av retain] autorelease];
    expect(av != nil && [av superview] == view,
           "leave client stack: attachment view is present before leaving stack");

    NSTextStorage *bareStorage = [[[NSTextStorage alloc] initWithString:@"bare"] autorelease];
    NSLayoutManager *bareLM = [[[NSLayoutManager alloc] init] autorelease];
    [bareStorage addLayoutManager:bareLM];
    NSTextContainer *bare = [[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(300, 1e6)] autorelease];
    [bareLM addTextContainer:bare];

    [view setTextContainer:bare];
    expect([view textLayoutManager] == nil,
           "leave client stack: setTextContainer: with bare container clears textLayoutManager");
    expect(av != nil && [av superview] == nil,
           "leave client stack (Darling's choice): leaving client stack removes tracked attachment view immediately");
    expect([sibling superview] == view && NSEqualRects([sibling frame], siblingFrame),
           "leave client stack: app-owned sibling subview stays intact after leaving client stack");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Class fragClass = NSClassFromString(@"NSTextLayoutFragment");
        if (fragClass == Nil ||
            ![fragClass instancesRespondToSelector:@selector(textAttachmentViewProviders)] ||
            ![NSTextContainer instancesRespondToSelector:@selector(textLayoutManager)]) {
            puts("SKIP appkit-textview-textkit2-attachment-views: UIFoundation lacks TextKit 2 attachment view providers");
            return 0;
        }
        checkClientStack();
        checkFactoryView();
        checkLeaveClientStack();
    }
    printf(failures ? "%d failures\n" : "all passed\n", failures);
    return failures ? 1 : 0;
}
