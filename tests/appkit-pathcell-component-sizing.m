// Regression test for NSTextFieldCell / NSPathComponentCell -cellSize ->
// -cellSizeForBounds: delegation and NSPathCell -rectOfPathComponentCell:withFrame:inView:.
//
// Matches macOS 26.1 black-box behavior:
//   1. -[NSTextFieldCell cellSize] (inherited by NSPathComponentCell, NSComboBoxCell,
//      NSSearchFieldCell) calls -cellSizeForBounds: with {{0, 0}, {40000, 40000}}, so
//      subclasses overriding only -cellSizeForBounds: drive both -cellSize and
//      -[NSPathCell rectOfPathComponentCell:withFrame:inView:].
//   2. Subclasses overriding -cellSize directly keep their -cellSize width without
//      invoking -cellSizeForBounds:, and rect height follows frame.size.height.
//   3. In NSPathStylePopUp, only the last component cell receives a non-zero rect
//      (preceding cells return NSZeroRect and are not drawn).
//   4. Stock NSPathComponentCell returns bounded width/height in -cellSizeForBounds:
//      and unbounded height 40000 in -cellSize; NSTextFieldCell, NSComboBoxCell, and
//      NSSearchFieldCell clamp narrow/non-positive/NaN bounds and do not recurse.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int gFailures = 0;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        gFailures++;
}

static BOOL rectClose(NSRect a, NSRect b) {
    return fabs(a.origin.x - b.origin.x) < 0.5 &&
           fabs(a.origin.y - b.origin.y) < 0.5 &&
           fabs(a.size.width - b.size.width) < 0.5 &&
           fabs(a.size.height - b.size.height) < 0.5;
}

@interface BoundsOnlyPathComponentCell : NSPathComponentCell {
    NSSize _customSize;
    int _boundsCalls;
    int _drawCalls;
    NSRect _lastBounds;
}
- (void) setCustomSize: (NSSize) sz;
- (int) boundsCalls;
- (int) drawCalls;
- (NSRect) lastBounds;
@end

@implementation BoundsOnlyPathComponentCell
- (void) setCustomSize: (NSSize) sz { _customSize = sz; }
- (int) boundsCalls { return _boundsCalls; }
- (int) drawCalls { return _drawCalls; }
- (NSRect) lastBounds { return _lastBounds; }

