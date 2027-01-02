/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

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

#import <objc/runtime.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSPickerTouchBarItem.h>
#import <AppKit/NSSegmentedControl.h>
#import "NSWeakOwner.h"

@implementation NSPickerTouchBarItem

- (id) target {
    return objc_loadWeak((id *) &NS_EXTRA(NSPickerTouchBarItem, self)->_target);
}

- (void) setTarget: (id) value {
    storeWeakOwner((id *) &NS_EXTRA(NSPickerTouchBarItem, self)->_target, value);
}

NS_EXTRA_SYNTHESIZE_ASSIGN(NSPickerTouchBarItem, action, _action, SEL, action, setAction:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSPickerTouchBarItem, controlRepresentation, _controlRepresentation, NSPickerTouchBarItemControlRepresentation, controlRepresentation, setControlRepresentation:)

- (NSString *) customizationLabel {
    NSString *label = NS_EXTRA(NSPickerTouchBarItem, self)->_customizationLabel;
    return label != nil ? label : @"";
}

- (void) setCustomizationLabel: (NSString *) label {
    NSString *copy = [label copy];
    [NS_EXTRA(NSPickerTouchBarItem, self)->_customizationLabel release];
    NS_EXTRA(NSPickerTouchBarItem, self)->_customizationLabel = copy;
}

- (NSString *) collapsedRepresentationLabel {
    NSString *label = NS_EXTRA(NSPickerTouchBarItem, self)->_collapsedRepresentationLabel;
    return label != nil ? label : @"";
}

- (void) setCollapsedRepresentationLabel: (NSString *) label {
    NSString *copy = [label copy];
    [NS_EXTRA(NSPickerTouchBarItem, self)->_collapsedRepresentationLabel release];
    NS_EXTRA(NSPickerTouchBarItem, self)->_collapsedRepresentationLabel = copy;
}

NS_EXTRA_SYNTHESIZE_RETAIN(NSPickerTouchBarItem, collapsedRepresentationImage, _collapsedRepresentationImage,
                           NSImage *, collapsedRepresentationImage, setCollapsedRepresentationImage:)
NS_EXTRA_SYNTHESIZE_COPY(NSPickerTouchBarItem, selectionColor, _selectionColor, NSColor *, selectionColor, setSelectionColor:)

+ (instancetype) pickerTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                          images: (NSArray *) images
                                   selectionMode: (NSPickerTouchBarItemSelectionMode) mode
                                          target: (id) target action: (SEL) action {
    NSPickerTouchBarItem *item = [[[self alloc] initWithIdentifier: identifier] autorelease];
    [item setNumberOfOptions: [images count]];
    [item setSelectionMode: mode];
    [item setTarget: target];
    [item setAction: action];
    NSInteger index = 0;
    for (NSImage *image in images)
        [item setImage: image atIndex: index++];
    return item;
}

+ (instancetype) pickerTouchBarItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                          labels: (NSArray *) labels
                                   selectionMode: (NSPickerTouchBarItemSelectionMode) mode
                                          target: (id) target action: (SEL) action {
    NSPickerTouchBarItem *item = [[[self alloc] initWithIdentifier: identifier] autorelease];
    [item setNumberOfOptions: [labels count]];
    [item setSelectionMode: mode];
    [item setTarget: target];
    [item setAction: action];
    NSInteger index = 0;
    for (NSString *label in labels)
        [item setLabel: label atIndex: index++];
    return item;
}

- (NSSegmentedControl *) _control {
    NSSegmentedControl *control = NS_EXTRA(NSPickerTouchBarItem, self)->_control;
    if (control == nil) {
        control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 96, 24)];
        [control setTarget: self];
        [control setAction: @selector(_controlChanged:)];
        NS_EXTRA(NSPickerTouchBarItem, self)->_control = control;
    }
    return control;
}

- (NSView *) view {
    // The ordinary segmented control can be embedded in a view hierarchy.
    return [self _control];
}

- (void) _controlChanged: (NSSegmentedControl *) sender {
    if ([self action] != NULL)
        [NSApp sendAction: [self action] to: [self target] from: self];
}

