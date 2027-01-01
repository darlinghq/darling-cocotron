/*
 * Copyright (C) 2026 Darling Developers
 *
 * Tests -[NSWindow titlebarHandlesDoubleClickWhenTransparent] /
 * -setTitlebarHandlesDoubleClickWhenTransparent: and
 * -[NSViewController beginAppearanceTransition:] / -endAppearanceTransition.
 *
 * Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
 */
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface TrackingViewController : NSViewController {
    NSMutableArray *_events;
}
- (NSArray *) events;
@end

@implementation TrackingViewController

- (instancetype) initWithNibName: (NSString *) name bundle: (NSBundle *) bundle {
    if ((self = [super initWithNibName: name bundle: bundle]) != nil)
        _events = [[NSMutableArray alloc] init];
    return self;
}

- (void) dealloc {
    [_events release];
    [super dealloc];
}

- (NSArray *) events {
    return _events;
}

- (void) viewWillAppear {
    [_events addObject: @"willAppear"];
}

- (void) viewDidAppear {
    [_events addObject: @"didAppear"];
}

- (void) viewWillDisappear {
    [_events addObject: @"willDisappear"];
}

- (void) viewDidDisappear {
    [_events addObject: @"didDisappear"];
}

@end

int main(void)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSWindow *w = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                               styleMask: NSWindowStyleMaskTitled
                                                 backing: NSBackingStoreBuffered
                                                   defer: YES] autorelease];

    SEL getTitlebar = NSSelectorFromString(@"titlebarHandlesDoubleClickWhenTransparent");
    SEL setTitlebar = NSSelectorFromString(@"setTitlebarHandlesDoubleClickWhenTransparent:");
    if ([w respondsToSelector: getTitlebar] && [w respondsToSelector: setTitlebar]) {
        expect(!((BOOL (*)(id, SEL)) objc_msgSend)(w, getTitlebar), "titlebarHandlesDoubleClickWhenTransparent defaults to NO");
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(w, setTitlebar, YES);
        expect(((BOOL (*)(id, SEL)) objc_msgSend)(w, getTitlebar), "titlebarHandlesDoubleClickWhenTransparent reads back YES");
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(w, setTitlebar, NO);
        expect(!((BOOL (*)(id, SEL)) objc_msgSend)(w, getTitlebar), "titlebarHandlesDoubleClickWhenTransparent reads back NO");
    } else {
        expect(NO, "NSWindow responds to titlebarHandlesDoubleClickWhenTransparent accessors");
    }

    TrackingViewController *vc = [[[TrackingViewController alloc] initWithNibName: nil bundle: nil] autorelease];
    SEL beginSel = NSSelectorFromString(@"beginAppearanceTransition:");
    SEL endSel = NSSelectorFromString(@"endAppearanceTransition");
    if ([vc respondsToSelector: beginSel] && [vc respondsToSelector: endSel]) {
        // Unbalanced end is a no-op.
        ((void (*)(id, SEL)) objc_msgSend)(vc, endSel);
        expect([[vc events] count] == 0, "unbalanced endAppearanceTransition does not fire callbacks");

        // Redundant disappear from initial not-appeared state is a no-op.
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(vc, beginSel, NO);
        ((void (*)(id, SEL)) objc_msgSend)(vc, endSel);
        expect([[vc events] count] == 0, "redundant disappear from initial state is a no-op");

        // Appear: willAppear fires on begin, didAppear fires on end.
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(vc, beginSel, YES);
        expect([[vc events] isEqualToArray: [NSArray arrayWithObject: @"willAppear"]],
               "beginAppearanceTransition:YES fires viewWillAppear immediately");
        ((void (*)(id, SEL)) objc_msgSend)(vc, endSel);
        expect([[vc events] isEqualToArray: [NSArray arrayWithObjects: @"willAppear", @"didAppear", nil]],
               "endAppearanceTransition fires viewDidAppear after begin YES");

        // Second end and redundant appear while already appeared are no-ops.
        ((void (*)(id, SEL)) objc_msgSend)(vc, endSel);
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(vc, beginSel, YES);
        ((void (*)(id, SEL)) objc_msgSend)(vc, endSel);
        expect([[vc events] count] == 2, "redundant appear and extra end do not fire callbacks");

        // Disappear: willDisappear fires on begin, didDisappear fires on end.
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(vc, beginSel, NO);
        expect([[vc events] isEqualToArray: [NSArray arrayWithObjects: @"willAppear", @"didAppear", @"willDisappear", nil]],
               "beginAppearanceTransition:NO fires viewWillDisappear immediately");
        ((void (*)(id, SEL)) objc_msgSend)(vc, endSel);
        NSArray *expected = [NSArray arrayWithObjects: @"willAppear", @"didAppear", @"willDisappear", @"didDisappear", nil];
        expect([[vc events] isEqualToArray: expected], "endAppearanceTransition fires viewDidDisappear after begin NO");

        // Mid-transition cancellation: begin YES then begin NO before end fires only didDisappear on end.
        TrackingViewController *vc2 = [[[TrackingViewController alloc] initWithNibName: nil bundle: nil] autorelease];
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(vc2, beginSel, YES);
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(vc2, beginSel, NO);
        ((void (*)(id, SEL)) objc_msgSend)(vc2, endSel);
        NSArray *cancelled = [NSArray arrayWithObjects: @"willAppear", @"willDisappear", @"didDisappear", nil];
        expect([[vc2 events] isEqualToArray: cancelled], "mid-transition reversal fires didDisappear, not didAppear");

        // Duplicate begin before end still delivers viewDidAppear once on end.
        TrackingViewController *vc3 = [[[TrackingViewController alloc] initWithNibName: nil bundle: nil] autorelease];
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(vc3, beginSel, YES);
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(vc3, beginSel, YES);
        ((void (*)(id, SEL)) objc_msgSend)(vc3, endSel);
        NSArray *dupBegin = [NSArray arrayWithObjects: @"willAppear", @"didAppear", nil];
        expect([[vc3 events] isEqualToArray: dupBegin], "duplicate beginAppearanceTransition:YES still fires viewDidAppear on end");
    } else {
        expect(NO, "NSViewController responds to beginAppearanceTransition:/endAppearanceTransition");
    }

    [pool drain];
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
