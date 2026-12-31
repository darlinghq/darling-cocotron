#import <AppKit/AppKitExport.h>
#import <Foundation/NSString.h>
#import <AppKit/NSAccessibility.h>
#import <AppKit/NSAccessibilityConstants.h>
#import <AppKit/NSErrors.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow.h>
#include <dlfcn.h>
#include <pthread.h>
#import <AppKit/NSPrivateConstants.h>
#import "NSAccessibilityServer.h"
#import "NSAccessibilityStorage.h"
#include <HIServices/AXError.h>

NSString *const NSAccessibilityChildrenAttribute =
        @"AXChildren";
NSString *const NSAccessibilityContentsAttribute =
        @"AXContents";
NSString *const NSAccessibilityDescriptionAttribute =
        @"AXDescription";
NSString *const NSAccessibilityEnabledAttribute =
        @"AXEnabled";
NSString *const NSAccessibilityFocusedAttribute =
        @"AXFocused";
NSString *const NSAccessibilityRequiredAttribute = @"AXRequired";
NSString *const NSAccessibilityHelpAttribute = @"AXHelp";
NSString *const NSAccessibilityMaxValueAttribute =
        @"AXMaxValue";
NSString *const NSAccessibilityMinValueAttribute =
        @"AXMinValue";
NSString *const NSAccessibilityParentAttribute =
        @"AXParent";
NSString *const NSAccessibilityPositionAttribute =
        @"AXPosition";
NSString *const NSAccessibilityRoleAttribute = @"AXRole";
NSString *const NSAccessibilityRoleDescriptionAttribute =
        @"AXRoleDescription";
NSString *const NSAccessibilitySelectedChildrenAttribute =
        @"AXSelectedChildren";
NSString *const NSAccessibilityShownMenuAttribute =
        @"AXShownMenuUIElement";
NSString *const NSAccessibilitySizeAttribute = @"AXSize";
NSString *const NSAccessibilitySubroleAttribute =
        @"AXSubrole";
NSString *const NSAccessibilityTitleAttribute =
        @"AXTitle";
NSString *const NSAccessibilityTopLevelUIElementAttribute =
        @"AXTopLevelUIElement";
NSString *const NSAccessibilityValueAttribute =
        @"AXValue";
NSString *const NSAccessibilityValueDescriptionAttribute =
        @"AXValueDescription";
NSString *const NSAccessibilityVisibleChildrenAttribute =
        @"AXVisibleChildren";
NSString *const NSAccessibilityWindowAttribute =
        @"AXWindow";
NSString *const NSAccessibilityIdentifierAttribute =
        @"AXIdentifier";

NSString *const NSAccessibilityInsertionPointLineNumberAttribute =
        @"AXInsertionPointLineNumber";
NSString *const NSAccessibilityNumberOfCharactersAttribute =
        @"AXNumberOfCharacters";
NSString *const NSAccessibilitySelectedTextAttribute =
        @"AXSelectedText";
NSString *const NSAccessibilitySelectedTextRangeAttribute =
        @"AXSelectedTextRange";
NSString *const NSAccessibilitySelectedTextRangesAttribute =
        @"AXSelectedTextRanges";
NSString *const NSAccessibilitySharedCharacterRangeAttribute =
        @"AXSharedCharacterRange";
NSString *const NSAccessibilitySharedTextUIElementsAttribute =
        @"AXSharedTextUIElements";
NSString *const NSAccessibilityVisibleCharacterRangeAttribute =
        @"AXVisibleCharacterRange";

NSString *const NSAccessibilityAttributedStringForRangeParameterizedAttribute =
        @"AXAttributedStringForRange";
NSString *const NSAccessibilityBoundsForRangeParameterizedAttribute =
        @"AXBoundsForRange";
NSString *const NSAccessibilityLineForIndexParameterizedAttribute =
        @"AXLineForIndex";
NSString *const NSAccessibilityRTFForRangeParameterizedAttribute =
        @"AXRTFForRange";
NSString *const NSAccessibilityRangeForIndexParameterizedAttribute =
        @"AXRangeForIndex";
NSString *const NSAccessibilityRangeForLineParameterizedAttribute =
        @"AXRangeForLine";
NSString *const NSAccessibilityRangeForPositionParameterizedAttribute =
        @"AXRangeForPosition";
NSString *const NSAccessibilityStringForRangeParameterizedAttribute =
        @"AXStringForRange";
NSString *const NSAccessibilityStyleRangeForIndexParameterizedAttribute =
        @"AXStyleRangeForIndex";

NSString *const NSAccessibilityAttachmentTextAttribute =
        @"AXAttachment";
NSString *const NSAccessibilityBackgroundColorTextAttribute =
        @"AXBackgroundColor";
NSString *const NSAccessibilityFontFamilyKey = @"AXFontFamily";
NSString *const NSAccessibilityFontNameKey = @"AXFontName";
NSString *const NSAccessibilityFontSizeKey = @"AXFontSize";
NSString *const NSAccessibilityFontTextAttribute =
        @"AXFont";
NSString *const NSAccessibilityForegroundColorTextAttribute =
        @"AXForegroundColor";
NSString *const NSAccessibilityLinkTextAttribute =
        @"AXLink";
NSAttributedStringKey const NSAccessibilityMarkedMisspelledTextAttribute = @"AXMarkedMisspelled";
NSString *const NSAccessibilityMisspelledTextAttribute =
        @"AXMisspelled";
NSString *const NSAccessibilityShadowTextAttribute =
        @"AXShadow";
NSString *const NSAccessibilityStrikethroughColorTextAttribute =
        @"AXStrikethroughColor";
NSString *const NSAccessibilityStrikethroughTextAttribute =
        @"AXStrikethrough";
NSString *const NSAccessibilitySuperscriptTextAttribute =
        @"AXSuperscript";
NSString *const NSAccessibilityUnderlineColorTextAttribute =
        @"AXUnderlineColor";
NSString *const NSAccessibilityUnderlineTextAttribute =
        @"AXUnderline";
NSString *const NSAccessibilityVisibleNameKey =
        @"AXVisibleName";

NSString *const NSAccessibilityCancelButtonAttribute =
        @"AXCancelButton";
NSString *const NSAccessibilityCloseButtonAttribute =
        @"AXCloseButton";
NSString *const NSAccessibilityFullScreenButtonAttribute =
        @"AXFullScreenButton";
NSString *const NSAccessibilityDefaultButtonAttribute =
        @"AXDefaultButton";
NSString *const NSAccessibilityGrowAreaAttribute =
        @"AXGrowArea";
NSString *const NSAccessibilityMainAttribute = @"AXMain";
NSString *const NSAccessibilityMinimizeButtonAttribute =
        @"AXMinimizeButton";
NSString *const NSAccessibilityMinimizedAttribute =
        @"AXMinimized";
NSString *const NSAccessibilityModalAttribute =
        @"AXModal";
NSString *const NSAccessibilityProxyAttribute =
        @"AXProxy";
NSString *const NSAccessibilityToolbarButtonAttribute =
        @"AXToolbarButton";
NSString *const NSAccessibilityZoomButtonAttribute =
        @"AXZoomButton";

NSString *const NSAccessibilityHorizontalOrientationValue =
        @"AXHorizontalOrientation";
NSString *const NSAccessibilityVerticalOrientationValue =
        @"AXVerticalOrientation";
NSString *const NSAccessibilityUnknownOrientationValue =
        @"AXUnknownOrientation";

NSString *const NSAccessibilityClearButtonAttribute =
        @"AXClearButton";
NSString *const NSAccessibilityColumnTitlesAttribute =
        @"AXColumnTitles";
NSString *const NSAccessibilityFocusedUIElementAttribute =
        @"AXFocusedUIElement";
NSString *const NSAccessibilityFocusedWindowAttribute =
        @"AXFocusedWindow";
NSString *const NSAccessibilityFrontmostAttribute =
        @"AXFrontmost";
NSString *const NSAccessibilityHiddenAttribute =
        @"AXHidden";
NSString *const NSAccessibilityMainWindowAttribute =
        @"AXMainWindow";
NSString *const NSAccessibilityMenuBarAttribute =
        @"AXMenuBar";
NSString *const NSAccessibilityOrientationAttribute =
        @"AXOrientation";
NSString *const NSAccessibilitySearchButtonAttribute =
        @"AXSearchButton";
NSString *const NSAccessibilitySearchMenuAttribute =
        @"AXSearchMenu";
NSString *const NSAccessibilityWindowsAttribute =
        @"AXWindows";

NSString *const NSAccessibilityColumnCountAttribute =
        @"AXColumnCount";
NSString *const NSAccessibilityOrderedByRowAttribute =
        @"AXOrderedByRow";
NSString *const NSAccessibilityRowCountAttribute =
        @"AXRowCount";

NSString *const NSAccessibilityColumnHeaderUIElementsAttribute =
        @"AXColumnHeaderUIElements";
NSString *const NSAccessibilityColumnsAttribute =
        @"AXColumns";