- (NSInteger) numberOfOptions {
    return [[self _control] segmentCount];
}

- (void) setNumberOfOptions: (NSInteger) count {
    if (count < 0)
        [NSException raise: NSInvalidArgumentException format: @"Negative option count"];
    [[self _control] setSegmentCount: count];
}

// QUIRK: an index without an option raises NSRangeException, except for the enabled state. Not documented. Evidence: black-box observation on
// macOS 26.7.3 and 27.3 (tier 2). Test: test_quirk_picker_index in tests/appkit-controls-touchbar.m
- (void) _checkIndex: (NSInteger) index {
    if (index < 0 || index >= [self numberOfOptions])
        [NSException raise: NSRangeException format: @"Option %ld of a picker with %ld options", (long) index,
                     (long) [self numberOfOptions]];
}

- (NSInteger) selectedIndex {
    return [[self _control] selectedSegment];
}

- (void) setSelectedIndex: (NSInteger) index {
    if (index != -1)
        [self _checkIndex: index];
    [[self _control] setSelectedSegment: index];
}

- (NSPickerTouchBarItemSelectionMode) selectionMode {
    return (NSPickerTouchBarItemSelectionMode) [[self _control] trackingMode];
}

- (void) setSelectionMode: (NSPickerTouchBarItemSelectionMode) mode {
    [[self _control] setTrackingMode: (NSSegmentSwitchTracking) mode];
}

- (BOOL) isEnabled {
    return [[self _control] isEnabled];
}

- (void) setEnabled: (BOOL) enabled {
    [[self _control] setEnabled: enabled];
}

- (NSImage *) imageAtIndex: (NSInteger) index {
    [self _checkIndex: index];
    return [[self _control] imageForSegment: index];
}

- (void) setImage: (NSImage *) image atIndex: (NSInteger) index {
    [self _checkIndex: index];
    [[self _control] setImage: image forSegment: index];
}

- (NSString *) labelAtIndex: (NSInteger) index {
    [self _checkIndex: index];
    return [[self _control] labelForSegment: index];
}

- (void) setLabel: (NSString *) label atIndex: (NSInteger) index {
    [self _checkIndex: index];
    [[self _control] setLabel: label forSegment: index];
}

- (BOOL) isEnabledAtIndex: (NSInteger) index {
    return index >= 0 && index < [self numberOfOptions] && [[self _control] isEnabledForSegment: index];
}

