// Copyright (C) 2027 Lubos Dolezel

#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "line %d: %s\n", __LINE__, #condition); \
        failures++; \
    } \
} while (0)

// Runs the run loop for a while.
static void runFor(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static BOOL isNear(NSRect a, NSRect b) {
    return fabs(NSMinX(a) - NSMinX(b)) < 0.01 && fabs(NSMinY(a) - NSMinY(b)) < 0.01 &&
           fabs(NSWidth(a) - NSWidth(b)) < 0.01 && fabs(NSHeight(a) - NSHeight(b)) < 0.01;
}

static NSLayoutManager *managerWithText(Class class, NSString *text, CGFloat width) {
    NSLayoutManager *manager = [[[class alloc] init] autorelease];
    NSTextContainer *container = [[[NSTextContainer alloc] initWithContainerSize: NSMakeSize(width, 1000)] autorelease];
    [manager addTextContainer: container];
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: [NSFont fontWithName: @"Helvetica" size: 12]
                                                           forKey: NSFontAttributeName];
    // The storage owns the layout manager; it lives as long as the test.
    NSTextStorage *storage = [[NSTextStorage alloc] initWithString: text attributes: attributes];
    [storage addLayoutManager: manager];
    return manager;
}

static void checkTypesetter(void) {
    NSLayoutManager *manager = [[[NSLayoutManager alloc] init] autorelease];
    // The layout manager and its typesetter each have their own behavior.
    CHECK([NSTypesetter defaultTypesetterBehavior] == NSTypesetterBehavior_10_4);
    CHECK([manager typesetterBehavior] == NSTypesetterBehavior_10_4);
    NSTypesetterBehavior before = [[manager typesetter] typesetterBehavior];
    [manager setTypesetterBehavior: NSTypesetterBehavior_10_2];
    CHECK([manager typesetterBehavior] == NSTypesetterBehavior_10_2);
    CHECK([[manager typesetter] typesetterBehavior] == before);
    NSATSTypesetter *typesetter = [[[NSATSTypesetter alloc] init] autorelease];
    [typesetter setTypesetterBehavior: NSTypesetterBehavior_10_3];
    [manager setTypesetter: typesetter];
    CHECK([manager typesetterBehavior] == NSTypesetterBehavior_10_2);
    CHECK([typesetter typesetterBehavior] == NSTypesetterBehavior_10_3);
    [manager setTypesetterBehavior: NSTypesetterLatestBehavior];
    CHECK([manager typesetterBehavior] == NSTypesetterBehavior_10_4);
    [manager setTypesetterBehavior: NSTypesetterOriginalBehavior];
    CHECK([manager typesetterBehavior] == NSTypesetterOriginalBehavior);
    [manager setTypesetter: nil];
    CHECK([[manager typesetter] isKindOfClass: [NSATSTypesetter class]]);

    // Another typesetter lays the text out again, and a part of it when asked to.
    manager = managerWithText([NSLayoutManager class], @"abc def\nsecond\nlast", 200);
    NSTextContainer *container = [[manager textContainers] objectAtIndex: 0];
    [manager ensureLayoutForTextContainer: container];
    [manager setTypesetter: typesetter];
    CHECK([manager firstUnlaidCharacterIndex] == 0);
    [manager ensureLayoutForTextContainer: container];
    NSRange range = [typesetter layoutCharactersInRange: NSMakeRange(0, 5) forLayoutManager: manager maximumNumberOfLineFragments: 1];
    CHECK(NSEqualRanges(range, NSMakeRange(0, 8)));
    range = [typesetter layoutCharactersInRange: NSMakeRange(8, 4) forLayoutManager: manager maximumNumberOfLineFragments: NSUIntegerMax];
    CHECK(NSEqualRanges(range, NSMakeRange(8, 7)));
    BOOL raised = NO;
    @try {
        [typesetter layoutCharactersInRange: NSMakeRange(8, 400) forLayoutManager: manager maximumNumberOfLineFragments: 1];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSInvalidArgumentException];
    }
    CHECK(raised);
    [manager ensureLayoutForTextContainer: container];
    NSRect first = [manager lineFragmentRectForGlyphAtIndex: 0 effectiveRange: NULL];
    CHECK(fabs(NSMinY([manager lineFragmentRectForGlyphAtIndex: 16 effectiveRange: NULL]) - 2 * NSHeight(first)) < 0.01);
}

static void checkGlyphs(void) {
    NSLayoutManager *manager = managerWithText([NSLayoutManager class], @"Hello glyphs here\nsecond line", 200);
    [manager ensureLayoutForTextContainer: [[manager textContainers] objectAtIndex: 0]];
    // Attributes a layout manager does not know have no value, set or not: they are a subclass's to keep.
    [manager setIntAttribute: 100 value: 7 forGlyphAtIndex: 1];
    CHECK([manager intAttribute: 100 forGlyphAtIndex: 1] == -1);
    CHECK([manager intAttribute: NSGlyphAttributeSoft forGlyphAtIndex: 1] == 0);
    CHECK([manager intAttribute: NSGlyphAttributeElastic forGlyphAtIndex: 1] == 0);
    CHECK([manager intAttribute: NSGlyphAttributeElastic forGlyphAtIndex: 5] == 1);
    CHECK([manager intAttribute: NSGlyphAttributeBidiLevel forGlyphAtIndex: 1] == 0);
    CHECK([manager intAttribute: NSGlyphAttributeInscribe forGlyphAtIndex: 1] == 0);
    CHECK([manager intAttribute: NSGlyphAttributeSoft forGlyphAtIndex: 500] == -1);
    CHECK([manager substituteFontForFont: [NSFont systemFontOfSize: 12]] != nil);

    // Each place counts up to the next one; the glyphs after a placed one follow it.
    CGFloat step = [manager locationForGlyphAtIndex: 4].x - [manager locationForGlyphAtIndex: 3].x;
    NSPoint locations[2] = {{40, 9}, {90, 9}};
    NSUInteger indexes[2] = {3, 6};
    [manager setLocations: locations startingGlyphIndexes: indexes count: 2 forGlyphRange: NSMakeRange(0, 10)];
    CHECK(NSEqualPoints([manager locationForGlyphAtIndex: 3], locations[0]));
    CHECK(fabs([manager locationForGlyphAtIndex: 4].x - 40 - step) < 0.01);
    CHECK(NSEqualPoints([manager locationForGlyphAtIndex: 6], locations[1]));
    CHECK([manager locationForGlyphAtIndex: 2].x < 40);
    // An edit of the line lays it out again; one of another line does not touch it.
    NSTextStorage *storage = [manager textStorage];
    [storage replaceCharactersInRange: NSMakeRange(0, 1) withString: @"JJ"];
    CHECK([manager locationForGlyphAtIndex: 4].x != 40);
    CHECK([manager locationForGlyphAtIndex: 7].x < 90);
}

