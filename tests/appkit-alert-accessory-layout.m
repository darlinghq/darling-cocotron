// Regression test for NSAlert accessory view layout when presented as a sheet or laid out directly:
// - accessoryView with non-zero autoresizingMask (WidthSizable|MinYMargin, WidthSizable|HeightSizable)
//   must not be shifted/stretched by the initial 10x10 content view resize and must not shrink the sheet
//   when Auto Layout fits the window.
// - Auto Layout accessoryView (tamic=NO) and constraint-arranged NSStackView must run
//   updateConstraintsForSubtreeIfNeeded + fittingSize (guarding negative/NaN values), allowing tamic=NO
//   views to shrink from larger initial frames or widen the panel when wider than 290 pt.
// - setAccessoryView:nil must remove the previous accessory view from its superview.
// Build without ARC.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expectBool(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

@interface BadFittingView : NSView {
@public
    NSSize _fakeFitting;
}
@end

@implementation BadFittingView
- (NSSize) fittingSize {
    return _fakeFitting;
}
@end

static NSTextField *makeTextField(NSString *placeholder) {
    NSTextField *tf = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 200, 22)];
    [tf setPlaceholderString: placeholder];
    [tf setEditable: YES];
    [tf setBordered: YES];
    [tf setBezeled: YES];
    return [tf autorelease];
}

static NSView *makeStackedTwoFields(NSRect frame, BOOL tamic, NSUInteger mask, CGFloat widthConstraint) {
    NSView *v = [[[NSView alloc] initWithFrame: frame] autorelease];
    [v setAutoresizingMask: mask];
    [v setTranslatesAutoresizingMaskIntoConstraints: tamic];
    NSTextField *f1 = makeTextField(@"Name");
    NSTextField *f2 = makeTextField(@"Email");
    [f1 setTranslatesAutoresizingMaskIntoConstraints: NO];
    [f2 setTranslatesAutoresizingMaskIntoConstraints: NO];
    [v addSubview: f1];
    [v addSubview: f2];
    NSMutableArray *cs = [NSMutableArray arrayWithObjects:
        [f1.topAnchor constraintEqualToAnchor: v.topAnchor constant: 4],
        [f1.leadingAnchor constraintEqualToAnchor: v.leadingAnchor constant: 4],
        [f1.trailingAnchor constraintEqualToAnchor: v.trailingAnchor constant: -4],
        [f2.topAnchor constraintEqualToAnchor: f1.bottomAnchor constant: 8],
        [f2.leadingAnchor constraintEqualToAnchor: v.leadingAnchor constant: 4],
        [f2.trailingAnchor constraintEqualToAnchor: v.trailingAnchor constant: -4],
        [f2.bottomAnchor constraintEqualToAnchor: v.bottomAnchor constant: -4],
        nil];
    if (widthConstraint > 0)
        [cs addObject: [v.widthAnchor constraintEqualToConstant: widthConstraint]];
    [NSLayoutConstraint activateConstraints: cs];
    return v;
}

