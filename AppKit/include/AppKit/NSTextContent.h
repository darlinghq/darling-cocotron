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