static void checkTextBlockRects(void) {
    NSLayoutManager *manager = managerWithText([NSLayoutManager class], @"abcdefghij", 200);
    [manager ensureLayoutForTextContainer: [[manager textContainers] objectAtIndex: 0]];
    NSTextBlock *block = [[[NSTextBlock alloc] init] autorelease];
    NSTextBlock *other = [[[NSTextBlock alloc] init] autorelease];
    NSRect bounds = NSMakeRect(1, 2, 30, 40), layout = NSMakeRect(3, 4, 20, 30);
    NSRange range = NSMakeRange(2, 4), effective;
    [manager setBoundsRect: bounds forTextBlock: block glyphRange: range];
    [manager setLayoutRect: layout forTextBlock: block glyphRange: range];
    CHECK(NSEqualRects([manager boundsRectForTextBlock: block atIndex: 5 effectiveRange: &effective], bounds));
    CHECK(NSEqualRanges(effective, range));
    CHECK(NSEqualRects([manager layoutRectForTextBlock: block atIndex: 2 effectiveRange: NULL], layout));
    CHECK(NSEqualRects([manager boundsRectForTextBlock: block atIndex: 6 effectiveRange: &effective], NSZeroRect));
    CHECK(effective.location == NSNotFound && effective.length == 0);
    CHECK(NSEqualRects([manager boundsRectForTextBlock: other atIndex: 3 effectiveRange: NULL], NSZeroRect));
    CHECK(NSEqualRects([manager boundsRectForTextBlock: block glyphRange: range], bounds));
    // QUIRK: a part of the range has no rectangle. See UIFoundation's NSLayoutManager.m.
    CHECK(NSEqualRects([manager boundsRectForTextBlock: block glyphRange: NSMakeRange(3, 2)], NSZeroRect));
    CHECK(NSEqualRects([manager layoutRectForTextBlock: block glyphRange: NSMakeRange(3, 1)], NSZeroRect));
    // A new rectangle takes the place of those it overlaps.
    [manager setBoundsRect: NSMakeRect(5, 5, 5, 5) forTextBlock: block glyphRange: NSMakeRange(4, 4)];
    CHECK(NSEqualRects([manager boundsRectForTextBlock: block atIndex: 2 effectiveRange: NULL], NSZeroRect));
    CHECK(NSEqualRects([manager boundsRectForTextBlock: block atIndex: 7 effectiveRange: NULL], NSMakeRect(5, 5, 5, 5)));
}

static NSTextBlock *blockWithLayers(void) {
    NSTextBlock *block = [[[NSTextBlock alloc] init] autorelease];
    [block setWidth: 5 type: NSTextBlockAbsoluteValueType forLayer: NSTextBlockPadding];
    [block setWidth: 3 type: NSTextBlockAbsoluteValueType forLayer: NSTextBlockMargin];
    [block setWidth: 2 type: NSTextBlockAbsoluteValueType forLayer: NSTextBlockBorder];
    [block setBackgroundColor: [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1]];
    [block setBorderColor: [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1]];
    [block setContentWidth: 100 type: NSTextBlockPercentageValueType];
    return block;
}

static NSLayoutManager *managerWithBlocks(NSArray *blocks) {
    NSString *text = @"before\nblock one wraps over more than one line here\nblock two\nafter";
    NSLayoutManager *manager = managerWithText([NSLayoutManager class], text, 200);
    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [style setTextBlocks: blocks];
    [[manager textStorage] addAttribute: NSParagraphStyleAttributeName value: style range: NSMakeRange(7, 55)];
    [manager ensureLayoutForTextContainer: [[manager textContainers] objectAtIndex: 0]];
    return manager;
}

