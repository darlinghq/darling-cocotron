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

APPKIT_EXPORT NSVoiceGenderName const NSVoiceGenderNeutral;

APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceAge;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceIndividuallySpokenCharacters;
APPKIT_EXPORT NSVoiceAttributeKey const NSVoiceSupportedCharacters;

APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechCharacterModeProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechCommandDelimiterProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechCurrentVoiceProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechErrorsProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechInputModeProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechNumberModeProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechOutputToFileURLProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechPhonemeSymbolsProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechPitchModProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechRecentSyncProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechResetProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechStatusProperty;
APPKIT_EXPORT NSSpeechPropertyKey const NSSpeechSynthesizerInfoProperty;

typedef NSString *NSSpeechMode NS_STRING_ENUM;

APPKIT_EXPORT NSSpeechMode const NSSpeechModeLiteral;
APPKIT_EXPORT NSSpeechMode const NSSpeechModeNormal;
APPKIT_EXPORT NSSpeechMode const NSSpeechModePhoneme;
APPKIT_EXPORT NSSpeechMode const NSSpeechModeText;

typedef NSString *NSSpeechCommandDelimiterKey NS_STRING_ENUM;

APPKIT_EXPORT NSSpeechCommandDelimiterKey const NSSpeechCommandPrefix;
APPKIT_EXPORT NSSpeechCommandDelimiterKey const NSSpeechCommandSuffix;

typedef NSString *NSSpeechStatusKey NS_STRING_ENUM;

APPKIT_EXPORT NSSpeechStatusKey const NSSpeechStatusNumberOfCharactersLeft;
APPKIT_EXPORT NSSpeechStatusKey const NSSpeechStatusOutputBusy;
APPKIT_EXPORT NSSpeechStatusKey const NSSpeechStatusOutputPaused;
APPKIT_EXPORT NSSpeechStatusKey const NSSpeechStatusPhonemeCode;

typedef NSString *NSSpeechErrorKey NS_STRING_ENUM;

APPKIT_EXPORT NSSpeechErrorKey const NSSpeechErrorCount;
APPKIT_EXPORT NSSpeechErrorKey const NSSpeechErrorNewestCharacterOffset;
APPKIT_EXPORT NSSpeechErrorKey const NSSpeechErrorNewestCode;
APPKIT_EXPORT NSSpeechErrorKey const NSSpeechErrorOldestCharacterOffset;
APPKIT_EXPORT NSSpeechErrorKey const NSSpeechErrorOldestCode;

typedef NSString *NSSpeechPhonemeInfoKey NS_STRING_ENUM;

APPKIT_EXPORT NSSpeechPhonemeInfoKey const NSSpeechPhonemeInfoExample;
APPKIT_EXPORT NSSpeechPhonemeInfoKey const NSSpeechPhonemeInfoHiliteEnd;
APPKIT_EXPORT NSSpeechPhonemeInfoKey const NSSpeechPhonemeInfoHiliteStart;
APPKIT_EXPORT NSSpeechPhonemeInfoKey const NSSpeechPhonemeInfoOpcode;
APPKIT_EXPORT NSSpeechPhonemeInfoKey const NSSpeechPhonemeInfoSymbol;

typedef NSString *NSSpeechDictionaryKey NS_STRING_ENUM;

APPKIT_EXPORT NSSpeechDictionaryKey const NSSpeechDictionaryAbbreviations;
APPKIT_EXPORT NSSpeechDictionaryKey const NSSpeechDictionaryEntryPhonemes;
APPKIT_EXPORT NSSpeechDictionaryKey const NSSpeechDictionaryEntrySpelling;
APPKIT_EXPORT NSSpeechDictionaryKey const NSSpeechDictionaryLocaleIdentifier;
APPKIT_EXPORT NSSpeechDictionaryKey const NSSpeechDictionaryModificationDate;
APPKIT_EXPORT NSSpeechDictionaryKey const NSSpeechDictionaryPronunciations;

typedef NSString *NSSpeechSynthesizerInfoKey NS_STRING_ENUM;

APPKIT_EXPORT NSSpeechSynthesizerInfoKey const NSSpeechSynthesizerInfoIdentifier;
APPKIT_EXPORT NSSpeechSynthesizerInfoKey const NSSpeechSynthesizerInfoVersion;

@class NSArray, NSDictionary, NSError, NSURL;
@protocol NSSpeechSynthesizerDelegate;
struct SpeechChannelRecord;

typedef NS_ENUM(NSUInteger, NSSpeechBoundary) {
    NSSpeechImmediateBoundary = 0,
    NSSpeechWordBoundary = 1,
    NSSpeechSentenceBoundary = 2
};

@interface NSSpeechSynthesizer : NSObject {
    NS_EXTRA_IVARS_BEGIN(NSSpeechSynthesizer)
        struct SpeechChannelRecord *_channel;
        id _delegate; // weak
        NSUInteger _pending; // texts whose end the delegate has not been told yet
        BOOL _interrupted;
        BOOL _usesFeedbackWindow;
    NS_EXTRA_IVARS_END(NSSpeechSynthesizer)
}
+ (NSArray<NSString *> *) availableVoices;
+ (NSString *) defaultVoice;
+ (NSDictionary<NSVoiceAttributeKey, id> *) attributesForVoice: (NSString *) voice;
+ (BOOL) isAnyApplicationSpeaking;
- (nullable instancetype) initWithVoice: (nullable NSString *) voice;
@property (weak, nullable) id<NSSpeechSynthesizerDelegate> delegate;
@property (readonly, getter=isSpeaking) BOOL speaking;
@property float rate;
@property float volume;
@property BOOL usesFeedbackWindow;
- (nullable NSString *) voice;
- (BOOL) setVoice: (nullable NSString *) voice;
- (BOOL) startSpeakingString: (NSString *) string;
- (BOOL) startSpeakingString: (NSString *) string toURL: (nullable NSURL *) url;
- (void) stopSpeaking;
- (void) stopSpeakingAtBoundary: (NSSpeechBoundary) boundary;
- (void) pauseSpeakingAtBoundary: (NSSpeechBoundary) boundary;
- (void) continueSpeaking;
- (nullable NSString *) phonemesFromText: (NSString *) text;
- (void) addSpeechDictionary: (NSDictionary *) dictionary;
- (nullable id) objectForProperty: (NSSpeechPropertyKey) property error: (NSError * _Nullable * _Nullable) error;
- (BOOL) setObject: (nullable id) object forProperty: (NSSpeechPropertyKey) property
             error: (NSError * _Nullable * _Nullable) error;
@end

@protocol NSSpeechSynthesizerDelegate <NSObject>

@optional
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender didFinishSpeaking: (BOOL) finishedSpeaking;
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender willSpeakWord: (NSRange) characterRange ofString: (NSString *) string;
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender willSpeakPhoneme: (short) phonemeOpcode;
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender didEncounterErrorAtIndex: (NSUInteger) characterIndex
                ofString: (NSString *) string message: (NSString *) message;
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender didEncounterSyncMessage: (NSString *) message;

@end
