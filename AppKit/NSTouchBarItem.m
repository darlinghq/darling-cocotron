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

#import <objc/runtime.h>
#import <AppKit/NSTouchBarItem.h>
#import <AppKit/NSViewController.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSColorList.h>
#import <AppKit/NSColorPanel.h>
#import <AppKit/NSColorPickerTouchBarItem.h>
#import <AppKit/NSColorSpace.h>
#import <AppKit/NSColorWell.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSSharingService.h>
#import <AppKit/NSSharingServicePickerTouchBarItem.h>
#import <AppKit/NSSlider.h>
#import <AppKit/NSSliderAccessory.h>
#import <AppKit/NSSliderTouchBarItem.h>
#import <AppKit/NSStackView.h>
#import <AppKit/NSTextField.h>

#import <AppKit/AppKitIvarLayout.h>
#import "NSStubForwarding-Private.h"
#import "NSWeakOwner.h"

@interface NSSliderAccessory (NSSliderTouchBarItem)
- (void) _performActionWithSlider: (NSSlider *) slider maximum: (BOOL) maximum;
- (NSImage *) _image;
@end

NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceLarge =
        @"NSTouchBarItemIdentifierFixedSpaceLarge";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceSmall =
        @"NSTouchBarItemIdentifierFixedSpaceSmall";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFlexibleSpace =
        @"NSTouchBarItemIdentifierFlexibleSpace";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierOtherItemsProxy =
        @"NSTouchBarItemIdentifierOtherItemsProxy";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierCandidateList =
        @"NSTouchBarItemIdentifierCandidateList";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierCharacterPicker =
        @"NSTouchBarItemIdentifierCharacterPicker";
// AppKit.tbd lists the name, no header or documentation gives the value. The value is what the constant holds on
// macOS 26.7.3 (read through dlsym, black-box observation); test: tests/appkit-tbd-string-constants.m
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierSystemCloseButton =
        @"NSTouchBarItemIdentifierSystemCloseButton";
// Values observed on macOS 26.1 (arm64, Xcode 26.3 probe X54); test: tests/appkit-slider-accessory-width.m
const NSSliderAccessoryWidth NSSliderAccessoryWidthDefault = 36.0;
const NSSliderAccessoryWidth NSSliderAccessoryWidthWide = 72.0;

@implementation NSTouchBarItem

@synthesize identifier = _identifier;
NS_EXTRA_SYNTHESIZE_ASSIGN(NSTouchBarItem, visibilityPriority, _visibilityPriority,
                           NSTouchBarItemPriority, visibilityPriority, setVisibilityPriority:)

NS_STUB_FORWARDING

- (NSString *) customizationLabel {
    return @"";
}

// A Touch Bar item can be inspected without a device and is never visible here.
- (BOOL) isVisible {
    return NO;
}

- (NSView *) view {
    return [[self viewController] view];
}

- (NSViewController *) viewController {
    return nil;
}

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super init]) != nil)
        _identifier = [identifier copy];
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) != nil) {
        // The keys are those of an archive made by macOS 26.7.3 and 27.3; archives that omit
        // them (including nibs using private keys) still decode a valid item
        // instead of falling through NS_STUB_FORWARDING and returning nil.
        if ([coder allowsKeyedCoding]) {
            if ([coder containsValueForKey: @"NSTouchBarItemIdentifier"])
                _identifier = [[coder decodeObjectForKey: @"NSTouchBarItemIdentifier"] copy];
            if ([coder containsValueForKey: @"NSTouchBarItemVisibilityPriority"])
                [self setVisibilityPriority: [coder decodeFloatForKey: @"NSTouchBarItemVisibilityPriority"]];
        }
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        if (_identifier != nil)
            [coder encodeObject: _identifier forKey: @"NSTouchBarItemIdentifier"];
        if ([self visibilityPriority] != NSTouchBarItemPriorityNormal)
            [coder encodeFloat: [self visibilityPriority] forKey: @"NSTouchBarItemVisibilityPriority"];
    }
}

- (void) dealloc {
    [_identifier release];
    NS_EXTRA_FREE(NSTouchBarItem, self);
    [super dealloc];
}

@end

@interface NSColorPickerTouchBarItem (ColorWell)
- (NSColorList *) _customColorList;
@end

@interface NSTouchBarColorWell : NSColorWell {
    NSColorList *_attachedColorList;
}
@end

