#import <AppKit/NSControl.h>
#import <AppKit/NSPageController.h>
#import <AppKit/NSSegmentedControl.h>
#import <AppKit/NSView.h>
#import "NSAnimatorProxy.h"
#import <objc/runtime.h>

// What -animator returns: calls through it do not reach the delegate, as documented.
@interface _NSPageControllerAnimator : NSAnimatorProxy
@end

@interface NSPageController (Transitions)
- (void) _animatorCall: (NSInvocation *) invocation;
@end

@implementation _NSPageControllerAnimator
- (void) forwardInvocation: (NSInvocation *) invocation {
    [[self animatorTarget] _animatorCall: invocation];
}
@end

// Transitions are immediate: nothing is animated and there is no swiping.
// With a delegate that makes view controllers, one is kept per identifier.
@implementation NSPageController

// Observed on macOS 10.14.4 and 26.7.3: the objects and the selection are not archived.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil && [coder allowsKeyedCoding])
        NS_EXTRA(NSPageController, self)->_transitionStyle = [coder decodeIntegerForKey: @"NSTransitionStyle"];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding])
        [coder encodeInteger: [self transitionStyle] forKey: @"NSTransitionStyle"];
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSPageController, self)) {
        [self _removeSelectedViewController];
        [NS_EXTRA(NSPageController, self)->_viewControllersByIdentifier release];
        objc_storeWeak(&NS_EXTRA(NSPageController, self)->_delegate, nil);
        [NS_EXTRA(NSPageController, self)->_arrangedObjects release];
        [NS_EXTRA(NSPageController, self)->_animations release];
    }
    NS_EXTRA_FREE(NSPageController, self);
    [super dealloc];
}

- (id<NSPageControllerDelegate>) delegate {
    return objc_loadWeak(&NS_EXTRA(NSPageController, self)->_delegate);
}

- (void) setDelegate: (id<NSPageControllerDelegate>) delegate {
    if (delegate == [self delegate])
        return;
    [[self retain] autorelease];
    // The controllers were the old delegate's.
    [self _removeSelectedViewController];
    [NS_EXTRA(NSPageController, self)->_viewControllersByIdentifier removeAllObjects];
    objc_storeWeak(&NS_EXTRA(NSPageController, self)->_delegate, delegate);
    [self _showSelection];
}

- (NSViewController *) selectedViewController {
    return [[NS_EXTRA(NSPageController, self)->_selectedViewController retain] autorelease];
}

// Retained: the child hears of it at once and may change the selection.
- (void) _detachViewOfController: (NSViewController *) controller {
    [[controller retain] autorelease];
    if ([self isViewLoaded] && [controller isViewLoaded] && [[controller view] superview] == [self view])
        [[controller view] removeFromSuperview];
}

- (void) _removeSelectedViewController {
    NSViewController *controller = NS_EXTRA(NSPageController, self)->_selectedViewController;
    if (controller == nil)
        return;
    // Out of the ivar first, so that a call made from here does not release it too.
    NS_EXTRA(NSPageController, self)->_selectedViewController = nil;
    [self _detachViewOfController: controller];
    if (controller == NS_EXTRA(NSPageController, self)->_selectedViewController) {
        // Selected again during the removal, which leaves a superview that does not list the view.
        [[controller view] removeFromSuperview];
        [self _placeSelectedViewInFrame: NULL];
    } else if ([controller parentViewController] == self)
        [controller removeFromParentViewController];
    [controller release];
}

