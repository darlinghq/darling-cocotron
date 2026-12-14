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

#import <AppKit/NSSharingCollaborationModeRestriction.h>

// The restriction is a value object; NSSharingServicePicker does not consume it yet.
// QUIRK: only the three-argument initializer (title and message) gives the dismiss button the title "OK"; -initWithDisabledMode:,
// the four-argument and the six-argument initializers keep the dismiss title they were given, nil included, and -init
// is allowed and gives mode 0 with every string nil. Not documented. Evidence: black-box observation on macOS 26.7.3
// (tier 2). Test: tests/appkit-sharing-collaboration-mode-restriction.m (test_quirk_dismiss_title_default)
// The public initializers take nonnull strings, as the SDK header does; this one accepts nil so the
// shorter initializers and decoding can omit the optional strings.
@interface NSSharingCollaborationModeRestriction ()
- (instancetype) _initWithDisabledMode: (NSSharingCollaborationMode) disabledMode
                            alertTitle: (nullable NSString *) alertTitle
                          alertMessage: (nullable NSString *) alertMessage
               alertDismissButtonTitle: (nullable NSString *) alertDismissButtonTitle
    alertRecoverySuggestionButtonTitle: (nullable NSString *) alertRecoverySuggestionButtonTitle
alertRecoverySuggestionButtonLaunchURL: (nullable NSURL *) alertRecoverySuggestionButtonLaunchURL;
@end

@implementation NSSharingCollaborationModeRestriction

+ (BOOL) supportsSecureCoding {
    return YES;
}

- (instancetype) initWithDisabledMode: (NSSharingCollaborationMode) disabledMode {
    return [self _initWithDisabledMode: disabledMode alertTitle: nil alertMessage: nil alertDismissButtonTitle: nil
    alertRecoverySuggestionButtonTitle: nil alertRecoverySuggestionButtonLaunchURL: nil];
}

- (instancetype) initWithDisabledMode: (NSSharingCollaborationMode) disabledMode
                           alertTitle: (NSString *) alertTitle
                         alertMessage: (NSString *) alertMessage {
    return [self _initWithDisabledMode: disabledMode alertTitle: alertTitle alertMessage: alertMessage alertDismissButtonTitle: @"OK"
    alertRecoverySuggestionButtonTitle: nil alertRecoverySuggestionButtonLaunchURL: nil];
}

- (instancetype) initWithDisabledMode: (NSSharingCollaborationMode) disabledMode
                           alertTitle: (NSString *) alertTitle
                         alertMessage: (NSString *) alertMessage
              alertDismissButtonTitle: (NSString *) alertDismissButtonTitle {
    return [self _initWithDisabledMode: disabledMode alertTitle: alertTitle alertMessage: alertMessage
               alertDismissButtonTitle: alertDismissButtonTitle
    alertRecoverySuggestionButtonTitle: nil alertRecoverySuggestionButtonLaunchURL: nil];
}

- (instancetype) initWithDisabledMode: (NSSharingCollaborationMode) disabledMode
                           alertTitle: (NSString *) alertTitle
                         alertMessage: (NSString *) alertMessage
              alertDismissButtonTitle: (NSString *) alertDismissButtonTitle
   alertRecoverySuggestionButtonTitle: (NSString *) alertRecoverySuggestionButtonTitle
alertRecoverySuggestionButtonLaunchURL: (NSURL *) alertRecoverySuggestionButtonLaunchURL {
    return [self _initWithDisabledMode: disabledMode alertTitle: alertTitle alertMessage: alertMessage
               alertDismissButtonTitle: alertDismissButtonTitle
    alertRecoverySuggestionButtonTitle: alertRecoverySuggestionButtonTitle
alertRecoverySuggestionButtonLaunchURL: alertRecoverySuggestionButtonLaunchURL];
}

- (instancetype) _initWithDisabledMode: (NSSharingCollaborationMode) disabledMode
                            alertTitle: (NSString *) alertTitle
                          alertMessage: (NSString *) alertMessage
               alertDismissButtonTitle: (NSString *) alertDismissButtonTitle
    alertRecoverySuggestionButtonTitle: (NSString *) alertRecoverySuggestionButtonTitle
alertRecoverySuggestionButtonLaunchURL: (NSURL *) alertRecoverySuggestionButtonLaunchURL {
    if ((self = [super init]) != nil) {
        _disabledMode = disabledMode;
        _alertTitle = [alertTitle copy];
        _alertMessage = [alertMessage copy];
        _alertDismissButtonTitle = [alertDismissButtonTitle copy];
        _alertRecoverySuggestionButtonTitle = [alertRecoverySuggestionButtonTitle copy];
        _alertRecoverySuggestionButtonLaunchURL = [alertRecoverySuggestionButtonLaunchURL copy];
    }
    return self;
}

- (instancetype) init {
    return [self _initWithDisabledMode: NSSharingCollaborationModeSendCopy alertTitle: nil alertMessage: nil
               alertDismissButtonTitle: nil alertRecoverySuggestionButtonTitle: nil
alertRecoverySuggestionButtonLaunchURL: nil];
}

- (void) dealloc {
    [_alertTitle release];
    [_alertMessage release];
    [_alertDismissButtonTitle release];
    [_alertRecoverySuggestionButtonTitle release];
    [_alertRecoverySuggestionButtonLaunchURL release];
    [super dealloc];
}

- (NSSharingCollaborationMode) disabledMode { return _disabledMode; }
- (NSString *) alertTitle { return _alertTitle; }
- (NSString *) alertMessage { return _alertMessage; }
- (NSString *) alertDismissButtonTitle { return _alertDismissButtonTitle; }
- (NSString *) alertRecoverySuggestionButtonTitle { return _alertRecoverySuggestionButtonTitle; }
- (NSURL *) alertRecoverySuggestionButtonLaunchURL { return _alertRecoverySuggestionButtonLaunchURL; }

- (id) copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    NSInteger mode = [coder decodeIntegerForKey: @"disabledMode"];
    if (mode != NSSharingCollaborationModeSendCopy && mode != NSSharingCollaborationModeCollaborate) {
        [coder failWithError: [NSError errorWithDomain: NSCocoaErrorDomain code: NSCoderReadCorruptError userInfo: nil]];
        [self release];
        return nil;
    }
    return [self _initWithDisabledMode: (NSSharingCollaborationMode) mode
                            alertTitle: [coder decodeObjectOfClass: [NSString class] forKey: @"alertTitle"]
                         alertMessage: [coder decodeObjectOfClass: [NSString class] forKey: @"alertMessage"]
              alertDismissButtonTitle: [coder decodeObjectOfClass: [NSString class] forKey: @"alertDismissButtonTitle"]
   alertRecoverySuggestionButtonTitle: [coder decodeObjectOfClass: [NSString class] forKey: @"alertRecoverySuggestionButtonTitle"]
alertRecoverySuggestionButtonLaunchURL: [coder decodeObjectOfClass: [NSURL class] forKey: @"alertRecoverySuggestionButtonLaunchURL"]];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeInteger: _disabledMode forKey: @"disabledMode"];
    [coder encodeObject: _alertTitle forKey: @"alertTitle"];
    [coder encodeObject: _alertMessage forKey: @"alertMessage"];
    [coder encodeObject: _alertDismissButtonTitle forKey: @"alertDismissButtonTitle"];
    [coder encodeObject: _alertRecoverySuggestionButtonTitle forKey: @"alertRecoverySuggestionButtonTitle"];
    [coder encodeObject: _alertRecoverySuggestionButtonLaunchURL forKey: @"alertRecoverySuggestionButtonLaunchURL"];
}

@end
