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

#import <AppKit/NSSpeechSynthesizer.h>
#import <Foundation/NSArray.h>

NSVoiceGenderName const NSVoiceGenderFemale = @"VoiceGenderFemale";
NSVoiceGenderName const NSVoiceGenderMale = @"VoiceGenderMale";

// Values observed on macOS 26.1 (black-box probe of the public constants).
NSVoiceGenderName const NSVoiceGenderNeuter = @"VoiceGenderNeuter";
NSVoiceAttributeKey const NSVoiceIdentifier = @"VoiceIdentifier";
NSVoiceAttributeKey const NSVoiceLanguage = @"VoiceLanguage";

NSVoiceAttributeKey const NSVoiceName = @"VoiceName";
NSVoiceAttributeKey const NSVoiceGender = @"VoiceGender";
NSVoiceAttributeKey const NSVoiceDemoText = @"VoiceDemoText";
NSVoiceAttributeKey const NSVoiceLocaleIdentifier = @"VoiceLocaleIdentifier";

NSSpeechPropertyKey const NSSpeechRateProperty = @"rate";
NSSpeechPropertyKey const NSSpeechPitchBaseProperty = @"pbas";
NSSpeechPropertyKey const NSSpeechVolumeProperty = @"volm";

// Values observed on macOS 26.7.3.
NSVoiceGenderName const NSVoiceGenderNeutral = @"VoiceGenderNeutral";

NSVoiceAttributeKey const NSVoiceAge = @"VoiceAge";
NSVoiceAttributeKey const NSVoiceIndividuallySpokenCharacters = @"VoiceIndividuallySpokenCharacters";
NSVoiceAttributeKey const NSVoiceSupportedCharacters = @"VoiceSupportedCharacters";

NSSpeechPropertyKey const NSSpeechCharacterModeProperty = @"char";
NSSpeechPropertyKey const NSSpeechCommandDelimiterProperty = @"dlim";
NSSpeechPropertyKey const NSSpeechCurrentVoiceProperty = @"cvox";
NSSpeechPropertyKey const NSSpeechErrorsProperty = @"erro";
NSSpeechPropertyKey const NSSpeechInputModeProperty = @"inpt";
NSSpeechPropertyKey const NSSpeechNumberModeProperty = @"nmbr";
NSSpeechPropertyKey const NSSpeechOutputToFileURLProperty = @"opaf";
NSSpeechPropertyKey const NSSpeechPhonemeSymbolsProperty = @"phsy";
NSSpeechPropertyKey const NSSpeechPitchModProperty = @"pmod";
NSSpeechPropertyKey const NSSpeechRecentSyncProperty = @"sync";
NSSpeechPropertyKey const NSSpeechResetProperty = @"rset";
NSSpeechPropertyKey const NSSpeechStatusProperty = @"stat";
NSSpeechPropertyKey const NSSpeechSynthesizerInfoProperty = @"vers";

NSSpeechMode const NSSpeechModeLiteral = @"LTRL";
NSSpeechMode const NSSpeechModeNormal = @"NORM";
NSSpeechMode const NSSpeechModePhoneme = @"PHON";
NSSpeechMode const NSSpeechModeText = @"TEXT";

NSSpeechCommandDelimiterKey const NSSpeechCommandPrefix = @"Prefix";
NSSpeechCommandDelimiterKey const NSSpeechCommandSuffix = @"Suffix";

NSSpeechStatusKey const NSSpeechStatusNumberOfCharactersLeft = @"NumberOfCharactersLeft";
NSSpeechStatusKey const NSSpeechStatusOutputBusy = @"OutputBusy";
NSSpeechStatusKey const NSSpeechStatusOutputPaused = @"OutputPaused";
NSSpeechStatusKey const NSSpeechStatusPhonemeCode = @"PhonemeCode";

NSSpeechErrorKey const NSSpeechErrorCount = @"Count";
NSSpeechErrorKey const NSSpeechErrorNewestCharacterOffset = @"NewestCharacterOffset";
NSSpeechErrorKey const NSSpeechErrorNewestCode = @"NewestCode";
NSSpeechErrorKey const NSSpeechErrorOldestCharacterOffset = @"OldestCharacterOffset";
NSSpeechErrorKey const NSSpeechErrorOldestCode = @"OldestCode";

NSSpeechPhonemeInfoKey const NSSpeechPhonemeInfoExample = @"Example";
NSSpeechPhonemeInfoKey const NSSpeechPhonemeInfoHiliteEnd = @"HiliteEnd";
NSSpeechPhonemeInfoKey const NSSpeechPhonemeInfoHiliteStart = @"HiliteStart";
NSSpeechPhonemeInfoKey const NSSpeechPhonemeInfoOpcode = @"Opcode";
NSSpeechPhonemeInfoKey const NSSpeechPhonemeInfoSymbol = @"Symbol";

NSSpeechDictionaryKey const NSSpeechDictionaryAbbreviations = @"Abbreviations";
NSSpeechDictionaryKey const NSSpeechDictionaryEntryPhonemes = @"Phonemes";
NSSpeechDictionaryKey const NSSpeechDictionaryEntrySpelling = @"Spelling";
NSSpeechDictionaryKey const NSSpeechDictionaryLocaleIdentifier = @"LocaleIdentifier";
NSSpeechDictionaryKey const NSSpeechDictionaryModificationDate = @"ModificationDate";
NSSpeechDictionaryKey const NSSpeechDictionaryPronunciations = @"Pronunciations";

NSSpeechSynthesizerInfoKey const NSSpeechSynthesizerInfoIdentifier = @"Identifier";
NSSpeechSynthesizerInfoKey const NSSpeechSynthesizerInfoVersion = @"Version";

@implementation NSSpeechSynthesizer

// There is no speech synthesizer, so there are no voices.

+ (NSArray<NSString *> *) availableVoices {
    return [NSArray array];
}

+ (NSString *) defaultVoice {
    return nil;
}

+ (NSDictionary<NSVoiceAttributeKey, id> *) attributesForVoice: (NSString *) voice {
    return nil;
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end
