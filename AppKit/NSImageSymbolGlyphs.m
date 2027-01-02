/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Darling's own drawings of a few system symbols, glyphs for common symbol names
 * rendered from the Adwaita symbolic icons and supplementary Tabler icons in
 * SystemSymbols (see SystemSymbols/COPYING.Adwaita and
 * SystemSymbols/LICENSE.Tabler), and the generic glyph drawn for every other
 * symbol name. They are not Apple's symbol artwork.
 */
#import "NSSVGRenderer.h"
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSImage.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSString.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

typedef void (*GlyphDrawer)(NSRect box, CGFloat line);

// Declared here because composed symbols draw other symbols.
void NSImageSymbolDrawGlyph(NSString *name, NSRect rect);

// A point at fractions (x, y) of the box, y up.
static NSPoint at(NSRect box, CGFloat x, CGFloat y) {
    return NSMakePoint(NSMinX(box) + x * NSWidth(box), NSMinY(box) + y * NSHeight(box));
}

static NSBezierPath *strokePath(CGFloat line) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path setLineWidth: line];
    [path setLineJoinStyle: NSRoundLineJoinStyle];
    [path setLineCapStyle: NSRoundLineCapStyle];
    return path;
}

static void drawPlaceholder(NSRect box, CGFloat line) {
    CGFloat radius = NSWidth(box) / 5.0;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: box xRadius: radius yRadius: radius];
    [path setLineWidth: line];
    [path stroke];
}

// A rounded square with a plus in it.
static void drawPlusSquare(NSRect box, CGFloat line) {
    drawPlaceholder(box, line);
    NSBezierPath *plus = strokePath(line);
    [plus moveToPoint: at(box, 0.5, 0.25)];
    [plus lineToPoint: at(box, 0.5, 0.75)];
    [plus moveToPoint: at(box, 0.25, 0.5)];
    [plus lineToPoint: at(box, 0.75, 0.5)];
    [plus stroke];
}

// A filled triangle pointing up over a filled bar.
static void drawEjectFill(NSRect box, CGFloat line) {
    NSBezierPath *triangle = [NSBezierPath bezierPath];
    [triangle moveToPoint: at(box, 0.5, 0.92)];
    [triangle lineToPoint: at(box, 0.95, 0.4)];
    [triangle lineToPoint: at(box, 0.05, 0.4)];
    [triangle closePath];
    [triangle fill];
    NSRect bar = NSMakeRect(NSMinX(box) + 0.05 * NSWidth(box), NSMinY(box) + 0.08 * NSHeight(box),
                            0.9 * NSWidth(box), 0.16 * NSHeight(box));
    [[NSBezierPath bezierPathWithRoundedRect: bar xRadius: line yRadius: line] fill];
}

// A folder outline: a body with a tab on its top left.
static NSBezierPath *folderPath(NSRect box, CGFloat line) {
    NSBezierPath *path = strokePath(line);
    [path moveToPoint: at(box, 0.0, 0.12)];
    [path lineToPoint: at(box, 1.0, 0.12)];
    [path lineToPoint: at(box, 1.0, 0.72)];
    [path lineToPoint: at(box, 0.48, 0.72)];
    [path lineToPoint: at(box, 0.4, 0.86)];
    [path lineToPoint: at(box, 0.0, 0.86)];
    [path closePath];
    return path;
}

static void drawFolder(NSRect box, CGFloat line) {
    NSBezierPath *path = folderPath(box, line);
    [path moveToPoint: at(box, 0.0, 0.62)];
    [path lineToPoint: at(box, 1.0, 0.62)];
    [path stroke];
}

// A globe: a circle with a meridian ellipse, the equator and two parallels.
static void drawNetwork(NSRect box, CGFloat line) {
    CGFloat side = MIN(NSWidth(box), NSHeight(box));
    NSRect circle = NSMakeRect(NSMidX(box) - side / 2, NSMidY(box) - side / 2, side, side);
    NSBezierPath *path = strokePath(line);
    [path appendBezierPathWithOvalInRect: circle];
    [path appendBezierPathWithOvalInRect: NSInsetRect(circle, side * 0.25, 0)];
    [path moveToPoint: NSMakePoint(NSMinX(circle), NSMidY(circle))];
    [path lineToPoint: NSMakePoint(NSMaxX(circle), NSMidY(circle))];
    // The parallels at a quarter of the diameter above and below the equator.
    CGFloat offset = side / 4, half = sqrt(side * side / 4 - offset * offset);
    [path moveToPoint: NSMakePoint(NSMidX(circle) - half, NSMidY(circle) + offset)];
    [path lineToPoint: NSMakePoint(NSMidX(circle) + half, NSMidY(circle) + offset)];
    [path moveToPoint: NSMakePoint(NSMidX(circle) - half, NSMidY(circle) - offset)];
    [path lineToPoint: NSMakePoint(NSMidX(circle) + half, NSMidY(circle) - offset)];
    [path stroke];
}

// A compass: a circle with a needle along its diagonal.
static void drawCompass(NSRect box, CGFloat line) {
    CGFloat side = MIN(NSWidth(box), NSHeight(box));
    NSRect circle = NSMakeRect(NSMidX(box) - side / 2, NSMidY(box) - side / 2, side, side);
    NSBezierPath *ring = strokePath(line);
    [ring appendBezierPathWithOvalInRect: circle];
    [ring stroke];
    NSBezierPath *needle = [NSBezierPath bezierPath];
    [needle moveToPoint: at(circle, 0.76, 0.76)];
    [needle lineToPoint: at(circle, 0.41, 0.59)];
    [needle lineToPoint: at(circle, 0.24, 0.24)];
    [needle lineToPoint: at(circle, 0.59, 0.41)];
    [needle closePath];
    [needle fill];
}

// A classical building: a pediment over four columns on a base.
static void drawColumns(NSRect box, CGFloat line) {
    NSBezierPath *path = strokePath(line);
    [path moveToPoint: at(box, 0.0, 0.72)];
    [path lineToPoint: at(box, 0.5, 0.95)];
    [path lineToPoint: at(box, 1.0, 0.72)];
    [path closePath];
    [path moveToPoint: at(box, 0.08, 0.6)];
    [path lineToPoint: at(box, 0.92, 0.6)];
    for (int column = 0; column < 4; column++) {
        CGFloat x = 0.18 + 0.213 * column;
        [path moveToPoint: at(box, x, 0.52)];
        [path lineToPoint: at(box, x, 0.27)];
    }
    [path moveToPoint: at(box, 0.05, 0.17)];
    [path lineToPoint: at(box, 0.95, 0.17)];
    [path stroke];
}

// The classical building, filled.
static void drawColumnsFill(NSRect box, CGFloat line) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint: at(box, 0.0, 0.7)];
    [path lineToPoint: at(box, 0.5, 1.0)];
    [path lineToPoint: at(box, 1.0, 0.7)];
    [path closePath];
    [path fill];
    for (int column = 0; column < 4; column++) {
        CGFloat x = 0.09 + 0.233 * column;
        [NSBezierPath fillRect: NSMakeRect(NSMinX(box) + x * NSWidth(box), NSMinY(box) + 0.23 * NSHeight(box),
                                           0.12 * NSWidth(box), 0.4 * NSHeight(box))];
    }
    [NSBezierPath fillRect: NSMakeRect(NSMinX(box), NSMinY(box), NSWidth(box), 0.16 * NSHeight(box))];
}

static NSBezierPath *polyline(NSRect box, CGFloat line, const CGFloat (*points)[2], int count, BOOL close);

// A filled house with its doorway left out.
static void drawHouseFill(NSRect box, CGFloat line) {
    static const CGFloat house[9][2] = {{0.5, 1}, {1, 0.56}, {1, 0}, {0.62, 0}, {0.62, 0.34},
                                        {0.38, 0.34}, {0.38, 0}, {0, 0}, {0, 0.56}};
    NSBezierPath *path = polyline(box, line, house, 9, YES);
    [path fill];
}

// A filled shopping bag with a handle above it.
static void drawBagFill(NSRect box, CGFloat line) {
    static const CGFloat body[4][2] = {{0.16, 0.7}, {0.84, 0.7}, {0.96, 0}, {0.04, 0}};
    [polyline(box, line, body, 4, YES) fill];
    NSBezierPath *handle = strokePath(line);
    [handle moveToPoint: at(box, 0.31, 0.6)];
    [handle lineToPoint: at(box, 0.31, 0.79)];
    [handle appendBezierPathWithArcWithCenter: at(box, 0.5, 0.79) radius: 0.19 * NSWidth(box) startAngle: 180
                                     endAngle: 0 clockwise: YES];
    [handle lineToPoint: at(box, 0.69, 0.6)];
    [handle stroke];
}

// The outline of a loudspeaker without sound waves.
static void drawSpeaker(NSRect box, CGFloat line) {
    NSBezierPath *path = strokePath(line);
    [path moveToPoint: at(box, 0.14, 0.34)];
    [path lineToPoint: at(box, 0.4, 0.34)];
    [path lineToPoint: at(box, 0.8, 0.02)];
    [path lineToPoint: at(box, 0.8, 0.98)];
    [path lineToPoint: at(box, 0.4, 0.66)];
    [path lineToPoint: at(box, 0.14, 0.66)];
    [path closePath];
    [path stroke];
}

// A laptop: a screen over a base line.
static void drawLaptop(NSRect box, CGFloat line) {
    NSRect screen = NSMakeRect(NSMinX(box) + 0.1 * NSWidth(box), NSMinY(box) + 0.38 * NSHeight(box),
                               0.8 * NSWidth(box), 0.54 * NSHeight(box));
    NSBezierPath *outline = [NSBezierPath bezierPathWithRoundedRect: screen xRadius: NSWidth(box) / 14.0
                                                            yRadius: NSWidth(box) / 14.0];
    [outline setLineWidth: line];
    [outline stroke];
    NSBezierPath *base = strokePath(line);
    [base moveToPoint: at(box, 0.0, 0.28)];
    [base lineToPoint: at(box, 1.0, 0.28)];
    [base stroke];
}

// A laptop with a small headset in front of it: the laptop and a filled visor.
static void drawLaptopHeadset(NSRect box, CGFloat line) {
    drawLaptop(box, line);
    NSRect visor = NSMakeRect(NSMinX(box) + 0.55 * NSWidth(box), NSMinY(box) + 0.04 * NSHeight(box),
                              0.4 * NSWidth(box), 0.18 * NSHeight(box));
    [[NSBezierPath bezierPathWithRoundedRect: visor xRadius: NSHeight(visor) / 2 yRadius: NSHeight(visor) / 2] fill];
}

// The part of box between the fractions (x0, y0) and (x1, y1), y up.
static NSRect part(NSRect box, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1) {
    return NSMakeRect(NSMinX(box) + x0 * NSWidth(box), NSMinY(box) + y0 * NSHeight(box),
                      (x1 - x0) * NSWidth(box), (y1 - y0) * NSHeight(box));
}

static void strokeBox(NSRect rect, CGFloat line) {
    CGFloat radius = MIN(NSWidth(rect), NSHeight(rect)) / 6.0;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: rect xRadius: radius yRadius: radius];
    [path setLineWidth: line];
    [path stroke];
}

static void strokeLine(NSRect box, CGFloat line, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1) {
    NSBezierPath *path = strokePath(line);
    [path moveToPoint: at(box, x0, y0)];
    [path lineToPoint: at(box, x1, y1)];
    [path stroke];
}

// A box outline with the part between the fractions filled, the editor layout glyphs.
static void drawPanel(NSRect box, CGFloat line, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1) {
    strokeBox(box, line);
    [NSBezierPath fillRect: part(NSInsetRect(box, line, line), x0, y0, x1, y1)];
}

static void drawPanelRight(NSRect box, CGFloat line) { drawPanel(box, line, 0.5, 0, 1, 1); }
static void drawPanelBottom(NSRect box, CGFloat line) { drawPanel(box, line, 0, 0, 1, 0.5); }
static void drawPanelBottomThird(NSRect box, CGFloat line) { drawPanel(box, line, 0, 0, 1, 0.33); }
static void drawPanelTopThird(NSRect box, CGFloat line) { drawPanel(box, line, 0, 0.67, 1, 1); }
static void drawPanelTrailingThird(NSRect box, CGFloat line) { drawPanel(box, line, 0.67, 0, 1, 1); }

// The left half filled, the right half cut in two.
static void drawPanelLeftSplit(NSRect box, CGFloat line) {
    drawPanel(box, line, 0, 0, 0.5, 1);
    strokeLine(box, line, 0.5, 0.5, 1, 0.5);
}

static void drawRectangle(NSRect box, CGFloat line) { strokeBox(part(box, 0, 0.18, 1, 0.82), line); }

static void drawRectangleRows(NSRect box, CGFloat line) {
    drawRectangle(box, line);
    strokeLine(box, line, 0, 0.5, 1, 0.5);
}

// A box with a strip of tabs along its top.
static void drawTabbar(NSRect box, CGFloat line) {
    drawRectangle(box, line);
    strokeLine(box, line, 0, 0.62, 1, 0.62);
    strokeLine(box, line, 0.2, 0.72, 0.4, 0.72);
}

static void drawSquareDashed(NSRect box, CGFloat line) {
    CGFloat dash[] = { line * 1.5, line * 1.5 };
    CGFloat side = MIN(NSWidth(box), NSHeight(box));
    NSRect square = NSMakeRect(NSMidX(box) - side / 2, NSMidY(box) - side / 2, side, side);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: square xRadius: side / 6 yRadius: side / 6];
    [path setLineWidth: line];
    [path setLineDash: dash count: 2 phase: 0];
    [path stroke];
}

// Two boxes, the back one drawn only where the front one does not cover it; extra is 1 for a plus in the front
// box, 2 for a slash over both.
static void drawOverlap(NSRect box, CGFloat line, int extra) {
    NSBezierPath *back = strokePath(line);
    [back moveToPoint: at(box, 0.3, 0.3)];
    [back lineToPoint: at(box, 0, 0.3)];
    [back lineToPoint: at(box, 0, 1)];
    [back lineToPoint: at(box, 0.7, 1)];
    [back lineToPoint: at(box, 0.7, 0.7)];
    [back stroke];
    strokeBox(part(box, 0.3, 0, 1, 0.7), line);
    if (extra == 1) {
        strokeLine(box, line, 0.65, 0.2, 0.65, 0.5);
        strokeLine(box, line, 0.5, 0.35, 0.8, 0.35);
    } else if (extra == 2) {
        strokeLine(box, line, 0, 0, 1, 1);
    }
}

static void drawOverlapPlain(NSRect box, CGFloat line) { drawOverlap(box, line, 0); }
static void drawOverlapPlus(NSRect box, CGFloat line) { drawOverlap(box, line, 1); }
static void drawOverlapSlash(NSRect box, CGFloat line) { drawOverlap(box, line, 2); }

// A page with lines of text on it (none for a blank page).
static void drawPage(NSRect box, CGFloat line, int lines) {
    strokeBox(part(box, 0.15, 0, 0.85, 1), line);
    for (int i = 0; i < lines; i++)
        strokeLine(box, line, 0.3, 0.72 - 0.2 * i, 0.7, 0.72 - 0.2 * i);
}

static void drawPageText(NSRect box, CGFloat line) { drawPage(box, line, 3); }

// A capital A spanning the fractions x0 to x1 and height h from the baseline.
static void strokeLetterA(NSRect box, CGFloat line, CGFloat x0, CGFloat x1, CGFloat height) {
    NSBezierPath *path = strokePath(line);
    CGFloat base = 0.08;
    [path moveToPoint: at(box, x0, base)];
    [path lineToPoint: at(box, (x0 + x1) / 2, base + height)];
    [path lineToPoint: at(box, x1, base)];
    [path moveToPoint: at(box, x0 + (x1 - x0) * 0.22, base + height * 0.38)];
    [path lineToPoint: at(box, x1 - (x1 - x0) * 0.22, base + height * 0.38)];
    [path stroke];
}

static void drawSizeLarger(NSRect box, CGFloat line) {
    strokeLetterA(box, line, 0, 0.38, 0.45);
    strokeLetterA(box, line, 0.4, 1, 0.84);
}

static void drawSizeSmaller(NSRect box, CGFloat line) {
    strokeLetterA(box, line, 0, 0.6, 0.84);
    strokeLetterA(box, line, 0.64, 1, 0.45);
}

static void drawAlignHorizontalLeft(NSRect box, CGFloat line) {
    strokeLine(box, line, 0, 0, 0, 1);
    [NSBezierPath fillRect: part(box, 0.2, 0.55, 1, 0.85)];
    [NSBezierPath fillRect: part(box, 0.2, 0.15, 0.65, 0.45)];
}

// A number sign: two upright bars crossed by two flat ones.
static void drawNumber(NSRect box, CGFloat line) {
    strokeLine(box, line, 0.35, 0.05, 0.35, 0.95);
    strokeLine(box, line, 0.65, 0.05, 0.65, 0.95);
    strokeLine(box, line, 0.05, 0.35, 0.95, 0.35);
    strokeLine(box, line, 0.05, 0.65, 0.95, 0.65);
}

// An arrow head with its tip at fraction (x, y), pointing along the axis direction (dx, dy).
static void arrowHead(NSRect box, CGFloat line, CGFloat x, CGFloat y, CGFloat dx, CGFloat dy, CGFloat back) {
    NSBezierPath *path = strokePath(line);
    [path moveToPoint: at(box, x - back * dx - back * dy, y - back * dy + back * dx)];
    [path lineToPoint: at(box, x, y)];
    [path lineToPoint: at(box, x - back * dx + back * dy, y - back * dy - back * dx)];
    [path stroke];
}

static void drawArrowsLeftRight(NSRect box, CGFloat line) {
    strokeLine(box, line, 0, 0.68, 1, 0.68);
    arrowHead(box, line, 1, 0.68, 1, 0, 0.22);
    strokeLine(box, line, 0, 0.32, 1, 0.32);
    arrowHead(box, line, 0, 0.32, -1, 0, 0.22);
}

static void drawArrowsUpDown(NSRect box, CGFloat line) {
    strokeLine(box, line, 0.32, 0, 0.32, 1);
    arrowHead(box, line, 0.32, 1, 0, 1, 0.22);
    strokeLine(box, line, 0.68, 0, 0.68, 1);
    arrowHead(box, line, 0.68, 0, 0, -1, 0.22);
}

// An arrow that runs down, then turns towards the side given by direction (1 right, -1 left).
static void drawTurn(NSRect box, CGFloat line, int direction) {
    CGFloat start = direction > 0 ? 0.1 : 0.9, end = direction > 0 ? 0.9 : 0.1;
    NSBezierPath *path = strokePath(line);
    [path moveToPoint: at(box, start, 0.95)];
    [path lineToPoint: at(box, start, 0.3)];
    [path lineToPoint: at(box, end, 0.3)];
    [path stroke];
    arrowHead(box, line, end, 0.3, direction, 0, 0.22);
}

static void drawTurnDownRight(NSRect box, CGFloat line) { drawTurn(box, line, 1); }
static void drawTurnDownLeft(NSRect box, CGFloat line) { drawTurn(box, line, -1); }

// An arrow that runs right, then turns down.
static void drawTurnRightDown(NSRect box, CGFloat line) {
    NSBezierPath *path = strokePath(line);
    [path moveToPoint: at(box, 0.05, 0.9)];
    [path lineToPoint: at(box, 0.7, 0.9)];
    [path lineToPoint: at(box, 0.7, 0.1)];
    [path stroke];
    arrowHead(box, line, 0.7, 0.1, 0, -1, 0.22);
}

// Two chevrons pointing right, side by side.
static void drawChevronsRight(NSRect box, CGFloat line) {
    static const CGFloat first[3][2] = {{0.1, 0.82}, {0.44, 0.5}, {0.1, 0.18}};
    static const CGFloat second[3][2] = {{0.56, 0.82}, {0.9, 0.5}, {0.56, 0.18}};
    [polyline(box, line, first, 3, NO) stroke];
    [polyline(box, line, second, 3, NO) stroke];
}

// A circle (dashed when dotted) with an arrow up or down in it.
static void drawCircleArrow(NSRect box, CGFloat line, int direction, BOOL dotted) {
    CGFloat side = MIN(NSWidth(box), NSHeight(box));
    NSRect circle = NSMakeRect(NSMidX(box) - side / 2, NSMidY(box) - side / 2, side, side);
    NSBezierPath *ring = strokePath(line);
    CGFloat dash[] = { line * 1.5, line * 1.5 };
    if (dotted) {
        [ring setLineCapStyle: NSButtLineCapStyle];
        [ring setLineDash: dash count: 2 phase: 0];
    }
    [ring appendBezierPathWithOvalInRect: circle];
    [ring stroke];
    strokeLine(circle, line, 0.5, 0.25, 0.5, 0.75);
    arrowHead(circle, line, 0.5, direction > 0 ? 0.75 : 0.25, 0, direction, 0.18);
}

