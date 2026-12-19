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

#import <AppKit/NSKeyValueBinding.h>

NSBindingInfoKey NSObservedObjectKey = @"NSObservedObject";
NSBindingInfoKey NSObservedKeyPathKey = @"NSObservedKeyPath";
NSBindingInfoKey NSOptionsKey = @"NSOptions";

// QUIRK: the values of these constants are not in the public header. Evidence: black-box observation, a program that
// reads each exported constant with the public dlsym, on macOS 26.1 arm64 (tier 2); NSContentArrayForMultipleSelectionBinding
// was also observed on macOS 26.7.3 and 10.14.4. Tests: tests/appkit-binding-names-public.m,
// tests/appkit-text-content-type-constants.m (NSContentArrayForMultipleSelectionBinding)
NSBindingName NSAlignmentBinding = @"alignment";
NSBindingName NSAlternateImageBinding = @"alternateImage";
NSBindingName NSAlternateTitleBinding = @"alternateTitle";
NSBindingName NSAnimateBinding = @"animate";
NSBindingName NSAnimationDelayBinding = @"animationDelay";
NSBindingName NSArgumentBinding = @"argument";
NSBindingName NSAttributedStringBinding = @"attributedString";
NSBindingName NSContentArrayBinding = @"contentArray";
NSBindingName NSContentArrayForMultipleSelectionBinding = @"contentArrayForMultipleSelection";
NSBindingName NSContentBinding = @"content";
NSBindingName NSContentDictionaryBinding = @"contentDictionary";
NSBindingName NSContentHeightBinding = @"contentHeight";
NSBindingName NSContentObjectBinding = @"contentObject";
NSBindingName NSContentObjectsBinding = @"contentObjects";
NSBindingName NSContentSetBinding = @"contentSet";
NSBindingName NSContentValuesBinding = @"contentValues";
NSBindingName NSContentWidthBinding = @"contentWidth";
NSBindingName NSCriticalValueBinding = @"criticalValue";
NSBindingName NSDataBinding = @"data";
NSBindingName NSDisplayPatternTitleBinding = @"displayPatternTitle";
NSBindingName NSDisplayPatternValueBinding = @"displayPatternValue";
NSBindingName NSDocumentEditedBinding = @"documentEdited";
NSBindingName NSDoubleClickArgumentBinding = @"doubleClickArgument";
NSBindingName NSDoubleClickTargetBinding = @"doubleClickTarget";
NSBindingName NSEditableBinding = @"editable";
NSBindingName NSEnabledBinding = @"enabled";
NSBindingName NSExcludedKeysBinding = @"excludedKeys";
NSBindingName NSFilterPredicateBinding = @"filterPredicate";
NSBindingName NSFontBinding = @"font";
NSBindingName NSFontBoldBinding = @"fontBold";
NSBindingName NSFontFamilyNameBinding = @"fontFamilyName";
NSBindingName NSFontItalicBinding = @"fontItalic";
NSBindingName NSFontNameBinding = @"fontName";
NSBindingName NSFontSizeBinding = @"fontSize";
NSBindingName NSHeaderTitleBinding = @"headerTitle";
NSBindingName NSHiddenBinding = @"hidden";
NSBindingName NSImageBinding = @"image";
NSBindingName NSIncludedKeysBinding = @"includedKeys";
NSBindingName NSInitialKeyBinding = @"initialKey";
NSBindingName NSInitialValueBinding = @"initialValue";
NSBindingName NSIsIndeterminateBinding = @"isIndeterminate";
NSBindingName NSLabelBinding = @"label";
NSBindingName NSLocalizedKeyDictionaryBinding = @"localizedKeyDictionary";
NSBindingName NSManagedObjectContextBinding = @"managedObjectContext";
NSBindingName NSMaximumRecentsBinding = @"maximumRecents";
NSBindingName NSMaxValueBinding = @"maxValue";
NSBindingName NSMaxWidthBinding = @"maxWidth";
NSBindingName NSMinValueBinding = @"minValue";
NSBindingName NSMinWidthBinding = @"minWidth";
NSBindingName NSMixedStateImageBinding = @"mixedStateImage";
NSBindingName NSOffStateImageBinding = @"offStateImage";
NSBindingName NSOnStateImageBinding = @"onStateImage";
NSBindingName NSPositioningRectBinding = @"positioningRect";
NSBindingName NSPredicateBinding = @"predicate";
NSBindingName NSRecentSearchesBinding = @"recentSearches";
NSBindingName NSRepresentedFilenameBinding = @"representedFilename";
NSBindingName NSRowHeightBinding = @"rowHeight";
NSBindingName NSSelectedIdentifierBinding = @"selectedIdentifier";
NSBindingName NSSelectedIndexBinding = @"selectedIndex";
NSBindingName NSSelectedLabelBinding = @"selectedLabel";
NSBindingName NSSelectedObjectBinding = @"selectedObject";
NSBindingName NSSelectedObjectsBinding = @"selectedObjects";
NSBindingName NSSelectedTagBinding = @"selectedTag";
NSBindingName NSSelectedValueBinding = @"selectedValue";
NSBindingName NSSelectedValuesBinding = @"selectedValues";
NSBindingName NSSelectionIndexesBinding = @"selectionIndexes";
NSBindingName NSSelectionIndexPathsBinding = @"selectionIndexPaths";
NSBindingName NSSortDescriptorsBinding = @"sortDescriptors";
NSBindingName NSTargetBinding = @"target";
NSBindingName NSTextColorBinding = @"textColor";
NSBindingName NSTitleBinding = @"title";
NSBindingName NSToolTipBinding = @"toolTip";
NSBindingName NSTransparentBinding = @"transparent";
NSBindingName NSValueBinding = @"value";
NSBindingName NSValuePathBinding = @"valuePath";
NSBindingName NSValueURLBinding = @"valueURL";
NSBindingName NSVisibleBinding = @"visible";
NSBindingName NSWarningValueBinding = @"warningValue";
NSBindingName NSWidthBinding = @"width";