NSString *const NSAccessibilityRowHeaderUIElementsAttribute =
        @"AXRowHeaderUIElements";
NSString *const NSAccessibilityRowsAttribute = @"AXRows";
NSString *const NSAccessibilitySelectedColumnsAttribute =
        @"AXSelectedColumns";
NSString *const NSAccessibilitySelectedRowsAttribute =
        @"AXSelectedRows";
NSString *const NSAccessibilitySortDirectionAttribute =
        @"AXSortDirection";
NSString *const NSAccessibilityVisibleColumnsAttribute =
        @"AXVisibleColumns";
NSString *const NSAccessibilityVisibleRowsAttribute =
        @"AXVisibleRows";

NSString *const NSAccessibilityDisclosedByRowAttribute =
        @"AXDisclosedByRow";
NSString *const NSAccessibilityDisclosedRowsAttribute =
        @"AXDisclosedRows";
NSString *const NSAccessibilityDisclosingAttribute =
        @"AXDisclosing";
NSString *const NSAccessibilityDisclosureLevelAttribute =
        @"AXDisclosureLevel";

NSString *const NSAccessibilitySelectedCellsAttribute =
        @"AXSelectedCells";
NSString *const NSAccessibilityVisibleCellsAttribute =
        @"AXVisibleCells";

NSString *const NSAccessibilityCellForColumnAndRowParameterizedAttribute =
        @"AXCellForColumnAndRow";

NSString *const NSAccessibilityRowIndexRangeAttribute =
        @"AXRowIndexRange";
NSString *const NSAccessibilityColumnIndexRangeAttribute =
        @"AXColumnIndexRange";

NSString *const NSAccessibilityAscendingSortDirectionValue =
        @"AXAscendingSortDirection";
NSString *const NSAccessibilityDescendingSortDirectionValue =
        @"AXDescendingSortDirection";
NSString *const NSAccessibilityUnknownSortDirectionValue =
        @"AXUnknownSortDirection";

NSString *const NSAccessibilityHorizontalUnitsAttribute =
        @"AXHorizontalUnits";
NSString *const NSAccessibilityVerticalUnitsAttribute =
        @"AXVerticalUnits";
NSString *const NSAccessibilityHorizontalUnitDescriptionAttribute =
        @"AXHorizontalUnitDescription";
NSString *const NSAccessibilityVerticalUnitDescriptionAttribute =
        @"AXVerticalUnitDescription";

NSString *const NSAccessibilityLayoutPointForScreenPointParameterizedAttribute =
        @"AXLayoutPointForScreenPoint";
NSString *const NSAccessibilityLayoutSizeForScreenSizeParameterizedAttribute =
        @"AXLayoutSizeForScreenSize";
NSString *const NSAccessibilityScreenPointForLayoutPointParameterizedAttribute =
        @"AXScreenPointForLayoutPoint";
NSString *const NSAccessibilityScreenSizeForLayoutSizeParameterizedAttribute =
        @"AXScreenSizeForLayoutSize";

NSString *const NSAccessibilityHandlesAttribute =
        @"AXHandles";

NSString *const NSAccessibilityAllowedValuesAttribute =
        @"AXAllowedValues";
NSString *const NSAccessibilityLabelUIElementsAttribute =
        @"AXLabelUIElements";
NSString *const NSAccessibilityLabelValueAttribute =
        @"AXLabelValue";

NSString *const NSAccessibilityMatteContentUIElementAttribute =
        @"AXMatteContentUIElement";
NSString *const NSAccessibilityMatteHoleAttribute =
        @"AXMatteHole";

NSString *const NSAccessibilityMarkerGroupUIElementAttribute =
        @"AXMarkerGroupUIElement";
NSString *const NSAccessibilityMarkerTypeAttribute =
        @"AXMarkerType";
NSString *const NSAccessibilityMarkerTypeDescriptionAttribute =
        @"AXMarkerTypeDescription";
NSString *const NSAccessibilityMarkerUIElementsAttribute =
        @"AXMarkerUIElements";
NSString *const NSAccessibilityMarkerValuesAttribute =
        @"AXMarkerValues";
NSString *const NSAccessibilityUnitDescriptionAttribute =
        @"AXUnitDescription";
NSString *const NSAccessibilityUnitsAttribute =
        @"AXUnits";

NSString *const NSAccessibilityCenterTabStopMarkerTypeValue =
        @"AXCenterTabStopMarkerType";
NSString *const NSAccessibilityDecimalTabStopMarkerTypeValue =
        @"AXDecimalTabStopMarkerType";
NSString *const NSAccessibilityFirstLineIndentMarkerTypeValue =
        @"AXFirstLineIndentMarkerType";
NSString *const NSAccessibilityHeadIndentMarkerTypeValue =
        @"AXHeadIndentMarkerType";
NSString *const NSAccessibilityLeftTabStopMarkerTypeValue =
        @"AXLeftTabStopMarkerType";
NSString *const NSAccessibilityRightTabStopMarkerTypeValue =
        @"AXRightTabStopMarkerType";
NSString *const NSAccessibilityTailIndentMarkerTypeValue =
        @"AXTailIndentMarkerType";
NSString *const NSAccessibilityUnknownMarkerTypeValue =
        @"AXUnknownMarkerType";

NSString *const NSAccessibilityCentimetersUnitValue =
        @"AXCentimentersUnit";
NSString *const NSAccessibilityInchesUnitValue =
        @"AXInchesUnit";
NSString *const NSAccessibilityPicasUnitValue =
        @"AXPicasUnit";
NSString *const NSAccessibilityPointsUnitValue =
        @"AXPointsUnit";
NSString *const NSAccessibilityUnknownUnitValue =
        @"AXUnknownUnit";

NSString *const NSAccessibilityLinkedUIElementsAttribute =
        @"AXLinkedUIElements";
NSString *const NSAccessibilityServesAsTitleForUIElementsAttribute =
        @"AXServesAsTitleForUIElements";
NSString *const NSAccessibilityTitleUIElementAttribute =
        @"AXTitleUIElement";

NSString *const NSAccessibilityDecrementButtonAttribute =
        @"AXDecrementButton";
NSString *const NSAccessibilityDocumentAttribute =
        @"AXDocument";
NSString *const NSAccessibilityEditedAttribute =
        @"AXEdited";
NSString *const NSAccessibilityExpandedAttribute =
        @"AXExpanded";
NSString *const NSAccessibilityFilenameAttribute =
        @"AXFilename";
NSString *const NSAccessibilityHeaderAttribute =
        @"AXHeader";
NSString *const NSAccessibilityHorizontalScrollBarAttribute =
        @"AXHorizontalScrollBar";
NSString *const NSAccessibilityIncrementButtonAttribute =
        @"AXIncrementButton";
NSString *const NSAccessibilityIndexAttribute =
        @"AXIndex";
NSString *const NSAccessibilityNextContentsAttribute =
        @"AXNextContents";
NSString *const NSAccessibilityOverflowButtonAttribute =
        @"AXOverflowButton";
NSString *const NSAccessibilityPreviousContentsAttribute =
        @"AXPreviousContents";
NSString *const NSAccessibilitySelectedAttribute =
        @"AXSelected";
NSString *const NSAccessibilitySplittersAttribute =
        @"AXSplitters";
NSString *const NSAccessibilityTabsAttribute = @"AXTabs";
NSString *const NSAccessibilityURLAttribute = @"AXURL";
NSString *const NSAccessibilityVerticalScrollBarAttribute =
        @"AXVerticalScrollBar";
NSString *const NSAccessibilityWarningValueAttribute =
        @"AXWarningValue";
NSString *const NSAccessibilityCriticalValueAttribute =
        @"AXCriticalValue";
NSString *const NSAccessibilityPlaceholderValueAttribute =
        @"AXPlaceholderValue";

NSString *const NSAccessibilityApplicationRole =
        @"AXApplication";
NSString *const NSAccessibilityBrowserRole = @"AXBrowser";
NSString *const NSAccessibilityBusyIndicatorRole =
        @"AXBusyIndicator";
NSString *const NSAccessibilityButtonRole = @"AXButton";
NSString *const NSAccessibilityCellRole = @"AXCell";
NSString *const NSAccessibilityCheckBoxRole = @"AXCheckBox";
NSString *const NSAccessibilityColorWellRole = @"AXColorWell";
NSString *const NSAccessibilityColumnRole = @"AXColumn";
NSString *const NSAccessibilityComboBoxRole = @"AXComboBox";
NSString *const NSAccessibilityDisclosureTriangleRole =
        @"AXDisclosureTriangle";
NSString *const NSAccessibilityDrawerRole = @"AXDrawer";
NSString *const NSAccessibilityGridRole = @"AXGrid";
NSString *const NSAccessibilityGroupRole = @"AXGroup";
NSString *const NSAccessibilityGrowAreaRole = @"AXGrowArea";
NSString *const NSAccessibilityHandleRole = @"AXHandle";
NSString *const NSAccessibilityHelpTagRole = @"AXHelpTag";
NSString *const NSAccessibilityImageRole = @"AXImage";
NSString *const NSAccessibilityIncrementorRole =
        @"AXIncrementor";
