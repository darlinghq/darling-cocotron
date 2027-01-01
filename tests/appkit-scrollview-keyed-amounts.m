// A keyed archive of an NSScrollView stores the line and page scroll amounts as four big-endian floats in
// NSScrollAmts, inline data (as nib files do). Unarchives it from a binary and from an XML archive.
#import <Cocoa/Cocoa.h>

// Stands for a scroll view in the archive: it writes only the key under test.
@interface Archived : NSObject <NSCoding> {
@public
	const NSSwappedFloat *amounts;
}
@end
@implementation Archived
- (id)initWithCoder:(NSCoder *)coder { return nil; }
- (void)encodeWithCoder:(NSCoder *)coder
{
	[coder encodeBytes:(const uint8_t *)amounts length:4 * sizeof *amounts forKey:@"NSScrollAmts"];
}
@end

int main(void)
{
	@autoreleasepool {
		NSSwappedFloat amounts[4] = { NSSwapHostFloatToBig(31), NSSwapHostFloatToBig(32), NSSwapHostFloatToBig(3),
			NSSwapHostFloatToBig(4) };
		int failures = 0;
		NSPropertyListFormat formats[] = { NSPropertyListBinaryFormat_v1_0, NSPropertyListXMLFormat_v1_0 };
		for (int f = 0; f < 2; ++f) {
			Archived *root = [Archived new];
			root->amounts = amounts;
			NSMutableData *data = [NSMutableData data];
			NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData:data];
			[archiver setOutputFormat:formats[f]];
			[archiver setClassName:@"NSScrollView" forClass:[Archived class]];
			[archiver encodeObject:root forKey:@"root"];
			[archiver finishEncoding];
			@try {
				NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingWithData:data];
				NSScrollView *copy = [u decodeObjectForKey:@"root"];
				int ok = copy.horizontalPageScroll == 31 && copy.verticalPageScroll == 32 &&
					copy.horizontalLineScroll == 3 && copy.verticalLineScroll == 4;
				printf("%s %s: %g %g %g %g\n", ok ? "PASS" : "FAIL", f ? "xml" : "binary", copy.horizontalPageScroll,
					copy.verticalPageScroll, copy.horizontalLineScroll, copy.verticalLineScroll);
				failures += !ok;
			} @catch (NSException *e) {
				printf("FAIL %s: %s\n", f ? "xml" : "binary", e.reason.UTF8String);
				++failures;
			}
		}
		return failures != 0;
	}
}