NSBindingOption NSAllowsEditingMultipleValuesSelectionBindingOption = @"NSAllowsEditingMultipleValuesSelection";
NSBindingOption NSAllowsNullArgumentBindingOption = @"NSAllowsNullArgument";
NSBindingOption NSAlwaysPresentsApplicationModalAlertsBindingOption = @"NSAlwaysPresentsApplicationModalAlerts";
NSBindingOption NSConditionallySetsEditableBindingOption = @"NSConditionallySetsEditable";
NSBindingOption NSConditionallySetsEnabledBindingOption = @"NSConditionallySetsEnabled";
NSBindingOption NSConditionallySetsHiddenBindingOption = @"NSConditionallySetsHidden";
NSBindingOption NSContentPlacementTagBindingOption = @"NSContentPlacementTag";
NSBindingOption NSContinuouslyUpdatesValueBindingOption = @"NSContinuouslyUpdatesValue";
NSBindingOption NSCreatesSortDescriptorBindingOption = @"NSCreatesSortDescriptor";
NSBindingOption NSDeletesObjectsOnRemoveBindingsOption = @"NSDeletesObjectsOnRemove";
NSBindingOption NSDisplayNameBindingOption = @"NSDisplayName";
NSBindingOption NSDisplayPatternBindingOption = @"NSDisplayPattern";
NSBindingOption NSHandlesContentAsCompoundValueBindingOption = @"NSHandlesContentAsCompoundValue";
NSBindingOption NSInsertsNullPlaceholderBindingOption = @"NSInsertsNullPlaceholder";
NSBindingOption NSInvokesSeparatelyWithArrayObjectsBindingOption = @"NSInvokesSeparatelyWithArrayObjects";
NSBindingOption NSMultipleValuesPlaceholderBindingOption = @"NSMultipleValuesPlaceholder";
NSBindingOption NSNoSelectionPlaceholderBindingOption = @"NSNoSelectionPlaceholder";
NSBindingOption NSNotApplicablePlaceholderBindingOption = @"NSNotApplicablePlaceholder";
NSBindingOption NSNullPlaceholderBindingOption = @"NSNullPlaceholder";
NSBindingOption NSPredicateFormatBindingOption = @"NSPredicateFormat";
NSBindingOption NSRaisesForNotApplicableKeysBindingOption = @"NSRaisesForNotApplicableKeys";
NSBindingOption NSSelectorNameBindingOption = @"NSSelectorName";
NSBindingOption NSSelectsAllWhenSettingContentBindingOption = @"NSSelectsAllWhenSettingContent";
NSBindingOption NSValidatesImmediatelyBindingOption = @"NSValidatesImmediately";
NSBindingOption NSValueTransformerBindingOption = @"NSValueTransformer";
NSBindingOption NSValueTransformerNameBindingOption = @"NSValueTransformerName";

// TODO: actually implement this stuff
@implementation NSObject (NSKeyValueBindingCreation)

- (NSArray<NSString *> *) exposedBindings
{
        return [NSArray array];
}

@end
