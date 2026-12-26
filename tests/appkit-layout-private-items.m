// Copyright (C) 2026 Lubos Dolezel
//
// A view can lay out with layout items it keeps to itself, as NSGridView does on macOS: a private guide not listed by
// -layoutGuides, constraints it does not list in -constraints, and listed constraints whose public first item is nil
// (or the view) with attribute 0 while the engine solves a private guide's edge. The shapes are those of macOS's grid
// constraints (black-box Mac probe X57, macOS 26.1); the hooks are Darling-internal API, so this test has no Mac run.
#import <AppKit/AppKit.h>
#import <AppKit/NSLayoutGuide.h>
#import "../CoreAutoLayout/NSLayoutConstraintInternal.h"
#import "../AppKit/NSViewLayoutInternal.h"
#include <math.h>
#include <stdio.h>

static int failures;
// Calls to a view's -_layoutEngineConstraints made while it is being freed, when its state may already be gone.
static int lookupsWhileDeallocating;

static void expect(BOOL ok, const char *what) {
    printf("check: %s\n", what);
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static void expectRect(NSRect r, double x, double y, double w, double h, const char *what) {
    printf("check: %s\n", what);
    if (fabs(r.origin.x - x) > .01 || fabs(r.origin.y - y) > .01 ||
        fabs(r.size.width - w) > .01 || fabs(r.size.height - h) > .01) {
        fprintf(stderr, "FAIL: %s: got (%g,%g,%g,%g), expected (%g,%g,%g,%g)\n", what,
                r.origin.x, r.origin.y, r.size.width, r.size.height, x, y, w, h);
        failures++;
    }
}

// Rebuilds its private constraints in -updateConstraints, as a grid does: the old ones are detached by the view
// itself (-removeConstraint: ignores constraints -constraints does not list), then new ones are attached.
@interface PrivateItemsView : NSView {
@public
    NSLayoutGuide *guide;
    NSMutableArray *invisible;
    CGFloat inset;
    NSUInteger rebuilds;
    BOOL deallocating;
}
@end

@implementation PrivateItemsView
- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame])) {
        guide = [[NSLayoutGuide alloc] init];
        [guide setOwningView: self];
        invisible = [[NSMutableArray alloc] init];
        inset = 5;
    }
    return self;
}
- (void) detachInvisible {
    for (NSLayoutConstraint *c in invisible)
        [c _detachFromOwner: self];
    [invisible removeAllObjects];
}
// Releases its state before NSView -dealloc deactivates the listed constraints, as subclasses do; PASS is printed
// only after the pool that frees the view is drained.
- (void) dealloc {
    deallocating = YES;
    [self detachInvisible];
    [invisible release];
    [guide release];
    [super dealloc];
}
- (BOOL) isFlipped { return YES; }
- (NSArray *) _layoutEngineGuides { return @[ guide ]; }
- (NSArray *) _layoutEngineConstraints {
    if (deallocating) {
        lookupsWhileDeallocating++;
        return [NSArray array];
    }
    return [[invisible copy] autorelease];
}
- (void) updateConstraints {
    [self detachInvisible];
    [invisible addObjectsFromArray: @[
        [[guide leadingAnchor] constraintEqualToAnchor: [self leadingAnchor] constant: inset],
        [[guide topAnchor] constraintEqualToAnchor: [self topAnchor] constant: inset],
        [[guide widthAnchor] constraintEqualToConstant: 60],
        [[guide heightAnchor] constraintEqualToConstant: 30] ]];
    for (NSLayoutConstraint *c in invisible)
        [c _attachToOwner: self];
    rebuilds++;
    [super updateConstraints];
}
@end

// A private guide that counts its frees, so a constraint dropping it shows without reading freed memory.
static int guidesFreed;

@interface CountedGuide : NSLayoutGuide
@end
@implementation CountedGuide
- (void) dealloc {
    guidesFreed++;
    [super dealloc];
}
@end

static BOOL layOut(NSView *root, const char *what) {
    @try {
        [root setNeedsUpdateConstraints: YES];
        [root layoutSubtreeIfNeeded];
        return YES;
    } @catch (NSException *e) {
        fprintf(stderr, "FAIL: %s: layout raised %s: %s\n", what, [[e name] UTF8String], [[e reason] UTF8String]);
        failures++;
        return NO;
    }
}

