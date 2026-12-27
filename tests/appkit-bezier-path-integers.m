// Copyright (C) 2026 Darling contributors
//
// The indexes and counts of NSBezierPath are NSIntegers: an index that is too large for 32 bits is out of range and not another
// element. Expected values are what macOS 26.7.3 returns for the same calls (black-box observation).
#import <Cocoa/Cocoa.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;

// The calls have the types of the macOS SDK, whatever the header declares.
static NSInteger get(id object, SEL selector)
{
    return ((NSInteger (*)(id, SEL))objc_msgSend)(object, selector);
}

// The element at index, or -1 when NSRangeException is raised
static NSInteger element(NSBezierPath *path, NSInteger index, BOOL withPoints)
{
    NSPoint points[3];
    @try {
        if (withPoints)
            return ((NSUInteger (*)(id, SEL, NSInteger, NSPoint *))objc_msgSend)(path, @selector(elementAtIndex:associatedPoints:), index, points);
        return ((NSUInteger (*)(id, SEL, NSInteger))objc_msgSend)(path, @selector(elementAtIndex:), index);
    } @catch (NSException *exception) {
        return [[exception name] isEqualToString:NSRangeException] ? -1 : -2;
    }
}

static void expect(const char *what, NSInteger got, NSInteger want)
{
    if (got == want)
        return;
    printf("FAIL: %s: got %ld, want %ld\n", what, (long)got, (long)want);
    failures++;
}

int main(void)
{
    @autoreleasepool {
        NSBezierPath *path = [NSBezierPath bezierPath];
        [path moveToPoint:NSMakePoint(1, 2)];
        [path lineToPoint:NSMakePoint(3, 4)];
        expect("elements", get(path, @selector(elementCount)), 2);
        for (int withPoints = 0; withPoints < 2; withPoints++) {
            expect("element 0", element(path, 0, withPoints), NSMoveToBezierPathElement);
            expect("element 1", element(path, 1, withPoints), NSLineToBezierPathElement);
            expect("element 2", element(path, 2, withPoints), -1);
            expect("element -1", element(path, -1, withPoints), -1);
#ifdef __LP64__
            expect("element 2^32", element(path, 0x100000000, withPoints), -1);
            expect("element 2^32 + 1", element(path, 0x100000001, withPoints), -1);
#endif
        }
    }
    if (!failures)
        printf("PASS appkit-bezier-path-integers\n");
    return failures != 0;
}
