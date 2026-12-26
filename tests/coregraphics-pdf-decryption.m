/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Reading documents encrypted with the standard security handler (ISO 32000-1
 * 7.6, ISO 32000-2 7.6 for revisions 5 and 6): the passwords, the permissions,
 * and strings, streams and object streams once unlocked. What a wrong password
 * does, and that the owner password gives every permission, was observed
 * through the public API on macOS 26.7.3 and 10.14.4, which agree with every
 * check here but one: there the metadata stream of aes-128-clearmeta, which the
 * file declares and stores unencrypted (EncryptMetadata false), comes back 16
 * bytes short, decrypted anyway. ISO 32000-1 7.6.3.2 says to leave it alone.
 */
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>
#include "coregraphics-pdf-decryption-files.h"

static int failures;

#define CHECK(condition, ...) \
	do { \
		if (!(condition)) { \
			printf("FAIL %s: ", name); \
			printf(__VA_ARGS__); \
			printf("\n"); \
			failures++; \
		} \
	} while (0)

static CGPDFDocumentRef openDocument(const char *name)
{
	for (size_t i = 0; i < sizeof(pdfFiles) / sizeof(pdfFiles[0]); i++) {
		if (strcmp(pdfFiles[i].name, name) != 0)
			continue;
		NSData *data = [[NSData alloc] initWithBase64EncodedString:@(pdfFiles[i].base64) options:0];
		CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
		CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
		CGDataProviderRelease(provider);
		return document;
	}
	return NULL;
}

static NSString *infoString(CGPDFDocumentRef document, const char *key)
{
	CGPDFDictionaryRef info = CGPDFDocumentGetInfo(document);
	CGPDFStringRef string;

	if (info == NULL || !CGPDFDictionaryGetString(info, key, &string))
		return nil;
	return [(NSString *)CGPDFStringCopyTextString(string) autorelease];
}

/* The alpha of a pixel inside the square the page's content stream fills. */
static int drawnAlpha(CGPDFPageRef page)
{
	static unsigned char pixels[100 * 100 * 4];
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(pixels, 100, 100, 8, 400, space, kCGImageAlphaPremultipliedLast);

	memset(pixels, 0, sizeof(pixels));
	CGContextDrawPDFPage(context, page);
	CGContextRelease(context);
	CGColorSpaceRelease(space);
	return pixels[(99 - 20) * 400 + 20 * 4 + 3];
}

static void checkLocked(const char *name, CGPDFDocumentRef document)
{
	CHECK(CGPDFDocumentIsEncrypted(document), "not encrypted");
	CHECK(!CGPDFDocumentIsUnlocked(document), "unlocked");
	CHECK(!CGPDFDocumentAllowsCopying(document), "locked document allows copying");
	CHECK(!CGPDFDocumentAllowsPrinting(document), "locked document allows printing");
	CHECK(CGPDFDocumentGetPage(document, 1) == NULL, "locked document gives a page");
}

static void checkContent(const char *name, CGPDFDocumentRef document)
{
	CGPDFPageRef page = CGPDFDocumentGetPage(document, 1);
	CGPDFStreamRef stream = NULL;
	CGPDFDataFormat format;

	CHECK(CGPDFDocumentIsUnlocked(document), "locked");
	CHECK(CGPDFDocumentGetNumberOfPages(document) == 1, "%zu pages", CGPDFDocumentGetNumberOfPages(document));
	CHECK(page != NULL && drawnAlpha(page) == 255, "page does not draw");
	CHECK([infoString(document, "Title") isEqual:@"Secret Title"], "title %s", [infoString(document, "Title") UTF8String]);
	CHECK([infoString(document, "Author") isEqual:@"Darling"], "author");
	CHECK([infoString(document, "Keywords") isEqual:@"a(b)c"], "keywords");

	NSData *metadata = nil;
	if (CGPDFDictionaryGetStream(CGPDFDocumentGetCatalog(document), "Metadata", &stream))
		metadata = [(NSData *)CGPDFStreamCopyData(stream, &format) autorelease];
	NSString *text = [[[NSString alloc] initWithData:metadata encoding:NSUTF8StringEncoding] autorelease];
	NSString *expected = strstr(name, "-identity") != NULL ? @"darling-identity-metadata" : @"darling-test-metadata";
	CHECK(text != nil && [text rangeOfString:expected].location != NSNotFound, "metadata %lu bytes",
		(unsigned long)[metadata length]);
}

