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

#import <AppKit/NSButton.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSPopoverTouchBarItem.h>
#import <AppKit/NSPressGestureRecognizer.h>
#import <AppKit/NSTouchBar.h>

// QUIRK: a new item has an empty popover bar, shows the close button, has an empty customization label (setting nil
// stores nil) and no collapsed image or label. The collapsed representation is a button that shows the popover and
// follows the item's image and label, not the reverse; setting the representation to nil brings a new such button.
// Each activation recognizer is a new press recognizer, attached to no view, with an action of its own. Not documented.
// Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-popover-touchbar-item.m
@implementation NSPopoverTouchBarItem

@synthesize popoverTouchBar = _popoverTouchBar;
@synthesize pressAndHoldTouchBar = _pressAndHoldTouchBar;
@synthesize collapsedRepresentationImage = _collapsedRepresentationImage;
@synthesize collapsedRepresentationLabel = _collapsedRepresentationLabel;
@synthesize customizationLabel = _customizationLabel;
@synthesize showsCloseButton = _showsCloseButton;

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super initWithIdentifier: identifier]) != nil) {
        _popoverTouchBar = [[NSTouchBar alloc] init];
        _customizationLabel = [@"" copy];
        _usesDefaultRepresentation = YES;
        _showsCloseButton = YES;
    }
    return self;
}

// The button does not retain its target, and it may outlive the item.
- (void) _darlingReleaseRepresentation {
    if (_usesDefaultRepresentation)
        [(NSButton *) _collapsedRepresentation setTarget: nil];
    [_collapsedRepresentation release];
    _collapsedRepresentation = nil;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil) {
        _popoverTouchBar = [[NSTouchBar alloc] init];
        _customizationLabel = [@"" copy];
        _usesDefaultRepresentation = YES;
        _showsCloseButton = YES;
        if ([coder allowsKeyedCoding]) {
            if ([coder containsValueForKey: @"NSPopoverTouchBarItemPopoverTouchBar"])
                [self setPopoverTouchBar: [coder decodeObjectForKey: @"NSPopoverTouchBarItemPopoverTouchBar"]];
            [self setPressAndHoldTouchBar: [coder decodeObjectForKey: @"NSPopoverTouchBarItemPressAndHoldTouchBar"]];
            [self setCollapsedRepresentation: [coder decodeObjectForKey: @"DarlingCollapsedRepresentation"]];
            [self setCollapsedRepresentationImage: [coder decodeObjectForKey: @"NSPopoverTouchBarItemCollapsedRepresentationImage"]];
            [self setCollapsedRepresentationLabel: [coder decodeObjectForKey: @"NSPopoverTouchBarItemCollapsedRepresentationLabel"]];
            if ([coder containsValueForKey: @"NSTouchBarItemCustomizationLabel"])
                [self setCustomizationLabel: [coder decodeObjectForKey: @"NSTouchBarItemCustomizationLabel"]];
            if ([coder containsValueForKey: @"NSPopoverTouchBarItemShowsCloseButton"])
                [self setShowsCloseButton: [coder decodeBoolForKey: @"NSPopoverTouchBarItemShowsCloseButton"]];
        }
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeObject: _popoverTouchBar forKey: @"NSPopoverTouchBarItemPopoverTouchBar"];
        [coder encodeObject: _pressAndHoldTouchBar forKey: @"NSPopoverTouchBarItemPressAndHoldTouchBar"];
        if (!_usesDefaultRepresentation)
            [coder encodeObject: _collapsedRepresentation forKey: @"DarlingCollapsedRepresentation"];
        [coder encodeObject: _collapsedRepresentationImage forKey: @"NSPopoverTouchBarItemCollapsedRepresentationImage"];
        [coder encodeObject: _collapsedRepresentationLabel forKey: @"NSPopoverTouchBarItemCollapsedRepresentationLabel"];
        [coder encodeObject: _customizationLabel forKey: @"NSTouchBarItemCustomizationLabel"];
        [coder encodeBool: _showsCloseButton forKey: @"NSPopoverTouchBarItemShowsCloseButton"];
    }
}

- (void) dealloc {
    [self _darlingReleaseRepresentation];
    [_popoverTouchBar release];
    [_pressAndHoldTouchBar release];
    [_collapsedRepresentationImage release];
    [_collapsedRepresentationLabel release];
    [_customizationLabel release];
    [super dealloc];
}

- (void) _darlingUpdateButton {
    if (!_usesDefaultRepresentation)
        return;
    NSButton *button = (NSButton *) _collapsedRepresentation;
    NSImage *image = _collapsedRepresentationImage;

    [button setTitle: _collapsedRepresentationLabel != nil ? _collapsedRepresentationLabel : @""];
    [button setImage: image];
    [button setImagePosition: image == nil ? NSNoImage
                              : [_collapsedRepresentationLabel length] > 0 ? NSImageLeft
                                                                          : NSImageOnly];
}

- (NSView *) collapsedRepresentation {
    if (_collapsedRepresentation == nil) {
        _collapsedRepresentation = [[NSButton buttonWithTitle: @"" target: self action: @selector(showPopover:)] retain];
        [self _darlingUpdateButton];
    }
    return _collapsedRepresentation;
}

- (void) setCollapsedRepresentation: (NSView *) view {
    if (view != nil && view == _collapsedRepresentation)
        return;
    [view retain];
    [self _darlingReleaseRepresentation];
    _collapsedRepresentation = view;
    _usesDefaultRepresentation = view == nil;
}

- (NSView *) view {
    return [self collapsedRepresentation];
}

- (void) setCollapsedRepresentationImage: (NSImage *) image {
    [image retain];
    [_collapsedRepresentationImage release];
    _collapsedRepresentationImage = image;
    [self _darlingUpdateButton];
}

- (void) setCollapsedRepresentationLabel: (NSString *) label {
    [label retain];
    [_collapsedRepresentationLabel release];
    _collapsedRepresentationLabel = label;
    [self _darlingUpdateButton];
}

// Nothing shows a touch bar, so there is no popover to open or close.
- (void) showPopover: (id) sender {
}

- (void) dismissPopover: (id) sender {
}

- (void) _darlingActivatePopover: (NSGestureRecognizer *) recognizer {
    [self showPopover: recognizer];
}

- (NSGestureRecognizer *) makeStandardActivatePopoverGestureRecognizer {
    return [[[NSPressGestureRecognizer alloc] initWithTarget: self
                                                      action: @selector(_darlingActivatePopover:)] autorelease];
}

@end
