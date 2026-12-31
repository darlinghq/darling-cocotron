// Copyright (C) 2026 Lubos Dolezel
//
// Darling's IBCustomFormatter (what a nib stores for Interface Builder's "Custom Formatter" object without a
// subclass): it can be unarchived and leaves values as they are. This checks Darling's own choice; what macOS
// creates for such an object has not been observed.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, what) do { if (!(c)) { failures++; printf("FAIL %s\n", what); } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    Class class = NSClassFromString(@"IBCustomFormatter");
    CHECK(class != Nil, "class exists");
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
