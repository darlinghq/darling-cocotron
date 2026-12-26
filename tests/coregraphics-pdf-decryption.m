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
	NSString *expected = strcmp(name, "aes-128-identity") == 0 ? @"darling-identity-metadata" : @"darling-test-metadata";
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
		const char *name = "empty-user";
		CGPDFDocumentRef document = openDocument(name);
		CHECK(CGPDFDocumentIsEncrypted(document), "not encrypted");
		checkContent(name, document);
		CHECK(!CGPDFDocumentAllowsCopying(document) && !CGPDFDocumentAllowsPrinting(document), "permissions");
		CHECK(CGPDFDocumentUnlockWithPassword(document, ""), "empty password refused");
		CHECK(CGPDFDocumentUnlockWithPassword(document, "owner"), "owner password refused");
		CHECK(CGPDFDocumentAllowsCopying(document) && CGPDFDocumentAllowsPrinting(document), "owner permissions");
		CGPDFDocumentRelease(document);

		name = "plain";
		document = openDocument(name);
		CHECK(!CGPDFDocumentIsEncrypted(document), "encrypted");
		checkContent(name, document);
		CHECK(CGPDFDocumentUnlockWithPassword(document, "wrong"), "unlock of a plain document");
		CHECK(CGPDFDocumentAllowsCopying(document) && CGPDFDocumentAllowsPrinting(document), "permissions");
		CGPDFDocumentRelease(document);
	}

	printf(failures ? "FAILED: %d failure(s)\n" : "PASS\n", failures);
	return failures != 0;
}
