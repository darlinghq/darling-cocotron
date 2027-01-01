#import <AppKit/NSControl.h>
#import <AppKit/NSPageController.h>
#import <AppKit/NSSegmentedControl.h>
#import "NSAnimatorProxy.h"
#import <objc/runtime.h>

// GUESS (not documented, not measured): an index outside the arranged objects is
// brought to the nearest end, and is 0 while there are none.
static NSInteger clampedIndex(NSInteger index, NSUInteger count) {
    if (index >= (NSInteger) count)
        index = (NSInteger) count - 1;
    return index < 0 ? 0 : index;
}

// Transitions are immediate: nothing is animated and there is no swiping.
@implementation NSPageController

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSPageController, self)) {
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
    objc_storeWeak(&NS_EXTRA(NSPageController, self)->_delegate, delegate);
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

// GUESS (not documented, not measured): the delegate hears of no transition here.
- (void) setArrangedObjects: (NSArray *) objects {
    NSArray *copy = [objects copy];
    [NS_EXTRA(NSPageController, self)->_arrangedObjects release];
    NS_EXTRA(NSPageController, self)->_arrangedObjects = copy;
    [self _changeSelectedIndex: clampedIndex([self selectedIndex], [copy count])];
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

// No delegate calls, as documented for the animator, which cannot be told apart.
// GUESS (not documented, not measured): plain changes are silent too.
- (void) setSelectedIndex: (NSInteger) index {
    NS_EXTRA(NSPageController, self)->_selectedIndex =
            clampedIndex(index, [NS_EXTRA(NSPageController, self)->_arrangedObjects count]);
}

// GUESS (not documented, not measured): nil is ignored, and this is a plain
// change, without the live transition calls.
- (void) navigateForwardToObject: (id) object {
    if (object == nil)
        return;
    NSArray *objects = [self arrangedObjects];
    if ([objects count] > 0)
        objects = [objects subarrayWithRange: NSMakeRange(0, [self selectedIndex] + 1)];
    objects = [objects arrayByAddingObject: object];
    [self willChangeValueForKey: @"arrangedObjects"];
    [NS_EXTRA(NSPageController, self)->_arrangedObjects release];
    NS_EXTRA(NSPageController, self)->_arrangedObjects = [objects copy];
    [self _changeSelectedIndex: [objects count] - 1];
    [self didChangeValueForKey: @"arrangedObjects"];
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
        [self _changeSelectedIndex: clampedIndex(index, count)];
        delegate = [self delegate];
        id object = [self _selectedObject];
        if (object != nil && [delegate respondsToSelector: @selector(pageController:didTransitionToObject:)])
            [delegate pageController: self didTransitionToObject: object];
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
    return (id) [NSAnimatorProxy animatorProxyForTarget: self];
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