- (NSSize) cellSizeForBounds: (NSRect) rect {
    _boundsCalls++;
    _lastBounds = rect;
    return _customSize;
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view {
    _drawCalls++;
}
@end

@interface SuperCallingPathComponentCell : NSPathComponentCell {
    int _boundsCalls;
}
- (int) boundsCalls;
@end

@implementation SuperCallingPathComponentCell
- (int) boundsCalls { return _boundsCalls; }

- (NSSize) cellSize {
    return [super cellSize];
}

- (NSSize) cellSizeForBounds: (NSRect) rect {
    _boundsCalls++;
    NSSize sz = [super cellSizeForBounds: rect];
    return NSMakeSize(sz.width + 10.0, sz.height);
}
@end

@interface BoundsOnlyTextFieldCell : NSTextFieldCell {
    int _boundsCalls;
    NSRect _lastBounds;
}
- (int) boundsCalls;
- (NSRect) lastBounds;
@end

@implementation BoundsOnlyTextFieldCell
- (int) boundsCalls { return _boundsCalls; }
- (NSRect) lastBounds { return _lastBounds; }
- (NSSize) cellSizeForBounds: (NSRect) rect {
    _boundsCalls++;
    _lastBounds = rect;
    return NSMakeSize(123, 25);
}
@end

@interface SuperCallingTextFieldCell : NSTextFieldCell {
    int _boundsCalls;
}
- (int) boundsCalls;
@end

@implementation SuperCallingTextFieldCell
- (int) boundsCalls { return _boundsCalls; }
- (NSSize) cellSizeForBounds: (NSRect) rect {
    _boundsCalls++;
    NSSize sz = [super cellSizeForBounds: rect];
    return NSMakeSize(sz.width + 6.0, sz.height);
}
@end

@interface BoundsOnlyComboBoxCell : NSComboBoxCell
@end
@implementation BoundsOnlyComboBoxCell
- (NSSize) cellSizeForBounds: (NSRect) rect {
    return NSMakeSize(111, 26);
}
@end

@interface BoundsOnlySearchFieldCell : NSSearchFieldCell
@end
@implementation BoundsOnlySearchFieldCell
- (NSSize) cellSizeForBounds: (NSRect) rect {
    return NSMakeSize(122, 22);
}
@end

@interface DirectSizePathComponentCell : NSPathComponentCell {
    int _sizeCalls;
    int _boundsCalls;
    int _drawCalls;
}
- (int) sizeCalls;
- (int) boundsCalls;
- (int) drawCalls;
- (void) resetCounters;
@end

@implementation DirectSizePathComponentCell
- (int) sizeCalls { return _sizeCalls; }
- (int) boundsCalls { return _boundsCalls; }
- (int) drawCalls { return _drawCalls; }
- (void) resetCounters { _sizeCalls = 0; _boundsCalls = 0; _drawCalls = 0; }

- (NSSize) cellSize {
    _sizeCalls++;
    return NSMakeSize(50, 12);
}

- (NSSize) cellSizeForBounds: (NSRect) rect {
    _boundsCalls++;
    return NSMakeSize(120, 27);
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view {
    _drawCalls++;
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 958, 27);

        // (1) Subclass overriding ONLY -cellSizeForBounds: (like DVTPathComponentCell)
        NSSize expected[4] = {
            NSMakeSize(135, 27),
            NSMakeSize(130, 27),
            NSMakeSize(59, 27),
            NSMakeSize(77, 27),
        };
        NSMutableArray *cells = [NSMutableArray array];
        for (int i = 0; i < 4; i++) {
            BoundsOnlyPathComponentCell *c = [[[BoundsOnlyPathComponentCell alloc] initTextCell: @"seg"] autorelease];
            [c setCustomSize: expected[i]];
            [cells addObject: c];
        }

        // Direct -cellSize call passes {{0, 0}, {40000, 40000}} and returns override size.
        BoundsOnlyPathComponentCell *c0 = [cells objectAtIndex: 0];
        NSSize direct = [c0 cellSize];
        expect([c0 boundsCalls] == 1 &&
               rectClose([c0 lastBounds], NSMakeRect(0, 0, 40000, 40000)) &&
               fabs(direct.width - 135.0) < 0.5 && fabs(direct.height - 27.0) < 0.5,
               "BoundsOnlyPathComponentCell -cellSize delegates to -cellSizeForBounds:{{0,0},{40000,40000}}");

        // Standard style rects lay out edge to edge with overridden widths.
        NSPathCell *pc = [[NSPathCell alloc] init];
        [pc setPathStyle: NSPathStyleStandard];
        [pc setPathComponentCells: cells];
        NSRect r0 = [pc rectOfPathComponentCell: [cells objectAtIndex: 0] withFrame: frame inView: nil];
        NSRect r1 = [pc rectOfPathComponentCell: [cells objectAtIndex: 1] withFrame: frame inView: nil];
        NSRect r2 = [pc rectOfPathComponentCell: [cells objectAtIndex: 2] withFrame: frame inView: nil];
        NSRect r3 = [pc rectOfPathComponentCell: [cells objectAtIndex: 3] withFrame: frame inView: nil];
        expect(rectClose(r0, NSMakeRect(0, 0, 135, 27)),   "Standard cell 0 rect {{0,0},{135,27}}");
        expect(rectClose(r1, NSMakeRect(135, 0, 130, 27)), "Standard cell 1 rect {{135,0},{130,27}}");
        expect(rectClose(r2, NSMakeRect(265, 0, 59, 27)),  "Standard cell 2 rect {{265,0},{59,27}}");
        expect(rectClose(r3, NSMakeRect(324, 0, 77, 27)),  "Standard cell 3 rect {{324,0},{77,27}}");

        // NavigationBar style also lays out edge to edge.
        [pc setPathStyle: NSPathStyleNavigationBar];
        NSRect nr2 = [pc rectOfPathComponentCell: [cells objectAtIndex: 2] withFrame: frame inView: nil];
        expect(rectClose(nr2, NSMakeRect(265, 0, 59, 27)), "NavigationBar cell 2 rect {{265,0},{59,27}}");

        // Hit testing matches the overridden widths.
        expect([pc pathComponentCellAtPoint: NSMakePoint(130, 10) withFrame: frame inView: nil] == [cells objectAtIndex: 0],
               "hit-test x=130 hits cell 0 (width 135)");
        expect([pc pathComponentCellAtPoint: NSMakePoint(140, 10) withFrame: frame inView: nil] == [cells objectAtIndex: 1],
               "hit-test x=140 hits cell 1 (starts at 135)");
        expect([pc pathComponentCellAtPoint: NSMakePoint(330, 10) withFrame: frame inView: nil] == [cells objectAtIndex: 3],
               "hit-test x=330 hits cell 3 (starts at 324)");

        // Hit testing with a flipped NSPathControl and non-zero frame origin.
        NSPathControl *ctrl = [[[NSPathControl alloc] initWithFrame: frame] autorelease];
        NSRect offsetFrame = NSMakeRect(12, 8, 958, 27);
        NSRect offR1 = [pc rectOfPathComponentCell: [cells objectAtIndex: 1] withFrame: offsetFrame inView: ctrl];
        expect([ctrl isFlipped] && rectClose(offR1, NSMakeRect(147, 8, 130, 27)),
               "Standard rect offsets by non-zero frame.origin with flipped NSPathControl");
        expect([pc pathComponentCellAtPoint: NSMakePoint(150, 15) withFrame: offsetFrame inView: ctrl] == [cells objectAtIndex: 1],
               "Flipped NSPathControl hit-test with non-zero origin hits cell 1");

        // Subclass calling [super cellSize] and [super cellSizeForBounds:] does not recurse.
        SuperCallingPathComponentCell *sup = [[[SuperCallingPathComponentCell alloc] initTextCell: @"Main"] autorelease];
        NSSize supSz = [sup cellSize];
        expect([sup boundsCalls] == 1 && supSz.width > 10.0 && fabs(supSz.height - 40000.0) < 0.5,
               "Subclass calling super -cellSize and super -cellSizeForBounds: does not recurse");

        // nil and foreign cell return NSZeroRect.
        BoundsOnlyPathComponentCell *foreign = [[[BoundsOnlyPathComponentCell alloc] initTextCell: @"other"] autorelease];
        [foreign setCustomSize: NSMakeSize(40, 27)];
        expect(NSEqualRects([pc rectOfPathComponentCell: nil withFrame: frame inView: nil], NSZeroRect),
               "nil cell returns NSZeroRect");
        expect(NSEqualRects([pc rectOfPathComponentCell: foreign withFrame: frame inView: nil], NSZeroRect),
               "foreign cell returns NSZeroRect");

        // (2) Subclass overriding -cellSize directly keeps its -cellSize width and frame height.
        NSMutableArray *dcells = [NSMutableArray array];
        for (int i = 0; i < 4; i++) {
            DirectSizePathComponentCell *dc = [[[DirectSizePathComponentCell alloc] initTextCell: @"d"] autorelease];
            [dcells addObject: dc];
        }
        NSPathCell *dpc = [[NSPathCell alloc] init];
        [dpc setPathStyle: NSPathStyleStandard];
        [dpc setPathComponentCells: dcells];
        NSRect dr0 = [dpc rectOfPathComponentCell: [dcells objectAtIndex: 0] withFrame: frame inView: nil];
        NSRect dr1 = [dpc rectOfPathComponentCell: [dcells objectAtIndex: 1] withFrame: frame inView: nil];
        NSRect dr3 = [dpc rectOfPathComponentCell: [dcells objectAtIndex: 3] withFrame: frame inView: nil];
        expect(rectClose(dr0, NSMakeRect(0, 0, 50, 27)) &&
               rectClose(dr1, NSMakeRect(50, 0, 50, 27)) &&
               rectClose(dr3, NSMakeRect(150, 0, 50, 27)),
               "DirectSizePathComponentCell uses -cellSize width (50) and frame height (27)");
        expect([[dcells objectAtIndex: 0] boundsCalls] == 0 && [[dcells objectAtIndex: 3] boundsCalls] == 0,
               "DirectSizePathComponentCell -cellSize override does not call -cellSizeForBounds:");

        // (3) NSPathStylePopUp exposes only the last component cell and draws only it.
        [dpc setPathStyle: NSPathStylePopUp];
        for (DirectSizePathComponentCell *dc in dcells)
            [dc resetCounters];
        NSRect pr0 = [dpc rectOfPathComponentCell: [dcells objectAtIndex: 0] withFrame: frame inView: nil];
        NSRect pr2 = [dpc rectOfPathComponentCell: [dcells objectAtIndex: 2] withFrame: frame inView: nil];
        NSRect pr3 = [dpc rectOfPathComponentCell: [dcells objectAtIndex: 3] withFrame: frame inView: nil];
        expect(NSEqualRects(pr0, NSZeroRect) && NSEqualRects(pr2, NSZeroRect),
               "PopUp style returns NSZeroRect for non-last cells");
        expect(rectClose(pr3, NSMakeRect(0, 0, 50, 27)),
               "PopUp style returns frame-origin rect with last cell width for last cell");
        expect([[dcells objectAtIndex: 0] sizeCalls] == 0 && [[dcells objectAtIndex: 3] sizeCalls] == 1,
               "PopUp style queries -cellSize only for the last cell");

        [dpc drawWithFrame: frame inView: nil];
        expect([[dcells objectAtIndex: 0] drawCalls] == 0 &&
               [[dcells objectAtIndex: 1] drawCalls] == 0 &&
               [[dcells objectAtIndex: 2] drawCalls] == 0 &&
               [[dcells objectAtIndex: 3] drawCalls] == 1,
               "PopUp drawWithFrame: draws only the last cell");

        // PopUp with non-zero frame.origin, hit testing, and empty/nil component cells.
        NSRect popOff = [dpc rectOfPathComponentCell: [dcells objectAtIndex: 3] withFrame: offsetFrame inView: ctrl];
        expect(rectClose(popOff, NSMakeRect(12, 8, 50, 27)),
               "PopUp style preserves non-zero frame.origin for last cell");
        expect([dpc pathComponentCellAtPoint: NSMakePoint(20, 15) withFrame: offsetFrame inView: ctrl] == [dcells objectAtIndex: 3] &&
               [dpc pathComponentCellAtPoint: NSMakePoint(90, 15) withFrame: offsetFrame inView: ctrl] == nil,
               "PopUp hit-test hits only the last cell inside its rect");
        NSPathCell *emptyPop = [[[NSPathCell alloc] init] autorelease];
        [emptyPop setPathStyle: NSPathStylePopUp];
        [emptyPop setPathComponentCells: [NSArray array]];
        expect(NSEqualRects([emptyPop rectOfPathComponentCell: nil withFrame: frame inView: nil], NSZeroRect) &&
               [emptyPop pathComponentCellAtPoint: NSMakePoint(5, 5) withFrame: frame inView: nil] == nil,
               "PopUp with empty pathComponentCells handles nil cell and hit-test safely");

        // (4) Stock NSPathComponentCell -cellSize returns height 40000 and -cellSizeForBounds: clamps to bounds.
        NSPathComponentCell *stock = [[NSPathComponentCell alloc] initTextCell: @"TestXcodeOnLinux"];
        NSSize stockUnbounded = [stock cellSize];
        NSSize stockBounded = [stock cellSizeForBounds: NSMakeRect(0, 0, 958, 27)];
        NSSize stockNarrow = [stock cellSizeForBounds: NSMakeRect(0, 0, 40, 27)];
        NSSize stockInf = [stock cellSizeForBounds: NSMakeRect(0, 0, INFINITY, INFINITY)];
        NSSize stockMax = [stock cellSizeForBounds: NSMakeRect(0, 0, CGFLOAT_MAX, CGFLOAT_MAX)];
        NSSize stockBad = [stock cellSizeForBounds: NSMakeRect(0, 0, -5, NAN)];
        expect(stockUnbounded.width > 50.0 && fabs(stockUnbounded.height - 40000.0) < 0.5,
               "Stock NSPathComponentCell -cellSize returns positive width and height 40000");
        expect(fabs(stockBounded.width - stockUnbounded.width) < 0.5 && fabs(stockBounded.height - 27.0) < 0.5,
               "Stock NSPathComponentCell -cellSizeForBounds: preserves width and uses bounds height");
        expect(fabs(stockNarrow.width - 40.0) < 0.5 && fabs(stockNarrow.height - 27.0) < 0.5,
               "Stock NSPathComponentCell -cellSizeForBounds: clamps width to narrow bounds");
        expect(fabs(stockInf.width - stockUnbounded.width) < 0.5 && fabs(stockInf.height - 40000.0) < 0.5 &&
               fabs(stockMax.width - stockUnbounded.width) < 0.5 && fabs(stockMax.height - 40000.0) < 0.5 &&
               fabs(stockBad.width) < 0.5 && fabs(stockBad.height) < 0.5,
               "Stock NSPathComponentCell -cellSizeForBounds: bounds INFINITY/CGFLOAT_MAX to 40000 and rejects <=0/NaN");
        NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
        [stock setImage: img];
        expect([stock cellSizeForBounds: NSMakeRect(0, 0, 958, 27)].width > stockBounded.width + 1.0,
               "Stock NSPathComponentCell -cellSizeForBounds: adds width when image is set");

        // Non-positive/NaN/+INFINITY widths from subclasses clamp to 0 and are skipped when drawing.
        BoundsOnlyPathComponentCell *nanCell = [[[BoundsOnlyPathComponentCell alloc] initTextCell: @"bad"] autorelease];
        [nanCell setCustomSize: NSMakeSize(NAN, 27)];
        BoundsOnlyPathComponentCell *negCell = [[[BoundsOnlyPathComponentCell alloc] initTextCell: @"neg"] autorelease];
        [negCell setCustomSize: NSMakeSize(-20, 27)];
        BoundsOnlyPathComponentCell *infCell = [[[BoundsOnlyPathComponentCell alloc] initTextCell: @"inf"] autorelease];
        [infCell setCustomSize: NSMakeSize(INFINITY, 27)];
        BoundsOnlyPathComponentCell *okCell = [[[BoundsOnlyPathComponentCell alloc] initTextCell: @"ok"] autorelease];
        [okCell setCustomSize: NSMakeSize(60, 27)];
        [pc setPathStyle: NSPathStyleStandard];
        [pc setPathComponentCells: [NSArray arrayWithObjects: nanCell, negCell, infCell, okCell, nil]];
        NSRect badR = [pc rectOfPathComponentCell: nanCell withFrame: frame inView: nil];
        NSRect negR = [pc rectOfPathComponentCell: negCell withFrame: frame inView: nil];
        NSRect infR = [pc rectOfPathComponentCell: infCell withFrame: frame inView: nil];
        NSRect okR = [pc rectOfPathComponentCell: okCell withFrame: frame inView: nil];
        expect(rectClose(badR, NSMakeRect(0, 0, 0, 27)) &&
               rectClose(negR, NSMakeRect(0, 0, 0, 27)) &&
               rectClose(infR, NSMakeRect(0, 0, 0, 27)) &&
               rectClose(okR, NSMakeRect(0, 0, 60, 27)),
               "NaN/negative/+INFINITY component widths clamp to 0 without poisoning later cells");
        [pc drawWithFrame: frame inView: nil];
        expect([nanCell drawCalls] == 0 && [negCell drawCalls] == 0 && [infCell drawCalls] == 0 && [okCell drawCalls] == 1,
               "Standard drawWithFrame: skips empty/sanitized cells and draws valid cells");

        // (5) NSTextFieldCell subclass overriding ONLY -cellSizeForBounds: (macOS 26.1 X44b step 3)
        BoundsOnlyTextFieldCell *btf = [[[BoundsOnlyTextFieldCell alloc] initTextCell: @"hello"] autorelease];
        NSSize btfSz = [btf cellSize];
        expect([btf boundsCalls] == 1 &&
               rectClose([btf lastBounds], NSMakeRect(0, 0, 40000, 40000)) &&
               fabs(btfSz.width - 123.0) < 0.5 && fabs(btfSz.height - 25.0) < 0.5,
               "BoundsOnlyTextFieldCell -cellSize delegates to -cellSizeForBounds:{{0,0},{40000,40000}}");
        [pc setPathStyle: NSPathStyleStandard];
        [pc setPathComponentCells: [NSArray arrayWithObjects: (NSPathComponentCell *) btf, okCell, nil]];
        NSRect btfR = [pc rectOfPathComponentCell: (NSPathComponentCell *) btf withFrame: frame inView: nil];
        NSRect afterBtfR = [pc rectOfPathComponentCell: okCell withFrame: frame inView: nil];
        expect(rectClose(btfR, NSMakeRect(0, 0, 123, 27)) && rectClose(afterBtfR, NSMakeRect(123, 0, 60, 27)),
               "NSPathCell uses BoundsOnlyTextFieldCell -cellSizeForBounds: width without overlap");

        // Super-calling NSTextFieldCell subclasses (wraps NO and YES) must not recurse, and
        // negative/NaN bounds return NSZeroSize.
        SuperCallingTextFieldCell *stf = [[[SuperCallingTextFieldCell alloc] initTextCell: @"Hello"] autorelease];
        [stf setWraps: NO];
        NSSize stfNoWrap = [stf cellSize];
        NSSize stfZeroH = [stf cellSizeForBounds: NSMakeRect(0, 0, 200, 0)];
        [stf setWraps: YES];
        NSSize stfWrap = [stf cellSize];
        NSSize stfBad = [stf cellSizeForBounds: NSMakeRect(0, 0, -5, NAN)];
        expect([stf boundsCalls] == 4 && stfNoWrap.width > 6.0 && stfWrap.width > 6.0 &&
               stfZeroH.width > 6.0 && fabs(stfZeroH.height) < 0.5 &&
               fabs(stfBad.width - 6.0) < 0.5 && fabs(stfBad.height) < 0.5,
               "NSTextFieldCell super -cellSizeForBounds: does not recurse (wraps NO/YES), clamps per-axis, and guards negative/NaN");

        // NSComboBoxCell and NSSearchFieldCell clamp narrow/negative/NaN bounds and delegate -cellSize.
        NSComboBoxCell *combo = [[[NSComboBoxCell alloc] initTextCell: @"Hello World"] autorelease];
        NSSize comboNarrow = [combo cellSizeForBounds: NSMakeRect(0, 0, 20, 10)];
        NSSize comboBad = [combo cellSizeForBounds: NSMakeRect(0, 0, -4, NAN)];
        NSSearchFieldCell *search = [[[NSSearchFieldCell alloc] initTextCell: @"Hello World"] autorelease];
        NSSize searchNarrow = [search cellSizeForBounds: NSMakeRect(0, 0, 20, 10)];
        NSSize searchBad = [search cellSizeForBounds: NSMakeRect(0, 0, -4, NAN)];
        BoundsOnlyComboBoxCell *bcombo = [[[BoundsOnlyComboBoxCell alloc] initTextCell: @"x"] autorelease];
        BoundsOnlySearchFieldCell *bsearch = [[[BoundsOnlySearchFieldCell alloc] initTextCell: @"x"] autorelease];
        expect(fabs(comboNarrow.width - 20.0) < 0.5 && fabs(comboNarrow.height - 10.0) < 0.5 &&
               fabs(comboBad.width) < 0.5 && fabs(comboBad.height) < 0.5 &&
               fabs([bcombo cellSize].width - 111.0) < 0.5,
               "NSComboBoxCell clamps narrow/negative/NaN bounds and delegates -cellSize");
        expect(fabs(searchNarrow.width - 20.0) < 0.5 && fabs(searchNarrow.height - 10.0) < 0.5 &&
               fabs(searchBad.width) < 0.5 && fabs(searchBad.height) < 0.5 &&
               fabs([bsearch cellSize].width - 122.0) < 0.5,
               "NSSearchFieldCell clamps narrow/negative/NaN bounds and delegates -cellSize");

        [stock release];
        [dpc release];
        [pc release];
    }
    printf(gFailures ? "FAILED: %d\n" : "ALL-PASS\n", gFailures);
    return gFailures ? 1 : 0;
}