static void checkTextBlockLayout(void) {
    // One block. The line of 12 point Helvetica is 14 points tall on macOS: heights are given in lines here.
    NSTextBlock *block = blockWithLayers();
    NSLayoutManager *manager = managerWithBlocks([NSArray arrayWithObject: block]);
    CGFloat line = NSHeight([manager lineFragmentRectForGlyphAtIndex: 0 effectiveRange: NULL]);
    NSRange effective;
    CHECK(isNear([manager lineFragmentRectForGlyphAtIndex: 7 effectiveRange: NULL], NSMakeRect(10, line + 10, 180, line)));
    CHECK(isNear([manager layoutRectForTextBlock: block atIndex: 8 effectiveRange: NULL],
                 NSMakeRect(15, line + 10, 170, 1000 - line - 10)));
    CHECK(isNear([manager boundsRectForTextBlock: block atIndex: 30 effectiveRange: &effective],
                 NSMakeRect(5, line, 190, 3 * line + 20)));
    CHECK(NSEqualRanges(effective, NSMakeRange(7, 55)));
    CHECK(isNear([manager lineFragmentRectForGlyphAtIndex: 62 effectiveRange: NULL], NSMakeRect(0, 4 * line + 20, 200, line)));

    // The background, margin and all, and the border inside of the margin.
    CGColorSpaceRef colors = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 200, 120, 8, 0, colors, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(colors);
    CGContextTranslateCTM(context, 0, 120);
    CGContextScaleCTM(context, 1, -1);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithGraphicsPort: context flipped: YES]];
    [manager drawBackgroundForGlyphRange: NSMakeRange(0, [manager numberOfGlyphs]) atPoint: NSZeroPoint];
    [NSGraphicsContext restoreGraphicsState];
    const unsigned char *row = (const unsigned char *) CGBitmapContextGetData(context) +
                               (size_t) (line + 20) * CGBitmapContextGetBytesPerRow(context);
    CHECK(row[4 * 4 + 3] == 0);
    CHECK(row[6 * 4] > 200 && row[6 * 4 + 2] < 50);
    CHECK(row[9 * 4] < 50 && row[9 * 4 + 2] > 200);
    CHECK(row[20 * 4] > 200 && row[20 * 4 + 2] < 50);
    CHECK(row[190 * 4] < 50 && row[190 * 4 + 2] > 200);
    CHECK(row[193 * 4] > 200 && row[196 * 4 + 3] == 0);
    CGContextRelease(context);

    // Edits before, in and after the block: the same as laying the text out from the start.
    NSTextStorage *storage = [manager textStorage];
    NSTextContainer *container = [[manager textContainers] objectAtIndex: 0];
    [storage replaceCharactersInRange: NSMakeRange(2, 0) withString: @"xx\nyy"];
    [storage replaceCharactersInRange: NSMakeRange([storage length], 0) withString: @"more"];
    [storage replaceCharactersInRange: NSMakeRange(20, 0) withString: @"some more words than there were in the line "];
    [manager ensureLayoutForTextContainer: container];
    NSRange blockRange = NSMakeRange(12, 55 + 44);
    NSRect edited = [manager boundsRectForTextBlock: block atIndex: 40 effectiveRange: &effective];
    CHECK(NSEqualRanges(effective, blockRange));
    NSRect after = [manager lineFragmentRectForGlyphAtIndex: NSMaxRange(blockRange) effectiveRange: NULL];
    CHECK(fabs(NSMinY(after) - NSMaxY(edited)) < 0.01);
    [manager invalidateLayoutForCharacterRange: NSMakeRange(0, [storage length]) actualCharacterRange: NULL];
    [manager ensureLayoutForTextContainer: container];
    CHECK(isNear([manager boundsRectForTextBlock: block atIndex: 40 effectiveRange: NULL], edited));
    CHECK(isNear([manager lineFragmentRectForGlyphAtIndex: NSMaxRange(blockRange) effectiveRange: NULL], after));

    // A block in a block, a width of its own, and a height.
    NSTextBlock *outer = blockWithLayers();
    block = blockWithLayers();
    manager = managerWithBlocks([NSArray arrayWithObjects: outer, block, nil]);
    CHECK(isNear([manager lineFragmentRectForGlyphAtIndex: 7 effectiveRange: NULL], NSMakeRect(20, line + 20, 160, line)));
    CHECK(isNear([manager boundsRectForTextBlock: block atIndex: 30 effectiveRange: NULL], NSMakeRect(15, line + 10, 170, 3 * line + 20)));
    // QUIRK: the outer block is as tall as the one in it. See UIFoundation's NSTypesetter_concrete.m.
    CHECK(isNear([manager boundsRectForTextBlock: outer atIndex: 30 effectiveRange: NULL], NSMakeRect(5, line + 10, 190, 3 * line + 20)));
    CHECK(fabs(NSMinY([manager lineFragmentRectForGlyphAtIndex: 62 effectiveRange: NULL]) - 4 * line - 30) < 0.01);
    block = blockWithLayers();
    [block setContentWidth: 50 type: NSTextBlockPercentageValueType];
    manager = managerWithBlocks([NSArray arrayWithObject: block]);
    CHECK(fabs(NSWidth([manager layoutRectForTextBlock: block atIndex: 8 effectiveRange: NULL]) - 95) < 0.01);
    block = blockWithLayers();
    [block setValue: 6 * line type: NSTextBlockAbsoluteValueType forDimension: NSTextBlockHeight];
    manager = managerWithBlocks([NSArray arrayWithObject: block]);
    CHECK(fabs(NSHeight([manager boundsRectForTextBlock: block atIndex: 8 effectiveRange: NULL]) - 6 * line - 20) < 0.01);
    CHECK(fabs(NSMinY([manager lineFragmentRectForGlyphAtIndex: 62 effectiveRange: NULL]) - 7 * line - 20) < 0.01);
}

// Edits lay only a part of the text out again: the result is that of laying all of it out. Not so on macOS 27.3, where the
// blocks are not always where a layout manager that lays the whole text out has them.
static void checkEditsOfTextBlocks(void) {
    NSMutableArray *styles = [NSMutableArray array];
    NSTextBlock *blocks[4];
    for (int i = 0; i < 4; i++)
        blocks[i] = blockWithLayers();
    NSArray *nested[] = {nil, nil, [NSArray arrayWithObject: blocks[0]], [NSArray arrayWithObject: blocks[1]],
                         [NSArray arrayWithObjects: blocks[2], blocks[3], nil], [NSArray arrayWithObject: blocks[2]]};
    for (int i = 0; i < 6; i++) {
        NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
        if (nested[i] != nil)
            [style setTextBlocks: nested[i]];
        else if (i == 1)
            [style setParagraphSpacing: 7];
        [styles addObject: style];
    }
    NSMutableString *text = [NSMutableString string];
    for (int i = 0; i < 24; i++)
        [text appendFormat: @"%d some words of a paragraph\n", i];
    NSLayoutManager *manager = managerWithText([NSLayoutManager class], text, 210);
    NSTextStorage *storage = [manager textStorage];
    NSTextContainer *container = [[manager textContainers] objectAtIndex: 0];
    [container setContainerSize: NSMakeSize(210, 1e6)];
    unsigned random = 1;
#define RANDOM(limit) ((random = random * 1103515245u + 12345u) / 65536 % (unsigned) (limit))
    for (int step = 0; step < 400; step++) {
        NSUInteger length = [storage length], at = RANDOM(length + 1), extent = RANDOM(40);
        NSRange range = NSMakeRange(at, 0);
        switch (RANDOM(5)) {
        case 0:
            range = [[storage string] paragraphRangeForRange: NSMakeRange(at, MIN(extent, length - at))];
            if (range.length > 0)
                [storage addAttribute: NSParagraphStyleAttributeName value: [styles objectAtIndex: RANDOM(6)] range: range];
            break;
        case 1:
            [storage replaceCharactersInRange: NSMakeRange(at, MIN(extent / 2, length - at)) withString: @""];
            break;
        case 2:
            [storage replaceCharactersInRange: range withString: @"new line\n"];
            break;
        case 3:
            [storage replaceCharactersInRange: range withString: @"some more words that are put in "];
            break;
        default:
            [storage replaceCharactersInRange: range withString: @"x"];
            break;
        }
        if (RANDOM(4) != 0)
            [manager ensureLayoutForTextContainer: container];
        if (step % 2 != 0)
            continue;
        [manager ensureLayoutForTextContainer: container];

        NSLayoutManager *fresh = [[[NSLayoutManager alloc] init] autorelease];
        NSTextContainer *other = [[[NSTextContainer alloc] initWithContainerSize: NSMakeSize(210, 1e6)] autorelease];
        [fresh addTextContainer: other];
        NSTextStorage *copy = [[[NSTextStorage alloc] initWithAttributedString: storage] autorelease];
        [copy addLayoutManager: fresh];
        [fresh ensureLayoutForTextContainer: other];
        BOOL same = YES;
        NSUInteger count = [fresh numberOfGlyphs];
        same = same && [manager numberOfGlyphs] == count;
        for (NSUInteger i = 0; same && i < count; i++) {
            same = isNear([manager lineFragmentRectForGlyphAtIndex: i effectiveRange: NULL],
                          [fresh lineFragmentRectForGlyphAtIndex: i effectiveRange: NULL]);
            for (int k = 0; same && k < 4; k++) {
                NSRange one, two;
                same = isNear([manager boundsRectForTextBlock: blocks[k] atIndex: i effectiveRange: &one],
                              [fresh boundsRectForTextBlock: blocks[k] atIndex: i effectiveRange: &two]) &&
                       NSEqualRanges(one, two);
            }
            if (!same)
                fprintf(stderr, "step %d: glyph %lu of %lu\n", step, (unsigned long) i, (unsigned long) count);
        }
        CHECK(same);
        [copy removeLayoutManager: fresh];
        if (!same)
            return;
    }
#undef RANDOM
}

