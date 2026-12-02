/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <AppKit/NSSplitView.h>
#import <AppKit/NSSplitViewController.h>
#import <AppKit/NSSplitViewItem.h>
#import <objc/runtime.h>

@implementation NSSplitViewController

// Key names follow GNUstep's NSSplitViewController (libs-gui, LGPL-2.1+).
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) == nil)
        return nil;

    if ([coder allowsKeyedCoding]) {
        [self setSplitView: [coder decodeObjectForKey: @"NSSplitView"]];
        [self setSplitViewItems: [coder decodeObjectForKey: @"NSSplitViewItems"]];
    }
    return self;
}

- (void) dealloc {
    if ([_splitView delegate] == self)
        [_splitView setDelegate: nil];
    [_splitView release];
    [_splitViewItems release];
    [super dealloc];
}

- (NSSplitView *) splitView {
    if (_splitView == nil) {
        _splitView = [[NSSplitView alloc] initWithFrame: NSZeroRect];
        // The split view a controller makes for itself has vertical dividers (items side by side): observed on
        // Mac OS X 10.14.4 and macOS 26.7.3 (tier 2; probe cr1201c/probe1.m "split"), whether the split view is asked
        // for before or after the view loads. Test: appkit-splitviewcontroller-default-orientation.
        [_splitView setVertical: YES];
        [_splitView setDelegate: self];
    }
    return _splitView;
}

// The controller is the delegate of its split view (also of one that was set with -setSplitView:, whose delegate it replaces; observed
// on macOS 26.7.3 and Mac OS X 10.14.4), and applies the limits of the items:
// the divider after an item cannot move so that the item or its neighbour is thinner than its minimum or thicker than its
// maximum thickness. A limit that is NSSplitViewItemUnspecifiedDimension (-1) is no limit.
- (NSSplitViewItem *) _itemOfSubview: (NSView *) view {
    for (NSSplitViewItem *item in _splitViewItems)
        if ([[[item viewController] view] isEqual: view])
            return item;
    return nil;
}

- (CGFloat) splitView: (NSSplitView *) splitView
        constrainMinCoordinate: (CGFloat) proposed
                   ofSubviewAt: (NSInteger) index {
    NSArray *subviews = [splitView subviews];
    BOOL vertical = [splitView isVertical];

    if (index < 0 || index + 1 >= (NSInteger) [subviews count])
        return proposed;

    NSView *view = [subviews objectAtIndex: index], *next = [subviews objectAtIndex: index + 1];
    NSSplitViewItem *item = [self _itemOfSubview: view], *nextItem = [self _itemOfSubview: next];
    CGFloat start = vertical ? NSMinX([view frame]) : NSMinY([view frame]);
    CGFloat nextEnd = vertical ? NSMaxX([next frame]) : NSMaxY([next frame]);
    CGFloat result = proposed;

    if (item != nil && ![item isCollapsed] && [item minimumThickness] >= 0)
        result = MAX(result, start + [item minimumThickness]);
    if (nextItem != nil && ![nextItem isCollapsed] && [nextItem maximumThickness] >= 0)
        result = MAX(result, nextEnd - [splitView dividerThickness] - [nextItem maximumThickness]);
    return result;
}

- (CGFloat) splitView: (NSSplitView *) splitView
        constrainMaxCoordinate: (CGFloat) proposed
                   ofSubviewAt: (NSInteger) index {
    NSArray *subviews = [splitView subviews];
    BOOL vertical = [splitView isVertical];

    if (index < 0 || index + 1 >= (NSInteger) [subviews count])
        return proposed;

    NSView *view = [subviews objectAtIndex: index], *next = [subviews objectAtIndex: index + 1];
    NSSplitViewItem *item = [self _itemOfSubview: view], *nextItem = [self _itemOfSubview: next];
    CGFloat start = vertical ? NSMinX([view frame]) : NSMinY([view frame]);
    CGFloat nextEnd = vertical ? NSMaxX([next frame]) : NSMaxY([next frame]);
    CGFloat result = proposed;

    if (item != nil && ![item isCollapsed] && [item maximumThickness] >= 0)
        result = MIN(result, start + [item maximumThickness]);
    if (nextItem != nil && ![nextItem isCollapsed] && [nextItem minimumThickness] >= 0)
        result = MIN(result, nextEnd - [splitView dividerThickness] - [nextItem minimumThickness]);
    return result;
}

// The split view asks its delegate for an additional grabbable rectangle of a divider; the controller has none. Defined so that the
// catch-all stub forwarding at the end of this file does not answer (and log) it.
- (NSRect) splitView: (NSSplitView *) splitView additionalEffectiveRectOfDividerAtIndex: (NSInteger) index {
    return NSZeroRect;
}

static const char applyingLimitsKey;

