/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSCoder _decodeByte], a private method of AppKit's NSCoder category: it decodes one value of type "c" and returns it as an unsigned
 * char. Applications send it from their legacy (typedstream) decoders and stop with an unrecognized selector when it is missing.
 *
 * Observed on macOS 26.7.3 and Mac OS X 10.14.4 (identical): the method is implemented by AppKit on NSCoder, so every coder answers it,
 * its type encoding is C16@0:8, a byte archived as "c" with the high bit set comes back as the same unsigned value (200, not -56),
 * decoding past the end of an NSUnarchiver's data answers 0 without raising, and a value of another type ("C") raises
 * an archive inconsistency exception (named NSArchiverArchiveInconsistency there), as -decodeValueOfObjCType:at: does.
 */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, NSString *label)
{
	printf("%s %s\n", condition ? "PASS" : "FAIL", [label UTF8String]);
	failures += !condition;
}

@interface NSCoder (PrivateDeclaration)
- (unsigned char)_decodeByte;
@end

int main(void)
{
	@autoreleasepool {
		Method method = class_getInstanceMethod([NSCoder class], @selector(_decodeByte));
		expect(method != NULL, @"NSCoder itself implements _decodeByte");
		expect(method != NULL && method_getTypeEncoding(method)[0] == 'C', @"its type encoding returns an unsigned char");
		expect([NSUnarchiver instancesRespondToSelector: @selector(_decodeByte)], @"an NSUnarchiver answers it");
		expect([NSKeyedUnarchiver instancesRespondToSelector: @selector(_decodeByte)], @"so does an NSKeyedUnarchiver");

		signed char values[] = {0x41, (signed char)0xC8, 0x00, 0x7F, (signed char)0xFF, (signed char)0x80};
		NSMutableData *data = [NSMutableData data];
		NSArchiver *archiver = [[NSArchiver alloc] initForWritingWithMutableData: data];
		for (int i = 0; i < 6; i++)
			[archiver encodeValueOfObjCType: "c" at: &values[i]];
		int trailer = 123456;
		[archiver encodeValueOfObjCType: "i" at: &trailer];

		NSUnarchiver *unarchiver = [[NSUnarchiver alloc] initForReadingWithData: data];
		unsigned char expected[] = {0x41, 0xC8, 0x00, 0x7F, 0xFF, 0x80};
		for (int i = 0; i < 6; i++) {
			unsigned char byte = [unarchiver _decodeByte];
			expect(byte == expected[i], [NSString stringWithFormat: @"byte %d is %02x (got %02x)", i, expected[i], byte]);
		}
		int decoded = 0;
		[unarchiver decodeValueOfObjCType: "i" at: &decoded];
		expect(decoded == trailer, @"the decoding position is right after the bytes");

		NSMutableData *mixed = [NSMutableData data];
		NSArchiver *mixedArchiver = [[NSArchiver alloc] initForWritingWithMutableData: mixed];
		signed char first = 9;
		short second = 300;
		[mixedArchiver encodeValueOfObjCType: "c" at: &first];
		[mixedArchiver encodeValueOfObjCType: "s" at: &second];
		NSUnarchiver *mixedUnarchiver = [[NSUnarchiver alloc] initForReadingWithData: mixed];
		short decodedShort = 0;
		expect([mixedUnarchiver _decodeByte] == 9, @"a byte before other values");
		[mixedUnarchiver decodeValueOfObjCType: "s" at: &decodedShort];
		expect(decodedShort == 300, @"the value after it is intact");

		NSUnarchiver *empty = [[NSUnarchiver alloc] initForReadingWithData: [NSData data]];
		BOOL raised = NO;
		unsigned char atEnd = 77;
		@try { atEnd = [empty _decodeByte]; } @catch (NSException *e) { raised = YES; }
		expect(!raised && atEnd == 0, @"past the end of the data it answers 0 without raising");

		NSMutableData *wrongType = [NSMutableData data];
		NSArchiver *wrongArchiver = [[NSArchiver alloc] initForWritingWithMutableData: wrongType];
		unsigned char unsignedByte = 5;
		[wrongArchiver encodeValueOfObjCType: "C" at: &unsignedByte];
		NSUnarchiver *wrongUnarchiver = [[NSUnarchiver alloc] initForReadingWithData: wrongType];
		raised = NO;
		@try { [wrongUnarchiver _decodeByte]; } @catch (NSException *e) { raised = YES; }
		expect(raised, @"a value of another type raises");
	}
	printf(failures ? "FAILED\n" : "PASS: NSCoder _decodeByte\n");
	return failures != 0;
}
