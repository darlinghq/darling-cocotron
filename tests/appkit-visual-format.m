// Copyright (C) 2026 Lubos Dolezel
// Visual format language parsing and the constraint update/layout passes.
// Needs Foundation's NSLayoutConstraint implementation.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL: %s (line %d)\n", #cond, __LINE__); failures++; } } while (0)

@interface PassView : NSView { @public NSMutableArray *log; NSString *name; } @end
@implementation PassView
- (void) updateConstraints { [log addObject: [name stringByAppendingString: @" update"]]; [super updateConstraints]; }
- (void) layout { [log addObject: [name stringByAppendingString: @" layout"]]; [super layout]; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *superview = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
        NSView *a = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        NSView *b = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [superview addSubview: a];
        [superview addSubview: b];
        NSDictionary *views = @{ @"a": a, @"b": b };

        NSArray *cs = [NSLayoutConstraint constraintsWithVisualFormat: @"H:|-10-[a(50)]-8-[b]-12-|"
                                                              options: 0 metrics: nil views: views];
        CHECK([cs count] == 4);
        // QUIRK test (macOS 26.7.3): constraint order is a.leading, a.width, b.leading, super.trailing.
        NSLayoutConstraint *width = [cs objectAtIndex: 1];
        CHECK([width firstItem] == a && [width firstAttribute] == NSLayoutAttributeWidth);
        CHECK([width relation] == NSLayoutRelationEqual && [width secondItem] == nil && [width constant] == 50);
        NSLayoutConstraint *lead = [cs objectAtIndex: 0];
        CHECK([lead firstItem] == a && [lead firstAttribute] == NSLayoutAttributeLeading);
        CHECK([lead secondItem] == superview && [lead secondAttribute] == NSLayoutAttributeLeading && [lead constant] == 10);
        NSLayoutConstraint *gap = [cs objectAtIndex: 2];
        CHECK([gap firstItem] == b && [gap secondItem] == a && [gap constant] == 8);
        CHECK([gap firstAttribute] == NSLayoutAttributeLeading && [gap secondAttribute] == NSLayoutAttributeTrailing);
        NSLayoutConstraint *trail = [cs objectAtIndex: 3];
        CHECK([trail firstItem] == superview && [trail secondItem] == b && [trail constant] == 12);

        // Default spacing: 8 between views, 20 between a view and the superview.
        NSArray *ds = [NSLayoutConstraint constraintsWithVisualFormat: @"H:|-[a]-[b]-|"
                                                              options: 0 metrics: nil views: views];
        CHECK([ds count] == 3);
        CHECK([[ds objectAtIndex: 0] constant] == 20 && [[ds objectAtIndex: 1] constant] == 8 && [[ds objectAtIndex: 2] constant] == 20);
        NSArray *dv = [NSLayoutConstraint constraintsWithVisualFormat: @"V:|-[a]-[b]-|"
                                                              options: 0 metrics: nil views: views];
        CHECK([dv count] == 3);
        CHECK([[dv objectAtIndex: 0] constant] == 20 && [[dv objectAtIndex: 1] constant] == 8 && [[dv objectAtIndex: 2] constant] == 20);

        // Metrics, relations, priorities, vertical orientation and alignment
        NSArray *vs = [NSLayoutConstraint constraintsWithVisualFormat: @"V:[a(>=h@750)]-[b]"
                                                              options: NSLayoutFormatAlignAllLeft
                                                              metrics: @{ @"h": @30 } views: views];
        NSLayoutConstraint *height = [vs objectAtIndex: 0];
        CHECK([height firstAttribute] == NSLayoutAttributeHeight);
        CHECK([height relation] == NSLayoutRelationGreaterThanOrEqual && [height constant] == 30 && [height priority] == 750);
        BOOL aligned = NO;
        for (NSLayoutConstraint *c in vs)
            if ([c firstAttribute] == NSLayoutAttributeLeft && [c secondAttribute] == NSLayoutAttributeLeft) aligned = YES;
        CHECK(aligned);

        // QUIRK test (bare priority): without parentheses, as a number and as a metric, in every place of a spacing
        NSArray *ps = nil;
        @try { ps = [NSLayoutConstraint constraintsWithVisualFormat: @"H:|-3@700-[a]-4@low-[b]-0@999-|"
                                                            options: 0 metrics: @{ @"low": @250 } views: views]; }
        @catch (NSException *e) { printf("bare priority raised %s\n", [[e name] UTF8String]); }
        CHECK([ps count] == 3);
        if ([ps count] == 3) {
            NSLayoutConstraint *first = [ps objectAtIndex: 0], *middle = [ps objectAtIndex: 1], *last = [ps objectAtIndex: 2];
            CHECK([first firstItem] == a && [first constant] == 3 && [first priority] == 700);
            CHECK([middle firstItem] == b && [middle constant] == 4 && [middle priority] == 250);
            CHECK([last secondItem] == b && [last constant] == 0 && [last priority] == 999);
        }

        // QUIRK test (bare relation): one relation without parentheses, also before a metric, a sign and a priority;
        // expected values observed on macOS 26.7.3 and 10.14.4
        NSArray *rs = nil;
        @try { rs = [NSLayoutConstraint constraintsWithVisualFormat: @"H:|->=8-[a]-<=low@600-[b]-==-3-|"
                                                            options: 0 metrics: @{ @"low": @250 } views: views]; }
        @catch (NSException *e) { printf("bare relation raised %s\n", [[e name] UTF8String]); }
        CHECK([rs count] == 3);
        if ([rs count] == 3) {
            NSLayoutConstraint *first = [rs objectAtIndex: 0], *middle = [rs objectAtIndex: 1], *last = [rs objectAtIndex: 2];
            CHECK([first firstItem] == a && [first relation] == NSLayoutRelationGreaterThanOrEqual && [first constant] == 8);
            CHECK([first secondItem] == superview && [first priority] == NSLayoutPriorityRequired);
            CHECK([middle firstItem] == b && [middle relation] == NSLayoutRelationLessThanOrEqual && [middle constant] == 250);
            CHECK([middle priority] == 600);
            CHECK([last firstItem] == superview && [last relation] == NSLayoutRelationEqual && [last constant] == -3);
        }
        for (NSString *bad in @[ @"H:[a]->=8,<=20-[b]", @"H:[a]->8-[b]", @"H:[a]-=8-[b]", @"H:[a]->=b-[b]", @"H:[a]->=8[b]", @"H:[a]--8-[b]" ]) {
            BOOL threw = NO;
            @try { [NSLayoutConstraint constraintsWithVisualFormat: bad options: 0 metrics: nil views: views]; }
            @catch (NSException *e) { threw = [[e name] isEqualToString: NSInvalidArgumentException]; }
            if (!threw) printf("accepted %s\n", [bad UTF8String]);
            CHECK(threw);
        }

        // Malformed formats and unknown names raise
        BOOL raised = NO;
        @try { [NSLayoutConstraint constraintsWithVisualFormat: @"H:[nope]" options: 0 metrics: nil views: views]; }
        @catch (NSException *e) { raised = [[e name] isEqualToString: NSInvalidArgumentException]; }
        CHECK(raised);
        raised = NO;
        @try { [NSLayoutConstraint constraintsWithVisualFormat: @"H:[a" options: 0 metrics: nil views: views]; }
        @catch (NSException *e) { raised = [[e name] isEqualToString: NSInvalidArgumentException]; }
        CHECK(raised);

        // What macOS 26.7.3 and 10.14.4 accept and reject, in parentheses and without them
        ps = nil;
        @try { ps = [NSLayoutConstraint constraintsWithVisualFormat: @"H:[a]-4@1000-[b]-4@0.5-[a]"
                                                            options: 0 metrics: nil views: views]; }
        @catch (NSException *e) { printf("priority limits raised %s\n", [[e name] UTF8String]); }
        CHECK([ps count] == 2 && [(NSLayoutConstraint *) [ps objectAtIndex: 0] priority] == 1000 &&
              [(NSLayoutConstraint *) [ps objectAtIndex: 1] priority] == 0.5);

        for (NSString *format in @[ @"H:[a]-4@-[b]", @"H:[a]-4@0-[b]", @"H:[a]-4@1001-[b]", @"H:[a]-4@-5-[b]",
                                    @"H:[a]-(4@0)-[b]", @"H:[a]-(4@1001)-[b]", @"H:[a(==50)]-4@nope-[b]" ]) {
            raised = NO;
            @try { [NSLayoutConstraint constraintsWithVisualFormat: format options: 0 metrics: nil views: views]; }
            @catch (NSException *e) { raised = [[e name] isEqualToString: NSInvalidArgumentException]; }
            CHECK(raised);
        }

        // Update and layout passes: constraint updates for the whole subtree, subviews first,
        // then layout from the superview down.
        NSMutableArray *log = [NSMutableArray array];
        PassView *parent = [[[PassView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        PassView *child = [[[PassView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
        parent->log = child->log = log; parent->name = @"parent"; child->name = @"child";
        [parent addSubview: child];
        [parent setNeedsUpdateConstraints: YES];
        [child setNeedsUpdateConstraints: YES];
        [parent layoutSubtreeIfNeeded];
        NSArray *expected = @[@"child update", @"parent update", @"parent layout", @"child layout"];
        CHECK([log isEqualToArray: expected]);
        CHECK(![parent needsUpdateConstraints] && ![parent needsLayout] && ![child needsLayout]);
        [log removeAllObjects];
        [parent layoutSubtreeIfNeeded];
        CHECK([log count] == 0);
    }
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures ? 1 : 0;
}
