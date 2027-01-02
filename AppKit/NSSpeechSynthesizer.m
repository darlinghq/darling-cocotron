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
#import <Foundation/Foundation.h>
#import <Foundation/NSLegacyIvarAccess.h>
#import <SpeechSynthesis/SpeechSynthesis.h>
#import <objc/runtime.h>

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

@interface NSSpeechSynthesizer ()
- (void) _deliverWord: (NSArray *) event;
- (void) _deliverPhoneme: (NSNumber *) opcode;
- (void) _deliverSync: (NSString *) message;
- (void) _deliverError: (NSError *) error;
- (void) _deliverDone: (id) unused;
@end

static NSString *voiceIdentifier(VoiceSpec voice) {
    return [NSString stringWithFormat: @"org.darlinghq.speech.%08lx.%08lx",
        (unsigned long)voice.creator, (unsigned long)voice.id];
}

static BOOL findVoice(NSString *identifier, VoiceSpec *spec) {
    SInt16 count = 0;
    CountVoices(&count);
    for (int index = 1; index <= count; index++) {
        if (GetIndVoice(index, spec) == noErr && (identifier == nil || [identifier isEqualToString: voiceIdentifier(*spec)]))
            return YES;
    }
    return NO;
}

static void queueEvent(SRefCon refCon, SEL selector, id event) {
    [(NSSpeechSynthesizer *)(uintptr_t)refCon performSelectorOnMainThread: selector
        withObject: event waitUntilDone: NO];
}

static void didSpeakWord(SpeechChannel channel, SRefCon refCon, CFStringRef string, CFRange range) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSRange word = NSMakeRange(range.location, range.length);
    queueEvent(refCon, @selector(_deliverWord:),
        [NSArray arrayWithObjects: (NSString *)string, [NSValue valueWithRange: word], nil]);
    [pool drain];
}

static void didSpeakPhoneme(SpeechChannel channel, SRefCon refCon, SInt16 opcode) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    queueEvent(refCon, @selector(_deliverPhoneme:), [NSNumber numberWithShort: opcode]);
    [pool drain];
}

static void didReachSync(SpeechChannel channel, SRefCon refCon, OSType mark) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    // QUIRK: the text of the message is the four bytes as they lie in memory, so that a program on an Intel Mac gets 'DCBA'
    // for [[sync 'ABCD']]. Not documented. Evidence: black-box observation on macOS 10.14.4, x86_64 (tier 2).
    // Test: appkit-image-speech-apis.m (testSpeechEvents).
    NSString *message = [[[NSString alloc] initWithBytes: &mark length: sizeof mark
        encoding: NSMacOSRomanStringEncoding] autorelease];
    queueEvent(refCon, @selector(_deliverSync:), message);
    [pool drain];
}

static void didEncounterError(SpeechChannel channel, SRefCon refCon, CFErrorRef error) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    queueEvent(refCon, @selector(_deliverError:), (NSError *)error);
    [pool drain];
}

static void didFinish(SpeechChannel channel, SRefCon refCon) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    queueEvent(refCon, @selector(_deliverDone:), nil);
    [pool drain];
}

static BOOL isPublicProperty(NSString *property) {
    return [[NSArray arrayWithObjects: NSSpeechRateProperty, NSSpeechPitchBaseProperty, NSSpeechPitchModProperty,
        NSSpeechVolumeProperty, NSSpeechCharacterModeProperty, NSSpeechNumberModeProperty, NSSpeechInputModeProperty,
        NSSpeechCommandDelimiterProperty, NSSpeechCurrentVoiceProperty, NSSpeechErrorsProperty,
        NSSpeechOutputToFileURLProperty, NSSpeechPhonemeSymbolsProperty, NSSpeechRecentSyncProperty,
        NSSpeechResetProperty, NSSpeechStatusProperty, NSSpeechSynthesizerInfoProperty, nil] containsObject: property];
}

@implementation NSSpeechSynthesizer

- (id<NSSpeechSynthesizerDelegate>) delegate {
    return objc_loadWeak(&NS_EXTRA(NSSpeechSynthesizer, self)->_delegate);
}

