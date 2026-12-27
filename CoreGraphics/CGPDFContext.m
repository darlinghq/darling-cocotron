/* Copyright (c) 2009 Christopher J. W. Lloyd <cjwl@objc.net>

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files(the "Software"), to deal in the
Software without restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the
Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import <CoreGraphics/CGPDFContext.h>
#import <Onyx2D/O2PDFContext.h>

#include <CoreFoundation/CFString.h>

// Documented as a number of CGPDFAccessPermissions. GUESS: the string follows its siblings'.
const CFStringRef kCGPDFContextAccessPermissions = CFSTR("kCGPDFContextAccessPermissions");

// Whether the permissions leave something out. GUESS: the eight public permissions are the low eight bits, and a value
// that is no number counts as a restriction.
static bool restrictsAccess(id permissions) {
    if (permissions == nil)
        return false;
    return ![permissions isKindOfClass:[NSNumber class]] || ([permissions unsignedIntValue] & 0xff) != 0xff;
}

// The PDF writer cannot encrypt or restrict yet. A request for encryption or for
// restricted access is refused instead of writing an unprotected file the caller
// believes is protected.
static bool requestsEncryption(NSDictionary *info) {
    return restrictsAccess([info objectForKey:(id)kCGPDFContextAccessPermissions]) || [info objectForKey:(id)kCGPDFContextUserPassword] ||
           [info objectForKey:(id)kCGPDFContextOwnerPassword] ||
           [info objectForKey:(id)kCGPDFContextEncryptionKeyLength];
}

const CFStringRef kCGPDFContextTitle = CFSTR("kCGPDFContextTitle");
const CFStringRef kCGPDFContextAuthor = CFSTR("kCGPDFContextAuthor");
const CFStringRef kCGPDFContextCreator = CFSTR("kCGPDFContextCreator");
const CFStringRef kCGPDFContextKeywords = CFSTR("kCGPDFContextKeywords");
const CFStringRef kCGPDFContextMediaBox = CFSTR("MediaBox");
const CFStringRef kCGPDFContextOwnerPassword = CFSTR("kCGPDFContextOwnerPassword");
const CFStringRef kCGPDFContextUserPassword = CFSTR("kCGPDFContextUserPassword");
const CFStringRef kCGPDFContextEncryptionKeyLength = CFSTR("kCGPDFContextEncryptionKeyLength");
const CFStringRef kCGPDFContextCropBox = CFSTR("CropBox");
const CFStringRef kCGPDFContextBleedBox = CFSTR("BleedBox");
const CFStringRef kCGPDFContextTrimBox = CFSTR("TrimBox");
const CFStringRef kCGPDFContextArtBox = CFSTR("ArtBox");

// The string values of these keys were read on macOS 26.7.3 and Mac OS X 10.14.4 through their public symbols
// (black-box observation, identical on both): Subject and OutputIntent are the symbol names, while the four
// PDF/X keys are the PDF key names of the output intent dictionary (PDF 32000-1 14.11.5), and the PDF/A key
// is the string "CGPDFContextCreatePDFA" (the symbol is absent from 10.14.4, which has no such key; it is
// provided anyway). Test: coregraphics-pdf-context-keys.
// The keys are declared so callers can use them; CGPDFContextCreate accepts them and does not write them: the
// subject (like the keywords) is dropped because only the title, author and creator reach the file, and the
// PDF/A and PDF/X keys have no effect. Neither do the two PDF/X names below, nor the OutputIntents key, although the
// header says the intents are written to the document's catalog.
const CFStringRef kCGPDFContextSubject = CFSTR("kCGPDFContextSubject");
const CFStringRef kCGPDFContextCreatePDFA = CFSTR("CGPDFContextCreatePDFA");
const CFStringRef kCGPDFContextOutputIntent = CFSTR("kCGPDFContextOutputIntent");
const CFStringRef kCGPDFContextOutputIntents = CFSTR("kCGPDFContextOutputIntents");
const CFStringRef kCGPDFXInfo = CFSTR("Info");
const CFStringRef kCGPDFXOutputConditionIdentifier = CFSTR("OutputConditionIdentifier");
const CFStringRef kCGPDFXOutputIntentSubtype = CFSTR("S");
const CFStringRef kCGPDFXDestinationOutputProfile = CFSTR("DestOutputProfile");

// Not in Apple's public headers: exported because applications import them.
const CFStringRef kCGPDFXTrapped = CFSTR("Trapped");
const CFStringRef kCGPDFXVersion = CFSTR("GTS_PDFXVersion");

// The keys of the outline dictionary of CGPDFContextSetOutline and CGPDFDocumentGetOutline (same observation).
const CFStringRef kCGPDFOutlineTitle = CFSTR("Title");
const CFStringRef kCGPDFOutlineChildren = CFSTR("Children");
const CFStringRef kCGPDFOutlineDestination = CFSTR("Destination");
const CFStringRef kCGPDFOutlineDestinationRect = CFSTR("DestinationRect");

CGContextRef CGPDFContextCreate(CGDataConsumerRef consumer,
                                const CGRect *mediaBox,
                                CFDictionaryRef auxiliaryInfo)
{
    NSDictionary *info = (NSDictionary *)auxiliaryInfo;
    if (requestsEncryption(info))
        return NULL;
    const CFStringRef publicKeys[] = {kCGPDFContextTitle, kCGPDFContextAuthor, kCGPDFContextCreator};
    const NSString *backendKeys[] = {kO2PDFContextTitle, kO2PDFContextAuthor, kO2PDFContextCreator};
    NSMutableDictionary *translated = nil;
    for (unsigned i = 0; i < 3; i++) {
        id value = [info objectForKey:(id)publicKeys[i]];
        if (value) {
            if (!translated)
                translated = [[info mutableCopy] autorelease];
            [translated setObject:value forKey:(id)backendKeys[i]];
        }
    }
    if (translated)
        info = translated;
    return (CGContextRef)[[O2PDFContext alloc]
            initWithConsumer: (O2DataConsumer*)consumer
                    mediaBox: mediaBox
               auxiliaryInfo: info];
}

CGContextRef CGPDFContextCreateWithURL(CFURLRef url,
                                       const CGRect *mediaBox,
                                       CFDictionaryRef auxiliaryInfo)
{
    if (!url)
        return NULL;
    // Refuse before the consumer exists: creating it creates the file, replacing
    // the contents of any file already at the URL.
    if (requestsEncryption((NSDictionary *)auxiliaryInfo))
        return NULL;
    // The consumer is the lower layer that owns the file: it creates the file
    // and fails for a URL that is not a file URL or cannot be written.
    CGDataConsumerRef consumer = CGDataConsumerCreateWithURL(url);
    if (!consumer)
        return NULL;
    CGContextRef context = CGPDFContextCreate(consumer, mediaBox, auxiliaryInfo);
    CGDataConsumerRelease(consumer);
    return context;
}

COREGRAPHICS_EXPORT void CGPDFContextClose(CGContextRef self) {
    [self close];
}

void CGPDFContextBeginPage(CGContextRef self, CFDictionaryRef pageInfo) {
    [(O2PDFContext *)self beginPDFPage:(NSDictionary *)pageInfo];
}

void CGPDFContextEndPage(CGContextRef self) {
    O2ContextEndPage((O2ContextRef)self);
}

// the PDF context that context is, or nil: the link functions do nothing on
// other contexts
static O2PDFContext *pdfContext(CGContextRef context) {
    id object = (id)context;
    return [object isKindOfClass:[O2PDFContext class]] ? object : nil;
}

void CGPDFContextSetURLForRect(CGContextRef context, CFURLRef url, CGRect rect) {
    [pdfContext(context) setURL:(NSURL *)url forRect:rect];
}

void CGPDFContextAddDestinationAtPoint(CGContextRef context, CFStringRef name, CGPoint point) {
    [pdfContext(context) addDestinationWithName:(NSString *)name atPoint:point];
}

void CGPDFContextSetDestinationForRect(CGContextRef context, CFStringRef name, CGRect rect) {
    [pdfContext(context) setDestinationWithName:(NSString *)name forRect:rect];
}

// The outline is kept by the context and written into the file when the context is closed (the PDF has
// /Outlines then; documents made without an outline have none). Observed on macOS 26.7.3 and Mac OS X
// 10.14.4: after setting any dictionary, even an empty one, the generated document answers
// CGPDFDocumentGetOutline with a non-NULL dictionary of one key. Test: coregraphics-pdf-outline.
// Limitation: only the titles and the nesting of kCGPDFOutlineChildren are written; the destinations are
// not (the layout of a destination dictionary was not observed).
// A NULL outline, or a context that is not a PDF context, is ignored.
void CGPDFContextSetOutline(CGContextRef context, CFDictionaryRef outline) {
    if (context == NULL || ![(id)context isKindOfClass: [O2PDFContext class]])
        return;
    [(O2PDFContext *)context setOutline: (NSDictionary *)outline];
}

const CGPDFTagProperty kCGPDFTagPropertyActualText = CFSTR("CGPDFTagPropertyActualText");
const CGPDFTagProperty kCGPDFTagPropertyAlternativeText = CFSTR("CGPDFTagPropertyAlternativeText");
const CGPDFTagProperty kCGPDFTagPropertyTitleText = CFSTR("CGPDFTagPropertyTitleText");
const CGPDFTagProperty kCGPDFTagPropertyLanguageText = CFSTR("CGPDFTagPropertyLanguageText");

static const struct {
    CGPDFTagType type;
    const char *name;
} tagNames[] = {
    {CGPDFTagTypeDocument, "/Document"},
    {CGPDFTagTypePart, "/Part"},
    {CGPDFTagTypeArt, "/Art"},
    {CGPDFTagTypeSection, "/Sect"},
    {CGPDFTagTypeDiv, "/Div"},
    {CGPDFTagTypeBlockQuote, "/BlockQuote"},
    {CGPDFTagTypeCaption, "/Caption"},
    {CGPDFTagTypeTOC, "/TOC"},
    {CGPDFTagTypeTOCI, "/TOCI"},
    {CGPDFTagTypeIndex, "/Index"},
    {CGPDFTagTypeNonStructure, "/NonStruct"},
    {CGPDFTagTypePrivate, "/Private"},
    {CGPDFTagTypeParagraph, "/P"},
    {CGPDFTagTypeHeader, "/H"},
    {CGPDFTagTypeHeader1, "/H1"},
    {CGPDFTagTypeHeader2, "/H2"},
    {CGPDFTagTypeHeader3, "/H3"},
    {CGPDFTagTypeHeader4, "/H4"},
    {CGPDFTagTypeHeader5, "/H5"},
    {CGPDFTagTypeHeader6, "/H6"},
    {CGPDFTagTypeList, "/L"},
    {CGPDFTagTypeListItem, "/LI"},
    {CGPDFTagTypeLabel, "/Lbl"},
    {CGPDFTagTypeListBody, "/LBody"},
    {CGPDFTagTypeTable, "/Table"},
    {CGPDFTagTypeTableRow, "/TR"},
    {CGPDFTagTypeTableHeaderCell, "/TH"},
    {CGPDFTagTypeTableDataCell, "/TD"},
    {CGPDFTagTypeTableHeader, "/THead"},
    {CGPDFTagTypeTableBody, "/TBody"},
    {CGPDFTagTypeTableFooter, "/TFoot"},
    {CGPDFTagTypeSpan, "/Span"},
    {CGPDFTagTypeQuote, "/Quote"},
    {CGPDFTagTypeNote, "/Note"},
    {CGPDFTagTypeReference, "/Reference"},
    {CGPDFTagTypeBibliography, "/BibEntry"},
    {CGPDFTagTypeCode, "/Code"},
    {CGPDFTagTypeLink, "/Link"},
    {CGPDFTagTypeAnnotation, "/Annot"},
    {CGPDFTagTypeRuby, "/Ruby"},
    {CGPDFTagTypeRubyBaseText, "/RB"},
    {CGPDFTagTypeRubyAnnotationText, "/RT"},
    {CGPDFTagTypeRubyPunctuation, "/RP"},
    {CGPDFTagTypeWarichu, "/Warichu"},
    {CGPDFTagTypeWarichuText, "/WT"},
    {CGPDFTagTypeWarichuPunctiation, "/WP"},
    {CGPDFTagTypeFigure, "/Figure"},
    {CGPDFTagTypeFormula, "/Formula"},
    {CGPDFTagTypeForm, "/Form"},
    {CGPDFTagTypeObject, "/OBJR"},
};

const char *CGPDFTagTypeGetName(CGPDFTagType tagType) {
    for (size_t i = 0; i < sizeof(tagNames) / sizeof(tagNames[0]); i++)
        if (tagNames[i].type == tagType)
            return tagNames[i].name;
    return NULL;
}

void CGPDFContextBeginTag(CGContextRef context, CGPDFTagType tagType, CFDictionaryRef tagProperties) {
    const struct {
        CFStringRef property;
        NSString *entry;
    } texts[] = {
        {kCGPDFTagPropertyActualText, @"ActualText"},
        {kCGPDFTagPropertyAlternativeText, @"Alt"},
        {kCGPDFTagPropertyTitleText, @"T"},
        {kCGPDFTagPropertyLanguageText, @"Lang"},
    };
    NSMutableDictionary *entries = [NSMutableDictionary dictionary];
    const char *name = CGPDFTagTypeGetName(tagType);

    for (int i = 0; i < 4; i++) {
        id text = [(NSDictionary *)tagProperties objectForKey:(id)texts[i].property];
        if ([text isKindOfClass:[NSString class]])
            [entries setObject:text forKey:texts[i].entry];
    }
    // macOS writes a null element for an unknown type. The names begin with a slash.
    [pdfContext(context) beginTag:name ? name + 1 : "NonStruct" textEntries:entries];
}

void CGPDFContextEndTag(CGContextRef context) {
    [pdfContext(context) endTag];
}