// The text goes away first, then the view: no crash.
static void checkTextGoesFirst(void) {
    NSTextStorage *storage = [[NSTextStorage alloc] initWithString: @"some text"];
    NSLayoutManager *manager = [[NSLayoutManager alloc] init];
    NSTextContainer *container = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(200, 1000)];
    [manager addTextContainer: container];
    [storage addLayoutManager: manager];
    NSTextView *view = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100) textContainer: container];
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [manager ensureLayoutForTextContainer: container];
    [pool drain];
    [storage release];
    [view release];
    [container release];
    [manager release];
}

static void checkTables(void) {
    NSTextTable *table = [[[NSTextTable alloc] init] autorelease];
    CHECK([table numberOfColumns] == 0);
    [table setNumberOfColumns: 2];
    NSTextTableBlock *cell = [[[NSTextTableBlock alloc] initWithTable: table startingRow: 0 rowSpan: 1
                                                       startingColumn: 1 columnSpan: 1] autorelease];
    NSTextTableBlock *first = [[[NSTextTableBlock alloc] initWithTable: table startingRow: 0 rowSpan: 1
                                                        startingColumn: 0 columnSpan: 1] autorelease];
    [cell setWidth: 3 type: NSTextBlockAbsoluteValueType forLayer: NSTextBlockPadding];
    [first setWidth: 3 type: NSTextBlockAbsoluteValueType forLayer: NSTextBlockPadding];
    NSMutableAttributedString *string = [[[NSMutableAttributedString alloc] initWithString: @"a\nbc\ndef\ng"] autorelease];
    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [style setTextBlocks: [NSArray arrayWithObject: first]];
    [string addAttribute: NSParagraphStyleAttributeName value: style range: NSMakeRange(2, 3)];
    style = [[style mutableCopy] autorelease];
    [style setTextBlocks: [NSArray arrayWithObject: cell]];
    [string addAttribute: NSParagraphStyleAttributeName value: style range: NSMakeRange(5, 4)];
    CHECK(NSEqualRanges([string rangeOfTextTable: table atIndex: 3], NSMakeRange(2, 7)));
    CHECK(NSEqualRanges([string rangeOfTextBlock: cell atIndex: 6], NSMakeRange(5, 4)));
    CHECK([string rangeOfTextBlock: cell atIndex: 0].location == NSNotFound);

    NSLayoutManager *manager = managerWithText([NSLayoutManager class], @"", 210);
    NSTextContainer *container = [[manager textContainers] objectAtIndex: 0];
    [[manager textStorage] setAttributedString: string];
    [manager ensureLayoutForTextContainer: container];
    CHECK([manager numberOfGlyphs] == 10);
    // Columns without a width share the room.
    NSRect available = NSMakeRect(0, 0, 200, 300);
    NSRect cellRect = [table rectForBlock: first layoutAtPoint: NSMakePoint(0, 10) inRect: available
                            textContainer: container characterRange: NSMakeRange(2, 3)];
    CHECK(isNear(cellRect, NSMakeRect(3, 13, 94, 287)));
    cellRect = [table rectForBlock: cell layoutAtPoint: NSMakePoint(0, 10) inRect: available
                     textContainer: container characterRange: NSMakeRange(5, 4)];
    CHECK(NSMinX(cellRect) == 103 && NSWidth(cellRect) == 94);
    NSRect bounds = [table boundsRectForBlock: cell contentRect: NSMakeRect(110, 10, 50, 20) inRect: available
                                textContainer: container characterRange: NSMakeRange(5, 4)];
    CHECK(NSMinX(bounds) == 107 && NSMinY(bounds) == 7 && NSWidth(bounds) == 56);
}

// Layout managers that override one of the methods that show glyphs each.
@interface PackedGlyphs : NSLayoutManager {
@public
    NSUInteger runs;
}
@end

@implementation PackedGlyphs
- (void) showPackedGlyphs: (char *) glyphs length: (NSUInteger) length glyphRange: (NSRange) range atPoint: (NSPoint) point
                     font: (NSFont *) font color: (NSColor *) color printingAdjustment: (NSSize) adjustment {
    runs++;
    [super showPackedGlyphs: glyphs length: length glyphRange: range atPoint: point font: font color: color
         printingAdjustment: adjustment];
}
@end

@interface OlderGlyphs : NSLayoutManager {
@public
    NSUInteger glyphsShown;
    NSPoint first;
}
@end

@implementation OlderGlyphs
- (void) showCGGlyphs: (const CGGlyph *) glyphs positions: (const NSPoint *) positions count: (NSUInteger) count
                 font: (NSFont *) font matrix: (NSAffineTransform *) matrix
           attributes: (NSDictionary *) attributes inContext: (NSGraphicsContext *) context {
    CHECK(font != nil && matrix != nil && context != nil);
    if (glyphsShown == 0)
        first = positions[0];
    glyphsShown += count;
    [super showCGGlyphs: glyphs positions: positions count: count font: font matrix: matrix attributes: attributes
              inContext: context];
}
@end

@interface NewerGlyphs : NSLayoutManager {
@public
    NSUInteger glyphsShown;
    NSPoint first;
}
@end

@implementation NewerGlyphs
- (void) showCGGlyphs: (const CGGlyph *) glyphs positions: (const CGPoint *) positions count: (NSInteger) count
                 font: (NSFont *) font textMatrix: (CGAffineTransform) matrix
           attributes: (NSDictionary *) attributes inContext: (CGContextRef) context {
    CHECK(font != nil && matrix.d < 0 && context != NULL);
    CHECK([attributes objectForKey: NSFontAttributeName] != nil);
    if (glyphsShown == 0)
        first = NSMakePoint(positions[0].x, positions[0].y);
    glyphsShown += count;
    [super showCGGlyphs: glyphs positions: positions count: count font: font textMatrix: matrix attributes: attributes
              inContext: context];
}
@end