- (void) setEnabled: (BOOL) enabled atIndex: (NSInteger) index {
    if (index >= 0 && index < [self numberOfOptions])
        [[self _control] setEnabled: enabled forSegment: index];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil && [coder allowsKeyedCoding]) {
        NSArray *images = [coder decodeObjectForKey: @"NSPickerTouchBarItemImages"];
        NSArray *labels = [coder decodeObjectForKey: @"NSPickerTouchBarItemLabels"];
        NSArray *states = [coder decodeObjectForKey: @"NSPickerTouchBarItemEnabledStates"];
        NSInteger count = MAX(0, [coder decodeIntegerForKey: @"NSPickerTouchBarItemNumberOfOptions"]);
        NSString *action = [coder decodeObjectForKey: @"NSPickerTouchBarItemAction"];

        [self setCustomizationLabel: [coder decodeObjectForKey: @"NSPickerTouchBarItemCustomizationLabel"]];
        [self setCollapsedRepresentationImage: [coder decodeObjectForKey: @"NSPickerTouchBarItemCollapsedImage"]];
        [self setCollapsedRepresentationLabel: [coder decodeObjectForKey: @"NSPickerTouchBarItemCollapsedLabel"]];
        [self setSelectionColor: [coder decodeObjectForKey: @"NSPickerTouchBarItemSelectionColor"]];
        [self setControlRepresentation: [coder decodeIntegerForKey: @"NSPickerTouchBarItemControlRepresentation"]];
        [self setSelectionMode: [coder decodeIntegerForKey: @"NSPickerTouchBarItemSelectionMode"]];
        [self setEnabled: ![coder containsValueForKey: @"NSPickerTouchBarItemEnabled"] ||
                          [coder decodeBoolForKey: @"NSPickerTouchBarItemEnabled"]];
        [self setTarget: [coder decodeObjectForKey: @"NSPickerTouchBarItemTarget"]];
        if (action != nil)
            [self setAction: NSSelectorFromString(action)];
        // An option without an image has NSNull in the archive.
        count = MIN(count, (NSInteger) [labels count]);
        [self setNumberOfOptions: count];
        for (NSInteger index = 0; index < count; index++) {
            id image = index < (NSInteger) [images count] ? [images objectAtIndex: index] : nil;

            if ([image isKindOfClass: [NSImage class]])
                [self setImage: image atIndex: index];
            [self setLabel: [labels objectAtIndex: index] atIndex: index];
            if (index < (NSInteger) [states count])
                [self setEnabled: [[states objectAtIndex: index] boolValue] atIndex: index];
        }
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        NSInteger count = [self numberOfOptions];
        NSMutableArray *images = [NSMutableArray arrayWithCapacity: count];
        NSMutableArray *labels = [NSMutableArray arrayWithCapacity: count];
        NSMutableArray *states = [NSMutableArray arrayWithCapacity: count];

        for (NSInteger index = 0; index < count; index++) {
            NSImage *image = [self imageAtIndex: index];

            // An image without representations has nothing to archive and does not come back.
            [images addObject: [[image representations] count] > 0 ? (id) image : (id) [NSNull null]];
            [labels addObject: [self labelAtIndex: index] ?: @""];
            [states addObject: [NSNumber numberWithBool: [self isEnabledAtIndex: index]]];
        }
        [coder encodeObject: [self customizationLabel] forKey: @"NSPickerTouchBarItemCustomizationLabel"];
        [coder encodeObject: [self collapsedRepresentationImage] forKey: @"NSPickerTouchBarItemCollapsedImage"];
        [coder encodeObject: [self collapsedRepresentationLabel] forKey: @"NSPickerTouchBarItemCollapsedLabel"];
        [coder encodeObject: [self selectionColor] forKey: @"NSPickerTouchBarItemSelectionColor"];
        [coder encodeInteger: [self controlRepresentation] forKey: @"NSPickerTouchBarItemControlRepresentation"];
        [coder encodeInteger: [self selectionMode] forKey: @"NSPickerTouchBarItemSelectionMode"];
        [coder encodeBool: [self isEnabled] forKey: @"NSPickerTouchBarItemEnabled"];
        [coder encodeConditionalObject: [self target] forKey: @"NSPickerTouchBarItemTarget"];
        if ([self action] != NULL)
            [coder encodeObject: NSStringFromSelector([self action]) forKey: @"NSPickerTouchBarItemAction"];
        [coder encodeInteger: count forKey: @"NSPickerTouchBarItemNumberOfOptions"];
        [coder encodeObject: images forKey: @"NSPickerTouchBarItemImages"];
        [coder encodeObject: labels forKey: @"NSPickerTouchBarItemLabels"];
        [coder encodeObject: states forKey: @"NSPickerTouchBarItemEnabledStates"];
    }
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSPickerTouchBarItem, self)) {
        storeWeakOwner((id *) &NS_EXTRA(NSPickerTouchBarItem, self)->_target, nil);
        [NS_EXTRA(NSPickerTouchBarItem, self)->_control setTarget: nil];
        [NS_EXTRA(NSPickerTouchBarItem, self)->_control release];
        [NS_EXTRA(NSPickerTouchBarItem, self)->_customizationLabel release];
        [NS_EXTRA(NSPickerTouchBarItem, self)->_collapsedRepresentationLabel release];
        [NS_EXTRA(NSPickerTouchBarItem, self)->_collapsedRepresentationImage release];
        [NS_EXTRA(NSPickerTouchBarItem, self)->_selectionColor release];
    }
    NS_EXTRA_FREE(NSPickerTouchBarItem, self);
    [super dealloc];
}

@end
