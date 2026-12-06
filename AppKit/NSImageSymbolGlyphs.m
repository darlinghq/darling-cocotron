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
#import <AppKit/NSImage.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSString.h>
#include <math.h>
#include <string.h>

typedef void (*GlyphDrawer)(NSRect box, CGFloat line);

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

static void drawSquareGrid(NSRect box, CGFloat line) {
    strokeBox(box, line);
    for (int i = 1; i < 3; i++) {
        strokeLine(box, line, i / 3.0, 0, i / 3.0, 1);
        strokeLine(box, line, 0, i / 3.0, 1, i / 3.0);
    }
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

static void drawPageBlank(NSRect box, CGFloat line) { drawPage(box, line, 0); }
static void drawPageText(NSRect box, CGFloat line) { drawPage(box, line, 3); }

static void drawClipboard(NSRect box, CGFloat line) {
    strokeBox(part(box, 0.12, 0, 0.88, 0.88), line);
    [[NSBezierPath bezierPathWithRoundedRect: part(box, 0.32, 0.8, 0.68, 1) xRadius: line yRadius: line] fill];
}

static void drawItalic(NSRect box, CGFloat line) {
    strokeLine(box, line, 0.4, 0.1, 0.6, 0.9);
    strokeLine(box, line, 0.25, 0.1, 0.5, 0.1);
    strokeLine(box, line, 0.5, 0.9, 0.75, 0.9);
}

static void drawUnderline(NSRect box, CGFloat line) {
    NSBezierPath *path = strokePath(line);
    [path moveToPoint: at(box, 0.25, 0.95)];
    [path lineToPoint: at(box, 0.25, 0.5)];
    [path lineToPoint: at(box, 0.35, 0.32)];
    [path lineToPoint: at(box, 0.65, 0.32)];
    [path lineToPoint: at(box, 0.75, 0.5)];
    [path lineToPoint: at(box, 0.75, 0.95)];
    [path moveToPoint: at(box, 0.1, 0.08)];
    [path lineToPoint: at(box, 0.9, 0.08)];
    [path stroke];
}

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

static void drawAlignLeft(NSRect box, CGFloat line) {
    static const CGFloat ends[] = { 1.0, 0.62, 1.0, 0.62 };
    for (int i = 0; i < 4; i++)
        strokeLine(box, line, 0, 0.86 - 0.24 * i, ends[i], 0.86 - 0.24 * i);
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
static void arrowHead(NSRect box, CGFloat line, CGFloat x, CGFloat y, int dx, int dy, CGFloat back) {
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

static void drawFolderPlus(NSRect box, CGFloat line) {
    drawFolder(box, line);
    strokeLine(box, line, 0.5, 0.22, 0.5, 0.52);
    strokeLine(box, line, 0.35, 0.37, 0.65, 0.37);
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

static void drawClock(NSRect box, CGFloat line) {
    CGFloat side = MIN(NSWidth(box), NSHeight(box));
    NSBezierPath *ring = strokePath(line);
    [ring appendBezierPathWithOvalInRect: NSMakeRect(NSMidX(box) - side / 2, NSMidY(box) - side / 2, side, side)];
    [ring stroke];
    NSBezierPath *hands = strokePath(line);
    [hands moveToPoint: at(box, 0.5, 0.8)];
    [hands lineToPoint: at(box, 0.5, 0.5)];
    [hands lineToPoint: at(box, 0.72, 0.4)];
    [hands stroke];
}

// A padlock whose shackle is raised on the right.
static void drawLockOpen(NSRect box, CGFloat line) {
    strokeBox(part(box, 0.15, 0, 0.85, 0.55), line);
    NSBezierPath *shackle = strokePath(line);
    [shackle moveToPoint: at(box, 0.3, 0.55)];
    [shackle lineToPoint: at(box, 0.3, 0.75)];
    [shackle appendBezierPathWithArcWithCenter: at(box, 0.5, 0.75) radius: 0.2 * NSWidth(box)
                                    startAngle: 180 endAngle: 20 clockwise: YES];
    [shackle stroke];
}

// Two rings around a filled dot.
static void drawTarget(NSRect box, CGFloat line) {
    CGFloat side = MIN(NSWidth(box), NSHeight(box));
    NSRect circle = NSMakeRect(NSMidX(box) - side / 2, NSMidY(box) - side / 2, side, side);
    NSBezierPath *rings = strokePath(line);
    [rings appendBezierPathWithOvalInRect: circle];
    [rings appendBezierPathWithOvalInRect: NSInsetRect(circle, side * 0.22, side * 0.22)];
    [rings stroke];
    [[NSBezierPath bezierPathWithOvalInRect: NSInsetRect(circle, side * 0.4, side * 0.4)] fill];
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

static void drawCheckSquare(NSRect box, CGFloat line) { drawBadge(box, line, 0, 0); }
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

// A shipping box: a cube seen from a corner.
static void drawShippingBox(NSRect box, CGFloat line) {
    static const CGFloat hexagon[6][2] = {{0.5, 0.95}, {0.93, 0.73}, {0.93, 0.27}, {0.5, 0.05}, {0.07, 0.27}, {0.07, 0.73}};
    static const CGFloat top[3][2] = {{0.07, 0.73}, {0.5, 0.5}, {0.93, 0.73}};
    NSBezierPath *path = polyline(box, line, hexagon, 6, YES);
    [path appendBezierPath: polyline(box, line, top, 3, NO)];
    [path moveToPoint: at(box, 0.5, 0.5)];
    [path lineToPoint: at(box, 0.5, 0.05)];
    [path stroke];
}

// A lightning bolt, filled.
static void drawBolt(NSRect box, CGFloat line) {
    static const CGFloat bolt[6][2] = {{0.58, 0.97}, {0.18, 0.48}, {0.46, 0.48}, {0.38, 0.03}, {0.82, 0.57}, {0.54, 0.57}};
    [polyline(box, line, bolt, 6, YES) fill];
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

// A camera viewfinder: four corner brackets round a ring.
static void drawViewfinder(NSRect box, CGFloat line) {
    for (int right = 0; right < 2; right++) {
        for (int top = 0; top < 2; top++) {
            CGFloat dx = right ? -0.28 : 0.28, dy = top ? -0.28 : 0.28;
            const CGFloat corner[3][2] = {{right, top + dy}, {right, top}, {right + dx, top}};
            [polyline(box, line, corner, 3, NO) stroke];
        }
    }
    NSBezierPath *ring = strokePath(line);
    [ring appendBezierPathWithOvalInRect: part(box, 0.33, 0.33, 0.67, 0.67)];
    [ring stroke];
}

// A play triangle beside two pause bars, filled.
static void drawPlayPause(NSRect box, CGFloat line) {
    static const CGFloat triangle[3][2] = {{0, 0.1}, {0, 0.9}, {0.46, 0.5}};
    [polyline(box, line, triangle, 3, YES) fill];
    [NSBezierPath fillRect: part(box, 0.58, 0.15, 0.72, 0.85)];
    [NSBezierPath fillRect: part(box, 0.84, 0.15, 0.98, 0.85)];
}

static const struct {
    const char *name;
    GlyphDrawer draw;
} glyphs[] = {
    { "align.horizontal.left", drawAlignHorizontalLeft },
    { "applewatch", drawWatch },
    { "archivebox", drawArchiveBox },
    { "arrow.down.circle", drawCircleArrowDown },
    { "arrow.down.circle.dotted", drawCircleArrowDownDotted },
    { "arrow.down.to.line", drawArrowToLine },
    { "arrow.left.arrow.right", drawArrowsLeftRight },
    { "arrow.turn.down.left", drawTurnDownLeft },
    { "arrow.turn.down.right", drawTurnDownRight },
    { "arrow.turn.right.down", drawTurnRightDown },
    { "arrow.up.arrow.down", drawArrowsUpDown },
    { "arrow.up.circle", drawCircleArrowUp },
    { "arrow.up.circle.dotted", drawCircleArrowUpDotted },
    { "bolt", drawBolt },
    { "building.columns", drawColumns },
    { "camera.viewfinder", drawViewfinder },
    { "chart.bar", drawBarChart },
    { "checkmark.diamond", drawCheckDiamond },
    { "checkmark.seal", drawCheckSeal },
    { "checkmark.square", drawCheckSquare },
    { "clock", drawClock },
    { "creditcard", drawCreditCard },
    { "doc.on.doc", drawOverlapPlain },
    { "document", drawPageBlank },
    { "document.on.clipboard", drawClipboard },
    { "document.on.document", drawOverlapPlain },
    { "eject.fill", drawEjectFill },
    { "folder", drawFolder },
    { "folder.badge.plus", drawFolderPlus },
    { "folder.fill", drawFolderFill },
    { "globe", drawNetwork },
    { "inset.filled.bottomhalf.rectangle", drawPanelBottom },
    { "inset.filled.bottomthird.square", drawPanelBottomThird },
    { "inset.filled.lefthalf.topright.bottomright.rectangle", drawPanelLeftSplit },
    { "inset.filled.righthalf.rectangle", drawPanelRight },
    { "italic", drawItalic },
    { "laptopcomputer", drawLaptop },
    { "location", drawLocation },
    { "lock.open", drawLockOpen },
    { "macbook.and.vision.pro", drawLaptopHeadset },
    { "macwindow", drawMacWindow },
    { "network", drawNetwork },
    { "number", drawNumber },
    { "playpause", drawPlayPause },
    { "plus.rectangle.on.rectangle", drawOverlapPlus },
    { "plus.square", drawPlusSquare },
    { "plus.square.on.square", drawOverlapPlus },
    { "rectangle", drawRectangle },
    { "rectangle.grid.1x2", drawRectangleRows },
    { "rectangle.on.rectangle.slash", drawOverlapSlash },
    { "rectangle.topthird.inset.filled", drawPanelTopThird },
    { "safari", drawCompass },
    { "shippingbox", drawShippingBox },
    { "square.dashed", drawSquareDashed },
    { "square.grid.3x3", drawSquareGrid },
    { "square.stack.3d.down.right", drawOverlapPlain },
    { "tabbar.top.rectangle", drawTabbar },
    { "target", drawTarget },
    { "text.alignleft", drawAlignLeft },
    { "text.document", drawPageText },
    { "textformat.size.larger", drawSizeLarger },
    { "textformat.size.smaller", drawSizeSmaller },
    { "tray", drawTray },
    { "underline", drawUnderline },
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
    { "antenna.radiowaves.left.and.right", "network-wireless-signal-excellent-symbolic" },
    { "apple.intelligence", "star-new-symbolic" },
    { "apple.terminal", "utilities-terminal-symbolic" },
    { "arrow.clockwise", "view-refresh-symbolic" },
    { "arrow.counterclockwise", "edit-undo-symbolic" },
    { "arrow.trianglehead.2.clockwise.rotate.90", "view-refresh-symbolic" },
    { "arrow.up.and.down.text.horizontal", "view-sort-descending-symbolic" },
    { "arrow.up.forward.app", "focus-windows-symbolic" },
    { "arrow.up.forward.app.fill", "focus-windows-symbolic" },
    { "arrow.up.forward.square", "focus-windows-symbolic" },
    { "arrow.up.right", "go-next-symbolic" },
    { "arrow.up.right.square", "focus-windows-symbolic" },
    { "arrow.uturn.backward", "edit-undo-symbolic" },
    { "bold", "format-text-bold-symbolic" },
    { "bold.italic.underline", "format-text-bold-symbolic" },
    { "book", "user-bookmarks-symbolic" },
    { "book.closed", "user-bookmarks-symbolic" },
    { "book.closed.fill", "user-bookmarks-symbolic" },
    { "bookmark", "user-bookmarks-symbolic" },
    { "bookmark.fill", "user-bookmarks-symbolic" },
    { "bubble.left.and.bubble.right", "chat-message-new-symbolic" },
    { "checkmark", "checkbox-checked-symbolic" },
    { "checkmark.circle", "checkbox-checked-symbolic" },
    { "chevron.backward", "go-previous-symbolic" },
    { "chevron.compact.right", "go-next-symbolic" },
    { "chevron.down", "go-down-symbolic" },
    { "chevron.forward", "go-next-symbolic" },
    { "chevron.left", "go-previous-symbolic" },
    { "chevron.right", "go-next-symbolic" },
    { "chevron.right.2", "go-next-symbolic" },
    { "chevron.up", "go-up-symbolic" },
    { "delete.left", "edit-clear-symbolic" },
    { "doc", "document-new-symbolic" },
    { "doc.badge.gearshape", "preferences-system-symbolic" },
    { "doc.badge.gearshape.fill", "preferences-system-symbolic" },
    { "doc.badge.plus", "document-new-symbolic" },
    { "doc.plaintext", "document-new-symbolic" },
    { "doc.text", "document-new-symbolic" },
    { "ellipsis", "view-more-horizontal-symbolic" },
    { "ellipsis.circle", "view-more-horizontal-symbolic" },
    { "ellipsis.rectangle", "view-more-horizontal-symbolic" },
    { "ellipsis.rectangle.fill", "view-more-horizontal-symbolic" },
    { "envelope", "mail-unread-symbolic" },
    { "envelope.open", "mail-read-symbolic" },
    { "exclamationmark.triangle", "dialog-warning-symbolic" },
    { "eye", "view-reveal-symbolic" },
    { "eyeglasses", "view-reveal-symbolic" },
    { "eye.slash", "view-conceal-symbolic" },
    { "flag", "emoji-flags-symbolic" },
    { "gear", "preferences-system-symbolic" },
    { "gearshape", "preferences-system-symbolic" },
    { "gearshape.2", "preferences-system-symbolic" },
    { "gearshape.fill", "preferences-system-symbolic" },
    { "info", "dialog-information-symbolic" },
    { "info.circle", "dialog-information-symbolic" },
    { "info.circle.fill", "dialog-information-symbolic" },
    { "link", "insert-link-symbolic" },
    { "list", "view-list-symbolic" },
    { "list.bullet", "view-list-bullet-symbolic" },
    { "list.dash", "view-list-symbolic" },
    { "lock", "system-lock-screen-symbolic" },
    { "macwindow.badge.plus", "window-new-symbolic" },
    { "macwindow.stack", "focus-windows-symbolic" },
    { "magnifyingglass", "system-search-symbolic" },
    { "minus", "list-remove-symbolic" },
    { "minus.circle", "list-remove-symbolic" },
    { "minus.magnifyingglass", "zoom-out-symbolic" },
    { "paperclip", "mail-attachment-symbolic" },
    { "pause", "media-playback-pause-symbolic" },
    { "pause.fill", "media-playback-pause-symbolic" },
    { "pencil", "document-edit-symbolic" },
    { "person.wave.2", "avatar-default-symbolic" },
    { "photo", "image-x-generic-symbolic" },
    { "pin", "view-pin-symbolic" },
    { "play", "media-playback-start-symbolic" },
    { "play.fill", "media-playback-start-symbolic" },
    { "plus", "list-add-symbolic" },
    { "plus.circle", "list-add-symbolic" },
    { "plus.magnifyingglass", "zoom-in-symbolic" },
    { "plus.rectangle", "list-add-symbolic" },
    { "plus.square.dashed", "list-add-symbolic" },
    { "point.3.connected.trianglepath.dotted", "network-workgroup-symbolic" },
    { "printer", "document-print-symbolic" },
    { "questionmark.circle", "system-help-symbolic" },
    { "questionmark.diamond", "system-help-symbolic" },
    { "record", "media-record-symbolic" },
    { "rectangle.split.3x1", "view-dual-symbolic" },
    { "share", "document-send-symbolic" },
    { "sidebar", "sidebar-show-symbolic" },
    { "sidebar.leading", "sidebar-show-symbolic" },
    { "sidebar.left", "sidebar-show-symbolic" },
    { "sidebar.right", "sidebar-show-right-symbolic" },
    { "sidebar.trailing", "sidebar-show-right-symbolic" },
    { "sparkles", "star-new-symbolic" },
    { "square.and.arrow.down", "folder-download-symbolic" },
    { "square.and.arrow.up", "document-send-symbolic" },
    { "square.and.pencil", "document-edit-symbolic" },
    { "square.grid.2x2", "view-grid-symbolic" },
    { "square.grid.3x2", "view-grid-symbolic" },
    { "star", "starred-symbolic" },
    { "star.fill", "starred-symbolic" },
    { "stop", "media-playback-stop-symbolic" },
    { "stop.fill", "media-playback-stop-symbolic" },
    { "tag", "bookmark-new-symbolic" },
    { "terminal", "utilities-terminal-symbolic" },
    { "text.book.closed", "user-bookmarks-symbolic" },
    { "text.page", "document-new-symbolic" },
    { "text.quote", "format-text-rich-symbolic" },
    { "textformat", "format-text-rich-symbolic" },
    { "trash", "user-trash-symbolic" },
    { "trash.fill", "user-trash-symbolic" },
    { "tray.and.arrow.down", "folder-download-symbolic" },
    { "uiwindow.split.2x1", "view-dual-symbolic" },
    { "wrench.and.screwdriver", "preferences-other-symbolic" },
    { "xmark", "window-close-symbolic" },
    { "xmark.circle", "window-close-symbolic" },
    { "xmark.octagon", "dialog-error-symbolic" },
};

static const struct {
    const char *symbol;
    const char *svg;
} tablerSymbols[] = {
    { "atom", "tabler-atom" },
    { "line.3.horizontal.decrease", "tabler-filter" },
    // The enclosure is not drawn, as for the other circle names.
    { "line.3.horizontal.decrease.circle", "tabler-filter" },
    { "ruler", "tabler-ruler-2" },
    { "square.stack.3d.up", "tabler-stack-2" },
    { "text.viewfinder", "tabler-text-scan-2" },
};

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

BOOL NSImageSymbolHasGlyph(NSString *name) {
    return drawerForName(name) != NULL || svgNameForSymbol(name) != NULL;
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
    CGFloat line = MAX(1.0, floor(NSWidth(rect) / 12.0));
    NSRect box = NSInsetRect(rect, line * 1.5, line * 1.5);
    [[NSColor blackColor] set];
    drawPlaceholder(box, line);
}