// The pixels of the text drawn in a flipped context.
static NSData *drawnText(NSLayoutManager *manager) {
    CGColorSpaceRef colors = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 180, 60, 8, 720, colors, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(colors);
    CGContextTranslateCTM(context, 0, 60);
    CGContextScaleCTM(context, 1, -1);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithGraphicsPort: context flipped: YES]];
    [manager drawGlyphsForGlyphRange: NSMakeRange(0, [manager numberOfGlyphs]) atPoint: NSMakePoint(3, 4)];
    [NSGraphicsContext restoreGraphicsState];
    NSData *pixels = [NSData dataWithBytes: CGBitmapContextGetData(context) length: 720 * 60];
    CGContextRelease(context);
    return pixels;
}

static NSUInteger differentBytes(NSData *a, NSData *b, int tolerance) {
    const unsigned char *x = [a bytes], *y = [b bytes];
    NSUInteger count = 0;
    for (NSUInteger i = 0; i < [a length]; i++)
        count += abs(x[i] - y[i]) > tolerance;
    return count;
}

static void checkDrawing(void) {
    NSString *text = @"AVA Hello To\nsecond";
    NSData *plain = drawnText(managerWithText([NSLayoutManager class], text, 180));
    CHECK(differentBytes(plain, [NSMutableData dataWithLength: [plain length]], 0) > 100);

    PackedGlyphs *packed = (PackedGlyphs *) managerWithText([PackedGlyphs class], text, 180);
    NSData *pixels = drawnText(packed);
    CHECK(packed->runs > 0);
    CHECK(differentBytes(plain, pixels, 64) < 100);

    NSPoint baseline;
    NewerGlyphs *newer = (NewerGlyphs *) managerWithText([NewerGlyphs class], text, 180);
    if ([NSLayoutManager instancesRespondToSelector: @selector(showCGGlyphs:positions:count:font:textMatrix:attributes:inContext:)]) {
        pixels = drawnText(newer);
        baseline = [newer locationForGlyphAtIndex: 0];
        // The positions are places in the view, not in the turned over space of the glyphs.
        CHECK(newer->glyphsShown >= 17);
        CHECK(fabs(newer->first.x - 3 - baseline.x) < 0.01 && fabs(newer->first.y - 4 - baseline.y) < 0.01);
        CHECK(differentBytes(plain, pixels, 64) < 100);
    }

    // QUIRK: the older method is called up to macOS 10.14. See UIFoundation's NSLayoutManager.m.
    OlderGlyphs *older = (OlderGlyphs *) managerWithText([OlderGlyphs class], text, 180);
    pixels = drawnText(older);
    CHECK(differentBytes(plain, pixels, 64) < 100);
    if (older->glyphsShown > 0) {
        baseline = [older locationForGlyphAtIndex: 0];
        CHECK(older->glyphsShown >= 17);
        CHECK(fabs(older->first.x - 3 - baseline.x) < 0.01 && fabs(older->first.y - 4 - baseline.y) < 0.01);
    }
}

static NSDictionary *archivedObject(id object, NSString *key) {
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: object];
    NSDictionary *archive = [NSPropertyListSerialization propertyListWithData: data options: 0 format: NULL error: NULL];
    for (id entry in [archive objectForKey: @"$objects"])
        if ([entry isKindOfClass: [NSDictionary class]] && [entry objectForKey: key] != nil)
            return entry;
    return nil;
}

static void checkArchives(void) {
    // What is archived, under which key.
    NSLayoutManager *manager = managerWithText([NSLayoutManager class], @"abc", 200);
    NSTextContainer *container = [[manager textContainers] objectAtIndex: 0];
    [container setLineFragmentPadding: 2];
    [container setWidthTracksTextView: YES];
    [manager setShowsControlCharacters: YES];
    [manager setHyphenationFactor: 0.5];
    NSDictionary *entry = archivedObject(manager, @"NSLMFlags");
    int flags = [[entry objectForKey: @"NSLMFlags"] intValue];
    CHECK((flags & 0x1F) == (0x10 | ([manager backgroundLayoutEnabled] ? 4 : 0) | (int) [manager defaultAttachmentScaling]));
    CHECK([[entry objectForKey: @"NSHyphenationFactor"] floatValue] == 0.5);
    CHECK([entry objectForKey: @"NSTextContainers"] != nil && [entry objectForKey: @"NSTextStorage"] != nil);
    entry = archivedObject(manager, @"NSTCFlags");
    CHECK([[entry objectForKey: @"NSWidth"] doubleValue] == 200 && [[entry objectForKey: @"NSHeight"] doubleValue] == 1000);
    CHECK([[entry objectForKey: @"NSPadding"] doubleValue] == 2 && [[entry objectForKey: @"NSTCFlags"] intValue] == 1);

    NSLayoutManager *decoded = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: manager]];
    CHECK([decoded showsControlCharacters] && ![decoded showsInvisibleCharacters]);
    CHECK([[decoded textContainers] count] == 1);
    container = [[decoded textContainers] objectAtIndex: 0];
    CHECK([container layoutManager] == decoded && [container lineFragmentPadding] == 2);
    CHECK(NSEqualSizes([container containerSize], NSMakeSize(200, 1000)));

    // A text view with its text.
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 160, 80)] autorelease];
    [view setString: @"red and not"];
    [[view textStorage] addAttribute: NSForegroundColorAttributeName value: [NSColor redColor] range: NSMakeRange(0, 3)];
    [[view textStorage] addAttribute: NSFontAttributeName value: [NSFont fontWithName: @"Helvetica" size: 20] range: NSMakeRange(0, 11)];
    [view setRichText: NO];
    [view setAllowsUndo: YES];
    [view setUsesRuler: NO];
    NSTextView *copy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: view]];
    CHECK([[copy string] isEqualToString: @"red and not"]);
    CHECK(![copy isRichText] && [copy allowsUndo] && [copy isEditable] && [copy isSelectable]);
    NSFont *font = [[copy textStorage] attribute: NSFontAttributeName atIndex: 5 effectiveRange: NULL];
    CHECK([font pointSize] == 20);
    CHECK([[[copy textStorage] attribute: NSForegroundColorAttributeName atIndex: 1 effectiveRange: NULL] isEqual: [NSColor redColor]]);
    CHECK(![[[copy textStorage] attribute: NSForegroundColorAttributeName atIndex: 6 effectiveRange: NULL] isEqual: [NSColor redColor]]);
    CHECK([[copy layoutManager] textStorage] == [copy textStorage] && [[copy textContainer] textView] == copy);
    // And without any.
    [view setString: @""];
    copy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: view]];
    CHECK(copy != nil && [[copy string] length] == 0);

    NSRulerMarker *marker = [[[NSRulerMarker alloc] initWithRulerView: [[[NSRulerView alloc] initWithScrollView: nil
                                                                         orientation: NSHorizontalRuler] autorelease]
                                                       markerLocation: 50
                                                                image: [[[NSImage alloc] initWithSize: NSMakeSize(5, 5)] autorelease]
                                                          imageOrigin: NSMakePoint(2, 4)] autorelease];
    [marker setRemovable: YES];
    CHECK([[archivedObject(marker, @"NSImageOrigin") objectForKey: @"NSLocation"] doubleValue] == 50);
    NSRulerMarker *restored = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: marker]];
    CHECK([restored markerLocation] == 50 && [restored isMovable] && [restored isRemovable]);
    CHECK(NSEqualPoints([restored imageOrigin], NSMakePoint(2, 4)));
}