@implementation NSTouchBarColorWell

- (void) activate: (BOOL) exclusive {
    BOOL wasActive = [self isActive];
    [super activate: exclusive];
    if (!wasActive && [self isActive]) {
        NSColorPickerTouchBarItem *item = [self target];
        _attachedColorList = [[item _customColorList] retain];
        if (_attachedColorList != nil)
            [[NSColorPanel sharedColorPanel] attachColorList: _attachedColorList];
    }
}

- (void) deactivate {
    if (_attachedColorList != nil) {
        [[NSColorPanel sharedColorPanel] detachColorList: _attachedColorList];
        [_attachedColorList release];
        _attachedColorList = nil;
    }
    [super deactivate];
}

- (void) dealloc {
    [self deactivate];
    [super dealloc];
}

@end

@implementation NSColorPickerTouchBarItem

- (id) target {
    return objc_loadWeak((id *) &NS_EXTRA(NSColorPickerTouchBarItem, self)->_target);
}

- (void) setTarget: (id) value {
    storeWeakOwner((id *) &NS_EXTRA(NSColorPickerTouchBarItem, self)->_target, value);
}

NS_EXTRA_SYNTHESIZE_ASSIGN(NSColorPickerTouchBarItem, action, _action, SEL, action, setAction:)

- (NSString *) customizationLabel {
    NSString *label = NS_EXTRA(NSColorPickerTouchBarItem, self)->_customizationLabel;
    return label != nil ? label : NSLocalizedStringFromTableInBundle(@"Color Picker", nil,
                                                                         [NSBundle bundleForClass: [NSColorPickerTouchBarItem class]], nil);
}

- (void) setCustomizationLabel: (NSString *) label {
    NSString *copy = [label copy];
    [NS_EXTRA(NSColorPickerTouchBarItem, self)->_customizationLabel release];
    NS_EXTRA(NSColorPickerTouchBarItem, self)->_customizationLabel = copy;
}

- (NSArray *) allowedColorSpaces {
    return NS_EXTRA(NSColorPickerTouchBarItem, self)->_allowedColorSpaces;
}

- (void) setAllowedColorSpaces: (NSArray *) spaces {
    if (spaces != nil && [spaces count] == 0)
        [NSException raise: NSInternalInconsistencyException format: @"The allowed color spaces are empty"];

    NSArray *copy = [spaces copy];
    [NS_EXTRA(NSColorPickerTouchBarItem, self)->_allowedColorSpaces release];
    NS_EXTRA(NSColorPickerTouchBarItem, self)->_allowedColorSpaces = copy;
    [self setColor: [self color]];
}

// The system's own list until another one is set
- (NSColorList *) colorList {
    NSColorList *list = NS_EXTRA(NSColorPickerTouchBarItem, self)->_colorList;
    return list != nil ? list : [[NSColorList availableColorLists] firstObject];
}

- (void) setColorList: (NSColorList *) list {
    [list retain];
    [NS_EXTRA(NSColorPickerTouchBarItem, self)->_colorList release];
    NS_EXTRA(NSColorPickerTouchBarItem, self)->_colorList = list;
}

// A list set by the program, which the color panel does not have yet
- (NSColorList *) _customColorList {
    return NS_EXTRA(NSColorPickerTouchBarItem, self)->_colorList;
}

+ (instancetype) colorPickerWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    return [self colorPickerWithIdentifier: identifier buttonImage: [NSImage imageNamed: NSImageNameTouchBarColorPickerFill]];
}

+ (instancetype) colorPickerWithIdentifier: (NSTouchBarItemIdentifier) identifier buttonImage: (NSImage *) image {
    NSColorPickerTouchBarItem *item = [[[self alloc] initWithIdentifier: identifier] autorelease];
    NS_EXTRA(NSColorPickerTouchBarItem, item)->_buttonImage = [image retain];
    return item;
}

+ (instancetype) textColorPickerWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    return [self colorPickerWithIdentifier: identifier buttonImage: [NSImage imageNamed: NSImageNameTouchBarColorPickerFont]];
}

+ (instancetype) strokeColorPickerWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    return [self colorPickerWithIdentifier: identifier buttonImage: [NSImage imageNamed: NSImageNameTouchBarColorPickerStroke]];
}

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super initWithIdentifier: identifier]) != nil) {
        [self setColor: [NSColor blackColor]];
        [self setShowsAlpha: ![NSColor ignoresAlpha]];
    }
    return self;
}