static const char *password(const char *name)
{
	if (strcmp(name, "latin1") == 0)
		return "p\xe4ssw\xf6rd";
	if (strcmp(name, "utf8-256") == 0)
		return "p\xc3\xa4ssw\xc3\xb6rd";
	return "user";
}

/* A one page document whose trailer names object 3 as its encryption dictionary. */
static CGPDFDocumentRef damagedDocument(NSString *encrypt)
{
	NSArray *objects = @[@"<< /Type /Catalog /Pages 2 0 R >>", @"<< /Type /Pages /Kids [] /Count 0 >>", encrypt];
	NSMutableString *text = [NSMutableString stringWithString:@"%PDF-1.7\n"];
	NSMutableString *table = [NSMutableString stringWithString:@"xref\n0 4\n0000000000 65535 f \n"];

	for (NSUInteger i = 0; i < [objects count]; i++) {
		[table appendFormat:@"%010lu 00000 n \n", (unsigned long)[text length]];
		[text appendFormat:@"%lu 0 obj\n%@\nendobj\n", (unsigned long)i + 1, objects[i]];
	}
	NSUInteger offset = [text length];
	[text appendFormat:@"%@trailer\n<< /Size 4 /Root 1 0 R /Encrypt 3 0 R /ID [<00> <00>] >>\nstartxref\n%lu\n%%%%EOF\n",
		table, (unsigned long)offset];
	NSData *data = [text dataUsingEncoding:NSASCIIStringEncoding];
	CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
	CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
	CGDataProviderRelease(provider);
	return document;
}

static NSString *hexString(int bytes)
{
	NSMutableString *string = [NSMutableString stringWithString:@"<"];
	for (int i = 0; i < bytes; i++)
		[string appendString:@"5a"];
	[string appendString:@">"];
	return string;
}

/* A stream of the given length in place of the metadata of the AES-256 document, appended as an update. */
static void checkStreamLength(int length)
{
	const char *name = "aes-256";
	NSData *original = nil;
	for (size_t i = 0; i < sizeof(pdfFiles) / sizeof(pdfFiles[0]); i++)
		if (strcmp(pdfFiles[i].name, name) == 0)
			original = [[[NSData alloc] initWithBase64EncodedString:@(pdfFiles[i].base64) options:0] autorelease];
	NSString *text = [[[NSString alloc] initWithData:original encoding:NSISOLatin1StringEncoding] autorelease];
	NSRange trailer = [text rangeOfString:@"trailer" options:NSBackwardsSearch];
	NSRange start = [text rangeOfString:@"startxref" options:NSBackwardsSearch];
	NSRange metadata = [text rangeOfString:@"/Metadata "];
	int number = [[text substringFromIndex:NSMaxRange(metadata)] intValue];
	long previous = [[[text substringFromIndex:NSMaxRange(start)]
		stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] integerValue];
	NSString *dictionary = [text substringWithRange:NSMakeRange(trailer.location, start.location - trailer.location)];
	NSRange open = [dictionary rangeOfString:@"<<"];
	dictionary = [dictionary stringByReplacingCharactersInRange:open
		withString:[NSString stringWithFormat:@"<< /Prev %ld", previous]];

	NSMutableString *update = [NSMutableString stringWithString:text];
	NSUInteger object = [update length];
	[update appendFormat:@"%d 0 obj\n<< /Length %d >>\nstream\n", number, length];
	for (int i = 0; i < length; i++)
		[update appendString:@"A"];
	[update appendString:@"\nendstream\nendobj\n"];
	NSUInteger table = [update length];
	[update appendFormat:@"xref\n%d 1\n%010lu 00000 n \n%@startxref\n%lu\n%%%%EOF\n", number,
		(unsigned long)object, dictionary, (unsigned long)table];

	NSData *data = [update dataUsingEncoding:NSISOLatin1StringEncoding];
	CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
	CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
	CGPDFStreamRef stream = NULL;
	CGPDFDataFormat format;
	CGDataProviderRelease(provider);
	CHECK(CGPDFDocumentUnlockWithPassword(document, "user"), "stream of %d bytes: locked", length);
	CHECK(CGPDFDictionaryGetStream(CGPDFDocumentGetCatalog(document), "Metadata", &stream), "stream of %d bytes", length);
	if (stream != NULL) {
		NSData *plain = [(NSData *)CGPDFStreamCopyData(stream, &format) autorelease];
		/* The first 16 bytes are the initialisation vector and the data comes in whole blocks. */
		CHECK([plain length] <= (NSUInteger)(length < 32 ? 0 : length - 16), "stream of %d bytes gives %lu", length,
			(unsigned long)[plain length]);
	}
	CGPDFDocumentRelease(document);
}

