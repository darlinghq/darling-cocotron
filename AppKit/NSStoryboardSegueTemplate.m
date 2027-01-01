/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import <AppKit/NSStoryboard.h>
#import <AppKit/NSStoryboardSegue.h>
#import <AppKit/NSStoryboardSegueTemplate-Private.h>
#import <AppKit/NSView.h>
#import <AppKit/NSViewController.h>

static NSString *const NSStoryboardViewDidLoadTrigger = @"IBSegueTriggerViewDidLoad";

@implementation NSStoryboardSegueTemplate

- initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) != nil) {
        if (![coder allowsKeyedCoding])
            [NSException raise: NSInvalidArgumentException format: @"%@ is only archived with keyed coding", [self class]];
        _trigger = [[coder decodeObjectForKey: @"NSTrigger"] copy];
        _destinationIdentifier = [[coder decodeObjectForKey: @"NSDestinationControllerIdentifier"] copy];
        _containerView = [[coder decodeObjectForKey: @"NSContainerView"] retain];
    }
    return self;
}

- (void) dealloc {
    [_trigger release];
    [_destinationIdentifier release];
    [_containerView release];
    [super dealloc];
}

// The view nib connects this outlet after the scene nib, and nib outlets do not retain.
- (void) setContainerView: (NSView *) view {
    view = [view retain];
    [_containerView release];
    _containerView = view;
}

- (BOOL) _firesOnViewDidLoad {
    return [_trigger isEqual: NSStoryboardViewDidLoadTrigger];
}

- (void) _performFromSource: (id) source {
    [NSException raise: NSInternalInconsistencyException format: @"%@ cannot be performed", [self class]];
}

- (id) _instantiateDestinationForSource: (id) source {
    NSStoryboard *storyboard = _storyboard != nil ? _storyboard : [source storyboard];
    return [storyboard instantiateControllerWithIdentifier: _destinationIdentifier];
}

@end

// A subclass, not a perform handler: the ppc slice is built by GCC, which has no Blocks.
@interface NSStoryboardEmbedSegue : NSStoryboardSegue {
    NSView *_containerView;
}
- (void) setContainerView: (NSView *) view;
@end

@implementation NSStoryboardEmbedSegue

- (void) setContainerView: (NSView *) view {
    view = [view retain];
    [_containerView release];
    _containerView = view;
}

- (void) dealloc {
    [_containerView release];
    [super dealloc];
}

// The destination becomes a child view controller, its view filling the container view when the segue has one.
- (void) perform {
    id destination = [self destinationController];
    [[self sourceController] addChildViewController: destination];
    if (_containerView != nil) {
        NSView *view = [destination view];
        [view setFrame: [_containerView bounds]];
        [view setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [_containerView addSubview: view];
    }
}

@end

@implementation NSStoryboardEmbedSegueTemplate

- (void) _performFromSource: (id) source {
    id destination = [self _instantiateDestinationForSource: source];
    NSStoryboardEmbedSegue *segue = [[[NSStoryboardEmbedSegue alloc] initWithIdentifier: nil
                                                                                 source: source
                                                                            destination: destination] autorelease];
    [segue setContainerView: _containerView];

    [source prepareForSegue: segue sender: source];
    [segue perform];
}

@end

void NSStoryboardPerformViewDidLoadSegues(NSArray *templates, id source) {
    for (NSStoryboardSegueTemplate *template in templates)
        if ([template _firesOnViewDidLoad])
            [template _performFromSource: source];
}