static void drawCircleArrowUp(NSRect box, CGFloat line) { drawCircleArrow(box, line, 1, NO); }
static void drawCircleArrowDown(NSRect box, CGFloat line) { drawCircleArrow(box, line, -1, NO); }
static void drawCircleArrowUpDotted(NSRect box, CGFloat line) { drawCircleArrow(box, line, 1, YES); }
static void drawCircleArrowDownDotted(NSRect box, CGFloat line) { drawCircleArrow(box, line, -1, YES); }

static void drawArrowToLine(NSRect box, CGFloat line) {
    strokeLine(box, line, 0.5, 0.95, 0.5, 0.3);
    arrowHead(box, line, 0.5, 0.3, 0, -1, 0.25);
    strokeLine(box, line, 0.12, 0.08, 0.88, 0.08);
}

static void drawFolderFill(NSRect box, CGFloat line) {
    NSBezierPath *path = folderPath(box, line);
    [path fill];
    [path stroke];
}

// A filled disc with a cross cut out of it (the winding rule makes the cross a hole).
static void drawXmarkCircleFill(NSRect box, CGFloat line) {
    CGFloat side = MIN(NSWidth(box), NSHeight(box));
    NSRect circle = NSMakeRect(NSMidX(box) - side / 2, NSMidY(box) - side / 2, side, side);
    static const CGFloat cross[12][2] = {
        {-1, 5}, {1, 5}, {1, 1}, {5, 1}, {5, -1}, {1, -1}, {1, -5}, {-1, -5}, {-1, -1}, {-5, -1}, {-5, 1}, {-1, 1},
    };
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path setWindingRule: NSEvenOddWindingRule];
    [path appendBezierPathWithOvalInRect: circle];
    for (int i = 0; i < 12; i++) {
        // The plus turned by 45 degrees, 0.06 of the diameter to a unit.
        CGFloat x = (cross[i][0] - cross[i][1]) * 0.7071, y = (cross[i][0] + cross[i][1]) * 0.7071;
        NSPoint point = at(circle, 0.5 + x * 0.06, 0.5 + y * 0.06);
        if (i == 0)
            [path moveToPoint: point];
        else
            [path lineToPoint: point];
    }
    [path closePath];
    [path fill];
}

// A pointer: an arrow head tilted to the upper right with a notch at its base.
static void drawLocation(NSRect box, CGFloat line) {
    NSBezierPath *path = strokePath(line);
    [path moveToPoint: at(box, 0.1, 0.45)];
    [path lineToPoint: at(box, 0.9, 0.9)];
    [path lineToPoint: at(box, 0.55, 0.1)];
    [path lineToPoint: at(box, 0.45, 0.55)];
    [path closePath];
    [path stroke];
}

// A watch face between two strap stubs.
static void drawWatch(NSRect box, CGFloat line) {
    strokeBox(part(box, 0.22, 0.2, 0.78, 0.8), line);
    for (int i = 0; i < 2; i++) {
        strokeLine(box, line, 0.35, i ? 0.2 : 0.8, 0.35, i ? 0 : 1);
        strokeLine(box, line, 0.65, i ? 0.2 : 0.8, 0.65, i ? 0 : 1);
    }
}

// A shape (0 box, 1 diamond, 2 circle) with a check (0) or a cross (1) in it.
static void drawBadge(NSRect box, CGFloat line, int shape, int mark) {
    if (shape == 0) {
        strokeBox(box, line);
    } else if (shape == 1) {
        NSBezierPath *diamond = strokePath(line);
        [diamond moveToPoint: at(box, 0.5, 1)];
        [diamond lineToPoint: at(box, 1, 0.5)];
        [diamond lineToPoint: at(box, 0.5, 0)];
        [diamond lineToPoint: at(box, 0, 0.5)];
        [diamond closePath];
        [diamond stroke];
    } else {
        CGFloat side = MIN(NSWidth(box), NSHeight(box));
        NSBezierPath *ring = strokePath(line);
        [ring appendBezierPathWithOvalInRect: NSMakeRect(NSMidX(box) - side / 2, NSMidY(box) - side / 2, side, side)];
        [ring stroke];
    }
    if (mark == 0) {
        NSBezierPath *check = strokePath(line);
        [check moveToPoint: at(box, 0.28, 0.5)];
        [check lineToPoint: at(box, 0.45, 0.32)];
        [check lineToPoint: at(box, 0.74, 0.68)];
        [check stroke];
    } else {
        strokeLine(box, line, 0.32, 0.32, 0.68, 0.68);
        strokeLine(box, line, 0.32, 0.68, 0.68, 0.32);
    }
}

static void drawCheckDiamond(NSRect box, CGFloat line) { drawBadge(box, line, 1, 0); }
static void drawCheckSeal(NSRect box, CGFloat line) { drawBadge(box, line, 2, 0); }
static void drawXDiamond(NSRect box, CGFloat line) { drawBadge(box, line, 1, 1); }
static void drawXSeal(NSRect box, CGFloat line) { drawBadge(box, line, 2, 1); }

// A path through the fractions of box, optionally closed.
static NSBezierPath *polyline(NSRect box, CGFloat line, const CGFloat (*points)[2], int count, BOOL close) {
    NSBezierPath *path = strokePath(line);
    for (int i = 0; i < count; i++) {
        NSPoint point = at(box, points[i][0], points[i][1]);
        if (i == 0)
            [path moveToPoint: point];
        else
            [path lineToPoint: point];
    }
    if (close)
        [path closePath];
    return path;
}

// A window: a rounded outline with a title bar line.
static void drawMacWindow(NSRect box, CGFloat line) {
    strokeBox(box, line);
    strokeLine(box, line, 0, 0.72, 1, 0.72);
}

// An inbox tray: a box with a high front and a notch cut in the middle of the front edge.
static void drawTray(NSRect box, CGFloat line) {
    static const CGFloat outline[6][2] = {{0, 0.45}, {0.18, 0.85}, {0.82, 0.85}, {1, 0.45}, {1, 0.1}, {0, 0.1}};
    static const CGFloat notch[6][2] = {{0, 0.45}, {0.3, 0.45}, {0.36, 0.3}, {0.64, 0.3}, {0.7, 0.45}, {1, 0.45}};
    NSBezierPath *path = polyline(box, line, outline, 6, YES);
    [path appendBezierPath: polyline(box, line, notch, 6, NO)];
    [path stroke];
}

// An archive box: a lid over a body with a handle slot.
static void drawArchiveBox(NSRect box, CGFloat line) {
    static const CGFloat lid[4][2] = {{0, 0.62}, {1, 0.62}, {1, 0.9}, {0, 0.9}};
    static const CGFloat body[4][2] = {{0.08, 0.62}, {0.08, 0.1}, {0.92, 0.1}, {0.92, 0.62}};
    NSBezierPath *path = polyline(box, line, lid, 4, YES);
    [path appendBezierPath: polyline(box, line, body, 4, NO)];
    [path moveToPoint: at(box, 0.38, 0.42)];
    [path lineToPoint: at(box, 0.62, 0.42)];
    [path stroke];
}

// A payment card: a rounded outline with a stripe and a short line under it.
static void drawCreditCard(NSRect box, CGFloat line) {
    strokeBox(part(box, 0, 0.15, 1, 0.85), line);
    strokeLine(box, line, 0, 0.6, 1, 0.6);
    strokeLine(box, line, 0.12, 0.3, 0.35, 0.3);
}

// Three filled bars of different heights on a base line.
static void drawBarChart(NSRect box, CGFloat line) {
    [NSBezierPath fillRect: part(box, 0.1, 0.1, 0.3, 0.45)];
    [NSBezierPath fillRect: part(box, 0.4, 0.1, 0.6, 0.8)];
    [NSBezierPath fillRect: part(box, 0.7, 0.1, 0.9, 0.62)];
    strokeLine(box, line, 0, 0.08, 1, 0.08);
}

static void strokeOval(NSRect rect, CGFloat line) {
    NSBezierPath *ring = strokePath(line);
    [ring appendBezierPathWithOvalInRect: rect];
    [ring stroke];
}

// Two loudspeaker cabinets side by side, each with a tweeter over a woofer.
static void drawTwoHifiSpeakers(NSRect box, CGFloat line) {
    for (int i = 0; i < 2; i++) {
        CGFloat x = i * 0.6;
        strokeBox(part(box, x, 0, x + 0.4, 1), line);
        strokeOval(part(box, x + 0.07, 0.17, x + 0.33, 0.43), line);
        [[NSBezierPath bezierPathWithOvalInRect: part(box, x + 0.13, 0.66, x + 0.27, 0.8)] fill];
    }
}

// The bell symbol with a sound wave on each side.
static void drawBellAndWaves(NSRect box, CGFloat line) {
    NSImageSymbolDrawGlyph(@"bell", NSInsetRect(box, 0.1 * NSWidth(box), 0.1 * NSHeight(box)));
    for (int side = 0; side < 2; side++) {
        NSBezierPath *wave = strokePath(line);
        [wave appendBezierPathWithArcWithCenter: at(box, 0.5, 0.5) radius: 0.48 * NSWidth(box)
                                     startAngle: side * 180 - 35 endAngle: side * 180 + 35 clockwise: NO];
        [wave stroke];
    }
}

// A curve that leaves a point at the top left downwards and one at the bottom right upwards.
static void drawCurveBetweenPoints(NSRect box, CGFloat line) {
    NSBezierPath *curve = strokePath(line);
    [curve moveToPoint: at(box, 0.14, 0.86)];
    [curve curveToPoint: at(box, 0.86, 0.14) controlPoint1: at(box, 0.14, 0.14) controlPoint2: at(box, 0.86, 0.86)];
    [curve stroke];
    for (int i = 0; i < 2; i++) {
        NSPoint point = at(box, i ? 0.86 : 0.14, i ? 0.14 : 0.86);
        CGFloat radius = 0.14 * NSWidth(box);
        [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(point.x - radius, point.y - radius, 2 * radius, 2 * radius)]
                fill];
    }
}

// Four corner brackets, each just over a quarter of the box long.
static void strokeBrackets(NSRect box, CGFloat line) {
    for (int right = 0; right < 2; right++) {
        for (int top = 0; top < 2; top++) {
            CGFloat dx = right ? -0.28 : 0.28, dy = top ? -0.28 : 0.28;
            const CGFloat corner[3][2] = {{right, top + dy}, {right, top}, {right + dx, top}};
            [polyline(box, line, corner, 3, NO) stroke];
        }
    }
}

// A camera viewfinder: four corner brackets round a ring.
static void drawViewfinder(NSRect box, CGFloat line) {
    strokeBrackets(box, line);
    strokeOval(part(box, 0.33, 0.33, 0.67, 0.67), line);
}

// A play triangle beside two pause bars, filled.
static void drawPlayPause(NSRect box, CGFloat line) {
    static const CGFloat triangle[3][2] = {{0, 0.1}, {0, 0.9}, {0.46, 0.5}};
    [polyline(box, line, triangle, 3, YES) fill];
    [NSBezierPath fillRect: part(box, 0.58, 0.15, 0.72, 0.85)];
    [NSBezierPath fillRect: part(box, 0.84, 0.15, 0.98, 0.85)];
}

// The centred square of the box's shorter side.
static NSRect squareOf(NSRect box) {
    CGFloat side = MIN(NSWidth(box), NSHeight(box));
    return NSMakeRect(NSMidX(box) - side / 2, NSMidY(box) - side / 2, side, side);
}

// A pocket calculator: a display over three rows of three keys.
static void drawCalculator(NSRect box, CGFloat line) {
    strokeBox(part(box, 0.1, 0, 0.9, 1), line);
    [NSBezierPath fillRect: part(box, 0.24, 0.68, 0.76, 0.85)];
    for (int row = 0; row < 3; row++)
        for (int column = 0; column < 3; column++) {
            CGFloat x = 0.24 + 0.2 * column, y = 0.12 + 0.17 * row;
            [NSBezierPath fillRect: part(box, x, y, x + 0.12, y + 0.1)];
        }
}

// Three overlapping rings, one above two.
static void drawThreeFilters(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    strokeOval(part(sq, 0.2, 0.4, 0.8, 1), line);
    strokeOval(part(sq, 0, 0.05, 0.6, 0.65), line);
    strokeOval(part(sq, 0.4, 0.05, 1, 0.65), line);
}

// A line with an arrow head at each end, from (x0, y0) to (x1, y1) along a 45 degree diagonal.
static void strokeDiagonalArrows(NSRect box, CGFloat line, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, CGFloat back) {
    strokeLine(box, line, x0, y0, x1, y1);
    arrowHead(box, line, x1, y1, 0.7071, 0.7071, back);
    arrowHead(box, line, x0, y0, -0.7071, -0.7071, back);
}

// A four pointed star centred at fractions (x, y) with arms of fraction r, filled.
static void fillSparkle(NSRect box, CGFloat line, CGFloat x, CGFloat y, CGFloat r) {
    CGFloat k = r * 0.3;
    const CGFloat star[8][2] = {{x, y + r}, {x + k, y + k}, {x + r, y}, {x + k, y - k},
                                {x, y - r}, {x - k, y - k}, {x - r, y}, {x - k, y + k}};
    [polyline(box, line, star, 8, YES) fill];
}

// A circle outline or filled disc.
static void drawCircle(NSRect box, CGFloat line) {
    strokeOval(squareOf(box), line);
}

static void drawCircleFill(NSRect box, CGFloat line) {
    (void) line;
    [[NSBezierPath bezierPathWithOvalInRect: squareOf(box)] fill];
}

// A ring with a large disc in it.
static void drawLargeCircleFillCircle(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);

    strokeOval(sq, line);
    [[NSBezierPath bezierPathWithOvalInRect: NSInsetRect(sq, NSWidth(sq) * 0.22, NSWidth(sq) * 0.22)] fill];
}

// A filled clock face: the two hands are cut out of the disc.
static void drawClockFill(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    NSBezierPath *face = [NSBezierPath bezierPathWithOvalInRect: sq];
    static const CGFloat hands[6][2] = {{0.45, 0.8}, {0.55, 0.8}, {0.55, 0.55}, {0.74, 0.55}, {0.74, 0.45}, {0.45, 0.45}};
    [face appendBezierPath: polyline(sq, line, hands, 6, YES)];
    [face setWindingRule: NSEvenOddWindingRule];
    [face fill];
}

// A circle with a plus over a minus.
static void drawPlusMinusCircle(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    strokeOval(sq, line);
    strokeLine(sq, line, 0.33, 0.62, 0.67, 0.62);
    strokeLine(sq, line, 0.5, 0.45, 0.5, 0.79);
    strokeLine(sq, line, 0.33, 0.3, 0.67, 0.3);
}

// The same, filled: the plus and the minus are cut out of the disc.
static void drawPlusMinusCircleFill(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    NSBezierPath *disc = [NSBezierPath bezierPathWithOvalInRect: sq];
    static const CGFloat plus[12][2] = {{0.46, 0.81}, {0.54, 0.81}, {0.54, 0.66}, {0.69, 0.66}, {0.69, 0.58}, {0.54, 0.58},
                                        {0.54, 0.43}, {0.46, 0.43}, {0.46, 0.58}, {0.31, 0.58}, {0.31, 0.66}, {0.46, 0.66}};
    [disc appendBezierPath: polyline(sq, line, plus, 12, YES)];
    [disc appendBezierPathWithRect: part(sq, 0.31, 0.26, 0.69, 0.34)];
    [disc setWindingRule: NSEvenOddWindingRule];
    [disc fill];
}

// An octagon with flat sides at the top, bottom, left and right.
static const CGFloat kOctagon[8][2] = {{0.29, 1}, {0.71, 1}, {1, 0.71}, {1, 0.29}, {0.71, 0}, {0.29, 0}, {0, 0.29}, {0, 0.71}};

// An octagon with an exclamation mark in it.
static void drawExclamationOctagon(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    [polyline(sq, line, kOctagon, 8, YES) stroke];
    strokeLine(sq, line, 0.5, 0.78, 0.5, 0.44);
    [[NSBezierPath bezierPathWithOvalInRect: part(sq, 0.43, 0.19, 0.57, 0.33)] fill];
}

// The same, filled: the mark is cut out of the octagon.
static void drawExclamationOctagonFill(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    static const CGFloat mark[4][2] = {{0.42, 0.82}, {0.58, 0.82}, {0.56, 0.42}, {0.44, 0.42}};
    NSBezierPath *path = polyline(sq, line, kOctagon, 8, YES);
    [path appendBezierPath: polyline(sq, line, mark, 4, YES)];
    [path appendBezierPathWithOvalInRect: part(sq, 0.42, 0.17, 0.58, 0.33)];
    [path setWindingRule: NSEvenOddWindingRule];
    [path fill];
}

// A star with twelve short points.
static NSBezierPath *burstPath(NSRect box, CGFloat line) {
    CGFloat points[24][2];
    for (int i = 0; i < 24; i++) {
        CGFloat radius = i % 2 == 0 ? 0.5 : 0.36, angle = M_PI / 2 + i * M_PI / 12;
        points[i][0] = 0.5 + radius * cos(angle);
        points[i][1] = 0.5 + radius * sin(angle);
    }
    return polyline(squareOf(box), line, points, 24, YES);
}

static void drawBurst(NSRect box, CGFloat line) { [burstPath(box, line) stroke]; }
static void drawBurstFill(NSRect box, CGFloat line) { [burstPath(box, line) fill]; }

// A picture with a hill in it, in front of a second one that is tilted.
static void drawPhotoAngled(NSRect box, CGFloat line) {
    static const CGFloat back[4][2] = {{0.12, 0.5}, {0.2, 0.92}, {0.86, 0.8}, {0.83, 0.68}};
    static const CGFloat hill[4][2] = {{0.2, 0.16}, {0.48, 0.42}, {0.64, 0.28}, {0.94, 0.52}};
    [polyline(box, line, back, 4, NO) stroke];
    strokeBox(part(box, 0.2, 0.1, 1, 0.66), line);
    [polyline(box, line, hill, 4, NO) stroke];
}

// A filled tile seen from above at an angle, with the edges of two more below it.
static void drawTileStackFill(NSRect box, CGFloat line) {
    static const CGFloat tile[4][2] = {{0.5, 0.98}, {1, 0.72}, {0.5, 0.46}, {0, 0.72}};
    static const CGFloat middle[3][2] = {{0, 0.5}, {0.5, 0.24}, {1, 0.5}};
    static const CGFloat bottom[3][2] = {{0, 0.28}, {0.5, 0.02}, {1, 0.28}};
    [polyline(box, line, tile, 4, YES) fill];
    [polyline(box, line, middle, 3, NO) stroke];
    [polyline(box, line, bottom, 3, NO) stroke];
}

// A circle with its right half filled.
static void drawAppearance(NSRect box, CGFloat line) {
    NSRect circle = squareOf(box);
    strokeOval(circle, line);
    NSBezierPath *half = [NSBezierPath bezierPath];
    [half appendBezierPathWithArcWithCenter: NSMakePoint(NSMidX(circle), NSMidY(circle)) radius: NSWidth(circle) / 2
                                 startAngle: -90 endAngle: 90 clockwise: NO];
    [half closePath];
    [half fill];
}

// A box with a double headed arrow across its middle.
static void drawSquareResize(NSRect box, CGFloat line) {
    strokeBox(box, line);
    strokeDiagonalArrows(box, line, 0.28, 0.28, 0.72, 0.72, 0.16);
}

// An arrow that ends in front of a small ring with a dot in it.
static void drawArrowToTarget(NSRect box, CGFloat line) {
    strokeLine(box, line, 0, 0.5, 0.5, 0.5);
    arrowHead(box, line, 0.5, 0.5, 1, 0, 0.2);
    strokeOval(part(box, 0.6, 0.3, 1, 0.7), line);
    [[NSBezierPath bezierPathWithOvalInRect: part(box, 0.74, 0.44, 0.86, 0.56)] fill];
}

// A speech bubble with a tail, beside two stars.
static void drawBubbleSparkles(NSRect box, CGFloat line) {
    static const CGFloat tail[3][2] = {{0.1, 0.25}, {0.1, 0.02}, {0.32, 0.25}};
    strokeBox(part(box, 0, 0.25, 0.62, 1), line);
    [polyline(box, line, tail, 3, NO) stroke];
    fillSparkle(box, line, 0.82, 0.34, 0.17);
    fillSparkle(box, line, 0.8, 0.82, 0.12);
}

// A car from the side: a body with a cabin and two filled wheels.
static void drawCar(NSRect box, CGFloat line) {
    static const CGFloat body[8][2] = {{0, 0.28}, {0, 0.5}, {0.2, 0.56}, {0.32, 0.82},
                                       {0.7, 0.82}, {0.84, 0.56}, {1, 0.5}, {1, 0.28}};
    [polyline(box, line, body, 8, YES) stroke];
    [[NSBezierPath bezierPathWithOvalInRect: part(box, 0.15, 0.13, 0.39, 0.37)] fill];
    [[NSBezierPath bezierPathWithOvalInRect: part(box, 0.61, 0.13, 0.85, 0.37)] fill];
}

