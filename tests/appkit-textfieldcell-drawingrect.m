// Copyright (C) 2026 Darling Developers
//
// Regression test: NSTextFieldCell, NSTokenFieldCell and NSSecureTextFieldCell draw and edit
// inside -drawingRectForBounds:, so subclasses overriding -drawingRectForBounds: (without
// overriding -titleRectForBounds:) shift rendered text, placeholder ink and editor calls
// accordingly, while -titleRectForBounds: remains independent (observed on macOS 26.1).
// Also checks NSComboBoxCell button clearance, full background fill, narrow bounds clamping,
// wraps + maximumNumberOfLines, and NSSearchFieldCell recursion safety.
// Build: clang -framework AppKit appkit-textfieldcell-drawingrect.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static int gDrawRectCalls;
static int gTitleRectCalls;

@interface ShiftedTextFieldCell : NSTextFieldCell
@end
@implementation ShiftedTextFieldCell
- (NSRect) drawingRectForBounds: (NSRect) rect {
    gDrawRectCalls++;
    NSRect d = [super drawingRectForBounds: rect];
    d.origin.x += 30.0;
    d.size.width = MAX(0.0, d.size.width - 30.0);
    return d;
}
- (NSRect) titleRectForBounds: (NSRect) rect {
    gTitleRectCalls++;
    return [super titleRectForBounds: rect];
}
@end

@interface ShiftedTokenFieldCell : NSTokenFieldCell
@end
@implementation ShiftedTokenFieldCell
- (NSRect) drawingRectForBounds: (NSRect) rect {
    gDrawRectCalls++;
    NSRect d = [super drawingRectForBounds: rect];
    d.origin.x += 30.0;
    d.size.width = MAX(0.0, d.size.width - 30.0);
    return d;
}
- (NSRect) titleRectForBounds: (NSRect) rect {
    gTitleRectCalls++;
    return [super titleRectForBounds: rect];
}
@end

@interface ShiftedSecureTextFieldCell : NSSecureTextFieldCell
@end
@implementation ShiftedSecureTextFieldCell
- (NSRect) drawingRectForBounds: (NSRect) rect {
    gDrawRectCalls++;
    NSRect d = [super drawingRectForBounds: rect];
    d.origin.x += 30.0;
    d.size.width = MAX(0.0, d.size.width - 30.0);
    return d;
}
- (NSRect) titleRectForBounds: (NSRect) rect {
    gTitleRectCalls++;
    return [super titleRectForBounds: rect];
}
@end

// Avoid blocking in NSTextView's modal mouse-tracking loop during headless -editWithFrame: testing.
@interface NoTrackTextView : NSTextView
@end
@implementation NoTrackTextView
- (void) mouseDown: (NSEvent *) event {
    (void) event;
}
@end

static int firstInkX(NSBitmapImageRep *rep, int w, int h) {
    for (int x = 0; x < w; x++) {
        for (int y = 0; y < h; y++) {
            NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if (c && ([c redComponent] < 0.9 || [c greenComponent] < 0.9 || [c blueComponent] < 0.9))
                return x;
        }
    }
    return -1;
}

static NSBitmapImageRep *makeWhiteBitmap(int w, int h) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: w
                          pixelsHigh: h
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSCalibratedRGBColorSpace
                         bytesPerRow: 0
                        bitsPerPixel: 0] autorelease];
    NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: gc];
    [[NSColor whiteColor] setFill];
    NSRectFill(NSMakeRect(0, 0, w, h));
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

static int renderInteriorFirstInkX(NSTextFieldCell *cell, NSRect bounds) {
    int w = (int) bounds.size.width;
    int h = (int) bounds.size.height;
    NSBitmapImageRep *rep = makeWhiteBitmap(w, h);
    NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: gc];
    NSView *v = [[[NSView alloc] initWithFrame: bounds] autorelease];
    gDrawRectCalls = 0;
    gTitleRectCalls = 0;
    [cell drawInteriorWithFrame: bounds inView: v];
    [NSGraphicsContext restoreGraphicsState];
    return firstInkX(rep, w, h);
}