- (void) setDelegate: (id<NSSpeechSynthesizerDelegate>) delegate {
    objc_storeWeak(&NS_EXTRA(NSSpeechSynthesizer, self)->_delegate, delegate);
}

- (BOOL) usesFeedbackWindow {
    BOOL value;
    @synchronized (self) {
        value = NS_EXTRA(NSSpeechSynthesizer, self)->_usesFeedbackWindow;
    }
    return value;
}

- (void) setUsesFeedbackWindow: (BOOL) enabled {
    // The manager has no feedback window to show.
    @synchronized (self) {
        NS_EXTRA(NSSpeechSynthesizer, self)->_usesFeedbackWindow = enabled;
    }
}

+ (NSArray *) availableVoices {
    NSMutableArray *result = [NSMutableArray array];
    SInt16 count = 0;
    CountVoices(&count);
    for (int index = 1; index <= count; index++) {
        VoiceSpec spec;
        if (GetIndVoice(index, &spec) == noErr)
            [result addObject: voiceIdentifier(spec)];
    }
    return [[result copy] autorelease];
}

+ (NSString *) defaultVoice {
    VoiceSpec spec;
    return findVoice(nil, &spec) ? voiceIdentifier(spec) : nil;
}

+ (NSDictionary *) attributesForVoice: (NSString *) voice {
    VoiceSpec spec;
    VoiceDescription description;
    if (!findVoice(voice, &spec) || GetVoiceDescription(&spec, &description, sizeof description) != noErr)
        return nil;
    NSString *name = [[[NSString alloc] initWithBytes: description.name + 1 length: description.name[0]
        encoding: NSMacOSRomanStringEncoding] autorelease];
    NSString *comment = [[[NSString alloc] initWithBytes: description.comment + 1 length: description.comment[0]
        encoding: NSMacOSRomanStringEncoding] autorelease];
    NSString *gender = NSVoiceGenderNeuter;
    if (description.gender == kFemale)
        gender = NSVoiceGenderFemale;
    else if (description.gender == kMale)
        gender = NSVoiceGenderMale;
    NSMutableDictionary *attributes = [NSMutableDictionary dictionaryWithObjectsAndKeys:
        voiceIdentifier(spec), NSVoiceIdentifier, name, NSVoiceName, gender, NSVoiceGender,
        [NSNumber numberWithShort: description.age], NSVoiceAge, comment, NSVoiceDemoText, nil];
    if (description.language == 0)
        [attributes setObject: description.region == 0 ? @"en-US" : @"en" forKey: NSVoiceLanguage];
    if (description.language == 0 && description.region == 0)
        [attributes setObject: @"en_US" forKey: NSVoiceLocaleIdentifier];
    return [[attributes copy] autorelease];
}

+ (BOOL) isAnyApplicationSpeaking {
    return SpeechBusySystemWide() != 0;
}

- (instancetype) init {
    return [self initWithVoice: nil];
}

- (instancetype) initWithVoice: (NSString *) voice {
    if ((self = [super init])) {
        VoiceSpec spec;
        SpeechChannel channel = NULL;
        if ((voice != nil && !findVoice(voice, &spec)) ||
            NewSpeechChannel(voice ? &spec : NULL, &channel) != noErr) {
            [self release];
            return nil;
        }
        NS_EXTRA(NSSpeechSynthesizer, self)->_channel = channel;
        SetSpeechInfo(channel, soRefCon, self);
        SetSpeechInfo(channel, soSpeechDoneCallBack, (const void *)didFinish);
        SetSpeechInfo(channel, soSyncCallBack, (const void *)didReachSync);
        SetSpeechInfo(channel, soPhonemeCallBack, (const void *)didSpeakPhoneme);
        SetSpeechProperty(channel, kSpeechWordCFCallBack, (CFTypeRef)[NSNumber numberWithLong: (long)didSpeakWord]);
        SetSpeechProperty(channel, kSpeechErrorCFCallBack, (CFTypeRef)[NSNumber numberWithLong: (long)didEncounterError]);
    }
    return self;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSSpeechSynthesizer, self)) {
        SpeechChannel channel = NS_EXTRA(NSSpeechSynthesizer, self)->_channel;
        if (channel != NULL)
            DisposeSpeechChannel(channel);
        objc_storeWeak(&NS_EXTRA(NSSpeechSynthesizer, self)->_delegate, nil);
    }
    NS_EXTRA_FREE(NSSpeechSynthesizer, self);
    [super dealloc];
}