- (BOOL) isEnabled {
    return !NS_EXTRA(NSColorPickerTouchBarItem, self)->_disabled;
}

- (void) setEnabled: (BOOL) enabled {
    NS_EXTRA(NSColorPickerTouchBarItem, self)->_disabled = !enabled;
    if (!enabled)
        [NS_EXTRA(NSColorPickerTouchBarItem, self)->_well deactivate];
    [NS_EXTRA(NSColorPickerTouchBarItem, self)->_well setEnabled: enabled];
    [NS_EXTRA(NSColorPickerTouchBarItem, self)->_imageButton setEnabled: enabled];
}

- (BOOL) showsAlpha {
    return NS_EXTRA(NSColorPickerTouchBarItem, self)->_showsAlpha;
}

- (void) setShowsAlpha: (BOOL) showsAlpha {
    NS_EXTRA(NSColorPickerTouchBarItem, self)->_showsAlpha = showsAlpha;
    [NS_EXTRA(NSColorPickerTouchBarItem, self)->_well setSupportsAlpha: showsAlpha];
}

- (NSColor *) color {
    return NS_EXTRA(NSColorPickerTouchBarItem, self)->_color;
}

// A color outside of the allowed spaces is converted to the first of them.
- (void) setColor: (NSColor *) color {
    NSArray *spaces = [self allowedColorSpaces];

    if (color != nil && spaces != nil &&
        ([color type] != NSColorTypeComponentBased || ![spaces containsObject: [color colorSpace]])) {
        NSColor *converted = [color colorUsingColorSpace: [spaces objectAtIndex: 0]];
        if (converted != nil)
            color = converted;
    }
    color = [color copy];
    [NS_EXTRA(NSColorPickerTouchBarItem, self)->_color release];
    NS_EXTRA(NSColorPickerTouchBarItem, self)->_color = color;
    [NS_EXTRA(NSColorPickerTouchBarItem, self)->_well setColor: color];
}

- (void) _wellChanged: (NSColorWell *) sender {
    [self setColor: [sender color]];
    if ([self action] != NULL)
        [NSApp sendAction: [self action] to: [self target] from: self];
}

- (void) _activateWell: (NSButton *) button {
    [NS_EXTRA(NSColorPickerTouchBarItem, self)->_well activate: YES];
}

