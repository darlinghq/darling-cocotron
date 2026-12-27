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

#ifndef _CG_PDFCONTEXT_H_
#define _CG_PDFCONTEXT_H_

#include <CoreFoundation/CFString.h>
#include <CoreFoundation/CFURL.h>
#include <CoreGraphics/CoreGraphicsExport.h>
#include <CoreGraphics/CGContext.h>
#include <CoreGraphics/CGDataConsumer.h>

COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextKeywords;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextTitle;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextAuthor;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextCreator;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextMediaBox;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextOwnerPassword;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextUserPassword;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextEncryptionKeyLength;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextCropBox;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextBleedBox;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextTrimBox;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextArtBox;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextSubject;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextAccessPermissions;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextCreatePDFA;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextOutputIntent;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFContextOutputIntents;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFXInfo;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFXOutputConditionIdentifier;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFXOutputIntentSubtype;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFXDestinationOutputProfile;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFOutlineTitle;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFOutlineChildren;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFOutlineDestination;
COREGRAPHICS_EXPORT const CFStringRef kCGPDFOutlineDestinationRect;

typedef CF_ENUM(int32_t, CGPDFTagType) {
    CGPDFTagTypeDocument = 100,
    CGPDFTagTypePart,
    CGPDFTagTypeArt,
    CGPDFTagTypeSection,
    CGPDFTagTypeDiv,
    CGPDFTagTypeBlockQuote,
    CGPDFTagTypeCaption,
    CGPDFTagTypeTOC,
    CGPDFTagTypeTOCI,
    CGPDFTagTypeIndex,
    CGPDFTagTypeNonStructure,
    CGPDFTagTypePrivate,
    CGPDFTagTypeParagraph = 200,
    CGPDFTagTypeHeader,
    CGPDFTagTypeHeader1,
    CGPDFTagTypeHeader2,
    CGPDFTagTypeHeader3,
    CGPDFTagTypeHeader4,
    CGPDFTagTypeHeader5,
    CGPDFTagTypeHeader6,
    CGPDFTagTypeList = 300,
    CGPDFTagTypeListItem,
    CGPDFTagTypeLabel,
    CGPDFTagTypeListBody,
    CGPDFTagTypeTable = 400,
    CGPDFTagTypeTableRow,
    CGPDFTagTypeTableHeaderCell,
    CGPDFTagTypeTableDataCell,
    CGPDFTagTypeTableHeader,
    CGPDFTagTypeTableBody,
    CGPDFTagTypeTableFooter,
    CGPDFTagTypeSpan = 500,
    CGPDFTagTypeQuote,
    CGPDFTagTypeNote,
    CGPDFTagTypeReference,
    CGPDFTagTypeBibliography,
    CGPDFTagTypeCode,
    CGPDFTagTypeLink,
    CGPDFTagTypeAnnotation,
    CGPDFTagTypeRuby = 600,
    CGPDFTagTypeRubyBaseText,
    CGPDFTagTypeRubyAnnotationText,
    CGPDFTagTypeRubyPunctuation,
    CGPDFTagTypeWarichu,
    CGPDFTagTypeWarichuText,
    CGPDFTagTypeWarichuPunctiation,
    CGPDFTagTypeFigure = 700,
    CGPDFTagTypeFormula,
    CGPDFTagTypeForm,
    CGPDFTagTypeObject = 800,
};

typedef CFStringRef CGPDFTagProperty CF_TYPED_ENUM;
COREGRAPHICS_EXPORT const CGPDFTagProperty kCGPDFTagPropertyActualText;
COREGRAPHICS_EXPORT const CGPDFTagProperty kCGPDFTagPropertyAlternativeText;
COREGRAPHICS_EXPORT const CGPDFTagProperty kCGPDFTagPropertyTitleText;
COREGRAPHICS_EXPORT const CGPDFTagProperty kCGPDFTagPropertyLanguageText;

typedef struct CF_BRIDGED_TYPE(id) O2PDFContext *CGPDFContextRef;

CF_IMPLICIT_BRIDGING_ENABLED

COREGRAPHICS_EXPORT CGContextRef
CGPDFContextCreate(CGDataConsumerRef consumer, const CGRect *mediaBox,
                   CFDictionaryRef auxiliaryInfo);
COREGRAPHICS_EXPORT CGContextRef
CGPDFContextCreateWithURL(CFURLRef url, const CGRect *mediaBox,
                          CFDictionaryRef auxiliaryInfo);
COREGRAPHICS_EXPORT void CGPDFContextClose(CGContextRef self);
COREGRAPHICS_EXPORT void CGPDFContextBeginPage(CGContextRef self,
                                             CFDictionaryRef pageInfo);
COREGRAPHICS_EXPORT void CGPDFContextEndPage(CGContextRef self);
COREGRAPHICS_EXPORT void CGPDFContextSetURLForRect(CGContextRef context, CFURLRef url, CGRect rect);
COREGRAPHICS_EXPORT void CGPDFContextAddDestinationAtPoint(CGContextRef context, CFStringRef name, CGPoint point);
COREGRAPHICS_EXPORT void CGPDFContextSetDestinationForRect(CGContextRef context, CFStringRef name, CGRect rect);
COREGRAPHICS_EXPORT void CGPDFContextSetOutline(CGContextRef context, CFDictionaryRef outline);
COREGRAPHICS_EXPORT const char *CGPDFTagTypeGetName(CGPDFTagType tagType);
COREGRAPHICS_EXPORT void CGPDFContextBeginTag(CGContextRef context, CGPDFTagType tagType, CFDictionaryRef tagProperties);
COREGRAPHICS_EXPORT void CGPDFContextEndTag(CGContextRef context);

CF_IMPLICIT_BRIDGING_DISABLED

#endif
