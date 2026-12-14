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

#import <AppKit/AppKitExport.h>
#import <Foundation/NSString.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSObject.h>

typedef NSString* NSBindingName NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString* NSBindingOption NS_TYPED_ENUM;

@class NSBindingSelectionMarker;

// Public SDK header NSKeyValueBinding.h:23-34. The three markers are shared objects and are also the values of the NSMultipleValuesMarker,
// NSNoSelectionMarker and NSNotApplicableMarker globals (NSController.h).
@interface NSBindingSelectionMarker : NSObject <NSCopying> {
    // in the header, not the @implementation: the i386 slice (legacy runtime) has no ivars in an @implementation
    NSString *_name;
}
- (instancetype) init NS_UNAVAILABLE;

@property(class, readonly, strong) NSBindingSelectionMarker *multipleValuesSelectionMarker;
@property(class, readonly, strong) NSBindingSelectionMarker *noSelectionMarker;
@property(class, readonly, strong) NSBindingSelectionMarker *notApplicableSelectionMarker;

+ (void) setDefaultPlaceholder: (id) placeholder
                     forMarker: (NSBindingSelectionMarker *) marker
                       onClass: (Class) objectClass
                   withBinding: (NSBindingName) binding;
+ (id) defaultPlaceholderForMarker: (NSBindingSelectionMarker *) marker
                           onClass: (Class) objectClass
                       withBinding: (NSBindingName) binding;
@end

typedef NSString* NSBindingInfoKey NS_TYPED_ENUM;
APPKIT_EXPORT NSBindingInfoKey NSObservedObjectKey;
APPKIT_EXPORT NSBindingInfoKey NSObservedKeyPathKey;
APPKIT_EXPORT NSBindingInfoKey NSOptionsKey;

APPKIT_EXPORT NSBindingName NSAlignmentBinding;
APPKIT_EXPORT NSBindingName NSAlternateImageBinding;
APPKIT_EXPORT NSBindingName NSAlternateTitleBinding;
APPKIT_EXPORT NSBindingName NSAnimateBinding;
APPKIT_EXPORT NSBindingName NSAnimationDelayBinding;
APPKIT_EXPORT NSBindingName NSArgumentBinding;
APPKIT_EXPORT NSBindingName NSAttributedStringBinding;
APPKIT_EXPORT NSBindingName NSContentArrayBinding;
APPKIT_EXPORT NSBindingName NSContentArrayForMultipleSelectionBinding;
APPKIT_EXPORT NSBindingName NSContentBinding;
APPKIT_EXPORT NSBindingName NSContentDictionaryBinding;
APPKIT_EXPORT NSBindingName NSContentHeightBinding;
APPKIT_EXPORT NSBindingName NSContentObjectBinding;
APPKIT_EXPORT NSBindingName NSContentObjectsBinding;
APPKIT_EXPORT NSBindingName NSContentSetBinding;
APPKIT_EXPORT NSBindingName NSContentValuesBinding;
APPKIT_EXPORT NSBindingName NSContentWidthBinding;
APPKIT_EXPORT NSBindingName NSCriticalValueBinding;
APPKIT_EXPORT NSBindingName NSDataBinding;
APPKIT_EXPORT NSBindingName NSDisplayPatternTitleBinding;
APPKIT_EXPORT NSBindingName NSDisplayPatternValueBinding;
APPKIT_EXPORT NSBindingName NSDocumentEditedBinding;
APPKIT_EXPORT NSBindingName NSDoubleClickArgumentBinding;
APPKIT_EXPORT NSBindingName NSDoubleClickTargetBinding;
APPKIT_EXPORT NSBindingName NSEditableBinding;
APPKIT_EXPORT NSBindingName NSEnabledBinding;
APPKIT_EXPORT NSBindingName NSExcludedKeysBinding;
APPKIT_EXPORT NSBindingName NSFilterPredicateBinding;
APPKIT_EXPORT NSBindingName NSFontBinding;
APPKIT_EXPORT NSBindingName NSFontBoldBinding;
APPKIT_EXPORT NSBindingName NSFontFamilyNameBinding;
APPKIT_EXPORT NSBindingName NSFontItalicBinding;
APPKIT_EXPORT NSBindingName NSFontNameBinding;
APPKIT_EXPORT NSBindingName NSFontSizeBinding;
APPKIT_EXPORT NSBindingName NSHeaderTitleBinding;
APPKIT_EXPORT NSBindingName NSHiddenBinding;
APPKIT_EXPORT NSBindingName NSImageBinding;
APPKIT_EXPORT NSBindingName NSIncludedKeysBinding;
APPKIT_EXPORT NSBindingName NSInitialKeyBinding;
APPKIT_EXPORT NSBindingName NSInitialValueBinding;
APPKIT_EXPORT NSBindingName NSIsIndeterminateBinding;
APPKIT_EXPORT NSBindingName NSLabelBinding;
APPKIT_EXPORT NSBindingName NSLocalizedKeyDictionaryBinding;
APPKIT_EXPORT NSBindingName NSManagedObjectContextBinding;
APPKIT_EXPORT NSBindingName NSMaxValueBinding;
APPKIT_EXPORT NSBindingName NSMaxWidthBinding;
APPKIT_EXPORT NSBindingName NSMaximumRecentsBinding;
APPKIT_EXPORT NSBindingName NSMinValueBinding;
APPKIT_EXPORT NSBindingName NSMinWidthBinding;
APPKIT_EXPORT NSBindingName NSMixedStateImageBinding;
APPKIT_EXPORT NSBindingName NSOffStateImageBinding;
APPKIT_EXPORT NSBindingName NSOnStateImageBinding;
APPKIT_EXPORT NSBindingName NSPositioningRectBinding;
APPKIT_EXPORT NSBindingName NSPredicateBinding;
APPKIT_EXPORT NSBindingName NSRecentSearchesBinding;
APPKIT_EXPORT NSBindingName NSRepresentedFilenameBinding;
APPKIT_EXPORT NSBindingName NSRowHeightBinding;
APPKIT_EXPORT NSBindingName NSSelectedIdentifierBinding;
APPKIT_EXPORT NSBindingName NSSelectedIndexBinding;
APPKIT_EXPORT NSBindingName NSSelectedLabelBinding;
APPKIT_EXPORT NSBindingName NSSelectedObjectBinding;
APPKIT_EXPORT NSBindingName NSSelectedObjectsBinding;
APPKIT_EXPORT NSBindingName NSSelectedTagBinding;
APPKIT_EXPORT NSBindingName NSSelectedValueBinding;
APPKIT_EXPORT NSBindingName NSSelectedValuesBinding;
APPKIT_EXPORT NSBindingName NSSelectionIndexPathsBinding;
APPKIT_EXPORT NSBindingName NSSelectionIndexesBinding;
APPKIT_EXPORT NSBindingName NSSortDescriptorsBinding;
APPKIT_EXPORT NSBindingName NSTargetBinding;
APPKIT_EXPORT NSBindingName NSTextColorBinding;
APPKIT_EXPORT NSBindingName NSTitleBinding;
APPKIT_EXPORT NSBindingName NSToolTipBinding;
APPKIT_EXPORT NSBindingName NSTransparentBinding;
APPKIT_EXPORT NSBindingName NSValueBinding;
APPKIT_EXPORT NSBindingName NSValuePathBinding;
APPKIT_EXPORT NSBindingName NSValueURLBinding;
APPKIT_EXPORT NSBindingName NSVisibleBinding;
APPKIT_EXPORT NSBindingName NSWarningValueBinding;
APPKIT_EXPORT NSBindingName NSWidthBinding;