// A box with a capital A in front of two lines of text.
static void drawCharacterTextbox(NSRect box, CGFloat line) {
    strokeBox(part(box, 0, 0.12, 1, 0.88), line);
    strokeLetterA(part(box, 0.1, 0.15, 0.5, 0.85), line, 0, 1, 0.7);
    strokeLine(box, line, 0.6, 0.62, 0.88, 0.62);
    strokeLine(box, line, 0.6, 0.38, 0.88, 0.38);
}

// A page with two lines of text beside a magnifying glass.
static void drawDocMagnifier(NSRect box, CGFloat line) {
    strokeBox(part(box, 0, 0.1, 0.52, 1), line);
    strokeLine(box, line, 0.1, 0.75, 0.42, 0.75);
    strokeLine(box, line, 0.1, 0.55, 0.42, 0.55);
    strokeOval(part(box, 0.62, 0.12, 0.92, 0.42), line);
    strokeLine(box, line, 0.89, 0.16, 1, 0.04);
}

// Corner brackets round a filled page.
static void drawDocViewfinderFill(NSRect box, CGFloat line) {
    strokeBrackets(box, line);
    [NSBezierPath fillRect: part(box, 0.3, 0.27, 0.7, 0.73)];
}

// A window with a title bar and a menu of two lines, one of them selected.
static void drawMenuSelection(NSRect box, CGFloat line) {
    strokeBox(box, line);
    strokeLine(box, line, 0, 0.75, 1, 0.75);
    strokeLine(box, line, 0.12, 0.6, 0.6, 0.6);
    [NSBezierPath fillRect: part(box, 0.12, 0.2, 0.88, 0.4)];
}

// A chip: a square with two pins on each side.
static void drawChip(NSRect box, CGFloat line) {
    strokeBox(part(box, 0.2, 0.2, 0.8, 0.8), line);
    for (int i = 0; i < 2; i++) {
        CGFloat pin = i ? 0.62 : 0.38;
        strokeLine(box, line, pin, 0.8, pin, 1);
        strokeLine(box, line, pin, 0.2, pin, 0);
        strokeLine(box, line, 0, pin, 0.2, pin);
        strokeLine(box, line, 0.8, pin, 1, pin);
    }
}

// A hexagon with a capital M in it.
static void drawHexagonM(NSRect box, CGFloat line) {
    static const CGFloat hexagon[6][2] = {{0.5, 1}, {0.93, 0.75}, {0.93, 0.25}, {0.5, 0}, {0.07, 0.25}, {0.07, 0.75}};
    static const CGFloat letter[5][2] = {{0.3, 0.3}, {0.3, 0.7}, {0.5, 0.48}, {0.7, 0.7}, {0.7, 0.3}};
    [polyline(box, line, hexagon, 6, YES) stroke];
    [polyline(box, line, letter, 5, NO) stroke];
}

// A brush: a handle running to the upper right and a filled head pointing to the lower left.
static void drawBrush(NSRect box, CGFloat line) {
    static const CGFloat head[5][2] = {{0.4, 0.6}, {0.6, 0.4}, {0.28, 0.14}, {0.05, 0.05}, {0.14, 0.28}};
    strokeLine(box, line, 1, 1, 0.55, 0.55);
    [polyline(box, line, head, 5, YES) fill];
}

// A radar: two rings, a sweep from the centre and a blip.
static void drawRadar(NSRect box, CGFloat line) {
    NSRect circle = squareOf(box);
    strokeOval(circle, line);
    strokeOval(part(circle, 0.25, 0.25, 0.75, 0.75), line);
    strokeLine(circle, line, 0.5, 0.5, 0.85, 0.85);
    [[NSBezierPath bezierPathWithOvalInRect: part(circle, 0.72, 0.19, 0.81, 0.28)] fill];
}

// A filled square beside an empty one, over a slider line with a knob.
static void drawSliderSquares(NSRect box, CGFloat line) {
    [NSBezierPath fillRect: part(box, 0, 0.5, 0.44, 1)];
    strokeBox(part(box, 0.56, 0.5, 1, 1), line);
    strokeLine(box, line, 0, 0.22, 1, 0.22);
    [[NSBezierPath bezierPathWithOvalInRect: part(box, 0.22, 0.1, 0.46, 0.34)] fill];
}

// Two toggle switches, the upper one on and the lower one off.
static void drawSwitches(NSRect box, CGFloat line) {
    NSRect upper = part(box, 0, 0.58, 1, 0.98), lower = part(box, 0, 0.02, 1, 0.42);
    for (int i = 0; i < 2; i++) {
        NSRect pill = i ? lower : upper;
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: pill xRadius: NSHeight(pill) / 2 yRadius: NSHeight(pill) / 2];
        [path setLineWidth: line];
        [path stroke];
    }
    [[NSBezierPath bezierPathWithOvalInRect: part(box, 0.66, 0.64, 0.94, 0.92)] fill];
    [[NSBezierPath bezierPathWithOvalInRect: part(box, 0.06, 0.08, 0.34, 0.36)] fill];
}

// A lightning bolt on its side, filled.
static void drawBoltHorizontal(NSRect box, CGFloat line) {
    static const CGFloat bolt[6][2] = {{0.97, 0.58}, {0.48, 0.18}, {0.48, 0.46}, {0.03, 0.38}, {0.57, 0.82}, {0.57, 0.54}};
    [polyline(box, line, bolt, 6, YES) fill];
}

// A path that fills a disc in circle; shapes appended to it are cut out of the disc (even odd rule).
static NSBezierPath *discPath(NSRect circle) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path setWindingRule: NSEvenOddWindingRule];
    [path appendBezierPathWithOvalInRect: circle];
    return path;
}

// A head and shoulders in a circle outline.
static void drawPersonCircle(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    strokeOval(sq, line);
    [[NSBezierPath bezierPathWithOvalInRect: part(sq, 0.34, 0.49, 0.66, 0.81)] fill];
    NSBezierPath *shoulders = [NSBezierPath bezierPath];
    [shoulders appendBezierPathWithArcWithCenter: at(sq, 0.5, 0.5) radius: NSWidth(sq) / 2 startAngle: 218 endAngle: 322];
    [shoulders curveToPoint: at(sq, 0.106, 0.192) controlPoint1: at(sq, 0.78, 0.4) controlPoint2: at(sq, 0.22, 0.4)];
    [shoulders closePath];
    [shoulders fill];
}

// A box outline cut into columns and rows by lines.
static void strokeGrid(NSRect rect, CGFloat line, int columns, int rows) {
    strokeBox(rect, line);
    for (int i = 1; i < columns; i++)
        strokeLine(rect, line, (CGFloat) i / columns, 0, (CGFloat) i / columns, 1);
    for (int i = 1; i < rows; i++)
        strokeLine(rect, line, 0, (CGFloat) i / rows, 1, (CGFloat) i / rows);
}

// A check mark over an empty box, each with a line beside it.
static void drawChecklist(NSRect box, CGFloat line) {
    static const CGFloat check[3][2] = {{0.03, 0.8}, {0.14, 0.68}, {0.3, 0.92}};
    [polyline(box, line, check, 3, NO) stroke];
    strokeBox(part(box, 0, 0.06, 0.3, 0.36), line);
    strokeLine(box, line, 0.5, 0.79, 0.92, 0.79);
    strokeLine(box, line, 0.5, 0.21, 0.92, 0.21);
}

// Three lines, each after a filled triangle that points at it.
static void drawListTriangle(NSRect box, CGFloat line) {
    for (int i = 0; i < 3; i++) {
        CGFloat y = 0.14 + 0.36 * i;
        const CGFloat triangle[3][2] = {{0, y + 0.12}, {0, y - 0.12}, {0.2, y}};
        [polyline(box, line, triangle, 3, YES) fill];
        strokeLine(box, line, 0.38, y, 1, y);
    }
}

// A filled disc with three clear dots in a row, in circle.
static void fillDiscDots(NSRect circle) {
    NSBezierPath *path = discPath(circle);
    for (int i = 0; i < 3; i++) {
        CGFloat x = 0.25 + 0.25 * i;
        [path appendBezierPathWithOvalInRect: part(circle, x - 0.09, 0.41, x + 0.09, 0.59)];
    }
    [path fill];
}

// A grid of two columns and three rows.
static void drawTableCells(NSRect box, CGFloat line) { strokeGrid(box, line, 2, 3); }

// The grid with its lower right corner behind a filled disc that has three dots cut out of it.
static void drawTableCellsEllipsis(NSRect box, CGFloat line) {
    strokeGrid(part(box, 0, 0.16, 0.8, 1), line, 2, 3);
    fillDiscDots(part(box, 0.58, 0, 1, 0.42));
}

// Six upright bars of different lengths, centred on the middle line: a sound wave.
static void drawWaveform(NSRect box, CGFloat line) {
    static const CGFloat bars[6][2] = {{0.096, 0.14}, {0.25, 0.34}, {0.4, 0.46}, {0.56, 0.22}, {0.71, 0.38}, {0.87, 0.2}};
    for (int i = 0; i < 6; i++)
        strokeLine(box, line, bars[i][0], 0.5 - bars[i][1], bars[i][0], 0.5 + bars[i][1]);
}

static void drawCircleRectDashed(NSRect box, CGFloat line) {
    CGFloat dash[] = { line * 1.5, line * 1.5 };
    NSRect rect = part(box, 0.18, 0.10, 0.95, 0.76);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: rect xRadius: NSWidth(rect) / 7 yRadius: NSWidth(rect) / 7];
    [path setLineWidth: line];
    [path setLineDash: dash count: 2 phase: 0];
    [path stroke];
    strokeOval(part(box, 0.04, 0.52, 0.42, 0.90), line);
}

static void drawCurlyBraces(NSRect box, CGFloat line) {
    static const CGFloat left[7][2] = {{0.38, 0.92}, {0.24, 0.92}, {0.24, 0.58}, {0.10, 0.50}, {0.24, 0.42}, {0.24, 0.08}, {0.38, 0.08}};
    static const CGFloat right[7][2] = {{0.62, 0.92}, {0.76, 0.92}, {0.76, 0.58}, {0.90, 0.50}, {0.76, 0.42}, {0.76, 0.08}, {0.62, 0.08}};
    [polyline(box, line, left, 7, NO) stroke];
    [polyline(box, line, right, 7, NO) stroke];
}

static void drawEscape(NSRect box, CGFloat line) {
    NSRect circle = squareOf(part(box, 0.12, 0.10, 0.92, 0.90));
    NSBezierPath *arc = strokePath(line);
    [arc appendBezierPathWithArcWithCenter: NSMakePoint(NSMidX(circle), NSMidY(circle))
                                    radius: NSWidth(circle) / 2 startAngle: 170 endAngle: 100 clockwise: NO];
    [arc stroke];
    strokeLine(box, line, 0.52, 0.50, 0.12, 0.90);
    arrowHead(box, line, 0.12, 0.90, -0.7071, 0.7071, 0.18);
}

static void drawInsetFilledRect(NSRect box, CGFloat line) {
    strokeBox(part(box, 0, 0.12, 1, 0.88), line);
    [NSBezierPath fillRect: part(box, 0.16, 0.26, 0.84, 0.74)];
}

static void drawIpadAndIphone(NSRect box, CGFloat line) {
    strokeBox(part(box, 0, 0.22, 0.78, 0.92), line);
    [NSBezierPath fillRect: part(box, 0.64, 0.06, 0.98, 0.64)];
}

static void drawMinusSlashPlus(NSRect box, CGFloat line) {
    strokeLine(box, line, 0.08, 0.78, 0.36, 0.78);
    strokeLine(box, line, 0.22, 0.12, 0.78, 0.88);
    strokeLine(box, line, 0.64, 0.22, 0.92, 0.22);
    strokeLine(box, line, 0.78, 0.08, 0.78, 0.36);
}

static void drawRectTwoSwap(NSRect box, CGFloat line) {
    strokeBox(part(box, 0.04, 0.44, 0.56, 0.94), line);
    strokeBox(part(box, 0.44, 0.06, 0.96, 0.56), line);
    strokeLine(box, line, 0.66, 0.78, 0.86, 0.78);
    arrowHead(box, line, 0.86, 0.78, 1, 0, 0.14);
    strokeLine(box, line, 0.14, 0.22, 0.34, 0.22);
    arrowHead(box, line, 0.14, 0.22, -1, 0, 0.14);
}

static void drawVerticalResize(NSRect box, CGFloat line, BOOL outward) {
    strokeLine(box, line, 0.12, 0.92, 0.88, 0.92);
    strokeLine(box, line, 0.12, 0.08, 0.88, 0.08);
    CGFloat topY = outward ? 0.78 : 0.56, botY = outward ? 0.22 : 0.44;
    strokeLine(box, line, 0.5, 0.56, 0.5, 0.78);
    strokeLine(box, line, 0.5, 0.22, 0.5, 0.44);
    arrowHead(box, line, 0.5, topY, 0, outward ? 1 : -1, 0.16);
    arrowHead(box, line, 0.5, botY, 0, outward ? -1 : 1, 0.16);
}
static void drawVerticalCompress(NSRect box, CGFloat line) { drawVerticalResize(box, line, NO); }
static void drawVerticalExpand(NSRect box, CGFloat line) { drawVerticalResize(box, line, YES); }

static void drawOverlapDashed(NSRect box, CGFloat line) {
    CGFloat dash[] = { line * 1.5, line * 1.5 };
    strokeBox(part(box, 0.04, 0.30, 0.72, 0.96), line);
    NSRect front = part(box, 0.28, 0.04, 0.96, 0.70);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: front xRadius: NSWidth(front) / 6 yRadius: NSWidth(front) / 6];
    [path setLineWidth: line];
    [path setLineDash: dash count: 2 phase: 0];
    [path stroke];
}

static void drawStethoscope(NSRect box, CGFloat line) {
    static const CGFloat arms[5][2] = {{0.22, 0.94}, {0.14, 0.78}, {0.14, 0.56}, {0.58, 0.56}, {0.58, 0.78}};
    [polyline(box, line, arms, 5, NO) stroke];
    strokeLine(box, line, 0.50, 0.94, 0.58, 0.78);
    static const CGFloat tube[4][2] = {{0.36, 0.56}, {0.36, 0.10}, {0.82, 0.10}, {0.82, 0.42}};
    [polyline(box, line, tube, 4, NO) stroke];
    strokeOval(part(box, 0.70, 0.42, 0.94, 0.66), line);
}

// The sign of the Command key, a square with a loop at each corner, cut out of a filled rounded square.
static void drawCommandSquareFill(NSRect box, CGFloat line) {
    CGFloat side = MIN(NSWidth(box), NSHeight(box));
    NSRect square = NSMakeRect(NSMidX(box) - side / 2, NSMidY(box) - side / 2, side, side);
    // From the centre, as fractions of the side: the line of the inner square, the radius of a loop, half a line width.
    const CGFloat a = 0.085, r = 0.105, w = 0.0275;
    NSPoint centre = at(square, 0.5, 0.5);
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path setWindingRule: NSEvenOddWindingRule];
    [path appendBezierPathWithRoundedRect: square xRadius: side / 5 yRadius: side / 5];
    for (int i = -1; i <= 1; i += 2) {
        CGFloat half = (a + i * w) * side;
        [path appendBezierPathWithRect: NSMakeRect(centre.x - half, centre.y - half, 2 * half, 2 * half)];
    }
    // The parts of the loop outside of the inner square, turned by 90 degrees for each corner.
    for (int corner = 0; corner < 4; corner++) {
        static const int cosines[4] = {1, 0, -1, 0}, sines[4] = {0, 1, 0, -1};
        CGFloat c = cosines[corner] * side, s = sines[corner] * side, turn = corner * 90;
#define TURNED(across, up) \
    NSMakePoint(centre.x + (across) * c - (up) * s, centre.y + (across) * s + (up) * c)
        NSPoint middle = TURNED(a + r, a + r);
        [path moveToPoint: TURNED(a - w, a + w)];
        [path lineToPoint: TURNED(a - w, a + r)];
        [path appendBezierPathWithArcWithCenter: middle
                                         radius: (r + w) * side
                                     startAngle: turn + 180
                                       endAngle: turn - 90
                                      clockwise: YES];
        [path lineToPoint: TURNED(a + w, a - w)];
        [path lineToPoint: TURNED(a + w, a + w)];
        [path lineToPoint: TURNED(a + r, a + w)];
        [path appendBezierPathWithArcWithCenter: middle
                                         radius: (r - w) * side
                                     startAngle: turn - 90
                                       endAngle: turn + 180
                                      clockwise: NO];
        [path lineToPoint: TURNED(a + w, a + w)];
        [path closePath];
#undef TURNED
    }
    [path fill];
}

// A filled rounded rectangle with the top edges of two more behind it.
static void drawSquareStackFill(NSRect box, CGFloat line) {
    [[NSBezierPath bezierPathWithRoundedRect: part(box, 0.05, 0.0, 0.95, 0.66) xRadius: line * 1.5 yRadius: line * 1.5] fill];
    NSBezierPath *edges = strokePath(line);
    [edges moveToPoint: at(box, 0.16, 0.82)];
    [edges lineToPoint: at(box, 0.84, 0.82)];
    [edges moveToPoint: at(box, 0.27, 0.98)];
    [edges lineToPoint: at(box, 0.73, 0.98)];
    [edges stroke];
}

static void drawTextSquareFilled(NSRect box, CGFloat line) {
    (void)line;
    NSRect sq = squareOf(box);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: sq xRadius: NSWidth(sq) / 6 yRadius: NSWidth(sq) / 6];
    [path setWindingRule: NSEvenOddWindingRule];
    for (int i = 0; i < 3; i++)
        [path appendBezierPathWithRect: part(sq, 0.22, 0.64 - 0.18 * i, i == 2 ? 0.58 : 0.78, 0.73 - 0.18 * i)];
    [path fill];
}

// The tip of a pencil inside the circle that crops it.
static void drawPencilTipCircle(NSRect box, CGFloat line) {
    static const CGFloat barrel[5][2] = {{0.32, 0.04}, {0.32, 0.45}, {0.5, 0.8}, {0.68, 0.45}, {0.68, 0.04}};
    static const CGFloat lead[3][2] = {{0.5, 0.8}, {0.4, 0.62}, {0.6, 0.62}};
    NSRect sq = squareOf(box);
    strokeOval(sq, line);
    [polyline(sq, line, barrel, 5, NO) stroke];
    [polyline(sq, line, lead, 3, YES) fill];
    strokeLine(sq, line, 0.32, 0.45, 0.68, 0.45);
}

// A form field with three dots in it, and a pencil over its upper right corner.
static void drawFieldPencil(NSRect box, CGFloat line) {
    static const CGFloat field[5][2] = {{0.5, 0.72}, {0, 0.72}, {0, 0.1}, {0.84, 0.1}, {0.84, 0.42}};
    static const CGFloat pencil[5][2] = {{0.46, 0.45}, {0.52, 0.64}, {0.86, 0.98}, {1, 0.84}, {0.66, 0.5}};
    [polyline(box, line, field, 5, NO) stroke];
    [polyline(box, line, pencil, 5, YES) fill];
    for (int i = 0; i < 3; i++)
        [[NSBezierPath bezierPathWithOvalInRect: part(box, 0.13 + 0.2 * i, 0.24, 0.25 + 0.2 * i, 0.36)] fill];
}

// A magnifying glass with the digit 1 in its lens, as heavy as the Adwaita glasses it sits beside (actual size).
static void drawOneMagnifier(NSRect box, CGFloat line) {
    static const CGFloat one[3][2] = {{0.28, 0.67}, {0.41, 0.78}, {0.41, 0.44}};
    NSRect sq = squareOf(box);
    strokeOval(part(sq, 0, 0.22, 0.78, 1), 2 * line);
    strokeLine(sq, 2 * line, 0.69, 0.31, 0.97, 0.03);
    [polyline(sq, line, one, 3, NO) stroke];
}

// A circle and a rectangle that overlap, both hatched with diagonal lines (redaction).
static void drawHatchedShapes(NSRect box, CGFloat line) {
    NSBezierPath *shapes[2] = { [NSBezierPath bezierPathWithOvalInRect: part(box, 0, 0.36, 0.64, 1)],
                                [NSBezierPath bezierPathWithRect: part(box, 0.34, 0, 1, 0.66)] };
    for (int i = 0; i < 2; i++) {
        [NSGraphicsContext saveGraphicsState];
        [shapes[i] addClip];
        for (int k = -3; k <= 3; k++)
            strokeLine(box, line, 0, 0.3 * k, 1, 1 + 0.3 * k);
        [NSGraphicsContext restoreGraphicsState];
        [shapes[i] setLineWidth: line];
        [shapes[i] stroke];
    }
}