static void checkLayout(const char *name, NSAlert *alert, NSView *accessory,
                        CGFloat expectedPanelW, CGFloat minAccW, CGFloat maxAccW,
                        CGFloat minAccH, CGFloat maxAccH) {
    NSWindow *sheet = [alert window];
    NSView *content = [sheet contentView];
    NSRect cbounds = [content bounds];
    NSRect acc = [accessory frame];
    CGFloat minInfoY = 1e9;
    CGFloat maxBtnY = 0;
    BOOL buttonsInside = YES;
    int infoCount = 0;
    int btnCount = 0;
    for (NSView *sv in [content subviews]) {
        if (sv == accessory)
            continue;
        if ([sv isKindOfClass: [NSTextField class]]) {
            minInfoY = MIN(minInfoY, NSMinY([sv frame]));
            infoCount++;
        }
        if ([sv isKindOfClass: [NSButton class]]) {
            NSRect bf = [sv frame];
            maxBtnY = MAX(maxBtnY, NSMaxY(bf));
            btnCount++;
            if (!NSContainsRect(cbounds, bf))
                buttonsInside = NO;
        }
    }

    char msg[256];
    snprintf(msg, sizeof(msg), "%s: content width == %.1f (got %.1f)", name, expectedPanelW, cbounds.size.width);
    expectBool(fabs(cbounds.size.width - expectedPanelW) < 0.5, msg);

    snprintf(msg, sizeof(msg), "%s: found alert text fields (got %d)", name, infoCount);
    expectBool(infoCount == 2, msg);

    snprintf(msg, sizeof(msg), "%s: accessory minX == 104 (got %.1f)", name, NSMinX(acc));
    expectBool(fabs(NSMinX(acc) - 104.0) < 0.5, msg);

    snprintf(msg, sizeof(msg), "%s: accessory width in [%.1f, %.1f] (got %.1f)",
             name, minAccW, maxAccW, acc.size.width);
    expectBool(acc.size.width >= minAccW && acc.size.width <= maxAccW, msg);

    snprintf(msg, sizeof(msg), "%s: accessory height in [%.1f, %.1f] (got %.1f)",
             name, minAccH, maxAccH, acc.size.height);
    expectBool(acc.size.height >= minAccH && acc.size.height <= maxAccH, msg);

    snprintf(msg, sizeof(msg), "%s: accessory inside contentView (maxX=%.1f maxY=%.1f in %.1fx%.1f)",
             name, NSMaxX(acc), NSMaxY(acc), cbounds.size.width, cbounds.size.height);
    expectBool(NSContainsRect(cbounds, acc), msg);

    snprintf(msg, sizeof(msg), "%s: accessory below informative text (acc maxY=%.1f <= info minY=%.1f)",
             name, NSMaxY(acc), minInfoY);
    expectBool(NSMaxY(acc) <= minInfoY, msg);

    snprintf(msg, sizeof(msg), "%s: accessory above buttons (acc minY=%.1f >= btn maxY=%.1f)",
             name, NSMinY(acc), maxBtnY);
    expectBool(NSMinY(acc) >= maxBtnY, msg);

    snprintf(msg, sizeof(msg), "%s: all %d buttons inside contentView", name, btnCount);
    expectBool(btnCount == 2 && buttonsInside, msg);
}

static NSAlert *makeAlertWithAccessory(NSView *accessory) {
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText: @"Provide Author Information for Git Repositories"];
    [alert setInformativeText: @"This will be used for all commits you make with source control. You can edit this information later in Settings."];
    [alert addButtonWithTitle: @"OK"];
    [alert addButtonWithTitle: @"Cancel"];
    [alert setAccessoryView: accessory];
    return alert;
}

