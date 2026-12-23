#import <CoreGraphics/CGPDFString.h>
#import <Onyx2D/O2PDFString.h>
#include <CoreFoundation/CFCalendar.h>
#include <stdlib.h>

// The documentation gives NULL (and a length of 0) for a NULL string. The pointer is the string's own
// storage, not a copy made for the caller, and is not NUL-terminated.
//
// GUESS: how long the pointer stays valid. O2PDFString may keep no copy: a literal string without
// escapes read from a content stream points into the decoded data of that stream, so the pointer
// depends on the stream and its document staying alive; the documentation gives no lifetime.
size_t CGPDFStringGetLength(CGPDFStringRef string) {
    return string ? O2PDFStringGetLength((O2PDFStringRef)string) : 0;
}

const unsigned char *CGPDFStringGetBytePtr(CGPDFStringRef string) {
    return string ? O2PDFStringGetBytePtr((O2PDFStringRef)string) : NULL;
}

CFStringRef CGPDFStringCopyTextString(CGPDFStringRef string) {
    NSCParameterAssert(string != NULL);
    O2PDFString *pdfString = (O2PDFString *)string;
    const unsigned char *bytes = [pdfString bytes];
    size_t length = [pdfString length];
    if (!length) return CFStringCreateWithCharacters(NULL, NULL, 0);
    UniChar *characters = malloc(length * sizeof(UniChar));
    if (!characters) return NULL;
    size_t count = 0;
    bool valid = true;
    if (length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
        bool needsLowSurrogate = false;
        valid = (length % 2) == 0;
        for (size_t i = 2; valid && i + 1 < length; i += 2) {
            UniChar character = ((UniChar)bytes[i] << 8) | bytes[i + 1];
            bool lowSurrogate = CFStringIsSurrogateLowCharacter(character);
            if (needsLowSurrogate != lowSurrogate) {
                valid = false;
                break;
            }
            needsLowSurrogate = CFStringIsSurrogateHighCharacter(character);
            characters[count++] = character;
        }
        valid = valid && !needsLowSurrogate;
    } else {
        // PDF 1.7 Appendix D.2; 0x8A's Unicode value is corrected by ISO errata.
        static const UniChar accents[] = {0x02D8, 0x02C7, 0x02C6, 0x02D9, 0x02DD, 0x02DB, 0x02DA, 0x02DC};
        static const UniChar symbols[] = {
            0x2022, 0x2020, 0x2021, 0x2026, 0x2014, 0x2013, 0x0192, 0x2044,
            0x2039, 0x203A, 0x2212, 0x2030, 0x201E, 0x201C, 0x201D, 0x2018,
            0x2019, 0x201A, 0x2122, 0xFB01, 0xFB02, 0x0141, 0x0152, 0x0160,
            0x0178, 0x017D, 0x0131, 0x0142, 0x0153, 0x0161, 0x017E
        };
        for (size_t i = 0; i < length; i++) {
            unsigned char byte = bytes[i];
            if ((byte < 0x18 && byte != 0x09 && byte != 0x0A && byte != 0x0D) ||
                byte == 0x7F || byte == 0x9F || byte == 0xAD) {
                valid = false;
                break;
            }
            if (byte >= 0x18 && byte <= 0x1F) characters[count++] = accents[byte - 0x18];
            else if (byte >= 0x80 && byte <= 0x9E) characters[count++] = symbols[byte - 0x80];
            else characters[count++] = byte == 0xA0 ? 0x20AC : byte;
        }
    }
    CFStringRef result = valid ? CFStringCreateWithCharacters(NULL, characters, count) : NULL;
    free(characters);
    return result;
}

// The number of the two decimal digits at text[*at]; *at moves past them.
static bool dateField(const unsigned char *text, size_t length, size_t *at, int *value) {
    size_t i = *at;
    if (length - i < 2 || text[i] < '0' || text[i] > '9' || text[i + 1] < '0' || text[i + 1] > '9')
        return false;
    *value = (text[i] - '0') * 10 + text[i + 1] - '0';
    *at = i + 2;
    return true;
}

// The seconds that HH, HH', HH'mm' or HH'mm after a + or - stand for, else 0. HH and HH'mm count only at the
// end of the string. HH' also counts when what follows it is not two digits ("+02'x", "+02'0"), as on macOS.
static int zoneSeconds(const unsigned char *text, size_t length, size_t at) {
    int hours, minutes = 0;
    if (!dateField(text, length, &at, &hours))
        return 0;
    if (at < length) {
        if (text[at++] != '\'')
            return 0;
        if (dateField(text, length, &at, &minutes) && at < length && text[at] != '\'')
            return 0;
    }
    return hours > 23 || minutes > 59 ? 0 : (hours * 60 + minutes) * 60;
}

// The date format of PDF (ISO 32000-1 section 7.9.4), D:YYYYMMDDHHmmSSOHH'mm: month and day default to 1, the
// rest to 0, and without a UT relation O the time is UT.
//
// QUIRK: macOS reads it leniently. The bytes are read as they are (UTF-16 gives NULL); D: may be missing; only
// the year is required; reading stops at the first field that is not two digits, and whatever follows is ignored;
// a value out of range carries over (month 13 is the next January, month 99 is eight years on); dates before
// 1582-10-15 are Julian; Z, and a zone that is not as above, do not move the time; a date without a counted zone
// is UT also where the system zone is not. Evidence: black-box observation through the public API on macOS 26.7.3
// (tier 2). Test: tests/coregraphics-pdf-date-and-password.c
//
// Unlike macOS, a zone also counts after a time without seconds (the standard's own example has none), and as HH
// or HH'mm at the end of the string; macOS 26.7.3 ignores it there (it does read HH' after seconds).
// GUESS: NULL for a NULL string.
CFDateRef CGPDFStringCopyDate(CGPDFStringRef string) {
    if (string == NULL)
        return NULL;
    const unsigned char *text = CGPDFStringGetBytePtr(string);
    size_t length = CGPDFStringGetLength(string);
    size_t at = length >= 2 && text[0] == 'D' && text[1] == ':' ? 2 : 0;
    int century, year;
    if (!dateField(text, length, &at, &century) || !dateField(text, length, &at, &year))
        return NULL;
    // month, day, hour, minute, second
    int field[] = {1, 1, 0, 0, 0};
    int fields = 0;
    while (fields < 5 && dateField(text, length, &at, &field[fields]))
        fields++;

    int offset = 0;
    // without minutes there is no zone, as on macOS
    if (fields >= 4 && at < length && (text[at] == '+' || text[at] == '-'))
        offset = text[at] == '-' ? -zoneSeconds(text, length, at + 1) : zoneSeconds(text, length, at + 1);

    // Lenient, and Julian before the Gregorian reform, unlike CFGregorianDate.
    CFCalendarRef calendar = CFCalendarCreateWithIdentifier(NULL, kCFGregorianCalendar);
    if (calendar == NULL)
        return NULL;
    CFTimeZoneRef universal = CFTimeZoneCreateWithTimeIntervalFromGMT(NULL, 0);
    CFCalendarSetTimeZone(calendar, universal);
    CFRelease(universal);
    CFAbsoluteTime time;
    bool composed = CFCalendarComposeAbsoluteTime(calendar, &time, "yMdHms", century * 100 + year, field[0],
                                                  field[1], field[2], field[3], field[4]);
    CFRelease(calendar);
    // + means that the local time is later than UT.
    return composed ? CFDateCreate(NULL, time - offset) : NULL;
}
