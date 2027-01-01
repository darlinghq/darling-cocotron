/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// 53 public AppKit data constants: each resolves via dlsym to Darling's AppKit and has the value observed on
// macOS 26.1 (black-box probe). No window server needed.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <float.h>
#include <stdio.h>
#include <string.h>

static const struct { const char *name, *value; } strings[] = {
    {"NSDefinitionPresentationTypeDictionaryApplication", "NSDefinitionPresentationTypeDictionaryApplication"},
    {"NSDefinitionPresentationTypeKey", "NSDefinitionPresentationTypeKey"},
    {"NSMenuItemImportFromDeviceIdentifier", "NSMenuItemImportFromDeviceIdentifier"},
    {"NSPopoverCloseReasonDetachToWindow", "NSPopoverCloseReasonDetachToWindow"},
    {"NSPopoverCloseReasonStandard", "NSPopoverCloseReasonStandard"},
    {"NSSharingServiceNameAddToAperture", "com.apple.share.System.add-to-aperture"},
    {"NSSpellCheckerDidChangeAutomaticTextCompletionNotification", "NSSpellCheckerDidChangeAutomaticTextCompletionNotification"},
    {"NSTextContentTypeAddressCity", "address-level2"},
    {"NSTextContentTypeAddressCityAndState", "address-level1+2"},
    {"NSTextContentTypeAddressState", "address-level1"},
    {"NSTextContentTypeBirthdate", "bday"},
    {"NSTextContentTypeBirthdateDay", "bday-day"},
    {"NSTextContentTypeBirthdateMonth", "bday-month"},
    {"NSTextContentTypeBirthdateYear", "bday-year"},
    {"NSTextContentTypeCountryName", "country-name"},
    {"NSTextContentTypeCreditCardExpiration", "cc-exp"},
    {"NSTextContentTypeCreditCardExpirationMonth", "cc-exp-month"},
    {"NSTextContentTypeCreditCardExpirationYear", "cc-exp-year"},
    {"NSTextContentTypeCreditCardFamilyName", "cc-family-name"},
    {"NSTextContentTypeCreditCardGivenName", "cc-given-name"},
    {"NSTextContentTypeCreditCardMiddleName", "cc-additional-name"},
    {"NSTextContentTypeCreditCardName", "cc-name"},
    {"NSTextContentTypeCreditCardNumber", "cc-number"},
    {"NSTextContentTypeCreditCardSecurityCode", "cc-csc"},
    {"NSTextContentTypeCreditCardType", "cc-type"},
    {"NSTextContentTypeDateTime", "date-time"},
    {"NSTextContentTypeEmailAddress", "email"},
    {"NSTextContentTypeFamilyName", "family-name"},
    {"NSTextContentTypeFullStreetAddress", "street-address"},
    {"NSTextContentTypeGivenName", "given-name"},
    {"NSTextContentTypeJobTitle", "organization-title"},
    {"NSTextContentTypeLocation", "location"},
    {"NSTextContentTypeMiddleName", "additional-name"},
    {"NSTextContentTypeName", "name"},
    {"NSTextContentTypeNamePrefix", "honorific-prefix"},
    {"NSTextContentTypeNameSuffix", "honorific-suffix"},
    {"NSTextContentTypeNewPassword", "new-password"},
    {"NSTextContentTypeNickname", "nickname"},
    {"NSTextContentTypeOrganizationName", "organization"},
    {"NSTextContentTypePostalCode", "postal-code"},
    {"NSTextContentTypeStreetAddressLine1", "address-line1"},
    {"NSTextContentTypeStreetAddressLine2", "address-line2"},
    {"NSTextContentTypeSublocality", "address-level3"},
    {"NSTextContentTypeTelephoneNumber", "tel"},
    {"NSTextContentTypeURL", "url"},
    {"NSToolbarInspectorTrackingSeparatorItemIdentifier", "NSToolbarInspectorTrackingSeparatorItemIdentifier"},
    {"NSToolbarNewIndexKey", "newIndex"},
    {"NSToolbarToggleInspectorItemIdentifier", "NSToolbarToggleInspectorItem"},
    {"NSTouchBarItemIdentifierTextFormat", "NSTouchBarItemIdentifierTextFormat"},
    {"NSVoiceGenderNeuter", "VoiceGenderNeuter"},
    {"NSVoiceIdentifier", "VoiceIdentifier"},
    {"NSVoiceLanguage", "VoiceLanguage"},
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
        const char *dimName = "NSSplitViewControllerAutomaticDimension";
        void *sym = dlsym(appkit, dimName);
        Dl_info info;
        if (sym == NULL || !dladdr(sym, &info) || strcmp(info.dli_fname, appkitInfo.dli_fname) != 0) {
            printf("FAIL %s: dlsym or image\n", dimName);
            failures++;
        } else if (*(CGFloat *) sym != (CGFloat) -FLT_MAX) {
            printf("FAIL %s: value %g\n", dimName, (double) *(CGFloat *) sym);
            failures++;
        }
        printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
        return failures != 0;
    }
}
