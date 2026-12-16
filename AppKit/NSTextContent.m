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

#import <AppKit/NSTextContent.h>
#import <AppKit/NSPrivateConstants.h>

// QUIRK: the public header declares the content types and does not give their values. They are the "username",
// "password" and "one-time-code" strings (the tokens of the HTML autocomplete attribute). Not documented. Evidence:
// black-box observation on macOS 26.7.3 (tier 2); the constants do not exist on 10.14.4 (introduced in macOS 11).
// Tests: tests/appkit-text-content-type-constants.m, tests/appkit-wc-progress-textcontent-segue.m
NSTextContentType const NSTextContentTypeUsername = @"username";
NSTextContentType const NSTextContentTypePassword = @"password";
NSTextContentType const NSTextContentTypeOneTimeCode = @"one-time-code";

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSTextContentTypeTelephoneAreaCode = @"tel-area-code";
NSString *const NSTextContentTypeTelephoneCountryCode = @"tel-country-code";
NSString *const NSTextContentTypeTelephoneExtension = @"tel-extension";
NSString *const NSTextContentTypeTelephoneLocalNumber = @"tel-local";
NSString *const NSTextContentTypeTelephoneNationalNumber = @"tel-national";
// Values observed on macOS 26.1 (black-box probe of the public constants).
NSTextContentType const NSTextContentTypeAddressCity = @"address-level2";
NSTextContentType const NSTextContentTypeAddressCityAndState = @"address-level1+2";
NSTextContentType const NSTextContentTypeAddressState = @"address-level1";
NSTextContentType const NSTextContentTypeBirthdate = @"bday";
NSTextContentType const NSTextContentTypeBirthdateDay = @"bday-day";
NSTextContentType const NSTextContentTypeBirthdateMonth = @"bday-month";
NSTextContentType const NSTextContentTypeBirthdateYear = @"bday-year";
NSTextContentType const NSTextContentTypeCountryName = @"country-name";
NSTextContentType const NSTextContentTypeCreditCardExpiration = @"cc-exp";
NSTextContentType const NSTextContentTypeCreditCardExpirationMonth = @"cc-exp-month";
NSTextContentType const NSTextContentTypeCreditCardExpirationYear = @"cc-exp-year";
NSTextContentType const NSTextContentTypeCreditCardFamilyName = @"cc-family-name";
NSTextContentType const NSTextContentTypeCreditCardGivenName = @"cc-given-name";
NSTextContentType const NSTextContentTypeCreditCardMiddleName = @"cc-additional-name";
NSTextContentType const NSTextContentTypeCreditCardName = @"cc-name";
NSTextContentType const NSTextContentTypeCreditCardNumber = @"cc-number";
NSTextContentType const NSTextContentTypeCreditCardSecurityCode = @"cc-csc";
NSTextContentType const NSTextContentTypeCreditCardType = @"cc-type";
NSTextContentType const NSTextContentTypeDateTime = @"date-time";
NSTextContentType const NSTextContentTypeEmailAddress = @"email";
NSTextContentType const NSTextContentTypeFamilyName = @"family-name";
NSTextContentType const NSTextContentTypeFullStreetAddress = @"street-address";
NSTextContentType const NSTextContentTypeGivenName = @"given-name";
NSTextContentType const NSTextContentTypeJobTitle = @"organization-title";
NSTextContentType const NSTextContentTypeLocation = @"location";
NSTextContentType const NSTextContentTypeMiddleName = @"additional-name";
NSTextContentType const NSTextContentTypeName = @"name";
NSTextContentType const NSTextContentTypeNamePrefix = @"honorific-prefix";
NSTextContentType const NSTextContentTypeNameSuffix = @"honorific-suffix";
NSTextContentType const NSTextContentTypeNewPassword = @"new-password";
NSTextContentType const NSTextContentTypeNickname = @"nickname";
NSTextContentType const NSTextContentTypeOrganizationName = @"organization";
NSTextContentType const NSTextContentTypePostalCode = @"postal-code";
NSTextContentType const NSTextContentTypeStreetAddressLine1 = @"address-line1";
NSTextContentType const NSTextContentTypeStreetAddressLine2 = @"address-line2";
NSTextContentType const NSTextContentTypeSublocality = @"address-level3";
NSTextContentType const NSTextContentTypeTelephoneNumber = @"tel";
NSTextContentType const NSTextContentTypeURL = @"url";