- (NSView *) view {
    NSColorWell *well = NS_EXTRA(NSColorPickerTouchBarItem, self)->_well;
    if (well == nil) {
        well = [[NSTouchBarColorWell alloc] initWithFrame: NSMakeRect(0, 0, 40, 24)];
        [well setTarget: self];
        [well setAction: @selector(_wellChanged:)];
        [well setEnabled: [self isEnabled]];
        [well setSupportsAlpha: [self showsAlpha]];
        [well setColor: [self color]];
        NS_EXTRA(NSColorPickerTouchBarItem, self)->_well = well;

        NSImage *image = NS_EXTRA(NSColorPickerTouchBarItem, self)->_buttonImage;
        if (image != nil) {
            NSButton *button = [NSButton buttonWithImage: image target: self action: @selector(_activateWell:)];
            [button setEnabled: [self isEnabled]];
            NS_EXTRA(NSColorPickerTouchBarItem, self)->_imageButton = [button retain];
            NS_EXTRA(NSColorPickerTouchBarItem, self)->_pickerView =
                [[NSStackView stackViewWithViews: [NSArray arrayWithObjects: button, well, nil]] retain];
        }
    }
    NSStackView *pickerView = NS_EXTRA(NSColorPickerTouchBarItem, self)->_pickerView;
    return pickerView != nil ? (NSView *) pickerView : well;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil && [coder allowsKeyedCoding]) {
        [self setColor: [coder decodeObjectForKey: @"NSColor"] ?: [NSColor blackColor]];
        [self setColorList: [coder decodeObjectForKey: @"NSColorList"]];
        NSArray *spaces = [coder decodeObjectForKey: @"NSAllowedColorSpaces"];
        if ([spaces count] != 0)
            [self setAllowedColorSpaces: spaces];
        [self setCustomizationLabel: [coder decodeObjectForKey: @"NSCustomizationLabel"]];
        [self setEnabled: ![coder containsValueForKey: @"NSEnabled"] || [coder decodeBoolForKey: @"NSEnabled"]];
        [self setShowsAlpha: [coder containsValueForKey: @"NSShowsAlpha"] ? [coder decodeBoolForKey: @"NSShowsAlpha"]
                                                                          : ![NSColor ignoresAlpha]];
        NS_EXTRA(NSColorPickerTouchBarItem, self)->_buttonImage =
                [[coder decodeObjectForKey: @"NSCollapsedRepresentationImage"] retain];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeObject: [self color] forKey: @"NSColor"];
        [coder encodeObject: [self _customColorList] forKey: @"NSColorList"];
        [coder encodeObject: [self allowedColorSpaces] forKey: @"NSAllowedColorSpaces"];
        [coder encodeObject: NS_EXTRA(NSColorPickerTouchBarItem, self)->_customizationLabel forKey: @"NSCustomizationLabel"];
        [coder encodeBool: [self isEnabled] forKey: @"NSEnabled"];
        [coder encodeBool: [self showsAlpha] forKey: @"NSShowsAlpha"];
        [coder encodeObject: NS_EXTRA(NSColorPickerTouchBarItem, self)->_buttonImage
                     forKey: @"NSCollapsedRepresentationImage"];
    }
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSColorPickerTouchBarItem, self)) {
        storeWeakOwner((id *) &NS_EXTRA(NSColorPickerTouchBarItem, self)->_target, nil);
        NSColorWell *well = NS_EXTRA(NSColorPickerTouchBarItem, self)->_well;
        [well deactivate];
        [well setTarget: nil];
        [well release];
        [NS_EXTRA(NSColorPickerTouchBarItem, self)->_imageButton setTarget: nil];
        [NS_EXTRA(NSColorPickerTouchBarItem, self)->_imageButton release];
        [NS_EXTRA(NSColorPickerTouchBarItem, self)->_pickerView release];
        [NS_EXTRA(NSColorPickerTouchBarItem, self)->_color release];
        [NS_EXTRA(NSColorPickerTouchBarItem, self)->_colorList release];
        [NS_EXTRA(NSColorPickerTouchBarItem, self)->_allowedColorSpaces release];
        [NS_EXTRA(NSColorPickerTouchBarItem, self)->_customizationLabel release];
        [NS_EXTRA(NSColorPickerTouchBarItem, self)->_buttonImage release];
    }
    NS_EXTRA_FREE(NSColorPickerTouchBarItem, self);
    [super dealloc];
}

@end

@implementation NSSharingServicePickerTouchBarItem

- (id<NSSharingServicePickerTouchBarItemDelegate>) delegate {
    return objc_loadWeak((id *) &NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_delegate);
}

- (void) setDelegate: (id<NSSharingServicePickerTouchBarItemDelegate>) value {
    storeWeakOwner((id *) &NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_delegate, value);
}

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super initWithIdentifier: identifier]) != nil) {
        [self setButtonTitle: @""];
        [self setButtonImage: [NSImage imageNamed: NSImageNameTouchBarShareTemplate]];
    }
    return self;
}

- (NSString *) customizationLabel {
    return NSLocalizedStringFromTableInBundle(@"Share", nil,
                                              [NSBundle bundleForClass: [NSSharingServicePickerTouchBarItem class]], nil);
}

- (NSImage *) buttonImage {
    return NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_buttonImage;
}

- (void) setButtonImage: (NSImage *) image {
    [image retain];
    [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_buttonImage release];
    NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_buttonImage = image;
    [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_button setImage: image];
}

- (NSString *) buttonTitle {
    return NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_buttonTitle;
}

- (void) setButtonTitle: (NSString *) title {
    NSString *copy = [title copy];
    [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_buttonTitle release];
    NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_buttonTitle = copy;
    [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_button setTitle: title != nil ? title : @""];
}

- (BOOL) isEnabled {
    return !NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_disabled;
}

- (void) setEnabled: (BOOL) enabled {
    NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_disabled = !enabled;
    if (!enabled)
        [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_picker close];
    [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_button setEnabled: enabled];
}

- (void) _showSharingPicker: (NSButton *) button {
    id<NSSharingServicePickerTouchBarItemDelegate> delegate = [self delegate];
    NSArray *items = [delegate itemsForSharingServicePickerTouchBarItem: self];
    if ([items count] == 0 || [button window] == nil)
        return;

    NSSharingServicePicker *picker = NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_picker;
    [picker close];
    [picker release];
    picker = [[NSSharingServicePicker alloc] initWithItems: items];
    NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_picker = picker;
    [picker setDelegate: delegate];
    [picker showRelativeToRect: [button bounds] ofView: button preferredEdge: NSMaxYEdge];
}