static void checkSheetPattern(const char *name, NSWindow *parent, NSView *accessory,
                              CGFloat expectedPanelW, CGFloat minAccW, CGFloat maxAccW,
                              CGFloat minAccH, CGFloat maxAccH) {
    NSAlert *alert = makeAlertWithAccessory(accessory);
    [alert beginSheetModalForWindow: parent completionHandler: ^(NSModalResponse r) {
        (void)r;
    }];
    NSWindow *sheet = [alert window];
    [sheet display];
    [sheet layoutIfNeeded];
    checkLayout(name, alert, accessory, expectedPanelW, minAccW, maxAccW, minAccH, maxAccH);
    [NSApp endSheet: sheet returnCode: NSAlertFirstButtonReturn];
    [sheet close];
    [alert release];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *parent = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 800, 600)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];

        checkSheetPattern("A1 WidthSizable|MinYMargin w==240", parent,
                          makeStackedTwoFields(NSMakeRect(0, 0, 240, 60), YES,
                                               NSViewWidthSizable | NSViewMinYMargin, 240),
                          420, 239, 241, 56, 62);
        checkSheetPattern("A2 WidthSizable|HeightSizable w==240", parent,
                          makeStackedTwoFields(NSMakeRect(0, 0, 240, 60), YES,
                                               NSViewWidthSizable | NSViewHeightSizable, 240),
                          420, 239, 241, 56, 62);
        checkSheetPattern("A3 WidthSizable|MinYMargin no w constraint", parent,
                          makeStackedTwoFields(NSMakeRect(0, 0, 240, 60), YES,
                                               NSViewWidthSizable | NSViewMinYMargin, 0),
                          420, 239, 241, 56, 62);
        checkSheetPattern("B tamic=NO NSZeroRect w==240", parent,
                          makeStackedTwoFields(NSZeroRect, NO, 0, 240),
                          420, 239, 241, 56, 62);
        checkSheetPattern("B2 tamic=NO shrinks from 500x120 to w==240", parent,
                          makeStackedTwoFields(NSMakeRect(0, 0, 500, 120), NO, 0, 240),
                          420, 239, 241, 56, 62);
        checkSheetPattern("B3 tamic=NO widens panel for w==360", parent,
                          makeStackedTwoFields(NSZeroRect, NO, 0, 360),
                          104 + 360 + 26, 359, 361, 56, 62);

        // Frame-arranged NSStackView.
        NSStackView *stackFrame = [NSStackView stackViewWithViews: @[makeTextField(@"Name"), makeTextField(@"Email")]];
        [stackFrame setOrientation: NSUserInterfaceLayoutOrientationVertical];
        checkSheetPattern("C1 NSStackView frame-arranged", parent, stackFrame,
                          420, 198, 204, 46, 56);

        // Constraint-arranged NSStackView (tamic=NO triggers _constraintArrangementIsActive).
        // Editable NSTextFields have intrinsic width NSViewNoIntrinsicMetric, so activate width constraints.
        NSTextField *cf1 = makeTextField(@"Name");
        NSTextField *cf2 = makeTextField(@"Email");
        [cf1 setTranslatesAutoresizingMaskIntoConstraints: NO];
        [cf2 setTranslatesAutoresizingMaskIntoConstraints: NO];
        [[cf1.widthAnchor constraintEqualToConstant: 200] setActive: YES];
        [[cf2.widthAnchor constraintEqualToConstant: 200] setActive: YES];
        NSStackView *stackConstraint = [NSStackView stackViewWithViews: @[cf1, cf2]];
        [stackConstraint setOrientation: NSUserInterfaceLayoutOrientationVertical];
        [stackConstraint setTranslatesAutoresizingMaskIntoConstraints: NO];
        checkSheetPattern("C2 NSStackView constraint-arranged", parent, stackConstraint,
                          420, 190, 210, 46, 60);

        // Direct -layout without beginSheetModalForWindow:.
        NSView *directAcc = makeStackedTwoFields(NSZeroRect, NO, 0, 240);
        NSAlert *directAlert = makeAlertWithAccessory(directAcc);
        [directAlert layout];
        checkLayout("Direct layout tamic=NO", directAlert, directAcc, 420, 239, 241, 56, 62);
        [directAlert release];

        // Negative and NaN fittingSize values must be ignored safely.
        BadFittingView *bad = [[[BadFittingView alloc] initWithFrame: NSZeroRect] autorelease];
        bad->_fakeFitting = NSMakeSize(NAN, -50);
        NSAlert *badAlert = makeAlertWithAccessory(bad);
        [badAlert layout];
        NSRect badContent = [[badAlert window] contentRectForFrameRect: [[badAlert window] frame]];
        expectBool(isfinite(badContent.size.width) && fabs(badContent.size.width - 420.0) < 0.5,
                   "NaN/negative fittingSize keeps 420 width");
        expectBool(isfinite(badContent.size.height) && badContent.size.height > 100.0 &&
                   [bad frame].size.width == 0.0 && [bad frame].size.height == 0.0,
                   "NaN/negative fittingSize produces non-negative geometry");
        [badAlert release];

        // setAccessoryView:nil removes the previous view from its superview cleanly.
        NSAlert *nilAlert = [[NSAlert alloc] init];
        NSView *prev = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
        [nilAlert setAccessoryView: prev];
        [nilAlert setAccessoryView: nil];
        [nilAlert layout];
        expectBool([nilAlert accessoryView] == nil && [prev superview] == nil,
                   "setAccessoryView:nil clears and detaches previous accessory view");
        [nilAlert release];

        [parent close];
        [parent release];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
