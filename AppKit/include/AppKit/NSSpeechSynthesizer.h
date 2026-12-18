/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>

typedef NSString *NSVoiceGenderName NS_STRING_ENUM;

APPKIT_EXPORT NSVoiceGenderName const NSVoiceGenderFemale;
APPKIT_EXPORT NSVoiceGenderName const NSVoiceGenderMale;
APPKIT_EXPORT NSVoiceGenderName const NSVoiceGenderNeuter;

typedef NSString *NSVoiceAttributeKey NS_STRING_ENUM;

APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceName;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceIdentifier;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceLanguage;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceGender;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceDemoText;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceLocaleIdentifier;

typedef NSString *NSSpeechPropertyKey NS_STRING_ENUM;

APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechRateProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechPitchBaseProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechVolumeProperty;

@class NSArray, NSDictionary;

@interface NSSpeechSynthesizer : NSObject {
    NS_LEGACY_IVAR_PAD(_NSSpeechSynthesizerReserved, 4)
}
+ (NSArray<NSString *> *) availableVoices;
+ (NSString *) defaultVoice;
+ (NSDictionary<NSVoiceAttributeKey, id> *) attributesForVoice: (NSString *) voice;
@end

@protocol NSSpeechSynthesizerDelegate <NSObject>

// TODO

@end
