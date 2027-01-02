#import <CoreText/CTFontDescriptor.h>
#import <CoreText/CTFont.h>
#import <CoreText/CTFontManager.h>
#import "KTFontDescriptor.h"
#import "CTFontSPI.h"
#import <Foundation/Foundation.h>
#import <Onyx2D/O2Font_freetype.h>
#import <Onyx2D/O2ScopedPool.h>
#import <objc/runtime.h>
#include <dispatch/dispatch.h>
#include <pthread.h>

const CFStringRef kCTFontURLAttribute = CFSTR("NSCTFontFileURLAttribute");
const CFStringRef kCTFontNameAttribute = CFSTR("NSFontNameAttribute");
const CFStringRef kCTFontDisplayNameAttribute = CFSTR("NSFontVisibleNameAttribute");
const CFStringRef kCTFontFamilyNameAttribute = CFSTR("NSFontFamilyAttribute");
const CFStringRef kCTFontStyleNameAttribute = CFSTR("NSFontFaceAttribute");
const CFStringRef kCTFontTraitsAttribute = CFSTR("NSCTFontTraitsAttribute");
const CFStringRef kCTFontVariationAttribute = CFSTR("NSCTFontVariationAttribute");
const CFStringRef kCTFontVariationAxesAttribute = CFSTR("NSCTFontVariationAxesAttribute");
const CFStringRef kCTFontSizeAttribute = CFSTR("NSFontSizeAttribute");
const CFStringRef kCTFontMatrixAttribute = CFSTR("NSCTFontMatrixAttribute");
const CFStringRef kCTFontCascadeListAttribute = CFSTR("NSCTFontCascadeListAttribute");
const CFStringRef kCTFontCharacterSetAttribute = CFSTR("NSCTFontCharacterSetAttribute");
const CFStringRef kCTFontLanguagesAttribute = CFSTR("NSCTFontLanguagesAttribute");
const CFStringRef kCTFontBaselineAdjustAttribute = CFSTR("NSCTFontBaselineAdjustAttribute");
const CFStringRef kCTFontMacintoshEncodingsAttribute = CFSTR("NSCTFontMacintoshEncodingsAttribute");
const CFStringRef kCTFontFeaturesAttribute = CFSTR("NSCTFontFeaturesAttribute");
const CFStringRef kCTFontFeatureSettingsAttribute = CFSTR("NSCTFontFeatureSettingsAttribute");
const CFStringRef kCTFontFixedAdvanceAttribute = CFSTR("NSCTFontFixedAdvanceAttribute");
const CFStringRef kCTFontOrientationAttribute = CFSTR("NSCTFontOrientationAttribute");
const CFStringRef kCTFontEnabledAttribute = CFSTR("NSCTFontEnabledAttribute");
const CFStringRef kCTFontFormatAttribute = CFSTR("NSCTFontFormatAttribute");
const CFStringRef kCTFontRegistrationScopeAttribute = CFSTR("NSCTFontRegistrationScopeAttribute");
const CFStringRef kCTFontPriorityAttribute = CFSTR("NSCTFontPriorityAttribute");
const CFStringRef kCTFontDownloadableAttribute = CFSTR("NSCTFontDownloadableAttribute");
const CFStringRef kCTFontDownloadedAttribute = CFSTR("NSCTFontDownloadedAttribute");
const CFStringRef kCTFontDescriptorLanguageAttribute = CFSTR("CTFontDescriptorLanguageAttribute");
// Not documented. Value printed on macOS 26.7.3. Without effect: Darling downloads no fonts.
const CFStringRef kCTFontAllowCellularDownloadAttribute = CFSTR("CTFontAllowCellularDownloadAttribute");
__attribute__((visibility("hidden")))
const CFStringRef KTFontSystemUIAttribute = CFSTR("KTFontSystemUIAttribute");
__attribute__((visibility("hidden")))
const CFStringRef KTFontUIFontTypeAttribute = CFSTR("KTFontUIFontTypeAttribute");

@implementation KTFontDescriptor

- initWithAttributes: (NSDictionary *) attributes fontData: (NSData *) data {
    return [self initWithAttributes: attributes fontData: data faceIndex: 0];
}

- initWithAttributes: (NSDictionary *) attributes
            fontData: (NSData *) data
           faceIndex: (int) faceIndex {
    return [self initWithAttributes: attributes fontData: data faceIndex: faceIndex options: 0];
}

- initWithAttributes: (NSDictionary *) attributes
            fontData: (NSData *) data
           faceIndex: (int) faceIndex
             options: (uint32_t) options {
    self = [super init];
    if (self == nil)
        return nil;
    _attributes = attributes ? [attributes copy] : [[NSDictionary alloc] init];
    _fontData = [data retain];
    _faceIndex = faceIndex;
    _options = options;
    return self;
}

- (void) dealloc {
    [_attributes release];
    [_fontData release];
    [super dealloc];
}

- (CFTypeID) _cfTypeID {
    return CTFontDescriptorGetTypeID();
}

- copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (NSDictionary *) attributes {
    return _attributes;
}

- (NSData *) fontData {
    return _fontData;
}

- (int) faceIndex {
    return _faceIndex;
}

- (uint32_t) options {
    return _options;
}

- (BOOL) isEqual: (id) other {
    if (other == self)
        return YES;
    if (![other isKindOfClass: [KTFontDescriptor class]])
        return NO;
    KTFontDescriptor *descriptor = other;
    if (![_attributes isEqual: descriptor->_attributes] ||
        _faceIndex != descriptor->_faceIndex || _options != descriptor->_options)
        return NO;
    if (_fontData == nil || descriptor->_fontData == nil)
        return _fontData == descriptor->_fontData;
    return [_fontData isEqual: descriptor->_fontData];
}

- (NSUInteger) hash {
    return [_attributes hash];
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ %p> %@", [self class], self,
                                       _attributes];
}

@end

static NSString *stringAttribute(NSDictionary *attributes, CFStringRef key);

// NSFontDescriptor and CTFontDescriptorRef are toll-free bridged, so the
// functions may be given an NSFontDescriptor: AppKit gives the CoreText
// descriptor with its attributes (as an NSFont gives its CTFont, see ktFont()).
//
// A descriptor of any other class was made by another CoreText, such as the dyld shared
// cache's NSCTFontDescriptor, whose methods are written on top of the CTFontDescriptor
// functions with self as the descriptor. Sending it this class's messages could recurse
// without end, and there is no message that reads its attributes without calling back
// into these functions. It is read as a descriptor without attributes, its class reported
// once, so the loss is visible.
static KTFontDescriptor *foreignDescriptor(id object) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static NSMutableSet *reported;
    static KTFontDescriptor *empty;

    NSString *name = NSStringFromClass([object class]);
    pthread_mutex_lock(&lock);
    if (reported == nil) {
        reported = [[NSMutableSet alloc] init];
        empty = [[KTFontDescriptor alloc] initWithAttributes: nil fontData: nil];
    }
    BOOL first = ![reported containsObject: name];
    if (first)
        [reported addObject: name];
    pthread_mutex_unlock(&lock);
    if (first)
        NSLog(@"CoreText: a font descriptor of class %@ was not created by this CoreText, so its "
              @"attributes cannot be read; it is treated as having none", name);
    return empty;
}

static KTFontDescriptor *descriptorObject(CTFontDescriptorRef descriptor) {
    id object = (id) descriptor;
    if (object == nil || [object isKindOfClass: [KTFontDescriptor class]])
        return (KTFontDescriptor *) object;
    if ([object respondsToSelector: @selector(_coreTextFontDescriptor)])
        return (KTFontDescriptor *) [object performSelector: @selector(_coreTextFontDescriptor)];
    return foreignDescriptor(object);
}

