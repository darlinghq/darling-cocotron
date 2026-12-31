// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Licensed under the MIT license, the same as the rest of this project.
//
// Verifies two Auto Layout contracts used by Mail's compose header rows:
//   1. NSStackView honors huggingPriorityForOrientation: on its cross axis (e.g. a vertical stack
//      with horizontal hugging 1000 stretches arranged rows to the stack width, rather than keeping
//      them at SizingPriority 249 where an inner gravity-area gap of 249.5 shrinks and centers them).
//   2. An NSControl subclass with no NSCell ([self cell] == nil) reports NSViewNoIntrinsicMetric
//      instead of {0, 0}, so Auto Layout does not collapse it to 0x0.
// Prints PASS/FAIL lines and exits non-zero on failure.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

@interface CelllessControl : NSControl
@end

@implementation CelllessControl
+ (Class) cellClass {
    return Nil;
}
@end

@interface FixedIntrinsicView : NSView {
    NSSize _size;
}
- (instancetype) initWithIntrinsicSize: (NSSize) size;
@end

@implementation FixedIntrinsicView
- (instancetype) initWithIntrinsicSize: (NSSize) size {
    if ((self = [super initWithFrame: NSMakeRect(0, 0, size.width, size.height)]) != nil)
        _size = size;
    return self;
}
- (NSSize) intrinsicContentSize {
    return _size;
}
@end

static NSWindow *windowWithContent(NSView *content, CGFloat w, CGFloat h) {
    NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, w, h)
                                                styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered
                                                    defer: NO];
    [win setReleasedWhenClosed: NO];
    [win setContentView: content];
    [win layoutIfNeeded];
    return win;
}