// Without -pageController:frameForObject: all objects share one frame: the one
// given, that of the view shown before, or else the bounds of the page view.
- (void) _placeSelectedViewInFrame: (const NSRect *) shared {
    // Retained: the frame callback may replace the selection.
    NSViewController *controller =
            [[NS_EXTRA(NSPageController, self)->_selectedViewController retain] autorelease];
    if (controller == nil || ![self isViewLoaded])
        return;
    NSView *view = [controller view];
    // Loading it may have replaced the selection.
    if (controller != NS_EXTRA(NSPageController, self)->_selectedViewController)
        return;
    NSUInteger index = [self selectedIndex];
    NSArray *objects = [self arrangedObjects];
    id<NSPageControllerDelegate> delegate = [self delegate];
    if (index < [objects count] && [delegate respondsToSelector: @selector(pageController:frameForObject:)]) {
        NSRect frame = [delegate pageController: self frameForObject: [objects objectAtIndex: index]];
        if (controller != NS_EXTRA(NSPageController, self)->_selectedViewController)
            return;
        [view setFrame: frame];
    } else {
        [view setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [view setFrame: shared != NULL ? *shared : [[self view] bounds]];
    }
    if ([view superview] != [self view])
        [[self view] addSubview: view];
}

- (NSViewController *) _viewControllerForObject: (id) object {
    id<NSPageControllerDelegate> delegate = [self delegate];
    if (![delegate respondsToSelector: @selector(pageController:identifierForObject:)] ||
        ![delegate respondsToSelector: @selector(pageController:viewControllerForIdentifier:)])
        return nil;
    NSString *identifier = [delegate pageController: self identifierForObject: object];
    if (identifier == nil)
        return nil;
    NSViewController *controller =
            [NS_EXTRA(NSPageController, self)->_viewControllersByIdentifier objectForKey: identifier];
    if (controller == nil) {
        controller = [delegate pageController: self viewControllerForIdentifier: identifier];
        // Not to be kept for another delegate.
        if (controller == nil || delegate != [self delegate])
            return nil;
        // The callback may have made one for this identifier by changing the selection.
        NSViewController *kept =
                [NS_EXTRA(NSPageController, self)->_viewControllersByIdentifier objectForKey: identifier];
        if (kept != nil)
            return [[kept retain] autorelease];
        if (NS_EXTRA(NSPageController, self)->_viewControllersByIdentifier == nil)
            NS_EXTRA(NSPageController, self)->_viewControllersByIdentifier = [[NSMutableDictionary alloc] init];
        [NS_EXTRA(NSPageController, self)->_viewControllersByIdentifier setObject: controller forKey: identifier];
    }
    return [[controller retain] autorelease];
}

// Makes the controller of the selected object the only child and shows its view.
- (void) _showSelection {
    id<NSPageControllerDelegate> delegate = [self delegate];
    NSInteger index = [self selectedIndex];
    id object = [self _selectedObject];
    NSViewController *next = object != nil ? [self _viewControllerForObject: object] : nil;
    // A callback may have changed the selection, and the call it made has shown it.
    if (delegate != [self delegate] || index != [self selectedIndex] || object != [self _selectedObject])
        return;

    NSViewController *previous = NS_EXTRA(NSPageController, self)->_selectedViewController;
    NSRect frame = NSZeroRect;
    BOOL shown = [self isViewLoaded] && [previous isViewLoaded] && [[previous view] superview] == [self view];
    if (shown)
        frame = [[previous view] frame];
    if (next != previous) {
        [self _removeSelectedViewController];
        // The old controller may have changed the selection as it disappeared.
        if (NS_EXTRA(NSPageController, self)->_selectedViewController != nil || delegate != [self delegate] ||
            index != [self selectedIndex] || object != [self _selectedObject])
            return;
        NS_EXTRA(NSPageController, self)->_selectedViewController = [next retain];
        if (next != nil && [next parentViewController] != self)
            [self addChildViewController: next];
    }
    if (next == nil)
        return;
    if ([delegate respondsToSelector: @selector(pageController:prepareViewController:withObject:)])
        [delegate pageController: self prepareViewController: next withObject: object];
    else
        [next setRepresentedObject: object];
    [self _placeSelectedViewInFrame: shown ? &frame : NULL];
}

// Every way the page view is set, loading included, comes through here.
- (void) setView: (NSView *) view {
    if ([self isViewLoaded] && view == [self view])
        return;
    [[self retain] autorelease];
    [self _detachViewOfController: NS_EXTRA(NSPageController, self)->_selectedViewController];
    [super setView: view];
    [self _placeSelectedViewInFrame: NULL];
}

- (NSPageControllerTransitionStyle) transitionStyle {
    return NS_EXTRA(NSPageController, self)->_transitionStyle;
}

- (void) setTransitionStyle: (NSPageControllerTransitionStyle) style {
    NS_EXTRA(NSPageController, self)->_transitionStyle = style;
}

- (NSArray *) arrangedObjects {
    NSArray *objects = NS_EXTRA(NSPageController, self)->_arrangedObjects;
    return objects != nil ? [[objects retain] autorelease] : [NSArray array];
}

- (id) _selectedObject {
    NSArray *objects = [self arrangedObjects];
    NSUInteger index = [self selectedIndex];
    return index < [objects count] ? [[[objects objectAtIndex: index] retain] autorelease] : nil;
}

- (void) _transitionEnded {
    id object = [self _selectedObject];
    id<NSPageControllerDelegate> delegate = [self delegate];
    if (object != nil && NS_EXTRA(NSPageController, self)->_animatorCalls == 0 &&
        [delegate respondsToSelector: @selector(pageController:didTransitionToObject:)])
        [delegate pageController: self didTransitionToObject: object];
}

- (void) _animatorCall: (NSInvocation *) invocation {
    NS_EXTRA(NSPageController, self)->_animatorCalls++;
    @try {
        [invocation invokeWithTarget: self];
    } @finally {
        NS_EXTRA(NSPageController, self)->_animatorCalls--;
    }
}

// QUIRK: an array that ends before the selected index selects the first object, and the delegate hears of it. Not
// documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2), where an empty array raises because
// there is no first object; it is accepted here. Test: tests/appkit-page-controller-transitions.m
- (void) setArrangedObjects: (NSArray *) objects {
    [[self retain] autorelease];
    NSArray *copy = [objects copy];
    [NS_EXTRA(NSPageController, self)->_arrangedObjects release];
    NS_EXTRA(NSPageController, self)->_arrangedObjects = copy;
    BOOL outside = [self selectedIndex] >= (NSInteger) [copy count];
    BOOL moved = outside && [self selectedIndex] != 0;
    if (outside)
        [self _changeSelectedIndex: 0];
    [self _showSelection];
    if (moved)
        [self _transitionEnded];
}

- (NSInteger) selectedIndex {
    return NS_EXTRA(NSPageController, self)->_selectedIndex;
}

// For changes outside -setSelectedIndex:, which key-value observing reports itself.
- (void) _changeSelectedIndex: (NSInteger) index {
    if (index == NS_EXTRA(NSPageController, self)->_selectedIndex)
        return;
    [self willChangeValueForKey: @"selectedIndex"];
    NS_EXTRA(NSPageController, self)->_selectedIndex = index;
    [self didChangeValueForKey: @"selectedIndex"];
}

// Observed on macOS 10.14.4 and 26.7.3: an index outside the arranged objects raises, and the delegate hears of a change,
// but not of a live transition.
- (void) setSelectedIndex: (NSInteger) index {
    NSUInteger count = [NS_EXTRA(NSPageController, self)->_arrangedObjects count];
    if (index < 0 || index >= (NSInteger) count)
        [NSException raise: NSInternalInconsistencyException
                    format: @"page %ld is out of range, there are %lu", (long) index, (unsigned long) count];
    [[self retain] autorelease];
    if (index != NS_EXTRA(NSPageController, self)->_selectedIndex) {
        NS_EXTRA(NSPageController, self)->_selectedIndex = index;
        [self _showSelection];
        if (index == NS_EXTRA(NSPageController, self)->_selectedIndex)
            [self _transitionEnded];
    }
}

// This is a plain change, without the live transition calls (observed on macOS 10.14.4 and 26.7.3).
// GUESS (not documented, not measured): nil is ignored.
- (void) navigateForwardToObject: (id) object {
    if (object == nil)
        return;
    [[self retain] autorelease];
    NSArray *objects = [self arrangedObjects];
    if ([objects count] > 0)
        objects = [objects subarrayWithRange: NSMakeRange(0, [self selectedIndex] + 1)];
    objects = [objects arrayByAddingObject: object];
    [self willChangeValueForKey: @"arrangedObjects"];
    [NS_EXTRA(NSPageController, self)->_arrangedObjects release];
    NS_EXTRA(NSPageController, self)->_arrangedObjects = [objects copy];
    // The delegate hears of the change before the observers of selectedIndex do (observed on macOS 10.14.4 and 26.7.3).
    [self willChangeValueForKey: @"selectedIndex"];
    NS_EXTRA(NSPageController, self)->_selectedIndex = [objects count] - 1;
    [self didChangeValueForKey: @"arrangedObjects"];
    [self _showSelection];
    [self _transitionEnded];
    [self didChangeValueForKey: @"selectedIndex"];
}

// A change the user asked for, between the live transition calls. The delegate
// answers the last one with -completeTransition.
// GUESS (not documented, not measured): past either end, or to the index that is
// selected, nothing happens.
- (void) _navigateToIndex: (NSInteger) index {
    NSUInteger count = [NS_EXTRA(NSPageController, self)->_arrangedObjects count];
    if (index < 0 || index >= (NSInteger) count || index == [self selectedIndex])
        return;
    [[self retain] autorelease];
    id<NSPageControllerDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(pageControllerWillStartLiveTransition:)])
        [delegate pageControllerWillStartLiveTransition: self];
    // The delegate may have changed the arranged objects.
    count = [NS_EXTRA(NSPageController, self)->_arrangedObjects count];
    if (count > 0) {
        [self willChangeValueForKey: @"selectedIndex"];
        NS_EXTRA(NSPageController, self)->_selectedIndex = MIN(index, (NSInteger) count - 1);
        // The view controller is still the old one here, as documented.
        delegate = [self delegate];
        id object = [self _selectedObject];
        if (object != nil && [delegate respondsToSelector: @selector(pageController:didTransitionToObject:)])
            [delegate pageController: self didTransitionToObject: object];
        [self _showSelection];
        [self didChangeValueForKey: @"selectedIndex"];
    }
    delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(pageControllerDidEndLiveTransition:)])
        [delegate pageControllerDidEndLiveTransition: self];
}

