// Copyright (C) 2026 Lubos Dolezel
//
// The cell of the buttons in a rule editor row. The sizes and symbols are what macOS 26.7.3 draws (tier 2, a bitmap of each
// type): type 0 a minus, type 1 a plus, type 2 an ellipsis, in a cell of 18 by 18 points. The symbols here are drawn with
// paths, not taken from artwork.

#import "NSRuleEditorButtonCell.h"
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSView.h>

static const CGFloat CellSide = 18;

@implementation NSRuleEditorButtonCell

- (instancetype) init {
    if ((self = [super init]) == nil)
        return nil;
    [self setBordered: NO];
    return self;
}

- (void) setRuleEditorButtonType: (NSInteger) type {
    _ruleEditorButtonType = type;
}

- (NSSize) cellSizeForBounds: (NSRect) bounds {
    return NSMakeSize(CellSide, CellSide);
}

- (BOOL) _acceptsFirstMouseForEvent: (NSEvent *) event inView: (NSView *) view {
    return YES;
}

- (void) drawInteriorWithFrame: (NSRect) frame inView: (NSView *) controlView {
    CGFloat midX = NSMidX(frame), midY = NSMidY(frame);
    NSBezierPath *path = [NSBezierPath bezierPath];

    [[self isHighlighted] ? [NSColor blackColor] : [NSColor darkGrayColor] set];
    switch (_ruleEditorButtonType) {
        case NSRuleEditorButtonCellTypeAdd:
            [path moveToPoint: NSMakePoint(midX, midY - 4.5)];
            [path lineToPoint: NSMakePoint(midX, midY + 4.5)];
            // fall through to the bar that a plus and a minus share
        case NSRuleEditorButtonCellTypeRemove:
            [path moveToPoint: NSMakePoint(midX - 4.5, midY)];
            [path lineToPoint: NSMakePoint(midX + 4.5, midY)];
            [path setLineWidth: 1.5];
            [path stroke];
            break;
        default:
            for (int i = -1; i <= 1; i++)
                [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(midX + i * 4.5 - 1.25, midY - 1.25, 2.5, 2.5)] fill];
            break;
    }
}

@end
