// The nib support classes that are decoded from a nib can be archived again: -encodeWithCoder: writes the
// keys -initWithCoder: reads (NSButtonImageSource: NSImageName; NSNibExternalObjectPlaceholder:
// NSExternalObjectPlaceholderIdentifier; NSNib: NSNibFileData), so an object decoded from a keyed archive
// encodes to the same values; an NSNib also writes NSNibFileIsKeyed. An image source and a nib are written to
// an unkeyed archive too (macOS 10.14.4 and 26.7.3 write them without raising) and read back from it; the
// placeholder, which this tree reads from keyed archives only, is refused with
// NSInvalidArchiveOperationException instead of being written empty. A tool that rewrites nib classes by
// replacing their -encodeWithCoder: needs the method to exist on the class (class_getInstanceMethod finds it).
// Built without ARC: clang -framework AppKit appkit-nib-encode-with-coder.m
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static NSData *archive(NSDictionary *keys) {
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    for (NSString *key in keys)
        [archiver encodeObject: [keys objectForKey: key] forKey: key];
    [archiver finishEncoding];
    return data;
}

// Decodes the keys into a new object of the class, encodes that, and returns what was written.
static NSKeyedUnarchiver *roundTrip(Class cls, NSDictionary *keys) {
    NSKeyedUnarchiver *source = [[[NSKeyedUnarchiver alloc] initForReadingWithData: archive(keys)] autorelease];
    id object = [[[cls alloc] initWithCoder: source] autorelease];
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    @try {
        [object encodeWithCoder: archiver];
    } @catch (NSException *exception) {
        return nil; // a class without the method: every check below reports instead of the test aborting
    }
    [archiver finishEncoding];
    return [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
}

static BOOL unkeyedEncodeRaises(Class cls, NSDictionary *keys) {
    NSKeyedUnarchiver *source = [[[NSKeyedUnarchiver alloc] initForReadingWithData: archive(keys)] autorelease];
    id object = [[[cls alloc] initWithCoder: source] autorelease];
    NSMutableData *data = [NSMutableData data];
    NSArchiver *archiver = [[[NSArchiver alloc] initForWritingWithMutableData: data] autorelease];
    @try {
        [object encodeWithCoder: archiver];
    } @catch (NSException *exception) {
        return [[exception name] isEqual: NSInvalidArchiveOperationException];
    }
    return NO;
}

// Decodes the keys into a new object of the class, writes that to an unkeyed archive, reads it back and returns
// what the read object writes to a keyed archive; nil when a step raises.
static NSKeyedUnarchiver *unkeyedRoundTrip(Class cls, NSDictionary *keys) {
    NSKeyedUnarchiver *source = [[[NSKeyedUnarchiver alloc] initForReadingWithData: archive(keys)] autorelease];
    id object = [[[cls alloc] initWithCoder: source] autorelease];
    id copy = nil;
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    @try {
        copy = [NSUnarchiver unarchiveObjectWithData: [NSArchiver archivedDataWithRootObject: object]];
        if (![copy isKindOfClass: cls])
            return nil;
        [copy encodeWithCoder: archiver];
    } @catch (NSException *exception) {
        return nil;
    }
    [archiver finishEncoding];
    return [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
}

int main(void) {
    @autoreleasepool {
        Class imageSource = NSClassFromString(@"NSButtonImageSource");
        Class placeholder = NSClassFromString(@"NSNibExternalObjectPlaceholder");
        Class nib = NSClassFromString(@"NSNib");
        EXPECT(imageSource != Nil && placeholder != Nil && nib != Nil);
        EXPECT(class_getInstanceMethod(imageSource, @selector(encodeWithCoder:)) != NULL);
        EXPECT(class_getInstanceMethod(placeholder, @selector(encodeWithCoder:)) != NULL);
        EXPECT(class_getInstanceMethod(nib, @selector(encodeWithCoder:)) != NULL);

        NSDictionary *imageKeys = @{@"NSImageName": @"NSSwitch"};
        NSKeyedUnarchiver *image = roundTrip(imageSource, imageKeys);
        EXPECT([[image decodeObjectForKey: @"NSImageName"] isEqual: @"NSSwitch"]);
        NSKeyedUnarchiver *empty = roundTrip(imageSource, @{});
        EXPECT(empty != nil && [empty containsValueForKey: @"NSImageName"] == NO);
        EXPECT(!unkeyedEncodeRaises(imageSource, imageKeys));
        NSKeyedUnarchiver *unkeyedImage = unkeyedRoundTrip(imageSource, imageKeys);
        EXPECT([[unkeyedImage decodeObjectForKey: @"NSImageName"] isEqual: @"NSSwitch"]);

        // A source made of an image dictionary (from an unkeyed archive) has no key to be written under.
        id dictionarySource = [[[imageSource alloc] initWithCoder: [[[NSKeyedUnarchiver alloc]
                initForReadingWithData: archive(@{})] autorelease]] autorelease];
        [dictionarySource setValue: @{@"normal": @"x"} forKey: @"_buttonImages"];
        BOOL raised = NO;
        @try {
            NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc]
                    initForWritingWithMutableData: [NSMutableData data]] autorelease];
            [dictionarySource encodeWithCoder: archiver];
        } @catch (NSException *exception) {
            raised = [[exception name] isEqual: NSInvalidArchiveOperationException];
        }
        EXPECT(raised);

        NSDictionary *placeholderKeys = @{@"NSExternalObjectPlaceholderIdentifier": @"IBFilesOwner"};
        NSKeyedUnarchiver *external = roundTrip(placeholder, placeholderKeys);
        EXPECT([[external decodeObjectForKey: @"NSExternalObjectPlaceholderIdentifier"] isEqual: @"IBFilesOwner"]);
        EXPECT(unkeyedEncodeRaises(placeholder, placeholderKeys));

        NSData *payload = [@"nib file data" dataUsingEncoding: NSUTF8StringEncoding];
        NSDictionary *nibKeys = @{@"NSNibFileData": payload};
        NSKeyedUnarchiver *nibArchive = roundTrip(nib, nibKeys);
        EXPECT([[nibArchive decodeObjectForKey: @"NSNibFileData"] isEqual: payload]);
        EXPECT([nibArchive containsValueForKey: @"NSNibFileIsKeyed"]);
        EXPECT(!unkeyedEncodeRaises(nib, nibKeys));
        NSKeyedUnarchiver *unkeyedNib = unkeyedRoundTrip(nib, nibKeys);
        EXPECT([[unkeyedNib decodeObjectForKey: @"NSNibFileData"] isEqual: payload]);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
