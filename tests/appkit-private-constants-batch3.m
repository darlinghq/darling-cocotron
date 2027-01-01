/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// 130 non-public AppKit string constants: each resolves via dlsym to Darling's AppKit and has the value observed on
// macOS 26.1 (black-box probe). No window server needed.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

static const struct { const char *name, *value; } strings[] = {
    {"NSAccessibilityAnimationOccurred", "AXAnimationOccurredNotification"},
    {"NSAccessibilityAnimationTypeKey", "AXAnimationTypeKey"},
    {"NSAccessibilityAnimationTypeShake", "AXAnimationTypeShake"},
    {"NSAccessibilityAssistiveTechnologyFullKeyboardAccessIdentifier", "NSAccessibilityAssistiveTechnologyFullKeyboardAccessIdentifier"},
    {"NSAccessibilityAssistiveTechnologyKey", "NSAccessibilityAssistiveTechnologyKey"},
    {"NSAccessibilityAssistiveTechnologySwitchControlIdentifier", "NSAccessibilityAssistiveTechnologySwitchControlIdentifier"},
    {"NSAccessibilityAssistiveTechnologyVoiceOverIdentifier", "NSAccessibilityAssistiveTechnologyVoiceOverIdentifier"},
    {"NSAccessibilityAttributedUserInputLabelsAttribute", "AXAttributedUserInputLabels"},
    {"NSAccessibilityAttributedValueForStringAttributeParameterizedAttribute", "AXAttributedValueForStringAttribute"},
    {"NSAccessibilityAuditIssueBackgroundColorKey", "AXAuditIssueBackgroundColor"},
    {"NSAccessibilityAuditIssueElementKey", "AXAuditIssueElementKey"},
    {"NSAccessibilityAuditIssueElementRectKey", "AXAuditIssueElementRectKey"},
    {"NSAccessibilityAuditIssueFontSizeKey", "AXAuditIssueFontSize"},
    {"NSAccessibilityAuditIssueForegroundColorKey", "AXAuditIssueForegroundColor"},
    {"NSAccessibilityAuditIssueTypeKey", "AXAuditIssueTypeKey"},
    {"NSAccessibilityAuditIssuesAttribute", "AXAuditIssues"},
    {"NSAccessibilityBrailleMapAttribute", "AXBrailleMap"},
    {"NSAccessibilityBrailleRendererElementFrameAttribute", "AXBrailleRendererElementFrame"},
    {"NSAccessibilityChartDescriptorAttribute", "AXAudiograph"},
    {"NSAccessibilityContainerTypeAttribute", "AXContainerType"},
    {"NSAccessibilityContentSiblingAboveAttribute", "AXContentSiblingAbove"},
    {"NSAccessibilityContentSiblingBelowAttribute", "AXContentSiblingBelow"},
    {"NSAccessibilityContentSizeAttribute", "AXContentSize"},
    {"NSAccessibilityCustomContentAttribute", "AXCustomContent"},
    {"NSAccessibilityCustomRotorsAttribute", "AXCustomRotors"},
    {"NSAccessibilityFirstContentSiblingAttribute", "AXFirstContentSibling"},
    {"NSAccessibilityFullScreenAttribute", "AXFullScreen"},
    {"NSAccessibilityFunctionRowTopLevelElementRole", "AXFunctionRowTopLevelElement"},
    {"NSAccessibilityIsAccessibilityElementAttribute", "AXIsElement"},
    {"NSAccessibilityLastContentSiblingAttribute", "AXLastContentSibling"},
    {"NSAccessibilityNextContentSiblingAttribute", "AXNextContentSibling"},
    {"NSAccessibilityPasscodeBoxSubrole", "AXPasscodeBox"},
    {"NSAccessibilityPreviousContentSiblingAttribute", "AXPreviousContentSibling"},
    {"NSAccessibilityReplaceRangeWithTextParameterizedAttribute", "AXReplaceRangeWithText"},
    {"NSAccessibilityReplacementRangeKey", "AXReplacementRange"},
    {"NSAccessibilityReplacementTextKey", "AXReplacementText"},
    {"NSAccessibilityScreenChangedKey", "AXScreenChanged"},
    {"NSAccessibilityScrollDownByPageAction", "AXScrollDownByPage"},
    {"NSAccessibilityScrollLeftByPageAction", "AXScrollLeftByPage"},
    {"NSAccessibilityScrollRightByPageAction", "AXScrollRightByPage"},
    {"NSAccessibilityScrollToShowDescendantParameterizedAttributeAction", "AXScrollToShowDescendant"},
    {"NSAccessibilityScrollUpByPageAction", "AXScrollUpByPage"},
    {"NSAccessibilityScrubberItemRole", "AXScrubberItem"},
    {"NSAccessibilityScrubberRole", "AXScrubber"},
    {"NSAccessibilitySectionDescriptionKey", "SectionDescription"},
    {"NSAccessibilitySectionsAttribute", "AXSections"},
    {"NSAccessibilityTableCellTextAttribute", "AXTextTableCell"},
    {"NSAccessibilityTableCellTextAttributeColKey", "AXCol"},
    {"NSAccessibilityTableCellTextAttributeRowKey", "AXRow"},
    {"NSAccessibilityTableTextAttribute", "AXTextTable"},
    {"NSAccessibilityUserInputLabelsAttribute", "AXUserInputLabels"},
    {"NSAppleNoRedisplayAppearancePreferenceChanged", "AppleNoRedisplayAppearancePreferenceChanged"},
    {"NSApplicationDidChangeAccessibilityEnhancedUserInterfaceNotification", "NSApplicationDidChangeAccessibilityEnhancedUserInterfaceNotification"},
    {"NSFontMenuName", "NSFontMenu"},
    {"NSFontSystemDesignDefault", "NSCTFontUIFontDesignDefault"},
    {"NSFontSystemDesignTrait", "NSCTFontUIFontDesignTrait"},
    {"NSGlassEffectDiffusionDidChangeNotification", "NSGlassEffectDiffusionDidChangeNotification"},
    {"NSImageHintSymbolNamedColorOverrides", "NSImageHintSymbolNamedColorOverrides"},
    {"NSImageNameDropDownIndicatorTemplate", "NSDropDownIndicatorTemplate"},
    {"NSImageNameSecurity", "NSSecurity"},
    {"NSImageNameTouchBarCloseTemplate", "NSTouchBarCloseTemplate"},
    {"NSOcclusionDetectionViewDidBecomeOccludedNotification", "NSOcclusionDetectionViewDidBecomeOccluded"},
    {"NSOcclusionDetectionViewDidBecomeUnoccludedNotification", "NSOcclusionDetectionViewDidBecomeUnoccluded"},
    {"NSPasteboardReadingSkipPromisesKey", "NSPasteboardReadingSkipPromisesKey"},
    {"NSPasteboardURLReadingSecurityScopedFileURLsKey", "NSPasteboardURLReadingSecurityScopedFileURLsKey"},
    {"NSRecentDocumentsMenuName", "NSRecentDocumentsMenu"},
    {"NSRevertDocumentMenuName", "NSRevertDocumentMenuName"},
    {"NSScrollerClickBehaviorDidChange", "NSScrollerClickBehaviorDidChange"},
    {"NSScrollerPagingBehaviorDefault", "AppleScrollerPagingBehavior"},
    {"NSServicePresentationModeContextMenu", "ContextMenu"},
    {"NSServicePresentationModeFinderPreview", "FinderPreview"},
    {"NSServicePresentationModeServicesMenu", "ServicesMenu"},
    {"NSServicePresentationModeTouchBar", "TouchBar"},
    {"NSServicesMenuName", "NSServicesMenu"},
    {"NSShareDocumentMenuName", "NSShareDocumentMenu"},
    {"NSSharingServiceNameExportVideoOnFlickr", "com.apple.share.Video.upload-video-Flickr"},
    {"NSSharingServiceNamePostVideoOnFacebook", "com.apple.share.Video.upload-Facebook"},
    {"NSSharingServiceOptionAlternateItemIdentifierKey", "NSSharingServiceOptionAlternateItemIdentifierKey"},
    {"NSSharingServiceParametersAccountNameKey", "NSSharingServiceParametersAccountNameKey"},
    {"NSSharingServiceParametersAttachmentURLsKey", "NSSharingServiceParametersAttachmentURLsKey"},
    {"NSSharingServiceParametersDefaultSubjectKey", "NSSharingServiceParametersDefaultSubjectKey"},
    {"NSSharingServiceParametersMenuItemCustomTitleKey", "NSSharingServiceParametersMenuItemCustomTitleKey"},
    {"NSSharingServiceParametersMenuItemIsAlternateKey", "NSSharingServiceParametersMenuItemIsAlternateKey"},
    {"NSSharingServiceParametersMenuItemKeyEquivalentKey", "NSSharingServiceParametersMenuItemKeyEquivalentKey"},
    {"NSSharingServiceParametersMenuItemKeyEquivalentModifierMaskKey", "NSSharingServiceParametersMenuItemKeyEquivalentModifierMaskKey"},
    {"NSSharingServiceParametersRecipientsKey", "NSSharingServiceParametersRecipientsKey"},
    {"NSTableViewCurrentRowSelectionUserInfoKey", "NSTableViewCurrentRowSelectionUserInfoKey"},
    {"NSTableViewPreviousRowSelectionUserInfoKey", "NSTableViewPreviousRowSelectionUserInfoKey"},
    {"NSTextCheckingSuppressAdaptationKey", "SuppressAdaptation"},
    {"NSTextContentTypeTelephoneAreaCode", "tel-area-code"},
    {"NSTextContentTypeTelephoneCountryCode", "tel-country-code"},
    {"NSTextContentTypeTelephoneExtension", "tel-extension"},
    {"NSTextContentTypeTelephoneLocalNumber", "tel-local"},
    {"NSTextContentTypeTelephoneNationalNumber", "tel-national"},
    {"NSTextInputMarkedCandidatesForSearchAttributeName", "NSTextInputMarkedCandidatesForSearch"},
    {"NSTouchBarDidExitCustomization", "NSTouchBarDidExitCustomization"},
    {"NSTouchBarWillEnterCustomization", "NSTouchBarWillEnterCustomization"},
    {"NSViewDidChangeBackingScaleNotification", "NSViewDidChangeBackingScaleNotification"},
    {"NSWindowDidOrderOffScreenAndFinishAnimatingNotification", "NSWindowDidOrderOffScreenAndFinishAnimatingNotification"},
    {"NSWindowDidOrderOnScreenAndFinishAnimatingNotification", "NSWindowDidOrderOnScreenAndFinishAnimatingNotification"},
    {"NSWorkspaceIconAppearanceConfigurationDidChangeNotification", "NSWorkspaceIconAppearanceConfigurationDidChangeNotification"},
    {"_NSAccessibilityCustomActionsAttribute", "AXCustomActions"},
    {"_NSAccessibilityFrameAttribute", "AXFrame"},
    {"_NSBrowserDidUserResizeColumns", "_NSBrowserDidUserResizeColumns"},
    {"_NSMenuDidCloseNotification", "NSMenuDidCloseNotification"},
    {"_NSMenuItemSelectedNotification", "NSMenuItemSelectedNotification"},
    {"_NSMenuWillOpenNotification", "NSMenuWillOpenNotification"},
    {"_NSPrintProtected", "NSPrintProtected"},
    {"_NSQuickActionPresentationModeFinder", "Finder"},
    {"_NSQuickActionPresentationModeTouchBar", "TouchBar"},
    {"_NSSharingServiceNameCloudSharingInvitation", "com.apple.CloudSharingUI.invite"},
    {"_NSTabBarDraggedTransparentTabFillColor", "_NSTabBarDraggedTransparentTabFillColor"},
    {"_NSTabBarInactiveTabHoverColor", "_NSTabBarInactiveTabHoverColor"},
    {"_NSTabBarInactiveTabMouseDownEndColor", "_NSTabBarInactiveTabMouseDownEndColor"},
    {"_NSTabBarOpaqueBorderColor", "_NSTabBarOpaqueBorderColor"},
    {"_NSTabBarSemitransparentBottomBorderColor", "_NSTabBarSemitransparentBottomBorderColor"},
    {"_NSTabBarSemitransparentDividerColor", "_NSTabBarSemitransparentDividerColor"},
    {"_NSTabBarTabFillColorActiveWindow", "_NSTabBarTabFillColorActiveWindow"},
    {"_NSTabBarTabPickerThumbnailBackgroundColor", "_NSTabBarTabPickerThumbnailBackgroundColor"},
    {"_NSTextFormattingViewControllerFontAttributesBoldComponentKey", "_NSTextFormattingViewControllerFontAttributesBoldComponent"},
    {"_NSTextFormattingViewControllerFontAttributesItalicComponentKey", "_NSTextFormattingViewControllerFontAttributesItalicComponent"},
    {"_NSTextFormattingViewControllerFontAttributesStrikethroughComponentKey", "_NSTextFormattingViewControllerFontAttributesStrikethroughComponent"},
    {"_NSTextFormattingViewControllerFontAttributesUnderlineComponentKey", "_NSTextFormattingViewControllerFontAttributesUnderlineComponent"},
    {"_NSTextFormattingViewControllerFontPickerComponentKey", "_NSTextFormattingViewControllerFontPickerComponent"},
    {"_NSTextFormattingViewControllerFontPointSizeComponentKey", "_NSTextFormattingViewControllerFontPointSizeComponent"},
    {"_NSTextFormattingViewControllerLineHeightComponentKey", "_NSTextFormattingViewControllerLineHeightComponent"},
    {"_NSTextFormattingViewControllerTextAlignmentAndJustificationComponentKey", "_NSTextFormattingViewControllerTextAlignmentAndJustificationComponent"},
    {"_NSTextFormattingViewControllerTextColorComponentKey", "_NSTextFormattingViewControllerTextColorComponent"},
    {"_NSWindowDidBecomeVisible", "_NSWindowDidBecomeVisible"},
    {"_NSWindowDidChangeWindowNumber", "_NSWindowDidChangeWindowNumber"},
};