- (NSView *) view {
    NSButton *button = NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_button;
    if (button == nil) {
        button = [[NSButton buttonWithTitle: [self buttonTitle] ?: @""
                                     target: self action: @selector(_showSharingPicker:)] retain];
        [button setImage: [self buttonImage]];
        [button setImagePosition: NSImageLeft];
        [button setEnabled: [self isEnabled]];
        NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_button = button;
    }
    return button;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil && [coder allowsKeyedCoding]) {
        [self setButtonTitle: [coder decodeObjectForKey: @"bt"] ?: @""];
        [self setButtonImage: [coder decodeObjectForKey: @"bi"]];
        NSNumber *enabled = [coder decodeObjectForKey: @"i"];
        [self setEnabled: enabled == nil || [enabled boolValue]];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeObject: [self buttonTitle] forKey: @"bt"];
        [coder encodeObject: [self buttonImage] forKey: @"bi"];
        [coder encodeObject: [NSNumber numberWithBool: [self isEnabled]] forKey: @"i"];
    }
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSSharingServicePickerTouchBarItem, self)) {
        storeWeakOwner((id *) &NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_delegate, nil);
        [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_button setTarget: nil];
        [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_button release];
        [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_picker close];
        [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_picker release];
        [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_buttonImage release];
        [NS_EXTRA(NSSharingServicePickerTouchBarItem, self)->_buttonTitle release];
    }
    NS_EXTRA_FREE(NSSharingServicePickerTouchBarItem, self);
    [super dealloc];
}

@end

// The maximum slider width is documented as the largest float.
// QUIRK: the minimum slider width of a new item is 64, the customization label of a sharing item is "Share" and
// allowed color spaces that are empty raise NSInternalInconsistencyException. Not documented. Evidence: black-box
// observation on macOS 26.7.3 and 27.3, for the last two also on 10.14.4 (tier 2). Test: test_quirk_item_defaults in
// tests/appkit-controls-touchbar.m
@implementation NSSliderTouchBarItem

- (id) target {
    return objc_loadWeak((id *) &NS_EXTRA(NSSliderTouchBarItem, self)->_target);
}

- (void) setTarget: (id) value {
    storeWeakOwner((id *) &NS_EXTRA(NSSliderTouchBarItem, self)->_target, value);
}

NS_EXTRA_SYNTHESIZE_ASSIGN(NSSliderTouchBarItem, action, _action, SEL, action, setAction:)

- (NSString *) customizationLabel {
    NSString *label = NS_EXTRA(NSSliderTouchBarItem, self)->_customizationLabel;
    return label != nil ? label : @"";
}

- (void) setCustomizationLabel: (NSString *) label {
    NSString *copy = [label copy];
    [NS_EXTRA(NSSliderTouchBarItem, self)->_customizationLabel release];
    NS_EXTRA(NSSliderTouchBarItem, self)->_customizationLabel = copy;
}

NS_EXTRA_SYNTHESIZE_ASSIGN(NSSliderTouchBarItem, minimumSliderWidth, _minimumSliderWidth, CGFloat, minimumSliderWidth, setMinimumSliderWidth:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSSliderTouchBarItem, maximumSliderWidth, _maximumSliderWidth, CGFloat, maximumSliderWidth, setMaximumSliderWidth:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSSliderTouchBarItem, valueAccessoryWidth, _valueAccessoryWidth, NSSliderAccessoryWidth, valueAccessoryWidth, setValueAccessoryWidth:)

- (NSSliderAccessory *) minimumValueAccessory {
    return NS_EXTRA(NSSliderTouchBarItem, self)->_minimumValueAccessory;
}

- (void) setMinimumValueAccessory: (NSSliderAccessory *) accessory {
    [accessory retain];
    [NS_EXTRA(NSSliderTouchBarItem, self)->_minimumValueAccessory release];
    NS_EXTRA(NSSliderTouchBarItem, self)->_minimumValueAccessory = accessory;
    [self _updateView];
}

- (NSSliderAccessory *) maximumValueAccessory {
    return NS_EXTRA(NSSliderTouchBarItem, self)->_maximumValueAccessory;
}