NSString *const NSAccessibilityLayoutAreaRole =
        @"AXLayoutArea";
NSString *const NSAccessibilityLayoutItemRole =
        @"AXLayoutItem";
NSAccessibilityRole const NSAccessibilityLevelIndicatorRole = @"AXLevelIndicator";
NSString *const NSAccessibilityLinkRole = @"AXLink";
NSString *const NSAccessibilityListRole = @"AXList";
NSString *const NSAccessibilityMatteRole = @"AXMatte";
NSAccessibilityRole const NSAccessibilityMenuBarItemRole = @"AXMenuBarItem";
NSString *const NSAccessibilityMenuBarRole = @"AXMenuBar";
NSString *const NSAccessibilityMenuButtonRole =
        @"AXMenuButton";
NSString *const NSAccessibilityMenuItemRole = @"AXMenuItem";
NSString *const NSAccessibilityMenuRole = @"AXMenu";
NSString *const NSAccessibilityOutlineRole = @"AXOutline";
NSString *const NSAccessibilityPopUpButtonRole =
        @"AXPopUpButton";
NSString *const NSAccessibilityPopoverRole = @"AXPopover";
NSString *const NSAccessibilityChildrenInNavigationOrderAttribute =
        @"AXChildrenInNavigationOrder";
NSString *const NSAccessibilityDateTimeComponentsAttribute =
        @"AXDateTimeComponents";

// Not declared in a public header.
APPKIT_EXPORT NSString *const NSAccessibilityOpenAction;
APPKIT_EXPORT NSString *const NSAccessibilityEnhancedUserInterfaceAttribute;
APPKIT_EXPORT NSString *const NSAccessibilityFocusedElementKey;
NSString *const NSAccessibilityOpenAction = @"AXOpen";
NSString *const NSAccessibilityEnhancedUserInterfaceAttribute =
        @"AXEnhancedUserInterface";
NSString *const NSAccessibilityFocusedElementKey =
        @"NSAccessibilityFocusedElementKey";
NSString *const NSAccessibilityProgressIndicatorRole =
        @"AXProgressIndicator";
NSString *const NSAccessibilityRadioButtonRole =
        @"AXRadioButton";
NSString *const NSAccessibilityRadioGroupRole =
        @"AXRadioGroup";
NSString *const NSAccessibilityRelevanceIndicatorRole =
        @"AXRelevanceIndicator";
NSString *const NSAccessibilityRowRole = @"AXRow";
NSString *const NSAccessibilityRulerMarkerRole =
        @"AXRulerMarker";
NSString *const NSAccessibilityRulerRole = @"AXRuler";
NSString *const NSAccessibilityScrollAreaRole =
        @"AXScrollArea";
NSString *const NSAccessibilityScrollBarRole = @"AXScrollBar";
NSString *const NSAccessibilitySheetRole = @"AXSheet";
NSString *const NSAccessibilitySliderRole = @"AXSlider";
NSString *const NSAccessibilitySortButtonRole =
        @"AXSortButton";
NSString *const NSAccessibilitySplitGroupRole =
        @"AXSplitGroup";
NSString *const NSAccessibilitySplitterRole = @"AXSplitter";
NSString *const NSAccessibilityStaticTextRole =
        @"AXStaticText";
NSString *const NSAccessibilitySystemWideRole =
        @"AXSystemWide";
NSString *const NSAccessibilityTabGroupRole = @"AXTabGroup";
NSString *const NSAccessibilityTableRole = @"AXTable";
NSString *const NSAccessibilityTextAreaRole = @"AXTextArea";
NSString *const NSAccessibilityTextFieldRole = @"AXTextField";
NSString *const NSAccessibilityToolbarRole = @"AXToolbar";
NSString *const NSAccessibilityUnknownRole = @"AXUnknown";
NSString *const NSAccessibilityValueIndicatorRole =
        @"AXValueIndicator";
NSString *const NSAccessibilityWindowRole = @"AXWindow";

NSString *const NSAccessibilityCloseButtonSubrole =
        @"AXCloseButton";
NSString *const NSAccessibilityDecrementArrowSubrole =
        @"AXDecrementArrow";
NSString *const NSAccessibilityDecrementPageSubrole =
        @"AXDecrementPage";
NSString *const NSAccessibilityDialogSubrole = @"AXDialog";
NSString *const NSAccessibilityFloatingWindowSubrole =
        @"AXFloatingWindow";
NSString *const NSAccessibilityIncrementArrowSubrole =
        @"AXIncrementArrow";
NSString *const NSAccessibilityIncrementPageSubrole =
        @"AXIncrementPage";
NSString *const NSAccessibilityMinimizeButtonSubrole =
        @"AXMinimizeButton";
NSString *const NSAccessibilityOutlineRowSubrole =
        @"AXOutlineRow";
NSString *const NSAccessibilitySearchFieldSubrole =
        @"AXSearchField";
NSString *const NSAccessibilitySecureTextFieldSubrole =
        @"AXSecureTextField";
NSString *const NSAccessibilityStandardWindowSubrole =
        @"AXStandardWindow";
NSString *const NSAccessibilitySystemDialogSubrole =
        @"AXSystemDialog";
NSString *const NSAccessibilitySystemFloatingWindowSubrole =
        @"AXSystemFloatingWindow";
NSString *const NSAccessibilityTabButtonSubrole = @"AXTabButton";
NSString *const NSAccessibilityTableRowSubrole =
        @"AXTableRow";
NSString *const NSAccessibilityTextAttachmentSubrole =
        @"AXTextAttachment";
NSString *const NSAccessibilityTextLinkSubrole =
        @"AXTextLink";
NSString *const NSAccessibilityTimelineSubrole =
        @"AXTimeline";
NSString *const NSAccessibilityToolbarButtonSubrole =
        @"AXToolbarButton";
NSString *const NSAccessibilityUnknownSubrole =
        @"AXUnknown";
NSString *const NSAccessibilityZoomButtonSubrole =
        @"AXZoomButton";
NSString *const NSAccessibilitySortButtonSubrole =
        @"AXSortButton";
NSString *const NSAccessibilityRatingIndicatorSubrole =
        @"AXRatingIndicator";
NSString *const NSAccessibilityContentListSubrole =
        @"AXContentList";
NSString *const NSAccessibilityDefinitionListSubrole =
        @"AXDefinitionList";

NSString *const NSAccessibilityCancelAction = @"AXCancel";
NSString *const NSAccessibilityConfirmAction = @"AXConfirm";
NSString *const NSAccessibilityDecrementAction = @"AXDecrement";
NSString *const NSAccessibilityDeleteAction = @"AXDelete";
NSString *const NSAccessibilityIncrementAction = @"AXIncrement";
NSString *const NSAccessibilityPickAction = @"AXPick";
NSString *const NSAccessibilityPressAction = @"AXPress";
NSString *const NSAccessibilityRaiseAction = @"AXRaise";
NSAccessibilityActionName const NSAccessibilityShowAlternateUIAction = @"AXShowAlternateUI";
NSAccessibilityActionName const NSAccessibilityShowDefaultUIAction = @"AXShowDefaultUI";
NSString *const NSAccessibilityShowMenuAction = @"AXShowMenu";

NSString *const NSAccessibilityMainWindowChangedNotification =
        @"AXMainWindowChanged";
NSString *const NSAccessibilityFocusedWindowChangedNotification =
        @"AXFocusedWindowChanged";
NSString *const NSAccessibilityFocusedUIElementChangedNotification =
        @"AXFocusedUIElementChanged";

NSString *const NSAccessibilityWindowCreatedNotification =
        @"AXWindowCreated";
NSString *const NSAccessibilityWindowDeminiaturizedNotification =
        @"AXWindowDeminiaturized";
NSString *const NSAccessibilityWindowMiniaturizedNotification =
        @"AXWindowMiniaturized";
NSString *const NSAccessibilityWindowMovedNotification =
        @"AXWindowMoved";
NSString *const NSAccessibilityWindowResizedNotification =
        @"AXWindowResized";

NSString *const NSAccessibilityApplicationActivatedNotification =
        @"AXApplicationActivated";
NSString *const NSAccessibilityApplicationDeactivatedNotification =
        @"AXApplicationDeactivated";
NSString *const NSAccessibilityApplicationHiddenNotification =
        @"AXApplicationHidden";
NSString *const NSAccessibilityApplicationShownNotification =
        @"AXApplicationShown";

NSString *const NSAccessibilityDrawerCreatedNotification =
        @"AXDrawerCreated";
NSString *const NSAccessibilitySheetCreatedNotification =
        @"AXSheetCreated";

NSString *const NSAccessibilityCreatedNotification =
        @"AXCreated";
NSString *const NSAccessibilityMovedNotification =
        @"AXMoved";
NSString *const NSAccessibilityResizedNotification =
        @"AXResized";
