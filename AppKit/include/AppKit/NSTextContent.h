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

#import <AppKit/AppKitExport.h>
#import <Foundation/Foundation.h>

// What a text input expects to receive (macOS 11), so that the system can offer matching suggestions
typedef NSString *NSTextContentType NS_TYPED_EXTENSIBLE_ENUM;

APPKIT_EXPORT NSTextContentType const NSTextContentTypeUsername;
APPKIT_EXPORT NSTextContentType const NSTextContentTypePassword;
APPKIT_EXPORT API_AVAILABLE(macos(11.0)) NSTextContentType const NSTextContentTypeOneTimeCode;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeAddressCity;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeAddressCityAndState;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeAddressState;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeBirthdate;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeBirthdateDay;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeBirthdateMonth;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeBirthdateYear;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCountryName;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCreditCardExpiration;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCreditCardExpirationMonth;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCreditCardExpirationYear;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCreditCardFamilyName;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCreditCardGivenName;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCreditCardMiddleName;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCreditCardName;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCreditCardNumber;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCreditCardSecurityCode;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeCreditCardType;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeDateTime;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeEmailAddress;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeFamilyName;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeFullStreetAddress;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeGivenName;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeJobTitle;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeLocation;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeMiddleName;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeName;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeNamePrefix;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeNameSuffix;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeNewPassword;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeNickname;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeOrganizationName;
APPKIT_EXPORT NSTextContentType const NSTextContentTypePostalCode;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeStreetAddressLine1;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeStreetAddressLine2;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeSublocality;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeTelephoneNumber;
APPKIT_EXPORT NSTextContentType const NSTextContentTypeURL;

// A view that takes text says what it expects (macOS 11). Stored only: there is
// no AutoFill to offer suggestions.
@protocol NSTextContent
@property(nullable, copy) NSTextContentType contentType;
@end