- (void) setMaximumValueAccessory: (NSSliderAccessory *) accessory {
    [accessory retain];
    [NS_EXTRA(NSSliderTouchBarItem, self)->_maximumValueAccessory release];
    NS_EXTRA(NSSliderTouchBarItem, self)->_maximumValueAccessory = accessory;
    [self _updateView];
}

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super initWithIdentifier: identifier]) != nil) {
        [self setValueAccessoryWidth: NSSliderAccessoryWidthDefault];
        [self setMinimumSliderWidth: 64];
        [self setMaximumSliderWidth: FLT_MAX];
    }
    return self;
}

- (NSSlider *) slider {
    NSSlider *slider = NS_EXTRA(NSSliderTouchBarItem, self)->_slider;
    if (slider == nil) {
        slider = [NSSlider sliderWithTarget: self action: @selector(_sliderChanged:)];
        NS_EXTRA(NSSliderTouchBarItem, self)->_slider = [slider retain];
    }
    return slider;
}

- (void) setSlider: (NSSlider *) slider {
    NSSlider *previous = NS_EXTRA(NSSliderTouchBarItem, self)->_slider;
    if (slider == previous)
        return;
    if ([previous target] == self)
        [previous setTarget: nil];
    [slider retain];
    [previous release];
    NS_EXTRA(NSSliderTouchBarItem, self)->_slider = slider;
    [slider setTarget: self];
    [slider setAction: @selector(_sliderChanged:)];
    [self _updateView];
}

- (double) doubleValue {
    return [[self slider] doubleValue];
}

- (void) setDoubleValue: (double) value {
    [[self slider] setDoubleValue: value];
}

- (NSString *) label {
    return NS_EXTRA(NSSliderTouchBarItem, self)->_label;
}

- (void) setLabel: (NSString *) label {
    NSString *copy = [label copy];
    [NS_EXTRA(NSSliderTouchBarItem, self)->_label release];
    NS_EXTRA(NSSliderTouchBarItem, self)->_label = copy;
    [NS_EXTRA(NSSliderTouchBarItem, self)->_labelField setStringValue: label ?: @""];
    [self _updateView];
}

- (void) _sliderChanged: (NSSlider *) slider {
    if ([self action] != NULL)
        [NSApp sendAction: [self action] to: [self target] from: self];
}

- (void) _accessoryPressed: (NSButton *) button {
    BOOL maximum = button == NS_EXTRA(NSSliderTouchBarItem, self)->_maximumButton;
    NSSliderAccessory *accessory = maximum ? [self maximumValueAccessory] : [self minimumValueAccessory];
    [accessory _performActionWithSlider: [self slider] maximum: maximum];
}

- (void) _prepareButton: (NSButton *) button forAccessory: (NSSliderAccessory *) accessory {
    [button setImage: [accessory _image]];
    [button setImagePosition: NSImageOnly];
    [button setEnabled: [accessory isEnabled]];
    [button setFrameSize: NSMakeSize([self valueAccessoryWidth], NSHeight([button frame]))];
}

- (NSView *) view {
    if (NS_EXTRA(NSSliderTouchBarItem, self)->_sliderView == nil) {
        NS_EXTRA(NSSliderTouchBarItem, self)->_labelField = [[NSTextField labelWithString: [self label] ?: @""] retain];
        NS_EXTRA(NSSliderTouchBarItem, self)->_minimumButton =
                [[NSButton buttonWithTitle: @"" target: self action: @selector(_accessoryPressed:)] retain];
        NS_EXTRA(NSSliderTouchBarItem, self)->_maximumButton =
                [[NSButton buttonWithTitle: @"" target: self action: @selector(_accessoryPressed:)] retain];
        NS_EXTRA(NSSliderTouchBarItem, self)->_sliderView = [[NSStackView alloc] initWithFrame: NSZeroRect];
        [self _updateView];
    }
    return NS_EXTRA(NSSliderTouchBarItem, self)->_sliderView;
}

