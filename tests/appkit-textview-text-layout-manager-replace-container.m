/*
 * A text view made with +textViewUsingTextLayoutManager: YES keeps its textLayoutManager and textContentStorage for good: when
 * -replaceTextContainer: gives the view another container, the objects a client already holds work on the new container (their
 * layout follows its width) and are still the view's, instead of staying on the old container while the view hands out new
 * objects. A container of another text storage leaves the view without TextKit 2 objects and the held ones on the old
 * container and storage (black-box observation on macOS 26.7.3). Fragments are enumerated with the ensures-layout option, as
 * macOS lays out lazily. The TextKit 2 layout API is declared here because the SDK headers the test is built with do not have it.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSTextLayoutFragment : NSObject
@property(readonly, copy) NSArray *textLineFragments;
@end

@interface NSTextLayoutManager (TestLayoutFragments)
- (id<NSTextLocation>)enumerateTextLayoutFragmentsFromLocation:(id<NSTextLocation>)location
                                                       options:(NSUInteger)options
                                                    usingBlock:(BOOL (^)(NSTextLayoutFragment *layoutFragment))block;
@end

static const NSUInteger ensuresLayout = 1 << 2; // NSTextLayoutFragmentEnumerationOptionsEnsuresLayout
static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
}

static NSUInteger linesOfFirstFragment(NSTextLayoutManager *manager, NSUInteger *fragments)
{
    __block NSUInteger lines = 0, count = 0;
    [manager enumerateTextLayoutFragmentsFromLocation:nil options:ensuresLayout usingBlock:^BOOL(NSTextLayoutFragment *fragment) {
        if (count++ == 0)
            lines = [[fragment textLineFragments] count];
        return YES;
    }];
    if (fragments != NULL)
        *fragments = count;
    return lines;
}

int main(void)
{
    @autoreleasepool {
        NSTextView *view = [NSTextView textViewUsingTextLayoutManager:YES];
        [[view textContainer] setLineFragmentPadding:0];
        [[view textContainer] setWidthTracksTextView:YES];
        [view setFrame:NSMakeRect(0, 0, 12, 200)];
        [view setString:@"aaaa bbbb cccc dddd"];
        NSTextLayoutManager *layout = [view textLayoutManager];
        NSTextContentStorage *content = [view textContentStorage];
        NSTextContainer *original = [view textContainer];
        expect(layout != nil && content != nil, "the view has TextKit 2 objects");
        expect(linesOfFirstFragment(layout, NULL) > 1, "the narrow container wraps the text");

        NSTextContainer *wide = [[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(500, 1e6)] autorelease];
        [wide setLineFragmentPadding:0];
        [view replaceTextContainer:wide];

        // The held objects, without asking the view again.
        expect([layout textContainer] == wide, "the layout manager the client holds works on the new container");
        expect([view textLayoutManager] == layout, "the view still answers the same layout manager");
        expect([view textContentStorage] == content, "and the same content storage");
        expect([content textStorage] == [view textStorage], "the content storage still holds the view's text storage");
        expect([original textView] == nil, "the old container is not the view's any more");
        // macOS keeps the layout made for the old container until it is invalidated.
        [layout invalidateLayoutForRange:[[layout textContentManager] documentRange]];
        NSUInteger fragments = 0;
        expect(linesOfFirstFragment(layout, &fragments) == 1 && fragments == 1, "the held layout manager lays out for the wide container");

        // An edit still reaches the held layout manager, and a second replacement works the same way.
        [[view textStorage] replaceCharactersInRange:NSMakeRange(0, 0) withString:@"zero\n"];
        linesOfFirstFragment(layout, &fragments);
        expect(fragments == 2, "an edit of the view's storage reaches the held layout manager");
        NSTextContainer *narrow = [[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(12, 1e6)] autorelease];
        [narrow setLineFragmentPadding:0];
        [view replaceTextContainer:narrow];
        expect([layout textContainer] == narrow && [view textLayoutManager] == layout, "a second replacement is followed too");
        [layout invalidateLayoutForRange:[[layout textContentManager] documentRange]];
        __block NSUInteger secondLines = 0, index = 0;
        [layout enumerateTextLayoutFragmentsFromLocation:nil options:ensuresLayout usingBlock:^BOOL(NSTextLayoutFragment *fragment) {
            if (index++ == 1) secondLines = [[fragment textLineFragments] count];
            return YES;
        }];
        expect(secondLines > 1, "and the held layout manager wraps for the narrow container again");

        // A container of another layout manager and text storage (macOS 26.7.3): the view has no TextKit 2 objects any more,
        // and the ones the client holds stay on the old container and storage.
        NSTextStorage *oldStorage = [view textStorage];
        NSTextStorage *otherStorage = [[[NSTextStorage alloc] initWithString:@"one\ntwo\nthree"] autorelease];
        NSLayoutManager *otherLayout = [[[NSLayoutManager alloc] init] autorelease];
        [otherStorage addLayoutManager:otherLayout];
        NSTextContainer *other2 = [[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(500, 1e6)] autorelease];
        [otherLayout addTextContainer:other2];
        [view setTextContainer:other2];
        expect([view textStorage] == otherStorage, "the view shows the other storage");
        expect([view textLayoutManager] == nil, "the view has no layout manager for the other storage");
        expect([layout textContainer] == narrow, "the held layout manager stays on the old container");
        expect([content textStorage] == oldStorage, "the held content storage keeps the old storage");

        // A view that had no TextKit 2 objects still has none after replaceTextContainer:.
        NSTextView *plain = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
        if ([plain textLayoutManager] == nil) {
            NSTextContainer *other = [[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(100, 1e6)] autorelease];
            [plain replaceTextContainer:other];
            expect([plain textLayoutManager] == nil && [plain textContentStorage] == nil, "an ordinary view has no TextKit 2 objects after replaceTextContainer:");
        }
    }
    printf(failures ? "%d failures\n" : "all passed\n", failures);
    return failures ? 1 : 0;
}
