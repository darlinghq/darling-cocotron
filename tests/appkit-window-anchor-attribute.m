// Regression test for -[NSWindow anchorAttributeForOrientation:] and
// -[NSWindow setAnchorAttribute:forOrientation:].
//   clang -fno-objc-arc -framework AppKit -framework Foundation \
//         -o /tmp/appkit-window-anchor-attribute \
//         tests/appkit-window-anchor-attribute.m
// Exits non-zero on failure.

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>

static int fail;

static void report(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        fail = 1;
}

static BOOL exact(CGFloat a, CGFloat b) {
    return fabs((double)(a - b)) <= 0.001;
}

@interface AnchorRTLWindow : NSWindow
@end

@implementation AnchorRTLWindow
- (NSUserInterfaceLayoutDirection) windowTitlebarLayoutDirection {
    return NSUserInterfaceLayoutDirectionRightToLeft;
}
@end

static NSWindow *makeConstrainedWindow(Class winClass, NSRect rect, NSWindowStyleMask mask,
                                       NSLayoutConstraint **outW, NSLayoutConstraint **outH) {
    NSWindow *win = [[winClass alloc]
            initWithContentRect: rect
                      styleMask: mask
                        backing: NSBackingStoreBuffered
                          defer: NO];
    NSView *cv = [win contentView];
    NSView *child = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [child setTranslatesAutoresizingMaskIntoConstraints: NO];
    [cv addSubview: child];

    NSLayoutConstraint *w = [NSLayoutConstraint constraintWithItem: child
                                                         attribute: NSLayoutAttributeWidth
                                                         relatedBy: NSLayoutRelationEqual
                                                            toItem: nil
                                                         attribute: NSLayoutAttributeNotAnAttribute
                                                        multiplier: 1.0
                                                          constant: NSWidth(rect)];
    NSLayoutConstraint *h = [NSLayoutConstraint constraintWithItem: child
                                                         attribute: NSLayoutAttributeHeight
                                                         relatedBy: NSLayoutRelationEqual
                                                            toItem: nil
                                                         attribute: NSLayoutAttributeNotAnAttribute
                                                        multiplier: 1.0
                                                          constant: NSHeight(rect)];
    [NSLayoutConstraint activateConstraints: @[
        w, h,
        [NSLayoutConstraint constraintWithItem: child attribute: NSLayoutAttributeLeading
                                     relatedBy: NSLayoutRelationEqual
                                        toItem: cv attribute: NSLayoutAttributeLeading
                                    multiplier: 1.0 constant: 0],
        [NSLayoutConstraint constraintWithItem: child attribute: NSLayoutAttributeTrailing
                                     relatedBy: NSLayoutRelationEqual
                                        toItem: cv attribute: NSLayoutAttributeTrailing
                                    multiplier: 1.0 constant: 0],
        [NSLayoutConstraint constraintWithItem: child attribute: NSLayoutAttributeTop
                                     relatedBy: NSLayoutRelationEqual
                                        toItem: cv attribute: NSLayoutAttributeTop
                                    multiplier: 1.0 constant: 0],
        [NSLayoutConstraint constraintWithItem: child attribute: NSLayoutAttributeBottom
                                     relatedBy: NSLayoutRelationEqual
                                        toItem: cv attribute: NSLayoutAttributeBottom
                                    multiplier: 1.0 constant: 0],
    ]];
    *outW = w;
    *outH = h;
    return win;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. Default getter values and untouched-default resize (Leading + Top).
        NSLayoutConstraint *cw = nil, *ch = nil;
        NSWindow *fitWin = makeConstrainedWindow([NSWindow class], NSMakeRect(200, 200, 200, 100),
                                                 NSWindowStyleMaskBorderless, &cw, &ch);
        report([fitWin anchorAttributeForOrientation: NSLayoutConstraintOrientationHorizontal] == NSLayoutAttributeLeading,
               "default horizontal anchor is NSLayoutAttributeLeading");
        report([fitWin anchorAttributeForOrientation: NSLayoutConstraintOrientationVertical] == NSLayoutAttributeTop,
               "default vertical anchor is NSLayoutAttributeTop");

        [fitWin layoutIfNeeded];
        NSRect beforeDef = [fitWin frame];
        [cw setConstant: 260];
        [ch setConstant: 140];
        [fitWin layoutIfNeeded];
        NSRect afterDef = [fitWin frame];
        report(exact(NSWidth(afterDef), 260) && exact(NSHeight(afterDef), 140),
               "default anchor fit resized window to 260x140");
        report(exact(NSMinX(afterDef), NSMinX(beforeDef)) && exact(NSMaxY(afterDef), NSMaxY(beforeDef)),
               "untouched default anchors (Leading + Top) keep minX and maxY fixed");

        // 2. Round-trip all valid horizontal and vertical attributes.
        NSLayoutAttribute hAttrs[] = {
            NSLayoutAttributeLeft,
            NSLayoutAttributeRight,
            NSLayoutAttributeLeading,
            NSLayoutAttributeTrailing,
            NSLayoutAttributeCenterX,
            NSLayoutAttributeNotAnAttribute,
        };
        BOOL hOK = YES;
        for (size_t i = 0; i < sizeof(hAttrs) / sizeof(hAttrs[0]); i++) {
            [fitWin setAnchorAttribute: hAttrs[i] forOrientation: NSLayoutConstraintOrientationHorizontal];
            if ([fitWin anchorAttributeForOrientation: NSLayoutConstraintOrientationHorizontal] != hAttrs[i])
                hOK = NO;
        }
        report(hOK, "horizontal anchorAttribute round-trips all valid horizontal attributes");

        NSLayoutAttribute vAttrs[] = {
            NSLayoutAttributeTop,
            NSLayoutAttributeBottom,
            NSLayoutAttributeCenterY,
            NSLayoutAttributeNotAnAttribute,
        };
        BOOL vOK = YES;
        for (size_t i = 0; i < sizeof(vAttrs) / sizeof(vAttrs[0]); i++) {
            [fitWin setAnchorAttribute: vAttrs[i] forOrientation: NSLayoutConstraintOrientationVertical];
            if ([fitWin anchorAttributeForOrientation: NSLayoutConstraintOrientationVertical] != vAttrs[i])
                vOK = NO;
        }
        report(vOK, "vertical anchorAttribute round-trips all valid vertical attributes");

#ifdef DARLING
        // 3. Cross-axis, non-axis, and unknown orientation inputs do not corrupt stored values.
        [fitWin setAnchorAttribute: NSLayoutAttributeRight forOrientation: NSLayoutConstraintOrientationHorizontal];
        [fitWin setAnchorAttribute: NSLayoutAttributeBottom forOrientation: NSLayoutConstraintOrientationVertical];
        NSLayoutAttribute badH[] = {
            NSLayoutAttributeTop, NSLayoutAttributeBottom, NSLayoutAttributeWidth,
            NSLayoutAttributeHeight, NSLayoutAttributeLastBaseline, NSLayoutAttributeFirstBaseline,
        };
        for (size_t i = 0; i < sizeof(badH) / sizeof(badH[0]); i++)
            [fitWin setAnchorAttribute: badH[i] forOrientation: NSLayoutConstraintOrientationHorizontal];
        NSLayoutAttribute badV[] = {
            NSLayoutAttributeLeft, NSLayoutAttributeRight, NSLayoutAttributeWidth,
            NSLayoutAttributeHeight, NSLayoutAttributeLastBaseline, NSLayoutAttributeFirstBaseline,
        };
        for (size_t i = 0; i < sizeof(badV) / sizeof(badV[0]); i++)
            [fitWin setAnchorAttribute: badV[i] forOrientation: NSLayoutConstraintOrientationVertical];
        [fitWin setAnchorAttribute: NSLayoutAttributeLeft forOrientation: (NSLayoutConstraintOrientation)99];
        report([fitWin anchorAttributeForOrientation: NSLayoutConstraintOrientationHorizontal] == NSLayoutAttributeRight,
               "invalid attributes and orientation do not overwrite horizontal anchor");
        report([fitWin anchorAttributeForOrientation: NSLayoutConstraintOrientationVertical] == NSLayoutAttributeBottom,
               "invalid attributes and orientation do not overwrite vertical anchor");
        report([fitWin anchorAttributeForOrientation: (NSLayoutConstraintOrientation)99] == NSLayoutAttributeNotAnAttribute,
               "unknown orientation returns NSLayoutAttributeNotAnAttribute");
#endif

        // 4. Right + Bottom anchors keep maxX and minY fixed.
        NSRect beforeRB = [fitWin frame];
        [fitWin setAnchorAttribute: NSLayoutAttributeRight forOrientation: NSLayoutConstraintOrientationHorizontal];
        [fitWin setAnchorAttribute: NSLayoutAttributeBottom forOrientation: NSLayoutConstraintOrientationVertical];
        [cw setConstant: 300];
        [ch setConstant: 160];
        [fitWin layoutIfNeeded];
        NSRect afterRB = [fitWin frame];
        report(exact(NSWidth(afterRB), 300) && exact(NSHeight(afterRB), 160),
               "Right+Bottom fit resized window to 300x160");
        report(exact(NSMaxX(afterRB), NSMaxX(beforeRB)) && exact(NSMinY(afterRB), NSMinY(beforeRB)),
               "Right+Bottom anchors keep maxX and minY fixed");

        // 5. Trailing in LTR pins maxX.
        NSRect beforeTr = [fitWin frame];
        [fitWin setAnchorAttribute: NSLayoutAttributeTrailing forOrientation: NSLayoutConstraintOrientationHorizontal];
        [fitWin setAnchorAttribute: NSLayoutAttributeTop forOrientation: NSLayoutConstraintOrientationVertical];
        [cw setConstant: 240];
        [ch setConstant: 120];
        [fitWin layoutIfNeeded];
        NSRect afterTr = [fitWin frame];
        report(exact(NSWidth(afterTr), 240) && exact(NSHeight(afterTr), 120),
               "Trailing+Top fit resized window to 240x120");
        report(exact(NSMaxX(afterTr), NSMaxX(beforeTr)) && exact(NSMaxY(afterTr), NSMaxY(beforeTr)),
               "Trailing+Top in LTR keep maxX and maxY fixed");

        // 6. CenterX + CenterY with odd delta rounds origin to whole points and stays within 0.5 pt of center.
        NSRect beforeC = [fitWin frame];
        [fitWin setAnchorAttribute: NSLayoutAttributeCenterX forOrientation: NSLayoutConstraintOrientationHorizontal];
        [fitWin setAnchorAttribute: NSLayoutAttributeCenterY forOrientation: NSLayoutConstraintOrientationVertical];
        [cw setConstant: 245];
        [ch setConstant: 125];
        [fitWin layoutIfNeeded];
        NSRect afterC = [fitWin frame];
        report(exact(NSWidth(afterC), 245) && exact(NSHeight(afterC), 125),
               "CenterX+CenterY odd-delta fit resized window to 245x125");
        report(exact(afterC.origin.x, floor(afterC.origin.x)) && exact(afterC.origin.y, floor(afterC.origin.y)),
               "CenterX+CenterY odd-delta fit rounds origin to integral points");
        report(fabs((double)(NSMidX(afterC) - NSMidX(beforeC))) <= 0.5 &&
               fabs((double)(NSMidY(afterC) - NSMidY(beforeC))) <= 0.5,
               "CenterX+CenterY keeps window center within 0.5 pt on odd delta");

        // Resizing by an odd amount and back again must not drift, whichever way it goes first.
        CGFloat baseW = [cw constant], baseH = [ch constant];
        NSRect start = [fitWin frame];
        CGFloat steps[] = {5, -5};
        for (size_t i = 0; i < sizeof(steps) / sizeof(steps[0]); i++) {
            for (int cycle = 0; cycle < 4; cycle++) {
                [cw setConstant: baseW + steps[i]];
                [ch setConstant: baseH + steps[i]];
                [fitWin layoutIfNeeded];
                [cw setConstant: baseW];
                [ch setConstant: baseH];
                [fitWin layoutIfNeeded];
            }
            NSRect end = [fitWin frame];
            report(exact(NSMinX(end), NSMinX(start)) && exact(NSMinY(end), NSMinY(start)),
                   steps[i] > 0 ? "center anchors: odd grow and back keeps the origin"
                                : "center anchors: odd shrink and back keeps the origin");
        }

        // Nor may a run of 1 pt steps in one direction, as in a live or animated resize.
        start = [fitWin frame];
        for (int step = 1; step <= 11; step++) {
            [cw setConstant: baseW + step];
            [ch setConstant: baseH + step];
            [fitWin layoutIfNeeded];
        }
        NSRect grown = [fitWin frame];
        report(exact(NSWidth(grown), baseW + 11) && exact(NSHeight(grown), baseH + 11) &&
               fabs((double)(NSMidX(grown) - NSMidX(start))) <= 0.5 &&
               fabs((double)(NSMidY(grown) - NSMidY(start))) <= 0.5,
               "center anchors: 1 pt steps keep the center");

        // 7. Explicit Left + Top and NotAnAttribute + NotAnAttribute resize cleanly.
        NSRect beforeLT = [fitWin frame];
        [fitWin setAnchorAttribute: NSLayoutAttributeLeft forOrientation: NSLayoutConstraintOrientationHorizontal];
        [fitWin setAnchorAttribute: NSLayoutAttributeTop forOrientation: NSLayoutConstraintOrientationVertical];
        [cw setConstant: 280];
        [ch setConstant: 180];
        [fitWin layoutIfNeeded];
        NSRect afterLT = [fitWin frame];
        report(exact(NSWidth(afterLT), 280) && exact(NSHeight(afterLT), 180),
               "Left+Top fit resized window to 280x180");
        report(exact(NSMinX(afterLT), NSMinX(beforeLT)) && exact(NSMaxY(afterLT), NSMaxY(beforeLT)),
               "Left+Top anchors keep minX and maxY fixed");

        NSRect beforeNA = [fitWin frame];
        [fitWin setAnchorAttribute: NSLayoutAttributeNotAnAttribute forOrientation: NSLayoutConstraintOrientationHorizontal];
        [fitWin setAnchorAttribute: NSLayoutAttributeNotAnAttribute forOrientation: NSLayoutConstraintOrientationVertical];
        [cw setConstant: 220];
        [ch setConstant: 130];
        [fitWin layoutIfNeeded];
        NSRect afterNA = [fitWin frame];
        report(exact(NSWidth(afterNA), 220) && exact(NSHeight(afterNA), 130),
               "NotAnAttribute fit resized window to 220x130");
        report(exact(NSMinX(afterNA), NSMinX(beforeNA)) && exact(NSMaxY(afterNA), NSMaxY(beforeNA)),
               "NotAnAttribute falls back to minX and maxY");
        [fitWin release];

        // 8. RTL window: Leading pins maxX, Trailing pins minX, Left/Right remain physical.
        NSLayoutConstraint *rw = nil, *rh = nil;
        NSWindow *rtlWin = makeConstrainedWindow([AnchorRTLWindow class], NSMakeRect(200, 200, 200, 100),
                                                 NSWindowStyleMaskBorderless, &rw, &rh);
        [rtlWin layoutIfNeeded];
        NSRect rtlBefore = [rtlWin frame];
        [rw setConstant: 260];
        [rtlWin layoutIfNeeded];
        NSRect rtlLead = [rtlWin frame];
        report(exact(NSWidth(rtlLead), 260) && exact(NSMaxX(rtlLead), NSMaxX(rtlBefore)),
               "RTL Leading anchor keeps maxX fixed");

        [rtlWin setAnchorAttribute: NSLayoutAttributeTrailing forOrientation: NSLayoutConstraintOrientationHorizontal];
        [rw setConstant: 220];
        [rtlWin layoutIfNeeded];
        NSRect rtlTrail = [rtlWin frame];
        report(exact(NSWidth(rtlTrail), 220) && exact(NSMinX(rtlTrail), NSMinX(rtlLead)),
               "RTL Trailing anchor keeps minX fixed");

        [rtlWin setAnchorAttribute: NSLayoutAttributeLeft forOrientation: NSLayoutConstraintOrientationHorizontal];
        [rw setConstant: 250];
        [rtlWin layoutIfNeeded];
        NSRect rtlLeft = [rtlWin frame];
        report(exact(NSWidth(rtlLeft), 250) && exact(NSMinX(rtlLeft), NSMinX(rtlTrail)),
               "RTL physical Left anchor still keeps minX fixed");

        [rtlWin setAnchorAttribute: NSLayoutAttributeRight forOrientation: NSLayoutConstraintOrientationHorizontal];
        [rw setConstant: 210];
        [rtlWin layoutIfNeeded];
        NSRect rtlRight = [rtlWin frame];
        report(exact(NSWidth(rtlRight), 210) && exact(NSMaxX(rtlRight), NSMaxX(rtlLeft)),
               "RTL physical Right anchor still keeps maxX fixed");
        [rtlWin release];

        // 9. Titled window chrome preserves Top and Bottom frame edges across content resize.
        NSLayoutConstraint *tw = nil, *th = nil;
        NSWindow *titled = makeConstrainedWindow([NSWindow class], NSMakeRect(150, 150, 240, 140),
                                                 NSWindowStyleMaskTitled, &tw, &th);
        [titled layoutIfNeeded];
        NSRect tBefore = [titled frame];
        [th setConstant: 200];
        [titled layoutIfNeeded];
        NSRect tTop = [titled frame];
        report(exact(NSHeight([titled contentRectForFrameRect: tTop]), 200) &&
               exact(NSMaxY(tTop), NSMaxY(tBefore)),
               "titled window Top anchor keeps frame maxY fixed across content resize");

        [titled setAnchorAttribute: NSLayoutAttributeBottom forOrientation: NSLayoutConstraintOrientationVertical];
        [th setConstant: 160];
        [titled layoutIfNeeded];
        NSRect tBot = [titled frame];
        report(exact(NSHeight([titled contentRectForFrameRect: tBot]), 160) &&
               exact(NSMinY(tBot), NSMinY(tTop)),
               "titled window Bottom anchor keeps frame minY fixed across content resize");
        [titled release];
    }
    return fail;
}