CTFontDescriptorRef KTFontDescriptorCreateWithFontData(CFDictionaryRef attributes,
                                                       CFDataRef data)
{
    return (CTFontDescriptorRef) [[KTFontDescriptor alloc]
            initWithAttributes: (NSDictionary *) attributes
                      fontData: (NSData *) data];
}

CTFontDescriptorRef KTFontDescriptorCreateWithFontDataAndFaceIndex(CFDictionaryRef attributes,
                                                                   CFDataRef data,
                                                                   int faceIndex)
{
    return (CTFontDescriptorRef) [[KTFontDescriptor alloc]
            initWithAttributes: (NSDictionary *) attributes
                      fontData: (NSData *) data
                     faceIndex: faceIndex];
}

int KTFontDescriptorGetFaceIndex(CTFontDescriptorRef descriptor) {
    if (descriptor == NULL)
        return 0;
    return [descriptorObject(descriptor) faceIndex];
}

CFDataRef KTFontDescriptorGetFontData(CTFontDescriptorRef descriptor) {
    if (descriptor == NULL)
        return NULL;
    return (CFDataRef) [descriptorObject(descriptor) fontData];
}

CFTypeID CTFontDescriptorGetTypeID(void) {
    return (CFTypeID) [KTFontDescriptor self];
}

CTFontDescriptorRef CTFontDescriptorCreateWithAttributes(CFDictionaryRef attributes) {
    if (attributes == NULL)
        return NULL;
    return KTFontDescriptorCreateWithFontData(attributes, NULL);
}

CTFontDescriptorRef CTFontDescriptorCreateWithNameAndSize(CFStringRef name, CGFloat size) {
    O2_SCOPED_POOL;
    if (name == NULL)
        return NULL;
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    [attributes setObject: (NSString *) name forKey: (NSString *) kCTFontNameAttribute];
    if (size != 0)
        [attributes setObject: [NSNumber numberWithDouble: size]
                       forKey: (NSString *) kCTFontSizeAttribute];
    return CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attributes);
}

static char matchedFaceKey;

__attribute__((visibility("hidden")))
BOOL KTFontDescriptorIsMatchedFace(CTFontDescriptorRef descriptor) {
    if (descriptor == NULL)
        return NO;
    KTFontDescriptor *object = descriptorObject(descriptor);
    return object != nil && objc_getAssociatedObject(object, &matchedFaceKey) != nil;
}

static BOOL overridesFaceSelection(NSDictionary *attributes) {
    if (attributes == nil)
        return NO;
    return [attributes objectForKey: (NSString *) kCTFontTraitsAttribute] != nil ||
           [attributes objectForKey: (NSString *) kCTFontCSSWeightAttribute] != nil ||
           [attributes objectForKey: (NSString *) kCTFontCSSWidthAttribute] != nil ||
           [attributes objectForKey: (NSString *) kCTFontStyleNameAttribute] != nil ||
           [attributes objectForKey: (NSString *) kCTFontFamilyNameAttribute] != nil ||
           [attributes objectForKey: (NSString *) kCTFontNameAttribute] != nil ||
           [attributes objectForKey: (NSString *) kCTFontPostScriptNameAttribute] != nil;
}

CTFontDescriptorRef CTFontDescriptorCreateCopyWithAttributes(CTFontDescriptorRef original,
                                                            CFDictionaryRef attributes)
{
    if (original == NULL)
        return NULL;
    KTFontDescriptor *descriptor = descriptorObject(original);
    NSMutableDictionary *merged = [[descriptor attributes] mutableCopy];
    if (attributes != NULL)
        [merged addEntriesFromDictionary: (NSDictionary *) attributes];
    CTFontDescriptorRef result = (CTFontDescriptorRef) [[KTFontDescriptor alloc]
            initWithAttributes: merged
                      fontData: [descriptor fontData]
                     faceIndex: [descriptor faceIndex]
                       options: [descriptor options]];
    [merged release];
    if (result != NULL && objc_getAssociatedObject(descriptor, &matchedFaceKey) != nil &&
        !overridesFaceSelection((NSDictionary *) attributes)) {
        objc_setAssociatedObject((id) result, &matchedFaceKey, (id) kCFBooleanTrue,
                                 OBJC_ASSOCIATION_ASSIGN);
    }
    return result;
}

CFDictionaryRef CTFontDescriptorCopyAttributes(CTFontDescriptorRef descriptor) {
    if (descriptor == NULL)
        return NULL;
    return (CFDictionaryRef) [[descriptorObject(descriptor) attributes] copy];
}

// A descriptor is often made with the PostScript name alone, or from a font
// object, and its other naming attributes are those of the installed face of
// that name. The attribute is read from that face when the descriptor does not
// carry it. A descriptor that holds font data is not looked up: the face it
// describes is not necessarily an installed one.
static id installedFaceAttribute(KTFontDescriptor *descriptor, CFStringRef attribute)
{
    const char *faceKey = NULL;
    if (CFEqual(attribute, kCTFontFamilyNameAttribute))
        faceKey = "family";
    else if (CFEqual(attribute, kCTFontDisplayNameAttribute))
        faceKey = "fullName";
    else if (CFEqual(attribute, kCTFontStyleNameAttribute))
        faceKey = "style";
    else if (CFEqual(attribute, kCTFontURLAttribute))
        faceKey = "path";
    else if (CFEqual(attribute, kCTFontTraitsAttribute))
        faceKey = "weight";
    if (faceKey == NULL || [descriptor fontData] != nil)
        return nil;

    NSString *name = stringAttribute([descriptor attributes], kCTFontNameAttribute);
    if (name == nil)
        name = stringAttribute([descriptor attributes], kCTFontPostScriptNameAttribute);
    if (name == nil)
        return nil;
    // A system font is described by the face that draws it.
    NSArray *faces = O2FontCopyInstalledFaces(nil, O2FontFaceNameForSystemName(name), nil, nil);
    id value = nil;
    if ([faces count] > 0)
        value = [[faces objectAtIndex: 0] objectForKey: [NSString stringWithUTF8String: faceKey]];
    if (value != nil && strcmp(faceKey, "path") == 0)
        value = [NSURL fileURLWithPath: value isDirectory: NO];
    if (value != nil && strcmp(faceKey, "weight") == 0) {
        NSDictionary *face = [faces objectAtIndex: 0];
        value = [NSDictionary dictionaryWithObjectsAndKeys:
                [face objectForKey: @"symbolicTraits"], (NSString *) kCTFontSymbolicTrait,
                value, (NSString *) kCTFontWeightTrait,
                [face objectForKey: @"width"], (NSString *) kCTFontWidthTrait,
                [face objectForKey: @"slant"], (NSString *) kCTFontSlantTrait, nil];
    }
    [[value retain] autorelease];
    [faces release];
    return value;
}

// Attributes that name the same property as another attribute: kCTFontNameAttribute is
// documented as the PostScript name, which is what kCTFontPostScriptNameAttribute names too, and
// the reference URL of a face is taken to be the URL of its font file (inferred: no public
// source describes kCTFontReferenceURLAttribute). A descriptor may carry either key.
static CFStringRef aliasOfAttribute(CFStringRef attribute)
{
    if (CFEqual(attribute, kCTFontNameAttribute))
        return kCTFontPostScriptNameAttribute;
    if (CFEqual(attribute, kCTFontPostScriptNameAttribute))
        return kCTFontNameAttribute;
    if (CFEqual(attribute, kCTFontReferenceURLAttribute))
        return kCTFontURLAttribute;
    return NULL;
}