NSString *const NSAccessibilityTitleChangedNotification =
        @"AXTitleChanged";
NSString *const NSAccessibilityUIElementDestroyedNotification =
        @"AXUIElementDestroyed";
NSString *const NSAccessibilityValueChangedNotification =
        @"AXValueChanged";

NSString *const NSAccessibilityHelpTagCreatedNotification =
        @"AXHelpTagCreated";
NSString *const NSAccessibilityRowCountChangedNotification =
        @"AXRowCountChanged";
NSString *const NSAccessibilitySelectedChildrenChangedNotification =
        @"AXSelectedChildrenChanged";
NSString *const NSAccessibilitySelectedColumnsChangedNotification =
        @"AXSelectedColumnsChanged";
NSString *const NSAccessibilitySelectedRowsChangedNotification =
        @"AXSelectedRowsChanged";
NSString *const NSAccessibilitySelectedTextChangedNotification =
        @"AXSelectedTextChanged";
NSString *const NSAccessibilityRowExpandedNotification =
        @"AXRowExpanded";
NSString *const NSAccessibilityRowCollapsedNotification =
        @"AXRowCollapsed";
NSString *const NSAccessibilitySelectedCellsChangedNotification =
        @"AXSelectedCellsChanged";
NSString *const NSAccessibilityUnitsChangedNotification =
        @"AXUnitsChanged";
NSString *const NSAccessibilitySelectedChildrenMovedNotification =
        @"AXSelectedChildrenMoved";

// Checked against macOS: this is the only constant here whose value is its own name.
NSString *const NSAccessibilityErrorCodeExceptionInfo =
        @"NSAccessibilityErrorCodeExceptionInfo";

NSString *const NSAccessibilityActivationPointAttribute = @"AXActivationPoint";

/* Undocumented */
NSString *const NSAccessibilityEventProcessedNotification = @"AXEventProcessed";
NSString *const NSAccessibilityEventSourceProcessIDKey =
        @"AXEventSourceProcessIDKey";
NSString *const NSAccessibilityEventSourceStateIDKey = @"AXEventSourceStateID";
NSString *const NSAccessibilityEventSourceUserDataKey =
        @"AXEventSourceUserDataKey";
NSString *const NSAccessibilityEventTimestampKey = @"AXEventTimestampKey";
NSString *const NSAccessibilityMainThreadIdleNotification = @"AXMainThreadIdle";
NSString *const NSAccessibilitySupportsMainThreadIdleNotificationAttribute =
        @"AXSupportsMainThreadIdleNotification";
/* End undocumented */

NSString *const NSAccessibilityLayoutChangedNotification = @"AXLayoutChanged";
NSString *const NSAccessibilityUIElementsKey = @"AXUIElementsKey";
NSString *const NSAccessibilityToggleSubrole = @"AXToggle";
// macOS 10.15; named like the toggle subrole (not read on macOS)
NSString *const NSAccessibilitySwitchSubrole = @"AXSwitch";

NSString *const NSAccessibilityFullScreenButtonSubrole = @"AXFullScreenButton";

NSString *const NSAccessibilityAnnouncementKey = @"AXAnnouncementKey";
NSString *const NSAccessibilityAnnouncementRequestedNotification = @"AXAnnouncementRequested";
NSString *const NSAccessibilityPriorityKey = @"AXPriorityKey";

NSRect NSAccessibilityFrameInView(NSView *parentView, NSRect frame) {
    NSWindow *window = [parentView window];

    if (window != nil)
        return [window convertRectToScreen: [parentView convertRect: frame toView: nil]];

    // Outside a window, the frame is in the coordinates of the topmost view.
    NSView *topView = parentView;
    while ([topView superview] != nil)
        topView = [topView superview];
    return [topView convertRect: frame fromView: parentView];
}

NSPoint NSAccessibilityPointInView(NSView *parentView, NSPoint point) {
    return NSAccessibilityFrameInView(parentView, NSMakeRect(point.x, point.y, 0, 0)).origin;
}

void NSAccessibilityPostNotification(id element, NSAccessibilityNotificationName notification) {
}

static NSDictionary *roleDescriptionTable;
static pthread_once_t roleDescriptionsOnce = PTHREAD_ONCE_INIT;

static void roleDescriptionsInit(void) {
    roleDescriptionTable = [[NSDictionary dictionaryWithObjectsAndKeys:
        @"application", NSAccessibilityApplicationRole,
        @"browser", NSAccessibilityBrowserRole,
        @"busy indicator", NSAccessibilityBusyIndicatorRole,
        @"button", NSAccessibilityButtonRole,
        @"cell", NSAccessibilityCellRole,
        @"checkbox", NSAccessibilityCheckBoxRole,
        @"color well", NSAccessibilityColorWellRole,
        @"column", NSAccessibilityColumnRole,
        @"combo box", NSAccessibilityComboBoxRole,
        @"disclosure triangle", NSAccessibilityDisclosureTriangleRole,
        @"drawer", NSAccessibilityDrawerRole,
        @"grid", NSAccessibilityGridRole,
        @"group", NSAccessibilityGroupRole,
        @"grow area", NSAccessibilityGrowAreaRole,
        @"handle", NSAccessibilityHandleRole,
        @"help tag", NSAccessibilityHelpTagRole,
        @"image", NSAccessibilityImageRole,
        @"stepper", NSAccessibilityIncrementorRole,
        @"layout area", NSAccessibilityLayoutAreaRole,
        @"layout item", NSAccessibilityLayoutItemRole,
        @"level indicator", NSAccessibilityLevelIndicatorRole,
        @"link", NSAccessibilityLinkRole,
        @"list", NSAccessibilityListRole,
        @"matte", NSAccessibilityMatteRole,
        @"menu bar item", NSAccessibilityMenuBarItemRole,
        @"menu bar", NSAccessibilityMenuBarRole,
        @"menu button", NSAccessibilityMenuButtonRole,
        @"menu item", NSAccessibilityMenuItemRole,
        @"menu", NSAccessibilityMenuRole,
        @"outline", NSAccessibilityOutlineRole,
        @"popover", NSAccessibilityPopoverRole,
        @"pop up button", NSAccessibilityPopUpButtonRole,
        @"progress indicator", NSAccessibilityProgressIndicatorRole,
        @"radio button", NSAccessibilityRadioButtonRole,
        @"radio group", NSAccessibilityRadioGroupRole,
        @"relevance indicator", NSAccessibilityRelevanceIndicatorRole,
        @"row", NSAccessibilityRowRole,
        @"ruler marker", NSAccessibilityRulerMarkerRole,
        @"ruler", NSAccessibilityRulerRole,
        @"scroll area", NSAccessibilityScrollAreaRole,
        @"scroll bar", NSAccessibilityScrollBarRole,
        @"sheet", NSAccessibilitySheetRole,
        @"slider", NSAccessibilitySliderRole,
        @"sort button", NSAccessibilitySortButtonRole,
        @"split group", NSAccessibilitySplitGroupRole,
        @"splitter", NSAccessibilitySplitterRole,
        @"text", NSAccessibilityStaticTextRole,
        @"system wide element", NSAccessibilitySystemWideRole,
        @"tab group", NSAccessibilityTabGroupRole,
        @"table", NSAccessibilityTableRole,
        @"text entry area", NSAccessibilityTextAreaRole,
        @"text field", NSAccessibilityTextFieldRole,
        @"toolbar", NSAccessibilityToolbarRole,
        @"unknown", NSAccessibilityUnknownRole,
        @"value indicator", NSAccessibilityValueIndicatorRole,
        @"window", NSAccessibilityWindowRole,
    nil] retain];
}

// The English descriptions macOS 26 gives for each role, and for the role and
// subrole pairs whose description differs from the role's own.
static NSDictionary *roleDescriptions(void) {
    pthread_once(&roleDescriptionsOnce, roleDescriptionsInit);
    return roleDescriptionTable;
}

// The key of a role and subrole in the table of subrole descriptions
static NSString *roleSubroleKey(NSString *role, NSString *subrole) {
    return [NSString stringWithFormat: @"%@\n%@", role, subrole];
}

static NSDictionary *subroleDescriptionTable;
static pthread_once_t subroleDescriptionsOnce = PTHREAD_ONCE_INIT;