static void checkShiftedCell(NSTextFieldCell *cell, BOOL bezeled, NSTextFieldBezelStyle style,
                             NSString *text, NSString *placeholder) {
    NSRect bounds = NSMakeRect(0, 0, 200, 22);
    if (bezeled) {
        [cell setBezeled: YES];
        [cell setBezelStyle: style];
    } else {
        [cell setBezeled: NO];
        [cell setBordered: NO];
    }
    [cell setDrawsBackground: NO];
    [cell setFont: [NSFont systemFontOfSize: 13]];
    [cell setStringValue: text ? text : @""];
    if (placeholder)
        [cell setPlaceholderString: placeholder];

    gDrawRectCalls = 0;
    gTitleRectCalls = 0;
    NSRect dr = [cell drawingRectForBounds: bounds];
    CHECK(gDrawRectCalls == 1 && gTitleRectCalls == 0);
    CHECK(NSMinX(dr) >= 30.0);

    gDrawRectCalls = 0;
    gTitleRectCalls = 0;
    NSRect tr = [cell titleRectForBounds: bounds];
    CHECK(gDrawRectCalls == 0 && gTitleRectCalls == 1);
    CHECK(NSMinX(tr) < 30.0);

    int inkX = renderInteriorFirstInkX(cell, bounds);
    CHECK(gDrawRectCalls == 1 && gTitleRectCalls == 0);
    CHECK(inkX >= 30);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    // Square bezel, rounded bezel, and unbordered text field cells (text + placeholder)
    checkShiftedCell([[[ShiftedTextFieldCell alloc] initTextCell: @""] autorelease], YES, NSTextFieldSquareBezel, @"Filter", nil);
    checkShiftedCell([[[ShiftedTextFieldCell alloc] initTextCell: @""] autorelease], YES, NSTextFieldRoundedBezel, @"Filter", nil);
    checkShiftedCell([[[ShiftedTextFieldCell alloc] initTextCell: @""] autorelease], NO, NSTextFieldSquareBezel, @"Filter", nil);
    checkShiftedCell([[[ShiftedTextFieldCell alloc] initTextCell: @""] autorelease], YES, NSTextFieldSquareBezel, @"", @"Filter");

    // Token field cell (placeholder, string, and array of tokens)
    checkShiftedCell([[[ShiftedTokenFieldCell alloc] initTextCell: @""] autorelease], YES, NSTextFieldSquareBezel, @"", @"Filter");
    checkShiftedCell([[[ShiftedTokenFieldCell alloc] initTextCell: @""] autorelease], YES, NSTextFieldRoundedBezel, @"Filter", nil);
    ShiftedTokenFieldCell *tokArr = [[[ShiftedTokenFieldCell alloc] initTextCell: @""] autorelease];
    [tokArr setBezeled: YES];
    [tokArr setBezelStyle: NSTextFieldSquareBezel];
    [tokArr setFont: [NSFont systemFontOfSize: 13]];
    [tokArr setObjectValue: [NSArray arrayWithObjects: @"alpha", @"beta", nil]];
    CHECK(renderInteriorFirstInkX(tokArr, NSMakeRect(0, 0, 200, 22)) >= 30);
    CHECK(gDrawRectCalls == 1 && gTitleRectCalls == 0);

    // Wrapped + maximumNumberOfLines text field cell
    ShiftedTextFieldCell *wrapped = [[[ShiftedTextFieldCell alloc] initTextCell: @"Long wrapping line of text that overflows the width"] autorelease];
    [wrapped setBezeled: YES];
    [wrapped setBezelStyle: NSTextFieldSquareBezel];
    [wrapped setWraps: YES];
    [wrapped setFont: [NSFont systemFontOfSize: 13]];
    NSTextField *wrappedField = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 200, 22)] autorelease];
    [wrappedField setCell: wrapped];
    [wrappedField setMaximumNumberOfLines: 1];
    CHECK(renderInteriorFirstInkX(wrapped, NSMakeRect(0, 0, 200, 22)) >= 30);
    CHECK(gDrawRectCalls == 1 && gTitleRectCalls == 0);

    // Secure text field cell
    checkShiftedCell([[[ShiftedSecureTextFieldCell alloc] initTextCell: @""] autorelease], YES, NSTextFieldSquareBezel, @"secret", nil);

    // editWithFrame: and selectWithFrame: call -drawingRectForBounds: once and -titleRectForBounds: 0 times
    NSRect b = NSMakeRect(0, 0, 200, 22);
    NSWindow *win = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 240, 60)
                                                 styleMask: NSTitledWindowMask
                                                   backing: NSBackingStoreBuffered
                                                     defer: YES] autorelease];
    NSTextField *tf = [[[NSTextField alloc] initWithFrame: b] autorelease];
    ShiftedTextFieldCell *edCell = [[[ShiftedTextFieldCell alloc] initTextCell: @"Filter"] autorelease];
    [edCell setEditable: YES];
    [edCell setBezeled: YES];
    [edCell setBezelStyle: NSTextFieldSquareBezel];
    [tf setCell: edCell];
    [[win contentView] addSubview: tf];
    NoTrackTextView *ed = [[[NoTrackTextView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    gDrawRectCalls = 0;
    gTitleRectCalls = 0;
    [edCell selectWithFrame: b inView: tf editor: ed delegate: tf start: 0 length: 3];
    CHECK(gDrawRectCalls == 1 && gTitleRectCalls == 0);
    NSRect edFrame = [ed superview] ? [[ed superview] frame] : [ed frame];
    CHECK(NSMinX(edFrame) >= 30.0);
    [edCell endEditing: ed];
    gDrawRectCalls = 0;
    gTitleRectCalls = 0;
    [edCell editWithFrame: b inView: tf editor: ed delegate: tf event: nil];
    CHECK(gDrawRectCalls == 1 && gTitleRectCalls == 0);
    edFrame = [ed superview] ? [[ed superview] frame] : [ed frame];
    CHECK(NSMinX(edFrame) >= 30.0);
    [edCell endEditing: ed];

    // NSComboBoxCell: button clearance, non-negative narrow rects, and full interior background fill
    NSRect comboBounds = NSMakeRect(0, 0, 140, 24);
    NSComboBox *comboBox = [[[NSComboBox alloc] initWithFrame: comboBounds] autorelease];
    NSComboBoxCell *combo = [comboBox cell];
    [combo setDrawsBackground: YES];
    [combo setBackgroundColor: [NSColor redColor]];
    [combo setStringValue: @"Item"];
    NSRect comboDraw = [combo drawingRectForBounds: comboBounds];
    NSRect comboTitle = [combo titleRectForBounds: comboBounds];
    CHECK(NSEqualRects(comboDraw, comboTitle));
    CHECK(NSWidth(comboDraw) < NSWidth(comboBounds) - 10.0);

    // Narrow bounds must not produce negative widths or paint outside the left edge
    NSRect narrowDraw = [combo drawingRectForBounds: NSMakeRect(0, 0, 24, 24)];
    NSRect narrowTitle = [combo titleRectForBounds: NSMakeRect(0, 0, 24, 24)];
    CHECK(NSWidth(narrowDraw) >= 0.0 && NSHeight(narrowDraw) >= 0.0);
    CHECK(NSWidth(narrowTitle) >= 0.0 && NSHeight(narrowTitle) >= 0.0);
    NSRect zeroDraw = [combo drawingRectForBounds: NSZeroRect];
    CHECK(NSWidth(zeroDraw) >= 0.0 && NSHeight(zeroDraw) >= 0.0);

    // Background fill covers the interior up to the combo button (no 2pt white gap at x=113..114)
    NSBitmapImageRep *comboRep = makeWhiteBitmap(140, 24);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: comboRep]];
    [combo drawWithFrame: comboBounds inView: comboBox];
    [NSGraphicsContext restoreGraphicsState];
    NSColor *preBtn = [[comboRep colorAtX: 113 y: 12] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    CHECK(preBtn != nil && [preBtn redComponent] > 0.8 && [preBtn greenComponent] < 0.2);

    // Narrow combo box draw at x=10 inside 40x24 bitmap (width 26 -> 23 after bezel inset, button at x=11,
    // leaving 1pt < 6pt inset so narrow clamp fires) must not paint left of x=10
    NSBitmapImageRep *narrowRep = makeWhiteBitmap(40, 24);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: narrowRep]];
    NSComboBox *narrowBox = [[[NSComboBox alloc] initWithFrame: NSMakeRect(10, 0, 26, 24)] autorelease];
    [[narrowBox cell] setDrawsBackground: YES];
    [[narrowBox cell] setBackgroundColor: [NSColor redColor]];
    [[narrowBox cell] drawWithFrame: NSMakeRect(10, 0, 26, 24) inView: narrowBox];
    [NSGraphicsContext restoreGraphicsState];
    CHECK(firstInkX(narrowRep, 10, 24) == -1);

    // Degenerate narrow NSTextFieldCell (4x22, empty backRect) must not paint left of x=10
    NSBitmapImageRep *tinyRep = makeWhiteBitmap(30, 22);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: tinyRep]];
    NSTextFieldCell *tinyCell = [[[NSTextFieldCell alloc] initTextCell: @""] autorelease];
    [tinyCell setBezeled: YES];
    [tinyCell setDrawsBackground: YES];
    [tinyCell setBackgroundColor: [NSColor redColor]];
    NSView *tinyView = [[[NSView alloc] initWithFrame: NSMakeRect(10, 0, 4, 22)] autorelease];
    [tinyCell drawWithFrame: NSMakeRect(10, 0, 4, 22) inView: tinyView];
    [NSGraphicsContext restoreGraphicsState];
    CHECK(firstInkX(tinyRep, 10, 22) == -1);

    // NSSearchFieldCell must not recurse and renders cleanly via drawInteriorWithFrame:
    NSSearchField *sf = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 200, 22)] autorelease];
    NSSearchFieldCell *sfc = [sf cell];
    [sfc setStringValue: @"Query"];
    NSRect sfDraw = [sfc drawingRectForBounds: [sf bounds]];
    NSRect sfTitle = [sfc titleRectForBounds: [sf bounds]];
    CHECK(NSEqualRects(sfDraw, sfTitle));
    CHECK(NSMinX(sfDraw) == 20.0);
    CHECK(renderInteriorFirstInkX(sfc, [sf bounds]) >= 20);

    [pool release];
    if (failures) {
        fprintf(stderr, "FAIL: %d check(s) failed\n", failures);
        return 1;
    }
    printf("PASS appkit-textfieldcell-drawingrect\n");
    return 0;
}
