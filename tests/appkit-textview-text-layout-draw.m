/*
 * A text view made with +textViewUsingTextLayoutManager: YES draws through its text layout manager: the layout fragments that
 * intersect the dirty rectangle (found by the viewport layout controller) draw themselves, so the layout manager's rendering
 * attributes (the temporary colours of a source editor), underlines and strikethroughs show; the selection is highlighted from the
 * layout manager's selection segments, and the insertion point is where its segment is. A text view made the usual way, or
 * for TextKit 1, draws as before. The view is rendered into a bitmap and its pixels are counted. Before this change the view drew
 * with its TextKit 1 layout manager, which knows nothing of rendering attributes.
 * The TextKit 2 API is declared here because the SDK headers the test is built with do not have it.
 */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

@interface NSTextLayoutManager (TestRendering)
- (void)setRenderingAttributes:(NSDictionary *)renderingAttributes forTextRange:(NSTextRange *)textRange;
- (void)enumerateTextSegmentsInRange:(NSTextRange *)textRange
                                type:(NSInteger)type
                             options:(NSUInteger)options
                          usingBlock:(BOOL (^)(NSTextRange *range, CGRect frame, CGFloat baseline, NSTextContainer *container))block;
@end

static int failures;
static void expect(BOOL ok, const char *what)
{
    if (!ok) { fprintf(stderr, "FAIL: %s\n", what); failures++; }
}

enum { W = 400, H = 80, PAD = 5 };
static CGFloat cw, ascent;

static NSTextRange *range(NSTextContentStorage *storage, NSUInteger from, NSUInteger to)
{
    id<NSTextLocation> start = [storage locationFromLocation:[[storage documentRange] location] withOffset:from];
    id<NSTextLocation> end = [storage locationFromLocation:[[storage documentRange] location] withOffset:to];
    return [[[NSTextRange alloc] initWithLocation:start endLocation:end] autorelease];
}

static NSTextView *makeView(BOOL textKit2, NSString *string)
{
    NSTextView *view = [NSTextView textViewUsingTextLayoutManager:textKit2];
    [view setFrame:NSMakeRect(0, 0, W, H)];
    [view setTextContainerInset:NSMakeSize(0, 0)];
    [[view textContainer] setLineFragmentPadding:PAD];
    [view setHorizontallyResizable:NO];
    [[view textContainer] setContainerSize:NSMakeSize(W, 1e6)];
    [view setFont:[NSFont userFixedPitchFontOfSize:32]];
    [view setBackgroundColor:[NSColor whiteColor]];
    [view setDrawsBackground:YES];
    [view setTextColor:[NSColor blackColor]];
    [view setString:string];
    return view;
}

// The view's pixels: a W x H bitmap, row 0 at the top.
static NSBitmapImageRep *render(NSTextView *view)
{
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:[view bounds]];
    [view cacheDisplayInRect:[view bounds] toBitmapImageRep:rep];
    return rep;
}

typedef BOOL (^Match)(CGFloat r, CGFloat g, CGFloat b);
static Match redInk = ^BOOL(CGFloat r, CGFloat g, CGFloat b) { return r > 0.6 && r - g > 0.25 && fabs(g - b) < 0.15; };
static Match greenFill = ^BOOL(CGFloat r, CGFloat g, CGFloat b) { return g > 0.8 && r < 0.4 && b < 0.4; };
static Match darkInk = ^BOOL(CGFloat r, CGFloat g, CGFloat b) { return r < 0.4 && g < 0.4 && b < 0.4; };
static Match anyInk = ^BOOL(CGFloat r, CGFloat g, CGFloat b) { return r < 0.8 || g < 0.8 || b < 0.8; };

