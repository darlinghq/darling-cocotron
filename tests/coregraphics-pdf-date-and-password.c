// CFLAGS: -DDARLING=1 -framework CoreFoundation -framework CoreGraphics
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

// CGPDFStringCopyDate on the date format of ISO 32000-1 section 7.9.4, and CGPDFDocumentUnlockWithPassword.
// The rows outside DARLING are what macOS 26.7.3 gives, also where neither that standard nor Apple's
// documentation says; rows under DARLING are deliberately different there, or were not measured.
// A date without a counted zone is UT on that Mac also with the system zone set to America/New_York (measured for some of
// these forms, assumed for the others). Darling builds need -DDARLING=1. The expected dates are seconds since
// 2001-01-01 00:00:00 UT.
// The encrypted document is that of coregraphics-pdf-encryption.c (user password "secret").
// Exits non-zero on failure.

static int failures;
#define CHECK(c, what) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, what); failures++; } } while (0)

struct dateCase {
    const char *string; // as written in the file
    int valid;
    double expected;
};

static const struct dateCase dates[] = {
    {"(D:20240315132435Z)", 1, 732201875},
    {"(D:20240315132435+00'00')", 1, 732201875},
    {"(D:20240315152435+02'00')", 1, 732201875},
    {"(D:20240315075435-05'30')", 1, 732201875},
    {"(D:20240315152435+02')", 1, 732201875},
    {"(D:20240315132435Z00'00')", 1, 732201875},
    {"(D:19991231235959Z)", 1, -31622401},
    {"(20240315132435Z)", 1, 732201875},
    {"(D:20240315132435Zjunk)", 1, 732201875},
    {"(D:20240315132435Z01'00')", 1, 732201875},
    {"(D:20240315132435+01'00'x)", 1, 732198275},
    {"(D:20240315132435+01'00'0000000000000000000000000000000000000000000000000000000000000000)", 1, 732198275},
    {"()", 0, 0},
    {"(D:)", 0, 0},
    {"(D:202)", 0, 0},
    {"(d:20240315)", 0, 0},
    {"( D:2024)", 0, 0},
    {"(March 15, 2024)", 0, 0},
    {"<FEFF0044003A0032003000320034>", 0, 0},
    // no zone, or one that is ignored
    {"(D:20240315132435)", 1, 732201875},
    {"(D:202403151324)", 1, 732201840},
    {"(D:2024031513)", 1, 732200400},
    {"(D:20240315)", 1, 732153600},
    {"(D:202403)", 1, 730944000},
    {"(D:2024)", 1, 725760000},
    {"(D:20240229)", 1, 730857600},
    {"(2024)", 1, 725760000},
    {"(2024-03-15)", 1, 725760000},
    {"(D:20241)", 1, 725760000},
    {"(D:2024031)", 1, 730944000},
    {"(D:2024 )", 1, 725760000},
    {"<443A3230323400>", 1, 725760000},
    {"<443A323032340078>", 1, 725760000},
    {"(D:20240315Z)", 1, 732153600},
    {"(D:20240315+01'00')", 1, 732153600},
    {"(D:2024031513+01'00')", 1, 732200400},
    {"(D:20240315132435z)", 1, 732201875},
    {"(D:20240315132435x)", 1, 732201875},
    {"(D:20240315132435.5)", 1, 732201875},
    {"(D:20240315132435+)", 1, 732201875},
    {"(D:20240315132435-)", 1, 732201875},
    {"(D:20240315132435+0200)", 1, 732201875},
    {"(D:20240315132435+24'00')", 1, 732201875},
    {"(D:20240315132435+01'60')", 1, 732201875},
    {"(D:20241301)", 1, 757382400},
    {"(D:20240001)", 1, 723081600},
    {"(D:20240100)", 1, 725673600},
    {"(D:20240431)", 1, 736214400},
    {"(D:20230229)", 1, 699321600},
    {"(D:2024031524)", 1, 732240000},
    {"(D:202403151360)", 1, 732204000},
    {"(D:20240315132460)", 1, 732201900},
    {"(D:20240715132435)", 1, 742742675},
    {"(D:20240315132435+02'00x)", 1, 732201875},
    {"(D:20240315132435+02x)", 1, 732201875},
    {"(D:20240315132435+02'60')", 1, 732201875},
    {"(D:20240315132435 +02'00')", 1, 732201875},
    // HH' counts when no two digits follow
    {"(D:20240315132435+02'x)", 1, 732194675},
    {"(D:20240315132435+02'0)", 1, 732194675},
    // far out of range
    {"(D:20249901)", 1, 983404800},
    {"(D:20240199)", 1, 734227200},
    {"(D:2024019999)", 1, 734583600},
    {"(D:202401019999)", 1, 726122340},
    {"(D:20240101999999)", 1, 726122439},
    {"(D:99999999)", 1, 252658483200.0},
    // Julian before 1582-10-15: 4 October and 15 October are one day apart
    {"(D:15000101)", 1, -15809299200.0},
    {"(D:0001)", 1, -63114076800.0},
    {"(D:0000)", 1, -63145699200.0},
    {"(D:15821004000000Z)", 1, -13197686400.0},
    {"(D:15821010000000Z)", 1, -13197168000.0},
    {"(D:15821015000000Z)", 1, -13197600000.0},
    // a zone without its last apostrophe, or after a time without seconds, is ignored
    {"(D:20240315152435+02'00)", 1, 732209075},
    {"(D:20240315152435+02)", 1, 732209075},
    {"(D:199812231952-08'00)", 1, -63864480}, // the example of the standard
    {"(D:202403151324+01'00')", 1, 732201840},
    {"(D:2024031515+02'00')", 1, 732207600},
    {"(D:20240315152435+02'')", 1, 732201875},
};