// An arrow that turns up to a head at the side, for the reply (backward) and forward buttons of mail. With two heads
// (reply to all), the second one is open and stands before the arrow.
static void drawTurnedArrow(NSRect box, CGFloat line, BOOL forward, BOOL two) {
#define SIDE(x, y) at(box, forward ? 1 - (x) : (x), y)
    if (two) {
        NSBezierPath *head = strokePath(line);
        [head moveToPoint: SIDE(0.24, 0.9)];
        [head lineToPoint: SIDE(0, 0.6)];
        [head lineToPoint: SIDE(0.24, 0.3)];
        [head stroke];
        box = part(box, 0.22, 0, 1, 1);
    }
    NSBezierPath *path = strokePath(line);
    [path moveToPoint: SIDE(0, 0.6)];
    [path lineToPoint: SIDE(0.4, 0.96)];
    [path lineToPoint: SIDE(0.4, 0.76)];
    [path curveToPoint: SIDE(1, 0.06) controlPoint1: SIDE(0.8, 0.76) controlPoint2: SIDE(1, 0.45)];
    [path curveToPoint: SIDE(0.4, 0.42) controlPoint1: SIDE(0.86, 0.34) controlPoint2: SIDE(0.7, 0.42)];
    [path lineToPoint: SIDE(0.4, 0.24)];
    [path closePath];
    [path stroke];
#undef SIDE
}

static void drawArrowTurnedBack(NSRect box, CGFloat line) { drawTurnedArrow(box, line, NO, NO); }
static void drawArrowsTurnedBack(NSRect box, CGFloat line) { drawTurnedArrow(box, line, NO, YES); }
static void drawArrowTurnedForward(NSRect box, CGFloat line) { drawTurnedArrow(box, line, YES, NO); }

// A bin under a lid with a handle.
static void strokeBin(NSRect box, CGFloat line) {
    static const CGFloat handle[4][2] = {{0.34, 0.84}, {0.38, 1}, {0.62, 1}, {0.66, 0.84}};
    static const CGFloat bin[4][2] = {{0.12, 0.84}, {0.2, 0}, {0.8, 0}, {0.88, 0.84}};
    strokeLine(box, line, 0.02, 0.84, 0.98, 0.84);
    [polyline(box, line, handle, 4, NO) stroke];
    [polyline(box, line, bin, 4, NO) stroke];
}

// A bin with two ribs on it.
static void drawTrash(NSRect box, CGFloat line) {
    strokeBin(box, line);
    strokeLine(box, line, 0.38, 0.2, 0.38, 0.62);
    strokeLine(box, line, 0.62, 0.2, 0.62, 0.62);
}

// A sheet, open at the top right, with a pencil lying across that corner.
static void drawSheetPencil(NSRect box, CGFloat line) {
    static const CGFloat sheet[5][2] = {{0.48, 0.86}, {0.02, 0.86}, {0.02, 0.02}, {0.86, 0.02}, {0.86, 0.44}};
    static const CGFloat pencil[5][2] = {{0.34, 0.34}, {0.57, 0.4}, {1, 0.83}, {0.83, 1}, {0.4, 0.57}};
    [polyline(box, line, sheet, 5, NO) stroke];
    [polyline(box, line, pencil, 5, YES) stroke];
}

// A paper clip standing upright: one wire bent into a short loop inside a long one.
static void drawPaperclip(NSRect box, CGFloat line) {
    NSBezierPath *wire = strokePath(line);
    CGFloat width = NSWidth(box);
    [wire moveToPoint: at(box, 0.4, 0.68)];
    [wire lineToPoint: at(box, 0.4, 0.28)];
    [wire appendBezierPathWithArcWithCenter: at(box, 0.5, 0.28) radius: 0.1 * width startAngle: 180 endAngle: 360
                                  clockwise: NO];
    [wire lineToPoint: at(box, 0.6, 0.81)];
    [wire appendBezierPathWithArcWithCenter: at(box, 0.41, 0.81) radius: 0.19 * width startAngle: 0 endAngle: 180
                                  clockwise: NO];
    [wire lineToPoint: at(box, 0.22, 0.28)];
    [wire appendBezierPathWithArcWithCenter: at(box, 0.5, 0.28) radius: 0.28 * width startAngle: 180 endAngle: 360
                                  clockwise: NO];
    [wire lineToPoint: at(box, 0.78, 0.72)];
    [wire stroke];
}

// The outline of a round face with two eyes; returns the square that holds it.
static NSRect strokeFace(NSRect box, CGFloat line) {
    NSRect face = squareOf(box);
    strokeOval(face, line);
    [[NSBezierPath bezierPathWithOvalInRect: part(face, 0.29, 0.56, 0.41, 0.68)] fill];
    [[NSBezierPath bezierPathWithOvalInRect: part(face, 0.59, 0.56, 0.71, 0.68)] fill];
    return face;
}

static void drawSmilingFace(NSRect box, CGFloat line) {
    NSRect face = strokeFace(box, line);
    NSBezierPath *smile = strokePath(line);
    [smile appendBezierPathWithArcWithCenter: at(face, 0.5, 0.48) radius: 0.23 * NSWidth(face) startAngle: 210
                                    endAngle: 330 clockwise: NO];
    [smile stroke];
}

// A face with its mouth open: flat on top, round below.
static void drawGrinningFace(NSRect box, CGFloat line) {
    NSRect face = strokeFace(box, line);
    NSBezierPath *mouth = strokePath(line);
    [mouth appendBezierPathWithArcWithCenter: at(face, 0.5, 0.43) radius: 0.25 * NSWidth(face) startAngle: 180
                                    endAngle: 360 clockwise: NO];
    [mouth closePath];
    [mouth stroke];
}

// A capital letter, for the text format controls.
static void drawTextFormat(NSRect box, CGFloat line) { strokeLetterA(box, line, 0.08, 0.92, 0.84); }

// A bin with a cross on it.
static void drawXBin(NSRect box, CGFloat line) {
    strokeBin(box, line);
    strokeLine(box, line, 0.36, 0.24, 0.64, 0.58);
    strokeLine(box, line, 0.36, 0.58, 0.64, 0.24);
}

// An envelope over three arrows that point down.
static void drawEnvelopeArrows(NSRect box, CGFloat line) {
    static const CGFloat envelope[4][2] = {{0, 0.46}, {1, 0.46}, {1, 1}, {0, 1}};
    static const CGFloat flap[3][2] = {{0, 1}, {0.5, 0.68}, {1, 1}};
    [polyline(box, line, envelope, 4, YES) stroke];
    [polyline(box, line, flap, 3, NO) stroke];
    for (int i = 0; i < 3; i++) {
        const CGFloat x = 0.17 + 0.33 * i, tip[3][2] = {{x - 0.11, 0.12}, {x, 0}, {x + 0.11, 0.12}};
        strokeLine(box, line, x, 0.3, x, 0);
        [polyline(box, line, tip, 3, NO) stroke];
    }
}

static void appendCrescent(NSBezierPath *path, NSRect sq) {
    [path moveToPoint: at(sq, 0.46, 0.8)];
    [path curveToPoint: at(sq, 0.52, 0.2) controlPoint1: at(sq, 0.1, 0.68) controlPoint2: at(sq, 0.14, 0.2)];
    [path curveToPoint: at(sq, 0.8, 0.42) controlPoint1: at(sq, 0.66, 0.2) controlPoint2: at(sq, 0.76, 0.3)];
    [path curveToPoint: at(sq, 0.46, 0.8) controlPoint1: at(sq, 0.58, 0.32) controlPoint2: at(sq, 0.32, 0.5)];
    [path closePath];
}

// A crescent in a circle; filled, it is cut out of the disc.
static void drawMoonCircle(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    strokeOval(sq, line);
    NSBezierPath *moon = [NSBezierPath bezierPath];
    appendCrescent(moon, sq);
    [moon fill];
}

static void drawMoonCircleFill(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    NSBezierPath *disc = discPath(sq);
    appendCrescent(disc, sq);
    [disc fill];
}

static void drawExclamationAt(NSRect box, CGFloat line, CGFloat x) {
    strokeLine(box, 2 * line, x, 0.38, x, 0.94);
    [[NSBezierPath bezierPathWithOvalInRect: part(box, x - 0.09, 0, x + 0.09, 0.18)] fill];
}

static void drawExclamation(NSRect box, CGFloat line) { drawExclamationAt(box, line, 0.5); }

static void drawTwoExclamations(NSRect box, CGFloat line) {
    drawExclamationAt(box, line, 0.3);
    drawExclamationAt(box, line, 0.7);
}

// A filled triangle with an exclamation mark cut out of it.
static void drawExclamationTriangleFill(NSRect box, CGFloat line) {
    static const CGFloat triangle[3][2] = {{0.5, 0.96}, {1, 0.06}, {0, 0.06}};
    static const CGFloat mark[4][2] = {{0.42, 0.68}, {0.58, 0.68}, {0.56, 0.36}, {0.44, 0.36}};
    NSBezierPath *path = polyline(box, line, triangle, 3, YES);
    [path setWindingRule: NSEvenOddWindingRule];
    [path appendBezierPath: polyline(box, line, mark, 4, YES)];
    [path appendBezierPathWithOvalInRect: part(box, 0.42, 0.13, 0.58, 0.29)];
    [path fill];
}

// A disc with an arrow pointing up cut out of it.
static void drawCircleArrowUpFill(NSRect box, CGFloat line) {
    static const CGFloat arrow[9][2] = {{0.5, 0.82}, {0.77, 0.55}, {0.69, 0.47}, {0.555, 0.605}, {0.555, 0.2},
                                        {0.445, 0.2}, {0.445, 0.605}, {0.31, 0.47}, {0.23, 0.55}};
    NSRect sq = squareOf(box);
    NSBezierPath *disc = discPath(sq);
    [disc appendBezierPath: polyline(sq, line, arrow, 9, YES)];
    [disc fill];
}

static void drawHeartFill(NSRect box, CGFloat line) {
    (void)line;
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint: at(box, 0.5, 0.04)];
    [path curveToPoint: at(box, 0, 0.66) controlPoint1: at(box, 0.2, 0.28) controlPoint2: at(box, 0, 0.45)];
    [path curveToPoint: at(box, 0.27, 0.95) controlPoint1: at(box, 0, 0.83) controlPoint2: at(box, 0.12, 0.95)];
    [path curveToPoint: at(box, 0.5, 0.79) controlPoint1: at(box, 0.38, 0.95) controlPoint2: at(box, 0.46, 0.89)];
    [path curveToPoint: at(box, 0.73, 0.95) controlPoint1: at(box, 0.54, 0.89) controlPoint2: at(box, 0.62, 0.95)];
    [path curveToPoint: at(box, 1, 0.66) controlPoint1: at(box, 0.88, 0.95) controlPoint2: at(box, 1, 0.83)];
    [path curveToPoint: at(box, 0.5, 0.04) controlPoint1: at(box, 1, 0.45) controlPoint2: at(box, 0.8, 0.28)];
    [path closePath];
    [path fill];
}

// A filled padlock; the shackle of an open one ends above the body on the right.
static void drawPadlockFill(NSRect box, CGFloat line, BOOL open) {
    box = squareOf(box);
    NSRect body = part(box, 0.12, 0, 0.88, 0.56);
    [[NSBezierPath bezierPathWithRoundedRect: body xRadius: line yRadius: line] fill];
    CGFloat top = open ? 0.8 : 0.74;
    NSBezierPath *shackle = strokePath(line);
    [shackle moveToPoint: at(box, 0.28, 0.5)];
    [shackle lineToPoint: at(box, 0.28, top)];
    [shackle appendBezierPathWithArcWithCenter: at(box, 0.5, top) radius: 0.22 * NSWidth(box) startAngle: 180 endAngle: 0
                                     clockwise: YES];
    if (!open)
        [shackle lineToPoint: at(box, 0.72, 0.5)];
    [shackle stroke];
}

static void drawLockFill(NSRect box, CGFloat line) { drawPadlockFill(box, line, NO); }
static void drawLockOpenFill(NSRect box, CGFloat line) { drawPadlockFill(box, line, YES); }

// A page with a cut corner and a zipper down its middle.
static void drawDocZipper(NSRect box, CGFloat line) {
    static const CGFloat page[5][2] = {{0.12, 0}, {0.12, 1}, {0.62, 1}, {0.88, 0.74}, {0.88, 0}};
    [polyline(box, line, page, 5, YES) stroke];
    strokeLine(box, line, 0.44, 0.84, 0.56, 0.84);
    strokeLine(box, line, 0.44, 0.63, 0.56, 0.63);
    [[NSBezierPath bezierPathWithRoundedRect: part(box, 0.39, 0.16, 0.61, 0.44) xRadius: line / 2 yRadius: line / 2] fill];
}

// A dial with marks along its rim and a needle that points up to the right.
static void drawSpeedometer(NSRect box, CGFloat line) {
    static const CGFloat marks[4][2] = {{-1, 0}, {-0.7071, 0.7071}, {0, 1}, {1, 0}};
    NSRect sq = squareOf(box);
    strokeOval(sq, line);
    for (int i = 0; i < 4; i++)
        strokeLine(sq, line, 0.5 + 0.38 * marks[i][0], 0.5 + 0.38 * marks[i][1], 0.5 + 0.32 * marks[i][0],
                   0.5 + 0.32 * marks[i][1]);
    [[NSBezierPath bezierPathWithOvalInRect: part(sq, 0.4, 0.32, 0.6, 0.52)] fill];
    strokeLine(sq, line, 0.5, 0.42, 0.72, 0.72);
}

// The letter i with its serifs.
static void drawInfo(NSRect box, CGFloat line) {
    [[NSBezierPath bezierPathWithOvalInRect: part(box, 0.4, 0.8, 0.6, 1)] fill];
    [NSBezierPath fillRect: part(box, 0.42, 0, 0.6, 0.66)];
    [NSBezierPath fillRect: part(box, 0.3, 0.56, 0.6, 0.66)];
    [NSBezierPath fillRect: part(box, 0.28, 0, 0.74, 0.1)];
}

// A single note: a head, a stem and a flag.
static void drawMusicNote(NSRect box, CGFloat line) {
    [[NSBezierPath bezierPathWithOvalInRect: part(box, 0.18, 0, 0.6, 0.32)] fill];
    [NSBezierPath fillRect: part(box, 0.48, 0.16, 0.6, 1)];
    NSBezierPath *flag = [NSBezierPath bezierPath];
    [flag moveToPoint: at(box, 0.56, 1)];
    [flag curveToPoint: at(box, 0.84, 0.54) controlPoint1: at(box, 0.62, 0.8) controlPoint2: at(box, 0.92, 0.76)];
    [flag curveToPoint: at(box, 0.56, 0.76) controlPoint1: at(box, 0.8, 0.68) controlPoint2: at(box, 0.68, 0.72)];
    [flag closePath];
    [flag fill];
}

// Four arrows from the centre, one to each side.
// a cross with four arrow heads; Example (#bybylang): fn arrows4() { vline(); hline(); for side in 4 { head(side) } }
static void drawArrowsFourWays(NSRect box, CGFloat line) {
    strokeLine(box, line, 0.5, 0.02, 0.5, 0.98);
    strokeLine(box, line, 0.02, 0.5, 0.98, 0.5);
    arrowHead(box, line, 0.5, 0.98, 0, 1, 0.16);
    arrowHead(box, line, 0.5, 0.02, 0, -1, 0.16);
    arrowHead(box, line, 0.98, 0.5, 1, 0, 0.16);
    arrowHead(box, line, 0.02, 0.5, -1, 0, 0.16);
}

// A magnifying glass with an arrow to the upper left and one to the lower right in its lens.
// a lens and handle with a diagonal double arrow; Example (#bybylang): fn magnifier() { oval(); handle(); diagonal_arrow() }
static void drawMagnifierDiagonal(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    static const CGFloat upper[3][2] = {{0.21, 0.6}, {0.21, 0.79}, {0.4, 0.79}};
    static const CGFloat lower[3][2] = {{0.59, 0.6}, {0.59, 0.41}, {0.4, 0.41}};
    strokeOval(part(sq, 0, 0.2, 0.8, 1), line);
    strokeLine(sq, line * 1.5, 0.7, 0.3, 0.97, 0.03);
    strokeLine(sq, line, 0.21, 0.79, 0.59, 0.41);
    [polyline(sq, line, upper, 3, NO) stroke];
    [polyline(sq, line, lower, 3, NO) stroke];
}

// A square with the looped square of the Command key in it.
// a box, the grid of the Command key and its four loops; Example (#bybylang): fn command() { box(); for i in 2 { vline(i); hline(i) }; for corner in loops { oval(corner) } }
static void drawCommandSquare(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    static const CGFloat loops[4][2] = {{0.22, 0.22}, {0.6, 0.22}, {0.22, 0.6}, {0.6, 0.6}};
    strokeBox(sq, line);
    for (int i = 0; i < 2; i++) {
        CGFloat x = i ? 0.6 : 0.4;
        strokeLine(sq, line * 0.75, x, 0.31, x, 0.69);
        strokeLine(sq, line * 0.75, 0.31, x, 0.69, x);
    }
    for (int i = 0; i < 4; i++)
        strokeOval(part(sq, loops[i][0], loops[i][1], loops[i][0] + 0.18, loops[i][1] + 0.18), line * 0.75);
}

// The arrow of the mouse pointer, with its tip at the centre of box.
// fills the seven-point arrow; Example (#bybylang): fn pointer() { fill polygon(points) }
static void drawPointer(NSRect box, CGFloat line) {
    static const CGFloat pointer[7][2] = {{0.42, 0.58}, {0.42, 0.06}, {0.55, 0.18}, {0.64, 0}, {0.74, 0.05}, {0.66, 0.22}, {0.83, 0.22}};
    [polyline(box, line, pointer, 7, YES) fill];
}

// The pointer with rays around its tip.
// pointer plus five rays; Example (#bybylang): fn rays() { pointer(); for r in rays { line(r) } }
static void drawPointerRays(NSRect box, CGFloat line) {
    static const CGFloat rays[5][4] = {{0.42, 0.78, 0.42, 1}, {0.26, 0.74, 0.11, 0.89}, {0.2, 0.58, 0, 0.58}, {0.26, 0.42, 0.11, 0.27}, {0.58, 0.74, 0.73, 0.89}};
    drawPointer(box, line);
    for (int i = 0; i < 5; i++)
        strokeLine(box, line, rays[i][0], rays[i][1], rays[i][2], rays[i][3]);
}

// The pointer with two arcs around its tip.
// pointer plus two arcs; Example (#bybylang): fn click() { pointer(); for radius in [0.22, 0.4] { arc(radius, 10..250) } }
static void drawPointerClick(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    drawPointer(box, line);
    for (int i = 0; i < 2; i++) {
        NSBezierPath *arc = strokePath(line);
        [arc appendBezierPathWithArcWithCenter: at(sq, 0.42, 0.58)
                                        radius: NSWidth(sq) * (i ? 0.4 : 0.22)
                                    startAngle: 10
                                      endAngle: 250];
        [arc stroke];
    }
}

// A circle with a dot at its centre and a triangle that points outwards on each side.
// circle, centre dot and a triangle towards each side; Example (#bybylang): fn compass() { circle(); dot(); for (dx, dy) in sides { fill triangle(dx, dy) } }
static void drawCircleDotTriangles(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    strokeOval(sq, line);
    [[NSBezierPath bezierPathWithOvalInRect: part(sq, 0.42, 0.42, 0.58, 0.58)] fill];
    for (int side = 0; side < 4; side++) {
        static const int across[4] = {1, 0, -1, 0}, up[4] = {0, 1, 0, -1};
        CGFloat dx = across[side], dy = up[side];
        CGFloat triangle[3][2] = {{0.5 + 0.36 * dx, 0.5 + 0.36 * dy},
                                  {0.5 + 0.21 * dx - 0.1 * dy, 0.5 + 0.21 * dy + 0.1 * dx},
                                  {0.5 + 0.21 * dx + 0.1 * dy, 0.5 + 0.21 * dy - 0.1 * dx}};
        [polyline(sq, line, triangle, 3, YES) fill];
    }
}

// Two mountains, the lower one behind the other.
// front triangle and the visible part of the back one; Example (#bybylang): fn mountains() { polygon(front); polyline(back); base() }
static void drawTwoMountains(NSRect box, CGFloat line) {
    static const CGFloat front[3][2] = {{0, 0.12}, {0.38, 0.86}, {0.76, 0.12}};
    static const CGFloat back[3][2] = {{0.59, 0.45}, {0.7, 0.64}, {1, 0.12}};
    [polyline(box, line, front, 3, YES) stroke];
    [polyline(box, line, back, 3, NO) stroke];
    strokeLine(box, line, 0.76, 0.12, 1, 0.12);
}

// Two crossed orbits, each with an arrow head at one of its ends.
// two ovals with an arrow head each; Example (#bybylang): fn orbits() { oval(wide); oval(tall); head(); head() }
static void drawRotateOrbits(NSRect box, CGFloat line) {
    NSRect sq = squareOf(box);
    strokeOval(part(sq, 0.08, 0.32, 0.86, 0.68), line);
    strokeOval(part(sq, 0.29, 0.06, 0.65, 0.84), line);
    arrowHead(sq, line, 0.86, 0.6, 0, 1, 0.14);
    arrowHead(sq, line, 0.57, 0.84, 1, 0, 0.14);
}