/* Damaged encryption dictionaries leave the document locked, whatever is asked of it. */
static void checkDamaged(void)
{
	const char *name = "damaged";
	NSString *good = hexString(48), *key = hexString(32);
	NSString *aes = @"/Filter /Standard /V 5 /R 6 /P -4 /StmF /StdCF /StrF /StdCF /CF << /StdCF << /CFM /AESV3 >> >>";
	NSString *old = @"/Filter /Standard /R 3 /P -4";
	NSMutableArray *cases = [NSMutableArray array];

	for (int n = 0; n <= 47; n += 47) {
		[cases addObject:[NSString stringWithFormat:@"<< %@ /O %@ /U %@ /OE %@ /UE %@ >>", aes, hexString(n), good, key, key]];
		[cases addObject:[NSString stringWithFormat:@"<< %@ /O %@ /U %@ /OE %@ /UE %@ >>", aes, good, hexString(n), key, key]];
	}
	[cases addObject:[NSString stringWithFormat:@"<< %@ /O %@ /U %@ /OE %@ /UE %@ >>", aes, good, good, hexString(31), key]];
	[cases addObject:[NSString stringWithFormat:@"<< %@ /O %@ /U %@ /OE %@ /UE %@ >>", aes, good, good, key, hexString(0)]];
	[cases addObject:[NSString stringWithFormat:@"<< %@ /O %@ /U %@ /OE %@ /UE %@ >>", aes, good, good, key, key]];
	static const int lengths[] = {0, 7, 256, -40, -7, 128};
	for (size_t i = 0; i < sizeof(lengths) / sizeof(lengths[0]); i++)
		[cases addObject:[NSString stringWithFormat:@"<< %@ /V 2 /Length %d /O %@ /U %@ >>", old, lengths[i], key, key]];
	[cases addObject:[NSString stringWithFormat:@"<< %@ /V 2 /Length 128 /O %@ /U %@ >>", old, hexString(31), key]];
	[cases addObject:[NSString stringWithFormat:@"<< %@ /V 2 /Length 128 /O %@ /U %@ >>", old, key, hexString(0)]];
	/* The dictionary, or an entry of it, is the dictionary's own object. */
	[cases addObject:@"3 0 R"];
	[cases addObject:@"<< /Filter 3 0 R /V 3 0 R >>"];
	[cases addObject:[NSString stringWithFormat:@"<< %@ /O 3 0 R /U 3 0 R /OE 3 0 R /UE 3 0 R >>", aes]];
	[cases addObject:[NSString stringWithFormat:@"<< /Filter /Standard /V 4 /R 4 /P -4 /CF 3 0 R /StmF /StdCF /Length 3 0 R /O %@ /U %@ >>", key, key]];

	for (NSUInteger i = 0; i < [cases count]; i++) {
		CGPDFDocumentRef document = damagedDocument(cases[i]);
		CHECK(document != NULL, "damaged %lu does not open", (unsigned long)i);
		if (document == NULL)
			continue;
		/* A dictionary that is only a reference to itself is no dictionary: nothing to decrypt, and no crash. */
		if (!CGPDFDocumentIsEncrypted(document) && [cases[i] isEqual:@"3 0 R"]) {
			CGPDFDocumentUnlockWithPassword(document, "user");
			CGPDFDocumentRelease(document);
			continue;
		}
		CHECK(!CGPDFDocumentUnlockWithPassword(document, "user"), "damaged %lu unlocks", (unsigned long)i);
		CHECK(!CGPDFDocumentUnlockWithPassword(document, ""), "damaged %lu unlocks", (unsigned long)i);
		CHECK(CGPDFDocumentGetPage(document, 1) == NULL, "damaged %lu gives a page", (unsigned long)i);
		CGPDFDocumentRelease(document);
	}

	static const int streams[] = {0, 15, 16, 17, 31, 32, 48};
	for (size_t i = 0; i < sizeof(streams) / sizeof(streams[0]); i++)
		checkStreamLength(streams[i]);
}

