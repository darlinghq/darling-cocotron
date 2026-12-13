/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Public API: macOS 15.0. Behaviour from the public NSSharingCollaborationModeRestriction.h header and documentation.
typedef NS_ENUM(NSInteger, NSSharingCollaborationMode) {
    NSSharingCollaborationModeSendCopy,
    NSSharingCollaborationModeCollaborate,
};

@interface NSSharingCollaborationModeRestriction : NSObject <NSSecureCoding, NSCopying> {
    NSSharingCollaborationMode _disabledMode;
    NSString *_alertTitle;
    NSString *_alertMessage;
    NSString *_alertDismissButtonTitle;
    NSString *_alertRecoverySuggestionButtonTitle;
    NSURL *_alertRecoverySuggestionButtonLaunchURL;
}

@property(readonly) NSSharingCollaborationMode disabledMode;
@property(readonly, copy, nullable) NSString *alertTitle;
@property(readonly, copy, nullable) NSString *alertMessage;
// Defaults to "OK" (the public header).
@property(readonly, copy, nullable) NSString *alertDismissButtonTitle;
@property(readonly, copy, nullable) NSString *alertRecoverySuggestionButtonTitle;
@property(readonly, copy, nullable) NSURL *alertRecoverySuggestionButtonLaunchURL;

- (instancetype) initWithDisabledMode: (NSSharingCollaborationMode) disabledMode;
- (instancetype) initWithDisabledMode: (NSSharingCollaborationMode) disabledMode
                           alertTitle: (NSString *) alertTitle
                         alertMessage: (NSString *) alertMessage;
- (instancetype) initWithDisabledMode: (NSSharingCollaborationMode) disabledMode
                           alertTitle: (NSString *) alertTitle
                         alertMessage: (NSString *) alertMessage
              alertDismissButtonTitle: (NSString *) alertDismissButtonTitle;
- (instancetype) initWithDisabledMode: (NSSharingCollaborationMode) disabledMode
                           alertTitle: (NSString *) alertTitle
                         alertMessage: (NSString *) alertMessage
              alertDismissButtonTitle: (NSString *) alertDismissButtonTitle
   alertRecoverySuggestionButtonTitle: (NSString *) alertRecoverySuggestionButtonTitle
alertRecoverySuggestionButtonLaunchURL: (NSURL *) alertRecoverySuggestionButtonLaunchURL;
- (instancetype) init NS_UNAVAILABLE;
+ (instancetype) new NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