enum { dateCount = sizeof(dates) / sizeof(dates[0]) };

static void append(CFMutableDataRef data, const char *format, ...) {
    char buffer[1024];
    va_list arguments;
    va_start(arguments, format);
    int length = vsnprintf(buffer, sizeof(buffer), format, arguments);
    va_end(arguments);
    CFDataAppendBytes(data, (const UInt8 *)buffer, length);
}

// Object 4 is the information dictionary with the date strings, object 5 the encryption dictionary.
static CGPDFDocumentRef createDocument(int encrypted) {
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CFIndex offsets[5];
    int count = encrypted ? 5 : 4;
    append(data, "%%PDF-1.4\n");
    offsets[0] = CFDataGetLength(data);
    append(data, "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n");
    offsets[1] = CFDataGetLength(data);
    append(data, "2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n");
    offsets[2] = CFDataGetLength(data);
    append(data, "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>\nendobj\n");
    offsets[3] = CFDataGetLength(data);
    append(data, "4 0 obj\n<<\n");
    // an encrypted file would need its strings encrypted
    for (int i = 0; !encrypted && i < dateCount; i++)
        append(data, "/D%d %s\n", i, dates[i].string);
    // the title "Unlocked content", encrypted with the user password "secret"
    if (encrypted)
        append(data, "/Title <BC5778080434FFAF8FA00AD59987E5DF>\n");
    append(data, ">>\nendobj\n");
    if (encrypted) {
        offsets[4] = CFDataGetLength(data);
        append(data, "5 0 obj\n<< /Filter /Standard /V 1 /R 2 /P -4\n"
                     "/O <92FE0F4454AD4C9644693F33C07CB54F587DCE1E2682FE9ECEA6107A1EF630DD>\n"
                     "/U <A2D98DD93474875EC95C60445C51FE1DF35FFAAC7DA1BACA629058B1C08A8E39> >>\nendobj\n");
    }
    CFIndex xref = CFDataGetLength(data);
    append(data, "xref\n0 %d\n0000000000 65535 f \n", count + 1);
    for (int i = 0; i < count; i++)
        append(data, "%010ld 00000 n \n", (long)offsets[i]);
    append(data, "trailer\n<< /Size %d /Root 1 0 R /Info 4 0 R", count + 1);
    if (encrypted)
        append(data, " /Encrypt 5 0 R /ID [<000102030405060708090A0B0C0D0E0F> <000102030405060708090A0B0C0D0E0F>]");
    append(data, " >>\nstartxref\n%ld\n%%%%EOF\n", (long)xref);

    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    CFRelease(data);
    return document;
}

