// CFLAGS: -framework Foundation -framework AppKit
//
// Copyright (C) 2026 Darling developers
//
// AppKit full screen, workspace, pasteboard, sharing service and speech names.
// Values are what a public-API program printed for each constant on macOS 26.7.3.
// Each constant is declared here, so the program links only if the symbol is exported.
// Prints OK, or one line per failure with a non-zero exit status.

#import <Foundation/Foundation.h>
#include <stdio.h>

extern NSString *const NSFullScreenModeSetting;
extern NSString *const NSFullScreenModeWindowLevel;
extern NSString *const NSWorkspaceWillLaunchApplicationNotification;
extern NSString *const NSSoundPboardType;
extern NSString *const NSSharingServiceNamePostImageOnFlickr;
extern NSString *const NSSharingServiceNamePostVideoOnTudou;
extern NSString *const NSSharingServiceNamePostVideoOnVimeo;
extern NSString *const NSSharingServiceNamePostVideoOnYouku;
extern NSString *const NSSharingServiceNameUseAsDesktopPicture;
extern NSString *const NSSharingServiceNameUseAsFacebookProfileImage;
extern NSString *const NSSharingServiceNameUseAsLinkedInProfileImage;
extern NSString *const NSSharingServiceNameUseAsTwitterProfileImage;
extern NSString *const NSSpeechCharacterModeProperty;
extern NSString *const NSSpeechCommandDelimiterProperty;
extern NSString *const NSSpeechCommandPrefix;
extern NSString *const NSSpeechCommandSuffix;
extern NSString *const NSSpeechCurrentVoiceProperty;
extern NSString *const NSSpeechDictionaryAbbreviations;
extern NSString *const NSSpeechDictionaryEntryPhonemes;
extern NSString *const NSSpeechDictionaryEntrySpelling;
extern NSString *const NSSpeechDictionaryLocaleIdentifier;
extern NSString *const NSSpeechDictionaryModificationDate;
extern NSString *const NSSpeechDictionaryPronunciations;
extern NSString *const NSSpeechErrorCount;
extern NSString *const NSSpeechErrorNewestCharacterOffset;
extern NSString *const NSSpeechErrorNewestCode;
extern NSString *const NSSpeechErrorOldestCharacterOffset;
extern NSString *const NSSpeechErrorOldestCode;
extern NSString *const NSSpeechErrorsProperty;
extern NSString *const NSSpeechInputModeProperty;
extern NSString *const NSSpeechModeLiteral;
extern NSString *const NSSpeechModeNormal;
extern NSString *const NSSpeechModePhoneme;
extern NSString *const NSSpeechModeText;
extern NSString *const NSSpeechNumberModeProperty;
extern NSString *const NSSpeechOutputToFileURLProperty;
extern NSString *const NSSpeechPhonemeInfoExample;
extern NSString *const NSSpeechPhonemeInfoHiliteEnd;
extern NSString *const NSSpeechPhonemeInfoHiliteStart;
extern NSString *const NSSpeechPhonemeInfoOpcode;
extern NSString *const NSSpeechPhonemeInfoSymbol;
extern NSString *const NSSpeechPhonemeSymbolsProperty;
extern NSString *const NSSpeechPitchModProperty;
extern NSString *const NSSpeechRecentSyncProperty;
extern NSString *const NSSpeechResetProperty;
extern NSString *const NSSpeechStatusNumberOfCharactersLeft;
extern NSString *const NSSpeechStatusOutputBusy;
extern NSString *const NSSpeechStatusOutputPaused;
extern NSString *const NSSpeechStatusPhonemeCode;
extern NSString *const NSSpeechStatusProperty;
extern NSString *const NSSpeechSynthesizerInfoIdentifier;
extern NSString *const NSSpeechSynthesizerInfoProperty;
extern NSString *const NSSpeechSynthesizerInfoVersion;
extern NSString *const NSVoiceAge;
extern NSString *const NSVoiceGenderNeutral;
extern NSString *const NSVoiceIndividuallySpokenCharacters;
extern NSString *const NSVoiceSupportedCharacters;

