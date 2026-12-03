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

// Public API (macOS 10.13): the objects hold what they are given. QUIRK, inference tier, where the header is silent: the
// target range of a new item result is {NSNotFound, 0} (the "no range of interest" its documentation names); a rotor
// made from a label has type Custom and one made from a type has an empty label. Test:
// tests/appkit-accessibility-custom-rotor.m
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
        _label = [@"" copy];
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

- (instancetype) init {
    if ((self = [super init]) != nil)
        _filterString = [@"" copy];
    return self;
}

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
