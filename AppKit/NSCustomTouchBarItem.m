/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

#import <AppKit/NSCustomTouchBarItem.h>
#import <AppKit/NSViewController.h>
#import <AppKit/NSView.h>
#import "NSStubForwarding-Private.h"

@implementation NSCustomTouchBarItem

NS_EXTRA_SYNTHESIZE_RETAIN(NSCustomTouchBarItem, viewController, _viewController,
                        NSViewController *, viewController, setViewController:)

- (NSView *) view {
    NSViewController *controller = [self viewController];
    return controller != nil ? [controller view] : _view;
}

- (void) setView: (NSView *) view {
    [view retain];
    [_view release];
    _view = view;
    [self setViewController: nil];
}
@synthesize customizationLabel = _customizationLabel;

NS_STUB_FORWARDING

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil) {
        if ([coder allowsKeyedCoding]) {
            // The keys are those of an archive made by macOS 26.7.3 and 27.3.
            if ([coder containsValueForKey: @"NSCustomTouchBarItemView"])
                _view = [[coder decodeObjectForKey: @"NSCustomTouchBarItemView"] retain];
            if ([coder containsValueForKey: @"NSCustomTouchBarItemViewController"])
                [self setViewController: [coder decodeObjectForKey: @"NSCustomTouchBarItemViewController"]];
            if ([coder containsValueForKey: @"NSTouchBarItemCustomizationLabel"])
                _customizationLabel = [[coder decodeObjectForKey: @"NSTouchBarItemCustomizationLabel"] copy];
        }
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        if (_view != nil)
            [coder encodeObject: _view forKey: @"NSCustomTouchBarItemView"];
        if ([self viewController] != nil)
            [coder encodeObject: [self viewController] forKey: @"NSCustomTouchBarItemViewController"];
        if (_customizationLabel != nil)
            [coder encodeObject: _customizationLabel forKey: @"NSTouchBarItemCustomizationLabel"];
    }
}

- (void) dealloc {
    [_view release];
    [_customizationLabel release];
    if (NS_EXTRA_ALLOCATED(NSCustomTouchBarItem, self))
        [NS_EXTRA(NSCustomTouchBarItem, self)->_viewController release];
    NS_EXTRA_FREE(NSCustomTouchBarItem, self);
    [super dealloc];
}

@end

@implementation NSButtonGroupTouchBarItem

NS_STUB_FORWARDING

@end