// The value of an attribute in an attribute dictionary, or of its alias.
static id attributeOrAlias(NSDictionary *attributes, CFStringRef attribute)
{
    id value = [attributes objectForKey: (NSString *) attribute];
    CFStringRef alias = aliasOfAttribute(attribute);
    if (value == nil && alias != NULL)
        value = [attributes objectForKey: (NSString *) alias];
    return value;
}

static NSString *familyOfFont(KTFontDescriptor *descriptor);

// The value of kCTFontPriorityAttribute: where the font that the descriptor stands for comes from; nil if there is none.
// Evidence: black-box observation on macOS 26.7.3 (tier 2). A descriptor made from font data or read from a file has the
// process priority, registered or not; a font registered for the process has it too, one registered for the user or the
// session the dynamic one; the fonts that come with the system have the system priority; a name that no font has gives
// NULL. The number is a kCFNumberSInt64Type, and CTFontDescriptorCopyAttributes leaves the attribute out.
// macOS also gives fonts in /Library/Fonts and ~/Library/Fonts the computer and user priorities; no font of these
// directories is installed here. All fonts of the host count as fonts of the system.
// Not probed: the fonts that an application's Info.plist names, a descriptor kept after its file was unregistered or
// disabled, and one that has only the URL of an unregistered file. All give the system priority here.
// Difference: a descriptor that only names a font registered for the user or the session has the dynamic priority here;
// macOS gave the process one, in the process that registered the font.
// Test: tests/coretext-font-priority.m
static NSNumber *priorityOfFont(KTFontDescriptor *descriptor)
{
    if ([descriptor fontData] != nil)
        return [NSNumber numberWithLongLong: kCTFontPriorityProcess];
    id url = [[descriptor attributes] objectForKey: (NSString *) kCTFontURLAttribute];
    if (url == nil) {
        NSArray *matches = [(NSArray *) CTFontDescriptorCreateMatchingFontDescriptors((CTFontDescriptorRef) descriptor, NULL) autorelease];
        if ([matches count] > 0)
            url = [[descriptorObject((CTFontDescriptorRef) [matches objectAtIndex: 0]) attributes]
                    objectForKey: (NSString *) kCTFontURLAttribute];
        // the system font, or the name of a font that every macOS has and another one stands in for
        else if (!CTFontDescriptorIsSystemUIFont((CTFontDescriptorRef) descriptor) && familyOfFont(descriptor) == nil)
            return nil;
    }
    int scope = [url isKindOfClass: [NSURL class]] ? O2FontRegistrationScopeOfFontFile([url path]) : 0;
    if (scope == kCTFontManagerScopeProcess)
        return [NSNumber numberWithLongLong: kCTFontPriorityProcess];
    return [NSNumber numberWithLongLong: scope == kCTFontManagerScopeNone ? kCTFontPrioritySystem : kCTFontPriorityDynamic];
}

CFTypeRef CTFontDescriptorCopyAttribute(CTFontDescriptorRef descriptor, CFStringRef attribute)
{
    if (descriptor == NULL || attribute == NULL)
        return NULL;
    KTFontDescriptor *object = descriptorObject(descriptor);
    id value = attributeOrAlias([object attributes], attribute);
    if (value == nil)
        value = installedFaceAttribute(object, attribute);
    CFStringRef alias = aliasOfAttribute(attribute);
    if (value == nil && alias != NULL)
        value = installedFaceAttribute(object, alias);
    // Darling's fonts are files it has: none can be or was downloaded on demand.
    // QUIRK: the value is the CFNumber 0 (kCFNumberSInt32Type), not
    // kCFBooleanFalse as the attributes' documentation suggests, so a comparison
    // with kCFBooleanFalse is false. Evidence: black-box observation on macOS
    // 26.7.3 (tier 2) of both attributes of an installed font.
    // Test: tests/coretext-manager-register-font-urls.m (the quirk checks).
    if (value == nil && (CFEqual(attribute, kCTFontDownloadableAttribute) || CFEqual(attribute, kCTFontDownloadedAttribute)))
        value = [NSNumber numberWithInt: 0];
    if (value == nil && CFEqual(attribute, kCTFontPriorityAttribute))
        value = priorityOfFont(object);
    return (CFTypeRef) [value retain];
}

bool CTFontDescriptorIsSystemUIFont(CTFontDescriptorRef descriptor)
{
    if (descriptor == NULL)
        return false;
    // The option is taken to mark the descriptor as one of a system UI font,
    // as its name says (inferred). CTFontDescriptorGetOptions() reports it for
    // the descriptors of system UI fonts, so the two round-trip.
    if ([descriptorObject(descriptor) options] & kCTFontDescriptorOptionSystemUIFont)
        return true;
    id value = [[descriptorObject(descriptor) attributes] objectForKey: (NSString *) KTFontSystemUIAttribute];
    return [value isKindOfClass: [NSNumber class]] && [value boolValue];
}

// The family name of the font that the descriptor stands for, whatever family name it asks for; nil if there is none.
static NSString *familyOfFont(KTFontDescriptor *descriptor)
{
    if ([descriptor fontData] != nil) {
        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) [descriptor fontData]);
        O2FontRef font = provider == NULL ? NULL
            : O2FontCreateWithDataProviderAndFaceIndex((O2DataProviderRef) provider, [descriptor faceIndex]);
        CGDataProviderRelease(provider);
        NSString *family = font == NULL ? nil : (NSString *) O2FontCopyFamilyName(font);
        CGFontRelease((CGFontRef) font);
        return [family autorelease];
    }
    NSString *name = stringAttribute([descriptor attributes], kCTFontNameAttribute);
    NSString *family = stringAttribute([descriptor attributes], kCTFontFamilyNameAttribute);
    if (name == nil)
        name = stringAttribute([descriptor attributes], kCTFontPostScriptNameAttribute);
    // a matched face still has the family of its font; no need to list the fonts again
    if (KTFontDescriptorIsMatchedFace((CTFontDescriptorRef) descriptor))
        return family;
    // macOS does not find a font by a PostScript name alone that starts with a period.
    NSArray *faces = family == nil && (name == nil || [name hasPrefix: @"."])
            ? nil : [O2FontCopyInstalledFaces(family, name, nil, nil) autorelease];
    if ([faces count] > 0)
        return [[faces objectAtIndex: 0] objectForKey: @"family"];
    // a family that every macOS has, such as .AppleSystemUIFont, keeps its own name when another one stands in for it
    NSString *only = name == nil ? family : family == nil ? name : nil;
    return [O2FontCopyInstalledFamilyForStandardFamily(only) autorelease] == nil ? nil : only;
}

// Not documented (SPI). Evidence: black-box observation (tier 2). macOS 15.8.3: of 1854 descriptors read from font files,
// exactly the 1157 whose family name starts with a period are hidden, three of them with a PostScript name that does
// not. The name of a font of the system with the family of another one gives no font, and
// kCTFontPostScriptNameAttribute names the font as kCTFontNameAttribute does. macOS 26.7.3: the font decides, also for a
// copy with another family name and for a descriptor that only names the font or its family; one that gives no font is
// visible.
// GUESS: a hidden font whose name starts with a period is found by that name together with its family.
// Differences: the descriptor that CTFontCopyFontDescriptor gives for a font made from data is hidden on macOS; here it
// has lost the data and is visible. A registered copy of a font, renamed to a hidden family, is hidden on macOS when it
// is asked for by its name and the family it had before (other families were not tried); here it is visible. If a
// hidden and a visible font have the same PostScript name, macOS 26.7.3 took the hidden, registered one; here it is the
// first that fontconfig lists. Test: tests/coretext-font-descriptor-visible.m
bool CTFontDescriptorIsVisible(CTFontDescriptorRef descriptor)
{
    if (descriptor == NULL || CTFontDescriptorIsSystemUIFont(descriptor))
        return false;
    return ![familyOfFont(descriptorObject(descriptor)) hasPrefix: @"."];
}