- (NSString *) voice {
    NSDictionary *voice = [self objectForProperty: NSSpeechCurrentVoiceProperty error: NULL];
    if (voice == nil)
        return nil;
    VoiceSpec spec = {[[voice objectForKey: (id)kSpeechVoiceCreator] unsignedIntValue],
        [[voice objectForKey: (id)kSpeechVoiceID] unsignedIntValue]};
    return voiceIdentifier(spec);
}

- (BOOL) setVoice: (NSString *) voice {
    VoiceSpec spec;
    return findVoice(voice, &spec) && SetSpeechInfo(NS_EXTRA(NSSpeechSynthesizer, self)->_channel, soCurrentVoice, &spec) == noErr;
}

- (id) objectForProperty: (NSSpeechPropertyKey) property error: (NSError **) error {
    CFTypeRef value = NULL;
    OSErr status = isPublicProperty(property) ?
        CopySpeechProperty(NS_EXTRA(NSSpeechSynthesizer, self)->_channel, (CFStringRef)property, &value) : siUnknownInfoType;
    if (status != noErr && error != NULL)
        *error = [NSError errorWithDomain: NSOSStatusErrorDomain code: status userInfo: nil];
    return [(id)value autorelease];
}

- (BOOL) setObject: (id) object forProperty: (NSSpeechPropertyKey) property error: (NSError **) error {
    OSErr status = isPublicProperty(property) ?
        SetSpeechProperty(NS_EXTRA(NSSpeechSynthesizer, self)->_channel, (CFStringRef)property, (CFTypeRef)object) : siUnknownInfoType;
    if (status != noErr && error != NULL)
        *error = [NSError errorWithDomain: NSOSStatusErrorDomain code: status userInfo: nil];
    return status == noErr;
}

- (float) rate {
    return [[self objectForProperty: NSSpeechRateProperty error: NULL] floatValue];
}

- (void) setRate: (float) rate {
    [self setObject: [NSNumber numberWithFloat: rate] forProperty: NSSpeechRateProperty error: NULL];
}

- (float) volume {
    return [[self objectForProperty: NSSpeechVolumeProperty error: NULL] floatValue];
}

- (void) setVolume: (float) volume {
    [self setObject: [NSNumber numberWithFloat: volume] forProperty: NSSpeechVolumeProperty error: NULL];
}

// While speech is paused the synthesizer is not speaking, although the manager is still busy with the text.
- (BOOL) isSpeaking {
    SpeechStatusInfo status;
    return GetSpeechInfo(NS_EXTRA(NSSpeechSynthesizer, self)->_channel, soStatus, &status) == noErr &&
        status.outputBusy && !status.outputPaused;
}

- (BOOL) startSpeakingString: (NSString *) string {
    return [self startSpeakingString: string toURL: nil];
}

// Every accepted text keeps the synthesizer alive until the delegate has been told that it is finished. A text that is
// still being spoken is stopped first. Nil and an empty text are refused. Compared with macOS 10.14.4 and 26.7.3.
- (BOOL) startSpeakingString: (NSString *) string toURL: (NSURL *) url {
    NSString *snapshot = [[string copy] autorelease];
    BOOL accepted = NO;
    if ([snapshot length] == 0)
        return NO;
    @synchronized (self) {
        SpeechChannel channel = NS_EXTRA(NSSpeechSynthesizer, self)->_channel;
        // The manager rejects file output while it has no audio renderer.
        if (url == nil || [self setObject: url forProperty: NSSpeechOutputToFileURLProperty error: NULL]) {
            // Stopped this way the earlier text still gets its callback, which replacing it would leave out.
            StopSpeechAt(channel, kImmediate);
            accepted = SpeakCFString(channel, (CFStringRef)snapshot, NULL) == noErr;
        }
        if (accepted) {
            NS_EXTRA(NSSpeechSynthesizer, self)->_pending++;
            NS_EXTRA(NSSpeechSynthesizer, self)->_interrupted = NO;
            [self retain];
        }
    }
    return accepted;
}

