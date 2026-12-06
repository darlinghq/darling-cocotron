/*
 * +[NSTextView textViewUsingTextLayoutManager: YES] gives a text view with TextKit 2 objects: textLayoutManager and
 * textContentStorage work on the view's own text storage and text container, so a client written for TextKit 2 can ask the view
 * for layout fragments and see the text the view shows, and its edits. Other text views report nil, as before. The view's
 * TextKit 1 layout manager stays attached to its storage and container. Before, both accessors were nil for every view.
 * The TextKit 2 layout API is declared here because the SDK headers the test is built with do not have it.
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

@interface NSTextLayoutFragment : NSObject
@property(readonly) CGRect layoutFragmentFrame;
@property(readonly, copy) NSArray *textLineFragments;
@end

@interface NSTextLayoutManager (TestLayoutFragments)
- (id<NSTextLocation>)enumerateTextLayoutFragmentsFromLocation:(id<NSTextLocation>)location
                                                       options:(NSUInteger)options
                                                    usingBlock:(BOOL (^)(NSTextLayoutFragment *layoutFragment))block;
@end

static int failures;
static void expect(BOOL ok, const char *what)
{
    if (!ok) { fprintf(stderr, "FAIL: %s\n", what); failures++; }
}

static NSArray *fragmentsOf(NSTextLayoutManager *manager)
{
    NSMutableArray *fragments = [NSMutableArray array];
    [manager enumerateTextLayoutFragmentsFromLocation:nil options:0 usingBlock:^BOOL(NSTextLayoutFragment *fragment) {
        [fragments addObject:fragment];
        return YES;
    }];
    return fragments;
}

int main(void)
{
    @autoreleasepool {
        NSTextView *plain = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
        expect([plain textLayoutManager] == nil && [plain textContentStorage] == nil, "a view made the usual way has no TextKit 2 objects");
        NSTextView *kit1 = [NSTextView textViewUsingTextLayoutManager:NO];
        expect([kit1 textLayoutManager] == nil && [kit1 textContentStorage] == nil, "a view made for TextKit 1 has none either");

        NSTextView *view = [NSTextView textViewUsingTextLayoutManager:YES];
        NSTextLayoutManager *layout = [view textLayoutManager];
        NSTextContentStorage *content = [view textContentStorage];
        expect(layout != nil && content != nil, "a view made for TextKit 2 has a layout manager and a content storage");
        if (layout == nil || content == nil) return 1;
        expect([view textLayoutManager] == layout && [view textContentStorage] == content, "they are the same objects each time");
        expect([content textStorage] == [view textStorage], "the content storage holds the view's text storage");
        expect([layout textContainer] == [view textContainer], "the layout manager works on the view's text container");
        expect([layout textContentManager] == content, "the layout manager belongs to the content storage");
        expect([[view textContainer] layoutManager] == [view layoutManager], "the container is still the view's layout manager's");
        expect([[view layoutManager] textStorage] == [view textStorage], "and the view's layout manager is still on the view's storage");
        expect([view layoutManager] != nil, "the view keeps its TextKit 1 layout manager");

        // The text the view shows is what TextKit 2 lays out.
        // The container follows the view's width, as it does in a text view that is shown.
        [[view textContainer] setWidthTracksTextView:YES];
        [view setFrame:NSMakeRect(0, 0, 400, 200)];
        [view setString:@"one\ntwo\nthree"];
        expect([[view textContainer] containerSize].width > 100, "the container is as wide as the view");
        expect([fragmentsOf(layout) count] == 3, "three paragraphs are three layout fragments");
        [[view textStorage] replaceCharactersInRange:NSMakeRange(0, 0) withString:@"zero\n"];
        NSArray *edited = fragmentsOf(layout);
        expect([edited count] == 4, "an edit of the view's text storage reaches the fragments");
        CGFloat y = 0;
        BOOL stacked = YES;
        for (NSTextLayoutFragment *fragment in edited) {
            if (fabs([fragment layoutFragmentFrame].origin.y - y) > 0.01 || [[fragment textLineFragments] count] != 1) stacked = NO;
            y = CGRectGetMaxY([fragment layoutFragmentFrame]);
        }
        expect(stacked, "the fragments stack, one line each");
        [[view textContainer] setLineFragmentPadding:0];
        [view setFrame:NSMakeRect(0, 0, 12, 200)];
        [view setString:@"aaaa bbbb cccc dddd"];
        NSArray *narrow = fragmentsOf(layout);
        expect([narrow count] == 1 && [[[narrow objectAtIndex:0] textLineFragments] count] > 1, "the view's container width wraps the fragment");

        // Replacing the view's text container gives the TextKit 2 objects the new one.
        NSTextContainer *replacement = [[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(500, 1e6)] autorelease];
        [view replaceTextContainer:replacement];
        expect([[view textLayoutManager] textContainer] == [view textContainer], "after replaceTextContainer: the layout manager works on the new container");
    }
    puts("textview text layout manager: done");
    return failures ? 1 : 0;
}