// A layout pass (a resize of the window, adding an item) splits the space between the items without looking at their limits, so
// once it is done every divider is put back where it is: setPosition:ofDividerAtIndex: clamps it to the limits above. The divider
// positions of items that are within their limits do not change. Twice, because moving a divider moves the space of its neighbour.
// On macOS the limits hold through resizes and divider moves (observed on macOS 26.7.3 and Mac OS X 10.14.4); layout there is
// constraint based, here it is done by the split view, so the controller reapplies the limits after each layout pass.
- (void) splitViewDidResizeSubviews: (NSNotification *) note {
    NSSplitView *splitView = [note object];

    if (splitView == nil || splitView != _splitView || [objc_getAssociatedObject(self, &applyingLimitsKey) boolValue])
        return;

    NSArray *subviews = [splitView subviews];
    BOOL vertical = [splitView isVertical];
    NSInteger pass, i;

    objc_setAssociatedObject(self, &applyingLimitsKey, [NSNumber numberWithBool: YES], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (pass = 0; pass < 2; pass++)
        for (i = 0; i + 1 < (NSInteger) [subviews count]; i++) {
            NSRect frame = [[subviews objectAtIndex: i] frame];

            [splitView setPosition: vertical ? NSMaxX(frame) : NSMaxY(frame) ofDividerAtIndex: (int) i];
            subviews = [splitView subviews];
        }
    objc_setAssociatedObject(self, &applyingLimitsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void) setSplitView: (NSSplitView *) splitView {
    splitView = [splitView retain];
    if ([_splitView delegate] == self)
        [_splitView setDelegate: nil];
    [_splitView release];
    _splitView = splitView;
    [_splitView setDelegate: self];
}

- (NSArray *) splitViewItems {
    return _splitViewItems ? [[_splitViewItems copy] autorelease]
                           : [NSArray array];
}

- (void) setSplitViewItems: (NSArray *) items {
    items = [items copy];
    while ([_splitViewItems count] > 0)
        [self removeSplitViewItem: [_splitViewItems lastObject]];
    for (NSSplitViewItem *item in items)
        [self addSplitViewItem: item];
    [items release];
}

- (void) addSplitViewItem: (NSSplitViewItem *) item {
    [self insertSplitViewItem: item atIndex: [_splitViewItems count]];
}

- (void) _addViewOfItemAtIndex: (NSUInteger) index {
    NSSplitView *splitView = [self splitView];
    NSView *view = [[[_splitViewItems objectAtIndex: index] viewController] view];
    NSView *previous = index == 0 ? nil
            : [[[_splitViewItems objectAtIndex: index - 1] viewController] view];

    if (view == nil)
        return;
    [view removeFromSuperview];
    [splitView addSubview: view
               positioned: previous ? NSWindowAbove : NSWindowBelow
               relativeTo: previous];
    [splitView adjustSubviews];
}

- (void) insertSplitViewItem: (NSSplitViewItem *) item
                     atIndex: (NSInteger) index
{
    NSViewController *viewController = [item viewController];

    if (viewController == nil || index < 0 ||
        index > (NSInteger) [_splitViewItems count])
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %@] invalid item %@ or index %ld",
                            [self class], NSStringFromSelector(_cmd), item,
                            (long) index];

    [item retain];
    // Detach from a previous parent first, which may shift our own indices.
    if ([viewController parentViewController] != nil)
        [viewController removeFromParentViewController];
    if (index > (NSInteger) [_splitViewItems count])
        index = [_splitViewItems count];

    if (_splitViewItems == nil)
        _splitViewItems = [[NSMutableArray alloc] init];
    [_splitViewItems insertObject: item atIndex: index];
    [super insertChildViewController: viewController atIndex: index];
    if (_view != nil)
        [self _addViewOfItemAtIndex: index];
    [item release];
}

- (void) removeSplitViewItem: (NSSplitViewItem *) item {
    NSUInteger index = [_splitViewItems indexOfObjectIdenticalTo: item];

    if (index == NSNotFound)
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %@] %@ is not an item of this controller",
                            [self class], NSStringFromSelector(_cmd), item];

    [item retain];
    if (_view != nil) {
        [[[item viewController] view] removeFromSuperview];
        [[self splitView] adjustSubviews];
    }
    [_splitViewItems removeObjectAtIndex: index];
    [super removeChildViewControllerAtIndex: index];
    [item release];
}

- (void) insertChildViewController: (NSViewController *) child
                           atIndex: (NSInteger) index
{
    [self insertSplitViewItem:
                  [NSSplitViewItem splitViewItemWithViewController: child]
                      atIndex: index];
}

- (void) removeChildViewControllerAtIndex: (NSInteger) index {
    [self removeSplitViewItem: [_splitViewItems objectAtIndex: index]];
}

- (NSSplitViewItem *) splitViewItemForViewController: (NSViewController *) viewController {
    for (NSSplitViewItem *item in _splitViewItems)
        if ([item viewController] == viewController)
            return item;
    return nil;
}

- (void) loadView {
    [self setView: [self splitView]];
    for (NSUInteger i = 0; i < [_splitViewItems count]; i++)
        [self _addViewOfItemAtIndex: i];
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end