- (void) _updateView {
    NSStackView *stack = NS_EXTRA(NSSliderTouchBarItem, self)->_sliderView;
    if (stack == nil)
        return;

    NSMutableArray *views = [NSMutableArray array];
    if ([[self label] length] != 0)
        [views addObject: NS_EXTRA(NSSliderTouchBarItem, self)->_labelField];
    if ([self minimumValueAccessory] != nil) {
        NSButton *button = NS_EXTRA(NSSliderTouchBarItem, self)->_minimumButton;
        [self _prepareButton: button forAccessory: [self minimumValueAccessory]];
        [views addObject: button];
    }
    [views addObject: [self slider]];
    if ([self maximumValueAccessory] != nil) {
        NSButton *button = NS_EXTRA(NSSliderTouchBarItem, self)->_maximumButton;
        [self _prepareButton: button forAccessory: [self maximumValueAccessory]];
        [views addObject: button];
    }

    NSSlider *slider = [self slider];
    NSSize size = [slider frame].size;
    size.width = MIN(MAX(size.width, [self minimumSliderWidth]), [self maximumSliderWidth]);
    [slider setFrameSize: size];
    [stack setViews: views inGravity: NSStackViewGravityLeading];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil && [coder allowsKeyedCoding]) {
        [self setLabel: [coder decodeObjectForKey: @"NSLabel"]];
        [self setCustomizationLabel: [coder decodeObjectForKey: @"NSCustomizationLabel"]];
        [self setMinimumSliderWidth: [coder containsValueForKey: @"DarlingMinimumSliderWidth"]
                  ? [coder decodeDoubleForKey: @"DarlingMinimumSliderWidth"] : 64];
        [self setMaximumSliderWidth: [coder containsValueForKey: @"DarlingMaximumSliderWidth"]
                  ? [coder decodeDoubleForKey: @"DarlingMaximumSliderWidth"] : FLT_MAX];
        [self setValueAccessoryWidth: [coder containsValueForKey: @"NSSliderValueAccessoryWidth"]
                  ? [coder decodeDoubleForKey: @"NSSliderValueAccessoryWidth"] : NSSliderAccessoryWidthDefault];
        [self setMinimumValueAccessory: [coder decodeObjectForKey: @"NSSliderMinimumValueAccessory"]];
        [self setMaximumValueAccessory: [coder decodeObjectForKey: @"NSSliderMaximumValueAccessory"]];
        NSSlider *slider = [coder decodeObjectForKey: @"NSSlider"];
        if (slider != nil)
            [self setSlider: slider];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeObject: [self label] forKey: @"NSLabel"];
        [coder encodeObject: NS_EXTRA(NSSliderTouchBarItem, self)->_customizationLabel forKey: @"NSCustomizationLabel"];
        [coder encodeDouble: [self minimumSliderWidth] forKey: @"DarlingMinimumSliderWidth"];
        [coder encodeDouble: [self maximumSliderWidth] forKey: @"DarlingMaximumSliderWidth"];
        [coder encodeDouble: [self valueAccessoryWidth] forKey: @"NSSliderValueAccessoryWidth"];
        [coder encodeObject: [self minimumValueAccessory] forKey: @"NSSliderMinimumValueAccessory"];
        [coder encodeObject: [self maximumValueAccessory] forKey: @"NSSliderMaximumValueAccessory"];
        [coder encodeObject: [self slider] forKey: @"NSSlider"];
    }
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSSliderTouchBarItem, self)) {
        storeWeakOwner((id *) &NS_EXTRA(NSSliderTouchBarItem, self)->_target, nil);
        NSSlider *slider = NS_EXTRA(NSSliderTouchBarItem, self)->_slider;
        if ([slider target] == self)
            [slider setTarget: nil];
        [slider release];
        [NS_EXTRA(NSSliderTouchBarItem, self)->_minimumButton setTarget: nil];
        [NS_EXTRA(NSSliderTouchBarItem, self)->_maximumButton setTarget: nil];
        [NS_EXTRA(NSSliderTouchBarItem, self)->_minimumButton release];
        [NS_EXTRA(NSSliderTouchBarItem, self)->_maximumButton release];
        [NS_EXTRA(NSSliderTouchBarItem, self)->_labelField release];
        [NS_EXTRA(NSSliderTouchBarItem, self)->_sliderView release];
        [NS_EXTRA(NSSliderTouchBarItem, self)->_minimumValueAccessory release];
        [NS_EXTRA(NSSliderTouchBarItem, self)->_maximumValueAccessory release];
        [NS_EXTRA(NSSliderTouchBarItem, self)->_label release];
        [NS_EXTRA(NSSliderTouchBarItem, self)->_customizationLabel release];
    }
    NS_EXTRA_FREE(NSSliderTouchBarItem, self);
    [super dealloc];
}

@end