static void checkGlyphNames(void) {
    NSFont *font = [NSFont fontWithName: @"Helvetica" size: 12];
    unichar character = 'A';
    CGGlyph glyph = 0;
    CHECK(CTFontGetGlyphsForCharacters((CTFontRef) font, &character, &glyph, 1));
    CHECK(glyph != 0 && [font glyphWithName: @"A"] == glyph);
    CHECK([font glyphWithName: @"nonesuch"] == 0);
    CHECK([font glyphWithName: @""] == 0);
    CHECK([font glyphWithName: nil] == 0);
}

static void checkFontsAndSpelling(void) {
    NSFont *font = [NSFont systemFontOfSize: 16 weight: NSFontWeightRegular];
    if ([NSFont respondsToSelector: @selector(systemFontOfSize:weight:width:)])
        font = [NSFont systemFontOfSize: 16 weight: NSFontWeightRegular width: 0];
    CHECK(font != nil);
    unichar character = 'A';
    CGGlyph glyph = 0;
    CHECK(CTFontGetGlyphsForCharacters((CTFontRef) font, &character, &glyph, 1));
    NSSize advance = [font advancementForCGGlyph: glyph];
    NSSize advances;
    [font getAdvancements: &advances forCGGlyphs: &glyph count: 1];
    CHECK(NSEqualSizes(advance, advances) && NSEqualSizes(advance, [font advancementForGlyph: glyph]));
    NSRect rect = [font boundingRectForCGGlyph: glyph], rects;
    [font getBoundingRects: &rects forCGGlyphs: &glyph count: 1];
    CHECK(NSEqualRects(rect, rects) && NSEqualRects(rect, [font boundingRectForGlyph: glyph]));
    [font getAdvancements: &advances forCGGlyphs: &glyph count: 0];
    [font getBoundingRects: &rects forCGGlyphs: &glyph count: 0];
    NSGlyph legacy = glyph;
    [font getAdvancements: &advances forGlyphs: &legacy count: 1];
    // macOS 10.14 rounds the widths of these.
    CHECK(fabs(advance.width - advances.width) < 1);
    CTFontRef bridged = CTFontCreateWithName(CFSTR("Helvetica"), 14, NULL);
    // A CTFont takes the methods of NSFont after macOS 10.14.
    if ([NSFont respondsToSelector: @selector(systemFontOfSize:weight:width:)]) {
        NSFont *bridgedFont = (NSFont *) bridged;
        [bridgedFont getAdvancements: &advances forGlyphs: &legacy count: 1];
        CHECK(NSEqualSizes([bridgedFont advancementForCGGlyph: glyph], advances));
    }
    CFRelease(bridged);
    // A font without metrics for vertical text is its own vertical font.
    font = [NSFont fontWithName: @"Helvetica" size: 14];
    CHECK(![font isVertical] && [font verticalFont] == font);
    NSFontDescriptor *descriptor = [font fontDescriptor];
    CHECK([[descriptor postscriptName] isEqualToString: [font fontName]] && ![descriptor requiresFontAssetRequest]);
    CHECK([[archivedObject(descriptor, @"NSFontDescriptorAttributes") objectForKey: @"NSFontDescriptorAttributes"] description] != nil);
    NSFontDescriptor *decodedDescriptor = [NSKeyedUnarchiver unarchiveObjectWithData:
                                           [NSKeyedArchiver archivedDataWithRootObject: descriptor]];
    CHECK([[decodedDescriptor postscriptName] isEqualToString: [descriptor postscriptName]]);

    // The size of a font with a transform is in the transform.
    NSAffineTransform *wide = [NSAffineTransform transform];
    NSAffineTransformStruct transform = {40, 0, 0, 20, 0, 0};
    [wide setTransformStruct: transform];
    NSFont *transformed = [NSFont fontWithDescriptor: descriptor textTransform: wide];
    CHECK([transformed pointSize] == 20 && [[transformed textTransform] transformStruct].m11 == 40);
    glyph = [font glyphWithName: @"A"];
    CHECK(glyph != 0 && [font glyphWithName: @"nonesuch"] == 0);
    const unsigned char matrix[24] = {0x42, 0x20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x41, 0xA0, 0, 0};
    CHECK([[archivedObject(transformed, @"NSMatrix") objectForKey: @"NSMatrix"] isEqual: [NSData dataWithBytes: matrix length: 24]]);
    CHECK(archivedObject(font, @"NSMatrix") == nil);
    NSFont *decodedFont = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: transformed]];
    CHECK([decodedFont pointSize] == 20 && [[decodedFont textTransform] transformStruct].m11 == 40);

    NSGlyphInfo *info = [NSGlyphInfo glyphInfoWithCGGlyph: glyph forFont: font baseString: @"A"];
    CHECK([[info baseString] isEqualToString: @"A"] && [info glyphName] == nil);
    CHECK([NSGlyphInfo glyphInfoWithCGGlyph: 60000 forFont: font baseString: @"A"] == nil);
    CHECK([[archivedObject(info, @"NSGlyph") objectForKey: @"NSGlyph"] intValue] == glyph);
    CHECK([archivedObject(info, @"NSGlyph") objectForKey: @"NSFont"] != nil);
    NSGlyphInfo *decoded = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: info]];
    CHECK([[decoded baseString] isEqualToString: @"A"]);
    info = [NSGlyphInfo glyphInfoWithGlyphName: @"A" forFont: font baseString: @"A"];
    CHECK([[info glyphName] isEqualToString: @"A"]);
    CHECK([NSGlyphInfo glyphInfoWithGlyphName: @"nonesuch" forFont: font baseString: @"A"] == nil);
    info = [NSGlyphInfo glyphInfoWithCharacterIdentifier: 5 collection: NSAdobeJapan1CharacterCollection baseString: @"B"];
    CHECK([info characterIdentifier] == 5 && [info characterCollection] == NSAdobeJapan1CharacterCollection);
    CHECK([[archivedObject(info, @"NSCID_RO") objectForKey: @"NSCID_RO"] intValue] == 0x3000005);
    decoded = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: info]];
    CHECK([decoded characterIdentifier] == 5 && [decoded characterCollection] == NSAdobeJapan1CharacterCollection);

    // The font is there: nothing to download, and the handler comes later, on another thread.
    NSFontAssetRequest *request = [[NSFontAssetRequest alloc] initWithFontDescriptors: [NSArray arrayWithObject: descriptor] options: 0];
    CHECK([request progress] != nil && [[request downloadedFontDescriptors] count] == 0);
