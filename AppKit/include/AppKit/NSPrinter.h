/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <Foundation/NSObject.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/NSGeometry.h>

@class NSArray, NSDictionary, NSString;

typedef NS_ENUM(NSUInteger, NSPrinterTableStatus) {
    NSPrinterTableOK = 0,
    NSPrinterTableNotFound = 1,
    NSPrinterTableError = 2,
};

@interface NSPrinter : NSObject {
    NSString *_name;
    NSString *_type;
    NS_LEGACY_IVAR_PAD(_NSPrinterReserved, 36)
}

+ (NSArray *) printerNames;
+ (NSArray *) printerTypes;
+ (NSPrinter *) printerWithName: (NSString *) name;
+ (NSPrinter *) printerWithType: (NSString *) type;

- (NSString *) name;
- (NSString *) type;
- (int) languageLevel;

- (NSSize) pageSizeForPaper: (NSString *) paperName;

- (NSDictionary *) deviceDescription;

+ (nullable NSPrinter *) printerWithName: (NSString *) name domain: (nullable NSString *) domain
                       includeUnavailable: (BOOL) includeUnavailable;
@property(readonly, nullable, copy) NSString *domain;
@property(readonly, nullable, copy) NSString *host;
@property(readonly, nullable, copy) NSString *note;
@property(readonly) BOOL acceptsBinary;
@property(readonly, getter=isColor) BOOL color;
@property(readonly, getter=isOutputStackInReverseOrder) BOOL outputStackInReverseOrder;
- (BOOL) isFontAvailable: (NSString *) fontName;
- (NSRect) imageRectForPaper: (NSString *) paperName;
- (NSPrinterTableStatus) statusForTable: (NSString *) table;
- (BOOL) isKey: (NSString *) key inTable: (NSString *) table;
- (BOOL) booleanForKey: (NSString *) key inTable: (NSString *) table;
- (float) floatForKey: (NSString *) key inTable: (NSString *) table;
- (int) intForKey: (NSString *) key inTable: (NSString *) table;
- (NSRect) rectForKey: (NSString *) key inTable: (NSString *) table;
- (NSSize) sizeForKey: (NSString *) key inTable: (NSString *) table;
- (nullable NSString *) stringForKey: (NSString *) key inTable: (NSString *) table;
- (nullable NSArray<NSString *> *) stringListForKey: (NSString *) key inTable: (NSString *) table;
@end
