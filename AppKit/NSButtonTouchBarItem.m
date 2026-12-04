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

#import <AppKit/NSButtonTouchBarItem.h>
#import <objc/objc.h>
#import <objc/runtime.h>

// Public API of macOS 10.15. The header leaves a few defaults open. QUIRK: a new item is enabled, has no image,
// bezel color or target, an empty title and an empty customization label; the customization label does not follow
// the title, and setting the title or the label to nil stores an empty string. Not documented. Evidence: black-box
// observation on macOS 26.7.3 (tier 2); the class does not exist on 10.14.4. Test: tests/appkit-button-touchbar-item.m
@implementation NSButtonTouchBarItem

@synthesize image = _image;
@synthesize bezelColor = _bezelColor;
@synthesize action = _action;
@synthesize enabled = _enabled;

+ (instancetype) buttonTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                            title: (NSString *) title
                                            image: (NSImage *) image
                                           target: (id) target
                                           action: (SEL) action
{
    NSButtonTouchBarItem *item = [[[self alloc] initWithIdentifier: identifier] autorelease];

    item.title = title;
    item.image = image;
    item.target = target;
    item.action = action;
    return item;
}

+ (instancetype) buttonTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                            title: (NSString *) title
                                           target: (id) target
                                           action: (SEL) action
{
    return [self buttonTouchBarItemWithIdentifier: identifier title: title image: nil target: target action: action];
}

+ (instancetype) buttonTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                            image: (NSImage *) image
                                           target: (id) target
                                           action: (SEL) action
{
    return [self buttonTouchBarItemWithIdentifier: identifier title: @"" image: image target: target action: action];
}

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super initWithIdentifier: identifier]) != nil) {
        _title = [@"" copy];
        _customizationLabel = [@"" copy];
        _enabled = YES;
    }
    return self;
}

// The target is not retained and reads nil once it is gone, like the weak property of the public interface.
- (id) target {
    return objc_loadWeak(&_target);
}

- (void) setTarget: (id) target {
    objc_storeWeak(&_target, target);
}

- (void) dealloc {
    objc_storeWeak(&_target, nil);
    [_title release];
    [_image release];
    [_bezelColor release];
    [_customizationLabel release];
    [super dealloc];
}

- (NSString *) title {
    return _title;
}

- (void) setTitle: (NSString *) title {
    NSString *copy = title != nil ? [title copy] : [@"" copy];
    [_title release];
    _title = copy;
}

- (NSString *) customizationLabel {
    return _customizationLabel;
}

- (void) setCustomizationLabel: (NSString *) label {
    NSString *copy = label != nil ? [label copy] : [@"" copy];
    [_customizationLabel release];
    _customizationLabel = copy;
}

@end
