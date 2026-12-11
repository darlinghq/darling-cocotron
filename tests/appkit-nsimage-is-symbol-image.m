// Copyright (C) 2026 Lubos Dolezel
//
// -[NSImage _isSymbolImage] (private; selector name taken from the runtime exception "unrecognized selector"
// an application raised while building its main menu): YES for an image made from a symbol name, NO for any
// other image, also after copying and after a keyed archive round trip.
// Build: clang -framework AppKit appkit-nsimage-is-symbol-image.m (no ARC)
// Exit codes: 1 a check failed (named on stderr), 0 pass.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSImage *plain = [[[NSImage alloc] initWithSize: NSMakeSize(4, 4)] autorelease];
    CHECK([plain respondsToSelector: @selector(_isSymbolImage)]);
    if ([plain respondsToSelector: @selector(_isSymbolImage)]) {
        CHECK(![plain _isSymbolImage]);
        NSImage *sym = [NSImage imageWithSystemSymbolName: @"globe" accessibilityDescription: nil];
        CHECK(sym != nil);
        if (sym != nil) {
            CHECK([sym _isSymbolImage]);
            CHECK([[sym copy] autorelease] != nil && [[[sym copy] autorelease] _isSymbolImage]);

            // The symbol name is archived under a private key, so an unarchived image is still a symbol image.
            NSData *data = [NSKeyedArchiver archivedDataWithRootObject: sym requiringSecureCoding: NO error: NULL];
            NSImage *decoded = data != nil ? [NSKeyedUnarchiver unarchivedObjectOfClass: [NSImage class] fromData: data error: NULL] : nil;
            CHECK(decoded != nil);
            CHECK([decoded _isSymbolImage]);
            NSData *plainData = [NSKeyedArchiver archivedDataWithRootObject: plain requiringSecureCoding: NO error: NULL];
            NSImage *plainDecoded = plainData != nil ? [NSKeyedUnarchiver unarchivedObjectOfClass: [NSImage class] fromData: plainData error: NULL] : nil;
            CHECK(plainDecoded == nil || ![plainDecoded _isSymbolImage]);
        }
    }

    [pool release];
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