// GUESS (rung 6): no public header or documentation gives the signature of CTFontDescriptorCopyNameForSystemFontOfWeight, and
// none is installed. The name says: copy the name of the system font for a weight. Cocotron has one system font whatever the
// weight (CTFontCreateUIFontForLanguage and +[NSFont systemFontOfSize:] name it "San Francisco"; bold is a trait applied
// afterwards), so that name is the answer for every weight, as a new CFString. Nothing is read from the argument and nothing
// is written through it, so a wrong argument or result type cannot corrupt memory. Tried first: NULL, which makes the cache's
// +[NSFont systemFontOfSize:weight:] stop with a silent SIGTRAP instead of the named abort.
CFStringRef CTFontDescriptorCopyNameForSystemFontOfWeight(CGFloat weight)
{
    return CFStringCreateCopy(kCFAllocatorDefault, CFSTR("San Francisco"));
}

CFTypeRef CTFontDescriptorCopyLocalizedAttribute(CTFontDescriptorRef descriptor,
                                                CFStringRef attribute,
                                                CFStringRef *language)
{
    // Only the canonical names are known, and their language is not.
    if (language != NULL)
        *language = NULL;
    return CTFontDescriptorCopyAttribute(descriptor, attribute);
}

static NSString *stringAttribute(NSDictionary *attributes, CFStringRef key) {
    id value = [attributes objectForKey: (NSString *) key];
    return [value isKindOfClass: [NSString class]] ? value : nil;
}

// The installed faces of a query's name attributes. A kCTFontLanguagesAttribute array in the query keeps
// only the faces that support all its languages (as fontconfig's language sets say). GUESS: all, not
// any, of the languages; the attribute is not reported on the matches.
static NSArray *copyInstalledFacesForQuery(NSDictionary *query, NSString *family, NSString *postScriptName) {
    NSString *style = stringAttribute(query, kCTFontStyleNameAttribute);
    NSString *displayName = stringAttribute(query, kCTFontDisplayNameAttribute);
    id languages = [query objectForKey: (NSString *) kCTFontLanguagesAttribute];
    if ([languages isKindOfClass: [NSArray class]])
        return O2FontCopyInstalledFacesSupportingLanguages(languages, family, postScriptName, style, displayName);
    return O2FontCopyInstalledFaces(family, postScriptName, style, displayName);
}

CFArrayRef CTFontDescriptorCreateMatchingFontDescriptors(CTFontDescriptorRef descriptor,
                                                        CFSetRef mandatoryAttributes)
{
    O2_SCOPED_POOL;
    if (descriptor == NULL)
        return NULL;
    NSDictionary *query = [descriptorObject(descriptor) attributes];

    // Match installed faces on the name attributes of the query. Faces are
    // listed, not substituted: a family that is not installed matches
    // nothing, except for the families every macOS provides (Times,
    // Helvetica, ...). Those are answered by the installed family that stands
    // in for them, which is also the family its faces and fonts report.
    NSString *family = stringAttribute(query, kCTFontFamilyNameAttribute);
    NSString *postScriptName = stringAttribute(query, kCTFontNameAttribute);
    if (postScriptName == nil)
        postScriptName = stringAttribute(query, kCTFontPostScriptNameAttribute);
    NSArray *faces = copyInstalledFacesForQuery(query, family, postScriptName);
    BOOL familyStandsIn = NO;
    if (family != nil && [faces count] == 0) {
        NSString *installedFamily = O2FontCopyInstalledFamilyForStandardFamily(family);
        if (installedFamily != nil) {
            [faces release];
            faces = copyInstalledFacesForQuery(query, installedFamily, postScriptName);
            [installedFamily release];
            familyStandsIn = YES;
        }
    }

    NSMutableArray *matches = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *face in faces) {
        NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
        NSString *value;
        if ((value = [face objectForKey: @"family"]) != nil)
            [attributes setObject: value forKey: (NSString *) kCTFontFamilyNameAttribute];
        if ((value = [face objectForKey: @"postScriptName"]) != nil)
            [attributes setObject: value forKey: (NSString *) kCTFontNameAttribute];
        if ((value = [face objectForKey: @"style"]) != nil)
            [attributes setObject: value forKey: (NSString *) kCTFontStyleNameAttribute];
        if ((value = [face objectForKey: @"fullName"]) != nil)
            [attributes setObject: value forKey: (NSString *) kCTFontDisplayNameAttribute];
        NSNumber *symbolic = [face objectForKey: @"symbolicTraits"];
        NSNumber *weight = [face objectForKey: @"weight"];
        if (symbolic != nil && weight != nil) {
            // All four traits are reported, as CTFontCopyTraits does: callers read the width and
            // slant values without a check for their presence.
            NSMutableDictionary *traits = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                    symbolic, (NSString *) kCTFontSymbolicTrait,
                    weight, (NSString *) kCTFontWeightTrait, nil];
            NSNumber *width = [face objectForKey: @"width"];
            NSNumber *slant = [face objectForKey: @"slant"];
            if (width != nil)
                [traits setObject: width forKey: (NSString *) kCTFontWidthTrait];
            if (slant != nil)
                [traits setObject: slant forKey: (NSString *) kCTFontSlantTrait];
            [attributes setObject: traits forKey: (NSString *) kCTFontTraitsAttribute];
            [attributes setObject: [NSNumber numberWithDouble: KTFontCSSWeightForWeightTrait([weight doubleValue],
                                                                                  [[face objectForKey: @"family"]
                                                                                          isEqual: @".AppleSystemUIFont"])]
                           forKey: (NSString *) kCTFontCSSWeightAttribute];
            if (width != nil)
                [attributes setObject: [NSNumber numberWithDouble: KTFontCSSWidthForWidthTrait([width doubleValue])]
                               forKey: (NSString *) kCTFontCSSWidthAttribute];
        }
        if ((value = [face objectForKey: @"path"]) != nil)
            [attributes setObject: [NSURL fileURLWithPath: value isDirectory: NO]
                           forKey: (NSString *) kCTFontURLAttribute];

        // The point size is part of the request, not of the face.
        id size = [query objectForKey: (NSString *) kCTFontSizeAttribute];
        if (size != nil)
            [attributes setObject: size forKey: (NSString *) kCTFontSizeAttribute];

        BOOL accepted = YES;
        for (id key in (NSSet *) mandatoryAttributes) {
            if (CFEqual((CFStringRef) key, kCTFontLanguagesAttribute))
                continue; // already applied to the faces, and not reported on them
            if (familyStandsIn && CFEqual((CFStringRef) key, kCTFontFamilyNameAttribute))
                continue; // these are the faces of the family that was asked for, as far as this system has it
            id expected = attributeOrAlias(query, (CFStringRef) key);
            if (expected == nil || ![expected isEqual: attributeOrAlias(attributes, (CFStringRef) key)]) {
                accepted = NO;
                break;
            }
        }
        if (!accepted)
            continue;

        // Faces that differ only in properties not reported here produce
        // equal descriptors; keep one of them.
        if ([seen containsObject: attributes])
            continue;
        [seen addObject: attributes];

        CTFontDescriptorRef match =
                CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attributes);
        if (match != NULL) {
            objc_setAssociatedObject((id) match, &matchedFaceKey, (id) kCFBooleanTrue,
                                     OBJC_ASSOCIATION_ASSIGN);
            [matches addObject: (id) match];
            CFRelease(match);
        }
    }
    [faces release];

    // No match is reported as NULL, as CTFontCollection does.
    if ([matches count] == 0)
        return NULL;
    return (CFArrayRef) [matches copy];
}