#if __BLOCKS__
    __block int callbacks = 0, withError = 0;
    [request downloadFontAssetsWithCompletionHandler: ^BOOL (NSError *error) {
        withError = error != nil;
        callbacks++;
        return NO;
    }];
    for (int i = 0; i < 300 && callbacks == 0; i++)
        runFor(0.01);
    CHECK(callbacks == 1 && !withError && [[request downloadedFontDescriptors] count] == 1);
#endif

    NSFontManager *fontManager = [NSFontManager sharedFontManager];
    CHECK([fontManager convertFontTraits: NSBoldFontMask] == NSBoldFontMask);
    [fontManager removeFontDescriptor: descriptor fromCollection: @"UnregisteredTextTest"];
    NSSpellChecker *spelling = [NSSpellChecker sharedSpellChecker];
    if ([NSSpellChecker respondsToSelector: @selector(isAutomaticInlinePredictionEnabled)]) {
        (void) [NSSpellChecker isAutomaticInlinePredictionEnabled];
        [spelling showInlinePredictionForCandidates: [NSArray array] client: nil];
    }
    (void) [spelling guessesForWord: @"speling"];
    CHECK([spelling languageForWordRange: NSMakeRange(0, 0) inString: @"" orthography: nil] == nil);
    // QUIRK: by the first character that follows. See NSSpellChecker.m.
    const char *deleting = " !),-./:;?]}", *preventing = "#$%&'(*+=>@[\\]^_|";
    for (char c = ' '; c < 127; c++) {
        NSString *following = [NSString stringWithFormat: @"%cb", c];
        CHECK([spelling deletesAutospaceBetweenString: @"a" andString: following language: @"en"] == (strchr(deleting, c) != NULL));
        CHECK([spelling preventsAutocorrectionBeforeString: following language: @"en"] == (strchr(preventing, c) != NULL));
    }
    CHECK(![spelling deletesAutospaceBetweenString: @"a" andString: @"" language: @"en"]);
    NSDictionary *languages = [NSDictionary dictionaryWithObject: [NSArray arrayWithObject: @"fr"] forKey: @"Latn"];
    NSOrthography *french = [NSOrthography orthographyWithDominantScript: @"Latn" languageMap: languages];
    CHECK([[spelling languageForWordRange: NSMakeRange(0, 3) inString: @"oui non" orthography: french] isEqualToString: @"fr"]);
    CHECK([spelling languageForWordRange: NSMakeRange(0, 5) inString: @"hello world" orthography: nil] == nil);
    [spelling learnWord: @"testwordwithnospelling"];
    [spelling forgetWord: @"testwordwithnospelling"];
    CHECK(![spelling hasLearnedWord: @"testwordwithnospelling"]);
}

static void checkAttributes(void) {
    NSMutableAttributedString *string = [[[NSMutableAttributedString alloc] initWithString: @"ab"] autorelease];
    NSRange all = NSMakeRange(0, 2);
    NSTextAttachment *attachment = [[[NSTextAttachment alloc] initWithFileWrapper: nil] autorelease];
    [string addAttribute: NSAttachmentAttributeName value: attachment range: all];
    [string fixAttachmentAttributeInRange: all];
    CHECK([string attribute: NSAttachmentAttributeName atIndex: 0 effectiveRange: NULL] == nil);
    [string updateAttachmentsFromPath: @""];
    [string superscriptRange: all];
    [string superscriptRange: all];
    CHECK([[string attribute: NSSuperscriptAttributeName atIndex: 0 effectiveRange: NULL] integerValue] == 2);
    [string subscriptRange: all];
    CHECK([[string attribute: NSSuperscriptAttributeName atIndex: 1 effectiveRange: NULL] integerValue] == 1);
    [string unscriptRange: all];
    [string unscriptRange: NSMakeRange(2, 0)];
    CHECK([string attribute: NSSuperscriptAttributeName atIndex: 1 effectiveRange: NULL] == nil);
    CHECK([string readFromData: [@"{\\rtf1 x}" dataUsingEncoding: NSASCIIStringEncoding]
                      options: [NSDictionary dictionaryWithObject: NSRTFTextDocumentType forKey: NSDocumentTypeDocumentOption]
           documentAttributes: NULL]);
    NSString *before = [[string string] copy];
    CHECK(![string readFromURL: [NSURL fileURLWithPath: @"/absent/text-system-api-test"] options: nil documentAttributes: NULL]);
    CHECK([[string string] isEqualToString: before]);
    [before release];
}

@interface TextActionDelegate : NSObject <NSTextViewDelegate> {
@public
    BOOL allow;
    NSUInteger asked;
    NSUInteger changed;
    NSUndoManager *undo;
}
@end

@implementation TextActionDelegate
- (BOOL) textView: (NSTextView *) view shouldChangeTextInRange: (NSRange) range replacementString: (NSString *) string {
    CHECK(string == nil);
    asked++;
    return allow;
}
- (void) textDidChange: (NSNotification *) notification {
    changed++;
}
- (NSUndoManager *) undoManagerForTextView: (NSTextView *) view {
    return undo;
}
@end

