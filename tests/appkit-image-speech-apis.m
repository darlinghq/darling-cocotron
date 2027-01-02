// Copyright (C) 2027 Lubos Dolezel
//
// NSSpeechSynthesizer and NSSpeechRecognizer, and smaller additions to the image, color, drawing and sound classes. The expected
// values are documented or were observed on macOS 10.14.4, 26.7.3 and 27.3 through the public API. No sound is played.

#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <CoreImage/CIColor.h>
#import <ColorSync/ColorSync.h>
#import <SpeechSynthesis/SpeechSynthesis.h>
#include <stdio.h>

// The guest exposes these selectors even with an older deployment target.
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static int failures;
#define EXPECT(condition) do { \
    if (!(condition)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); failures++; } \
} while (0)

@interface SpeechObserver : NSObject <NSSpeechSynthesizerDelegate, NSSpeechRecognizerDelegate> {
@public
    NSUInteger words, phonemes, syncs, errors, finishes, interruptions;
    BOOL finished;
}
@end

@implementation SpeechObserver
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender willSpeakWord: (NSRange) range ofString: (NSString *) string {
    EXPECT([NSThread isMainThread]);
    EXPECT(range.location <= [string length] && range.length <= [string length] - range.location);
    EXPECT(range.length != 0);
    words++;
}
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender willSpeakPhoneme: (short) opcode {
    EXPECT([NSThread isMainThread] && opcode != 0);
    phonemes++;
}
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender didEncounterSyncMessage: (NSString *) message {
    // The bytes of the mark as they lie in memory.
    const OSType mark = 'ABCD';
    NSString *expected = [[[NSString alloc] initWithBytes: &mark length: 4 encoding: NSMacOSRomanStringEncoding] autorelease];
    EXPECT([NSThread isMainThread] && [message isEqualToString: expected]);
    syncs++;
}
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender didEncounterErrorAtIndex: (NSUInteger) index
               ofString: (NSString *) string message: (NSString *) message {
    EXPECT([NSThread isMainThread] && index < [string length] && [message length] != 0);
    errors++;
}
- (void) speechSynthesizer: (NSSpeechSynthesizer *) sender didFinishSpeaking: (BOOL) value {
    EXPECT([NSThread isMainThread]);
    finished = value;
    if (!value)
        interruptions++;
    finishes++;
}
- (void) speechRecognizer: (NSSpeechRecognizer *) sender didRecognizeCommand: (NSString *) command {
    EXPECT(NO);
}
@end

static void runFor(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void waitForFinish(SpeechObserver *observer, NSUInteger count) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 4];
    while (observer->finishes < count && [deadline timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: .02]];
    }
    EXPECT(observer->finishes == count);
}