// Not in the SDK headers, but exported by CoreText on macOS. Reading it on macOS 10.14.4 and 26.7.3: the third argument is a
// dictionary of options; with a NULL, an empty or a kCTFontCollection... options dictionary (and with an unknown key) the
// result has the same descriptors as the plain match, and a NULL result for no match or a NULL descriptor. The faces come in
// the plain match order on 10.14.4 (26.7.3 returns the same faces in a different, unspecified order when a dictionary is
// passed). This CoreText has one installed set of faces, so the options have nothing to narrow.
// Test: tests/coretext-font-descriptor-matching-with-options.c
CFArrayRef CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(CTFontDescriptorRef descriptor,
                                                                   CFSetRef mandatoryAttributes,
                                                                   CFDictionaryRef options)
{
    return CTFontDescriptorCreateMatchingFontDescriptors(descriptor, mandatoryAttributes);
}

static double numberInTraits(NSDictionary *traits, CFStringRef trait, double otherwise) {
    id value = [traits objectForKey: (NSString *) trait];
    return [value isKindOfClass: [NSNumber class]] ? [value doubleValue] : otherwise;
}

static NSDictionary *traitsInAttributes(NSDictionary *attributes) {
    id traits = [attributes objectForKey: (NSString *) kCTFontTraitsAttribute];
    return [traits isKindOfClass: [NSDictionary class]] ? traits : nil;
}

// The documentation promises the preferred match for the attributes and does not say how it is chosen.
// QUIRK: among the faces of a family it is the one with the smallest sum of the differences in weight and in width,
// upright or slanted as asked for. What is not asked for is the regular value, unless the symbolic traits ask for bold or
// italic; the numbers count more than those. Of two faces as far away the lighter one is taken.
// Evidence: black-box observation on macOS 27.3, tier 2 (weights from -1 to 1, widths and slants for the families
// Helvetica Neue and Times).
// GUESS: an upright face is never taken for a slanted one, or the other way around, for a closer weight or width.
// Test: tests/coretext-font-descriptor-closest-face.c
static double distanceOfFace(CTFontDescriptorRef face, double weight, double width, BOOL slanted) {
    NSDictionary *traits = traitsInAttributes([descriptorObject(face) attributes]);
    double distance = fabs(numberInTraits(traits, kCTFontWeightTrait, 0) - weight) +
                      fabs(numberInTraits(traits, kCTFontWidthTrait, 0) - width);
    if ((fabs(numberInTraits(traits, kCTFontSlantTrait, 0)) > 0.01) != slanted)
        distance += 10; // more than weight and width can add up to
    return distance;
}

CTFontDescriptorRef CTFontDescriptorCreateMatchingFontDescriptor(CTFontDescriptorRef descriptor,
                                                                CFSetRef mandatoryAttributes)
{
    CFArrayRef matches =
            CTFontDescriptorCreateMatchingFontDescriptors(descriptor, mandatoryAttributes);
    if (matches == NULL)
        return NULL;

    CTFontDescriptorRef result = (CTFontDescriptorRef) CFArrayGetValueAtIndex(matches, 0);
    NSDictionary *query = [descriptorObject(descriptor) attributes];
    if (stringAttribute(query, kCTFontFamilyNameAttribute) != nil) {
        NSDictionary *wanted = traitsInAttributes(query);
        const uint32_t symbolic = (uint32_t) numberInTraits(wanted, kCTFontSymbolicTrait, 0);
        const double weight = numberInTraits(wanted, kCTFontWeightTrait, symbolic & kCTFontTraitBold ? 0.4 : 0);
        const double width = numberInTraits(wanted, kCTFontWidthTrait, 0);
        const BOOL slanted = fabs(numberInTraits(wanted, kCTFontSlantTrait, symbolic & kCTFontTraitItalic ? 1 : 0)) > 0.01;
        double best = INFINITY, bestWeight = INFINITY;
        for (id match in (NSArray *) matches) {
            const double distance = distanceOfFace((CTFontDescriptorRef) match, weight, width, slanted);
            const double faceWeight =
                    numberInTraits(traitsInAttributes([descriptorObject((CTFontDescriptorRef) match) attributes]),
                                   kCTFontWeightTrait, 0);
            // The values have rounding errors.
            if (distance < best - 1e-4 || (distance < best + 1e-4 && faceWeight < bestWeight - 1e-4)) {
                best = distance;
                bestWeight = faceWeight;
                result = (CTFontDescriptorRef) match;
            }
        }
    }
    CFRetain(result);
    CFRelease(matches);
    return result;
}

#ifdef __BLOCKS__
// The handler's calls as observed on macOS 26.7.3, with descriptors of installed fonts and of names no font has:
// DidBegin, one DidMatch for each descriptor that matches, DidFinish with all matches. A descriptor without a match
// has no call of its own and no error; its presence adds a total asset size of 0 to the calls after DidBegin.
static void reportMatches(NSArray *descriptors, NSSet *mandatoryAttributes, CTFontDescriptorProgressHandler handler)
{
    NSMutableArray *matches = [NSMutableArray array];
    BOOL unmatched = NO;
    for (id descriptor in descriptors) {
        NSArray *found = (NSArray *) CTFontDescriptorCreateMatchingFontDescriptors(
                (CTFontDescriptorRef) descriptor, (CFSetRef) mandatoryAttributes);
        unmatched |= found == nil;
        [matches addObject: found != nil ? (id) found : [NSArray array]];
        [found release];
    }

    NSMutableArray *result = [NSMutableArray array];
    BOOL goOn = handler(kCTFontDescriptorMatchingDidBegin, (CFDictionaryRef) [NSDictionary dictionary]);
    // A handler that refuses DidBegin gets a DidFinish that says nothing.
    BOOL begun = goOn;
    for (NSUInteger i = 0; goOn && i < [descriptors count]; i++) {
        NSArray *found = [matches objectAtIndex: i];
        if ([found count] == 0)
            continue;
        [result addObjectsFromArray: found];
        NSMutableDictionary *progress = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                [descriptors objectAtIndex: i], (NSString *) kCTFontDescriptorMatchingSourceDescriptor,
                found, (NSString *) kCTFontDescriptorMatchingResult, nil];
        if (unmatched)
            [progress setObject: [NSNumber numberWithInt: 0]
                         forKey: (NSString *) kCTFontDescriptorMatchingTotalAssetSize];
        goOn = handler(kCTFontDescriptorMatchingDidMatch, (CFDictionaryRef) progress);
    }

    NSMutableDictionary *progress = [NSMutableDictionary dictionary];
    if (begun) {
        [progress setObject: result forKey: (NSString *) kCTFontDescriptorMatchingResult];
        if (unmatched)
            [progress setObject: [NSNumber numberWithInt: 0]
                         forKey: (NSString *) kCTFontDescriptorMatchingTotalAssetSize];
    }
    handler(kCTFontDescriptorMatchingDidFinish, (CFDictionaryRef) progress);
}