int main(void)
{
    @autoreleasepool {
        int failures = 0;
        void *appkit = RTLD_DEFAULT;
        Dl_info appkitInfo;
        void *anchor = dlsym(appkit, "NSWindowDidBecomeKeyNotification");
        if (anchor == NULL || !dladdr(anchor, &appkitInfo)) {
            printf("FAIL anchor symbol\n");
            return 1;
        }
        for (size_t i = 0; i < sizeof strings / sizeof strings[0]; i++) {
            void *sym = dlsym(appkit, strings[i].name);
            Dl_info info;
            if (sym == NULL || !dladdr(sym, &info)) {
                printf("FAIL %s: dlsym\n", strings[i].name);
                failures++;
                continue;
            }
            if (strcmp(info.dli_fname, appkitInfo.dli_fname) != 0) {
                printf("FAIL %s: resolves to %s, not %s\n", strings[i].name, info.dli_fname, appkitInfo.dli_fname);
                failures++;
            }
            NSString *value = *(NSString *const *) sym;
            NSString *want = [NSString stringWithUTF8String: strings[i].value];
            if (![value isKindOfClass: [NSString class]] || ![value isEqualToString: want]) {
                printf("FAIL %s: value %s, want %s\n", strings[i].name, [[value description] UTF8String], strings[i].value);
                failures++;
            }
        }
        printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
        return failures != 0;
    }
}