static void subroleDescriptionsInit(void) {
    subroleDescriptionTable = [[NSDictionary dictionaryWithObjectsAndKeys:
        @"standard window", roleSubroleKey(NSAccessibilityWindowRole, NSAccessibilityStandardWindowSubrole),
        @"dialog", roleSubroleKey(NSAccessibilityWindowRole, NSAccessibilityDialogSubrole),
        @"system dialog", roleSubroleKey(NSAccessibilityWindowRole, NSAccessibilitySystemDialogSubrole),
        @"floating window", roleSubroleKey(NSAccessibilityWindowRole, NSAccessibilityFloatingWindowSubrole),
        @"system floating window", roleSubroleKey(NSAccessibilityWindowRole, NSAccessibilitySystemFloatingWindowSubrole),
        @"close button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilityCloseButtonSubrole),
        @"minimize button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilityMinimizeButtonSubrole),
        @"zoom button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilityZoomButtonSubrole),
        @"full screen button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilityFullScreenButtonSubrole),
        @"toolbar button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilityToolbarButtonSubrole),
        @"sort button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilitySortButtonSubrole),
        @"increment arrow button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilityIncrementArrowSubrole),
        @"decrement arrow button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilityDecrementArrowSubrole),
        @"increment page button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilityIncrementPageSubrole),
        @"decrement page button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilityDecrementPageSubrole),
        @"toggle button", roleSubroleKey(NSAccessibilityButtonRole, NSAccessibilityToggleSubrole),
        @"toggle button", roleSubroleKey(NSAccessibilityCheckBoxRole, NSAccessibilityToggleSubrole),
        @"switch", roleSubroleKey(NSAccessibilityCheckBoxRole, NSAccessibilitySwitchSubrole),
        @"search text field", roleSubroleKey(NSAccessibilityTextFieldRole, NSAccessibilitySearchFieldSubrole),
        @"secure text field", roleSubroleKey(NSAccessibilityTextFieldRole, NSAccessibilitySecureTextFieldSubrole),
        @"outline row", roleSubroleKey(NSAccessibilityRowRole, NSAccessibilityOutlineRowSubrole),
        @"table row", roleSubroleKey(NSAccessibilityRowRole, NSAccessibilityTableRowSubrole),
        @"tab", roleSubroleKey(NSAccessibilityRadioButtonRole, NSAccessibilityTabButtonSubrole),
        @"content list", roleSubroleKey(NSAccessibilityListRole, NSAccessibilityContentListSubrole),
        @"definition list", roleSubroleKey(NSAccessibilityListRole, NSAccessibilityDefinitionListSubrole),
        @"hyperlink", roleSubroleKey(NSAccessibilityLinkRole, NSAccessibilityTextLinkSubrole),
        @"attached image", roleSubroleKey(NSAccessibilityImageRole, NSAccessibilityTextAttachmentSubrole),
        @"time line", roleSubroleKey(NSAccessibilitySliderRole, NSAccessibilityTimelineSubrole),
    nil] retain];
}

static NSDictionary *subroleDescriptions(void) {
    pthread_once(&subroleDescriptionsOnce, subroleDescriptionsInit);
    return subroleDescriptionTable;
}

NSString *NSAccessibilityRoleDescription(NSAccessibilityRole role, NSAccessibilitySubrole subrole) {
    if (role == nil)
        return nil;

    if (subrole != nil) {
        NSString *key = [NSString stringWithFormat: @"%@\n%@", role, subrole];
        NSString *description = [subroleDescriptions() objectForKey: key];
        if (description != nil)
            return description;
    }

    // A role AppKit does not define is described by its own name.
    NSString *description = [roleDescriptions() objectForKey: role];
    return description ? description : role;
}

NSString *NSAccessibilityRoleDescriptionForUIElement(id element) {
    if ([element respondsToSelector: @selector(accessibilityRoleDescription)])
        return [element accessibilityRoleDescription];
    if ([element respondsToSelector: @selector(accessibilityRole)])
        return NSAccessibilityRoleDescription([element accessibilityRole], nil);
    return nil;
}

void NSAccessibilityRaiseBadArgumentException(id element, NSAccessibilityAttributeName attribute,
                                              id value)
{
    NSString *reason = [NSString stringWithFormat: @"Bad argument %@ for attribute %@ of %@", value, attribute, element];
    NSNumber *code = [NSNumber numberWithInt: kAXErrorIllegalArgument];

    [[NSException exceptionWithName: NSAccessibilityException
                             reason: reason
                           userInfo: [NSDictionary dictionaryWithObject: code
                                                                 forKey: NSAccessibilityErrorCodeExceptionInfo]] raise];
}

// QUIRK: private, not in any public header or documentation. A program that uses only public SwiftUI API (a segmented
// Picker in an NSHostingView) was observed at run time in a guest to call this function with the segmented control's
// cell and an attribute name string (AXChildren). It answers what the element's own -accessibilityAttributeValue:
// answers, and nil for an element without that method or for no attribute. The meaning is inferred from the name and
// the call. Observed on macOS 26.7.3 and 10.14.4 (tier 2, public classes only): the function is exported there, answers
// what the element's -accessibilityAttributeValue: answers for an NSView subclass, an NSObject without that method and
// a nil element give nil, and the cell of a segmented control answers an array of its segments. DIFFERENCE: macOS
// passes a nil attribute on to the element's -accessibilityAttributeValue:; this answers nil without asking, so an
// element is never sent a nil attribute here.
// Test: tests/appkit-accessibility-entry-point-value-for-attribute.m
APPKIT_EXPORT id NSAccessibilityEntryPointValueForAttribute(id element, NSString *attribute) {
    if (attribute == nil || ![element respondsToSelector: @selector(accessibilityAttributeValue:)])
        return nil;
    return [element accessibilityAttributeValue: attribute];
}

@protocol _NSAccessibilitySelectorAllowed
- (BOOL) isAccessibilitySelectorAllowed: (SEL) selector;
@end

@protocol _NSAccessibilityModernPerformActions
- (BOOL) accessibilityPerformCancel;
- (BOOL) accessibilityPerformConfirm;
- (BOOL) accessibilityPerformDecrement;
- (BOOL) accessibilityPerformDelete;
- (BOOL) accessibilityPerformIncrement;
- (BOOL) accessibilityPerformPick;
- (BOOL) accessibilityPerformPress;
- (BOOL) accessibilityPerformRaise;
- (BOOL) accessibilityPerformShowAlternateUI;
- (BOOL) accessibilityPerformShowDefaultUI;
- (BOOL) accessibilityPerformShowMenu;
@end

static BOOL accessibilitySelectorAllowed(id element, SEL selector) {
    if ([element respondsToSelector: @selector(isAccessibilitySelectorAllowed:)] &&
        ![(id<_NSAccessibilitySelectorAllowed>)element isAccessibilitySelectorAllowed: selector])
        return NO;
    return YES;
}

BOOL _NSAccessibilityIsOwnMethod(id element, SEL selector) {
    Dl_info method, own;
    return dladdr((void *) [element methodForSelector: selector], &method) && dladdr((void *) _NSAccessibilityIsOwnMethod, &own) &&
           method.dli_fbase == own.dli_fbase;
}

typedef struct {
    NSString *const *name;
    const char *selector;
} ModernName;

// The methods of the NSAccessibility protocol behind the names of actions and attributes
static const ModernName modernActions[] = {
    {&NSAccessibilityCancelAction, "accessibilityPerformCancel"},
    {&NSAccessibilityConfirmAction, "accessibilityPerformConfirm"},
    {&NSAccessibilityDecrementAction, "accessibilityPerformDecrement"},
    {&NSAccessibilityDeleteAction, "accessibilityPerformDelete"},
    {&NSAccessibilityIncrementAction, "accessibilityPerformIncrement"},
    {&NSAccessibilityPickAction, "accessibilityPerformPick"},
    {&NSAccessibilityPressAction, "accessibilityPerformPress"},
    {&NSAccessibilityRaiseAction, "accessibilityPerformRaise"},
    {&NSAccessibilityShowAlternateUIAction, "accessibilityPerformShowAlternateUI"},
    {&NSAccessibilityShowDefaultUIAction, "accessibilityPerformShowDefaultUI"},
    {&NSAccessibilityShowMenuAction, "accessibilityPerformShowMenu"},
    {NULL, NULL},
};

static const ModernName modernAttributes[] = {
    {&NSAccessibilityRoleAttribute, "accessibilityRole"},
    {&NSAccessibilityRoleDescriptionAttribute, "accessibilityRoleDescription"},
    {&NSAccessibilitySubroleAttribute, "accessibilitySubrole"},
    {&NSAccessibilityParentAttribute, "accessibilityParent"},
    {&NSAccessibilityChildrenAttribute, "accessibilityChildren"},
    {&NSAccessibilityWindowAttribute, "accessibilityWindow"},
    {&NSAccessibilityTopLevelUIElementAttribute, "accessibilityTopLevelUIElement"},
    {&NSAccessibilityEnabledAttribute, "isAccessibilityEnabled"},
    {&NSAccessibilityFocusedAttribute, "isAccessibilityFocused"},
    {&NSAccessibilityDescriptionAttribute, "accessibilityLabel"},
    {&NSAccessibilityTitleAttribute, "accessibilityTitle"},
    {&NSAccessibilityValueAttribute, "accessibilityValue"},
    {&NSAccessibilityHelpAttribute, "accessibilityHelp"},
    {&NSAccessibilityIdentifierAttribute, "accessibilityIdentifier"},
    {NULL, NULL},
};

static SEL modernActionSelectorForName(NSAccessibilityActionName action) {
    for (const ModernName *modern = modernActions; modern->name != NULL; modern++) {
        if ([action isEqualToString: *modern->name])
            return sel_registerName(modern->selector);
    }
    return NULL;
}