APPKIT_EXPORT NSBindingOption NSAllowsEditingMultipleValuesSelectionBindingOption;
APPKIT_EXPORT NSBindingOption NSAllowsNullArgumentBindingOption;
APPKIT_EXPORT NSBindingOption NSAlwaysPresentsApplicationModalAlertsBindingOption;
APPKIT_EXPORT NSBindingOption NSConditionallySetsEditableBindingOption;
APPKIT_EXPORT NSBindingOption NSConditionallySetsEnabledBindingOption;
APPKIT_EXPORT NSBindingOption NSConditionallySetsHiddenBindingOption;
APPKIT_EXPORT NSBindingOption NSContentPlacementTagBindingOption;
APPKIT_EXPORT NSBindingOption NSContinuouslyUpdatesValueBindingOption;
APPKIT_EXPORT NSBindingOption NSCreatesSortDescriptorBindingOption;
APPKIT_EXPORT NSBindingOption NSDeletesObjectsOnRemoveBindingsOption;
APPKIT_EXPORT NSBindingOption NSDisplayNameBindingOption;
APPKIT_EXPORT NSBindingOption NSDisplayPatternBindingOption;
APPKIT_EXPORT NSBindingOption NSHandlesContentAsCompoundValueBindingOption;
APPKIT_EXPORT NSBindingOption NSInsertsNullPlaceholderBindingOption;
APPKIT_EXPORT NSBindingOption NSInvokesSeparatelyWithArrayObjectsBindingOption;
APPKIT_EXPORT NSBindingOption NSMultipleValuesPlaceholderBindingOption;
APPKIT_EXPORT NSBindingOption NSNoSelectionPlaceholderBindingOption;
APPKIT_EXPORT NSBindingOption NSNotApplicablePlaceholderBindingOption;
APPKIT_EXPORT NSBindingOption NSNullPlaceholderBindingOption;
APPKIT_EXPORT NSBindingOption NSPredicateFormatBindingOption;
APPKIT_EXPORT NSBindingOption NSRaisesForNotApplicableKeysBindingOption;
APPKIT_EXPORT NSBindingOption NSSelectorNameBindingOption;
APPKIT_EXPORT NSBindingOption NSSelectsAllWhenSettingContentBindingOption;
APPKIT_EXPORT NSBindingOption NSValidatesImmediatelyBindingOption;
APPKIT_EXPORT NSBindingOption NSValueTransformerBindingOption;
APPKIT_EXPORT NSBindingOption NSValueTransformerNameBindingOption;

@interface NSObject (NSKeyValueBindingCreation)

@property(readonly, copy) NSArray<NSString *> *exposedBindings;

@end