bool CTFontDescriptorMatchFontDescriptorsWithProgressHandler(CFArrayRef descriptors, CFSetRef mandatoryAttributes,
                                                             CTFontDescriptorProgressHandler progressBlock)
{
    if (descriptors == NULL)
        return false;
    // macOS crashes after returning when there is no handler; here there is nothing to do.
    if (progressBlock == NULL)
        return true;
    NSArray *asked = [(NSArray *) descriptors copy];
    NSSet *mandatory = [(NSSet *) mandatoryAttributes copy];
    // A private serial queue for each call, as Apple's documentation describes. The block retains what it captures, and
    // the queue lives until the block has run.
    dispatch_queue_t queue = dispatch_queue_create("org.darlinghq.CoreText.font-matching", DISPATCH_QUEUE_SERIAL);
    dispatch_async(queue, ^{
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        reportMatches(asked, mandatory, progressBlock);
        [pool drain];
    });
    dispatch_release(queue);
    [asked release];
    [mandatory release];
    return true;
}
#endif

CTFontSymbolicTraits CTFontDescriptorGetSymbolicTraits(CTFontDescriptorRef descriptor)
{
    if (descriptor == NULL)
        return 0;
    id traits = [[descriptorObject(descriptor) attributes]
            objectForKey: (NSString *) kCTFontTraitsAttribute];
    if (![traits isKindOfClass: [NSDictionary class]])
        return 0;
    NSNumber *symbolic = [traits objectForKey: (NSString *) kCTFontSymbolicTrait];
    return [symbolic isKindOfClass: [NSNumber class]]
            ? (CTFontSymbolicTraits) [symbolic unsignedIntValue]
            : 0;
}

CTFontDescriptorRef CTFontDescriptorCreateCopyWithSymbolicTraits(CTFontDescriptorRef descriptor,
                                                                 CTFontSymbolicTraits symTraitValue,
                                                                 CTFontSymbolicTraits symTraitMask)
{
    if (descriptor == NULL)
        return NULL;
    NSDictionary *attrs = [descriptorObject(descriptor) attributes];
    id oldTraits = [attrs objectForKey: (NSString *) kCTFontTraitsAttribute];
    if (![oldTraits isKindOfClass: [NSDictionary class]])
        oldTraits = nil;
    NSMutableDictionary *traits = oldTraits != nil ? [oldTraits mutableCopy]
                                                   : [[NSMutableDictionary alloc] init];
    CTFontSymbolicTraits oldValue = CTFontDescriptorGetSymbolicTraits(descriptor);
    CTFontSymbolicTraits newValue = (oldValue & ~symTraitMask) | (symTraitValue & symTraitMask);
    [traits setObject: [NSNumber numberWithUnsignedInt: newValue]
               forKey: (NSString *) kCTFontSymbolicTrait];
    NSMutableDictionary *changes = [NSMutableDictionary dictionary];
    if (symTraitMask & kCTFontTraitBold) {
        NSNumber *weightNum = [oldTraits objectForKey: (NSString *) kCTFontWeightTrait];
        NSNumber *cssWeightNum = [attrs objectForKey: (NSString *) kCTFontCSSWeightAttribute];
        BOOL hasWeight = [weightNum isKindOfClass: [NSNumber class]];
        BOOL hasCSSWeight = [cssWeightNum isKindOfClass: [NSNumber class]];
        double existingWeight = hasWeight ? [weightNum doubleValue] : 0.0;
        BOOL wasBold = (oldValue & kCTFontTraitBold) != 0 ||
                       (hasWeight && existingWeight >= kCTFontWeightSemibold) ||
                       (!hasWeight && hasCSSWeight && [cssWeightNum doubleValue] >= 600.0);
        BOOL wantBold = (newValue & kCTFontTraitBold) != 0;
        if (wantBold && (!hasWeight || existingWeight < kCTFontWeightSemibold)) {
            [traits setObject: [NSNumber numberWithDouble: kCTFontWeightBold]
                       forKey: (NSString *) kCTFontWeightTrait];
            if (hasCSSWeight)
                [changes setObject: [NSNumber numberWithDouble: KTFontCSSWeightForWeightTrait(kCTFontWeightBold, NO)]
                            forKey: (NSString *) kCTFontCSSWeightAttribute];
        } else if (!wantBold && wasBold) {
            [traits setObject: [NSNumber numberWithDouble: kCTFontWeightRegular]
                       forKey: (NSString *) kCTFontWeightTrait];
            if (hasCSSWeight)
                [changes setObject: [NSNumber numberWithDouble: KTFontCSSWeightForWeightTrait(kCTFontWeightRegular, NO)]
                            forKey: (NSString *) kCTFontCSSWeightAttribute];
        }
    }
    [changes setObject: traits forKey: (NSString *) kCTFontTraitsAttribute];
    CTFontDescriptorRef result =
            CTFontDescriptorCreateCopyWithAttributes(descriptor, (CFDictionaryRef) changes);
    [traits release];
    return result;
}

CTFontDescriptorRef CTFontDescriptorCreateCopyWithFeature(CTFontDescriptorRef descriptor,
                                                          CFNumberRef featureTypeIdentifier,
                                                          CFNumberRef featureSelectorIdentifier)
{
    if (descriptor == NULL || featureTypeIdentifier == NULL || featureSelectorIdentifier == NULL)
        return NULL;
    NSArray *oldSettings = [[descriptorObject(descriptor) attributes]
            objectForKey: (NSString *) kCTFontFeatureSettingsAttribute];
    // A feature type has one selector: a new setting replaces the old one.
    NSMutableArray *settings = [[NSMutableArray alloc] init];
    for (NSDictionary *setting in oldSettings) {
        id type = [setting objectForKey: (NSString *) kCTFontFeatureTypeIdentifierKey];
        if (![type isEqual: (id) featureTypeIdentifier])
            [settings addObject: setting];
    }
    NSDictionary *newSetting = [NSDictionary dictionaryWithObjectsAndKeys:
            (id) featureTypeIdentifier, (NSString *) kCTFontFeatureTypeIdentifierKey,
            (id) featureSelectorIdentifier, (NSString *) kCTFontFeatureSelectorIdentifierKey,
            nil];
    [settings addObject: newSetting];

    NSDictionary *changes = [NSDictionary dictionaryWithObject: settings
                                                        forKey: (NSString *) kCTFontFeatureSettingsAttribute];
    CTFontDescriptorRef result =
            CTFontDescriptorCreateCopyWithAttributes(descriptor, (CFDictionaryRef) changes);
    [settings release];
    return result;
}

CTFontDescriptorRef CTFontDescriptorCreateCopyWithVariation(CTFontDescriptorRef original,
                                                            CFNumberRef variationIdentifier,
                                                            CGFloat variationValue)
{
    if (original == NULL || variationIdentifier == NULL)
        return NULL;
    NSDictionary *oldVariations = [[descriptorObject(original) attributes]
            objectForKey: (NSString *) kCTFontVariationAttribute];
    NSMutableDictionary *variations = oldVariations != nil ? [oldVariations mutableCopy]
                                                           : [[NSMutableDictionary alloc] init];
    [variations setObject: [NSNumber numberWithDouble: variationValue]
                   forKey: (id) variationIdentifier];

    NSDictionary *changes = [NSDictionary dictionaryWithObject: variations
                                                        forKey: (NSString *) kCTFontVariationAttribute];
    CTFontDescriptorRef result =
            CTFontDescriptorCreateCopyWithAttributes(original, (CFDictionaryRef) changes);
    [variations release];
    return result;
}

CTFontDescriptorRef CTFontDescriptorCreateWithAttributesAndOptions(CFDictionaryRef attributes,
                                                                   CTFontDescriptorOptions options)
{
    if (attributes == NULL)
        return NULL;
    return (CTFontDescriptorRef) [[KTFontDescriptor alloc] initWithAttributes: (NSDictionary *) attributes
                                                                     fontData: nil
                                                                    faceIndex: 0
                                                                      options: options];
}