BOOL _NSAccessibilityHasModernGetter(id element, NSString *attribute) {
    for (const ModernName *modern = modernAttributes; modern->name != NULL; modern++) {
        SEL selector = sel_registerName(modern->selector);
        if ([attribute isEqualToString: *modern->name])
            return [element respondsToSelector: selector] && accessibilitySelectorAllowed(element, selector);
    }
    return NO;
}

NSArray *_NSAccessibilityLegacyActionNames(id element) {
    return [element respondsToSelector: @selector(_accessibilityOwnActionNames)] ? [element _accessibilityOwnActionNames]
                                                                                 : [NSArray array];
}

void _NSAccessibilityLegacyPerformAction(id element, NSString *action) {
    SEL selector = modernActionSelectorForName(action);
    IMP method = selector != NULL ? [element methodForSelector: selector] : NULL;
    // The method of NSResponder would send the old one again.
    if (method != NULL && method != [NSResponder instanceMethodForSelector: selector] &&
        [[element accessibilityActionNames] containsObject: action])
        ((BOOL (*)(id, SEL)) method)(element, selector);
}

// The names an element gives itself and those of the methods it has, without the ones it does not allow. The methods that
// every responder inherits say nothing about what this one can do.
static NSArray *namesOf(id element, NSArray *own, const ModernName *modern) {
    NSMutableArray *names = [NSMutableArray arrayWithArray: own ? own : [NSArray array]];

    for (; modern->name != NULL; modern++) {
        SEL selector = sel_registerName(modern->selector);
        if (!accessibilitySelectorAllowed(element, selector))
            [names removeObject: *modern->name];
        else if ([element respondsToSelector: selector] && ![names containsObject: *modern->name] &&
                 [element methodForSelector: selector] != [NSResponder instanceMethodForSelector: selector])
            [names addObject: *modern->name];
    }
    return names;
}

// Private. What these three answer was measured on macOS 26.7.3 with elements that have the old methods, the new ones,
// both or none. Not done here: macOS also lists the custom actions of an element.
// AppKit's own classes answer with the shorter or different lists of their accessibilityActionNames and
// accessibilityAttributeNames.
// Test: tests/appkit-accessibility-entry-point-names.m
NSArray *NSAccessibilityEntryPointActionNames(id element) {
    NSArray *own = [element respondsToSelector: @selector(accessibilityActionNames)] ? [element accessibilityActionNames] : nil;
    NSArray *names = namesOf(element, own, modernActions);
    return own == nil && [names count] == 0 ? nil : names;
}

NSArray *NSAccessibilityEntryPointAttributeNames(id element) {
    if (element == nil)
        return nil;
    return namesOf(element, [element respondsToSelector: @selector(accessibilityAttributeNames)] ? [element accessibilityAttributeNames] : nil,
                   modernAttributes);
}

BOOL NSAccessibilityEntryPointIsAccessibilityElement(id element) {
    if ([element respondsToSelector: @selector(isAccessibilityElement)] &&
        accessibilitySelectorAllowed(element, @selector(isAccessibilityElement)))
        return [element isAccessibilityElement];
    return [element respondsToSelector: @selector(accessibilityIsIgnored)] && ![element accessibilityIsIgnored];
}

// Test: tests/appkit-accessibility-entry-points.m
BOOL NSAccessibilityEntryPointIsAttributeSettable(id element, NSAccessibilityAttributeName attribute) {
    if (element == nil || attribute == nil)
        return NO;
    if ([element respondsToSelector: @selector(accessibilityIsAttributeSettable:)]) {
        if (!accessibilitySelectorAllowed(element, @selector(accessibilityIsAttributeSettable:)))
            return NO;
        if ([element accessibilityIsAttributeSettable: attribute])
            return YES;
    }
    SEL setter = _NSAccessibilityModernSetterForAttribute(attribute);
    // The windows, cells and the application know which of their attributes AppKit's own setters act on
    if ([element respondsToSelector: @selector(_accessibilityCanSetAttribute:)] && setter != NULL &&
        _NSAccessibilityIsOwnMethod(element, setter))
        return NO;
    if (setter != NULL && [element respondsToSelector: setter] &&
        accessibilitySelectorAllowed(element, setter))
        return YES;
    return NO;
}

BOOL NSAccessibilityEntryPointIsAttributeSupported(id element, NSAccessibilityAttributeName attribute) {
    if (element == nil || attribute == nil)
        return NO;
    if (![element respondsToSelector: @selector(accessibilityAttributeNames)])
        return NO;
    if (!accessibilitySelectorAllowed(element, @selector(accessibilityAttributeNames)))
        return NO;
    NSArray *attributes = [element accessibilityAttributeNames];
    return attributes != nil && [attributes containsObject: attribute];
}

BOOL _NSAccessibilityPerformAction(id element, NSString *action) {
    if (element == nil || action == nil)
        return NO;
    SEL modernSel = modernActionSelectorForName(action);
    // QUIRK: a program that overrides only the old method of an AppKit class has that one called, not AppKit's method of the
    // protocol. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test:
    // tests/appkit-accessibility-server.m
    BOOL overridesOld = [element respondsToSelector: @selector(accessibilityPerformAction:)] &&
                        !_NSAccessibilityIsImplementedByAppKit(element, @selector(accessibilityPerformAction:));
    // The method of NSResponder calls the old one itself, and answers NO also when that did something.
    IMP imp = modernSel != NULL && [element respondsToSelector: modernSel] ? [element methodForSelector: modernSel] : NULL;
    BOOL callsOld = overridesOld && imp != NULL && imp == [NSResponder instanceMethodForSelector: modernSel];
    if (imp != NULL && (callsOld || !(overridesOld && _NSAccessibilityIsImplementedByAppKit(element, modernSel)))) {
        if (!accessibilitySelectorAllowed(element, modernSel))
            return NO;
        return ((BOOL (*)(id, SEL))imp)(element, modernSel) || callsOld;
    }
    if (![element respondsToSelector: @selector(accessibilityPerformAction:)])
        return NO;
    if (!accessibilitySelectorAllowed(element, @selector(accessibilityPerformAction:)))
        return NO;
    [element accessibilityPerformAction: action];
    return YES;
}

void NSAccessibilityEntryPointPerformAction(id element, NSAccessibilityActionName action) {
    _NSAccessibilityPerformAction(element, action);
}

// An object is ignored when it is not an accessibility element. Objects that only
// have the legacy methods answer through -accessibilityIsIgnored.
static BOOL isIgnored(id element) {
    if ([element respondsToSelector: @selector(isAccessibilityElement)])
        return ![element isAccessibilityElement];
    if ([element respondsToSelector: @selector(accessibilityIsIgnored)])
        return [element accessibilityIsIgnored];
    return NO;
}

static NSArray *childrenOf(id element) {
    if ([element respondsToSelector: @selector(accessibilityChildren)])
        return [element accessibilityChildren];
    if ([element respondsToSelector: @selector(accessibilityAttributeValue:)])
        return [element accessibilityAttributeValue: NSAccessibilityChildrenAttribute];
    return nil;
}

static id parentOf(id element) {
    if ([element respondsToSelector: @selector(accessibilityParent)])
        return [element accessibilityParent];
    if ([element respondsToSelector: @selector(accessibilityAttributeValue:)])
        return [element accessibilityAttributeValue: NSAccessibilityParentAttribute];
    return nil;
}

id NSAccessibilityUnignoredAncestor(id element) {
    while (element != nil && isIgnored(element))
        element = parentOf(element);
    return element;
}

id NSAccessibilityUnignoredDescendant(id element) {
    // Follows an ignored element down through its single children.
    while (element != nil && isIgnored(element)) {
        NSArray *children = childrenOf(element);
        if ([children count] != 1)
            return nil;
        element = [children objectAtIndex: 0];
    }
    return element;
}

static void addUnignored(NSMutableArray *result, NSArray *children) {
    for (id child in children) {
        if (isIgnored(child))
            addUnignored(result, childrenOf(child));
        else
            [result addObject: child];
    }
}

NSArray *NSAccessibilityUnignoredChildren(NSArray *originalChildren) {
    NSMutableArray *result = [NSMutableArray array];

    addUnignored(result, originalChildren);
    return result;
}

NSArray *NSAccessibilityUnignoredChildrenForOnlyChild(id originalChild) {
    if (originalChild == nil)
        return [NSArray array];
    return NSAccessibilityUnignoredChildren([NSArray arrayWithObject: originalChild]);
}

@implementation NSObject (NSAccessibilityAdditions)

- (BOOL) accessibilitySetOverrideValue: (id) value forAttribute: (NSString *) attribute {
    return NO;
}

- (BOOL) _accessibilitySetOverrideValue: (id) value forAttribute: (NSString *) attribute {
    return [self accessibilitySetOverrideValue: value forAttribute: attribute];
}

@end

