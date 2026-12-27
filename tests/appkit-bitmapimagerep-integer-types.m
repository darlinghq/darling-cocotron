// Copyright (C) 2026 Darling contributors
//
// The numbers that NSBitmapImageRep takes and returns are NSIntegers, 64 bits wide in a 64-bit program. This includes the
// types that the runtime gives for its methods: NSInvocation writes only as many bytes of a result as its type has. The
// methods are declared here as in the public SDK, so that the test does not depend on the header it is built with.
// Needs no display. Passes on macOS 26.7.3.
// Build: clang -framework Foundation -framework AppKit appkit-bitmapimagerep-integer-types.m (no ARC)
#import <Foundation/Foundation.h>
#include <objc/message.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); ++failures; } printf(__VA_ARGS__); printf("\n"); } while (0)

#define INIT @selector(initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bytesPerRow:bitsPerPixel:)
#define INIT_WITH_FORMAT @selector(initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bitmapFormat:bytesPerRow:bitsPerPixel:)
typedef id (*Init)(id, SEL, unsigned char **, NSInteger, NSInteger, NSInteger, NSInteger, BOOL, BOOL, NSString *, NSInteger, NSInteger);

static Class class;

// A bitmap of 16 x 4 over the given bytes, with an amount added to one of the numbers (none for -1).
static id makeBitmap(int which, NSInteger amount) {
    static unsigned char bytes[64 * 4];
    unsigned char *planes[5] = {bytes};
    NSInteger v[6] = {16, 4, 8, 4, 64, 32};
    if (which >= 0)
        v[which] += amount;
    return [((Init) objc_msgSend)([class alloc], INIT, planes, v[0], v[1], v[2], v[3], YES, NO, @"NSDeviceRGBColorSpace",
                                  v[4], v[5]) autorelease];
}

static void checkResult(id rep, SEL selector, NSInteger expected) {
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature: [rep methodSignatureForSelector: selector]];
    NSInteger result = -1;
    [invocation setSelector: selector];
    [invocation invokeWithTarget: rep];
    [invocation getReturnValue: &result];
    NSInteger direct = ((NSInteger (*)(id, SEL)) objc_msgSend)(rep, selector);
    CHECK(result == expected && direct == expected, "-%s: %ld from an invocation, %ld from a call, expected %ld",
          sel_getName(selector), (long) result, (long) direct, (long) expected);
}

static void checkType(SEL selector, NSMethodSignature *signature, int argument, const char *expected) {
    const char *type = argument < 0 ? [signature methodReturnType] : [signature getArgumentTypeAtIndex: argument];
    CHECK(strcmp(type, expected) == 0, "%.40s, %s %d: type %s, expected %s", sel_getName(selector),
          argument < 0 ? "result" : "argument", argument, type, expected);
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    class = NSClassFromString(@"NSBitmapImageRep");

    id rep = makeBitmap(-1, 0);
    checkResult(rep, @selector(bytesPerRow), 64);
    checkResult(rep, @selector(bitsPerPixel), 32);
    checkResult(rep, @selector(samplesPerPixel), 4);
    checkResult(rep, @selector(numberOfPlanes), 1);

#if __LP64__
    // these do not fit the row size
    const char *names[] = {"pixelsWide", NULL, "bitsPerSample", "samplesPerPixel", NULL, "bitsPerPixel"};
    for (int i = 0; i < 6; i++)
        if (names[i] != NULL)
            CHECK(makeBitmap(i, (NSInteger) 1 << 32) == nil, "no bitmap with 2^32 added to %s", names[i]);
#endif

    const char *integer = @encode(NSInteger);
    SEL selectors[] = {INIT, INIT_WITH_FORMAT};
    for (int i = 0; i < 2; i++) {
        NSMethodSignature *signature = [class instanceMethodSignatureForSelector: selectors[i]];
        for (int argument = 3; argument <= 6; argument++)
            checkType(selectors[i], signature, argument, integer);
        checkType(selectors[i], signature, 10 + i, integer);
        checkType(selectors[i], signature, 11 + i, integer);
    }
    checkType(@selector(bytesPerPlane), [class instanceMethodSignatureForSelector: @selector(bytesPerPlane)], -1, integer);
    checkType(@selector(incrementalLoadFromData:complete:),
              [class instanceMethodSignatureForSelector: @selector(incrementalLoadFromData:complete:)], -1, integer);
    checkType(@selector(getTIFFCompressionTypes:count:),
              [class methodSignatureForSelector: @selector(getTIFFCompressionTypes:count:)], 3, @encode(NSInteger *));

    printf(failures ? "RESULT %d failure(s)\n" : "PASS: appkit-bitmapimagerep-integer-types\n", failures);
    [pool release];
    return failures != 0;
}