int main(void)
{
	int failures = 0;
	setvbuf(stdout, NULL, _IONBF, 0);

	@autoreleasepool {
		const struct { const char *name; NSString *value; NSString *expected; } rows[] = {
			{ "NSFullScreenModeSetting", NSFullScreenModeSetting, @"NSFullScreenModeSetting" },
			{ "NSFullScreenModeWindowLevel", NSFullScreenModeWindowLevel, @"NSFullScreenModeWindowLevel" },
			{ "NSWorkspaceWillLaunchApplicationNotification", NSWorkspaceWillLaunchApplicationNotification, @"NSWorkspaceWillLaunchApplicationNotification" },
			{ "NSSoundPboardType", NSSoundPboardType, @"NSSoundPboardType" },
			{ "NSSharingServiceNamePostImageOnFlickr", NSSharingServiceNamePostImageOnFlickr, @"com.apple.share.Video.upload-image-Flickr" },
			{ "NSSharingServiceNamePostVideoOnTudou", NSSharingServiceNamePostVideoOnTudou, @"com.apple.share.Video.upload-Tudou" },
			{ "NSSharingServiceNamePostVideoOnVimeo", NSSharingServiceNamePostVideoOnVimeo, @"com.apple.share.Video.upload-Vimeo" },
			{ "NSSharingServiceNamePostVideoOnYouku", NSSharingServiceNamePostVideoOnYouku, @"com.apple.share.Video.upload-Youku" },
			{ "NSSharingServiceNameUseAsDesktopPicture", NSSharingServiceNameUseAsDesktopPicture, @"com.apple.share.System.set-desktop-image" },
			{ "NSSharingServiceNameUseAsFacebookProfileImage", NSSharingServiceNameUseAsFacebookProfileImage, @"com.apple.share.Facebook.set-profile-image" },
			{ "NSSharingServiceNameUseAsLinkedInProfileImage", NSSharingServiceNameUseAsLinkedInProfileImage, @"com.apple.share.LinkedIn.set-profile-image" },
			{ "NSSharingServiceNameUseAsTwitterProfileImage", NSSharingServiceNameUseAsTwitterProfileImage, @"com.apple.share.Twitter.set-profile-image" },
			{ "NSSpeechCharacterModeProperty", NSSpeechCharacterModeProperty, @"char" },
			{ "NSSpeechCommandDelimiterProperty", NSSpeechCommandDelimiterProperty, @"dlim" },
			{ "NSSpeechCommandPrefix", NSSpeechCommandPrefix, @"Prefix" },
			{ "NSSpeechCommandSuffix", NSSpeechCommandSuffix, @"Suffix" },
			{ "NSSpeechCurrentVoiceProperty", NSSpeechCurrentVoiceProperty, @"cvox" },
			{ "NSSpeechDictionaryAbbreviations", NSSpeechDictionaryAbbreviations, @"Abbreviations" },
			{ "NSSpeechDictionaryEntryPhonemes", NSSpeechDictionaryEntryPhonemes, @"Phonemes" },
			{ "NSSpeechDictionaryEntrySpelling", NSSpeechDictionaryEntrySpelling, @"Spelling" },
			{ "NSSpeechDictionaryLocaleIdentifier", NSSpeechDictionaryLocaleIdentifier, @"LocaleIdentifier" },
			{ "NSSpeechDictionaryModificationDate", NSSpeechDictionaryModificationDate, @"ModificationDate" },
			{ "NSSpeechDictionaryPronunciations", NSSpeechDictionaryPronunciations, @"Pronunciations" },
			{ "NSSpeechErrorCount", NSSpeechErrorCount, @"Count" },
			{ "NSSpeechErrorNewestCharacterOffset", NSSpeechErrorNewestCharacterOffset, @"NewestCharacterOffset" },
			{ "NSSpeechErrorNewestCode", NSSpeechErrorNewestCode, @"NewestCode" },
			{ "NSSpeechErrorOldestCharacterOffset", NSSpeechErrorOldestCharacterOffset, @"OldestCharacterOffset" },
			{ "NSSpeechErrorOldestCode", NSSpeechErrorOldestCode, @"OldestCode" },
			{ "NSSpeechErrorsProperty", NSSpeechErrorsProperty, @"erro" },
			{ "NSSpeechInputModeProperty", NSSpeechInputModeProperty, @"inpt" },
			{ "NSSpeechModeLiteral", NSSpeechModeLiteral, @"LTRL" },
			{ "NSSpeechModeNormal", NSSpeechModeNormal, @"NORM" },
			{ "NSSpeechModePhoneme", NSSpeechModePhoneme, @"PHON" },
			{ "NSSpeechModeText", NSSpeechModeText, @"TEXT" },
			{ "NSSpeechNumberModeProperty", NSSpeechNumberModeProperty, @"nmbr" },
			{ "NSSpeechOutputToFileURLProperty", NSSpeechOutputToFileURLProperty, @"opaf" },
			{ "NSSpeechPhonemeInfoExample", NSSpeechPhonemeInfoExample, @"Example" },
			{ "NSSpeechPhonemeInfoHiliteEnd", NSSpeechPhonemeInfoHiliteEnd, @"HiliteEnd" },
			{ "NSSpeechPhonemeInfoHiliteStart", NSSpeechPhonemeInfoHiliteStart, @"HiliteStart" },
			{ "NSSpeechPhonemeInfoOpcode", NSSpeechPhonemeInfoOpcode, @"Opcode" },
			{ "NSSpeechPhonemeInfoSymbol", NSSpeechPhonemeInfoSymbol, @"Symbol" },
			{ "NSSpeechPhonemeSymbolsProperty", NSSpeechPhonemeSymbolsProperty, @"phsy" },
			{ "NSSpeechPitchModProperty", NSSpeechPitchModProperty, @"pmod" },
			{ "NSSpeechRecentSyncProperty", NSSpeechRecentSyncProperty, @"sync" },
			{ "NSSpeechResetProperty", NSSpeechResetProperty, @"rset" },
			{ "NSSpeechStatusNumberOfCharactersLeft", NSSpeechStatusNumberOfCharactersLeft, @"NumberOfCharactersLeft" },
			{ "NSSpeechStatusOutputBusy", NSSpeechStatusOutputBusy, @"OutputBusy" },
			{ "NSSpeechStatusOutputPaused", NSSpeechStatusOutputPaused, @"OutputPaused" },
			{ "NSSpeechStatusPhonemeCode", NSSpeechStatusPhonemeCode, @"PhonemeCode" },
			{ "NSSpeechStatusProperty", NSSpeechStatusProperty, @"stat" },
			{ "NSSpeechSynthesizerInfoIdentifier", NSSpeechSynthesizerInfoIdentifier, @"Identifier" },
			{ "NSSpeechSynthesizerInfoProperty", NSSpeechSynthesizerInfoProperty, @"vers" },
			{ "NSSpeechSynthesizerInfoVersion", NSSpeechSynthesizerInfoVersion, @"Version" },
			{ "NSVoiceAge", NSVoiceAge, @"VoiceAge" },
			{ "NSVoiceGenderNeutral", NSVoiceGenderNeutral, @"VoiceGenderNeutral" },
			{ "NSVoiceIndividuallySpokenCharacters", NSVoiceIndividuallySpokenCharacters, @"VoiceIndividuallySpokenCharacters" },
			{ "NSVoiceSupportedCharacters", NSVoiceSupportedCharacters, @"VoiceSupportedCharacters" },
		};
		for (size_t i = 0; i < sizeof rows / sizeof rows[0]; i++) {
			if (![rows[i].value isEqualToString: rows[i].expected]) {
				printf("FAIL: %s is %s\n", rows[i].name, [rows[i].value UTF8String]);
				failures++;
			}
		}
	}

	if (!failures)
		printf("OK\n");
	return failures != 0;
}
