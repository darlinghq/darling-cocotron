/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The accessibility string constants of the public API that were not declared before carry the documented
// values (observed by printing them on macOS 26.7.3), the typed constants can be stored in the typed names
// Swift nests under NSAccessibility, and the value-set enums have their public values.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
static void expect(BOOL condition, const char *label)
{
    if (!condition)
        printf("FAIL %s\n", label);
    failures += !condition;
}

static const struct {
    NSString *const *constant;
    const char *name;
    const char *value;
} constants[] = {
    {&NSAccessibilityAlternateUIVisibleAttribute, "NSAccessibilityAlternateUIVisibleAttribute", "AXAlternateUIVisible"},
    {&NSAccessibilityAnnotationElement, "NSAccessibilityAnnotationElement", "AXAnnotationElement"},
    {&NSAccessibilityAnnotationLabel, "NSAccessibilityAnnotationLabel", "AXAnnotationLabel"},
    {&NSAccessibilityAnnotationLocation, "NSAccessibilityAnnotationLocation", "AXAnnotationLocation"},
    {&NSAccessibilityAnnotationTextAttribute, "NSAccessibilityAnnotationTextAttribute", "AXAnnotation"},
    {&NSAccessibilityAnyTypeSearchKey, "NSAccessibilityAnyTypeSearchKey", "AXAnyTypeSearchKey"},
    {&NSAccessibilityArticleSearchKey, "NSAccessibilityArticleSearchKey", "AXArticleSearchKey"},
    {&NSAccessibilityAutoInteractableAttribute, "NSAccessibilityAutoInteractableAttribute", "AXAutoInteractable"},
    {&NSAccessibilityAutocorrectedTextAttribute, "NSAccessibilityAutocorrectedTextAttribute", "AXAutocorrected"},
    {&NSAccessibilityAutocorrectionOccurredNotification, "NSAccessibilityAutocorrectionOccurredNotification", "AXAutocorrectionOccurred"},
    {&NSAccessibilityBlockQuoteLevelAttribute, "NSAccessibilityBlockQuoteLevelAttribute", "AXBlockQuoteLevel"},
    {&NSAccessibilityBlockquoteSameLevelSearchKey, "NSAccessibilityBlockquoteSameLevelSearchKey", "AXBlockquoteSameLevelSearchKey"},
    {&NSAccessibilityBlockquoteSearchKey, "NSAccessibilityBlockquoteSearchKey", "AXBlockquoteSearchKey"},
    {&NSAccessibilityBoldFontSearchKey, "NSAccessibilityBoldFontSearchKey", "AXBoldFontSearchKey"},
    {&NSAccessibilityButtonSearchKey, "NSAccessibilityButtonSearchKey", "AXButtonSearchKey"},
    {&NSAccessibilityCheckBoxSearchKey, "NSAccessibilityCheckBoxSearchKey", "AXCheckBoxSearchKey"},
    {&NSAccessibilityChildrenInNavigationOrderAttribute, "NSAccessibilityChildrenInNavigationOrderAttribute", "AXChildrenInNavigationOrder"},
    {&NSAccessibilityCollectionListSubrole, "NSAccessibilityCollectionListSubrole", "AXCollectionList"},
    {&NSAccessibilityContainsProtectedContentAttribute, "NSAccessibilityContainsProtectedContentAttribute", "AXContainsProtectedContent"},
    {&NSAccessibilityControlSearchKey, "NSAccessibilityControlSearchKey", "AXControlSearchKey"},
    {&NSAccessibilityCustomTextAttribute, "NSAccessibilityCustomTextAttribute", "AXCustom"},
    {&NSAccessibilityDateTimeAreaRole, "NSAccessibilityDateTimeAreaRole", "AXDateTimeArea"},
    {&NSAccessibilityDateTimeComponentsAttribute, "NSAccessibilityDateTimeComponentsAttribute", "AXDateTimeComponents"},
    {&NSAccessibilityDescriptionListSubrole, "NSAccessibilityDescriptionListSubrole", "AXDescriptionList"},
    {&NSAccessibilityDifferentTypeSearchKey, "NSAccessibilityDifferentTypeSearchKey", "AXDifferentTypeSearchKey"},
    {&NSAccessibilityDraggingDestinationDragAcceptedNotification, "NSAccessibilityDraggingDestinationDragAcceptedNotification", "AXDraggingDestinationDragAccepted"},
    {&NSAccessibilityDraggingDestinationDragNotAcceptedNotification, "NSAccessibilityDraggingDestinationDragNotAcceptedNotification", "AXDraggingDestinationDragNotAccepted"},
    {&NSAccessibilityDraggingDestinationDropAllowedNotification, "NSAccessibilityDraggingDestinationDropAllowedNotification", "AXDraggingDestinationDropAllowed"},
    {&NSAccessibilityDraggingDestinationDropNotAllowedNotification, "NSAccessibilityDraggingDestinationDropNotAllowedNotification", "AXDraggingDestinationDropNotAllowed"},
    {&NSAccessibilityDraggingSourceDragBeganNotification, "NSAccessibilityDraggingSourceDragBeganNotification", "AXDraggingSourceDragBegan"},
    {&NSAccessibilityDraggingSourceDragEndedNotification, "NSAccessibilityDraggingSourceDragEndedNotification", "AXDraggingSourceDragEnded"},
    {&NSAccessibilityEmbeddedImageDescriptionAttribute, "NSAccessibilityEmbeddedImageDescriptionAttribute", "AXEmbeddedImageDescription"},
    {&NSAccessibilityExtrasMenuBarAttribute, "NSAccessibilityExtrasMenuBarAttribute", "AXExtrasMenuBar"},
    {&NSAccessibilityFontBoldAttribute, "NSAccessibilityFontBoldAttribute", "AXFontBold"},
    {&NSAccessibilityFontChangeSearchKey, "NSAccessibilityFontChangeSearchKey", "AXFontChangeSearchKey"},
    {&NSAccessibilityFontColorChangeSearchKey, "NSAccessibilityFontColorChangeSearchKey", "AXFontColorChangeSearchKey"},
    {&NSAccessibilityFontItalicAttribute, "NSAccessibilityFontItalicAttribute", "AXFontItalic"},
    {&NSAccessibilityFrameSearchKey, "NSAccessibilityFrameSearchKey", "AXFrameSearchKey"},
    {&NSAccessibilityGraphicSearchKey, "NSAccessibilityGraphicSearchKey", "AXGraphicSearchKey"},
    {&NSAccessibilityHeadingLevel1SearchKey, "NSAccessibilityHeadingLevel1SearchKey", "AXHeadingLevel1SearchKey"},
    {&NSAccessibilityHeadingLevel2SearchKey, "NSAccessibilityHeadingLevel2SearchKey", "AXHeadingLevel2SearchKey"},
    {&NSAccessibilityHeadingLevel3SearchKey, "NSAccessibilityHeadingLevel3SearchKey", "AXHeadingLevel3SearchKey"},
    {&NSAccessibilityHeadingLevel4SearchKey, "NSAccessibilityHeadingLevel4SearchKey", "AXHeadingLevel4SearchKey"},
    {&NSAccessibilityHeadingLevel5SearchKey, "NSAccessibilityHeadingLevel5SearchKey", "AXHeadingLevel5SearchKey"},
    {&NSAccessibilityHeadingLevel6SearchKey, "NSAccessibilityHeadingLevel6SearchKey", "AXHeadingLevel6SearchKey"},
    {&NSAccessibilityHeadingLevelAttribute, "NSAccessibilityHeadingLevelAttribute", "AXHeadingLevel"},
    {&NSAccessibilityHeadingRole, "NSAccessibilityHeadingRole", "AXHeading"},
    {&NSAccessibilityHeadingSameLevelSearchKey, "NSAccessibilityHeadingSameLevelSearchKey", "AXHeadingSameLevelSearchKey"},
    {&NSAccessibilityHeadingSearchKey, "NSAccessibilityHeadingSearchKey", "AXHeadingSearchKey"},
    {&NSAccessibilityIndexForChildUIElementAttribute, "NSAccessibilityIndexForChildUIElementAttribute", "AXIndexForChildUIElement"},
    {&NSAccessibilityIndexForChildUIElementInNavigationOrderAttribute, "NSAccessibilityIndexForChildUIElementInNavigationOrderAttribute", "AXIndexForChildUIElementInNavigationOrder"},
    {&NSAccessibilityItalicFontSearchKey, "NSAccessibilityItalicFontSearchKey", "AXItalicFontSearchKey"},
    {&NSAccessibilityKeyboardFocusableSearchKey, "NSAccessibilityKeyboardFocusableSearchKey", "AXKeyboardFocusableSearchKey"},
    {&NSAccessibilityLandmarkSearchKey, "NSAccessibilityLandmarkSearchKey", "AXLandmarkSearchKey"},
    {&NSAccessibilityLanguageAttribute, "NSAccessibilityLanguageAttribute", "AXLanguage"},
    {&NSAccessibilityLanguageTextAttribute, "NSAccessibilityLanguageTextAttribute", "AXLanguage"},
    {&NSAccessibilityLinkSearchKey, "NSAccessibilityLinkSearchKey", "AXLinkSearchKey"},
    {&NSAccessibilityListItemIndexTextAttribute, "NSAccessibilityListItemIndexTextAttribute", "AXListItemIndex"},
    {&NSAccessibilityListItemLevelTextAttribute, "NSAccessibilityListItemLevelTextAttribute", "AXListItemLevel"},
    {&NSAccessibilityListItemPrefixTextAttribute, "NSAccessibilityListItemPrefixTextAttribute", "AXListItemPrefix"},
    {&NSAccessibilityListMarkerRole, "NSAccessibilityListMarkerRole", "AXListMarker"},
    {&NSAccessibilityListSearchKey, "NSAccessibilityListSearchKey", "AXListSearchKey"},
    {&NSAccessibilityLiveRegionSearchKey, "NSAccessibilityLiveRegionSearchKey", "AXLiveRegionSearchKey"},
    {&NSAccessibilityMisspelledWordSearchKey, "NSAccessibilityMisspelledWordSearchKey", "AXMisspelledWordSearchKey"},
    {&NSAccessibilityOutlineSearchKey, "NSAccessibilityOutlineSearchKey", "AXOutlineSearchKey"},
    {&NSAccessibilityPageRole, "NSAccessibilityPageRole", "AXPage"},
    {&NSAccessibilityPathAttribute, "NSAccessibilityPathAttribute", "AXPath"},
    {&NSAccessibilityPlainTextSearchKey, "NSAccessibilityPlainTextSearchKey", "AXPlainTextSearchKey"},
    {&NSAccessibilityPopoverRole, "NSAccessibilityPopoverRole", "AXPopover"},
    {&NSAccessibilityRadioGroupSearchKey, "NSAccessibilityRadioGroupSearchKey", "AXRadioGroupSearchKey"},
    {&NSAccessibilityResultsForSearchPredicateParameterizedAttribute, "NSAccessibilityResultsForSearchPredicateParameterizedAttribute", "AXResultsForSearchPredicate"},
    {&NSAccessibilitySameTypeSearchKey, "NSAccessibilitySameTypeSearchKey", "AXSameTypeSearchKey"},
    {&NSAccessibilityScrollToVisibleAction, "NSAccessibilityScrollToVisibleAction", "AXScrollToVisible"},
    {&NSAccessibilitySearchCurrentElementKey, "NSAccessibilitySearchCurrentElementKey", "AXStartElement"},
    {&NSAccessibilitySearchCurrentRangeKey, "NSAccessibilitySearchCurrentRangeKey", "AXStartRange"},
    {&NSAccessibilitySearchDirectionKey, "NSAccessibilitySearchDirectionKey", "AXDirection"},
    {&NSAccessibilitySearchDirectionNext, "NSAccessibilitySearchDirectionNext", "AXDirectionNext"},
    {&NSAccessibilitySearchDirectionPrevious, "NSAccessibilitySearchDirectionPrevious", "AXDirectionPrevious"},
    {&NSAccessibilitySearchIdentifiersKey, "NSAccessibilitySearchIdentifiersKey", "AXSearchKey"},
    {&NSAccessibilitySearchResultDescriptionOverrideKey, "NSAccessibilitySearchResultDescriptionOverrideKey", "AXSearchResultDescriptionOverride"},
    {&NSAccessibilitySearchResultElementKey, "NSAccessibilitySearchResultElementKey", "AXSearchResultElement"},
    {&NSAccessibilitySearchResultLoaderKey, "NSAccessibilitySearchResultLoaderKey", "AXSearchResultLoader"},
    {&NSAccessibilitySearchResultRangeKey, "NSAccessibilitySearchResultRangeKey", "AXSearchResultRange"},
    {&NSAccessibilitySearchResultsLimitKey, "NSAccessibilitySearchResultsLimitKey", "AXResultsLimit"},
    {&NSAccessibilitySearchTextKey, "NSAccessibilitySearchTextKey", "AXSearchText"},
    {&NSAccessibilitySectionListSubrole, "NSAccessibilitySectionListSubrole", "AXSectionList"},
    {&NSAccessibilitySharedFocusElementsAttribute, "NSAccessibilitySharedFocusElementsAttribute", "AXSharedFocusElements"},
    {&NSAccessibilityStaticTextSearchKey, "NSAccessibilityStaticTextSearchKey", "AXStaticTextSearchKey"},
    {&NSAccessibilityStyleChangeSearchKey, "NSAccessibilityStyleChangeSearchKey", "AXStyleChangeSearchKey"},
    {&NSAccessibilitySuggestionSubrole, "NSAccessibilitySuggestionSubrole", "AXSuggestion"},
    {&NSAccessibilitySwitchSubrole, "NSAccessibilitySwitchSubrole", "AXSwitch"},
    {&NSAccessibilityTableSameLevelSearchKey, "NSAccessibilityTableSameLevelSearchKey", "AXTableSameLevelSearchKey"},
    {&NSAccessibilityTableSearchKey, "NSAccessibilityTableSearchKey", "AXTableSearchKey"},
    {&NSAccessibilityTextAlignmentAttribute, "NSAccessibilityTextAlignmentAttribute", "AXATextAlignmentValue"},
    {&NSAccessibilityTextCompletionAttribute, "NSAccessibilityTextCompletionAttribute", "AXTextCompletion"},
    {&NSAccessibilityTextFieldSearchKey, "NSAccessibilityTextFieldSearchKey", "AXTextFieldSearchKey"},
    {&NSAccessibilityTextInputMarkedRangeAttribute, "NSAccessibilityTextInputMarkedRangeAttribute", "AXTextInputMarkedRange"},
    {&NSAccessibilityTextInputMarkingSessionBeganNotification, "NSAccessibilityTextInputMarkingSessionBeganNotification", "AXTextInputMarkingSessionBegan"},
    {&NSAccessibilityTextInputMarkingSessionEndedNotification, "NSAccessibilityTextInputMarkingSessionEndedNotification", "AXTextInputMarkingSessionEnded"},
    {&NSAccessibilityTextStateChangeTypeKey, "NSAccessibilityTextStateChangeTypeKey", "AXTextStateChangeType"},
    {&NSAccessibilityTextStateSyncKey, "NSAccessibilityTextStateSyncKey", "AXTextStateSync"},
    {&NSAccessibilityUIElementsForSearchPredicateParameterizedAttribute, "NSAccessibilityUIElementsForSearchPredicateParameterizedAttribute", "AXUIElementsForSearchPredicate"},
    {&NSAccessibilityUnderlineSearchKey, "NSAccessibilityUnderlineSearchKey", "AXUnderlineSearchKey"},
    {&NSAccessibilityUnvisitedLinkSearchKey, "NSAccessibilityUnvisitedLinkSearchKey", "AXUnvisitedLinkSearchKey"},
    {&NSAccessibilityVisitedAttribute, "NSAccessibilityVisitedAttribute", "AXVisited"},
    {&NSAccessibilityVisitedLinkSearchKey, "NSAccessibilityVisitedLinkSearchKey", "AXVisitedLinkSearchKey"},
    {&NSAccessibilityWebAreaRole, "NSAccessibilityWebAreaRole", "AXWebArea"},
};

