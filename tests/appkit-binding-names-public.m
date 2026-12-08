// Link with candidate AppKit; no windows are needed.
#import <AppKit/AppKit.h>
#include <stdio.h>

// Every public NSBindingName and NSBindingOption constant of AppKit/NSKeyValueBinding.h holds the string a
// black-box probe printed on macOS 26.1 (arm64): public dlsym of each exported constant, values not documented.
// The table names the constants directly, so a constant missing from the header fails to compile; the loop
// checks each value and that no two constants share a value within the bindings or within the options.
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define ROW(name, value) { #name, name, value }

typedef struct {
    const char *name;
    NSString *constant;
    NSString *expected;
} Row;

int main(void) {
    int failures = 0;
    @autoreleasepool {
        Row bindings[] = {
            ROW(NSAlignmentBinding, @"alignment"),
            ROW(NSAlternateImageBinding, @"alternateImage"),
            ROW(NSAlternateTitleBinding, @"alternateTitle"),
            ROW(NSAnimateBinding, @"animate"),
            ROW(NSAnimationDelayBinding, @"animationDelay"),
            ROW(NSArgumentBinding, @"argument"),
            ROW(NSAttributedStringBinding, @"attributedString"),
            ROW(NSContentArrayBinding, @"contentArray"),
            ROW(NSContentArrayForMultipleSelectionBinding, @"contentArrayForMultipleSelection"),
            ROW(NSContentBinding, @"content"),
            ROW(NSContentDictionaryBinding, @"contentDictionary"),
            ROW(NSContentHeightBinding, @"contentHeight"),
            ROW(NSContentObjectBinding, @"contentObject"),
            ROW(NSContentObjectsBinding, @"contentObjects"),
            ROW(NSContentSetBinding, @"contentSet"),
            ROW(NSContentValuesBinding, @"contentValues"),
            ROW(NSContentWidthBinding, @"contentWidth"),
            ROW(NSCriticalValueBinding, @"criticalValue"),
            ROW(NSDataBinding, @"data"),
            ROW(NSDisplayPatternTitleBinding, @"displayPatternTitle"),
            ROW(NSDisplayPatternValueBinding, @"displayPatternValue"),
            ROW(NSDocumentEditedBinding, @"documentEdited"),
            ROW(NSDoubleClickArgumentBinding, @"doubleClickArgument"),
            ROW(NSDoubleClickTargetBinding, @"doubleClickTarget"),
            ROW(NSEditableBinding, @"editable"),
            ROW(NSEnabledBinding, @"enabled"),
            ROW(NSExcludedKeysBinding, @"excludedKeys"),
            ROW(NSFilterPredicateBinding, @"filterPredicate"),
            ROW(NSFontBinding, @"font"),
            ROW(NSFontBoldBinding, @"fontBold"),
            ROW(NSFontFamilyNameBinding, @"fontFamilyName"),
            ROW(NSFontItalicBinding, @"fontItalic"),
            ROW(NSFontNameBinding, @"fontName"),
            ROW(NSFontSizeBinding, @"fontSize"),
            ROW(NSHeaderTitleBinding, @"headerTitle"),
            ROW(NSHiddenBinding, @"hidden"),
            ROW(NSImageBinding, @"image"),
            ROW(NSIncludedKeysBinding, @"includedKeys"),
            ROW(NSInitialKeyBinding, @"initialKey"),
            ROW(NSInitialValueBinding, @"initialValue"),
            ROW(NSIsIndeterminateBinding, @"isIndeterminate"),
            ROW(NSLabelBinding, @"label"),
            ROW(NSLocalizedKeyDictionaryBinding, @"localizedKeyDictionary"),
            ROW(NSManagedObjectContextBinding, @"managedObjectContext"),
            ROW(NSMaximumRecentsBinding, @"maximumRecents"),
            ROW(NSMaxValueBinding, @"maxValue"),
            ROW(NSMaxWidthBinding, @"maxWidth"),
            ROW(NSMinValueBinding, @"minValue"),
            ROW(NSMinWidthBinding, @"minWidth"),
            ROW(NSMixedStateImageBinding, @"mixedStateImage"),
            ROW(NSOffStateImageBinding, @"offStateImage"),
            ROW(NSOnStateImageBinding, @"onStateImage"),
            ROW(NSPositioningRectBinding, @"positioningRect"),
            ROW(NSPredicateBinding, @"predicate"),
            ROW(NSRecentSearchesBinding, @"recentSearches"),
            ROW(NSRepresentedFilenameBinding, @"representedFilename"),
            ROW(NSRowHeightBinding, @"rowHeight"),
            ROW(NSSelectedIdentifierBinding, @"selectedIdentifier"),
            ROW(NSSelectedIndexBinding, @"selectedIndex"),
            ROW(NSSelectedLabelBinding, @"selectedLabel"),
            ROW(NSSelectedObjectBinding, @"selectedObject"),
            ROW(NSSelectedObjectsBinding, @"selectedObjects"),
            ROW(NSSelectedTagBinding, @"selectedTag"),
            ROW(NSSelectedValueBinding, @"selectedValue"),
            ROW(NSSelectedValuesBinding, @"selectedValues"),
            ROW(NSSelectionIndexesBinding, @"selectionIndexes"),
            ROW(NSSelectionIndexPathsBinding, @"selectionIndexPaths"),
            ROW(NSSortDescriptorsBinding, @"sortDescriptors"),
            ROW(NSTargetBinding, @"target"),
            ROW(NSTextColorBinding, @"textColor"),
            ROW(NSTitleBinding, @"title"),
            ROW(NSToolTipBinding, @"toolTip"),
            ROW(NSTransparentBinding, @"transparent"),
            ROW(NSValueBinding, @"value"),
            ROW(NSValuePathBinding, @"valuePath"),
            ROW(NSValueURLBinding, @"valueURL"),
            ROW(NSVisibleBinding, @"visible"),
            ROW(NSWarningValueBinding, @"warningValue"),
            ROW(NSWidthBinding, @"width"),
        };
        Row options[] = {
            ROW(NSAllowsEditingMultipleValuesSelectionBindingOption, @"NSAllowsEditingMultipleValuesSelection"),
            ROW(NSAllowsNullArgumentBindingOption, @"NSAllowsNullArgument"),
            ROW(NSAlwaysPresentsApplicationModalAlertsBindingOption, @"NSAlwaysPresentsApplicationModalAlerts"),
            ROW(NSConditionallySetsEditableBindingOption, @"NSConditionallySetsEditable"),
            ROW(NSConditionallySetsEnabledBindingOption, @"NSConditionallySetsEnabled"),
            ROW(NSConditionallySetsHiddenBindingOption, @"NSConditionallySetsHidden"),
            ROW(NSContentPlacementTagBindingOption, @"NSContentPlacementTag"),
            ROW(NSContinuouslyUpdatesValueBindingOption, @"NSContinuouslyUpdatesValue"),
            ROW(NSCreatesSortDescriptorBindingOption, @"NSCreatesSortDescriptor"),
            ROW(NSDeletesObjectsOnRemoveBindingsOption, @"NSDeletesObjectsOnRemove"),
            ROW(NSDisplayNameBindingOption, @"NSDisplayName"),
            ROW(NSDisplayPatternBindingOption, @"NSDisplayPattern"),
            ROW(NSHandlesContentAsCompoundValueBindingOption, @"NSHandlesContentAsCompoundValue"),
            ROW(NSInsertsNullPlaceholderBindingOption, @"NSInsertsNullPlaceholder"),
            ROW(NSInvokesSeparatelyWithArrayObjectsBindingOption, @"NSInvokesSeparatelyWithArrayObjects"),
            ROW(NSMultipleValuesPlaceholderBindingOption, @"NSMultipleValuesPlaceholder"),
            ROW(NSNoSelectionPlaceholderBindingOption, @"NSNoSelectionPlaceholder"),
            ROW(NSNotApplicablePlaceholderBindingOption, @"NSNotApplicablePlaceholder"),
            ROW(NSNullPlaceholderBindingOption, @"NSNullPlaceholder"),
            ROW(NSPredicateFormatBindingOption, @"NSPredicateFormat"),
            ROW(NSRaisesForNotApplicableKeysBindingOption, @"NSRaisesForNotApplicableKeys"),
            ROW(NSSelectorNameBindingOption, @"NSSelectorName"),
            ROW(NSSelectsAllWhenSettingContentBindingOption, @"NSSelectsAllWhenSettingContent"),
            ROW(NSValidatesImmediatelyBindingOption, @"NSValidatesImmediately"),
            ROW(NSValueTransformerBindingOption, @"NSValueTransformer"),
            ROW(NSValueTransformerNameBindingOption, @"NSValueTransformerName"),
        };
        Row *tables[] = { bindings, options };
        size_t counts[] = { sizeof(bindings) / sizeof(bindings[0]), sizeof(options) / sizeof(options[0]) };
        CHECK(counts[0] == 79 && counts[1] == 26);
        for (size_t t = 0; t < 2; t++) {
            NSMutableSet *seen = [NSMutableSet set];
            for (size_t i = 0; i < counts[t]; i++) {
                Row row = tables[t][i];
                if (![row.constant isEqualToString:row.expected]) {
                    printf("FAIL: %s is \"%s\", expected \"%s\"\n", row.name, [row.constant UTF8String], [row.expected UTF8String]);
                    failures++;
                }
                CHECK(![seen containsObject:row.expected]);
                [seen addObject:row.expected];
            }
        }
    }
    if (failures == 0) printf("PASS: public binding names and options\n");
    return failures ? 1 : 0;
}
