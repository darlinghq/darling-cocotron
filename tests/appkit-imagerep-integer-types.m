// Copyright (C) 2026 Darling contributors
//
// The numbers of an NSImageRep are NSIntegers, 64 bits wide in a 64-bit program. This includes the types that the runtime
// gives for its methods: NSInvocation writes only as many bytes of a result as its type has. The methods are called here
// with the types of the public SDK, so that the test does not depend on the header it is built with.
// Needs no display. Passes on macOS 26.7.3.
// Build: clang -framework Foundation -framework AppKit appkit-imagerep-integer-types.m (no ARC)
#import <Foundation/Foundation.h>
#include <objc/message.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); ++failures; } printf(__VA_ARGS__); printf("\n"); } while (0)

static void expect(id rep, SEL setter, SEL getter, NSInteger value) {
    ((void (*)(id, SEL, NSInteger)) objc_msgSend)(rep, setter, value);
    NSInteger direct = ((NSInteger (*)(id, SEL)) objc_msgSend)(rep, getter);
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature: [rep methodSignatureForSelector: getter]];
    NSInteger result = -1;
    [invocation setSelector: getter];
    [invocation invokeWithTarget: rep];
    [invocation getReturnValue: &result];
    CHECK(direct == value && result == value, "-%s after %ld: %ld from a call, %ld from an invocation", sel_getName(getter),
          (long) value, (long) direct, (long) result);
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    Class class = NSClassFromString(@"NSCustomImageRep");
    id rep = ((id (*)(id, SEL, SEL, id)) objc_msgSend)([class alloc], @selector(initWithDrawSelector:delegate:),
                                                       @selector(self), pool);
    SEL getters[] = {@selector(pixelsWide), @selector(pixelsHigh), @selector(bitsPerSample)};
    SEL setters[] = {@selector(setPixelsWide:), @selector(setPixelsHigh:), @selector(setBitsPerSample:)};

    for (int i = 0; i < 3; i++) {
        const char *result = [[rep methodSignatureForSelector: getters[i]] methodReturnType];
        const char *argument = [[rep methodSignatureForSelector: setters[i]] getArgumentTypeAtIndex: 2];
        CHECK(strcmp(result, @encode(NSInteger)) == 0, "-%s: result type %s", sel_getName(getters[i]), result);
        CHECK(strcmp(argument, @encode(NSInteger)) == 0, "-%s: argument type %s", sel_getName(setters[i]), argument);
        expect(rep, setters[i], getters[i], 16);
        // macOS keeps only 8 bits of the bits per sample.
        if (i < 2)
            expect(rep, setters[i], getters[i], -1);
    }

    printf("%d failure(s)\n", failures);
    [pool drain];
    return failures != 0;
}
