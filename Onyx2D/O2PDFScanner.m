/* Copyright (c) 2007 Christopher J. W. Lloyd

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

#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSData.h>
#import <Foundation/NSException.h>
#import <Foundation/NSString.h>
#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFContentStream.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFObject_Boolean.h>
#import <Onyx2D/O2PDFObject_Integer.h>
#import <Onyx2D/O2PDFObject_Name.h>
#import <Onyx2D/O2PDFObject_R.h>
#import <Onyx2D/O2PDFObject_Real.h>
#import <Onyx2D/O2PDFObject_const.h>
#import <Onyx2D/O2PDFObject_identifier.h>
#import <Onyx2D/O2PDFOperatorTable.h>
#import <Onyx2D/O2PDFScanner.h>
#import <Onyx2D/O2PDFStream.h>
#import <Onyx2D/O2PDFString.h>
#import <Onyx2D/O2PDFxref.h>
#import <Onyx2D/O2PDFxrefEntry.h>

#include <limits.h>
#import <stddef.h>
#import <string.h>

static BOOL O2PDFScannerDumpStream = NO;

#define LF 10
#define FF 12
#define CR 13

typedef struct {
    unsigned capacity;
    unsigned length;
    uint8_t *bytes;
} O2PDFByteBuffer;

static inline O2PDFByteBuffer *O2PDFByteBufferCreate() {
    O2PDFByteBuffer *result = NSZoneMalloc(NULL, sizeof(O2PDFByteBuffer));

    result->capacity = 0;
    result->length = 0;
    result->bytes = NULL;

    return result;
}

static inline void O2PDFByteBufferFree(O2PDFByteBuffer *buffer) {
    if (buffer->bytes != NULL)
        NSZoneFree(NULL, buffer->bytes);
    NSZoneFree(NULL, buffer);
}

static inline void O2PDFByteBufferReset(O2PDFByteBuffer *buffer) {
    buffer->length = 0;
}

static inline void O2PDFByteBufferAppend(O2PDFByteBuffer *buffer,
                                         unsigned char c)
{
    if (buffer->length >= buffer->capacity) {
        if (buffer->capacity == 0) {
            buffer->capacity = 128;
            buffer->bytes = NSZoneMalloc(NULL, buffer->capacity);
        } else {
            buffer->capacity *= 2;
            buffer->bytes =
                    NSZoneRealloc(NULL, buffer->bytes, buffer->capacity);
        }
    }
    buffer->bytes[buffer->length++] = c;
}

static inline unsigned char O2PDFByteBufferDecodeNibble(unsigned char nibble) {
    if (nibble >= 'a' && nibble <= 'f')
        return (nibble - 'a') + 10;
    else if (nibble >= 'A' && nibble <= 'F')
        return (nibble - 'A') + 10;
    else if (nibble >= '0' && nibble <= '9')
        return nibble - '0';

    return 0xFF;
}

static inline BOOL O2PDFByteBufferAppendHighNibble(O2PDFByteBuffer *buffer,
                                                   unsigned char nibble)
{
    if ((nibble = O2PDFByteBufferDecodeNibble(nibble)) == 0xFF)
        return NO;

    nibble <<= 4;
    O2PDFByteBufferAppend(buffer, nibble);
    return YES;
}

static inline BOOL O2PDFByteBufferAppendLowNibble(O2PDFByteBuffer *buffer,
                                                  unsigned char nibble)
{
    if ((nibble = O2PDFByteBufferDecodeNibble(nibble)) == 0xFF)
        return NO;

    buffer->bytes[buffer->length - 1] |= nibble;

    return YES;
}

static inline BOOL O2PDFByteBufferAppendOctal(O2PDFByteBuffer *buffer,
                                              uint8_t octal)
{
    octal -= '0';
    O2PDFByteBufferAppend(buffer, octal);

    return YES;
}

static inline BOOL O2PDFByteBufferAddOctal(O2PDFByteBuffer *buffer,
                                           uint8_t octal)
{
    octal -= '0';
    buffer->bytes[buffer->length - 1] *= 8;
    buffer->bytes[buffer->length - 1] |= octal;

    return YES;
}

static void debugTracev(const char *bytes, unsigned length,
                        O2PDFInteger position, NSString *format,
                        va_list arguments)
{
    if (position < 0 || position > length)
        position = length;

    NSString *dump = [[[NSString alloc]
            initWithBytes: bytes + position
                   length: MIN(80, (length - position))
                 encoding: NSISOLatin1StringEncoding] autorelease];

    NSLogv(format, arguments);
    NSLog(@"position=%ld,dump=[%@]", (long)position, dump);
}

static void debugTrace(const char *bytes, unsigned length,
                       O2PDFInteger position, NSString *format, ...)
{
    va_list arguments;

    va_start(arguments, format);
    return;
    debugTracev(bytes, length, position, format, arguments);
}

static BOOL debugError(const char *bytes, unsigned length,
                       O2PDFInteger position, NSString *format, ...)
{
    va_list arguments;

    va_start(arguments, format);
    debugTracev(bytes, length, position, format, arguments);
    va_end(arguments);
    // A malformed document is a parse failure the callers report by returning NO
    // (CGPDFDocumentCreate* then return NULL), not an exception.
    return NO;
}

BOOL O2PDFScanBackwardsToEOF(const char *bytes, unsigned length,
                             O2PDFInteger position, O2PDFInteger *lastPosition)
{
    enum {
        STATE_F,
        STATE_O,
        STATE_E,
        STATE_PERCENT,
        STATE_PERCENT_PERCENT,
    } state = STATE_F;

    while (--position >= 0) {
        char c = bytes[position];

        *lastPosition = position;

        switch (state) {

        case STATE_F:
            if (c == 'F')
                state = STATE_O;
            else if (c >= ' ')
                return NO;
            break;

        case STATE_O:
            if (c == 'O')
                state = STATE_E;
            else
                return NO;
            break;

        case STATE_E:
            if (c == 'E')
                state = STATE_PERCENT;
            else
                return NO;
            break;

        case STATE_PERCENT:
            if (c == '%')
                state = STATE_PERCENT_PERCENT;
            else
                return NO;
            break;

        case STATE_PERCENT_PERCENT:
            if (c == '%')
                return YES;
            else
                return NO;
            break;
        }
    }
    return NO;
}

BOOL O2PDFScanBackwardsByLines(const char *bytes, unsigned length,
                               O2PDFInteger position,
                               O2PDFInteger *lastPosition, int delta)
{
    enum {
        STATE_LF_OR_CR,
        STATE_CR_OR_LINE,
        STATE_LINE
    } state = STATE_LF_OR_CR;

    debugTrace(bytes, length, position, @"O2PDFScanBackwardsByLines %d", delta);

    while (--position >= 0) {
        char c = bytes[position];

        switch (state) {

        case STATE_LF_OR_CR:
            if (c == LF)
                state = STATE_CR_OR_LINE;
            else
                state = STATE_LINE;
            break;

        case STATE_CR_OR_LINE:
            if (c == CR) {
                state = STATE_LINE;
                break;
            }
            // fallthru
        case STATE_LINE:
            if (c == CR || c == LF) {
                delta--;
                if (delta <= 0) {
                    *lastPosition = position + 1;
                    return YES;
                }
                state = (c == CR) ? STATE_LINE : STATE_CR_OR_LINE;
            }
            break;
        }
    }

    return NO;
}

#if 0
-(BOOL)scanData:(NSData *)data position:(O2PDFInteger)position lastPosition:(O2PDFInteger *)lastPosition linesForward:(int)delta {
   const char *bytes=[data bytes];
   unsigned    length=[bytes length];
   enum {
    STATE_LINE,
    STATE_CR
   } state=STATE_LINE;

   for(;position<length;position++){
    char c=byteAtOffset(bytes,position);
    switch(state){

     case STATE_LINE:
      if(c==CR)
       state=STATE_CR;
      else if(c==LF){
       *lastPosition=position++;
       return YES;
      }
      break;

     case STATE_CR:
      if(c==LF)
       *lastPosition=position++;
      return YES;
    }
   }
   return NO;
}
#endif

BOOL O2PDFScanVersion(const char *bytes, unsigned length,
                      O2PDFString **versionp)
{
    O2PDFInteger position = length;

    if (length < 8)
        return NO;

    if (strncmp(bytes, "%PDF-", 5) != 0)
        return debugError(bytes, length, 0, @"Does not begin with %%PDF-");

    *versionp =
            [O2PDFString pdfObjectWithBytes: (const unsigned char *) bytes + 5
                                     length: 3];

    position = length;

    if (!O2PDFScanBackwardsToEOF(bytes, length, position, &position))
        return debugError(bytes, length, position, @"Does not end with %%EOF");

    return YES;
}

static O2PDFObject *identifierObject(const char *name, unsigned length) {
    O2PDFIdentifier identifier = O2PDFClassifyIdentifier(name, length);

    if (identifier == O2PDFIdentifier_true)
        return [O2PDFObject_Boolean pdfObjectWithTrue];
    if (identifier == O2PDFIdentifier_false)
        return [O2PDFObject_Boolean pdfObjectWithFalse];
    if (identifier == O2PDFIdentifier_null)
        return [O2PDFObject_const pdfObjectWithNull];
    return [O2PDFObject_identifier pdfObjectWithIdentifier: identifier
                                                      name: name
                                                    length: length];
}

// Limits the work per document: the strings, names and other words it holds, and
// the bytes scanned. With no document there is nothing to count.
static BOOL O2PDFTakeBytes(O2PDFxref *xref, O2PDFInteger count) {
    return xref == nil || [xref takeStringBytes: count];
}

// The longest keyword has nine.
#define O2PDF_KEYWORD_LIMIT 16

// Returns YES and *objectp==NULL on end of stream. With tokensOnly, for a caller
// that wants a number or a keyword, nothing else is copied.
static BOOL O2PDFScanToken(const char *bytes, unsigned length,
                           O2PDFInteger position, O2PDFInteger *lastPosition,
                           O2PDFObject **objectp, O2PDFxref *xref,
                           BOOL tokensOnly)
{
    O2PDFInteger currentSign = 1, currentInt = 0;
    O2PDFReal currentReal = 0, wholePart = 0, fractionScale = 1;
    unsigned long long fractionDigits = 0;
    int inlineLocation = 0;
    unsigned openParentheses = 0; // inside a literal string (PDF 32000-1 7.3.4.2)
    O2PDFByteBuffer *byteBuffer = NULL;

    enum {
        STATE_SCANNING,
        STATE_COMMENT,
        STATE_INTEGER,
        STATE_REAL,
        STATE_STRING_NOFREE,
        STATE_STRING_FREE,
        STATE_STRING_ESCAPE,
        STATE_STRING_0XX,
        STATE_STRING_00X,
        STATE_OPEN_ANGLE,
        STATE_HEX_STRING_NIBBLE1,
        STATE_HEX_STRING_NIBBLE2,
        STATE_NAME,
        STATE_CLOSE_ANGLE,
        STATE_IDENTIFIER,
    } state = STATE_SCANNING;

    debugTrace(bytes, length, position, @"O2PDFScanObject");

    *objectp = NULL;

    if (position < 0) {
        *lastPosition = position;
        return NO;
    }

    for (; position < length; position++) {
        unsigned char code = bytes[position];

        // Where a failure stops, too.
        *lastPosition = position;

        switch (state) {

        case STATE_SCANNING:
            switch (code) {

            case ' ':
            case CR:
            case FF:
            case LF:
            case '\t':
                break;

            case '%':
                state = STATE_COMMENT;
                break;

            case '-':
                state = STATE_INTEGER;
                currentSign = -1;
                currentInt = 0;
                break;

            case '+':
                state = STATE_INTEGER;
                currentSign = 1;
                currentInt = 0;
                break;

            case '0':
            case '1':
            case '2':
            case '3':
            case '4':
            case '5':
            case '6':
            case '7':
            case '8':
            case '9':
                state = STATE_INTEGER;
                currentSign = 1;
                currentInt = code - '0';
                break;

            case '.':
                state = STATE_REAL;
                currentSign = 1;
                currentReal = 0;
                wholePart = 0;
                fractionDigits = 0;
                fractionScale = 1;
                break;

            case '(':
                if (tokensOnly)
                    return NO;
                inlineLocation = position + 1;
                state = STATE_STRING_NOFREE;
                break;

            case '<':
                if (tokensOnly)
                    return NO;
                state = STATE_OPEN_ANGLE;
                break;

            case '/':
                if (tokensOnly)
                    return NO;
                state = STATE_NAME;
                inlineLocation = position + 1;
                break;

            case '[':
                *objectp = [O2PDFObject_const pdfObjectArrayMark];
                *lastPosition = position + 1;
                return YES;

            case ']':
                *objectp = [O2PDFObject_const pdfObjectArrayMarkEnd];
                *lastPosition = position + 1;
                return YES;

            case '>':
                state = STATE_CLOSE_ANGLE;
                break;

            case ')':
            case '{':
            case '}':
                return debugError(bytes, length, position,
                                  @"Unexpected character \'%c\'", code);

            default:
                state = STATE_IDENTIFIER;
                inlineLocation = position;
                break;
            }
            break;

        case STATE_COMMENT:
            if (code == CR || code == LF || code == FF)
                state = STATE_SCANNING;
            break;

        case STATE_INTEGER:
            if (code == '.') {
                state = STATE_REAL;
                currentReal = currentInt;
                wholePart = currentInt;
                fractionDigits = 0;
                fractionScale = 1;
            } else if (code >= '0' && code <= '9') {
                // a number too large for an integer stays the largest one, it does not wrap
                if (currentInt > (NSIntegerMax - (code - '0')) / 10)
                    currentInt = NSIntegerMax;
                else
                    currentInt = currentInt * 10 + (code - '0');
            } else {
                if (currentInt == NSIntegerMax) {
                    // clamped, perhaps: read the digits again, as an unsigned /P where NSInteger has 32 bits
                    unsigned start = position;
                    long long exact = 0;

                    while (start > 0 && bytes[start - 1] >= '0' && bytes[start - 1] <= '9')
                        start--;
                    for (; start < position; start++)
                        exact = exact > (LLONG_MAX - 9) / 10 ? LLONG_MAX : exact * 10 + bytes[start] - '0';
                    *objectp = [O2PDFObject_Integer pdfObjectWithInteger: currentSign * currentInt
                                                              exactValue: currentSign * exact];
                } else {
                    *objectp = [O2PDFObject_Integer
                            pdfObjectWithInteger: currentSign * currentInt];
                }
                *lastPosition = position;
                return YES;
            }
            break;

        case STATE_REAL:
            if (code >= '0' && code <= '9') {
                // The fraction is the digits read as one integer over a power of ten, so that a decimal
                // such as 0.75 that is exact in binary comes out exact (adding digit * 0.1^n is not).
                // Digits beyond what a double can hold are ignored.
                if (fractionScale < 1e17) {
                    fractionDigits = fractionDigits * 10 + (code - '0');
                    fractionScale *= 10;
                    currentReal = wholePart + (O2PDFReal) fractionDigits / fractionScale;
                }
            } else {
                *objectp = [O2PDFObject_Real
                        pdfObjectWithReal: currentSign * currentReal];
                *lastPosition = position;
                return YES;
            }
            break;

        case STATE_STRING_NOFREE:
            if (code == '(') {
                openParentheses++;
            } else if (code == ')' && openParentheses > 0) {
                openParentheses--;
            } else if (code == ')') {
                if (!O2PDFTakeBytes(xref, position - inlineLocation))
                    return NO;
                *objectp = [O2PDFString
                        pdfObjectWithBytesNoCopyNoFree: (const unsigned char *)
                                                                bytes +
                                                        inlineLocation
                                                length: position -
                                                        inlineLocation];
                *lastPosition = position + 1;
                return YES;
            } else if (code == '\\' || code == CR) {
                // no longer the bytes as they are in the data: copy them
                int pos;

                if (!O2PDFTakeBytes(xref, 0))
                    return NO;
                byteBuffer = O2PDFByteBufferCreate();
                for (pos = inlineLocation; pos < position; pos++)
                    O2PDFByteBufferAppend(byteBuffer, bytes[pos]);

                state = STATE_STRING_FREE;
                position--;
            }
            break;

        case STATE_STRING_FREE:
            if (code == ')' && openParentheses == 0) {
                BOOL taken = O2PDFTakeBytes(xref, byteBuffer->length);

                if (taken)
                    *objectp = [O2PDFString pdfObjectWithBytes: byteBuffer->bytes
                                                        length: byteBuffer->length];
                O2PDFByteBufferFree(byteBuffer);
                *lastPosition = position + 1;
                return taken;
            } else if (code == '\\') {
                state = STATE_STRING_ESCAPE;
                break;
            } else if (code == CR) { // an end of line reads as LF
                if (position + 1 < length && bytes[position + 1] == LF)
                    position++;
                O2PDFByteBufferAppend(byteBuffer, LF);
            } else {
                if (code == '(')
                    openParentheses++;
                else if (code == ')')
                    openParentheses--;
                O2PDFByteBufferAppend(byteBuffer, code);
            }
            break;

        case STATE_STRING_ESCAPE:
            if (code == 'n') {
                O2PDFByteBufferAppend(byteBuffer, '\n');
                state = STATE_STRING_FREE;
            } else if (code == 'r') {
                O2PDFByteBufferAppend(byteBuffer, '\r');
                state = STATE_STRING_FREE;
            } else if (code == 't') {
                O2PDFByteBufferAppend(byteBuffer, '\t');
                state = STATE_STRING_FREE;
            } else if (code == 'b') {
                O2PDFByteBufferAppend(byteBuffer, '\b');
                state = STATE_STRING_FREE;
            } else if (code == 'f') {
                O2PDFByteBufferAppend(byteBuffer, '\f');
                state = STATE_STRING_FREE;
            } else if (code == CR) { // line continuation; CR LF is one end of line
                if (position + 1 < length && bytes[position + 1] == LF)
                    position++;
                state = STATE_STRING_FREE;
            } else if (code == LF)
                state = STATE_STRING_FREE;
            else if (code >= '0' && code <= '7') {
                O2PDFByteBufferAppendOctal(byteBuffer, code);
                state = STATE_STRING_0XX;
            } else { // the backslash is dropped, also before ( ) and itself
                O2PDFByteBufferAppend(byteBuffer, code);
                state = STATE_STRING_FREE;
            }
            break;

        case STATE_STRING_0XX:
            if (code >= '0' && code <= '7') {
                O2PDFByteBufferAddOctal(byteBuffer, code);
                state = STATE_STRING_00X;
            } else {
                position--;
                state = STATE_STRING_FREE;
            }
            break;

        case STATE_STRING_00X:
            if (code >= '0' && code <= '7') {
                O2PDFByteBufferAddOctal(byteBuffer, code);
            } else
                position--;

            state = STATE_STRING_FREE;
            break;

        case STATE_OPEN_ANGLE:
            if (code == '<') {
                *objectp = [O2PDFObject_const pdfObjectDictionaryMark];
                *lastPosition = position + 1;
                return YES;
            } else {
                // A hex string, which may be empty or start with white space.
                if (!O2PDFTakeBytes(xref, 0))
                    return NO;
                byteBuffer = O2PDFByteBufferCreate();
                state = STATE_HEX_STRING_NIBBLE1;
                position--;
            }
            break;

        case STATE_HEX_STRING_NIBBLE1:
        case STATE_HEX_STRING_NIBBLE2:
            if (code == '>') {
                BOOL taken = O2PDFTakeBytes(xref, byteBuffer->length);

                if (taken)
                    *objectp = [O2PDFString pdfObjectWithBytes: byteBuffer->bytes
                                                        length: byteBuffer->length];
                O2PDFByteBufferFree(byteBuffer);
                *lastPosition = position + 1;
                return taken;
            } else if (code == ' ' || code == CR || code == FF || code == LF ||
                       code == '\t' || code == '\0')
                break;
            else if (state == STATE_HEX_STRING_NIBBLE1) {
                if (O2PDFByteBufferAppendHighNibble(byteBuffer, code)) {
                    state = STATE_HEX_STRING_NIBBLE2;
                    break;
                }
            } else if (state == STATE_HEX_STRING_NIBBLE2) {
                if (O2PDFByteBufferAppendLowNibble(byteBuffer, code)) {
                    state = STATE_HEX_STRING_NIBBLE1;
                    break;
                }
            }
            O2PDFTakeBytes(xref, byteBuffer->length);
            O2PDFByteBufferFree(byteBuffer);
            return debugError(bytes, length, position,
                              @"Invalid hex character code=0x%02X", code);

        case STATE_NAME:
            if (code == ' ' || code == CR || code == FF || code == LF ||
                code == '\t' || code == '\0' || code == '%' || code == '(' ||
                code == ')' || code == '<' || code == '>' || code == ']' ||
                code == '[' || code == '{' || code == '}' || code == '/') {
                if (inlineLocation == position)
                    return debugError(bytes, length, position,
                                      @"Invalid character in name, code=0x%02X",
                                      code);

                if (!O2PDFTakeBytes(xref, position - inlineLocation))
                    return NO;
                *objectp = [O2PDFObject_Name
                        pdfObjectWithEncodedBytes: bytes + inlineLocation
                                    length: (position - inlineLocation)];
                *lastPosition = position;
                return YES;
            }
            break;

        case STATE_CLOSE_ANGLE:
            if (code == '>') {
                *objectp = [O2PDFObject_const pdfObjectDictionaryMarkEnd];
                *lastPosition = position + 1;
                return YES;
            }
            return debugError(bytes, length, position,
                              @"Expecting > after first >, code=0x02X", code);

        case STATE_IDENTIFIER:
            if (code == ' ' || code == CR || code == FF || code == LF ||
                code == '\t' || code == '\0' || code == '%' || code == '(' ||
                code == ')' || code == '<' || code == '>' || code == ']' ||
                code == '[' || code == '{' || code == '}' || code == '/') {
                if (tokensOnly ? position - inlineLocation > O2PDF_KEYWORD_LIMIT
                               : !O2PDFTakeBytes(xref, position - inlineLocation))
                    return NO;
                *objectp = identifierObject(bytes + inlineLocation,
                                            position - inlineLocation);
                *lastPosition = position;
                return YES;
            }
            break;
        }
    }

    if (byteBuffer != NULL) {
        O2PDFTakeBytes(xref, byteBuffer->length);
        O2PDFByteBufferFree(byteBuffer);
    }

    *lastPosition = position;

    // The end of the data delimits a token too: a content stream usually ends with
    // its last operator (`... re f`) and nothing after it.
    switch (state) {
    case STATE_INTEGER:
        *objectp = [O2PDFObject_Integer pdfObjectWithInteger: currentSign * currentInt];
        return YES;
    case STATE_REAL:
        *objectp = [O2PDFObject_Real pdfObjectWithReal: currentSign * currentReal];
        return YES;
    case STATE_IDENTIFIER:
        if (tokensOnly ? position - inlineLocation > O2PDF_KEYWORD_LIMIT
                       : !O2PDFTakeBytes(xref, position - inlineLocation))
            return NO;
        *objectp = identifierObject(bytes + inlineLocation, position - inlineLocation);
        return YES;
    case STATE_NAME:
        if (position == inlineLocation)
            break;
        if (!O2PDFTakeBytes(xref, position - inlineLocation))
            return NO;
        *objectp = [O2PDFObject_Name pdfObjectWithEncodedBytes: bytes + inlineLocation
                                                 length: position - inlineLocation];
        return YES;
    default:
        break;
    }

    return (state == STATE_SCANNING) ? YES : NO;
}

// As O2PDFScanToken, counting for the document `xref` what was scanned. nil for
// what is not counted: page contents are scanned again at every drawing.
static BOOL O2PDFScanObjectIn(const char *bytes, unsigned length,
                              O2PDFInteger position,
                              O2PDFInteger *lastPosition, O2PDFObject **objectp,
                              O2PDFxref *xref, BOOL tokensOnly)
{
    O2PDFInteger end = position;

    *objectp = NULL;
    if (xref != nil && ![xref takeScannedBytes: 0])
        return NO;

    BOOL result = O2PDFScanToken(bytes, length, position, &end, objectp, xref,
                                 tokensOnly);

    *lastPosition = end;
    if (xref != nil && ![xref takeScannedBytes: end - position])
        return NO;
    return result;
}

BOOL O2PDFScanObject(const char *bytes, unsigned length, O2PDFInteger position,
                     O2PDFInteger *lastPosition, O2PDFObject **objectp)
{
    return O2PDFScanObjectIn(bytes, length, position, lastPosition, objectp, nil,
                             NO);
}

static BOOL O2PDFScanIdentifierIn(const char *bytes, unsigned length,
                                  O2PDFInteger position,
                                  O2PDFInteger *lastPosition,
                                  O2PDFObject_identifier **identifier,
                                  O2PDFxref *xref)
{
    O2PDFObject *object;

    if (!O2PDFScanObjectIn(bytes, length, position, lastPosition, &object, xref,
                           YES))
        return NO;

    if (object == NULL)
        return NO;

    if ([object objectType] != O2PDFObjectType_identifier)
        return NO;

    *identifier = (O2PDFObject_identifier *) object;
    return YES;
}

BOOL O2PDFScanIdentifier(const char *bytes, unsigned length,
                         O2PDFInteger position, O2PDFInteger *lastPosition,
                         O2PDFObject_identifier **identifier)
{
    return O2PDFScanIdentifierIn(bytes, length, position, lastPosition,
                                 identifier, nil);
}

static BOOL O2PDFScanIntegerIn(const char *bytes, unsigned length,
                               O2PDFInteger position,
                               O2PDFInteger *lastPosition, O2PDFInteger *value,
                               O2PDFxref *xref)
{
    O2PDFObject *object;

    if (!O2PDFScanObjectIn(bytes, length, position, lastPosition, &object, xref,
                           YES))
        return NO;

    if (object == NULL)
        return NO;

    return [object checkForType: kO2PDFObjectTypeInteger value: value];
}

BOOL O2PDFScanInteger(const char *bytes, unsigned length, O2PDFInteger position,
                      O2PDFInteger *lastPosition, O2PDFInteger *value)
{
    return O2PDFScanIntegerIn(bytes, length, position, lastPosition, value, nil);
}

// How many arrays and dictionaries may be open at once.
#define O2PDF_NESTING_LIMIT 500

static BOOL O2PDFParseObjectIn(const char *bytes, unsigned length,
                               O2PDFInteger position,
                               O2PDFInteger *lastPosition,
                               O2PDFObject **objectp, O2PDFxref *xref,
                               O2PDFxref *counter)
{
    NSMutableArray *stack = nil;
    O2PDFObject *check;
    // Arrays and dictionaries that are open.
    int open = 0;

    debugTrace(bytes, length, position, @"O2PDFParseObject");
    while (YES) {

        if (!O2PDFScanObjectIn(bytes, length, position, &position, &check,
                               counter, NO))
            return NO;

        if (check == NULL) {
            *objectp = NULL;
            *lastPosition = position;
            return (stack == nil) ? YES : NO;
        }

        debugTrace(bytes, length, position, @"check=%@", check);

        switch ([check objectType]) {

        case kO2PDFObjectTypeNull:
        case kO2PDFObjectTypeBoolean:
        case kO2PDFObjectTypeInteger:
        case kO2PDFObjectTypeReal:
        case kO2PDFObjectTypeName:
        case kO2PDFObjectTypeString:
            if (stack != nil)
                [stack addObject: check];
            else {
                *objectp = check;
                *lastPosition = position;
                return YES;
            }
            break;

        case O2PDFObjectTypeMark_array_open:
        case O2PDFObjectTypeMark_dictionary_open:
            // Limits the work per document.
            if (++open > O2PDF_NESTING_LIMIT) {
                // not for page contents, which have no counter
                [counter reachLimit];
                return debugError(bytes, length, position, @"nested too deeply");
            }
            if (stack == nil)
                stack = [NSMutableArray array];
            [stack addObject: check];
            break;

        case O2PDFObjectTypeMark_array_close: {
            O2PDFArray *array = [O2PDFArray pdfArray];
            int count = [stack count];
            int index = count;
            NSRange remove;

            while (--index >= 0) {
                O2PDFObject *check = [stack objectAtIndex: index];

                if ([check objectTypeNoParsing] ==
                    O2PDFObjectTypeMark_array_open)
                    break;
            }
            if (index < 0)
                return debugError(bytes, length, position,
                                  @"array ] with no [");

            remove = NSMakeRange(index, count - index);
            index++;
            for (; index < count; index++)
                [array addObject: [stack objectAtIndex: index]];

            [stack removeObjectsInRange: remove];
            [stack addObject: array];
            open--;

            if ([stack count] == 1) {
                *objectp = (O2PDFObject *) array;
                *lastPosition = position;
                return YES;
            }
        } break;

        case O2PDFObjectTypeMark_dictionary_close: {
            O2PDFDictionary *dictionary = [O2PDFDictionary pdfDictionary];

            while ((check = [stack lastObject]) != nil) {
                const char *key;

                if ([check objectTypeNoParsing] ==
                    O2PDFObjectTypeMark_dictionary_open) {
                    if ([stack count] == 1) {
                        *objectp = dictionary;
                        *lastPosition = position;
                        return YES;
                    } else {
                        [stack removeLastObject];
                        [stack addObject: dictionary];
                        open--;
                        break;
                    }
                }

                [[check retain] autorelease];
                [stack removeLastObject];
                if (![[stack lastObject] checkForType: kO2PDFObjectTypeName
                                                value: &key])
                    return debugError(
                            bytes, length, position,
                            @"Expecting name on stack for dictionary");

                [dictionary setParsedObjectForKey: key value: check];
                [stack removeLastObject];
            }
            if ([stack count] == 0)
                return debugError(bytes, length, position,
                                  @"dictionary >> with no <<");
        } break;

        case O2PDFObjectType_identifier: {
            O2PDFIdentifier identifier =
                    [(O2PDFObject_identifier *) check identifier];

            if (identifier == O2PDFIdentifier_R) {
                O2PDFInteger generation;
                O2PDFInteger number;
                O2PDFObject *object;

                if (![[stack lastObject] checkForType: kO2PDFObjectTypeInteger
                                                value: &generation])
                    return NO;
                [stack removeLastObject];
                if (![[stack lastObject] checkForType: kO2PDFObjectTypeInteger
                                                value: &number])
                    return NO;
                [stack removeLastObject];

                object = [O2PDFObject_R pdfObjectWithNumber: number
                                                 generation: generation
                                                       xref: xref];

                if (stack != nil)
                    [stack addObject: object];
                else {
                    *objectp = object;
                    *lastPosition = position;
                    return YES;
                }
            } else {
                if ([stack count] > 0)
                    return debugError(bytes, length, position,
                                      @"stack size=%d,unexpected identifier %@",
                                      [stack count], check);
                *objectp = check;
                *lastPosition = position;
                return YES;
            }
        } break;

        default:
            return NO;
        }
    }

    return NO;
}

BOOL O2PDFParseObject(const char *bytes, unsigned length, O2PDFInteger position,
                      O2PDFInteger *lastPosition, O2PDFObject **objectp,
                      O2PDFxref *xref)
{
    return O2PDFParseObjectIn(bytes, length, position, lastPosition, objectp,
                              xref, xref);
}

BOOL O2PDFParseDictionary(const char *bytes, unsigned length,
                          O2PDFInteger position, O2PDFInteger *lastPosition,
                          O2PDFDictionary **dictionaryp, O2PDFxref *xref)
{
    O2PDFObject *object;

    if (!O2PDFParseObject(bytes, length, position, lastPosition, &object, xref))
        return NO;

    if (object == NULL)
        return NO;

    return [object checkForType: kO2PDFObjectTypeDictionary value: dictionaryp];
}

// Reads a big-endian field of `width` bytes; a width of 0 gives `missing`.
static O2PDFInteger xrefStreamField(const uint8_t *bytes, O2PDFInteger width,
                                    O2PDFInteger missing)
{
    O2PDFInteger value = 0, i;

    if (width == 0)
        return missing;
    for (i = 0; i < width; i++)
        value = (value << 8) | bytes[i];
    return value;
}

// A cross-reference stream (PDF 1.5, 7.5.8): an indirect stream object of
// Type XRef whose data holds one entry per object, W giving the width of its
// three fields (type, then position and generation for type 1, object stream
// and index for type 2), Index the object numbers they cover. Its dictionary
// is the trailer.
static BOOL O2PDFParse_xrefStreamAtPosition(NSData *data, O2PDFInteger position,
                                            O2PDFxref **xrefp,
                                            O2PDFxref *newest,
                                            O2PDFInteger *entriesLeft)
{
    const char *bytes = [data bytes];
    unsigned length = [data length];
    O2PDFInteger number, generation, scan;
    O2PDFObject *object;
    O2PDFStream *stream;
    O2PDFDictionary *dictionary;
    O2PDFArray *widths, *index;
    O2PDFInteger w[3], size, i;
    const char *type;

    if (!O2PDFScanInteger(bytes, length, position, &scan, &number) ||
        !O2PDFScanInteger(bytes, length, scan, &scan, &generation))
        return debugError(bytes, length, position, @"Expecting xref or a cross-reference stream");

    O2PDFxref *table = [[[O2PDFxref alloc] initWithData: data] autorelease];

    [table shareLimitsOf: newest];
    if (!O2PDFParseIndirectObject(data, position, &object, number, generation, table) ||
        ![object checkForType: kO2PDFObjectTypeStream value: &stream])
        return debugError(bytes, length, position, @"Expecting a cross-reference stream");

    dictionary = [stream dictionary];
    if (![dictionary getNameForKey: "Type" value: &type] || strcmp(type, "XRef") != 0 ||
        ![dictionary getArrayForKey: "W" value: &widths] || [widths count] != 3 ||
        ![dictionary getIntegerForKey: "Size" value: &size])
        return debugError(bytes, length, position, @"Invalid cross-reference stream dictionary");

    for (i = 0; i < 3; i++)
        if (![widths getIntegerAtIndex: i value: &w[i]] || w[i] < 0 || w[i] > 8)
            return debugError(bytes, length, position, @"Invalid W in cross-reference stream");

    NSData *entries = [stream data];
    const uint8_t *entry = [entries bytes];
    const uint8_t *end = entry + [entries length];
    O2PDFInteger entryLength = w[0] + w[1] + w[2];

    // Limits the work per document.
    O2PDFInteger held = [entries length] / MAX(entryLength, 1);

    if (held > *entriesLeft) {
        *entriesLeft = -1;
        [table reachLimit];
        return debugError(bytes, length, position, @"Too many cross-reference entries");
    }
    *entriesLeft -= held;

    if (![dictionary getArrayForKey: "Index" value: &index])
        index = nil;

    NSUInteger subsections = index ? [index count] / 2 : 1;

    for (NSUInteger s = 0; s < subsections; s++) {
        O2PDFInteger start = 0, count = size;

        if (index && (![index getIntegerAtIndex: s * 2 value: &start] ||
                      ![index getIntegerAtIndex: s * 2 + 1 value: &count]))
            return debugError(bytes, length, position, @"Invalid Index in cross-reference stream");

        for (O2PDFInteger k = 0; k < count; k++, entry += entryLength) {
            if (entryLength == 0 || entry + entryLength > end)
                break;

            O2PDFInteger kind = xrefStreamField(entry, w[0], 1);
            O2PDFInteger two = xrefStreamField(entry + w[0], w[1], 0);
            O2PDFInteger three = xrefStreamField(entry + w[0] + w[1], w[2], 0);

            if (kind == 1)
                [table addEntry: [O2PDFxrefEntry xrefEntryWithPosition: two
                                                                number: start + k
                                                            generation: three]];
            else if (kind == 2)
                [table addEntry: [O2PDFxrefEntry xrefEntryInObjectStream: two
                                                                   index: three
                                                                  number: start + k]];
            // 0: a free object; other types are reserved and ignored.
        }
    }

    [table setTrailer: dictionary];
    *xrefp = table;
    return YES;
}

BOOL O2PDFParse_xrefAtPosition(NSData *data, O2PDFInteger position,
                               O2PDFxref **xrefp, O2PDFxref *newest,
                               O2PDFInteger *entriesLeft)
{
    const char *bytes = [data bytes];
    unsigned length = [data length];
    O2PDFxref *table;
    O2PDFDictionary *trailer;
    O2PDFObject_identifier *identifier = nil;

    O2PDFInteger afterKeyword;

    // No xref keyword: a cross-reference stream (PDF 1.5) starts there.
    if (!O2PDFScanIdentifier(bytes, length, position, &afterKeyword, &identifier) ||
        [identifier identifier] != O2PDFIdentifier_xref)
        return O2PDFParse_xrefStreamAtPosition(data, position, xrefp, newest,
                                               entriesLeft);

    if (!O2PDFScanIdentifier(bytes, length, position, &position, &identifier))
        return debugError(bytes, length, position, @"Expecting xref identifier",
                          identifier);

    if ([identifier identifier] != O2PDFIdentifier_xref)
        return debugError(bytes, length, position, @"Expecting xref, got %@",
                          identifier);

    *xrefp = table = [[[O2PDFxref alloc] initWithData: data] autorelease];
    [table shareLimitsOf: newest];
    do {
        O2PDFObject *object;
        O2PDFInteger number;
        O2PDFInteger count;

        if (!O2PDFScanObjectIn(bytes, length, position, &position, &object, table,
                               YES))
            return debugError(bytes, length, position, @"Expecting object");

        if (object == NULL)
            return debugError(bytes, length, position, @"Expecting object");

        if ([object objectType] == O2PDFObjectType_identifier) {
            if ([(O2PDFObject_identifier *) object identifier] !=
                O2PDFIdentifier_trailer)
                return debugError(bytes, length, position,
                                  @"Expecting trailer identifier,got %@",
                                  object);
            else {
                if (!O2PDFParseDictionary(bytes, length, position, &position,
                                          &trailer, table))
                    return NO;

                [table setTrailer: trailer];
                return YES;
            }
        }

        if (![object checkForType: kO2PDFObjectTypeInteger value: &number])
            return debugError(bytes, length, position,
                              @"Expecting integer,got %@", object);

        if (!O2PDFScanIntegerIn(bytes, length, position, &position, &count, table))
            return debugError(bytes, length, position, @"Expecting integer");

        for (; --count >= 0; number++) {
            O2PDFInteger fieldOne, fieldTwo;

            if (--*entriesLeft < 0) {
                [table reachLimit];
                return debugError(bytes, length, position,
                                  @"Too many cross-reference entries");
            }

            if (!O2PDFScanIntegerIn(bytes, length, position, &position,
                                  &fieldOne, table))
                return debugError(bytes, length, position,
                                  @"Expecting integer");
            if (!O2PDFScanIntegerIn(bytes, length, position, &position,
                                  &fieldTwo, table))
                return debugError(bytes, length, position,
                                  @"Expecting integer");
            if (!O2PDFScanIdentifierIn(bytes, length, position, &position,
                                       &identifier, table))
                return debugError(bytes, length, position,
                                  @"Expecting identifier");

            switch ([identifier identifier]) {

            case O2PDFIdentifier_f:
                break;

            case O2PDFIdentifier_n:
                [table addEntry: [O2PDFxrefEntry
                                         xrefEntryWithPosition: fieldOne
                                                        number: number
                                                    generation: fieldTwo]];
                break;

            default:
                return debugError(bytes, length, position, @"Expecting f or n");
            }
        }
    } while (YES);
}

static void O2PDFMarkPosition(NSMapTable *positions, O2PDFInteger position) {
    // The map cannot hold its marker of a missing key, and no section starts
    // there in a file that can be read.
    if ((const void *) position != NSNotAnIntMapKey)
        NSMapInsert(positions, (void *) position, (void *) 1);
}

BOOL O2PDFParse_xref(NSData *data, O2PDFxref **xrefp) {
    const char *bytes = [data bytes];
    unsigned length = [data length];
    O2PDFInteger position, ignore;
    O2PDFObject_identifier *identifier;
    O2PDFxref *lastTable = nil;

    if (!O2PDFScanBackwardsToEOF(bytes, length, length, &position))
        return debugError(bytes, length, position,
                          @"Unable to back up over %%EOF");

    if (!O2PDFScanBackwardsByLines(bytes, length, length, &position, 3))
        return debugError(bytes, length, position,
                          @"Unable to back up 3 lines to find startxref");

    if (!O2PDFScanIdentifier(bytes, length, position, &position, &identifier))
        return debugError(bytes, length, position,
                          @"Expecting startxref identifier");

    if ([identifier identifier] != O2PDFIdentifier_startxref)
        return debugError(bytes, length, position,
                          @"Expecting startxref, got %@", identifier);

    if (!O2PDFScanInteger(bytes, length, position, &ignore, &position))
        return debugError(bytes, length, position, @"Expecting integer");

    // Each section links to the one before through Prev; the work per document
    // is limited for a damaged file.
    // Where a section was read, and where an XRefStm was. Prev may lead to the
    // latter, which is then read again for its own Prev.
    NSMapTable *readPositions =
            O2PDFCreateIntegerMapTable(NSIntegerMapValueCallBacks);
    NSMapTable *streamPositions =
            O2PDFCreateIntegerMapTable(NSIntegerMapValueCallBacks);
    // Limits the work per document: the entries of all its sections together.
    O2PDFInteger entriesLeft = MAX(length, 256 * 1024);
    BOOL result = YES;

    for (int sections = 0; sections < 4096; sections++) {
        O2PDFxref *table;
        O2PDFInteger streamPosition;

        O2PDFMarkPosition(readPositions, position);
        O2PDFxref *newest = lastTable == nil ? nil : *xrefp;

        if (!O2PDFParse_xrefAtPosition(data, position, &table, newest,
                                       &entriesLeft)) {
            result = NO;
            break;
        }

        if (lastTable == nil) {
            [table setStartxref: position];
            *xrefp = table;
        } else
            [lastTable setPreviousTable: table];

        lastTable = table;

        // Hybrid file (7.5.8.4): the objects a PDF 1.5 reader finds in object
        // streams are listed in the cross-reference stream at XRefStm, looked
        // up after this section and before the previous one.
        if ([[table trailer] getIntegerForKey: "XRefStm"
                                         value: &streamPosition] &&
            NSMapGet(readPositions, (void *) streamPosition) == NULL &&
            NSMapGet(streamPositions, (void *) streamPosition) == NULL) {
            O2PDFxref *streamTable;

            O2PDFMarkPosition(streamPositions, streamPosition);
            if (O2PDFParse_xrefStreamAtPosition(data, streamPosition, &streamTable,
                                                *xrefp, &entriesLeft)) {
                [lastTable setPreviousTable: streamTable];
                lastTable = streamTable;
            } else if (entriesLeft < 0) {
                result = NO;
                break;
            }
        }

        if (![[table trailer] getIntegerForKey: "Prev" value: &position] ||
            NSMapGet(readPositions, (void *) position) != NULL)
            break;
    }

    NSFreeMapTable(readPositions);
    NSFreeMapTable(streamPositions);
    if (result)
        [*xrefp mergePreviousTables];
    return result;
}

BOOL O2PDFParseIndirectObject(NSData *data, O2PDFInteger position,
                              O2PDFObject **objectp, O2PDFInteger number,
                              O2PDFInteger generation, O2PDFxref *xref)
{
    const char *bytes = [data bytes];
    unsigned length = [data length];
    O2PDFInteger check;
    O2PDFObject_identifier *identifier;
    O2PDFObject *object;

    debugTrace(bytes, length, position, @"O2PDFParseIndirectObject");

    if (!O2PDFScanIntegerIn(bytes, length, position, &position, &check, xref))
        return debugError(bytes, length, position, @"Expecting integer");
    if (check != number)
        return debugError(
                bytes, length, position,
                @"Object number %d does not match indirect reference %d", check,
                number);

    if (!O2PDFScanIntegerIn(bytes, length, position, &position, &check, xref))
        return debugError(bytes, length, position, @"Expecting integer");
    if (check != generation)
        return debugError(
                bytes, length, position,
                @"Generation number %d does not match indirect reference %d",
                check, number);

    if (!O2PDFScanIdentifierIn(bytes, length, position, &position, &identifier,
                               xref))
        return debugError(bytes, length, position, @"Expecting obj identifier");
    if ([identifier identifier] != O2PDFIdentifier_obj)
        return debugError(bytes, length, position,
                          @"Expecting obj identifier, got %@", identifier);

    if (!O2PDFParseObject(bytes, length, position, &position, &object, xref))
        return debugError(bytes, length, position, @"Expecting object");

    if (object == NULL)
        return debugError(bytes, length, position,
                          @"Expecting object, got end of stream");

    if (!O2PDFScanIdentifierIn(bytes, length, position, &position, &identifier,
                               xref))
        return debugError(bytes, length, position, @"Expecting identifier");

    if ([identifier identifier] == O2PDFIdentifier_stream) {
        O2PDFDictionary *dictionary;
        O2PDFInteger streamLength = 0;

        if (![object checkForType: kO2PDFObjectTypeDictionary
                            value: &dictionary])
            return debugError(bytes, length, position,
                              @"Expecting dictionary for stream, got %@",
                              object);

        if (position < length && bytes[position] == CR)
            position++;
        if (position < length && bytes[position] == LF)
            position++;

        O2PDFInteger rest = length - position, end;
        BOOL sound = [dictionary getIntegerForKey: "Length" value: &streamLength] &&
                     streamLength >= 0 && streamLength <= rest &&
                     O2PDFScanIdentifierIn(bytes, length, position + streamLength,
                                           &end, &identifier, xref) &&
                     ([identifier identifier] == O2PDFIdentifier_endstream ||
                      ([identifier identifier] == O2PDFIdentifier_endobj &&
                       memmem(bytes + position, streamLength, "endstream", 9) == NULL));
        // Only endstream is missing: endobj is read again below.
        if (sound && [identifier identifier] == O2PDFIdentifier_endobj)
            end = position + streamLength;
        if (!sound) {
            // /Length is missing or wrong. The data then ends before the next endstream,
            // without the end-of-line marker that precedes it (ISO 32000-1 7.3.8).
            const char *found = memmem(bytes + position, rest, "endstream", 9);
            // Limits the work per document.
            if (xref != nil &&
                ![xref takeScannedBytes: found != NULL ? found - (bytes + position) : rest])
                return NO;
            if (found != NULL) {
                O2PDFInteger stop = found - bytes;
                end = stop + 9;
                if (stop > position && bytes[stop - 1] == LF)
                    stop--;
                if (stop > position && bytes[stop - 1] == CR)
                    stop--;
                streamLength = stop - position;
                sound = YES;
            } else {
                streamLength = MAX(0, MIN(streamLength, rest));
            }
        }

        object = [[[O2PDFStream alloc] initWithDictionary: dictionary
                                                     xref: xref
                                                    range: NSMakeRange(position, streamLength)]
                autorelease];

        // A file cut off inside the stream has nothing more to check.
        if (!sound) {
            *objectp = object;
            return YES;
        }
        position = end;

        if (!O2PDFScanIdentifierIn(bytes, length, position, &position,
                                   &identifier, xref))
            return debugError(bytes, length, position, @"Expecting identifier");
    }

    if ([identifier identifier] != O2PDFIdentifier_endobj)
        return debugError(bytes, length, position,
                          @"Expecting endobj identifier, got %@", identifier);

    *objectp = object;
    return YES;
}

static BOOL isWhiteSpace(char c) {
    return c == ' ' || c == CR || c == LF || c == FF || c == '\t' || c == '\0';
}

static BOOL isDelimiter(char c) {
    return c == '(' || c == ')' || c == '<' || c == '>' || c == '[' || c == ']' ||
           c == '{' || c == '}' || c == '/' || c == '%';
}

// Whether an EI operator is at position i.
static BOOL isEndImage(const char *bytes, unsigned length, O2PDFInteger i) {
    return i + 1 < length && bytes[i] == 'E' && bytes[i + 1] == 'I' &&
           (i + 2 == length || isWhiteSpace(bytes[i + 2]) || isDelimiter(bytes[i + 2]));
}

// The value of an inline image entry. The stack holds the keys and values written since BI.
static O2PDFObject *inlineImageValue(NSArray *stack, const char *shortKey,
                                     const char *key)
{
    for (NSUInteger i = [stack count]; i >= 2; i -= 2) {
        const char *name;

        if ([[stack objectAtIndex: i - 2] checkForType: kO2PDFObjectTypeName
                                                 value: &name] &&
            (strcmp(name, shortKey) == 0 || strcmp(name, key) == 0))
            return [stack objectAtIndex: i - 1];
    }
    return nil;
}

// 0 for a colour space that the image dictionary does not tell the size of.
static O2PDFInteger inlineImageComponents(O2PDFObject *colorSpace) {
    O2PDFArray *array;
    const char *name;

    if ([colorSpace checkForType: kO2PDFObjectTypeArray value: &array])
        return ([array getNameAtIndex: 0 value: &name] &&
                (strcmp(name, "I") == 0 || strcmp(name, "Indexed") == 0))
                       ? 1
                       : 0;
    if (![colorSpace checkForType: kO2PDFObjectTypeName value: &name])
        return 0;
    if (strcmp(name, "G") == 0 || strcmp(name, "DeviceGray") == 0 ||
        strcmp(name, "I") == 0 || strcmp(name, "Indexed") == 0)
        return 1;
    if (strcmp(name, "RGB") == 0 || strcmp(name, "DeviceRGB") == 0)
        return 3;
    if (strcmp(name, "CMYK") == 0 || strcmp(name, "DeviceCMYK") == 0)
        return 4;
    return 0;
}

// The length of the inline image data as its dictionary tells it, or -1 when it does not
// or when that many bytes are not there.
static O2PDFInteger inlineImageLength(NSArray *stack, O2PDFInteger available) {
    O2PDFInteger length, width, height, bits, components;
    O2PDFBoolean mask = NO;

    if ([inlineImageValue(stack, "L", "Length")
                checkForType: kO2PDFObjectTypeInteger
                       value: &length])
        return (length >= 0 && length <= available) ? length : -1;

    if (inlineImageValue(stack, "F", "Filter") != nil)
        return -1;
    [inlineImageValue(stack, "IM", "ImageMask")
            checkForType: kO2PDFObjectTypeBoolean
                   value: &mask];
    if (mask)
        bits = components = 1;
    else {
        components = inlineImageComponents(
                inlineImageValue(stack, "CS", "ColorSpace"));
        if (![inlineImageValue(stack, "BPC", "BitsPerComponent")
                    checkForType: kO2PDFObjectTypeInteger
                           value: &bits])
            return -1;
    }
    if (![inlineImageValue(stack, "W", "Width")
                checkForType: kO2PDFObjectTypeInteger
                       value: &width] ||
        ![inlineImageValue(stack, "H", "Height")
                checkForType: kO2PDFObjectTypeInteger
                       value: &height])
        return -1;
    // the bounds keep the products from overflowing, also where O2PDFInteger has 32 bits
    if (components == 0 || bits < 1 || bits > 16 || width < 1 ||
        width > (long long) available * 8 || height < 1)
        return -1;

    long long bytesPerRow = ((long long) width * components * bits + 7) / 8;

    return (height <= available / bytesPerRow) ? (O2PDFInteger) (height * bytesPerRow) : -1;
}

// Finds the EI that ends inline image data (PDF 32000-1 8.9.7). afterID is the position
// that follows ID, dataLength what inlineImageLength() gave.
static BOOL findInlineImageEnd(const char *bytes, unsigned length,
                               O2PDFInteger afterID, O2PDFInteger dataLength,
                               O2PDFInteger *end)
{
    // one white-space character separates ID from the data
    O2PDFInteger start = afterID;
    if (start < length && isWhiteSpace(bytes[start]))
        start++;

    if (dataLength >= 0) {
        O2PDFInteger i = start + dataLength;

        while (i < length && isWhiteSpace(bytes[i]))
            i++;
        if (isEndImage(bytes, length, i)) {
            *end = i;
            return YES;
        }
    }

    // Search for an EI after white space or the > that ends ASCII filtered data, then for any.
    for (int bare = 0; bare < 2; bare++)
        for (O2PDFInteger i = start; i < length; i++)
            if (isEndImage(bytes, length, i) && (bare || bytes[i - 1] == '>' || isWhiteSpace(bytes[i - 1]))) {
                *end = i;
                return YES;
            }
    return NO;
}

@implementation O2PDFScanner

+ (void) initialize {
    O2PDFScannerDumpStream = [[NSUserDefaults standardUserDefaults]
            boolForKey: @"O2PDFScannerDumpStream"];
}

- initWithContentStream: (O2PDFContentStream *) stream
          operatorTable: (O2PDFOperatorTable *) operatorTable
                   info: (void *) info
{
    _stack = [NSMutableArray new];
    _stream = [stream retain];
    _operatorTable = [operatorTable retain];
    _info = info;
    return self;
}

- (void) dealloc {
    [_stack release];
    [_stream release];
    [_operatorTable release];
    [super dealloc];
}

- (O2PDFContentStream *) contentStream {
    return _stream;
}

BOOL O2PDFScannerPopObject(O2PDFScanner *self, O2PDFObject **value) {
    id lastObject = [[[self->_stack lastObject] retain] autorelease];

    if (lastObject == nil)
        return NO;

    [self->_stack removeLastObject];

    *value = lastObject;
    return YES;
}

BOOL O2PDFScannerPopBoolean(O2PDFScanner *self, O2PDFBoolean *value) {
    if ([self->_stack count] == 0)
        return NO;

    BOOL result =
            [[self->_stack lastObject] checkForType: kO2PDFObjectTypeBoolean
                                              value: value];

    [self->_stack removeLastObject];

    return result;
}

BOOL O2PDFScannerPopInteger(O2PDFScanner *self, O2PDFInteger *value) {
    if ([self->_stack count] == 0)
        return NO;

    BOOL result =
            [[self->_stack lastObject] checkForType: kO2PDFObjectTypeInteger
                                              value: value];

    [self->_stack removeLastObject];

    return result;
}

BOOL O2PDFScannerPopNumber(O2PDFScanner *self, O2PDFReal *value) {
    if ([self->_stack count] == 0)
        return NO;

    BOOL result = [[self->_stack lastObject] checkForType: kO2PDFObjectTypeReal
                                                    value: value];

    [self->_stack removeLastObject];

    return result;
}

BOOL O2PDFScannerPopName(O2PDFScanner *self, const char **value) {
    id lastObject = [[[self->_stack lastObject] retain] autorelease];

    if (lastObject == nil)
        return NO;

    [self->_stack removeLastObject];

    return [lastObject checkForType: kO2PDFObjectTypeName value: value];
}

BOOL O2PDFScannerPopString(O2PDFScanner *self, O2PDFString **value) {
    id lastObject = [[[self->_stack lastObject] retain] autorelease];

    if (lastObject == nil)
        return NO;

    [self->_stack removeLastObject];

    return [lastObject checkForType: kO2PDFObjectTypeString value: value];
}

BOOL O2PDFScannerPopArray(O2PDFScanner *self, O2PDFArray **value) {
    id lastObject = [[[self->_stack lastObject] retain] autorelease];

    if (lastObject == nil)
        return NO;

    [self->_stack removeLastObject];

    return [lastObject checkForType: kO2PDFObjectTypeArray value: value];
}

BOOL O2PDFScannerPopDictionary(O2PDFScanner *self, O2PDFDictionary **value) {
    id lastObject = [[[self->_stack lastObject] retain] autorelease];

    if (lastObject == nil)
        return NO;

    [self->_stack removeLastObject];

    return [lastObject checkForType: kO2PDFObjectTypeDictionary value: value];
}

BOOL O2PDFScannerPopStream(O2PDFScanner *self, O2PDFStream **value) {
    id lastObject = [[[self->_stack lastObject] retain] autorelease];

    if (lastObject == nil)
        return NO;

    [self->_stack removeLastObject];

    return [lastObject checkForType: kO2PDFObjectTypeStream value: value];
}

NSData *O2PDFScannerInlineImageData(O2PDFScanner *self) {
    return [self->_streamData subdataWithRange: self->_imageRange];
}

- (BOOL) scanStream: (O2PDFStream *) stream {
    O2PDFxref *xref = [stream xref];
    NSData *data = [stream data];
    const char *bytes = [data bytes];
    unsigned length = [data length];

    _position = 0;

    if (O2PDFScannerDumpStream)
        NSLog(@"data[%lu]=%@", (unsigned long)[data length],
              [[[NSString alloc] initWithData: data
                                     encoding: NSISOLatin1StringEncoding]
                      autorelease]);

    // One pool for each operator and its operands, or a long page keeps them all.
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    BOOL result = YES;

    while (_position < length) {
        O2PDFObject *object;

        // A page is drawn any number of times: its contents are not counted.
        if (!O2PDFParseObjectIn(bytes, length, _position, &_position, &object,
                                xref, nil)) {
            result = NO;
            break;
        }

        if (object == NULL)
            break;

        if ([object objectTypeNoParsing] != O2PDFObjectType_identifier)
            [_stack addObject: object];
        else {
            const char *name = [(O2PDFObject_identifier *) object name];
            BOOL beginsImageData = strcmp(name, "ID") == 0;
            O2PDFInteger operatorEnd = _position;
            // read before the callback takes the operands
            O2PDFInteger dataLength =
                    beginsImageData ? inlineImageLength(_stack, length - operatorEnd) : -1;
            O2PDFOperatorCallback callback =
                    [_operatorTable callbackForName: name];
            // Image data is not tokens: find where it ends before the callback asks for it.
            O2PDFInteger imageEnd = 0;
            BOOL imageEnds = beginsImageData &&
                    findInlineImageEnd(bytes, length, operatorEnd, dataLength, &imageEnd);

            _streamData = data;
            _imageRange = NSMakeRange(0, 0);
            if (imageEnds) {
                // one white-space character separates ID from the data
                O2PDFInteger start = operatorEnd;
                if (start < imageEnd && isWhiteSpace(bytes[start]))
                    start++;
                _imageRange = NSMakeRange(start, imageEnd - start);
            }

            // Only operators with a registered callback invoke anything (the
            // CGPDFScannerScan documentation); one without is passed over, and
            // its operands are dropped below with the others.
            if (callback != NULL)
                callback(self, _info);
            // The operands written before an operator are that operator's
            // (PDF 32000-1 7.8.2), so whatever its callback left unpopped does
            // not carry over to the next operator.
            [_stack removeAllObjects];
            if (beginsImageData) {
                if (!imageEnds) {
                    result = NO;
                    break;
                }
                _position = imageEnd;
            }
            [pool drain];
            pool = [[NSAutoreleasePool alloc] init];
        }
    }

    [pool drain];
    return result;
}

- (BOOL) scan {
    BOOL result = YES;
    NSArray *streams = [_stream streams];
    int count = [streams count];

    for (_currentStream = 0; (_currentStream < count) && result;
         _currentStream++) {
        O2PDFObject *object = [streams objectAtIndex: _currentStream];
        O2PDFStream *scan;

        if (![object checkForType: kO2PDFObjectTypeStream value: &scan])
            return NO;

        if (![self scanStream: scan])
            return NO;
    }

    return result;
}

@end
