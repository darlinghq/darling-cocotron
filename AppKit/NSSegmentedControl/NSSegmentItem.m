/* Copyright (c) 2007 Christopher J. W. Lloyd, 2008 Johannes Fortmann

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import "NSSegmentItem.h"
#import <AppKit/NSImage.h>
#import <AppKit/NSMenu.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSString.h>

@implementation NSSegmentItem

- (id) init {
    if ((self = [super init])) {
        _isEnabled = YES;
        _alignment = NSCenterTextAlignment;
    }
    return self;
}

// Keyed only. The Darling keys are for settings -initWithCoder: had no key for.
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: _label forKey: @"NSSegmentItemLabel"];
    [coder encodeObject: _image forKey: @"NSSegmentItemImage"];
    [coder encodeBool: !_isEnabled forKey: @"NSSegmentItemDisabled"];
    [coder encodeInt: (int) _imageScaling forKey: @"NSSegmentItemImageScaling"];
    [coder encodeBool: _isSelected forKey: @"NSSegmentItemSelected"];
    [coder encodeInt: (int) _tag forKey: @"NSSegmentItemTag"];
    [coder encodeFloat: _width forKey: @"NSSegmentItemWidth"];
    [coder encodeBool: _showsMenuIndicator forKey: @"NSSegmentItemShowMenuIndicator"];
    [coder encodeInt: (int) _alignment forKey: @"NSSegmentItemAlignment"];
    [coder encodeObject: _menu forKey: @"DarlingSegmentItemMenu"];
    [coder encodeObject: _toolTip forKey: @"DarlingSegmentItemToolTip"];
}

- (id) initWithCoder: (NSCoder *) decoder {
    if (![decoder allowsKeyedCoding]) {
        // The width, the image, label, menu and tool tip, the tag, a flag word (bit 31
        // selected, bit 30 disabled) and two unused ints.
        int flags, unused[2];
        float width;  // archived as a float, narrower than a CGFloat

        [decoder decodeValuesOfObjCTypes: "f@@@@iiii", &width, &_image, &_label, &_menu, &_toolTip, &_tag,
                                          &flags, &unused[0], &unused[1]];
        _width = width;
        _alignment = NSCenterTextAlignment;
        _isEnabled = ((unsigned) flags & 0x40000000u) == 0;
        _isSelected = ((unsigned) flags & 0x80000000u) != 0;
        return self;
    }
    _label = [[decoder decodeObjectForKey: @"NSSegmentItemLabel"] retain];
    _image = [[decoder decodeObjectForKey: @"NSSegmentItemImage"] retain];
    _isEnabled = ![decoder decodeBoolForKey: @"NSSegmentItemDisabled"];
    _imageScaling = [decoder decodeIntForKey: @"NSSegmentItemImageScaling"];
    _isSelected = [decoder decodeBoolForKey: @"NSSegmentItemSelected"];
    _tag = [decoder decodeIntForKey: @"NSSegmentItemTag"];
    _width = [decoder decodeFloatForKey: @"NSSegmentItemWidth"];
    // the key an archive carries on macOS 26.7.3 and 10.14.4 for a segment whose indicator is on (probe p769.m of
    // batch 12a in mac-probes/cristim)
    _showsMenuIndicator = [decoder decodeBoolForKey: @"NSSegmentItemShowMenuIndicator"];
    // the key an archive carries on macOS 26.7.3 for a segment that is not centered
    _alignment = [decoder containsValueForKey: @"NSSegmentItemAlignment"]
                         ? [decoder decodeIntForKey: @"NSSegmentItemAlignment"]
                         : NSCenterTextAlignment;
    _menu = [[decoder decodeObjectForKey: @"DarlingSegmentItemMenu"] retain];
    _toolTip = [[decoder decodeObjectForKey: @"DarlingSegmentItemToolTip"] retain];
    return self;
}

- (id) description {
    return [NSString stringWithFormat: @"%@ - %@ (%f) [%ld]",
                                       [super description], _label, _width,
                                       (long) _tag];
}

- (id) accessibilityElement {
    return _accessibilityElement;
}

- (void) setAccessibilityElement: (id) element {
    [element retain];
    [_accessibilityElement release];
    _accessibilityElement = element;
}

// The image and menu are shared. The accessibility element belongs to the original cell; the copy makes its own.
- (id) copyWithZone: (NSZone *) zone {
    NSSegmentItem *copy = NSCopyObject(self, 0, zone);

    [copy->_image retain];
    [copy->_menu retain];
    copy->_label = [_label copy];
    copy->_toolTip = [_toolTip copy];
    copy->_accessibilityLabel = [_accessibilityLabel copy];
    copy->_accessibilityIdentifier = [_accessibilityIdentifier copy];
    copy->_accessibilityUserInputLabels = [_accessibilityUserInputLabels copy];
    copy->_accessibilityElement = nil;
    return copy;
}

- (void) dealloc {
    [_image release];
    [_label release];
    [_menu release];
    [_toolTip release];
    [_accessibilityLabel release];
    [_accessibilityIdentifier release];
    [_accessibilityUserInputLabels release];
    [_accessibilityElement release];
    [super dealloc];
}

- (NSInteger) tag {
    return _tag;
}

- (NSImage *) image {
    return _image;
}

- (NSImageScaling) imageScaling {
    return _imageScaling;
}

- (NSTextAlignment) alignment {
    return _alignment;
}

- (BOOL) isEnabled {
    return _isEnabled;
}

- (BOOL) isSelected {
    return _isSelected;
}

- (NSString *) label {
    return _label;
}

- (NSMenu *) menu {
    return _menu;
}

- (BOOL) showsMenuIndicator {
    return _showsMenuIndicator;
}

- (NSString *) toolTip {
    return _toolTip;
}

- (NSString *) accessibilityIdentifier {
    return _accessibilityIdentifier;
}

- (NSString *) accessibilityLabel {
    return _accessibilityLabel;
}

- (NSArray *) accessibilityUserInputLabels {
    return _accessibilityUserInputLabels;
}

- (CGFloat) width {
    return _width;
}

- (void) setTag: (NSInteger) tag {
    _tag = tag;
}

- (void) setImage: (NSImage *) image {
    image = [image retain];
    [_image release];
    _image = image;
}

- (void) setAlignment: (NSTextAlignment) alignment {
    _alignment = alignment;
}

- (void) setEnabled: (BOOL) flag {
    _isEnabled = flag;
}

- (void) setSelected: (BOOL) flag {
    _isSelected = flag;
}

- (void) setLabel: (NSString *) label {
    label = [label copy];
    [_label release];
    _label = label;
}

- (void) setShowsMenuIndicator: (BOOL) flag {
    _showsMenuIndicator = flag;
}

- (void) setMenu: (NSMenu *) menu {
    menu = [menu retain];
    [_menu release];
    _menu = menu;
}

- (void) setToolTip: (NSString *) toolTip {
    toolTip = [toolTip copy];
    [_toolTip release];
    _toolTip = toolTip;
}

- (void) setAccessibilityIdentifier: (NSString *) identifier {
    identifier = [identifier copy];
    [_accessibilityIdentifier release];
    _accessibilityIdentifier = identifier;
}

- (void) setAccessibilityLabel: (NSString *) label {
    label = [label copy];
    [_accessibilityLabel release];
    _accessibilityLabel = label;
}

- (void) setAccessibilityUserInputLabels: (NSArray *) labels {
    labels = [labels copy];
    [_accessibilityUserInputLabels release];
    _accessibilityUserInputLabels = labels;
}

- (void) setWidth: (CGFloat) width {
    _width = width;
}

- (void) setImageScaling: (NSImageScaling) value {
    _imageScaling = value;
}

@end