- (void) pauseSpeakingAtBoundary: (NSSpeechBoundary) boundary {
    if (boundary <= NSSpeechSentenceBoundary)
        PauseSpeechAt(NS_EXTRA(NSSpeechSynthesizer, self)->_channel, (SInt32)boundary);
}

- (void) continueSpeaking {
    ContinueSpeech(NS_EXTRA(NSSpeechSynthesizer, self)->_channel);
}

- (void) stopSpeaking {
    [self stopSpeakingAtBoundary: NSSpeechImmediateBoundary];
}

- (void) stopSpeakingAtBoundary: (NSSpeechBoundary) boundary {
    @synchronized (self) {
        SpeechChannel channel = NS_EXTRA(NSSpeechSynthesizer, self)->_channel;
        SpeechStatusInfo status;
        if (boundary <= NSSpeechSentenceBoundary && GetSpeechInfo(channel, soStatus, &status) == noErr && status.outputBusy &&
            StopSpeechAt(channel, (SInt32)boundary) == noErr)
            NS_EXTRA(NSSpeechSynthesizer, self)->_interrupted = YES;
    }
}

- (NSString *) phonemesFromText: (NSString *) text {
    CFStringRef result = NULL;
    CopyPhonemesFromText(NS_EXTRA(NSSpeechSynthesizer, self)->_channel, (CFStringRef)text, &result);
    return [(NSString *)result autorelease];
}

- (void) addSpeechDictionary: (NSDictionary *) dictionary {
    UseSpeechDictionary(NS_EXTRA(NSSpeechSynthesizer, self)->_channel, (CFDictionaryRef)dictionary);
}

- (void) _deliverWord: (NSArray *) event {
    id<NSSpeechSynthesizerDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(speechSynthesizer:willSpeakWord:ofString:)])
        [delegate speechSynthesizer: self willSpeakWord: [[event objectAtIndex: 1] rangeValue] ofString: [event objectAtIndex: 0]];
}

- (void) _deliverPhoneme: (NSNumber *) opcode {
    id<NSSpeechSynthesizerDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(speechSynthesizer:willSpeakPhoneme:)])
        [delegate speechSynthesizer: self willSpeakPhoneme: [opcode shortValue]];
}

- (void) _deliverSync: (NSString *) message {
    id<NSSpeechSynthesizerDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(speechSynthesizer:didEncounterSyncMessage:)])
        [delegate speechSynthesizer: self didEncounterSyncMessage: message];
}

- (void) _deliverError: (NSError *) error {
    id<NSSpeechSynthesizerDelegate> delegate = [self delegate];
    NSDictionary *info = [error userInfo];
    if ([delegate respondsToSelector: @selector(speechSynthesizer:didEncounterErrorAtIndex:ofString:message:)])
        [delegate speechSynthesizer: self didEncounterErrorAtIndex: [[info objectForKey: (id)kSpeechErrorCallbackCharacterOffset] unsignedIntegerValue]
            ofString: [info objectForKey: (id)kSpeechErrorCallbackSpokenString] message: [error localizedDescription]];
}

- (void) _deliverDone: (id) unused {
    BOOL finished;
    @synchronized (self) {
        // A text that another one follows already was stopped for it.
        finished = NS_EXTRA(NSSpeechSynthesizer, self)->_pending == 1 && !NS_EXTRA(NSSpeechSynthesizer, self)->_interrupted;
        NS_EXTRA(NSSpeechSynthesizer, self)->_pending--;
    }
    @try {
        id<NSSpeechSynthesizerDelegate> delegate = [self delegate];
        if ([delegate respondsToSelector: @selector(speechSynthesizer:didFinishSpeaking:)])
            [delegate speechSynthesizer: self didFinishSpeaking: finished];
    }
    @finally {
        [self release];
    }
}

@end