CTFontDescriptorOptions CTFontDescriptorGetOptions(CTFontDescriptorRef descriptor)
{
    if (descriptor == NULL)
        return 0;
    CTFontDescriptorOptions options = [descriptorObject(descriptor) options];
    if (CTFontDescriptorIsSystemUIFont(descriptor))
        options |= kCTFontDescriptorOptionSystemUIFont;
    return options;
}

// A copy of a descriptor with one more attribute. Consumes the descriptor.
static CTFontDescriptorRef descriptorAddingAttribute(CTFontDescriptorRef descriptor,
                                                     CFStringRef attribute, CFTypeRef value)
{
    if (descriptor == NULL || value == NULL)
        return descriptor;
    NSDictionary *change = [NSDictionary dictionaryWithObject: (id) value forKey: (NSString *) attribute];
    CTFontDescriptorRef result = CTFontDescriptorCreateCopyWithAttributes(descriptor, (CFDictionaryRef) change);
    CFRelease(descriptor);
    return result;
}

CTFontDescriptorRef CTFontDescriptorCreateForUIType(CTFontUIFontType uiType, CGFloat size,
                                                    CFStringRef language)
{
    // The descriptor describes the font CTFontCreateUIFontForLanguage() makes,
    // so a font made from it is that font again (a system UI font of the type).
    CTFontRef font = CTFontCreateUIFontForLanguage(uiType, size, language);
    if (font == NULL)
        return NULL;
    CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(font);
    CFRelease(font);
    if (language != NULL && CFGetTypeID(language) == CFStringGetTypeID())
        descriptor = descriptorAddingAttribute(descriptor, kCTFontDescriptorLanguageAttribute, language);
    return descriptor;
}

// The metrics of the text styles: point size, weight and line height. Both
// tables were read from CTFontDescriptorGetTextStyleSize() on macOS 26.7.3
// (black-box observation): the first for kCTFontTextStylePlatformDefault and
// kCTFontTextStylePlatformMac, which give the same values for every size
// category; the second for the phone platform at the default category ("L").
// On that system the watch, TV and vision platforms give the phone values, and
// those platforms scale them by size category; Darling does not scale them.
// Test: tests/coretext-spi-descriptors.c
typedef struct {
    const CFStringRef *style;
    CGFloat macSize;
    const CGFloat *macWeight;
    CGFloat macLineHeight;
    CGFloat phoneSize;
    const CGFloat *phoneWeight;
    CGFloat phoneLineHeight;
} KTTextStyleMetrics;

static const KTTextStyleMetrics *textStyleMetrics(CFStringRef style)
{
    static const KTTextStyleMetrics table[] = {
        { &kCTUIFontTextStyleTitle0, 26, &kCTFontWeightRegular, 32, 34, &kCTFontWeightRegular, 41 },
        { &kCTUIFontTextStyleTitle1, 22, &kCTFontWeightRegular, 26, 28, &kCTFontWeightRegular, 34 },
        { &kCTUIFontTextStyleTitle2, 17, &kCTFontWeightRegular, 22, 22, &kCTFontWeightRegular, 28 },
        { &kCTUIFontTextStyleTitle3, 15, &kCTFontWeightRegular, 20, 20, &kCTFontWeightRegular, 25 },
        { &kCTUIFontTextStyleTitle4, 38, &kCTFontWeightHeavy, 48, 38, &kCTFontWeightHeavy, 48 },
        { &kCTUIFontTextStyleHeadline, 13, &kCTFontWeightBold, 16, 17, &kCTFontWeightSemibold, 22 },
        { &kCTUIFontTextStyleShortHeadline, 13, &kCTFontWeightBold, 14, 17, &kCTFontWeightSemibold, 20 },
        { &kCTUIFontTextStyleBody, 13, &kCTFontWeightRegular, 16, 17, &kCTFontWeightRegular, 22 },
        { &kCTUIFontTextStyleShortBody, 13, &kCTFontWeightRegular, 14, 17, &kCTFontWeightRegular, 20 },
        { &kCTUIFontTextStyleTallBody, 13, &kCTFontWeightRegular, 18, 17, &kCTFontWeightRegular, 24 },
        { &kCTUIFontTextStyleSubhead, 11, &kCTFontWeightRegular, 14, 15, &kCTFontWeightRegular, 20 },
        { &kCTUIFontTextStyleShortSubhead, 11, &kCTFontWeightRegular, 12, 15, &kCTFontWeightRegular, 18 },
        // Callout: Human Interface Guidelines, typography specifications of macOS and iOS.
        { &kCTUIFontTextStyleCallout, 12, &kCTFontWeightRegular, 15, 16, &kCTFontWeightRegular, 21 },
        { &kCTUIFontTextStyleFootnote, 10, &kCTFontWeightRegular, 13, 13, &kCTFontWeightRegular, 18 },
        { &kCTUIFontTextStyleShortFootnote, 10, &kCTFontWeightRegular, 11, 13, &kCTFontWeightRegular, 16 },
        { &kCTUIFontTextStyleCaption1, 10, &kCTFontWeightRegular, 13, 12, &kCTFontWeightRegular, 16 },
        { &kCTUIFontTextStyleShortCaption1, 10, &kCTFontWeightRegular, 11, 12, &kCTFontWeightRegular, 14 },
        { &kCTUIFontTextStyleCaption2, 10, &kCTFontWeightMedium, 13, 11, &kCTFontWeightRegular, 13 },
        // The same values on every platform at every category up to the default one (observed on macOS 26.7.3).
        { &kCTUIFontTextStyleExtraLargeTitle, 36, &kCTFontWeightBold, 42, 36, &kCTFontWeightBold, 42 },
        { &kCTUIFontTextStyleExtraLargeTitle2, 28, &kCTFontWeightBold, 34, 28, &kCTFontWeightBold, 34 },
        { &kCTUIFontTextStyleCaption3, 10.5, &kCTFontWeightMedium, 14, 10.5, &kCTFontWeightMedium, 14 },
    };
    if (style == NULL || CFGetTypeID(style) != CFStringGetTypeID())
        return NULL;
    for (size_t i = 0; i < sizeof(table) / sizeof(table[0]); i++) {
        if (CFEqual(style, *table[i].style))
            return &table[i];
    }
    return NULL;
}

// Whether a platform gets the phone metrics (see above). The Touch Bar
// platform was observed to give neither table; giving it the macOS one is
// Darling's choice.
static bool usesPhoneMetrics(CTFontTextStylePlatform platform)
{
    switch (platform) {
    case kCTFontTextStylePlatformPhone:
    case kCTFontTextStylePlatformWatch:
    case kCTFontTextStylePlatformTV:
    case kCTFontTextStylePlatformVision:
    case kCTFontTextStylePlatformVisionLegacy:
        return true;
    default:
        return false;
    }
}

CGFloat CTFontDescriptorGetTextStyleSize(CFStringRef style, CFTypeRef sizeCategory,
                                         CTFontTextStylePlatform platform,
                                         CGFloat *weight, CGFloat *lineSpacing)
{
    const KTTextStyleMetrics *metrics = textStyleMetrics(style);
    if (metrics == NULL)
        return 0;
    bool phone = usesPhoneMetrics(platform);
    if (weight != NULL)
        *weight = phone ? *metrics->phoneWeight : *metrics->macWeight;
    if (lineSpacing != NULL)
        *lineSpacing = phone ? metrics->phoneLineHeight : metrics->macLineHeight;
    return phone ? metrics->phoneSize : metrics->macSize;
}

