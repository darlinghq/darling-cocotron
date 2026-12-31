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

static void strokeOval(NSRect rect, CGFloat line) {
    NSBezierPath *ring = strokePath(line);
    [ring appendBezierPathWithOvalInRect: rect];
    [ring stroke];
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

// drawBolt turned on its side: the same points with x and y swapped.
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

// A bin with a cross on it.
static void drawXBin(NSRect box, CGFloat line) {
    static const CGFloat handle[4][2] = {{0.34, 0.84}, {0.38, 1}, {0.62, 1}, {0.66, 0.84}};
    static const CGFloat bin[4][2] = {{0.12, 0.84}, {0.2, 0}, {0.8, 0}, {0.88, 0.84}};
    strokeLine(box, line, 0.02, 0.84, 0.98, 0.84);
    [polyline(box, line, handle, 4, NO) stroke];
    [polyline(box, line, bin, 4, NO) stroke];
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

// A filled key that points down, with a hole in its head.
static void drawKeyFill(NSRect box, CGFloat line) {
    static const CGFloat blade[8][2] = {{0.41, 0.56}, {0.41, 0.1}, {0.5, 0}, {0.7, 0.13}, {0.59, 0.21}, {0.7, 0.3},
                                        {0.59, 0.39}, {0.59, 0.56}};
    NSBezierPath *head = discPath(part(box, 0.24, 0.48, 0.76, 1));
    [head appendBezierPathWithOvalInRect: part(box, 0.42, 0.73, 0.58, 0.89)];
    [head fill];
    [polyline(box, line, blade, 8, YES) fill];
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

static const struct {
    const char *name;
    GlyphDrawer draw;
} glyphs[] = {
    { "1.magnifyingglass", drawOneMagnifier },
    { "align.horizontal.left", drawAlignHorizontalLeft },
    { "appearance", drawAppearance },
    { "applewatch", drawWatch },
    { "archivebox", drawArchiveBox },
    { "arrow.down.circle", drawCircleArrowDown },
    { "arrow.down.circle.dotted", drawCircleArrowDownDotted },
    { "arrow.down.to.line", drawArrowToLine },
    { "arrow.left.arrow.right", drawArrowsLeftRight },
    { "arrow.right.and.smalltarget", drawArrowToTarget },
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
    { "bolt", drawBolt },
    { "bolt.fill", drawBolt },
    { "bolt.horizontal", drawBoltHorizontal },
    { "bubbles.and.sparkles", drawBubbleSparkles },
    { "building.columns", drawColumns },
    { "camera.viewfinder", drawViewfinder },
    { "car", drawCar },
    { "character.textbox", drawCharacterTextbox },
    { "chart.bar", drawBarChart },
    { "checklist", drawChecklist },
    { "checkmark.diamond", drawCheckDiamond },
    { "checkmark.seal", drawCheckSeal },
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
    { "filemenu.and.selection", drawMenuSelection },
    { "folder", drawFolder },
    { "folder.fill", drawFolderFill },
    { "globe", drawNetwork },
    { "heart.fill", drawHeartFill },
    { "highlighter", drawBrush },
    { "inset.filled.bottomhalf.rectangle", drawPanelBottom },
    { "inset.filled.bottomthird.square", drawPanelBottomThird },
    { "inset.filled.lefthalf.topright.bottomright.rectangle", drawPanelLeftSplit },
    { "inset.filled.rectangle", drawInsetFilledRect },
    { "inset.filled.righthalf.rectangle", drawPanelRight },
    { "ipad.landscape.and.iphone", drawIpadAndIphone },
    { "key.fill", drawKeyFill },
    { "laptopcomputer", drawLaptop },
    { "list.triangle", drawListTriangle },
    { "location", drawLocation },
    { "lock.fill", drawLockFill },
    { "lock.open.fill", drawLockOpenFill },
    { "macbook.and.vision.pro", drawLaptopHeadset },
    { "macwindow", drawMacWindow },
    { "memorychip", drawChip },
    { "metal", drawHexagonM },
    { "minus.forwardslash.plus", drawMinusSlashPlus },
    { "moon.circle", drawMoonCircle },
    { "moon.circle.fill", drawMoonCircleFill },
    { "network", drawNetwork },
    { "number", drawNumber },
    { "paintbrush", drawBrush },
    { "paintbrush.pointed", drawBrush },
    { "pencil.tip.crop.circle", drawPencilTipCircle },
    { "person.crop.circle", drawPersonCircle },
    { "playpause", drawPlayPause },
    { "plus.rectangle.on.rectangle", drawOverlapPlus },
    { "plus.square", drawPlusSquare },
    { "plus.square.on.square", drawOverlapPlus },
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
    { "safari", drawCompass },
    { "slider.horizontal.below.square.fill.and.square", drawSliderSquares },
    { "slider.horizontal.below.square.filled.and.square", drawSliderSquares },
    { "speedometer", drawSpeedometer },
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
    { "textformat.size.larger", drawSizeLarger },
    { "textformat.size.smaller", drawSizeSmaller },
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
    { "arrow.trianglehead.2.clockwise.rotate.90", "view-refresh-symbolic" },
    { "arrow.up.and.down.text.horizontal", "view-sort-descending-symbolic" },
    { "arrow.up.forward.app", "focus-windows-symbolic" },
    { "arrow.up.forward.app.fill", "focus-windows-symbolic" },
    { "arrow.up.forward.square", "focus-windows-symbolic" },
    { "arrow.up.right", "go-next-symbolic" },
    { "arrow.up.right.square", "focus-windows-symbolic" },
    { "arrow.up.to.line", "go-top-symbolic" },
    { "arrow.uturn.backward", "edit-undo-symbolic" },
    { "backward.end", "media-skip-backward-symbolic" },
    { "backward.end.fill", "media-skip-backward-symbolic" },
    { "backward.fill", "media-seek-backward-symbolic" },
    { "backward.frame", "media-skip-backward-symbolic" },
    { "backward.frame.fill", "media-skip-backward-symbolic" },
    { "battery.100", "battery-level-100-symbolic" },
    { "bell", "preferences-system-notifications-symbolic" },
    { "bell.slash", "notifications-disabled-symbolic" },
    { "bell.slash.fill", "notifications-disabled-symbolic" },
    { "bold", "format-text-bold-symbolic" },
    { "bold.italic.underline", "format-text-bold-symbolic" },
    { "book", "user-bookmarks-symbolic" },
    { "book.closed", "user-bookmarks-symbolic" },
    { "book.closed.fill", "user-bookmarks-symbolic" },
    { "bookmark", "user-bookmarks-symbolic" },
    { "bookmark.fill", "user-bookmarks-symbolic" },
    { "bubble.left.and.bubble.right", "chat-message-new-symbolic" },
    { "calendar", "x-office-calendar-symbolic" },
    { "camera", "camera-photo-symbolic" },
    { "camera.fill", "camera-photo-symbolic" },
    { "camera.on.rectangle", "camera-photo-symbolic" },
    { "checkmark", "checkbox-checked-symbolic" },
    { "checkmark.circle", "checkbox-checked-symbolic" },
    { "checkmark.square", "checkbox-checked-symbolic" },
    { "checkmark.square.fill", "checkbox-checked-symbolic" },
    { "chevron.backward", "go-previous-symbolic" },
    { "chevron.compact.right", "go-next-symbolic" },
    { "chevron.down", "go-down-symbolic" },
    { "chevron.forward", "go-next-symbolic" },
    { "chevron.left", "go-previous-symbolic" },
    { "chevron.right", "go-next-symbolic" },
    { "chevron.right.2", "go-next-symbolic" },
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
    { "ellipsis.circle", "view-more-horizontal-symbolic" },
    { "ellipsis.circle.fill", "view-more-horizontal-symbolic" },
    { "ellipsis.rectangle", "view-more-horizontal-symbolic" },
    { "ellipsis.rectangle.fill", "view-more-horizontal-symbolic" },
    { "envelope", "mail-unread-symbolic" },
    { "envelope.fill", "mail-unread-symbolic" },
    { "envelope.open", "mail-read-symbolic" },
    { "exclamationmark.triangle", "dialog-warning-symbolic" },
    { "eye", "view-reveal-symbolic" },
    { "eye.slash", "view-conceal-symbolic" },
    { "eyeglasses", "view-reveal-symbolic" },
    { "face.smiling", "face-smile-symbolic" },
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
    { "house.fill", "go-home-symbolic" },
    { "increase.indent", "format-indent-more-symbolic" },
    { "info", "dialog-information-symbolic" },
    { "info.circle", "dialog-information-symbolic" },
    { "info.circle.fill", "dialog-information-symbolic" },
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
    { "minus.circle", "list-remove-symbolic" },
    { "minus.magnifyingglass", "zoom-out-symbolic" },
    { "moon", "weather-clear-night-symbolic" },
    { "paperclip", "mail-attachment-symbolic" },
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
    { "photo.fill", "image-x-generic-symbolic" },
    { "photo.on.rectangle", "image-x-generic-symbolic" },
    { "pin", "view-pin-symbolic" },
    { "pin.fill", "view-pin-symbolic" },
    { "play", "media-playback-start-symbolic" },
    { "play.fill", "media-playback-start-symbolic" },
    { "plus", "list-add-symbolic" },
    { "plus.bubble", "chat-message-new-symbolic" },
    { "plus.circle", "list-add-symbolic" },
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
    { "speaker.wave.2", "audio-volume-high-symbolic" },
    { "speaker.wave.2.fill", "audio-volume-high-symbolic" },
    { "speaker.wave.3", "audio-volume-high-symbolic" },
    { "speaker.wave.3.fill", "audio-volume-high-symbolic" },
    { "square.and.arrow.down", "folder-download-symbolic" },
    { "square.and.arrow.up", "document-send-symbolic" },
    { "square.and.pencil", "document-edit-symbolic" },
    { "square.grid.2x2", "view-grid-symbolic" },
    { "square.grid.3x2", "view-grid-symbolic" },
    { "square.grid.3x3", "view-app-grid-symbolic" },
    { "star", "starred-symbolic" },
    { "star.fill", "starred-symbolic" },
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
    { "textformat", "format-text-rich-symbolic" },
    { "textformat.alt", "format-text-rich-symbolic" },
    { "textformat.size", "format-text-rich-symbolic" },
    { "trash", "user-trash-symbolic" },
    { "trash.fill", "user-trash-symbolic" },
    { "tray.and.arrow.down", "folder-download-symbolic" },
    { "tv", "tv-symbolic" },
    { "uiwindow.split.2x1", "view-dual-symbolic" },
    { "underline", "format-text-underline-symbolic" },
    { "video", "camera-video-symbolic" },
    { "video.fill", "camera-video-symbolic" },
    { "wifi", "network-wireless-signal-excellent-symbolic" },
    { "wifi.slash", "network-wireless-disabled-symbolic" },
    { "wrench.and.screwdriver", "preferences-other-symbolic" },
    { "xmark", "window-close-symbolic" },
    { "xmark.circle", "window-close-symbolic" },
    { "xmark.octagon", "dialog-error-symbolic" },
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
    { "bag", "tabler-shopping-bag" },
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
    { "hand.raised.fill", "tabler-hand-stop" },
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
    { "video.slash.fill", "tabler-video-off" },
};

// What goes round or onto the icon of an enclosed or badged symbol.
enum {
    kRing, // the icon inside a circle
    kDisc, // the icon cut out of a filled circle
    kBadge, // the icon with a dot on its top right corner
};

static const struct {
    const char *symbol;
    const char *svg;
    int enclosure;
} enclosedSymbols[] = {
    { "arrowshape.down.circle", "tabler-arrow-big-down", kRing },
    { "arrowshape.down.circle.fill", "tabler-arrow-big-down-filled", kDisc },
    { "arrowshape.up.circle", "tabler-arrow-big-up", kRing },
    { "arrowshape.up.circle.fill", "tabler-arrow-big-up-filled", kDisc },
    { "at.circle", "tabler-at", kRing },
    { "at.circle.fill", "tabler-at", kDisc },
    { "bell.circle", "preferences-system-notifications-symbolic", kRing },
    { "bell.circle.fill", "preferences-system-notifications-symbolic", kDisc },
    { "checkmark.circle.fill", "object-select-symbolic", kDisc },
    { "gear.badge", "emblem-system-symbolic", kBadge },
    { "hand.raised.circle", "tabler-hand-stop", kRing },
    { "hand.raised.circle.fill", "tabler-hand-stop", kDisc },
    { "heart.circle", "tabler-heart", kRing },
    { "heart.circle.fill", "emote-love-symbolic", kDisc },
    { "mic.circle", "audio-input-microphone-symbolic", kRing },
    { "mic.circle.fill", "audio-input-microphone-symbolic", kDisc },
    { "microphone.circle", "audio-input-microphone-symbolic", kRing },
    { "microphone.circle.fill", "audio-input-microphone-symbolic", kDisc },
    { "minus.circle.fill", "list-remove-symbolic", kDisc },
    { "person.circle", "avatar-default-symbolic", kRing },
    { "person.circle.fill", "avatar-default-symbolic", kDisc },
    { "phone.circle", "call-start-symbolic", kRing },
    { "phone.circle.fill", "call-start-symbolic", kDisc },
    { "phone.down.circle", "call-stop-symbolic", kRing },
    { "phone.down.circle.fill", "call-stop-symbolic", kDisc },
    { "plus.circle.fill", "list-add-symbolic", kDisc },
    { "speaker.wave.2.circle", "audio-volume-high-symbolic", kRing },
    { "speaker.wave.2.circle.fill", "audio-volume-high-symbolic", kDisc },
    { "video.circle", "camera-video-symbolic", kRing },
    { "video.circle.fill", "camera-video-symbolic", kDisc },
};

static int enclosedIndexForName(NSString *name) {
    const char *string = [name UTF8String];
    if (string == NULL)
        return -1;
    for (size_t i = 0; i < sizeof(enclosedSymbols) / sizeof(enclosedSymbols[0]); i++)
        if (strcmp(enclosedSymbols[i].symbol, string) == 0)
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

// A bitmap of twice size with the icon enclosed or badged. The shapes are
// combined pixel by pixel, so that cutting the icon out does not depend on what
// is already in the destination the symbol is drawn into.
static NSBitmapImageRep *enclosedRepForSymbol(const char *svgName, int enclosure, NSSize size) {
    static NSMutableDictionary *repCache = nil;
    @synchronized([NSImage class]) {
        if (repCache == nil)
            repCache = [[NSMutableDictionary alloc] init];
        NSString *key = [NSString stringWithFormat: @"%d:%s:%.0fx%.0f", enclosure, svgName, size.width, size.height];
        NSBitmapImageRep *rep = [repCache objectForKey: key];
        if (rep != nil)
            return rep;

        CGFloat factor = enclosure == kBadge ? 1.0 : 0.6;
        NSBitmapImageRep *icon = renderedRepForSymbol(svgName, NSMakeSize(size.width * factor, size.height * factor));
        NSInteger width = (NSInteger) ceil(size.width * 2), height = (NSInteger) ceil(size.height * 2);
        if (icon == nil || width <= 0 || height <= 0)
            return nil;
        rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                       pixelsWide: width
                                                       pixelsHigh: height
                                                    bitsPerSample: 8
                                                  samplesPerPixel: 4
                                                         hasAlpha: YES
                                                         isPlanar: NO
                                                   colorSpaceName: NSDeviceRGBColorSpace
                                                      bytesPerRow: width * 4
                                                     bitsPerPixel: 32] autorelease];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
        [icon drawInRect: NSMakeRect(width * (1 - factor) / 2, height * (1 - factor) / 2,
                                     width * factor, height * factor)];
        [NSGraphicsContext restoreGraphicsState];

        CGFloat side = MIN(width, height);
        CGFloat radius = side * 0.47, ring = MAX(2.0, side / 12);
        CGFloat dot = side * 0.19, gap = side * 0.08;
        unsigned char *data = [rep bitmapData];
        NSInteger rowBytes = [rep bytesPerRow];
        for (NSInteger y = 0; y < height; y++) {
            for (NSInteger x = 0; x < width; x++) {
                unsigned char *pixel = data + y * rowBytes + x * 4;
                CGFloat alpha = pixel[3] / 255.0;
                CGFloat dx = x + 0.5 - width / 2.0, dy = y + 0.5 - height / 2.0;
                CGFloat d = sqrt(dx * dx + dy * dy);
                if (enclosure == kRing) {
                    CGFloat circle = coverage(radius, d) - coverage(radius - ring, d);
                    alpha = MAX(alpha, circle);
                } else if (enclosure == kDisc) {
                    alpha = coverage(radius, d) * (1 - alpha);
                } else {
                    // Row 0 is the top one.
                    CGFloat bx = x + 0.5 - (width - dot), by = y + 0.5 - dot;
                    CGFloat away = sqrt(bx * bx + by * by);
                    alpha = alpha * (1 - coverage(dot + gap, away));
                    alpha = MAX(alpha, coverage(dot, away));
                }
                pixel[0] = pixel[1] = pixel[2] = 0;
                pixel[3] = (unsigned char) (alpha * 255 + 0.5);
            }
        }
        [rep setSize: size];
        [repCache setObject: rep forKey: key];
        return rep;
    }
}

BOOL NSImageSymbolHasGlyph(NSString *name) {
    return drawerForName(name) != NULL || svgNameForSymbol(name) != NULL || enclosedIndexForName(name) >= 0;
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
    int enclosed = enclosedIndexForName(name);
    if (enclosed >= 0) {
        NSBitmapImageRep *rep = enclosedRepForSymbol(enclosedSymbols[enclosed].svg,
                                                     enclosedSymbols[enclosed].enclosure, rect.size);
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
