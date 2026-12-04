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

#import <AppKit/NSAccessibilityCustomRotor.h>
#import <objc/runtime.h>

// Public API (macOS 10.13): the objects hold what they are given. QUIRK, where the header is silent: a rotor made from
// a type starts with the English name of the type as its label (nil for Any and for values outside the enumeration),
// a rotor made from a label has type Custom, new search parameters have a nil filter string and the target range of a
// new item result is {NSNotFound, 0}. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4
// (tier 2; 10.14.4 has no Audiograph type, the label for it follows 26.7.3). Test: tests/appkit-accessibility-custom-rotor.m
static NSString *rotorLabelForType(NSAccessibilityCustomRotorType type) {
    switch (type) {
    case NSAccessibilityCustomRotorTypeCustom: return @"Custom";
    case NSAccessibilityCustomRotorTypeAnnotation: return @"Annotation";
    case NSAccessibilityCustomRotorTypeBoldText: return @"Bold Text";
    case NSAccessibilityCustomRotorTypeHeading: return @"Heading";
    case NSAccessibilityCustomRotorTypeHeadingLevel1: return @"Heading 1";
    case NSAccessibilityCustomRotorTypeHeadingLevel2: return @"Heading 2";
    case NSAccessibilityCustomRotorTypeHeadingLevel3: return @"Heading 3";
    case NSAccessibilityCustomRotorTypeHeadingLevel4: return @"Heading 4";
    case NSAccessibilityCustomRotorTypeHeadingLevel5: return @"Heading 5";
    case NSAccessibilityCustomRotorTypeHeadingLevel6: return @"Heading 6";
    case NSAccessibilityCustomRotorTypeImage: return @"Image";
    case NSAccessibilityCustomRotorTypeItalicText: return @"Italic Text";
    case NSAccessibilityCustomRotorTypeLandmark: return @"Landmark";
    case NSAccessibilityCustomRotorTypeLink: return @"Link";
    case NSAccessibilityCustomRotorTypeList: return @"List";
    case NSAccessibilityCustomRotorTypeMisspelledWord: return @"Misspelled";
    case NSAccessibilityCustomRotorTypeTable: return @"Table";
    case NSAccessibilityCustomRotorTypeTextField: return @"Text Field";
    case NSAccessibilityCustomRotorTypeUnderlinedText: return @"Underline Text";
    case NSAccessibilityCustomRotorTypeVisitedLink: return @"Visited Link";
    case NSAccessibilityCustomRotorTypeAudiograph: return @"Audiograph";
    default: return nil;
    }
}

@implementation NSAccessibilityCustomRotor

@synthesize type = _type;

// The delegates and the target element are weak references, as in the public interface.
- (id<NSAccessibilityCustomRotorItemSearchDelegate>) itemSearchDelegate {
    return objc_loadWeak((id *) &_itemSearchDelegate);
}

- (void) setItemSearchDelegate: (id<NSAccessibilityCustomRotorItemSearchDelegate>) delegate {
    objc_storeWeak((id *) &_itemSearchDelegate, delegate);
}

- (id<NSAccessibilityElementLoading>) itemLoadingDelegate {
    return objc_loadWeak((id *) &_itemLoadingDelegate);
}

- (void) setItemLoadingDelegate: (id<NSAccessibilityElementLoading>) delegate {
    objc_storeWeak((id *) &_itemLoadingDelegate, delegate);
}

- (instancetype) initWithLabel: (NSString *) label
            itemSearchDelegate: (id<NSAccessibilityCustomRotorItemSearchDelegate>) itemSearchDelegate
{
    if ((self = [super init]) != nil) {
        _type = NSAccessibilityCustomRotorTypeCustom;
        _label = [label copy];
        objc_storeWeak((id *) &_itemSearchDelegate, itemSearchDelegate);
    }
    return self;
}

- (instancetype) initWithRotorType: (NSAccessibilityCustomRotorType) rotorType
                itemSearchDelegate: (id<NSAccessibilityCustomRotorItemSearchDelegate>) itemSearchDelegate
{
    if ((self = [super init]) != nil) {
        _type = rotorType;
        _label = [rotorLabelForType(rotorType) copy];
        objc_storeWeak((id *) &_itemSearchDelegate, itemSearchDelegate);
    }
    return self;
}

- (NSString *) label {
    return _label;
}

- (void) setLabel: (NSString *) label {
    if (label == _label)
        return;
    [_label release];
    _label = [label copy];
}

- (void) dealloc {
    objc_storeWeak((id *) &_itemSearchDelegate, nil);
    objc_storeWeak((id *) &_itemLoadingDelegate, nil);
    [_label release];
    [super dealloc];
}

@end

@implementation NSAccessibilityCustomRotorSearchParameters

@synthesize currentItem = _currentItem;
@synthesize searchDirection = _searchDirection;
@synthesize filterString = _filterString;

- (void) dealloc {
    [_currentItem release];
    [_filterString release];
    [super dealloc];
}

@end

@implementation NSAccessibilityCustomRotorItemResult

@synthesize itemLoadingToken = _itemLoadingToken;
@synthesize targetRange = _targetRange;
@synthesize customLabel = _customLabel;

- (id<NSAccessibilityElement>) targetElement {
    return objc_loadWeak((id *) &_targetElement);
}

- (instancetype) initWithTargetElement: (id<NSAccessibilityElement>) targetElement {
    if ((self = [super init]) != nil) {
        objc_storeWeak((id *) &_targetElement, targetElement);
        _targetRange = NSMakeRange(NSNotFound, 0);
    }
    return self;
}

- (instancetype) initWithItemLoadingToken: (NSAccessibilityLoadingToken) itemLoadingToken
                              customLabel: (NSString *) customLabel
{
    if ((self = [super init]) != nil) {
        _itemLoadingToken = [itemLoadingToken retain];
        _customLabel = [customLabel copy];
        _targetRange = NSMakeRange(NSNotFound, 0);
    }
    return self;
}

- (void) dealloc {
    objc_storeWeak((id *) &_targetElement, nil);
    [(id) _itemLoadingToken release];
    [_customLabel release];
    [super dealloc];
}

@end