// Matching pixels in the columns of characters [from, to) and the rows [y0, y1) (in points; the bitmap may be scaled).
static int count(NSBitmapImageRep *rep, NSUInteger from, NSUInteger to, int y0, int y1, Match match)
{
    CGFloat scale = (CGFloat)[rep pixelsWide] / W;
    int n = 0;
    for (int row = (int)(y0 * scale); row < (int)(y1 * scale) && row < [rep pixelsHigh]; row++)
        for (int col = (int)((PAD + from * cw + 0.5) * scale); col < (int)((PAD + to * cw - 0.5) * scale); col++) {
            NSColor *color = [[rep colorAtX:col y:row] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
            if (match([color redComponent], [color greenComponent], [color blueComponent])) n++;
        }
    return n;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFont *font = [NSFont userFixedPitchFontOfSize:32];
        UniChar m = 'm';
        CGGlyph glyph;
        CGSize advance;
        CTFontGetGlyphsForCharacters((CTFontRef)font, &m, &glyph, 1);
        CTFontGetAdvancesForGlyphs((CTFontRef)font, kCTFontOrientationHorizontal, &glyph, &advance, 1);
        cw = advance.width;
        ascent = CTFontGetAscent((CTFontRef)font);
        int baseline = (int)(ascent + 0.5);
        NSColor *red = [NSColor colorWithCalibratedRed:1 green:0 blue:0 alpha:1];
        NSColor *green = [NSColor colorWithCalibratedRed:0 green:1 blue:0 alpha:1];

        // A view that does not use TextKit 2 draws its text as before.
        NSBitmapImageRep *rep = render(makeView(NO, @"HHHH HHHH"));
        expect(count(rep, 0, 9, 0, baseline, darkInk) > 20, "a TextKit 1 view draws its text");
        expect(count(rep, 0, 9, 0, H, redInk) == 0, "in the text colour");

        // Rendering attributes colour the text the view draws.
        NSTextView *view = makeView(YES, @"HHHH HHHH");
        NSTextLayoutManager *layout = [view textLayoutManager];
        NSTextContentStorage *content = [view textContentStorage];
        if (layout == nil || content == nil) { fprintf(stderr, "FAIL: no TextKit 2 objects\n"); return 1; }
        rep = render(view);
        expect(count(rep, 0, 9, 0, baseline, darkInk) > 20, "a TextKit 2 view draws its text");
        expect(count(rep, 0, 9, 0, H, redInk) == 0, "in the text colour, without rendering attributes");
        [layout setRenderingAttributes:@{ NSForegroundColorAttributeName: red } forTextRange:range(content, 0, 4)];
        rep = render(view);
        expect(count(rep, 0, 4, 0, baseline, redInk) > 15, "a rendering foreground colour is drawn");
        expect(count(rep, 0, 4, 0, baseline, darkInk) == 0, "instead of the text's colour");
        expect(count(rep, 5, 9, 0, baseline, darkInk) > 15 && count(rep, 5, 9, 0, H, redInk) == 0, "and only where it is set");

        // Underline and strikethrough, from rendering attributes.
        [layout setRenderingAttributes:@{ NSUnderlineStyleAttributeName: [NSNumber numberWithInteger:1] } forTextRange:range(content, 5, 9)];
        rep = render(view);
        expect(count(rep, 5, 9, baseline + 1, H, anyInk) > 3 * cw, "a rendering attribute underline is drawn below the baseline");
        expect(count(rep, 0, 4, baseline + 1, H, anyInk) == 0, "only under its characters");
        [layout setRenderingAttributes:@{ NSStrikethroughStyleAttributeName: [NSNumber numberWithInteger:1],
                                          NSStrikethroughColorAttributeName: red } forTextRange:range(content, 5, 9)];
        rep = render(view);
        expect(count(rep, 5, 9, 0, baseline, redInk) > 3 * cw, "a rendering attribute strikethrough is drawn, in its colour");
        expect(count(rep, 5, 9, baseline + 1, H, anyInk) == 0, "and the underline is gone with its attribute");

        // Text without a colour of its own is drawn in the text colour, not the background's, and so are its lines; a background
        // colour attribute of the text is filled.
        view = makeView(YES, @"");
        [[view textStorage] setAttributedString:[[[NSAttributedString alloc] initWithString:@"HHHH HHHH"
                attributes:@{ NSFontAttributeName: font }] autorelease]];
        [[view textStorage] addAttribute:NSBackgroundColorAttributeName value:[NSColor colorWithCalibratedRed:0 green:1 blue:0 alpha:1]
                                   range:NSMakeRange(0, 4)];
        [[view textLayoutManager] setRenderingAttributes:@{ NSUnderlineStyleAttributeName: [NSNumber numberWithInteger:1] }
                                            forTextRange:range([view textContentStorage], 5, 9)];
        rep = render(view);
        expect(count(rep, 5, 9, 0, baseline, darkInk) > 15, "text without a colour attribute is drawn in the text colour");
        expect(count(rep, 5, 9, baseline + 1, H, darkInk) > 3 * cw, "and so is its underline");
        expect(count(rep, 0, 4, 0, H, greenFill) > 3 * cw * 8, "a background colour attribute of the text is filled");
        expect(count(rep, 5, 9, 0, H, greenFill) == 0, "and only under its characters");

        // Edits show: the layout follows the view's text storage.
        [[view textLayoutManager] setRenderingAttributes:@{} forTextRange:range([view textContentStorage], 0, 9)];
        [view setString:@"HHHH HHHH HHHH"];
        rep = render(view);
        expect(count(rep, 10, 14, 0, baseline, darkInk) > 15, "text added to the view is drawn");

        // The selection is highlighted from the layout manager's selection segments, under the text.
        view = makeView(YES, @"HHHH HHHH");
        [view setSelectedTextAttributes:@{ NSBackgroundColorAttributeName: green }];
        [view setSelectedRange:NSMakeRange(5, 4)];
        rep = render(view);
        expect(count(rep, 5, 9, 0, H, greenFill) > 3 * cw * 8, "the selection is filled with the selection colour");
        expect(count(rep, 0, 4, 0, H, greenFill) == 0, "and only the selected characters");
        expect(count(rep, 5, 9, 0, baseline, darkInk) > 15, "the text stays drawn over it");

        // The insertion point is where the layout manager's segment for the location is, so is the rectangle of a range.
        view = makeView(YES, @"HHHH HHHH");
        NSRect caret = [view firstRectForCharacterRange:NSMakeRange(3, 0)];
        NSTextLayoutManager *manager = [view textLayoutManager];
        __block CGRect segment = CGRectZero;
        [manager enumerateTextSegmentsInRange:range([view textContentStorage], 3, 3) type:0 options:0
                                   usingBlock:^BOOL(NSTextRange *r, CGRect frame, CGFloat baseline, NSTextContainer *container) {
            segment = frame;
            return YES;
        }];
        expect(fabs(caret.origin.x - (segment.origin.x + [view textContainerOrigin].x)) < 0.01 &&
               fabs(caret.origin.y - (segment.origin.y + [view textContainerOrigin].y)) < 0.01 &&
               fabs(caret.size.height - segment.size.height) < 0.01 && caret.size.width == 1,
               "the insertion point is where its text segment is");
        expect(fabs(caret.origin.x - (PAD + 3 * cw)) < 0.6, "after three characters");
        NSRect word = [view firstRectForCharacterRange:NSMakeRange(5, 4)];
        expect(fabs(word.origin.x - (PAD + 5 * cw)) < 0.6 && fabs(word.size.width - 4 * cw) < 0.6, "the rectangle of a range spans its characters");
        NSRect end = [view firstRectForCharacterRange:NSMakeRange(9, 0)];
        expect(fabs(end.origin.x - (PAD + 9 * cw)) < 0.6, "the insertion point at the end of the text is after the last character");
        [view setString:@"HHHH\n"];
        NSRect last = [view firstRectForCharacterRange:NSMakeRange(5, 0)];
        expect(last.origin.y > caret.origin.y + 5 && fabs(last.origin.x - PAD) < 0.6, "after a final line break it is at the start of the next line");
    }
    return failures ? 1 : 0;
}