CTFontDescriptorRef CTFontDescriptorCreateWithTextStyle(CFStringRef style, CFStringRef sizeCategory,
                                                        CFStringRef language)
{
    // The legacy regular usage describes the 12-point UI font independently of dynamic text metrics.
    if (style != NULL && CFEqual(style, kCTFontDescriptorTextStyleRegular))
        return CTFontDescriptorCreateForUIType(kCTFontUIFontSystem, 12, language);
    const KTTextStyleMetrics *metrics = textStyleMetrics(style);
    if (metrics == NULL)
        return NULL;
    CGFloat weight = *metrics->macWeight;
    CTFontUIFontType type = weight >= kCTFontWeightSemibold ? kCTFontUIFontEmphasizedSystem
                                                            : kCTFontUIFontSystem;
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateForUIType(type, metrics->macSize, language);
    if (descriptor == NULL)
        return NULL;
    if (weight != kCTFontWeightRegular) {
        NSDictionary *oldTraits = (NSDictionary *) CTFontDescriptorCopyAttribute(descriptor, kCTFontTraitsAttribute);
        NSMutableDictionary *traits = oldTraits != nil ? [oldTraits mutableCopy] : [[NSMutableDictionary alloc] init];
        [oldTraits release];
        [traits setObject: [NSNumber numberWithDouble: weight] forKey: (NSString *) kCTFontWeightTrait];
        CTFontSymbolicTraits symbolic = (CTFontSymbolicTraits) [[traits objectForKey: (NSString *) kCTFontSymbolicTrait] unsignedIntValue];
        if (weight >= kCTFontWeightSemibold)
            symbolic |= kCTFontTraitBold;
        else
            symbolic &= ~kCTFontTraitBold;
        [traits setObject: [NSNumber numberWithUnsignedInt: symbolic] forKey: (NSString *) kCTFontSymbolicTrait];
        NSDictionary *changes = [NSDictionary dictionaryWithObjectsAndKeys:
                traits, (NSString *) kCTFontTraitsAttribute,
                [NSNumber numberWithDouble: KTFontCSSWeightForWeightTrait(weight, YES)], (NSString *) kCTFontCSSWeightAttribute,
                nil];
        [traits release];
        CTFontDescriptorRef weighted = CTFontDescriptorCreateCopyWithAttributes(descriptor, (CFDictionaryRef) changes);
        CFRelease(descriptor);
        descriptor = weighted;

        // Update kCTFontNameAttribute so descriptor inspection and font creation stay consistent.
        CTFontRef resolved = CTFontCreateWithFontDescriptor(descriptor, 0, NULL);
        if (resolved != NULL) {
            NSString *psName = (NSString *) CTFontCopyPostScriptName(resolved);
            if (psName != nil) {
                descriptor = descriptorAddingAttribute(descriptor, kCTFontNameAttribute, (CFStringRef) psName);
                [psName release];
            }
            CFRelease(resolved);
        }
    }
    return descriptorAddingAttribute(descriptor, kCTFontDescriptorTextStyleAttribute, style);
}

// CTFontDescriptorCreateWithTextStyleAndAttributes() is not declared by a public header. Called as (style,
// sizeCategory, attributes) on macOS 26.7.3 it answers the descriptor of the text style with the attributes merged
// in: the size of the style is kept, a size attribute replaces it, and a kCTFontWeightTrait of 0.4 gives the bold
// face of the system UI font in the size of the style. That is what this does, as the composition of
// CTFontDescriptorCreateWithTextStyle() and CTFontDescriptorCreateCopyWithAttributes().
// QUIRK: macOS answers a descriptor for a style it does not know (named Helvetica) and for a NULL style, where
// CTFontDescriptorCreateWithTextStyle() of this implementation, and so this, answers NULL. Evidence: black-box
// observation on macOS 26.7.3 (tier 2). Not changed here: tests/coretext-spi-descriptors.c pins the NULL of the base.
// Test: tests/coretext-system-font-descriptor.c (testTextStyleWithAttributes)
CTFontDescriptorRef CTFontDescriptorCreateWithTextStyleAndAttributes(CFStringRef style, CFStringRef sizeCategory,
                                                                     CFDictionaryRef attributes)
{
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithTextStyle(style, sizeCategory, NULL);
    if (descriptor == NULL || attributes == NULL || CFGetTypeID(attributes) != CFDictionaryGetTypeID())
        return descriptor;
    CTFontDescriptorRef result = CTFontDescriptorCreateCopyWithAttributes(descriptor, attributes);
    CFRelease(descriptor);
    return result;
}

// The descriptor of the face fontconfig resolves a name to, by family and
// PostScript name. NULL when nothing is installed.
static CTFontDescriptorRef createDescriptorForResolvedName(CFStringRef name, CGFloat size)
{
    CTFontRef font = CTFontCreateWithName(name, size, NULL);
    if (font == NULL)
        return NULL;
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    NSString *postScriptName = [(NSString *) CTFontCopyPostScriptName(font) autorelease];
    NSString *family = [(NSString *) CTFontCopyFamilyName(font) autorelease];
    CFRelease(font);
    if (postScriptName != nil)
        [attributes setObject: postScriptName forKey: (NSString *) kCTFontNameAttribute];
    if (family != nil)
        [attributes setObject: family forKey: (NSString *) kCTFontFamilyNameAttribute];
    if ([attributes count] == 0)
        return NULL;
    return CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attributes);
}

CTFontDescriptorRef CTFontDescriptorCreateForCSSFamily(CFStringRef cssFamily, CFStringRef language)
{
    static const CFStringRef *families[] = {
        &kCTFontCSSFamilySerif, &kCTFontCSSFamilySansSerif, &kCTFontCSSFamilyCursive,
        &kCTFontCSSFamilyFantasy, &kCTFontCSSFamilyMonospace,
    };
    if (cssFamily == NULL || CFGetTypeID(cssFamily) != CFStringGetTypeID())
        return NULL;
    for (size_t i = 0; i < sizeof(families) / sizeof(families[0]); i++) {
        // The generic families are fontconfig's generic family names too, so
        // fontconfig's configuration picks the face. The language does not
        // take part: Darling's font lookup by name has no language.
        if (CFStringCompare(cssFamily, *families[i], kCFCompareCaseInsensitive) == kCFCompareEqualTo)
            return createDescriptorForResolvedName(*families[i], 0);
    }
    return NULL;
}

CTFontDescriptorRef CTFontDescriptorCreateLastResort(void)
{
    // Darling has no LastResort font. The face fontconfig falls back to for
    // sans-serif text is the last resort here: some face always answers it
    // where any font is installed.
    return createDescriptorForResolvedName(kCTFontCSSFamilySansSerif, 0);
}

CGFloat CTFontDescriptorGetWeight(CTFontDescriptorRef descriptor)
{
    if (descriptor == NULL)
        return 0.0;
    NSDictionary *attributes = [descriptorObject(descriptor) attributes];
    NSDictionary *traits = [attributes objectForKey: (NSString *) kCTFontTraitsAttribute];
    if ([traits isKindOfClass: [NSDictionary class]]) {
        NSNumber *weight = [traits objectForKey: (NSString *) kCTFontWeightTrait];
        if ([weight isKindOfClass: [NSNumber class]])
            return (CGFloat) [weight doubleValue];
    }
    if (CTFontDescriptorGetSymbolicTraits(descriptor) & kCTFontTraitBold)
        return kCTFontWeightBold;
    return kCTFontWeightRegular;
}