static void testSpeech(void) {
    SpeechObserver *observer = [[[SpeechObserver alloc] init] autorelease];
    NSSpeechSynthesizer *speech = [[[NSSpeechSynthesizer alloc] initWithVoice: nil] autorelease];
    EXPECT(speech != nil && ![speech isSpeaking]);
    EXPECT([[[NSSpeechSynthesizer availableVoices] firstObject] isEqual: [NSSpeechSynthesizer defaultVoice]]);
    EXPECT([[NSSpeechSynthesizer attributesForVoice: [speech voice]] objectForKey: NSVoiceName] != nil);
    EXPECT(![speech setVoice: @"invalid.voice"] && [speech setVoice: nil]);
    EXPECT([speech rate] > 0 && [speech volume] == 1);
    [speech setRate: 1200];
    [speech setRate: -1];
    [speech setVolume: .5];
    [speech setVolume: 2];
    EXPECT([speech rate] == 1200 && [speech volume] == .5);
    [speech setUsesFeedbackWindow: YES];
    EXPECT([speech usesFeedbackWindow]);
    [speech setDelegate: observer];
    EXPECT([speech delegate] == observer);
    EXPECT([speech setObject: [NSNumber numberWithInt: 51] forProperty: NSSpeechPitchBaseProperty error: NULL]);
    EXPECT([[speech objectForProperty: NSSpeechPitchBaseProperty error: NULL] intValue] == 51);
    NSError *error = nil;
    EXPECT([speech objectForProperty: @"invalid" error: &error] == nil && error != nil);
    EXPECT(![speech setObject: nil forProperty: @"invalid" error: NULL]);
    EXPECT([[speech phonemesFromText: @"fish"] length] != 0);
    EXPECT([[speech phonemesFromText: @""] length] == 0);
    NSDictionary *entry = [NSDictionary dictionaryWithObjectsAndKeys: @"probe", NSSpeechDictionaryEntrySpelling,
        @"z", NSSpeechDictionaryEntryPhonemes, nil];
    [speech addSpeechDictionary: [NSDictionary dictionaryWithObject: [NSArray arrayWithObject: entry]
        forKey: NSSpeechDictionaryPronunciations]];
    EXPECT([[speech phonemesFromText: @"Probe"] isEqualToString: @"z"]);
    [speech pauseSpeakingAtBoundary: (NSSpeechBoundary)42];
    [speech continueSpeaking];
    [NSSpeechSynthesizer isAnyApplicationSpeaking];

    NSArray *symbols = [speech objectForProperty: NSSpeechPhonemeSymbolsProperty error: NULL];
    NSDictionary *bait = [symbols count] == 42 ? [symbols objectAtIndex: 3] : nil;
    EXPECT([[bait objectForKey: NSSpeechPhonemeInfoSymbol] isEqual: @"EY"] &&
        [[bait objectForKey: NSSpeechPhonemeInfoOpcode] intValue] == 3 &&
        [[bait objectForKey: NSSpeechPhonemeInfoHiliteStart] intValue] == 1 &&
        [[bait objectForKey: NSSpeechPhonemeInfoHiliteEnd] intValue] == 3);

    // An empty text is refused, and white space is finished at once.
    EXPECT(![speech startSpeakingString: @""] && ![speech startSpeakingString: nil]);
    EXPECT([speech startSpeakingString: @"  "]);
    waitForFinish(observer, 1);
    EXPECT(observer->finished && observer->words == 0);
    EXPECT([speech startSpeakingString: @"one two [[sync ABCD]] [[unknown]]"]);
    EXPECT([speech isSpeaking]);
    waitForFinish(observer, 2);
    EXPECT(observer->finished && observer->words == 2 && observer->phonemes != 0 && observer->syncs == 1 && observer->errors == 1);

    // Paused speech is not speaking, goes on, and can be stopped.
    [speech setRate: 300];
    EXPECT([speech startSpeakingString: @"one two three"]);
    [speech pauseSpeakingAtBoundary: NSSpeechImmediateBoundary];
    EXPECT(![speech isSpeaking]);
    runFor(.8);
    EXPECT(observer->finishes == 2);
    [speech continueSpeaking];
    EXPECT([speech isSpeaking]);
    waitForFinish(observer, 3);
    EXPECT(observer->finished && observer->words == 5);
    EXPECT([speech startSpeakingString: @"one two three four five"]);
    [speech pauseSpeakingAtBoundary: NSSpeechImmediateBoundary];
    [speech stopSpeaking];
    waitForFinish(observer, 4);
    EXPECT(!observer->finished && ![speech isSpeaking]);

    // A second text stops the first; both are finished, in order.
    EXPECT([speech startSpeakingString: @"one two three four five six seven eight"]);
    EXPECT([speech startSpeakingString: @"nine"]);
    waitForFinish(observer, 6);
    EXPECT(observer->finished && observer->interruptions == 2);

    // Without anything to say the calls do nothing.
    [speech stopSpeaking];
    [speech stopSpeakingAtBoundary: NSSpeechWordBoundary];
    [speech continueSpeaking];
    runFor(.2);
    EXPECT(observer->finishes == 6);

    // Synthesizers do not disturb each other, and one that is released goes on to its end.
    SpeechObserver *second = [[[SpeechObserver alloc] init] autorelease];
    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
    NSSpeechSynthesizer *other = [[NSSpeechSynthesizer alloc] initWithVoice: [[NSSpeechSynthesizer availableVoices] lastObject]];
    [other setDelegate: second];
    [other setRate: 300];
    EXPECT([speech startSpeakingString: @"one two three four"] && [other startSpeakingString: @"one two"]);
    EXPECT([NSSpeechSynthesizer isAnyApplicationSpeaking]);
    [other release];
    [inner drain];
    [speech stopSpeaking];
    waitForFinish(second, 1);
    waitForFinish(observer, 7);
    EXPECT(second->finished && second->words == 2 && !observer->finished);

    // The delegate is not kept, and its end is noticed.
    SpeechObserver *gone = [[SpeechObserver alloc] init];
    [speech setDelegate: gone];
    EXPECT([speech startSpeakingString: @"one"]);
    inner = [[NSAutoreleasePool alloc] init];
    [gone release];
    [inner drain];
    runFor(.5);
    EXPECT([speech delegate] == nil && ![speech isSpeaking]);
    [speech setDelegate: observer];
    EXPECT([[[NSSpeechSynthesizer alloc] initWithVoice: @"invalid.voice"] autorelease] == nil);

    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent: [[NSProcessInfo processInfo] globallyUniqueString]];
    NSURL *url = [NSURL fileURLWithPath: path];