// A rounded rectangle with a top header strip and three dashed list rows.
static void drawListDashHeaderRectangle(NSRect box, CGFloat line) {
    strokeBox(part(box, 0.04, 0.08, 0.96, 0.92), line);
    strokeLine(box, line, 0.04, 0.70, 0.96, 0.70);
    for (int i = 0; i < 3; i++) {
        CGFloat y = 0.54 - 0.16 * i;
        strokeLine(box, line, 0.18, y, 0.28, y);
        strokeLine(box, line, 0.38, y, 0.82, y);
    }
}

// An envelope with two stacked top edges behind it.
static void drawMailStack(NSRect box, CGFloat line) {
    static const CGFloat envelope[4][2] = {{0.04, 0.06}, {0.96, 0.06}, {0.96, 0.64}, {0.04, 0.64}};
    static const CGFloat flap[3][2] = {{0.04, 0.64}, {0.5, 0.34}, {0.96, 0.64}};
    [polyline(box, line, envelope, 4, YES) stroke];
    [polyline(box, line, flap, 3, NO) stroke];
    strokeLine(box, line, 0.14, 0.78, 0.86, 0.78);
    strokeLine(box, line, 0.24, 0.92, 0.76, 0.92);
}

// A horizontal arrow pointing toward a vertical stop line at the leading or trailing edge.
static void drawArrowHorizontalToLine(NSRect box, CGFloat line, BOOL forward) {
    if (forward) {
        strokeLine(box, line, 0.04, 0.5, 0.72, 0.5);
        arrowHead(box, line, 0.72, 0.5, 1, 0, 0.24);
        strokeLine(box, line, 0.92, 0.14, 0.92, 0.86);
    } else {
        strokeLine(box, line, 0.96, 0.5, 0.28, 0.5);
        arrowHead(box, line, 0.28, 0.5, -1, 0, 0.24);
        strokeLine(box, line, 0.08, 0.14, 0.08, 0.86);
    }
}

static void drawArrowForwardToLine(NSRect box, CGFloat line) { drawArrowHorizontalToLine(box, line, YES); }
static void drawArrowBackwardToLine(NSRect box, CGFloat line) { drawArrowHorizontalToLine(box, line, NO); }

static void drawDoubleChevronForward(NSRect box, CGFloat line) {
    static const CGFloat first[3][2] = {{0.16, 0.82}, {0.48, 0.5}, {0.16, 0.18}};
    static const CGFloat second[3][2] = {{0.52, 0.82}, {0.84, 0.5}, {0.52, 0.18}};
    [polyline(box, line, first, 3, NO) stroke];
    [polyline(box, line, second, 3, NO) stroke];
}

static const struct {
    const char *name;
    GlyphDrawer draw;
} glyphs[] = {
    { "1.magnifyingglass", drawOneMagnifier },
    { "arrow.up.and.down.and.arrow.left.and.right", drawArrowsFourWays },
    { "arrow.up.left.and.down.right.magnifyingglass", drawMagnifierDiagonal },
    { "command.square", drawCommandSquare },
    { "cursorarrow.click", drawPointerClick },
    { "cursorarrow.rays", drawPointerRays },
    { "dot.arrowtriangles.up.right.down.left.circle", drawCircleDotTriangles },
    { "mountain.2", drawTwoMountains },
    { "rotate.3d", drawRotateOrbits },
    { "clock.fill", drawClockFill },
    { "chevron.right.2", drawChevronsRight },
    { "plusminus.circle", drawPlusMinusCircle },
    { "plusminus.circle.fill", drawPlusMinusCircleFill },
    { "burst", drawBurst },
    { "burst.fill", drawBurstFill },
    { "exclamationmark.octagon", drawExclamationOctagon },
    { "exclamationmark.octagon.fill", drawExclamationOctagonFill },
    { "photo.on.rectangle.angled", drawPhotoAngled },
    { "square.stack.3d.up.fill", drawTileStackFill },
    { "align.horizontal.left", drawAlignHorizontalLeft },
    { "appearance", drawAppearance },
    { "applewatch", drawWatch },
    { "archivebox", drawArchiveBox },
    { "arrow.backward.to.line", drawArrowBackwardToLine },
    { "arrow.down.circle", drawCircleArrowDown },
    { "arrow.down.circle.dotted", drawCircleArrowDownDotted },
    { "arrow.down.to.line", drawArrowToLine },
    { "arrow.forward.to.line", drawArrowForwardToLine },
    { "arrow.left.arrow.right", drawArrowsLeftRight },
    { "arrow.right.and.smalltarget", drawArrowToTarget },
    { "arrow.right.to.line", drawArrowForwardToLine },
    { "arrow.turn.down.left", drawTurnDownLeft },
    { "arrow.turn.down.right", drawTurnDownRight },
    { "arrow.turn.right.down", drawTurnRightDown },
    { "arrow.up.arrow.down", drawArrowsUpDown },
    { "arrow.up.circle", drawCircleArrowUp },
    { "arrow.up.circle.dotted", drawCircleArrowUpDotted },
    { "arrow.up.circle.fill", drawCircleArrowUpFill },
    { "arrowshape.turn.up.backward", drawArrowTurnedBack },
    { "arrowshape.turn.up.backward.2", drawArrowsTurnedBack },
    { "arrowshape.turn.up.forward", drawArrowTurnedForward },
    { "bag.fill", drawBagFill },
    { "bell.and.waves.left.and.right", drawBellAndWaves },
    { "bolt.horizontal", drawBoltHorizontal },
    { "bubbles.and.sparkles", drawBubbleSparkles },
    { "building.columns", drawColumns },
    { "building.columns.fill", drawColumnsFill },
    { "calculator", drawCalculator },
    { "camera.filters", drawThreeFilters },
    { "camera.viewfinder", drawViewfinder },
    { "car", drawCar },
    { "character.textbox", drawCharacterTextbox },
    { "chart.bar", drawBarChart },
    { "checklist", drawChecklist },
    { "checkmark.diamond", drawCheckDiamond },
    { "checkmark.seal", drawCheckSeal },
    { "chevron.forward.2", drawDoubleChevronForward },
    { "circle", drawCircle },
    { "circle.fill", drawCircleFill },
    { "circle.rectangle.dashed", drawCircleRectDashed },
    { "circle.rectangle.filled.pattern.diagonalline", drawHatchedShapes },
    { "command.square.fill", drawCommandSquareFill },
    { "creditcard", drawCreditCard },
    { "curlybraces", drawCurlyBraces },
    { "doc.plaintext", drawPageText },
    { "doc.text", drawPageText },
    { "doc.text.magnifyingglass", drawDocMagnifier },
    { "doc.zipper", drawDocZipper },
    { "document.viewfinder.fill", drawDocViewfinderFill },
    { "eject.fill", drawEjectFill },
    { "envelope.and.arrow.3.down", drawEnvelopeArrows },
    { "escape", drawEscape },
    { "exclamationmark", drawExclamation },
    { "exclamationmark.2", drawTwoExclamations },
    { "exclamationmark.triangle.fill", drawExclamationTriangleFill },
    { "emoji.face.grinning", drawGrinningFace },
    { "face.smiling", drawSmilingFace },
    { "filemenu.and.selection", drawMenuSelection },
    { "folder", drawFolder },
    { "folder.fill", drawFolderFill },
    { "globe", drawNetwork },
    { "heart.fill", drawHeartFill },
    { "highlighter", drawBrush },
    { "hifispeaker.2", drawTwoHifiSpeakers },
    { "house.fill", drawHouseFill },
    { "info", drawInfo },
    { "inset.filled.bottomhalf.rectangle", drawPanelBottom },
    { "inset.filled.bottomthird.square", drawPanelBottomThird },
    { "inset.filled.lefthalf.topright.bottomright.rectangle", drawPanelLeftSplit },
    { "inset.filled.rectangle", drawInsetFilledRect },
    { "inset.filled.righthalf.rectangle", drawPanelRight },
    { "ipad.landscape.and.iphone", drawIpadAndIphone },
    { "laptopcomputer", drawLaptop },
    { "largecircle.fill.circle", drawLargeCircleFillCircle },
    { "list.dash.header.rectangle", drawListDashHeaderRectangle },
    { "list.triangle", drawListTriangle },
    { "location", drawLocation },
    { "lock.fill", drawLockFill },
    { "lock.open.fill", drawLockOpenFill },
    { "macbook.and.vision.pro", drawLaptopHeadset },
    { "macwindow", drawMacWindow },
    { "mail.stack", drawMailStack },
    { "memorychip", drawChip },
    { "metal", drawHexagonM },
    { "minus.forwardslash.plus", drawMinusSlashPlus },
    { "moon.circle", drawMoonCircle },
    { "moon.circle.fill", drawMoonCircleFill },
    { "music.note", drawMusicNote },
    { "network", drawNetwork },
    { "number", drawNumber },
    { "paintbrush", drawBrush },
    { "paintbrush.pointed", drawBrush },
    { "paperclip", drawPaperclip },
    { "pencil.tip.crop.circle", drawPencilTipCircle },
    { "person.crop.circle", drawPersonCircle },
    { "playpause", drawPlayPause },
    { "plus.app", drawPlusSquare },
    { "plus.rectangle.on.rectangle", drawOverlapPlus },
    { "plus.square", drawPlusSquare },
    { "plus.square.on.square", drawOverlapPlus },
    { "point.fill.topleft.down.curvedto.point.fill.bottomright.up", drawCurveBetweenPoints },
    { "point.topleft.down.curvedto.point.bottomright.up", drawCurveBetweenPoints },
    { "radar", drawRadar },
    { "rectangle", drawRectangle },
    { "rectangle.2.swap", drawRectTwoSwap },
    { "rectangle.and.pencil.and.ellipsis", drawFieldPencil },
    { "rectangle.compress.vertical", drawVerticalCompress },
    { "rectangle.expand.vertical", drawVerticalExpand },
    { "rectangle.grid.1x2", drawRectangleRows },
    { "rectangle.on.rectangle.dashed", drawOverlapDashed },
    { "rectangle.on.rectangle.slash", drawOverlapSlash },
    { "rectangle.split.1x2", drawRectangleRows },
    { "rectangle.topthird.inset.filled", drawPanelTopThird },
    { "rectangle.trailingthird.inset.filled", drawPanelTrailingThird },
    { "rectangle.and.paperclip", drawPaperclip },
    { "safari", drawCompass },
    { "slider.horizontal.below.square.fill.and.square", drawSliderSquares },
    { "slider.horizontal.below.square.filled.and.square", drawSliderSquares },
    { "speaker", drawSpeaker },
    { "speedometer", drawSpeedometer },
    { "square.and.pencil", drawSheetPencil },
    { "square.dashed", drawSquareDashed },
    { "square.resize", drawSquareResize },
    { "square.stack.3d.down.right", drawOverlapPlain },
    { "square.stack.fill", drawSquareStackFill },
    { "stethoscope", drawStethoscope },
    { "switch.2", drawSwitches },
    { "tabbar.top.rectangle", drawTabbar },
    { "tablecells", drawTableCells },
    { "tablecells.badge.ellipsis", drawTableCellsEllipsis },
    { "text.document", drawPageText },
    { "text.line.magnify", drawDocMagnifier },
    { "text.page", drawPageText },
    { "text.square.filled", drawTextSquareFilled },
    { "textformat", drawTextFormat },
    { "textformat.alt", drawTextFormat },
    { "textformat.characters", drawTextFormat },
    { "textformat.size", drawTextFormat },
    { "textformat.size.larger", drawSizeLarger },
    { "textformat.size.smaller", drawSizeSmaller },
    { "trash", drawTrash },
    { "tray", drawTray },
    { "waveform", drawWaveform },
    { "xmark.bin", drawXBin },
    { "xmark.circle.fill", drawXmarkCircleFill },
    { "xmark.diamond", drawXDiamond },
    { "xmark.seal", drawXSeal },
};

static GlyphDrawer drawerForName(NSString *name) {
    const char *string = [name UTF8String];
    if (string == NULL)
        return NULL;
    for (size_t i = 0; i < sizeof(glyphs) / sizeof(glyphs[0]); i++)
        if (strcmp(glyphs[i].name, string) == 0)
            return glyphs[i].draw;
    return NULL;
}

static const struct {
    const char *symbol;
    const char *svg;
} adwaitaSymbols[] = {
    { "alarm", "alarm-symbolic" },
    { "antenna.radiowaves.left.and.right", "network-wireless-signal-excellent-symbolic" },
    { "apple.intelligence", "star-new-symbolic" },
    { "apple.terminal", "utilities-terminal-symbolic" },
    { "appstore", "system-software-install-symbolic" },
    { "appstore.app.fill", "system-software-install-symbolic" },
    { "arrow.clockwise", "view-refresh-symbolic" },
    { "arrow.counterclockwise", "edit-undo-symbolic" },
    { "arrow.down.left.and.arrow.up.right", "view-fullscreen-symbolic" },
    { "arrow.right.to.line.compact", "go-last-symbolic" },
    { "arrow.up.and.down.text.horizontal", "view-sort-descending-symbolic" },
    { "arrow.up.forward.app", "focus-windows-symbolic" },
    { "arrow.up.forward.app.fill", "focus-windows-symbolic" },
    { "arrow.up.forward.square", "focus-windows-symbolic" },
    { "arrow.up.right.square", "focus-windows-symbolic" },
    { "arrow.up.to.line", "go-top-symbolic" },
    { "arrow.uturn.backward", "edit-undo-symbolic" },
    { "backward.end", "media-skip-backward-symbolic" },
    { "backward.end.fill", "media-skip-backward-symbolic" },
    { "backward.fill", "media-seek-backward-symbolic" },
    { "backward.frame", "media-skip-backward-symbolic" },
    { "backward.frame.fill", "media-skip-backward-symbolic" },
    { "bell", "preferences-system-notifications-symbolic" },
    { "bell.slash", "notifications-disabled-symbolic" },
    { "bold", "format-text-bold-symbolic" },
    { "bold.italic.underline", "format-text-bold-symbolic" },
    { "book", "user-bookmarks-symbolic" },
    { "book.closed", "user-bookmarks-symbolic" },
    { "bookmark", "user-bookmarks-symbolic" },
    { "bubble.left.and.bubble.right", "chat-message-new-symbolic" },
    { "calendar", "x-office-calendar-symbolic" },
    { "camera", "camera-photo-symbolic" },
    { "camera.on.rectangle", "camera-photo-symbolic" },
    { "checkmark.square", "checkbox-checked-symbolic" },
    { "checkmark.square.fill", "checkbox-checked-symbolic" },
    { "chevron.backward", "go-previous-symbolic" },
    { "chevron.compact.right", "go-next-symbolic" },
    { "chevron.down", "go-down-symbolic" },
    { "chevron.forward", "go-next-symbolic" },
    { "chevron.left", "go-previous-symbolic" },
    { "chevron.right", "go-next-symbolic" },
    { "chevron.up", "go-up-symbolic" },
    { "clock", "preferences-system-time-symbolic" },
    { "cloud", "weather-overcast-symbolic" },
    { "decrease.indent", "format-indent-less-symbolic" },
    { "delete.left", "edit-clear-symbolic" },
    { "desktopcomputer", "computer-symbolic" },
    { "display", "video-display-symbolic" },
    { "doc", "text-x-generic-symbolic" },
    { "doc.badge.gearshape", "preferences-system-symbolic" },
    { "doc.badge.gearshape.fill", "preferences-system-symbolic" },
    { "doc.badge.plus", "document-new-symbolic" },
    { "doc.on.doc", "edit-copy-symbolic" },
    { "document", "text-x-generic-symbolic" },
    { "document.on.clipboard", "edit-paste-symbolic" },
    { "document.on.document", "edit-copy-symbolic" },
    { "ellipsis", "view-more-horizontal-symbolic" },
    { "ellipsis.rectangle", "view-more-horizontal-symbolic" },
    { "ellipsis.rectangle.fill", "view-more-horizontal-symbolic" },
    { "envelope", "mail-unread-symbolic" },
    { "envelope.fill", "mail-unread-symbolic" },
    { "envelope.open", "mail-read-symbolic" },
    { "exclamationmark.triangle", "dialog-warning-symbolic" },
    { "eye", "view-reveal-symbolic" },
    { "eye.slash", "view-conceal-symbolic" },
    { "eyeglasses", "view-reveal-symbolic" },
    { "finder", "system-file-manager-symbolic" },
    { "flag", "emoji-flags-symbolic" },
    { "flag.fill", "emoji-flags-symbolic" },
    { "folder.badge.plus", "folder-new-symbolic" },
    { "forward.end", "media-skip-forward-symbolic" },
    { "forward.end.fill", "media-skip-forward-symbolic" },
    { "forward.fill", "media-seek-forward-symbolic" },
    { "forward.frame", "media-skip-forward-symbolic" },
    { "forward.frame.fill", "media-skip-forward-symbolic" },
    { "gamecontroller", "input-gaming-symbolic" },
    { "gear", "emblem-system-symbolic" },
    { "gearshape", "emblem-system-symbolic" },
    { "gearshape.2", "emblem-system-symbolic" },
    { "gearshape.fill", "emblem-system-symbolic" },
    { "headphones", "audio-headphones-symbolic" },
    { "house", "go-home-symbolic" },
    { "increase.indent", "format-indent-more-symbolic" },
    { "ipad", "computer-apple-ipad-symbolic" },
    { "iphone", "phone-apple-iphone-symbolic" },
    { "italic", "format-text-italic-symbolic" },
    { "keyboard", "input-keyboard-symbolic" },
    { "lightbulb", "dialog-information-symbolic" },
    { "line.3.horizontal", "view-list-symbolic" },
    { "link", "insert-link-symbolic" },
    { "link.badge.plus", "insert-link-symbolic" },
    { "list", "view-list-symbolic" },
    { "list.bullet", "view-list-bullet-symbolic" },
    { "list.bullet.indent", "view-list-bullet-symbolic" },
    { "list.dash", "view-list-symbolic" },
    { "lock", "system-lock-screen-symbolic" },
    { "lock.open", "changes-allow-symbolic" },
    { "long.text.page.and.pencil", "document-edit-symbolic" },
    { "macwindow.badge.plus", "window-new-symbolic" },
    { "macwindow.stack", "focus-windows-symbolic" },
    { "magnifyingglass", "system-search-symbolic" },
    // The search glass without the enclosure.
    { "magnifyingglass.circle", "system-search-symbolic" },
    { "mappin", "mark-location-symbolic" },
    { "mic", "audio-input-microphone-symbolic" },
    { "mic.fill", "audio-input-microphone-symbolic" },
    { "mic.slash", "microphone-disabled-symbolic" },
    { "mic.slash.fill", "microphone-disabled-symbolic" },
    { "microphone", "audio-input-microphone-symbolic" },
    { "microphone.fill", "audio-input-microphone-symbolic" },
    { "microphone.slash", "microphone-disabled-symbolic" },
    { "microphone.slash.fill", "microphone-disabled-symbolic" },
    { "minus", "list-remove-symbolic" },
    { "minus.magnifyingglass", "zoom-out-symbolic" },
    { "moon", "weather-clear-night-symbolic" },
    { "pause", "media-playback-pause-symbolic" },
    { "pause.fill", "media-playback-pause-symbolic" },
    { "pencil", "document-edit-symbolic" },
    { "person", "avatar-default-symbolic" },
    { "person.2", "system-users-symbolic" },
    { "person.2.fill", "system-users-symbolic" },
    { "person.badge.plus", "contact-new-symbolic" },
    { "person.crop.circle.fill", "avatar-default-symbolic" },
    { "person.fill", "avatar-default-symbolic" },
    { "person.wave.2", "avatar-default-symbolic" },
    { "phone", "call-start-symbolic" },
    { "phone.down", "call-stop-symbolic" },
    { "phone.down.fill", "call-stop-symbolic" },
    { "phone.fill", "call-start-symbolic" },
    { "photo", "image-x-generic-symbolic" },
    { "photo.on.rectangle", "image-x-generic-symbolic" },
    { "pin", "view-pin-symbolic" },
    { "pin.fill", "view-pin-symbolic" },
    { "play", "media-playback-start-symbolic" },
    { "play.fill", "media-playback-start-symbolic" },
    { "plus", "list-add-symbolic" },
    { "plus.bubble", "chat-message-new-symbolic" },
    { "plus.magnifyingglass", "zoom-in-symbolic" },
    { "plus.rectangle", "list-add-symbolic" },
    { "plus.square.dashed", "list-add-symbolic" },
    { "point.3.connected.trianglepath.dotted", "network-workgroup-symbolic" },
    { "power", "system-shutdown-symbolic" },
    { "printer", "document-print-symbolic" },
    { "puzzlepiece.extension", "application-x-addon-symbolic" },
    { "questionmark.circle", "system-help-symbolic" },
    { "questionmark.diamond", "system-help-symbolic" },
    { "record", "media-record-symbolic" },
    { "record.circle", "media-record-symbolic" },
    { "record.circle.fill", "media-record-symbolic" },
    { "rectangle.righthalf.filled", "sidebar-show-right-symbolic" },
    { "rectangle.split.2x1", "view-dual-symbolic" },
    { "rectangle.split.3x1", "view-dual-symbolic" },
    { "repeat", "media-playlist-repeat-symbolic" },
    { "repeat.1", "media-playlist-repeat-song-symbolic" },
    { "rotate.left", "object-rotate-left-symbolic" },
    { "rotate.right", "object-rotate-right-symbolic" },
    { "scissors", "edit-cut-symbolic" },
    { "share", "document-send-symbolic" },
    { "shippingbox", "package-x-generic-symbolic" },
    { "shuffle", "media-playlist-shuffle-symbolic" },
    { "sidebar", "sidebar-show-symbolic" },
    { "sidebar.leading", "sidebar-show-symbolic" },
    { "sidebar.left", "sidebar-show-symbolic" },
    { "sidebar.right", "sidebar-show-right-symbolic" },
    { "sidebar.trailing", "sidebar-show-right-symbolic" },
    { "sparkles", "star-new-symbolic" },
    { "speaker.slash", "audio-volume-muted-symbolic" },
    { "speaker.slash.fill", "audio-volume-muted-symbolic" },
    { "speaker.wave.1", "audio-volume-low-symbolic" },
    { "speaker.wave.1.fill", "audio-volume-low-symbolic" },
    { "square.and.arrow.down", "folder-download-symbolic" },
    { "square.and.arrow.up", "document-send-symbolic" },
    { "square.grid.2x2", "view-grid-symbolic" },
    { "square.grid.3x2", "view-grid-symbolic" },
    { "square.grid.3x3", "view-app-grid-symbolic" },
    { "stop", "media-playback-stop-symbolic" },
    { "stop.fill", "media-playback-stop-symbolic" },
    { "sun.max", "weather-clear-symbolic" },
    { "sun.max.fill", "display-brightness-symbolic" },
    { "tag", "bookmark-new-symbolic" },
    { "target", "find-location-symbolic" },
    { "terminal", "utilities-terminal-symbolic" },
    { "terminal.fill", "utilities-terminal-symbolic" },
    { "text.alignleft", "format-justify-left-symbolic" },
    { "text.append", "document-new-symbolic" },
    { "text.book.closed", "user-bookmarks-symbolic" },
    { "text.quote", "format-text-rich-symbolic" },
    { "text.replace", "document-edit-symbolic" },
    { "tray.and.arrow.down", "folder-download-symbolic" },
    { "tv", "tv-symbolic" },
    { "uiwindow.split.2x1", "view-dual-symbolic" },
    { "underline", "format-text-underline-symbolic" },
    { "wifi", "network-wireless-signal-excellent-symbolic" },
    { "wifi.slash", "network-wireless-disabled-symbolic" },
    { "wrench.and.screwdriver", "preferences-other-symbolic" },
    { "xmark", "window-close-symbolic" },
    { "xmark.octagon", "dialog-error-symbolic" },
    { "xmark.octagon.fill", "dialog-error-symbolic" },
    { "zzz", "weather-clear-night-symbolic" },
    { "accessibility.fill", "preferences-desktop-accessibility-symbolic" },
    { "airplane", "airplane-mode-symbolic" },
    { "arrow.2.squarepath", "media-playlist-repeat-symbolic" },
    { "arrow.turn.up.left", "mail-reply-sender-symbolic" },
    { "arrow.turn.up.right", "mail-forward-symbolic" },
    { "arrow.up.right.and.arrow.down.left", "view-restore-symbolic" },
    { "arrow.uturn.forward", "edit-redo-symbolic" },
    { "arrow.uturn.left", "edit-undo-symbolic" },
    { "arrow.uturn.right", "edit-redo-symbolic" },
    { "eye.fill", "view-reveal-symbolic" },
    { "faceid", "auth-face-symbolic" },
    { "fork.knife", "emoji-food-symbolic" },
    { "icloud", "weather-overcast-symbolic" },
    { "line.horizontal.3", "view-list-symbolic" },
    { "list.number", "view-list-ordered-symbolic" },
    { "macwindow.on.rectangle", "view-paged-symbolic" },
    { "pencil.line", "document-edit-symbolic" },
    { "person.badge.plus.fill", "contact-new-symbolic" },
    { "person.fill.badge.plus", "contact-new-symbolic" },
    { "phone.arrow.down.left", "call-incoming-symbolic" },
    { "phone.arrow.down.left.fill", "call-incoming-symbolic" },
    { "phone.arrow.up.right", "call-outgoing-symbolic" },
    { "phone.arrow.up.right.fill", "call-outgoing-symbolic" },
    { "photo.on.rectangle.fill", "image-x-generic-symbolic" },
    { "scanner", "scanner-symbolic" },
    { "scanner.fill", "scanner-symbolic" },
    { "speaker.wave.2", "audio-volume-medium-symbolic" },
    { "speaker.wave.2.fill", "audio-volume-medium-symbolic" },
    { "speaker.wave.3", "audio-volume-high-symbolic" },
    { "speaker.wave.3.fill", "audio-volume-high-symbolic" },
    { "square.grid.2x2.fill", "view-grid-symbolic" },
    { "star.fill", "starred-symbolic" },
    { "star.leadinghalf.filled", "semi-starred-symbolic" },
    { "strikethrough", "format-text-strikethrough-symbolic" },
    { "text.aligncenter", "format-justify-center-symbolic" },
    { "text.alignright", "format-justify-right-symbolic" },
    { "touchid", "auth-fingerprint-symbolic" },
    { "tray.and.arrow.up", "send-to-symbolic" },
    { "checkmark", "object-select-symbolic" },
    { "info.circle", "help-about-symbolic" },
    { "decrease.quotelevel", "format-indent-less-symbolic" },
    { "envelope.and.arrow.trianglehead.branch", "mail-forward-symbolic" },
    { "increase.quotelevel", "format-indent-more-symbolic" },
    { "textformat.characters.dottedunderline", "format-text-underline-symbolic" },
    { "wrench.adjustable", "preferences-other-symbolic" },
};