int main(void)
{
    for (size_t i = 0; i < sizeof(constants) / sizeof(constants[0]); i++) {
        NSString *value = *constants[i].constant;
        expect(value != nil && strcmp([value UTF8String], constants[i].value) == 0, constants[i].name);
    }

    NSAccessibilityRole role = NSAccessibilityButtonRole;
    NSAccessibilityAttributeName attribute = NSAccessibilityRoleAttribute;
    NSAccessibilityActionName action = NSAccessibilityPressAction;
    NSAccessibilityNotificationName notification = NSAccessibilityLayoutChangedNotification;
    expect([role isEqualToString: @"AXButton"], "role constant");
    expect([attribute isEqualToString: @"AXRole"], "attribute constant");
    expect([action isEqualToString: @"AXPress"], "action constant");
    expect([notification isEqualToString: @"AXLayoutChanged"], "notification constant");

    expect(NSAccessibilityOrientationUnknown == 0 && NSAccessibilityOrientationVertical == 1 &&
                   NSAccessibilityOrientationHorizontal == 2,
           "orientation values");
    expect(NSAccessibilitySortDirectionUnknown == 0 && NSAccessibilitySortDirectionAscending == 1 &&
                   NSAccessibilitySortDirectionDescending == 2,
           "sort direction values");
    expect(NSAccessibilityUnitsUnknown == 0 && NSAccessibilityUnitsInches == 1 && NSAccessibilityUnitsCentimeters == 2 &&
                   NSAccessibilityUnitsPoints == 3 && NSAccessibilityUnitsPicas == 4,
           "units values");
    expect(NSAccessibilityRulerMarkerTypeUnknown == 0 && NSAccessibilityRulerMarkerTypeTabStopLeft == 1 &&
                   NSAccessibilityRulerMarkerTypeTabStopRight == 2 && NSAccessibilityRulerMarkerTypeTabStopCenter == 3 &&
                   NSAccessibilityRulerMarkerTypeTabStopDecimal == 4 && NSAccessibilityRulerMarkerTypeIndentHead == 5 &&
                   NSAccessibilityRulerMarkerTypeIndentTail == 6 && NSAccessibilityRulerMarkerTypeIndentFirstLine == 7,
           "ruler marker type values");
    expect(NSAccessibilityAnnotationPositionFullRange == 0 && NSAccessibilityAnnotationPositionStart == 1 &&
                   NSAccessibilityAnnotationPositionEnd == 2,
           "annotation position values");
    expect(NSAccessibilityPriorityLow == 10 && NSAccessibilityPriorityMedium == 50 && NSAccessibilityPriorityHigh == 90,
           "priority level values");

    printf(failures ? "FAILED\n" : "ALL PASSED\n");
    return failures != 0;
}