int main(void)
{
	/* The permissions the user password of each file gives. */
	static const struct { const char *name; bool copy, print; } files[] = {
		{ "rc4-40", false, false },
		{ "rc4-128", true, false },
		{ "rc4-v4", false, true },
		{ "aes-128-clearmeta", true, true },
		{ "aes-128-objstm", true, true },
		{ "aes-128-identity", false, true },
		{ "aes-256", false, false },
		{ "aes-256-r5", true, true },
		{ "aes-256-objstm", true, true },
		{ "aes-256-clearmeta", true, true },
		{ "aes-256-identity", false, false },
		{ "latin1", true, true },
		{ "utf8-256", true, true },
	};

	@autoreleasepool {
		for (size_t i = 0; i < sizeof(files) / sizeof(files[0]); i++) {
			const char *name = files[i].name;
			CGPDFDocumentRef document = openDocument(name);

			CHECK(document != NULL, "does not open");
			if (document == NULL)
				continue;
			checkLocked(name, document);
			CHECK(!CGPDFDocumentUnlockWithPassword(document, ""), "empty password unlocks");
			CHECK(!CGPDFDocumentUnlockWithPassword(document, "wrong"), "wrong password unlocks");
			checkLocked(name, document);

			CHECK(CGPDFDocumentUnlockWithPassword(document, password(name)), "user password refused");
			checkContent(name, document);
			CHECK(CGPDFDocumentAllowsCopying(document) == files[i].copy, "user copy permission");
			CHECK(CGPDFDocumentAllowsPrinting(document) == files[i].print, "user print permission");

			/* A wrong password locks the document again. */
			CHECK(!CGPDFDocumentUnlockWithPassword(document, "wrong"), "wrong password unlocks");
			checkLocked(name, document);

			CHECK(CGPDFDocumentUnlockWithPassword(document, "owner"), "owner password refused");
			checkContent(name, document);
			CHECK(CGPDFDocumentAllowsCopying(document) && CGPDFDocumentAllowsPrinting(document), "owner permissions");
			CGPDFDocumentRelease(document);

			/* The owner password first. */
			document = openDocument(name);
			CHECK(CGPDFDocumentUnlockWithPassword(document, "owner"), "owner password refused at once");
			checkContent(name, document);
			CGPDFDocumentRelease(document);
		}

		/* An empty user password opens the document, with the user's permissions. */
		static const struct { const char *name; bool copy, print; } open[] = {
			{ "empty-user", false, false },
			{ "empty-user-256", false, true },
		};
		const char *name;
		CGPDFDocumentRef document;
		for (size_t i = 0; i < sizeof(open) / sizeof(open[0]); i++) {
			name = open[i].name;
			document = openDocument(name);
			CHECK(CGPDFDocumentIsEncrypted(document), "not encrypted");
			checkContent(name, document);
			CHECK(CGPDFDocumentAllowsCopying(document) == open[i].copy, "copy permission");
			CHECK(CGPDFDocumentAllowsPrinting(document) == open[i].print, "print permission");
			CHECK(CGPDFDocumentUnlockWithPassword(document, ""), "empty password refused");
			CHECK(CGPDFDocumentUnlockWithPassword(document, "owner"), "owner password refused");
			CHECK(CGPDFDocumentAllowsCopying(document) && CGPDFDocumentAllowsPrinting(document), "owner permissions");
			CGPDFDocumentRelease(document);
		}

		name = "plain";
		document = openDocument(name);
		CHECK(!CGPDFDocumentIsEncrypted(document), "encrypted");
		checkContent(name, document);
		CHECK(CGPDFDocumentUnlockWithPassword(document, "wrong"), "unlock of a plain document");
		CHECK(CGPDFDocumentAllowsCopying(document) && CGPDFDocumentAllowsPrinting(document), "permissions");
		CGPDFDocumentRelease(document);
	}

	@autoreleasepool {
		checkDamaged();
	}

	printf(failures ? "FAILED: %d failure(s)\n" : "PASS\n", failures);
	return failures != 0;
}