static const struct {
    const char *symbol;
    const char *svg;
} tablerSymbols[] = {
    { "arrow.down", "tabler-arrow-down" },
    { "arrow.left", "tabler-arrow-left" },
    { "arrow.right", "tabler-arrow-right" },
    { "arrow.up", "tabler-arrow-up" },
    { "arrowshape.down", "tabler-arrow-big-down" },
    { "arrowshape.down.fill", "tabler-arrow-big-down-filled" },
    { "arrowshape.up", "tabler-arrow-big-up" },
    { "arrowshape.up.fill", "tabler-arrow-big-up-filled" },
    { "at", "tabler-at" },
    { "atom", "tabler-atom" },
    { "battery.0", "tabler-battery" },
    { "bell.fill", "tabler-bell-filled" },
    { "cart", "tabler-shopping-cart" },
    { "cart.fill", "tabler-shopping-cart-filled" },
    { "cloud.fill", "tabler-cloud-filled" },
    { "exclamationmark.circle", "tabler-alert-circle" },
    { "flame", "tabler-flame" },
    { "flame.fill", "tabler-flame-filled" },
    { "gift", "tabler-gift" },
    { "gift.fill", "tabler-gift-filled" },
    { "hand.raised", "tabler-hand-stop" },
    { "hand.thumbsdown", "tabler-thumb-down" },
    { "hand.thumbsdown.fill", "tabler-thumb-down-filled" },
    { "hand.thumbsup", "tabler-thumb-up" },
    { "hand.thumbsup.fill", "tabler-thumb-up-filled" },
    { "heart", "tabler-heart" },
    { "leaf", "tabler-leaf" },
    { "line.3.horizontal.decrease", "tabler-filter" },
    // The enclosure is not drawn, as for the other circle names.
    { "line.3.horizontal.decrease.circle", "tabler-filter" },
    // Another order of the same words, probably for Mail's message filter button; the fill is not drawn either.
    { "line.horizontal.3.decrease.circle", "tabler-filter" },
    { "line.horizontal.3.decrease.circle.fill", "tabler-filter" },
    { "location.fill", "tabler-location-filled" },
    { "map", "tabler-map" },
    { "map.fill", "tabler-map-filled" },
    { "moon.fill", "tabler-moon-filled" },
    { "paperplane", "tabler-send" },
    { "paperplane.fill", "tabler-send-filled" },
    { "person.3", "tabler-users-group" },
    { "person.3.fill", "tabler-users-group" },
    { "photo.stack", "tabler-library-photo" },
    { "photo.stack.fill", "tabler-library-photo-filled" },
    { "pin.slash", "tabler-pinned-off" },
    { "qrcode", "tabler-qrcode" },
    { "questionmark", "tabler-question-mark" },
    { "ruler", "tabler-ruler-2" },
    { "square.stack.3d.up", "tabler-stack-2" },
    { "text.viewfinder", "tabler-text-scan-2" },
    { "trash.slash", "tabler-trash-off" },
    { "video.slash", "tabler-video-off" },
    { "accessibility", "tabler-accessible" },
    { "airplane.arrival", "tabler-plane-arrival-filled" },
    { "airplane.departure", "tabler-plane-departure-filled" },
    { "ant", "tabler-bug" },
    { "ant.fill", "tabler-bug-filled" },
    { "app", "tabler-square-rounded" },
    { "app.fill", "tabler-square-rounded-filled" },
    { "archivebox.fill", "tabler-archive-filled" },
    { "arrow.backward", "tabler-arrow-left" },
    { "arrow.forward", "tabler-arrow-right" },
    { "arrow.left.and.right", "tabler-arrows-horizontal" },
    { "arrow.triangle.turn.up.right.diamond", "tabler-direction-sign" },
    { "arrow.triangle.turn.up.right.diamond.fill", "tabler-direction-sign-filled" },
    { "arrow.up.and.down", "tabler-arrows-vertical" },
    { "arrow.up.forward", "tabler-arrow-up-right" },
    { "backward", "tabler-player-track-prev" },
    { "bag", "tabler-shopping-bag" },
    { "battery.0percent", "tabler-battery" },
    { "bicycle", "tabler-bike" },
    { "bolt", "tabler-bolt" },
    { "bolt.fill", "tabler-bolt-filled" },
    { "bolt.slash", "tabler-bolt-off" },
    { "brain", "tabler-brain" },
    { "briefcase", "tabler-briefcase" },
    { "briefcase.fill", "tabler-briefcase-filled" },
    { "bubble", "tabler-message-circle" },
    { "bubble.fill", "tabler-message-circle-filled" },
    { "bubble.left", "tabler-message-circle" },
    { "bubble.left.and.text.bubble.right", "tabler-messages" },
    { "bubble.left.fill", "tabler-message-circle-filled" },
    { "building", "tabler-building" },
    { "bus", "tabler-bus" },
    { "bus.fill", "tabler-bus-filled" },
    { "character", "tabler-typography" },
    { "chart.bar.doc.horizontal", "tabler-report-analytics" },
    { "chart.line.downtrend.xyaxis", "tabler-trending-down" },
    { "chart.line.uptrend.xyaxis", "tabler-trending-up" },
    { "chart.xyaxis.line", "tabler-chart-line" },
    { "checkmark.seal.fill", "tabler-rosette-discount-check-filled" },
    { "checkmark.shield", "tabler-shield-check" },
    { "checkmark.shield.fill", "tabler-shield-check-filled" },
    { "chevron.compact.down", "tabler-chevron-compact-down" },
    { "chevron.compact.left", "tabler-chevron-compact-left" },
    { "chevron.compact.up", "tabler-chevron-compact-up" },
    { "chevron.left.forwardslash.chevron.right", "tabler-code" },
    { "chevron.left.slash.chevron.right", "tabler-code" },
    { "chevron.up.chevron.down", "tabler-selector" },
    { "circle.grid.3x3", "tabler-grid-dots" },
    { "circle.grid.3x3.fill", "tabler-grid-dots" },
    { "clock.arrow.circlepath", "tabler-history" },
    { "clock.arrow.trianglehead.counterclockwise.rotate.90", "tabler-history" },
    { "cpu", "tabler-cpu" },
    { "crop", "tabler-crop" },
    { "cross", "tabler-cross" },
    { "cross.fill", "tabler-cross-filled" },
    { "crown", "tabler-crown" },
    { "crown.fill", "tabler-crown-filled" },
    { "doc.fill", "tabler-file-filled" },
    { "doc.plaintext.fill", "tabler-file-text-filled" },
    { "doc.text.fill", "tabler-file-text-filled" },
    { "document.fill", "tabler-file-filled" },
    { "dollarsign", "tabler-currency-dollar" },
    { "dot.radiowaves.left.and.right", "tabler-access-point" },
    { "drop", "tabler-droplet" },
    { "drop.fill", "tabler-droplet-filled" },
    { "ear", "tabler-ear" },
    { "envelope.open.fill", "tabler-mail-opened-filled" },
    { "exclamationmark.circle.fill", "tabler-alert-circle-filled" },
    { "exclamationmark.shield", "tabler-shield-exclamation" },
    { "face.smiling.fill", "tabler-mood-smile-filled" },
    { "face.smiling.inverse", "tabler-mood-smile-filled" },
    { "figure.american.football", "tabler-ball-american-football" },
    { "figure.martial.arts", "tabler-karate" },
    { "figure.outdoor.cycle", "tabler-bike" },
    { "figure.pool.swim", "tabler-swimming" },
    { "figure.skiing.downhill", "tabler-ski-jumping" },
    { "figure.snowboarding", "tabler-snowboarding" },
    { "figure.strengthtraining.traditional", "tabler-barbell" },
    { "figure.table.tennis", "tabler-ping-pong" },
    { "film", "tabler-movie" },
    { "film.fill", "tabler-movie-filled" },
    { "forward", "tabler-player-track-next" },
    { "function", "tabler-math-function" },
    { "globe.americas", "tabler-world" },
    { "globe.europe.africa", "tabler-world" },
    { "graduationcap", "tabler-school" },
    { "graduationcap.fill", "tabler-school-filled" },
    { "hand.point.up.left", "tabler-hand-finger" },
    { "hand.raised.slash", "tabler-hand-off" },
    { "hand.wave", "tabler-hand-move" },
    { "heart.slash", "tabler-heart-off" },
    { "hourglass", "tabler-hourglass" },
    { "hourglass.bottomhalf.filled", "tabler-hourglass-low" },
    { "icloud.and.arrow.down", "tabler-cloud-download" },
    { "icloud.and.arrow.up", "tabler-cloud-upload" },
    { "icloud.fill", "tabler-cloud-filled" },
    { "infinity", "tabler-infinity" },
    { "iphone.radiowaves.left.and.right", "tabler-device-mobile-vibration" },
    { "key", "tabler-key" },
    { "key.slash", "tabler-key-off" },
    { "ladybug", "tabler-bug" },
    { "ladybug.fill", "tabler-bug-filled" },
    { "laptopcomputer.and.iphone", "tabler-devices" },
    { "lasso", "tabler-lasso" },
    { "list.bullet.clipboard", "tabler-clipboard-list" },
    { "list.bullet.clipboard.fill", "tabler-clipboard-list-filled" },
    { "location.north", "tabler-navigation" },
    { "location.north.fill", "tabler-navigation-filled" },
    { "location.north.line", "tabler-navigation" },
    { "location.north.line.fill", "tabler-navigation-filled" },
    { "megaphone", "tabler-speakerphone" },
    { "message", "tabler-message-circle" },
    { "message.fill", "tabler-message-circle-filled" },
    { "mug", "tabler-mug" },
    { "mug.fill", "tabler-mug-filled" },
    { "nosign", "tabler-ban" },
    { "paintpalette", "tabler-palette" },
    { "paintpalette.fill", "tabler-palette-filled" },
    { "percent", "tabler-percentage" },
    { "person.crop.square", "tabler-user-square" },
    { "person.crop.square.fill", "tabler-user-square-filled" },
    { "person.text.rectangle", "tabler-id" },
    { "person.text.rectangle.fill", "tabler-id-filled" },
    { "pills", "tabler-pills" },
    { "pills.fill", "tabler-pills-filled" },
    { "pip", "tabler-picture-in-picture" },
    { "plus.forwardslash.minus", "tabler-plus-minus" },
    { "questionmark.circle.fill", "tabler-help-circle-filled" },
    { "quote.opening", "tabler-quote-filled" },
    { "rectangle.on.rectangle", "tabler-squares" },
    { "rectangle.on.rectangle.angled", "tabler-cards" },
    { "rectangle.portrait.and.arrow.forward", "tabler-logout" },
    { "rectangle.portrait.and.arrow.forward.fill", "tabler-logout" },
    { "rectangle.portrait.and.arrow.right", "tabler-logout" },
    { "rectangle.portrait.and.arrow.right.fill", "tabler-logout" },
    { "rectangle.ratio.16.to.9", "tabler-crop-16-9" },
    { "rosette", "tabler-rosette" },
    { "seal", "tabler-rosette" },
    { "seal.fill", "tabler-rosette-filled" },
    { "shield", "tabler-shield" },
    { "shield.checkered", "tabler-shield-checkered" },
    { "shield.fill", "tabler-shield-filled" },
    { "shield.lefthalf.filled", "tabler-shield-half" },
    { "shield.pattern.checkered", "tabler-shield-checkered" },
    { "shield.slash", "tabler-shield-off" },
    { "signature", "tabler-signature" },
    { "slider.horizontal.3", "tabler-adjustments-horizontal" },
    { "sparkle", "tabler-sparkle" },
    { "sparkle.fill", "tabler-sparkle-filled" },
    { "speaker.fill", "tabler-volume-4-filled" },
    { "square", "tabler-square" },
    { "square.2.layers.3d", "tabler-stack" },
    { "square.2.layers.3d.fill", "tabler-stack-filled" },
    { "square.and.arrow.down.on.square", "tabler-stack-push" },
    { "square.and.arrow.up.on.square", "tabler-stack-pop" },
    { "square.fill", "tabler-square-filled" },
    { "square.on.square", "tabler-squares" },
    { "stopwatch", "tabler-stopwatch" },
    { "storefront", "tabler-building-store" },
    { "tag.fill", "tabler-tag-filled" },
    { "text.bubble", "tabler-message" },
    { "text.bubble.fill", "tabler-message-filled" },
    { "text.document.fill", "tabler-file-text-filled" },
    { "text.magnifyingglass", "tabler-list-search" },
    { "text.page.fill", "tabler-file-text-filled" },
    { "theatermasks", "tabler-masks-theater" },
    { "thermometer", "tabler-temperature" },
    { "thermometer.medium", "tabler-temperature" },
    { "ticket", "tabler-ticket" },
    { "ticket.fill", "tabler-ticket-filled" },
    { "timer", "tabler-stopwatch" },
    { "tram", "tabler-train" },
    { "tram.fill", "tabler-train-filled" },
    { "tram.fill.tunnel", "tabler-train-filled" },
    { "translate", "tabler-language" },
    { "trophy", "tabler-trophy" },
    { "trophy.fill", "tabler-trophy-filled" },
    { "umbrella", "tabler-umbrella" },
    { "umbrella.fill", "tabler-umbrella-filled" },
    { "wand.and.rays", "tabler-wand" },
    { "waveform.path.ecg", "tabler-activity" },
    { "xmark.square", "tabler-square-x" },
    { "xmark.square.fill", "tabler-square-x-filled" },
    { "arrow.up.right", "tabler-arrow-up-right" },
    { "arrow.up.left", "tabler-arrow-up-left" },
    { "arrow.down.right", "tabler-arrow-down-right" },
    { "arrow.down.left", "tabler-arrow-down-left" },
    { "key.fill", "tabler-key-filled" },
    { "quotelevel", "tabler-quote-filled" },
};

// What is done to the base icon of a composed symbol, in this order. The base is an SVG icon or, when its name has no
// '-' in it, another symbol.
enum {
    kMirror = 1, // mirrored left to right
    kTurnRight = 2, // turned by 90 degrees clockwise
    kTurnLeft = 4, // turned by 90 degrees anticlockwise
    kOpaque = 8, // the translucent parts of an Adwaita icon drawn solid
    kFill = 16, // the outline filled, with the details inside it cut out
    kRing = 32, // the icon inside a circle
    kDisc = 64, // the icon cut out of a filled circle
    kWide = 128, // the icon at its full size inside the circle of kDisc
    kDot = 256, // a dot on the top right corner
    kCentre = 512, // the second icon in the middle instead of the bottom right corner
    kCentreLow = 1024, // the same, a little lower
    kLens = 2048, // the second icon in the lens of the Adwaita search glass
    kCut = 4096, // the second icon cut out of the base
    kSlash = 8192, // struck through from the top left to the bottom right
};