- (IBAction) navigateForward: (id) sender {
    [self _navigateToIndex: [self selectedIndex] + 1];
}

- (IBAction) navigateBack: (id) sender {
    [self _navigateToIndex: [self selectedIndex] - 1];
}

// GUESS (not documented, not measured): the sender's selected segment if it has
// one, else its integer value.
- (IBAction) takeSelectedIndexFrom: (id) sender {
    if ([sender respondsToSelector: @selector(selectedSegment)])
        [self _navigateToIndex: [sender selectedSegment]];
    else if ([sender respondsToSelector: @selector(integerValue)])
        [self _navigateToIndex: [sender integerValue]];
}

// The content has changed already, so there is nothing left to swap.
- (void) completeTransition {
}

+ (id) defaultAnimationForKey: (NSString *) key {
    return nil;
}

- (instancetype) animator {
    return (id) [_NSPageControllerAnimator animatorProxyForTarget: self];
}

- (NSDictionary *) animations {
    return NS_EXTRA(NSPageController, self)->_animations;
}

- (id) animationForKey: (NSString *) key {
    return [NS_EXTRA(NSPageController, self)->_animations objectForKey: key];
}

- (void) setAnimations: (NSDictionary *) animations {
    NSDictionary *copy = [animations copy];
    [NS_EXTRA(NSPageController, self)->_animations release];
    NS_EXTRA(NSPageController, self)->_animations = copy;
}

@end