void NSAccessibilityPostNotificationWithUserInfo(id element,
                                                 NSAccessibilityNotificationName notification,
                                                 NSDictionary<NSAccessibilityNotificationUserInfoKey, id> *userInfo)
{
    // Like NSAccessibilityPostNotification: there is no assistive client to tell.
}

// Private: tells the accessibility server that the focused element changed, so
// it asks the application for it again. Darling has no accessibility server
// (see NSAccessibilityPostNotification), so there is nobody to tell.
void NSAccessibilityHandleFocusChanged(void) {
}

NSString *NSAccessibilityActionDescription(NSAccessibilityActionName action) {
    if (action == nil)
        return @"";

    static struct {
        NSString *const *action;
        NSString *description;
    } const descriptions[] = {
        {&NSAccessibilityCancelAction, @"cancel"},
        {&NSAccessibilityConfirmAction, @"confirm"},
        {&NSAccessibilityDecrementAction, @"decrement"},
        {&NSAccessibilityDeleteAction, @"delete"},
        {&NSAccessibilityIncrementAction, @"increment"},
        {&NSAccessibilityPickAction, @"pick"},
        {&NSAccessibilityPressAction, @"press"},
        {&NSAccessibilityRaiseAction, @"raise"},
        {&NSAccessibilityShowAlternateUIAction, @"show alternate items"},
        {&NSAccessibilityShowDefaultUIAction, @"show default items"},
        {&NSAccessibilityShowMenuAction, @"show menu"},
    };

    for (size_t i = 0; i < sizeof(descriptions) / sizeof(descriptions[0]); i++) {
        if ([action isEqualToString: *descriptions[i].action])
            return descriptions[i].description;
    }

    // An action AppKit does not define is described by its own name.
    return action;
}