int main(void) {
    CGPDFDocumentRef plain = createDocument(0);
    CGPDFDocumentRef locked = createDocument(1);
    if (plain == NULL || locked == NULL) {
        printf("FAIL: a document did not open\n");
        return 1;
    }

    CGPDFDictionaryRef info = CGPDFDocumentGetInfo(plain);
    for (int i = 0; i < dateCount; i++) {
        char key[8];
        snprintf(key, sizeof(key), "D%d", i);
        CGPDFStringRef string = NULL;
        if (info == NULL || !CGPDFDictionaryGetString(info, key, &string)) {
            CHECK(0, dates[i].string);
            continue;
        }
        CFDateRef date = CGPDFStringCopyDate(string);
        CHECK((date != NULL) == dates[i].valid, dates[i].string);
        if (date != NULL) {
            CHECK(!dates[i].valid || CFDateGetAbsoluteTime(date) == dates[i].expected, dates[i].string);
            CFRelease(date);
        }
    }

    CHECK(!CGPDFDocumentUnlockWithPassword(locked, ""), "the empty password unlocked");
    CHECK(!CGPDFDocumentUnlockWithPassword(locked, "wrong"), "a wrong password unlocked");
    CHECK(!CGPDFDocumentIsUnlocked(locked), "unlocked after wrong passwords");
#ifdef DARLING
    CHECK(!CGPDFDocumentUnlockWithPassword(locked, NULL), "NULL password"); // crashes on macOS
    CHECK(!CGPDFDocumentUnlockWithPassword(NULL, ""), "NULL document");
    CHECK(CGPDFStringCopyDate(NULL) == NULL, "NULL string");
#endif
    CHECK(CGPDFDocumentUnlockWithPassword(locked, "secret"), "the user password did not unlock");
    CHECK(CGPDFDocumentIsUnlocked(locked), "locked after the user password");
    CHECK(CGPDFDocumentGetNumberOfPages(locked) == 1, "the unlocked document has no page");
    CGPDFStringRef encryptedTitle = NULL;
    CGPDFDictionaryRef lockedInfo = CGPDFDocumentGetInfo(locked);
    CHECK(lockedInfo != NULL && CGPDFDictionaryGetString(lockedInfo, "Title", &encryptedTitle), "no title after unlocking");
    CFStringRef title = encryptedTitle != NULL ? CGPDFStringCopyTextString(encryptedTitle) : NULL;
    CHECK(title != NULL && CFEqual(title, CFSTR("Unlocked content")), "the title is not the decrypted one");
    if (title != NULL)
        CFRelease(title);
    // on macOS a wrong password locks an unlocked document again
    CHECK(!CGPDFDocumentUnlockWithPassword(locked, "wrong"), "a wrong password was accepted afterwards");
    CHECK(!CGPDFDocumentIsUnlocked(locked), "unlocked after a last wrong password");
    CHECK(CGPDFDocumentUnlockWithPassword(plain, ""), "an unencrypted document is locked");
    CHECK(CGPDFDocumentUnlockWithPassword(plain, "secret"), "an unencrypted document refused a password");
    CHECK(CGPDFDocumentUnlockWithPassword(plain, NULL), "an unencrypted document is locked for NULL");

    CGPDFDocumentRelease(locked);
    CGPDFDocumentRelease(plain);
    if (failures)
        return 1;
    puts("PDF dates and unlocking passed");
    return 0;
}