static void checkTextActions(void) {
    TextActionDelegate *delegate = [[[TextActionDelegate alloc] init] autorelease];
    delegate->undo = [[[NSUndoManager alloc] init] autorelease];
    [delegate->undo setGroupsByEvent: NO];
    delegate->allow = YES;
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 160, 80)] autorelease];
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 160, 80)
                                                      styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered defer: YES] autorelease];
    [[window contentView] addSubview: view];
    [view setDelegate: delegate];
    [view setAllowsUndo: YES];
    [view setRichText: YES];
    [view setString: @"abc"];
    NSRange all = NSMakeRange(0, 3);
    [view setSelectedRange: all];
    [delegate->undo beginUndoGrouping];
    [view superscript: nil];
    [delegate->undo endUndoGrouping];
    CHECK(delegate->asked == 1 && delegate->changed == 1);
    CHECK([[[view textStorage] attribute: NSSuperscriptAttributeName atIndex: 1 effectiveRange: NULL] integerValue] == 1);
    [delegate->undo undo];
    CHECK([[view textStorage] attribute: NSSuperscriptAttributeName atIndex: 1 effectiveRange: NULL] == nil);

    delegate->allow = NO;
    [view subscript: nil];
    CHECK([[view textStorage] attribute: NSSuperscriptAttributeName atIndex: 1 effectiveRange: NULL] == nil);
    delegate->allow = YES;
    [delegate->undo beginUndoGrouping];
    [view subscript: nil];
    [view unscript: nil];
    [view setFont: [NSFont systemFontOfSize: 18]];
    [view copyFont: nil];
    [view setFont: [NSFont systemFontOfSize: 12]];
    [view pasteFont: nil];
    CHECK([[[view textStorage] attribute: NSFontAttributeName atIndex: 1 effectiveRange: NULL] pointSize] == 18);
    [view setSelectedRange: NSMakeRange(0, 0)];
    [view toggleBaseWritingDirection: nil];
    NSParagraphStyle *style = [[view textStorage] attribute: NSParagraphStyleAttributeName atIndex: 0 effectiveRange: NULL];
    CHECK([style baseWritingDirection] == NSWritingDirectionRightToLeft && [style alignment] == NSRightTextAlignment);
    [view toggleBaseWritingDirection: nil];
    style = [[view textStorage] attribute: NSParagraphStyleAttributeName atIndex: 0 effectiveRange: NULL];
    CHECK([style baseWritingDirection] == NSWritingDirectionLeftToRight && [style alignment] == NSLeftTextAlignment);
    [view setSelectedRange: all];
    if ([view respondsToSelector: @selector(highlight:)]) {
        CHECK([view textHighlightAttributes] != nil);
        [view highlight: nil];
        CHECK([[view textStorage] attribute: @"NSTextHighlightStyle" atIndex: 1 effectiveRange: NULL] != nil);
        [view highlight: nil];
        CHECK([[view textStorage] attribute: @"NSTextHighlightStyle" atIndex: 1 effectiveRange: NULL] == nil);
        NSMutableDictionary *custom = [NSMutableDictionary dictionaryWithObject: [NSColor yellowColor]
                                                                         forKey: NSBackgroundColorAttributeName];
        [view setTextHighlightAttributes: custom];
        [custom removeAllObjects];
        CHECK([[view textHighlightAttributes] count] == 1);
        [view setAllowedWritingToolsResultOptions: 1];
        [view setInlinePredictionType: NSTextInputTraitTypeNo];
        CHECK([view allowedWritingToolsResultOptions] == 1 && ![view isWritingToolsActive]);
        CHECK([view inlinePredictionType] == NSTextInputTraitTypeNo);
        NSDictionary *shared = archivedObject(view, @"NSMoreFlags");
        CHECK(([[shared objectForKey: @"NSMoreFlags"] intValue] & 0x18) == 0x8);
        CHECK([[shared objectForKey: @"NSWritingToolsFlags"] intValue] == 0x101);
        NSTextView *decoded = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: view]];
        CHECK([decoded allowedWritingToolsResultOptions] == 1);
        CHECK([decoded inlinePredictionType] == NSTextInputTraitTypeNo);
        CHECK([[decoded textHighlightAttributes] count] == 1);
        NSTextRange *textRange = [[view textLayoutManager] documentRange];
        if (textRange != nil)
            [view drawTextHighlightBackgroundForTextRange: textRange origin: NSZeroPoint];
    }

    (void) [view candidateListTouchBarItem];
    [view updateCandidates];
    [view updateTextTouchBarItems];
    [view updateTouchBarItemIdentifiers];
    [view setSelectedRange: NSMakeRange(0, 0)];
    NSEvent *event = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: NSZeroPoint
                                 modifierFlags: 0 timestamp: 0 windowNumber: [window windowNumber]
                                       context: nil eventNumber: 0 clickCount: 1 pressure: 0];
    NSPoint imageOrigin;
    CHECK([view dragImageForSelectionWithEvent: event origin: &imageOrigin] == nil);
    // The image is as large as the selected text, and its origin is the lower left corner.
    [view setTextContainerInset: NSMakeSize(6, 9)];
    [view setSelectedRange: NSMakeRange(1, 1)];
    NSRange glyphs = [[view layoutManager] glyphRangeForCharacterRange: NSMakeRange(1, 1) actualCharacterRange: NULL];
    NSRect text = [[view layoutManager] boundingRectForGlyphRange: glyphs inTextContainer: [view textContainer]];
    NSImage *image = [view dragImageForSelectionWithEvent: event origin: &imageOrigin];
    CHECK(fabs([image size].width - NSWidth(text)) < 0.01 && fabs([image size].height - NSHeight(text)) < 0.01);
    CHECK(fabs(imageOrigin.x - NSMinX(text) - 6) < 0.01 && fabs(imageOrigin.y - NSMaxY(text) - 9) < 0.01);
    [view setSelectedRange: NSMakeRange(0, 0)];
    CHECK([[view quickLookPreviewableItemsInRanges: [NSArray array]] count] == 0);
    [view toggleQuickLookPreviewPanel: nil];
    [view updateQuickLookPreviewPanel];
    [view stopSpeaking: nil];
    [view setString: @""];
    [view startSpeaking: nil];
    // Plain text takes a level too, in a view that is edited.
    [view setRichText: NO];
    [view superscript: nil];
    CHECK([[[view typingAttributes] objectForKey: NSSuperscriptAttributeName] integerValue] == 1);
    [view unscript: nil];
    [view setEditable: NO];
    [view superscript: nil];
    CHECK([[view typingAttributes] objectForKey: NSSuperscriptAttributeName] == nil);
    [view setEditable: YES];
    [view copyFont: nil];
    [view pasteFont: nil];
    NSTextFinder *finder = [[[NSTextFinder alloc] init] autorelease];
    [finder setIncrementalSearchingEnabled: YES];
    CHECK([finder isIncrementalSearchingEnabled]);
    [delegate->undo endUndoGrouping];
    [view setDelegate: nil];
    CHECK(![view isRulerVisible]);
    [view copy: nil];
    [view cut: nil];
    [view setEditable: NO];
    [view paste: nil];
    CHECK([[view string] length] == 0);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    checkTypesetter();
    checkGlyphs();
    checkTextBlockRects();
    checkTextBlockLayout();
    if (access("/Volumes/SystemRoot", F_OK) == 0)
        checkEditsOfTextBlocks();
    checkTextGoesFirst();
    checkTables();
    checkDrawing();
    checkArchives();
    checkGlyphNames();
    checkFontsAndSpelling();
    checkAttributes();
    checkTextActions();
    [pool drain];
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