#ifdef DARLING
    EXPECT(![speech startSpeakingString: @"test" toURL: url]);
    EXPECT(![[NSFileManager defaultManager] fileExistsAtPath: path]);
#endif

    NSSpeechRecognizer *recognizer = [[[NSSpeechRecognizer alloc] init] autorelease];
    EXPECT(recognizer != nil);
    NSMutableArray *commands = [NSMutableArray arrayWithObject: @"test"];
    [recognizer setCommands: commands];
    [commands removeAllObjects];
    EXPECT([[recognizer commands] count] == 1);
    [recognizer setDelegate: observer];
    EXPECT([recognizer delegate] == observer);
    [recognizer setDisplayedCommandsTitle: @"Title"];
    EXPECT([[recognizer displayedCommandsTitle] isEqual: @"Title"]);
    [recognizer setBlocksOtherRecognizers: YES];
    [recognizer setListensInForegroundOnly: NO];
    EXPECT([recognizer blocksOtherRecognizers] && ![recognizer listensInForegroundOnly]);
    [recognizer startListening];
    [recognizer stopListening];
    runFor(.02);
    EXPECT(observer->finishes == 7);
}

#define EXPECT_RAISES(exception, statement) do { \
    NSString *raised = nil; \
    @try { statement; } @catch (NSException *e) { raised = [e name]; } \
    if (![raised isEqual: exception]) { \
        fprintf(stderr, "FAIL line %d: %s raises %s\n", __LINE__, #statement, raised ? [raised UTF8String] : "nothing"); failures++; } \
} while (0)

static void testDrawingObjects(void) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    NSFont *font = [NSFont systemFontOfSize: 14];
    const UniChar letter = 'A';
    CGGlyph glyph = 0;
    CTFontRef ctFont = CTFontCreateWithName((CFStringRef)[font fontName], 14, NULL);
    EXPECT(CTFontGetGlyphsForCharacters(ctFont, &letter, &glyph, 1) && glyph != 0);
    CFRelease(ctFont);
    [path appendBezierPathWithCGGlyphs: NULL count: 0 inFont: font];
    EXPECT([path isEmpty]);
    EXPECT_RAISES(NSGenericException, [path appendBezierPathWithCGGlyph: glyph inFont: font]);
    const CGGlyph glyphs[] = {glyph, glyph};
    [path moveToPoint: NSMakePoint(10, 20)];
    [path appendBezierPathWithCGGlyphs: glyphs count: 2 inFont: font];
    // The path ends where the next glyph would be.
    EXPECT([path elementAtIndex: [path elementCount] - 1] == NSMoveToBezierPathElement);
    EXPECT(fabs([path currentPoint].x - 10 - 2 * [font advancementForGlyph: glyph].width) < .1 && [path currentPoint].y == 20);
    EXPECT(NSMinX([path bounds]) >= 9 && fabs(NSMinY([path bounds]) - 20) < .5 && NSHeight([path bounds]) > 8);

    NSColor *color = [NSColor colorWithCIColor: [CIColor colorWithRed: .75 green: .25 blue: .5 alpha: .125]];
    EXPECT(color != nil && [color redComponent] == .75 && [color alphaComponent] == .125);
    EXPECT_RAISES(NSInvalidArgumentException, [NSColor colorWithCIColor: nil]);
    NSColor *base = [NSColor colorWithSRGBRed: .5 green: .25 blue: 0 alpha: .8];
    NSColor *exposed = [NSColor colorWithRed: .5 green: .25 blue: 0 alpha: .8 exposure: 1];
    EXPECT([exposed linearExposure] == 2 && [[exposed standardDynamicRangeColor] isEqual: base]);
    EXPECT(fabs([exposed redComponent] - .685836) < 1e-5 && fabs([exposed greenComponent] - .352126) < 1e-5 &&
        [exposed blueComponent] == 0 && fabs([exposed alphaComponent] - .8) < 1e-6);
    EXPECT([[exposed colorSpace] isEqual: [NSColorSpace extendedSRGBColorSpace]]);
    NSColor *dark = [NSColor colorWithRed: .5 green: .25 blue: 0 alpha: .8 linearExposure: .5];
    EXPECT([dark linearExposure] == 1 && [dark redComponent] == .5 && [[dark standardDynamicRangeColor] isEqual: base]);
    NSColor *restored = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSColor class] fromData:
        [NSKeyedArchiver archivedDataWithRootObject: exposed requiringSecureCoding: YES error: NULL] error: NULL];
    EXPECT([restored linearExposure] == 2 && fabs([restored redComponent] - .685836) < 1e-5);
    EXPECT(fabs([[restored standardDynamicRangeColor] redComponent] - .5) < 1e-5);
    EXPECT([base linearExposure] == 1);
    NSColorSpace *extended = [NSColorSpace extendedGenericGamma22GrayColorSpace];
    EXPECT([extended colorSpaceModel] == NSColorSpaceModelGray);
    NSArray *spaces = [NSColorSpace availableColorSpacesWithModel: NSColorSpaceModelRGB];
    EXPECT([spaces count] != 0);
    for (NSColorSpace *space in spaces)
        EXPECT([space colorSpaceModel] == NSColorSpaceModelRGB && ![space isEqual: [NSColorSpace extendedSRGBColorSpace]]);
    EXPECT([[NSColorSpace availableColorSpacesWithModel: NSColorSpaceModelUnknown] count] > [spaces count]);
    EXPECT([[NSColorSpace deviceRGBColorSpace] colorSyncProfile] == NULL);
    NSColorSpace *srgb = [NSColorSpace sRGBColorSpace];
    ColorSyncProfileRef profile = [srgb colorSyncProfile];
    EXPECT(profile != NULL);
    NSColorSpace *matched = [[[NSColorSpace alloc] initWithColorSyncProfile: profile] autorelease];
    EXPECT(matched != nil && [matched colorSpaceModel] == NSColorSpaceModelRGB);

    NSGradient *gradient = [[[NSGradient alloc] initWithStartingColor: [NSColor redColor] endingColor: [NSColor blueColor]] autorelease];
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject: gradient requiringSecureCoding: YES error: NULL];
    NSGradient *decoded = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSGradient class] fromData: archive error: NULL];
    EXPECT([decoded numberOfColorStops] == 2);
    CGFloat last = -1;
    [decoded getColor: NULL location: &last atIndex: 1];
    EXPECT(last == 1);
    for (int i = 0; i < 2; i++) {
        NSColor *before, *after;
        [gradient getColor: &before location: NULL atIndex: i];
        [decoded getColor: &after location: NULL atIndex: i];
        EXPECT(fabs([before redComponent] - [after redComponent]) < 1e-4 && fabs([before blueComponent] - [after blueComponent]) < 1e-4);
    }

    NSColorList *list = [[[NSColorList alloc] initWithName: @"Probe"] autorelease];
    [list setColor: color forKey: @"first"];
    NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent: [[NSProcessInfo processInfo] globallyUniqueString]];
    NSFileManager *manager = [NSFileManager defaultManager];
    EXPECT([manager createDirectoryAtPath: directory withIntermediateDirectories: NO attributes: nil error: NULL]);
    NSURL *url = [NSURL fileURLWithPath: [directory stringByAppendingPathComponent: @"Probe.clr"]];
    EXPECT([list writeToURL: url error: NULL]);
    EXPECT([manager fileExistsAtPath: [url path]]);
    EXPECT([manager removeItemAtPath: directory error: NULL]);
    NSError *error = nil;
    EXPECT(![list writeToURL: [NSURL URLWithString: @"https://example.invalid/colors"] error: &error] &&
        [[error domain] isEqual: NSCocoaErrorDomain] && [error code] == NSFileWriteUnsupportedSchemeError);
    EXPECT(![list writeToURL: url error: &error] && [error code] == NSFileNoSuchFileError);

    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 2 pixelsHigh: 3
        bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
        bytesPerRow: 0 bitsPerPixel: 0] autorelease];
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: bitmap forKey: NSGraphicsContextDestinationAttributeName];
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithAttributes: attributes];
    EXPECT(context != nil && [context attributes] == nil);
    NSMutableData *pdfData = [NSMutableData data];
    attributes = [NSDictionary dictionaryWithObjectsAndKeys: pdfData, NSGraphicsContextDestinationAttributeName,
        NSGraphicsContextPDFFormat, NSGraphicsContextRepresentationFormatAttributeName, nil];
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSGraphicsContext *pdfContext = [NSGraphicsContext graphicsContextWithAttributes: attributes];
    EXPECT([[pdfContext attributes] objectForKey: NSGraphicsContextDestinationAttributeName] == pdfData);
    CGRect page = CGRectMake(5, 6, 120, 80);
    CGContextBeginPage([pdfContext CGContext], &page);
    CGContextEndPage([pdfContext CGContext]);
    [pool drain];
    NSPDFImageRep *written = [NSPDFImageRep imageRepWithData: pdfData];
    EXPECT(NSEqualRects([written bounds], NSMakeRect(0, 0, 120, 80)));
    [written setSize: NSMakeSize(10, 10)];
    EXPECT(NSEqualRects([written bounds], NSMakeRect(0, 0, 120, 80)));
    EXPECT([NSGraphicsContext graphicsContextWithAttributes: [NSDictionary dictionary]] == nil);
    NSMutableArray *focus = [NSMutableArray array];
    [context setFocusStack: focus];
    EXPECT([context focusStack] == focus);
    [NSGraphicsContext setGraphicsState: 0];
    NSString *unknown = nil;
    EXPECT([NSImageRep imageRepClassForType: @"public.png"] == [NSBitmapImageRep class]);
    EXPECT([NSImageRep imageRepClassForType: @"com.adobe.pdf"] == [NSPDFImageRep class]);
    EXPECT([NSImageRep imageRepClassForType: @"png"] == Nil && [NSImageRep imageRepClassForType: unknown] == Nil);
    EXPECT([bitmap layoutDirection] == NSImageLayoutDirectionUnspecified);
    [bitmap setLayoutDirection: NSImageLayoutDirectionRightToLeft];
    EXPECT([bitmap layoutDirection] == NSImageLayoutDirectionRightToLeft);
    NSImageRep *copy = [bitmap copy];
    EXPECT([copy layoutDirection] == NSImageLayoutDirectionRightToLeft);
    [copy release];
    [bitmap setLayoutDirection: 7];
    EXPECT([bitmap layoutDirection] == NSImageLayoutDirectionUnspecified);

    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(2,3)] autorelease];
    [image addRepresentation: bitmap];
    NSLocale *locale = [[[NSLocale alloc] initWithLocaleIdentifier: @"ar"] autorelease];
    NSImage *localized = [image imageWithLocale: locale];
    EXPECT(localized == image && [image locale] == nil);
    NSImage *symbol = [NSImage imageWithSystemSymbolName: @"gearshape" accessibilityDescription: nil];
    EXPECT(symbol != nil && [[[symbol imageWithLocale: locale] locale] isEqual: locale] && [symbol locale] == nil);
    EXPECT([NSImage imageWithSymbolName: @"invalid-symbol-name" bundle: nil variableValue: .5] == nil);
    NSImageSymbolConfiguration *rendering = [NSImageSymbolConfiguration configurationWithColorRenderingMode: NSImageSymbolColorRenderingModeGradient];
    NSImageSymbolConfiguration *variable = [NSImageSymbolConfiguration configurationWithVariableValueMode: NSImageSymbolVariableValueModeDraw];
    NSImageSymbolConfiguration *merged = [rendering configurationByApplyingConfiguration: variable];
    NSData *configurationData = [NSKeyedArchiver archivedDataWithRootObject: merged requiringSecureCoding: YES error: NULL];
    EXPECT(merged != nil && [merged isEqual: [NSKeyedUnarchiver unarchivedObjectOfClass: [NSImageSymbolConfiguration class]
        fromData: configurationData error: NULL]]);
    NSPDFImageRep *pdf = [NSPDFImageRep imageRepWithData: [NSData data]];
    EXPECT(NSEqualRects([pdf bounds], NSZeroRect));
    NSMovie *movie = [[[NSMovie alloc] init] autorelease];
    EXPECT([movie QTMovie] == nil);
    EXPECT([[[NSMovie alloc] initWithMovie: NULL] autorelease] == nil);
    NSKeyedUnarchiver *coder = [[[NSKeyedUnarchiver alloc] initForReadingWithData: archive] autorelease];
    EXPECT([[[NSMovie alloc] initWithCoder: coder] autorelease] == nil);
}

