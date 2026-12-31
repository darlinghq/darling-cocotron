// Copyright (C) 2026 Lê Đình Quốc Hưng (@bobbyshop-vui)
//
// A nib stores Interface Builder's "Custom Formatter" object without a subclass as IBCustomFormatter. Xcode's
// Interface Builder plug-in has a class of that name, so AppKit must not define it; NSNib substitutes its own
// formatter, which leaves values as they are. This checks Darling's own choice; what macOS creates for such an
// object has not been observed. Decoding a nib that holds one is not covered here.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, what) do { if (!(c)) { failures++; printf("FAIL %s\n", what); } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CHECK(NSClassFromString(@"IBCustomFormatter") == Nil, "AppKit does not take Interface Builder's class name");
    Class class = NSClassFromString(@"_DarlingNibCustomFormatter");
    CHECK(class != Nil, "stand-in exists");
    if (class != Nil) {
        NSMutableData *data = [NSMutableData data];
        NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
        [archiver encodeObject: [NSArray arrayWithObject: [[[class alloc] init] autorelease]] forKey: @"objects"];
        [archiver finishEncoding];
        NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
        NSArray *objects = [unarchiver decodeObjectForKey: @"objects"];
        NSFormatter *formatter = [objects lastObject];
        CHECK([formatter isKindOfClass: [NSFormatter class]], "is an NSFormatter after unarchiving");
        CHECK([[formatter stringForObjectValue: @"abc"] isEqualToString: @"abc"], "string value unchanged");
        id value = nil;
        CHECK([formatter getObjectValue: &value forString: @"xy" errorDescription: NULL], "accepts a string");
        CHECK([value isEqualToString: @"xy"], "keeps the string");
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    [pool drain];
    return failures != 0;
}