static BOOL allActive(NSArray *constraints, BOOL active) {
    for (NSLayoutConstraint *c in constraints)
        if ([c isActive] != active)
            return NO;
    return [constraints count] > 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        PrivateItemsView *grid = [[[PrivateItemsView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        NSView *cell = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [cell setTranslatesAutoresizingMaskIntoConstraints: NO];
        [grid addSubview: cell];
        [NSLayoutConstraint activateConstraints: @[
            [[cell widthAnchor] constraintEqualToConstant: 10],
            [[cell heightAnchor] constraintEqualToConstant: 10] ]];

        // X57 shapes: a line end is "nil.0", a non-first line start is "grid.0".
        NSLayoutConstraint *nilItem = [[[NSLayoutConstraint alloc] _initWithItem: nil attribute: NSLayoutAttributeNotAnAttribute
            relatedBy: NSLayoutRelationEqual toItem: cell attribute: NSLayoutAttributeLeading multiplier: 1 constant: 0
            solverItem: grid->guide solverAttribute: NSLayoutAttributeLeading] autorelease];
        NSLayoutConstraint *gridItem = [[[NSLayoutConstraint alloc] _initWithItem: grid attribute: NSLayoutAttributeNotAnAttribute
            relatedBy: NSLayoutRelationEqual toItem: cell attribute: NSLayoutAttributeTop multiplier: 1 constant: 0
            solverItem: grid->guide solverAttribute: NSLayoutAttributeTop] autorelease];
        [grid addConstraint: nilItem];
        [grid addConstraint: gridItem];
        expect([nilItem firstItem] == nil && [nilItem firstAttribute] == NSLayoutAttributeNotAnAttribute,
               "the public first item stays nil.0");
        expect([gridItem firstItem] == grid && [gridItem firstAttribute] == NSLayoutAttributeNotAnAttribute,
               "the public first item stays grid.0");

        // testNilItemConstraintSolves
        if (layOut(grid, "a nil.0 constraint solves")) {
            expectRect([grid->guide frame], 5, 5, 60, 30, "the private guide is solved");
            expectRect([cell frame], 5, 5, 10, 10, "nil.0 and grid.0 constraints place the cell at the guide");
        }

        // testPrivateGuideAndInvisibleConstraints
        expect([[grid layoutGuides] count] == 0, "the private guide is not in layoutGuides");
        expect([[grid constraints] count] == 2 && [[grid constraints] containsObject: nilItem] &&
               [[grid constraints] containsObject: gridItem], "constraints lists only the visible ones");
        NSArray *first = [grid _layoutEngineConstraints];
        expect(allActive(first, YES), "the invisible constraints are active");
        for (NSLayoutConstraint *c in first)
            expect(![[grid constraints] containsObject: c], "an invisible constraint is not in constraints");

        // testReactivateInvisibleConstraint: it stays out of -constraints and is solved once, frames unchanged.
        NSLayoutConstraint *width = [first objectAtIndex: 2];
        [width setActive: NO];
        expect(![width isActive], "a deactivated invisible constraint is inactive");
        [width setActive: YES];
        expect([width isActive], "a reactivated invisible constraint is active");
        expect(![[grid constraints] containsObject: width] && [[grid constraints] count] == 2,
               "a reactivated invisible constraint stays out of constraints");
        @try {
            [grid setNeedsLayout: YES];
            [grid layoutSubtreeIfNeeded];
            expectRect([grid->guide frame], 5, 5, 60, 30, "a reactivated invisible constraint solves as before");
            expectRect([cell frame], 5, 5, 10, 10, "the cell is unchanged after reactivating an invisible constraint");
        } @catch (NSException *e) {
            fprintf(stderr, "FAIL: layout after reactivating an invisible constraint raised %s\n", [[e name] UTF8String]);
            failures++;
        }

        // testDeactivateStopsIt, testRebuildLeavesNoStaleInvisibleConstraint
        [nilItem setActive: NO];
        expect(![nilItem isActive] && ![[grid constraints] containsObject: nilItem], "a deactivated nil.0 constraint is removed");
        grid->inset = 20;
        NSUInteger rebuildsBefore = grid->rebuilds;
        if (layOut(grid, "a rebuild")) {
            expect(grid->rebuilds > rebuildsBefore, "the update pass rebuilt the invisible constraints");
            expect(allActive(first, NO), "the rebuild leaves no stale invisible constraint active");
            NSArray *second = [grid _layoutEngineConstraints];
            expect([second count] == 4 && allActive(second, YES), "the rebuilt invisible constraints are active");
            expectRect([grid->guide frame], 20, 20, 60, 30, "the rebuilt invisible constraints move the guide");
            expect(fabs([cell frame].origin.y - 20) < .01, "grid.0 still places the cell");
            expect(fabs([cell frame].origin.x - 20) > .01, "the deactivated nil.0 constraint no longer places the cell");
        }

        // testReactivateNilItemConstraint
        @try {
            [nilItem setActive: YES];
        } @catch (NSException *e) {
            fprintf(stderr, "FAIL: reactivating a nil.0 constraint raised %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
            failures++;
        }
        NSUInteger listed = 0;
        for (NSLayoutConstraint *c in [grid constraints])
            listed += c == nilItem;
        expect([nilItem isActive] && listed == 1, "a reactivated nil.0 constraint is listed once by its owner");
        if (layOut(grid, "after reactivation"))
            expectRect([cell frame], 20, 20, 10, 10, "the reactivated nil.0 constraint places the cell again");

        // testSolverItemIsRetained: a kept or reactivated constraint can be the last holder of its private item, as
        // NSGridView's constraints are of a removed line's guide.
        NSView *owner = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        NSView *item = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        NSLayoutConstraint *kept;
        id dropped;

        [item setTranslatesAutoresizingMaskIntoConstraints: NO];
        [owner addSubview: item];
        @autoreleasepool {
            CountedGuide *guide = [[CountedGuide alloc] init];

            [guide setOwningView: owner];
            dropped = guide;
            kept = [[NSLayoutConstraint alloc] _initWithItem: nil attribute: NSLayoutAttributeNotAnAttribute
                                                   relatedBy: NSLayoutRelationEqual toItem: item attribute: NSLayoutAttributeLeading
                                                  multiplier: 1 constant: 0 solverItem: guide solverAttribute: NSLayoutAttributeLeading];
            [guide release];
        }
        expect(guidesFreed == 0, "the constraint keeps its private item alive after every other reference goes");
        expect([kept _solverItem] == dropped, "and still solves that same object");
        if (guidesFreed == 0) {
            @autoreleasepool {
                [kept setActive: YES];
                expect([kept isActive] && [[owner constraints] indexOfObjectIdenticalTo: kept] != NSNotFound,
                       "it activates on its private item's owning view");
                [kept setActive: NO];
            }
        }
        [kept release];
        expect(guidesFreed == 1, "freeing the constraint frees the private item");
    }
    expect(lookupsWhileDeallocating == 0, "freeing the view does not ask it for its private constraints");
    if (failures == 0) puts("PASS");
    return failures ? 1 : 0;
}