static const struct {
    const char *symbol;
    const char *base;
    int flags;
    const char *badge; // a second icon, or NULL
} composedSymbols[] = {
    { "airplane.circle", "airplane-mode-symbolic", kRing, NULL },
    { "airplane.circle.fill", "airplane-mode-symbolic", kDisc, NULL },
    { "antenna.radiowaves.left.and.right.slash", "network-wireless-signal-excellent-symbolic", kSlash, NULL },
    { "app.background.dotted", "square.dashed", kCentre, "tabler-square-rounded" },
    { "app.badge", "tabler-square-rounded", kDot, NULL },
    { "app.badge.checkmark", "tabler-square-rounded", 0, "object-select-symbolic" },
    { "app.badge.checkmark.fill", "tabler-square-rounded-filled", 0, "object-select-symbolic" },
    { "app.badge.fill", "tabler-square-rounded-filled", kDot, NULL },
    { "arrow.2.circlepath", "tabler-refresh", kMirror, NULL },
    { "arrow.2.circlepath.circle", "tabler-refresh", kMirror | kRing, NULL },
    { "arrow.2.circlepath.circle.fill", "tabler-refresh", kMirror | kDisc, NULL },
    { "arrow.backward.circle", "tabler-arrow-left", kRing, NULL },
    { "arrow.backward.circle.fill", "tabler-arrow-left", kDisc, NULL },
    { "arrow.clockwise.circle", "view-refresh-symbolic", kRing, NULL },
    { "arrow.clockwise.circle.fill", "view-refresh-symbolic", kDisc, NULL },
    { "arrow.clockwise.icloud", "weather-overcast-symbolic", 0, "view-refresh-symbolic" },
    { "arrow.counterclockwise.circle", "edit-undo-symbolic", kRing, NULL },
    { "arrow.counterclockwise.circle.fill", "edit-undo-symbolic", kDisc, NULL },
    { "arrow.down.circle.fill", "tabler-arrow-down", kDisc, NULL },
    { "arrow.down.right.and.arrow.up.left", "view-restore-symbolic", kMirror, NULL },
    { "arrow.forward.circle", "tabler-arrow-right", kRing, NULL },
    { "arrow.forward.circle.fill", "tabler-arrow-right", kDisc, NULL },
    { "arrow.left.circle", "tabler-arrow-left", kRing, NULL },
    { "arrow.left.circle.fill", "tabler-arrow-left", kDisc, NULL },
    { "arrow.right.circle", "tabler-arrow-right", kRing, NULL },
    { "arrow.right.circle.fill", "tabler-arrow-right", kDisc, NULL },
    { "arrow.triangle.2.circlepath", "tabler-refresh", kMirror, NULL },
    { "arrow.triangle.2.circlepath.camera", "camera-photo-symbolic", 0, "arrow.2.circlepath" },
    { "arrow.triangle.2.circlepath.camera.fill", "camera-photo-symbolic", kFill, "arrow.2.circlepath" },
    { "arrow.triangle.2.circlepath.circle", "tabler-refresh", kMirror | kRing, NULL },
    { "arrow.triangle.2.circlepath.circle.fill", "tabler-refresh", kMirror | kDisc, NULL },
    { "arrow.triangle.2.circlepath.icloud", "weather-overcast-symbolic", 0, "arrow.2.circlepath" },
    { "arrow.triangle.turn.up.right.circle", "tabler-arrow-forward-up", kRing, NULL },
    { "arrow.triangle.turn.up.right.circle.fill", "tabler-arrow-forward-up", kDisc, NULL },
    { "arrow.trianglehead.2.clockwise", "tabler-refresh", kMirror, NULL },
    { "arrow.trianglehead.2.clockwise.circle", "tabler-refresh", kMirror | kRing, NULL },
    { "arrow.trianglehead.2.clockwise.circle.fill", "tabler-refresh", kMirror | kDisc, NULL },
    { "arrow.trianglehead.2.clockwise.rotate.90", "tabler-refresh", kMirror, NULL },
    { "arrow.trianglehead.2.clockwise.rotate.90.circle", "tabler-refresh", kMirror | kRing, NULL },
    { "arrow.trianglehead.2.clockwise.rotate.90.circle.fill", "tabler-refresh", kMirror | kDisc, NULL },
    { "arrow.up.arrow.down.circle", "tabler-arrows-down-up", kRing, NULL },
    { "arrow.up.arrow.down.circle.fill", "tabler-arrows-down-up", kDisc, NULL },
    { "arrow.up.backward.and.arrow.down.forward", "view-fullscreen-symbolic", kMirror, NULL },
    { "arrow.up.backward.circle", "tabler-arrow-up-left", kRing, NULL },
    { "arrow.up.backward.circle.fill", "tabler-arrow-up-left", kDisc, NULL },
    { "arrow.up.forward.square.fill", "tabler-square-filled", kCentre | kCut, "tabler-arrow-up-right" },
    { "arrow.up.left.circle", "tabler-arrow-up-left", kRing, NULL },
    { "arrow.up.left.and.arrow.down.right", "view-fullscreen-symbolic", kMirror, NULL },
    { "arrow.uturn.down", "edit-undo-symbolic", kTurnLeft, NULL },
    { "arrowshape.down.circle", "tabler-arrow-big-down", kRing, NULL },
    { "arrowshape.down.circle.fill", "tabler-arrow-big-down-filled", kDisc, NULL },
    { "arrowshape.up.circle", "tabler-arrow-big-up", kRing, NULL },
    { "arrowshape.up.circle.fill", "tabler-arrow-big-up-filled", kDisc, NULL },
    { "at.circle", "tabler-at", kRing, NULL },
    { "at.circle.fill", "tabler-at", kDisc, NULL },
    { "backward.circle", "media-seek-backward-symbolic", kRing, NULL },
    { "backward.circle.fill", "media-seek-backward-symbolic", kDisc, NULL },
    { "bag.circle", "tabler-shopping-bag", kRing, NULL },
    { "bag.circle.fill", "tabler-shopping-bag", kDisc, NULL },
    { "battery.100", "battery-level-100-symbolic", kTurnRight, NULL },
    { "battery.100.bolt", "battery-level-100-symbolic", kTurnRight | kCentre | kCut, "tabler-bolt-filled" },
    { "battery.100percent", "battery-level-100-symbolic", kTurnRight, NULL },
    { "battery.100percent.bolt", "battery-level-100-symbolic", kTurnRight | kCentre | kCut, "tabler-bolt-filled" },
    { "battery.25", "battery-level-30-symbolic", kTurnRight, NULL },
    { "battery.25percent", "battery-level-30-symbolic", kTurnRight, NULL },
    { "battery.50", "battery-level-50-symbolic", kTurnRight, NULL },
    { "battery.50percent", "battery-level-50-symbolic", kTurnRight, NULL },
    { "battery.75", "battery-level-80-symbolic", kTurnRight, NULL },
    { "battery.75percent", "battery-level-80-symbolic", kTurnRight, NULL },
    { "bell.circle", "preferences-system-notifications-symbolic", kRing, NULL },
    { "bell.circle.fill", "preferences-system-notifications-symbolic", kDisc, NULL },
    { "bell.slash.fill", "preferences-system-notifications-symbolic", kFill | kSlash, NULL },
    { "bolt.badge.a", "tabler-bolt", 0, "tabler-circle-letter-a" },
    { "bolt.badge.a.fill", "tabler-bolt-filled", 0, "tabler-circle-letter-a-filled" },
    { "bolt.circle", "tabler-bolt", kRing, NULL },
    { "bolt.circle.fill", "tabler-bolt-filled", kDisc, NULL },
    { "bolt.slash.fill", "tabler-bolt-filled", kSlash, NULL },
    { "book.closed.fill", "user-bookmarks-symbolic", kFill, NULL },
    { "bookmark.circle", "user-bookmarks-symbolic", kRing, NULL },
    { "bookmark.circle.fill", "user-bookmarks-symbolic", kDisc, NULL },
    { "bookmark.fill", "user-bookmarks-symbolic", kFill, NULL },
    { "bookmark.slash", "user-bookmarks-symbolic", kSlash, NULL },
    { "bookmark.slash.fill", "user-bookmarks-symbolic", kFill | kSlash, NULL },
    { "briefcase.circle", "tabler-briefcase", kRing, NULL },
    { "briefcase.circle.fill", "tabler-briefcase-filled", kDisc, NULL },
    { "bubble.left.and.text.bubble.right.fill", "tabler-messages", kFill, NULL },
    { "bubble.right", "tabler-message-circle", kMirror, NULL },
    { "bubble.right.fill", "tabler-message-circle-filled", kMirror, NULL },
    { "calendar.badge.checkmark", "x-office-calendar-symbolic", 0, "object-select-symbolic" },
    { "calendar.badge.clock", "x-office-calendar-symbolic", 0, "preferences-system-time-symbolic" },
    { "calendar.badge.exclamationmark", "x-office-calendar-symbolic", 0, "tabler-alert-circle-filled" },
    { "calendar.badge.minus", "x-office-calendar-symbolic", 0, "list-remove-symbolic" },
    { "calendar.badge.plus", "x-office-calendar-symbolic", 0, "list-add-symbolic" },
    { "calendar.circle", "x-office-calendar-symbolic", kRing, NULL },
    { "calendar.circle.fill", "x-office-calendar-symbolic", kDisc, NULL },
    { "camera.fill", "camera-photo-symbolic", kFill, NULL },
    { "character.bubble", "tabler-message-circle", kCentre, "tabler-typography" },
    { "character.bubble.fill", "tabler-message-circle-filled", kCentre | kCut, "tabler-typography" },
    { "character.cursor.ibeam", "tabler-typography", 0, "tabler-cursor-text" },
    { "checkmark.bubble", "tabler-message-circle", kCentre, "object-select-symbolic" },
    { "checkmark.bubble.fill", "tabler-message-circle-filled", kCentre | kCut, "object-select-symbolic" },
    { "checkmark.circle", "object-select-symbolic", kRing, NULL },
    { "checkmark.circle.badge.questionmark", "checkmark.circle", 0, "tabler-question-mark" },
    { "checkmark.circle.badge.xmark", "checkmark.circle", 0, "window-close-symbolic" },
    { "checkmark.circle.fill", "object-select-symbolic", kDisc, NULL },
    { "checkmark.message", "tabler-message-circle", kCentre, "object-select-symbolic" },
    { "checkmark.message.fill", "tabler-message-circle-filled", kCentre | kCut, "object-select-symbolic" },
    { "chevron.backward.circle", "go-previous-symbolic", kRing, NULL },
    { "chevron.backward.circle.fill", "go-previous-symbolic", kDisc, NULL },
    { "chevron.down.circle", "go-down-symbolic", kRing, NULL },
    { "chevron.down.circle.fill", "go-down-symbolic", kDisc, NULL },
    { "chevron.forward.circle", "go-next-symbolic", kRing, NULL },
    { "chevron.forward.circle.fill", "go-next-symbolic", kDisc, NULL },
    { "chevron.left.circle", "go-previous-symbolic", kRing, NULL },
    { "chevron.left.circle.fill", "go-previous-symbolic", kDisc, NULL },
    { "chevron.right.circle", "go-next-symbolic", kRing, NULL },
    { "chevron.right.circle.fill", "go-next-symbolic", kDisc, NULL },
    { "chevron.up.circle", "go-up-symbolic", kRing, NULL },
    { "chevron.up.circle.fill", "go-up-symbolic", kDisc, NULL },
    { "clock.badge.checkmark", "preferences-system-time-symbolic", 0, "object-select-symbolic" },
    { "cross.circle", "tabler-cross", kRing, NULL },
    { "cross.circle.fill", "tabler-cross-filled", kDisc, NULL },
    { "doc.badge.ellipsis", "text-x-generic-symbolic", 0, "view-more-horizontal-symbolic" },
    { "dollarsign.arrow.circlepath", "view-refresh-symbolic", kCentre, "tabler-currency-dollar" },
    { "dollarsign.circle", "tabler-currency-dollar", kRing, NULL },
    { "dollarsign.circle.fill", "tabler-currency-dollar", kDisc, NULL },
    { "dot.radiowaves.right", "network-wireless-signal-excellent-symbolic", kTurnRight, NULL },
    { "ellipsis.bubble", "tabler-message-circle", kCentre, "view-more-horizontal-symbolic" },
    { "ellipsis.bubble.fill", "tabler-message-circle-filled", kCentre | kCut, "view-more-horizontal-symbolic" },
    { "ellipsis.circle", "view-more-horizontal-symbolic", kRing, NULL },
    { "ellipsis.circle.fill", "view-more-horizontal-symbolic", kDisc, NULL },
    { "ellipsis.message", "tabler-message-circle", kCentre, "view-more-horizontal-symbolic" },
    { "ellipsis.message.fill", "tabler-message-circle-filled", kCentre | kCut, "view-more-horizontal-symbolic" },
    { "envelope.circle", "mail-unread-symbolic", kRing, NULL },
    { "envelope.circle.fill", "mail-unread-symbolic", kDisc, NULL },
    { "exclamationmark.bubble", "tabler-message-circle", kCentre, "tabler-exclamation-mark" },
    { "exclamationmark.bubble.fill", "tabler-message-circle-filled", kCentre | kCut, "tabler-exclamation-mark" },
    { "exclamationmark.message", "tabler-message-circle", kCentre, "tabler-exclamation-mark" },
    { "exclamationmark.message.fill", "tabler-message-circle-filled", kCentre | kCut, "tabler-exclamation-mark" },
    { "exclamationmark.shield.fill", "tabler-shield-filled", kCentre | kCut, "tabler-exclamation-mark" },
    { "eye.circle", "view-reveal-symbolic", kRing, NULL },
    { "eye.circle.fill", "view-reveal-symbolic", kDisc, NULL },
    { "figure.child.and.lock", "preferences-system-parental-controls-symbolic", 0, "system-lock-screen-symbolic" },
    { "fork.knife.circle", "emoji-food-symbolic", kRing, NULL },
    { "fork.knife.circle.fill", "emoji-food-symbolic", kDisc, NULL },
    { "forward.circle", "media-seek-forward-symbolic", kRing, NULL },
    { "forward.circle.fill", "media-seek-forward-symbolic", kDisc, NULL },
    { "gear.badge", "emblem-system-symbolic", kDot, NULL },
    { "globe.americas.fill", "tabler-world", kDisc | kWide, NULL },
    { "globe.europe.africa.fill", "tabler-world", kDisc | kWide, NULL },
    { "hand.point.up.left.fill", "tabler-hand-finger", kFill, NULL },
    { "hand.raised.circle", "tabler-hand-stop", kRing, NULL },
    { "hand.raised.circle.fill", "tabler-hand-stop", kDisc, NULL },
    { "hand.raised.fill", "tabler-hand-stop", kFill, NULL },
    { "hand.raised.slash.fill", "tabler-hand-stop", kFill | kSlash, NULL },
    { "hand.wave.fill", "tabler-hand-move", kFill, NULL },
    { "heart.circle", "tabler-heart", kRing, NULL },
    { "heart.circle.fill", "emote-love-symbolic", kDisc, NULL },
    { "heart.slash.fill", "heart.fill", kSlash, NULL },
    { "heart.text.square", "tabler-square", kCentre, "tabler-heart" },
    { "icloud.and.arrow.down.fill", "tabler-cloud-filled", kCentre | kCut, "tabler-arrow-down" },
    { "icloud.and.arrow.up.fill", "tabler-cloud-filled", kCentre | kCut, "tabler-arrow-up" },
    { "icloud.slash", "weather-overcast-symbolic", kSlash, NULL },
    { "icloud.slash.fill", "tabler-cloud-filled", kSlash, NULL },
    { "info.circle.fill", "help-about-symbolic", kFill, NULL },
    { "inset.filled.rectangle.and.person.filled", "inset.filled.rectangle", 0, "avatar-default-symbolic" },
    { "inset.filled.rectangle.and.person.filled.slash", "inset.filled.rectangle", kSlash, "avatar-default-symbolic" },
    { "ipad.and.arrow.forward", "computer-apple-ipad-symbolic", 0, "tabler-arrow-right" },
    { "iphone.and.arrow.forward", "phone-apple-iphone-symbolic", 0, "tabler-arrow-right" },
    { "iphone.and.arrow.forward.inward", "phone-apple-iphone-symbolic", 0, "tabler-arrow-left" },
    { "iphone.and.arrow.forward.outward", "phone-apple-iphone-symbolic", 0, "tabler-arrow-right" },
    { "iphone.gen1.and.arrow.left", "phone-apple-iphone-symbolic", 0, "tabler-arrow-left" },
    { "key.circle", "tabler-key", kRing, NULL },
    { "key.circle.fill", "tabler-key", kDisc, NULL },
    { "line.3.horizontal.decrease.circle.fill", "tabler-filter", kDisc, NULL },
    { "link.circle", "insert-link-symbolic", kRing, NULL },
    { "link.circle.fill", "insert-link-symbolic", kDisc, NULL },
    { "location.circle", "tabler-location", kRing, NULL },
    { "location.circle.fill", "tabler-location-filled", kDisc, NULL },
    { "location.north.circle", "tabler-navigation", kRing, NULL },
    { "location.north.circle.fill", "tabler-navigation-filled", kDisc, NULL },
    { "location.viewfinder", "tabler-maximize", kCentre, "tabler-location" },
    { "megaphone.fill", "tabler-speakerphone", kFill, NULL },
    { "message.badge", "tabler-message-circle", kDot, NULL },
    { "message.badge.fill", "tabler-message-circle-filled", kDot, NULL },
    { "message.badge.filled.fill", "tabler-message-circle-filled", kDot, NULL },
    { "message.circle", "tabler-message-circle", kRing, NULL },
    { "message.circle.fill", "tabler-message-circle-filled", kDisc, NULL },
    { "mic.circle", "audio-input-microphone-symbolic", kRing, NULL },
    { "mic.circle.fill", "audio-input-microphone-symbolic", kDisc, NULL },
    { "microphone.circle", "audio-input-microphone-symbolic", kRing, NULL },
    { "microphone.circle.fill", "audio-input-microphone-symbolic", kDisc, NULL },
    { "minus.circle", "list-remove-symbolic", kRing, NULL },
    { "minus.circle.fill", "list-remove-symbolic", kDisc, NULL },
    { "music.note.circle", "music.note", kRing, NULL },
    { "music.note.circle.fill", "music.note", kDisc, NULL },
    { "pause.circle.fill", "media-playback-pause-symbolic", kDisc, NULL },
    { "person.2.badge.plus", "system-users-symbolic", 0, "list-add-symbolic" },
    { "person.2.badge.plus.fill", "system-users-symbolic", 0, "list-add-symbolic" },
    { "person.2.crop.square.stack", "tabler-square-rounded", kCentre, "system-users-symbolic" },
    { "person.and.background.dotted", "tabler-circle-dashed", kCentre, "avatar-default-symbolic" },
    { "person.badge.clock", "avatar-default-symbolic", 0, "preferences-system-time-symbolic" },
    { "person.badge.key", "avatar-default-symbolic", 0, "dialog-password-symbolic" },
    { "person.badge.minus", "avatar-default-symbolic", 0, "list-remove-symbolic" },
    { "person.badge.shield.checkmark", "avatar-default-symbolic", 0, "tabler-shield-check-filled" },
    { "person.circle", "avatar-default-symbolic", kRing, NULL },
    { "person.circle.fill", "avatar-default-symbolic", kDisc, NULL },
    { "person.crop.circle.badge.checkmark", "avatar-default-symbolic", kRing, "object-select-symbolic" },
    { "person.crop.circle.badge.clock", "avatar-default-symbolic", kRing, "preferences-system-time-symbolic" },
    { "person.crop.circle.badge.exclamationmark", "avatar-default-symbolic", kRing, "tabler-alert-circle-filled" },
    { "person.crop.circle.badge.minus", "avatar-default-symbolic", kRing, "list-remove-symbolic" },
    { "person.crop.circle.badge.plus", "avatar-default-symbolic", kRing, "list-add-symbolic" },
    { "person.crop.circle.badge.xmark", "avatar-default-symbolic", kRing, "window-close-symbolic" },
    { "person.crop.rectangle", "tabler-rectangle", kCentre, "avatar-default-symbolic" },
    { "person.crop.rectangle.fill", "tabler-rectangle-filled", kCentre | kCut, "avatar-default-symbolic" },
    { "person.crop.rectangle.stack", "rectangle.stack", kCentreLow, "avatar-default-symbolic" },
    { "person.fill.badge.minus", "avatar-default-symbolic", 0, "list-remove-symbolic" },
    { "person.fill.checkmark", "avatar-default-symbolic", 0, "object-select-symbolic" },
    { "person.fill.questionmark", "avatar-default-symbolic", 0, "tabler-question-mark" },
    { "person.fill.viewfinder", "tabler-maximize", kCentre, "avatar-default-symbolic" },
    { "person.fill.xmark", "avatar-default-symbolic", 0, "window-close-symbolic" },
    { "person.slash", "avatar-default-symbolic", kSlash, NULL },
    { "person.slash.fill", "avatar-default-symbolic", kSlash, NULL },
    { "phone.bubble", "tabler-message-circle", kCentre, "call-start-symbolic" },
    { "phone.bubble.fill", "tabler-message-circle-filled", kCentre | kCut, "call-start-symbolic" },
    { "phone.bubble.left", "tabler-message-circle", kCentre, "call-start-symbolic" },
    { "phone.bubble.left.fill", "tabler-message-circle-filled", kCentre | kCut, "call-start-symbolic" },
    { "phone.circle", "call-start-symbolic", kRing, NULL },
    { "phone.circle.fill", "call-start-symbolic", kDisc, NULL },
    { "phone.down.circle", "call-stop-symbolic", kRing, NULL },
    { "phone.down.circle.fill", "call-stop-symbolic", kDisc, NULL },
    { "photo.badge.plus", "image-x-generic-symbolic", 0, "list-add-symbolic" },
    { "photo.fill", "image-x-generic-symbolic", kFill, NULL },
    { "pin.slash.fill", "view-pin-symbolic", kSlash, NULL },
    { "play.circle", "media-playback-start-symbolic", kRing, NULL },
    { "play.circle.fill", "media-playback-start-symbolic", kDisc, NULL },
    { "play.square.stack", "rectangle.stack", kCentreLow, "media-playback-start-symbolic" },
    { "plus.circle", "list-add-symbolic", kRing, NULL },
    { "plus.circle.fill", "list-add-symbolic", kDisc, NULL },
    { "qrcode.viewfinder", "tabler-maximize", kCentre, "tabler-qrcode" },
    { "questionmark.bubble", "tabler-message-circle", kCentre, "tabler-question-mark" },
    { "questionmark.bubble.fill", "tabler-message-circle-filled", kCentre | kCut, "tabler-question-mark" },
    { "questionmark.message", "tabler-message-circle", kCentre, "tabler-question-mark" },
    { "questionmark.message.fill", "tabler-message-circle-filled", kCentre | kCut, "tabler-question-mark" },
    { "rectangle.and.text.magnifyingglass", "tabler-rectangle", kCentre, "tabler-list-search" },
    { "rectangle.inset.filled.and.person.filled", "inset.filled.rectangle", 0, "avatar-default-symbolic" },
    { "rectangle.on.rectangle.fill", "tabler-squares", kFill, NULL },
    { "rectangle.ratio.9.to.16", "tabler-crop-16-9", kTurnRight, NULL },
    { "rectangle.stack", "tabler-versions", kTurnRight, NULL },
    { "rectangle.stack.fill", "tabler-versions", kTurnRight | kFill, NULL },
    { "rectangle.stack.person.crop", "rectangle.stack", kCentreLow, "avatar-default-symbolic" },
    { "shield.slash.fill", "tabler-shield-filled", kSlash, NULL },
    { "sparkle.magnifyingglass", "system-search-symbolic", kLens, "tabler-sparkle-filled" },
    { "speaker.circle", "speaker", kRing, NULL },
    { "speaker.circle.fill", "tabler-volume-4-filled", kDisc, NULL },
    { "speaker.wave.2.circle", "audio-volume-medium-symbolic", kRing, NULL },
    { "speaker.wave.2.circle.fill", "audio-volume-medium-symbolic", kDisc, NULL },
    { "square.fill.on.square.fill", "tabler-squares", kFill, NULL },
    { "star", "non-starred-symbolic", kOpaque, NULL },
    { "star.circle", "star", kRing, NULL },
    { "star.circle.fill", "starred-symbolic", kDisc, NULL },
    { "star.slash", "star", kSlash, NULL },
    { "star.slash.fill", "starred-symbolic", kSlash, NULL },
    { "stopwatch.fill", "tabler-stopwatch", kDisc | kWide, NULL },
    { "theatermasks.fill", "tabler-masks-theater", kFill, NULL },
    { "timer.circle", "tabler-stopwatch", kRing, NULL },
    { "timer.circle.fill", "tabler-stopwatch", kDisc, NULL },
    { "trash.fill", "user-trash-symbolic", kFill, NULL },
    { "tray.and.arrow.up.fill", "send-to-symbolic", kFill, NULL },
    { "video", "camera-video-symbolic", kMirror, NULL },
    { "video.badge.plus", "camera-video-symbolic", kMirror, "list-add-symbolic" },
    { "video.circle", "camera-video-symbolic", kMirror | kRing, NULL },
    { "video.circle.fill", "camera-video-symbolic", kMirror | kDisc, NULL },
    { "video.fill", "camera-video-symbolic", kMirror | kFill, NULL },
    { "video.fill.badge.plus", "camera-video-symbolic", kMirror | kFill, "list-add-symbolic" },
    { "video.slash.fill", "camera-video-symbolic", kMirror | kFill | kSlash, NULL },
    { "waveform.badge.exclamationmark", "waveform", 0, "tabler-alert-circle-filled" },
    { "wifi.exclamationmark", "network-wireless-signal-excellent-symbolic", 0, "tabler-alert-circle-filled" },
    { "xmark.circle", "window-close-symbolic", kRing, NULL },
    { "arrow.up.circle.badge.clock", "arrow.up.circle", 0, "preferences-system-time-symbolic" },
    { "arrow.uturn.backward.circle", "edit-undo-symbolic", kRing, NULL },
    { "bolt.horizontal.circle.fill", "bolt.horizontal", kDisc, NULL },
    { "clock.badge.xmark", "preferences-system-time-symbolic", 0, "window-close-symbolic" },
    { "envelope.badge", "mail-unread-symbolic", kDot, NULL },
    { "mail.and.text.magnifyingglass.rtl", "mail-unread-symbolic", kMirror, "system-search-symbolic" },
    { "photo.badge.magnifyingglass", "image-x-generic-symbolic", 0, "system-search-symbolic" },
    { "text.page.badge.magnifyingglass", "text.page", 0, "system-search-symbolic" },
    { "xmark.seal.fill", "tabler-rosette-filled", kCentre | kCut, "window-close-symbolic" },
};