static void testSound(void) {
    // RIFF/WAVE PCM, two mono samples. The test only uses the sound as data.
    const unsigned char wave[] = {
        'R','I','F','F',40,0,0,0,'W','A','V','E','f','m','t',' ',16,0,0,0,
        1,0,1,0,0x40,0x1f,0,0,0x80,0x3e,0,0,2,0,16,0,'d','a','t','a',4,0,0,0,0,0,0,0
    };
    NSSound *sound = [[[NSSound alloc] initWithData: [NSData dataWithBytes: wave length: sizeof wave]] autorelease];
    EXPECT(sound != nil && [sound channelMapping] == nil);
    NSArray *mapping = [NSArray arrayWithObjects: [NSNumber numberWithInt: 0], [NSNumber numberWithInt: -1], nil];
    [sound setChannelMapping: mapping];
    EXPECT([[sound channelMapping] isEqual: mapping]);
    EXPECT_RAISES(NSInvalidArgumentException, [sound setChannelMapping: [NSArray arrayWithObject: @"0"]]);
    EXPECT([[sound channelMapping] isEqual: mapping]);
    [sound setVolume: .25];
    [sound setLoops: YES];
    NSSound *copy = [sound copy];
    EXPECT([[copy channelMapping] isEqual: mapping] && [copy volume] == .25 && ![copy loops] && [copy duration] == [sound duration]);
    [copy release];
    NSSound *restored = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSSound class] fromData:
        [NSKeyedArchiver archivedDataWithRootObject: sound requiringSecureCoding: YES error: NULL] error: NULL];
    EXPECT(restored != nil && [restored volume] == .25 && [restored loops] && [[restored channelMapping] isEqual: mapping]);

    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    EXPECT(![NSSound canInitWithPasteboard: pasteboard]);
    EXPECT([[NSSound soundUnfilteredPasteboardTypes] isEqual: [NSArray arrayWithObject: NSSoundPboardType]]);
    [sound writeToPasteboard: pasteboard];
    EXPECT([NSSound canInitWithPasteboard: pasteboard]);
    NSSound *decoded = [[[NSSound alloc] initWithPasteboard: pasteboard] autorelease];
    EXPECT(decoded != nil && [[decoded channelMapping] isEqual: mapping]);
    [pasteboard releaseGlobally];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    testSpeech();
    testDrawingObjects();
    testSound();
    [pool drain];
    if (failures == 0)
        puts("PASS AppKit image and speech API");
    return failures != 0;
}