NSString *const NSAccessibilityAlternateUIVisibleAttribute = @"AXAlternateUIVisible";
NSString *const NSAccessibilityAnnotationElement = @"AXAnnotationElement";
NSString *const NSAccessibilityAnnotationLabel = @"AXAnnotationLabel";
NSString *const NSAccessibilityAnnotationLocation = @"AXAnnotationLocation";
NSString *const NSAccessibilityAnnotationTextAttribute = @"AXAnnotation";
NSString *const NSAccessibilityAnyTypeSearchKey = @"AXAnyTypeSearchKey";
NSString *const NSAccessibilityArticleSearchKey = @"AXArticleSearchKey";
NSString *const NSAccessibilityAutoInteractableAttribute = @"AXAutoInteractable";
NSString *const NSAccessibilityAutocorrectedTextAttribute = @"AXAutocorrected";
NSString *const NSAccessibilityAutocorrectionOccurredNotification = @"AXAutocorrectionOccurred";
NSString *const NSAccessibilityBlockQuoteLevelAttribute = @"AXBlockQuoteLevel";
NSString *const NSAccessibilityBlockquoteSameLevelSearchKey = @"AXBlockquoteSameLevelSearchKey";
NSString *const NSAccessibilityBlockquoteSearchKey = @"AXBlockquoteSearchKey";
NSString *const NSAccessibilityBoldFontSearchKey = @"AXBoldFontSearchKey";
NSString *const NSAccessibilityButtonSearchKey = @"AXButtonSearchKey";
NSString *const NSAccessibilityCheckBoxSearchKey = @"AXCheckBoxSearchKey";
NSString *const NSAccessibilityCollectionListSubrole = @"AXCollectionList";
NSString *const NSAccessibilityContainsProtectedContentAttribute = @"AXContainsProtectedContent";
NSString *const NSAccessibilityControlSearchKey = @"AXControlSearchKey";
NSString *const NSAccessibilityCustomTextAttribute = @"AXCustom";
NSString *const NSAccessibilityDateTimeAreaRole = @"AXDateTimeArea";
NSString *const NSAccessibilityDescriptionListSubrole = @"AXDescriptionList";
NSString *const NSAccessibilityDifferentTypeSearchKey = @"AXDifferentTypeSearchKey";
NSString *const NSAccessibilityDraggingDestinationDragAcceptedNotification = @"AXDraggingDestinationDragAccepted";
NSString *const NSAccessibilityDraggingDestinationDragNotAcceptedNotification = @"AXDraggingDestinationDragNotAccepted";
NSString *const NSAccessibilityDraggingDestinationDropAllowedNotification = @"AXDraggingDestinationDropAllowed";
NSString *const NSAccessibilityDraggingDestinationDropNotAllowedNotification = @"AXDraggingDestinationDropNotAllowed";
NSString *const NSAccessibilityDraggingSourceDragBeganNotification = @"AXDraggingSourceDragBegan";
NSString *const NSAccessibilityDraggingSourceDragEndedNotification = @"AXDraggingSourceDragEnded";
NSString *const NSAccessibilityEmbeddedImageDescriptionAttribute = @"AXEmbeddedImageDescription";
NSString *const NSAccessibilityExtrasMenuBarAttribute = @"AXExtrasMenuBar";
NSString *const NSAccessibilityFontBoldAttribute = @"AXFontBold";
NSString *const NSAccessibilityFontChangeSearchKey = @"AXFontChangeSearchKey";
NSString *const NSAccessibilityFontColorChangeSearchKey = @"AXFontColorChangeSearchKey";
NSString *const NSAccessibilityFontItalicAttribute = @"AXFontItalic";
NSString *const NSAccessibilityFrameSearchKey = @"AXFrameSearchKey";
NSString *const NSAccessibilityGraphicSearchKey = @"AXGraphicSearchKey";
NSString *const NSAccessibilityHeadingLevel1SearchKey = @"AXHeadingLevel1SearchKey";
NSString *const NSAccessibilityHeadingLevel2SearchKey = @"AXHeadingLevel2SearchKey";
NSString *const NSAccessibilityHeadingLevel3SearchKey = @"AXHeadingLevel3SearchKey";
NSString *const NSAccessibilityHeadingLevel4SearchKey = @"AXHeadingLevel4SearchKey";
NSString *const NSAccessibilityHeadingLevel5SearchKey = @"AXHeadingLevel5SearchKey";
NSString *const NSAccessibilityHeadingLevel6SearchKey = @"AXHeadingLevel6SearchKey";
NSString *const NSAccessibilityHeadingLevelAttribute = @"AXHeadingLevel";
NSString *const NSAccessibilityHeadingRole = @"AXHeading";
NSString *const NSAccessibilityHeadingSameLevelSearchKey = @"AXHeadingSameLevelSearchKey";
NSString *const NSAccessibilityHeadingSearchKey = @"AXHeadingSearchKey";
NSString *const NSAccessibilityIndexForChildUIElementAttribute = @"AXIndexForChildUIElement";
NSString *const NSAccessibilityIndexForChildUIElementInNavigationOrderAttribute = @"AXIndexForChildUIElementInNavigationOrder";
NSString *const NSAccessibilityItalicFontSearchKey = @"AXItalicFontSearchKey";
NSString *const NSAccessibilityKeyboardFocusableSearchKey = @"AXKeyboardFocusableSearchKey";
NSString *const NSAccessibilityLandmarkSearchKey = @"AXLandmarkSearchKey";
NSString *const NSAccessibilityLanguageAttribute = @"AXLanguage";
NSString *const NSAccessibilityLanguageTextAttribute = @"AXLanguage";
NSString *const NSAccessibilityLinkSearchKey = @"AXLinkSearchKey";
NSString *const NSAccessibilityListItemIndexTextAttribute = @"AXListItemIndex";
NSString *const NSAccessibilityListItemLevelTextAttribute = @"AXListItemLevel";
NSString *const NSAccessibilityListItemPrefixTextAttribute = @"AXListItemPrefix";
NSString *const NSAccessibilityListMarkerRole = @"AXListMarker";
NSString *const NSAccessibilityListSearchKey = @"AXListSearchKey";
NSString *const NSAccessibilityLiveRegionSearchKey = @"AXLiveRegionSearchKey";
NSString *const NSAccessibilityMisspelledWordSearchKey = @"AXMisspelledWordSearchKey";
NSString *const NSAccessibilityOutlineSearchKey = @"AXOutlineSearchKey";
NSString *const NSAccessibilityPageRole = @"AXPage";
NSString *const NSAccessibilityPathAttribute = @"AXPath";
NSString *const NSAccessibilityPlainTextSearchKey = @"AXPlainTextSearchKey";
NSString *const NSAccessibilityRadioGroupSearchKey = @"AXRadioGroupSearchKey";
NSString *const NSAccessibilityResultsForSearchPredicateParameterizedAttribute = @"AXResultsForSearchPredicate";
NSString *const NSAccessibilitySameTypeSearchKey = @"AXSameTypeSearchKey";
NSString *const NSAccessibilityScrollToVisibleAction = @"AXScrollToVisible";
NSString *const NSAccessibilitySearchCurrentElementKey = @"AXStartElement";
NSString *const NSAccessibilitySearchCurrentRangeKey = @"AXStartRange";
NSString *const NSAccessibilitySearchDirectionKey = @"AXDirection";
NSString *const NSAccessibilitySearchDirectionNext = @"AXDirectionNext";
NSString *const NSAccessibilitySearchDirectionPrevious = @"AXDirectionPrevious";
NSString *const NSAccessibilitySearchIdentifiersKey = @"AXSearchKey";
NSString *const NSAccessibilitySearchResultDescriptionOverrideKey = @"AXSearchResultDescriptionOverride";
NSString *const NSAccessibilitySearchResultElementKey = @"AXSearchResultElement";
NSString *const NSAccessibilitySearchResultLoaderKey = @"AXSearchResultLoader";
NSString *const NSAccessibilitySearchResultRangeKey = @"AXSearchResultRange";
NSString *const NSAccessibilitySearchResultsLimitKey = @"AXResultsLimit";
NSString *const NSAccessibilitySearchTextKey = @"AXSearchText";
NSString *const NSAccessibilitySectionListSubrole = @"AXSectionList";
// The SDK AppKit.tbd lists these three names but no header or documentation gives their values. The strings
// are what the constants hold on macOS 26.7.3, read through dlsym (black-box observation, evidence tier 2).
// Test: tests/appkit-tbd-string-constants.m
NSString *const NSAccessibilityContentIdentifier = @"AXContent";
NSString *const NSAccessibilitySectionObjectKey = @"SectionObject";
NSString *const NSAccessibilitySectionUniqueIDKey = @"SectionUniqueID";
NSString *const NSAccessibilitySharedFocusElementsAttribute = @"AXSharedFocusElements";
NSString *const NSAccessibilityStaticTextSearchKey = @"AXStaticTextSearchKey";
NSString *const NSAccessibilityStyleChangeSearchKey = @"AXStyleChangeSearchKey";
NSString *const NSAccessibilitySuggestionSubrole = @"AXSuggestion";
NSString *const NSAccessibilityTableSameLevelSearchKey = @"AXTableSameLevelSearchKey";
NSString *const NSAccessibilityTableSearchKey = @"AXTableSearchKey";
NSString *const NSAccessibilityTextAlignmentAttribute = @"AXATextAlignmentValue";
NSString *const NSAccessibilityTextCompletionAttribute = @"AXTextCompletion";
NSString *const NSAccessibilityTextFieldSearchKey = @"AXTextFieldSearchKey";
NSString *const NSAccessibilityTextInputMarkedRangeAttribute = @"AXTextInputMarkedRange";
NSString *const NSAccessibilityTextInputMarkingSessionBeganNotification = @"AXTextInputMarkingSessionBegan";
NSString *const NSAccessibilityTextInputMarkingSessionEndedNotification = @"AXTextInputMarkingSessionEnded";
NSString *const NSAccessibilityTextStateChangeTypeKey = @"AXTextStateChangeType";
NSString *const NSAccessibilityTextStateSyncKey = @"AXTextStateSync";
NSString *const NSAccessibilityUIElementsForSearchPredicateParameterizedAttribute = @"AXUIElementsForSearchPredicate";
NSString *const NSAccessibilityUnderlineSearchKey = @"AXUnderlineSearchKey";
NSString *const NSAccessibilityUnvisitedLinkSearchKey = @"AXUnvisitedLinkSearchKey";
NSString *const NSAccessibilityVisitedAttribute = @"AXVisited";
NSString *const NSAccessibilityVisitedLinkSearchKey = @"AXVisitedLinkSearchKey";
NSString *const NSAccessibilityWebAreaRole = @"AXWebArea";

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSAccessibilityAnimationOccurred = @"AXAnimationOccurredNotification";
NSString *const NSAccessibilityAnimationTypeKey = @"AXAnimationTypeKey";
NSString *const NSAccessibilityAnimationTypeShake = @"AXAnimationTypeShake";
NSString *const NSAccessibilityAssistiveTechnologyFullKeyboardAccessIdentifier = @"NSAccessibilityAssistiveTechnologyFullKeyboardAccessIdentifier";
NSString *const NSAccessibilityAssistiveTechnologyKey = @"NSAccessibilityAssistiveTechnologyKey";
NSString *const NSAccessibilityAssistiveTechnologySwitchControlIdentifier = @"NSAccessibilityAssistiveTechnologySwitchControlIdentifier";
NSString *const NSAccessibilityAssistiveTechnologyVoiceOverIdentifier = @"NSAccessibilityAssistiveTechnologyVoiceOverIdentifier";
NSString *const NSAccessibilityAttributedUserInputLabelsAttribute = @"AXAttributedUserInputLabels";
NSString *const NSAccessibilityAttributedValueForStringAttributeParameterizedAttribute = @"AXAttributedValueForStringAttribute";
NSString *const NSAccessibilityAuditIssueBackgroundColorKey = @"AXAuditIssueBackgroundColor";
NSString *const NSAccessibilityAuditIssueElementKey = @"AXAuditIssueElementKey";
NSString *const NSAccessibilityAuditIssueElementRectKey = @"AXAuditIssueElementRectKey";
NSString *const NSAccessibilityAuditIssueFontSizeKey = @"AXAuditIssueFontSize";
NSString *const NSAccessibilityAuditIssueForegroundColorKey = @"AXAuditIssueForegroundColor";
NSString *const NSAccessibilityAuditIssuesAttribute = @"AXAuditIssues";
NSString *const NSAccessibilityAuditIssueTypeKey = @"AXAuditIssueTypeKey";
NSString *const NSAccessibilityBrailleMapAttribute = @"AXBrailleMap";
NSString *const NSAccessibilityBrailleRendererElementFrameAttribute = @"AXBrailleRendererElementFrame";
NSString *const NSAccessibilityChartDescriptorAttribute = @"AXAudiograph";
NSString *const NSAccessibilityContainerTypeAttribute = @"AXContainerType";
NSString *const NSAccessibilityContentSiblingAboveAttribute = @"AXContentSiblingAbove";
NSString *const NSAccessibilityContentSiblingBelowAttribute = @"AXContentSiblingBelow";
NSString *const NSAccessibilityContentSizeAttribute = @"AXContentSize";
NSString *const _NSAccessibilityCustomActionsAttribute = @"AXCustomActions";
NSString *const NSAccessibilityCustomContentAttribute = @"AXCustomContent";
NSString *const NSAccessibilityCustomRotorsAttribute = @"AXCustomRotors";
NSString *const NSAccessibilityFirstContentSiblingAttribute = @"AXFirstContentSibling";
NSString *const _NSAccessibilityFrameAttribute = @"AXFrame";
NSString *const NSAccessibilityFullScreenAttribute = @"AXFullScreen";
NSString *const NSAccessibilityFunctionRowTopLevelElementRole = @"AXFunctionRowTopLevelElement";
NSString *const NSAccessibilityIsAccessibilityElementAttribute = @"AXIsElement";
NSString *const NSAccessibilityLastContentSiblingAttribute = @"AXLastContentSibling";
NSString *const NSAccessibilityNextContentSiblingAttribute = @"AXNextContentSibling";
NSString *const NSAccessibilityPasscodeBoxSubrole = @"AXPasscodeBox";
NSString *const NSAccessibilityPreviousContentSiblingAttribute = @"AXPreviousContentSibling";
NSString *const NSAccessibilityReplacementRangeKey = @"AXReplacementRange";
NSString *const NSAccessibilityReplacementTextKey = @"AXReplacementText";
NSString *const NSAccessibilityReplaceRangeWithTextParameterizedAttribute = @"AXReplaceRangeWithText";
NSString *const NSAccessibilityScreenChangedKey = @"AXScreenChanged";
NSString *const NSAccessibilityScrollDownByPageAction = @"AXScrollDownByPage";
NSString *const NSAccessibilityScrollLeftByPageAction = @"AXScrollLeftByPage";
NSString *const NSAccessibilityScrollRightByPageAction = @"AXScrollRightByPage";
NSString *const NSAccessibilityScrollToShowDescendantParameterizedAttributeAction = @"AXScrollToShowDescendant";
NSString *const NSAccessibilityScrollUpByPageAction = @"AXScrollUpByPage";
NSString *const NSAccessibilityScrubberItemRole = @"AXScrubberItem";
NSString *const NSAccessibilityScrubberRole = @"AXScrubber";
NSString *const NSAccessibilitySectionDescriptionKey = @"SectionDescription";
NSString *const NSAccessibilitySectionsAttribute = @"AXSections";
NSString *const NSAccessibilityTableCellTextAttribute = @"AXTextTableCell";
NSString *const NSAccessibilityTableCellTextAttributeColKey = @"AXCol";
NSString *const NSAccessibilityTableCellTextAttributeRowKey = @"AXRow";
NSString *const NSAccessibilityTableTextAttribute = @"AXTextTable";
NSString *const NSAccessibilityUserInputLabelsAttribute = @"AXUserInputLabels";
// Darling has no protected-content support, so no element can be marked.
// GUESS: YES (the documented success value); the flag is accepted and ignored.
BOOL NSAccessibilitySetMayContainProtectedContent(BOOL flag) {
    return YES;
}