static int composedIndexForName(NSString *name) {
    const char *string = [name UTF8String];
    if (string == NULL)
        return -1;
    for (size_t i = 0; i < sizeof(composedSymbols) / sizeof(composedSymbols[0]); i++)
        if (strcmp(composedSymbols[i].symbol, string) == 0)
            return (int) i;
    return -1;
}

static const char *svgNameForSymbol(NSString *name) {
    const char *string = [name UTF8String];
    if (string == NULL)
        return NULL;
    for (size_t i = 0; i < sizeof(adwaitaSymbols) / sizeof(adwaitaSymbols[0]); i++)
        if (strcmp(adwaitaSymbols[i].symbol, string) == 0)
            return adwaitaSymbols[i].svg;
    for (size_t i = 0; i < sizeof(tablerSymbols) / sizeof(tablerSymbols[0]); i++)
        if (strcmp(tablerSymbols[i].symbol, string) == 0)
            return tablerSymbols[i].svg;
    return NULL;
}

static NSData *svgDataForName(const char *svgName) {
    static NSMutableDictionary *cache = nil;
    @synchronized([NSImage class]) {
        if (cache == nil)
            cache = [[NSMutableDictionary alloc] init];
        NSString *key = [NSString stringWithUTF8String: svgName];
        id cached = [cache objectForKey: key];
        if (cached != nil)
            return cached == (id) [NSNull null] ? nil : cached;
        NSBundle *bundle = [NSBundle bundleForClass: [NSImage class]];
        NSString *path = [bundle pathForResource: key ofType: @"svg" inDirectory: @"SystemSymbols"];
        NSData *data = path ? [NSData dataWithContentsOfFile: path] : nil;
        [cache setObject: data ? (id) data : (id) [NSNull null] forKey: key];
        return data;
    }
}

static NSBitmapImageRep *renderedRepForSymbol(const char *svgName, NSSize size) {
    static NSMutableDictionary *repCache = nil;
    @synchronized([NSImage class]) {
        if (repCache == nil)
            repCache = [[NSMutableDictionary alloc] init];
        NSString *key = [NSString stringWithFormat: @"%s:%.0fx%.0f", svgName, size.width, size.height];
        id cached = [repCache objectForKey: key];
        if (cached != nil)
            return cached == (id) [NSNull null] ? nil : cached;
        NSData *data = svgDataForName(svgName);
        NSBitmapImageRep *rep = data != nil ? NSRenderSVGData(data, size, 2.0) : nil;
        [repCache setObject: rep ? (id) rep : (id) [NSNull null] forKey: key];
        return rep;
    }
}

// How much of the pixel at distance d from the centre of a circle of radius r
// the circle covers.
static CGFloat coverage(CGFloat r, CGFloat d) {
    CGFloat c = r - d + 0.5;
    return c < 0 ? 0 : c > 1 ? 1 : c;
}

static NSBitmapImageRep *blankRep(NSInteger width, NSInteger height) {
    return [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                    pixelsWide: width
                                                    pixelsHigh: height
                                                 bitsPerSample: 8
                                               samplesPerPixel: 4
                                                      hasAlpha: YES
                                                      isPlanar: NO
                                                colorSpaceName: NSDeviceRGBColorSpace
                                                   bytesPerRow: width * 4
                                                  bitsPerPixel: 32] autorelease];
}

// The coverage (0 to 1, row 0 on top) of an SVG icon or symbol drawn into frame, a rectangle in pixels with the origin
// bottom left, of a width x height bitmap.
static BOOL renderCoverage(const char *name, NSRect frame, NSInteger width, NSInteger height, float *out) {
    NSBitmapImageRep *icon = nil;
    if (strchr(name, '-') != NULL) {
        icon = renderedRepForSymbol(name, NSMakeSize(frame.size.width / 2, frame.size.height / 2));
        if (icon == nil)
            return NO;
    }
    NSBitmapImageRep *rep = blankRep(width, height);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    if (icon != nil) {
        [icon drawInRect: frame];
    } else {
        [[NSColor blackColor] set];
        NSImageSymbolDrawGlyph([NSString stringWithUTF8String: name], frame);
    }
    [NSGraphicsContext restoreGraphicsState];
    unsigned char *data = [rep bitmapData];
    for (NSInteger y = 0; y < height; y++)
        for (NSInteger x = 0; x < width; x++)
            out[y * width + x] = data[y * [rep bytesPerRow] + x * 4 + 3] / 255.0f;
    return YES;
}

// Mirrors the coverage or turns it by 90 degrees about the middle.
static void transformCoverage(float *a, NSInteger width, NSInteger height, int flags) {
    float *source = malloc(width * height * sizeof(float));
    memcpy(source, a, width * height * sizeof(float));
    CGFloat cx = (width - 1) / 2.0, cy = (height - 1) / 2.0;
    for (NSInteger y = 0; y < height; y++) {
        for (NSInteger x = 0; x < width; x++) {
            NSInteger sx = x, sy = y;
            if (flags & kMirror) {
                sx = width - 1 - x;
            } else {
                CGFloat turn = (flags & kTurnRight) ? 1 : -1;
                sx = lround(cx + turn * (y - cy));
                sy = lround(cy - turn * (x - cx));
            }
            BOOL inside = sx >= 0 && sx < width && sy >= 0 && sy < height;
            a[y * width + x] = inside ? source[sy * width + sx] : 0;
        }
    }
    free(source);
}

// Marks in region every pixel connected to start that has the same inkness, and reports whether one of them lies on the
// border or beside a pixel marked in beside.
static BOOL floodRegion(const unsigned char *ink, NSInteger width, NSInteger height, NSInteger start, int *region,
                        int mark, const unsigned char *beside, NSInteger *stack) {
    BOOL touches = NO;
    NSInteger top = 0;
    region[start] = mark;
    stack[top++] = start;
    while (top > 0) {
        NSInteger p = stack[--top], x = p % width, y = p / width;
        if (x == 0 || y == 0 || x == width - 1 || y == height - 1)
            touches = YES;
        for (int dy = -1; dy <= 1; dy++) {
            for (int dx = -1; dx <= 1; dx++) {
                // Ink is joined diagonally, the space between it is not.
                if (!ink[start] && dx != 0 && dy != 0)
                    continue;
                NSInteger nx = x + dx, ny = y + dy, n = ny * width + nx;
                if (nx < 0 || ny < 0 || nx >= width || ny >= height)
                    continue;
                if (beside != NULL && beside[n])
                    touches = YES;
                if (ink[n] == ink[start] && region[n] == 0) {
                    region[n] = mark;
                    stack[top++] = n;
                }
            }
        }
    }
    return touches;
}

// Fills what the outline of an icon encloses. Ink that does not reach the space round the icon (a lens, a picture in a
// frame) is cut out of the filled shape.
static void fillOutline(float *a, NSInteger width, NSInteger height) {
    NSInteger count = width * height;
    unsigned char *ink = calloc(count, 1), *outside = calloc(count, 1), *inner = calloc(count, 1);
    int *region = calloc(count, sizeof(int));
    NSInteger *stack = malloc(count * sizeof(NSInteger));
    for (NSInteger p = 0; p < count; p++)
        ink[p] = a[p] >= 0.5f;
    for (NSInteger p = 0; p < count; p++) {
        NSInteger x = p % width, y = p / width;
        if (!ink[p] && region[p] == 0 && (x == 0 || y == 0 || x == width - 1 || y == height - 1))
            floodRegion(ink, width, height, p, region, 1, NULL, stack);
    }
    for (NSInteger p = 0; p < count; p++)
        outside[p] = !ink[p] && region[p] == 1;
    int mark = 1;
    for (NSInteger p = 0; p < count; p++) {
        if (!ink[p] || region[p] != 0)
            continue;
        if (!floodRegion(ink, width, height, p, region, ++mark, outside, stack))
            for (NSInteger q = 0; q < count; q++)
                if (region[q] == mark)
                    inner[q] = 1;
    }
    for (NSInteger p = 0; p < count; p++) {
        if (outside[p] || (ink[p] && !inner[p])) {
            if (ink[p])
                a[p] = 1;
            continue;
        }
        BOOL nearInner = NO;
        for (int dy = -1; dy <= 1; dy++) {
            for (int dx = -1; dx <= 1; dx++) {
                NSInteger nx = p % width + dx, ny = p / width + dy;
                if (nx >= 0 && ny >= 0 && nx < width && ny < height && inner[ny * width + nx])
                    nearInner = YES;
            }
        }
        region[p] = nearInner ? -1 : 0;
    }
    // A second pass, so that the coverage read above stays unchanged while the regions are told apart.
    for (NSInteger p = 0; p < count; p++)
        if (!outside[p] && !(ink[p] && !inner[p]))
            a[p] = region[p] == -1 ? 1 - a[p] : 1;
    free(ink);
    free(outside);
    free(inner);
    free(region);
    free(stack);
}

// A bitmap of twice size with the composed symbol. The shapes are combined pixel
// by pixel, so that cutting one out of another does not depend on what is
// already in the destination the symbol is drawn into.
static NSBitmapImageRep *composedRepForSymbol(int index, NSSize size) {
    static NSMutableDictionary *repCache = nil;
    @synchronized([NSImage class]) {
        if (repCache == nil)
            repCache = [[NSMutableDictionary alloc] init];
        NSString *key = [NSString stringWithFormat: @"%d:%.0fx%.0f", index, size.width, size.height];
        NSBitmapImageRep *rep = [repCache objectForKey: key];
        if (rep != nil)
            return rep;

        int flags = composedSymbols[index].flags;
        const char *badge = composedSymbols[index].badge;
        NSInteger width = (NSInteger) ceil(size.width * 2), height = (NSInteger) ceil(size.height * 2);
        if (width <= 0 || height <= 0)
            return nil;
        CGFloat factor = (flags & (kRing | kDisc)) && !(flags & kWide) ? 0.6 : 1.0;
        float *a = calloc(width * height, sizeof(float)), *second = calloc(width * height, sizeof(float));
        NSRect frame = NSMakeRect(width * (1 - factor) / 2, height * (1 - factor) / 2, width * factor, height * factor);
        if (!renderCoverage(composedSymbols[index].base, frame, width, height, a)) {
            free(a);
            free(second);
            return nil;
        }
        if (flags & kMirror)
            transformCoverage(a, width, height, kMirror);
        if (flags & (kTurnRight | kTurnLeft))
            transformCoverage(a, width, height, flags & (kTurnRight | kTurnLeft));
        if (flags & kOpaque)
            for (NSInteger p = 0; p < width * height; p++)
                a[p] = MIN(1.0f, a[p] / 0.349f); // the opacity Adwaita uses for them
        if (flags & kFill)
            fillOutline(a, width, height);

        CGFloat side = MIN(width, height);
        CGFloat radius = side * 0.47, ring = MAX(2.0, side / 12);
        CGFloat dot = side * 0.19, gap = side * 0.08;
        // Where the second icon goes, y down.
        CGFloat badgeSide = side * 0.52, badgeX = width - side * 0.27, badgeY = height - side * 0.27;
        if (flags & (kCentre | kCentreLow)) {
            badgeSide = side * 0.44;
            badgeX = width / 2.0;
            badgeY = height * ((flags & kCentreLow) ? 0.62 : 0.5);
        } else if (flags & kLens) {
            badgeSide = side * 0.36;
            badgeX = width * 0.44;
            badgeY = height * 0.44;
        }
        BOOL corner = !(flags & (kCentre | kCentreLow | kLens));
        if (badge != NULL) {
            NSRect place = NSMakeRect(badgeX - badgeSide / 2, height - badgeY - badgeSide / 2, badgeSide, badgeSide);
            renderCoverage(badge, place, width, height, second);
        }
        for (NSInteger y = 0; y < height; y++) {
            for (NSInteger x = 0; x < width; x++) {
                CGFloat alpha = a[y * width + x];
                CGFloat dx = x + 0.5 - width / 2.0, dy = y + 0.5 - height / 2.0;
                CGFloat d = sqrt(dx * dx + dy * dy);
                if (flags & kRing) {
                    CGFloat circle = coverage(radius, d) - coverage(radius - ring, d);
                    alpha = MAX(alpha, circle);
                } else if (flags & kDisc) {
                    alpha = coverage(radius, d) * (1 - alpha);
                }
                if (flags & kDot) {
                    CGFloat bx = x + 0.5 - (width - dot), by = y + 0.5 - dot;
                    CGFloat away = sqrt(bx * bx + by * by);
                    alpha = alpha * (1 - coverage(dot + gap, away));
                    alpha = MAX(alpha, coverage(dot, away));
                }
                if (badge != NULL) {
                    CGFloat mark = second[y * width + x];
                    if (flags & kCut) {
                        alpha *= 1 - mark;
                    } else {
                        if (corner)
                            alpha *= 1 - coverage(side * 0.3, hypot(x + 0.5 - badgeX, y + 0.5 - badgeY));
                        alpha = MAX(alpha, mark);
                    }
                }
                if (flags & kSlash) {
                    // The distance from the diagonal of the middle four fifths.
                    CGFloat along = MAX(-0.4 * side, MIN(0.4 * side, (dx + dy) / 2));
                    CGFloat away = hypot(dx - along, dy - along);
                    alpha *= 1 - coverage(side / 8, away);
                    alpha = MAX(alpha, coverage(side / 24, away));
                }
                a[y * width + x] = alpha;
            }
        }

        rep = blankRep(width, height);
        unsigned char *data = [rep bitmapData];
        for (NSInteger y = 0; y < height; y++) {
            for (NSInteger x = 0; x < width; x++) {
                unsigned char *pixel = data + y * [rep bytesPerRow] + x * 4;
                pixel[0] = pixel[1] = pixel[2] = 0;
                pixel[3] = (unsigned char) (a[y * width + x] * 255 + 0.5);
            }
        }
        free(a);
        free(second);
        [rep setSize: size];
        [repCache setObject: rep forKey: key];
        return rep;
    }
}

BOOL NSImageSymbolHasGlyph(NSString *name) {
    return drawerForName(name) != NULL || svgNameForSymbol(name) != NULL || composedIndexForName(name) >= 0;
}

// Draws the symbol in black into rect; the image is a template, so drawing
// tints it.
void NSImageSymbolDrawGlyph(NSString *name, NSRect rect) {
    GlyphDrawer draw = drawerForName(name);
    if (draw != NULL) {
        CGFloat line = MAX(1.0, floor(NSWidth(rect) / 12.0));
        NSRect box = NSInsetRect(rect, line * 1.5, line * 1.5);
        [[NSColor blackColor] set];
        draw(box, line);
        return;
    }
    const char *svgName = svgNameForSymbol(name);
    if (svgName != NULL) {
        NSBitmapImageRep *rep = renderedRepForSymbol(svgName, rect.size);
        if (rep != nil) {
            [rep drawInRect: rect];
            return;
        }
    }
    int composed = composedIndexForName(name);
    if (composed >= 0) {
        NSBitmapImageRep *rep = composedRepForSymbol(composed, rect.size);
        if (rep != nil) {
            [rep drawInRect: rect];
            return;
        }
    }
    CGFloat line = MAX(1.0, floor(NSWidth(rect) / 12.0));
    NSRect box = NSInsetRect(rect, line * 1.5, line * 1.5);
    [[NSColor blackColor] set];
    drawPlaceholder(box, line);
}