static NSStackView *pinnedStackIn(NSView *host, NSUserInterfaceLayoutOrientation orientation) {
    NSStackView *stack = [[[NSStackView alloc] initWithFrame: NSZeroRect] autorelease];
    [stack setOrientation: orientation];
    [stack setDistribution: NSStackViewDistributionGravityAreas];
    [stack setSpacing: 0];
    [stack setTranslatesAutoresizingMaskIntoConstraints: NO];
    [host addSubview: stack];
    [NSLayoutConstraint activateConstraints: @[
        [[stack topAnchor] constraintEqualToAnchor: [host topAnchor]],
        [[stack leadingAnchor] constraintEqualToAnchor: [host leadingAnchor]],
        [[stack trailingAnchor] constraintEqualToAnchor: [host trailingAnchor]],
        [[stack bottomAnchor] constraintEqualToAnchor: [host bottomAnchor]],
    ]];
    return stack;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. Cell-less NSControl returns NSViewNoIntrinsicMetric, not {0, 0}.
        CelllessControl *cellless = [[[CelllessControl alloc] initWithFrame: NSZeroRect] autorelease];
        NSSize ics = [cellless intrinsicContentSize];
        expect([cellless cell] == nil, @"cell-less NSControl has nil cell");
        expect(ics.width == NSViewNoIntrinsicMetric && ics.height == NSViewNoIntrinsicMetric,
               [NSString stringWithFormat: @"cell-less NSControl intrinsicContentSize is (-1,-1), got (%g,%g)",
                                           ics.width, ics.height]);

        // Negative control: normal cell-backed NSButton still reports positive cellSize.
        NSButton *btn = [NSButton buttonWithTitle: @"Send" target: nil action: NULL];
        NSSize btnIcs = [btn intrinsicContentSize];
        expect(btnIcs.width > 0 && btnIcs.height > 0,
               [NSString stringWithFormat: @"cell-backed NSButton intrinsicContentSize is positive (%g,%g)",
                                           btnIcs.width, btnIcs.height]);

        // 2. Vertical NSStackView with cross-axis hugging 1000 stretches a gravity-areas row and a cell-less control row.
        NSView *host = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        NSStackView *outer = pinnedStackIn(host, NSUserInterfaceLayoutOrientationVertical);
        [outer setAlignment: NSLayoutAttributeCenterX];
        [outer setHuggingPriority: NSLayoutPriorityRequired forOrientation: NSLayoutConstraintOrientationHorizontal];
        [outer setHuggingPriority: NSLayoutPriorityRequired forOrientation: NSLayoutConstraintOrientationVertical];

        // Row A: label + cell-less NSControl (mirrors Mail's To:/Cc: ComposeHeaderRowView + MUIAddressField).
        NSView *toRow = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [toRow setTranslatesAutoresizingMaskIntoConstraints: NO];
        FixedIntrinsicView *toLabel = [[[FixedIntrinsicView alloc] initWithIntrinsicSize: NSMakeSize(24, 16)] autorelease];
        [toLabel setTranslatesAutoresizingMaskIntoConstraints: NO];
        CelllessControl *addrField = [[[CelllessControl alloc] initWithFrame: NSZeroRect] autorelease];
        [addrField setTranslatesAutoresizingMaskIntoConstraints: NO];
        [addrField setContentHuggingPriority: NSLayoutPriorityRequired forOrientation: NSLayoutConstraintOrientationVertical];
        [toRow addSubview: toLabel];
        [toRow addSubview: addrField];
        NSLayoutConstraint *minH = [[toRow heightAnchor] constraintGreaterThanOrEqualToConstant: 33];
        [minH setPriority: 999];
        NSLayoutConstraint *addrBottom = [[toRow bottomAnchor] constraintEqualToAnchor: [addrField bottomAnchor] constant: 3];
        [addrBottom setPriority: 750];
        [NSLayoutConstraint activateConstraints: @[
            minH,
            [[toLabel leadingAnchor] constraintEqualToAnchor: [toRow leadingAnchor] constant: 24],
            [[toLabel topAnchor] constraintEqualToAnchor: [toRow topAnchor] constant: 7],
            [[addrField leadingAnchor] constraintEqualToAnchor: [toLabel trailingAnchor] constant: 5],
            [[toRow trailingAnchor] constraintEqualToAnchor: [addrField trailingAnchor]],
            [[addrField topAnchor] constraintEqualToAnchor: [toRow topAnchor] constant: 6],
            addrBottom,
        ]];

        // Row B: inner horizontal GravityAreas stack with leading + trailing views (mirrors Mail's From:/Signature: row).
        NSView *fromRow = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [fromRow setTranslatesAutoresizingMaskIntoConstraints: NO];
        NSStackView *inner = pinnedStackIn(fromRow, NSUserInterfaceLayoutOrientationHorizontal);
        [inner setSpacing: 4];
        [inner setEdgeInsets: NSEdgeInsetsMake(0, 24, 2, 24)];
        [inner setHuggingPriority: 249 forOrientation: NSLayoutConstraintOrientationHorizontal];
        [inner setHuggingPriority: 249 forOrientation: NSLayoutConstraintOrientationVertical];
        FixedIntrinsicView *fromLbl = [[[FixedIntrinsicView alloc] initWithIntrinsicSize: NSMakeSize(40, 16)] autorelease];
        FixedIntrinsicView *fromPop = [[[FixedIntrinsicView alloc] initWithIntrinsicSize: NSMakeSize(100, 22)] autorelease];
        FixedIntrinsicView *sigLbl = [[[FixedIntrinsicView alloc] initWithIntrinsicSize: NSMakeSize(66, 16)] autorelease];
        FixedIntrinsicView *sigPop = [[[FixedIntrinsicView alloc] initWithIntrinsicSize: NSMakeSize(124, 22)] autorelease];
        [inner addView: fromLbl inGravity: NSStackViewGravityLeading];
        [inner addView: fromPop inGravity: NSStackViewGravityLeading];
        [inner addView: sigLbl inGravity: NSStackViewGravityTrailing];
        [inner addView: sigPop inGravity: NSStackViewGravityTrailing];
        [[fromRow heightAnchor] constraintEqualToConstant: 33].active = YES;

        // Trailing body view (mirrors Mail's _ComposeBodyView in NSStackViewGravityTrailing).
        NSView *body = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [body setTranslatesAutoresizingMaskIntoConstraints: NO];

        [outer addView: toRow inGravity: NSStackViewGravityLeading];
        [outer addView: fromRow inGravity: NSStackViewGravityLeading];
        [outer addView: body inGravity: NSStackViewGravityTrailing];

        NSWindow *win = windowWithContent(host, 636, 300);

        expect(fabs(NSMinX([toRow frame])) < 1 && fabs(NSWidth([toRow frame]) - 636) < 1 &&
                       fabs(NSHeight([toRow frame]) - 33) < 1,
               [NSString stringWithFormat: @"To row fills full stack width (636x33), got %@", NSStringFromRect([toRow frame])]);
        expect(fabs(NSWidth([addrField frame]) - (636 - 24 - 24 - 5)) < 1 && fabs(NSHeight([addrField frame]) - 24) < 1,
               [NSString stringWithFormat: @"cell-less control fills remaining row (583x24), got %@", NSStringFromRect([addrField frame])]);
        expect(fabs(NSMinX([fromRow frame])) < 1 && fabs(NSWidth([fromRow frame]) - 636) < 1,
               [NSString stringWithFormat: @"From/Signature row fills full stack width 636, got %@", NSStringFromRect([fromRow frame])]);
        expect(fabs(NSMinX([fromLbl frame]) - 24) < 1 && fabs(NSMaxX([sigPop frame]) - (636 - 24)) < 1,
               [NSString stringWithFormat: @"From stays leading and Signature pins trailing: from=%@ sig=%@",
                                           NSStringFromRect([fromLbl frame]), NSStringFromRect([sigPop frame])]);

        // 3. Dynamic transitions: 1000 -> 250 shrinks fromRow, 250 -> 1000 restores full width,
        // and 0/NaN do not throw.
        [outer setHuggingPriority: NSLayoutPriorityDefaultLow forOrientation: NSLayoutConstraintOrientationHorizontal];
        [win layoutIfNeeded];
        expect(NSWidth([fromRow frame]) < 450,
               [NSString stringWithFormat: @"lowering horizontal hugging to 250 restores default shrinking: %@",
                                           NSStringFromRect([fromRow frame])]);

        [outer setHuggingPriority: NSLayoutPriorityRequired forOrientation: NSLayoutConstraintOrientationHorizontal];
        [win layoutIfNeeded];
        expect(fabs(NSWidth([fromRow frame]) - 636) < 1,
               [NSString stringWithFormat: @"raising horizontal hugging back to 1000 stretches fromRow to 636: %@",
                                           NSStringFromRect([fromRow frame])]);

        [outer setHuggingPriority: 0 forOrientation: NSLayoutConstraintOrientationHorizontal];
        [win layoutIfNeeded];
        expect(NSWidth([fromRow frame]) >= 389 && NSWidth([fromRow frame]) < 450,
               [NSString stringWithFormat: @"cross-axis hugging 0 stops stretching and keeps layout valid: %@",
                                           NSStringFromRect([fromRow frame])]);

        [outer setHuggingPriority: NSLayoutPriorityRequired forOrientation: NSLayoutConstraintOrientationHorizontal];
        [win layoutIfNeeded];
        [outer setHuggingPriority: NAN forOrientation: NSLayoutConstraintOrientationHorizontal];
        [win layoutIfNeeded];
        expect(NSWidth([fromRow frame]) >= 389 && NSWidth([fromRow frame]) < 450,
               [NSString stringWithFormat: @"cross-axis hugging NaN from 1000 stops stretching and keeps layout valid: %@",
                                           NSStringFromRect([fromRow frame])]);

        // 4. Required fixed-width child inside a fixed-width stack with hugging 1000 stays 100 wide
        // without unsatisfiable constraints, centered under CenterX and pinned at x=0 under Leading.
        // With a hugging priority of 0 and leading alignment a view with no intrinsic size stays as wide as the stack.
        NSView *zeroHost = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        NSStackView *zeroStack = pinnedStackIn(zeroHost, NSUserInterfaceLayoutOrientationVertical);
        [zeroStack setAlignment: NSLayoutAttributeLeading];
        [zeroStack setHuggingPriority: 0 forOrientation: NSLayoutConstraintOrientationHorizontal];
        NSView *plain = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [plain setTranslatesAutoresizingMaskIntoConstraints: NO];
        [[plain heightAnchor] constraintEqualToConstant: 30].active = YES;
        [zeroStack addView: plain inGravity: NSStackViewGravityLeading];
        NSWindow *zeroWin = windowWithContent(zeroHost, 600, 120);
        expect(fabs(NSWidth([plain frame]) - 600) < 1,
               [NSString stringWithFormat: @"hugging 0 with leading alignment keeps a plain view 600 wide: %@",
                                           NSStringFromRect([plain frame])]);
        [zeroWin close];
        [zeroWin release];

        NSView *fixedHost = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        NSStackView *fixedStack = pinnedStackIn(fixedHost, NSUserInterfaceLayoutOrientationVertical);
        [[fixedStack widthAnchor] constraintEqualToConstant: 636].active = YES;
        [fixedStack setAlignment: NSLayoutAttributeCenterX];
        [fixedStack setHuggingPriority: NSLayoutPriorityRequired forOrientation: NSLayoutConstraintOrientationHorizontal];
        FixedIntrinsicView *fixedChild = [[[FixedIntrinsicView alloc] initWithIntrinsicSize: NSMakeSize(100, 20)] autorelease];
        [fixedChild setTranslatesAutoresizingMaskIntoConstraints: NO];
        [[fixedChild widthAnchor] constraintEqualToConstant: 100].active = YES;
        [fixedStack addView: fixedChild inGravity: NSStackViewGravityLeading];
        NSWindow *fixedWin = windowWithContent(fixedHost, 636, 120);
        expect(fabs(NSWidth([fixedChild frame]) - 100) < 1 && fabs(NSMinX([fixedChild frame]) - 268) < 1,
               [NSString stringWithFormat: @"required fixed-width child stays 100 wide and centered: %@",
                                           NSStringFromRect([fixedChild frame])]);
        [fixedStack setAlignment: NSLayoutAttributeLeading];
        [fixedWin layoutIfNeeded];
        expect(fabs(NSWidth([fixedChild frame]) - 100) < 1 && fabs(NSMinX([fixedChild frame])) < 1,
               [NSString stringWithFormat: @"Leading alignment with hugging 1000 pins fixedChild at x=0: %@",
                                           NSStringFromRect([fixedChild frame])]);
        [fixedWin close];
        [fixedWin release];

        // 5. Horizontal NSStackView with vertical hugging 1000 stretches a child vertically.
        NSView *hHost = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        NSStackView *hStack = pinnedStackIn(hHost, NSUserInterfaceLayoutOrientationHorizontal);
        [hStack setHuggingPriority: NSLayoutPriorityRequired forOrientation: NSLayoutConstraintOrientationVertical];
        FixedIntrinsicView *vBox = [[[FixedIntrinsicView alloc] initWithIntrinsicSize: NSMakeSize(50, 20)] autorelease];
        [hStack addView: vBox inGravity: NSStackViewGravityLeading];
        NSWindow *hWin = windowWithContent(hHost, 300, 120);
        expect(fabs(NSHeight([vBox frame]) - 120) < 1,
               [NSString stringWithFormat: @"horizontal stack with vertical hugging 1000 stretches child to 120: %@",
                                           NSStringFromRect([vBox frame])]);

        [hWin close];
        [hWin release];
        [win close];
        [win release];
    }

    if (failures) {
        printf("FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS appkit-stack-view-cross-hugging-and-control-intrinsic\n");
    return 0;
}
