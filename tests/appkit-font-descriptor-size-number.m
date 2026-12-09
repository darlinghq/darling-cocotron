// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Darling Contributors
//
// +[NSFontDescriptor fontDescriptorWithName:size:] and -fontDescriptorWithSize:
// store NSFontSizeAttribute as an NSNumber (not an NSString) preserving CGFloat
// precision, +fontDescriptorWithName:size: and +fontDescriptorWithName:matrix:
// preserve attributes when name is nil, and CTFontCreateWithFontDescriptor
// reads the descriptor's size.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { \
    if (!(c)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); \
        failures++; \
    } \
} while (0)

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    double eps = (sizeof(CGFloat) == sizeof(double)) ? 1e-12 : 1e-5;

    NSFontDescriptor *namedExact =
            [NSFontDescriptor fontDescriptorWithName: @"Helvetica" size: 17.5];
    id exactAttr = [namedExact objectForKey: NSFontSizeAttribute];
    CHECK(exactAttr != nil);
    CHECK([exactAttr isKindOfClass: [NSNumber class]]);
    CHECK(![exactAttr isKindOfClass: [NSString class]]);
    CHECK([exactAttr doubleValue] == 17.5);
    CHECK([exactAttr floatValue] == 17.5f);
    CHECK([namedExact pointSize] == 17.5);

    NSFontDescriptor *named =
            [NSFontDescriptor fontDescriptorWithName: @"Helvetica" size: 17.3];
    id sizeAttr = [named objectForKey: NSFontSizeAttribute];
    CHECK(sizeAttr != nil);
    CHECK([sizeAttr isKindOfClass: [NSNumber class]]);
    CHECK(![sizeAttr isKindOfClass: [NSString class]]);
    CHECK(fabs([sizeAttr doubleValue] - 17.3) < eps);
    CHECK(fabs((double) [named pointSize] - 17.3) < eps);

    NSFontDescriptor *nameless =
            [NSFontDescriptor fontDescriptorWithName: nil size: 17.3];
    id namelessSizeAttr = [nameless objectForKey: NSFontSizeAttribute];
    CHECK(nameless != nil);
    CHECK([nameless objectForKey: NSFontNameAttribute] == nil);
    CHECK(namelessSizeAttr != nil);
    CHECK([namelessSizeAttr isKindOfClass: [NSNumber class]]);
    CHECK(fabs([namelessSizeAttr doubleValue] - 17.3) < eps);
    CHECK(fabs((double) [nameless pointSize] - 17.3) < eps);

    NSFontDescriptor *resized = [namedExact fontDescriptorWithSize: 17.3];
    id resizedAttr = [resized objectForKey: NSFontSizeAttribute];
    CHECK(resized != nil);
    CHECK([resizedAttr isKindOfClass: [NSNumber class]]);
    CHECK(fabs([resizedAttr doubleValue] - 17.3) < eps);
    CHECK(fabs((double) [resized pointSize] - 17.3) < eps);

    NSAffineTransform *matrix = [NSAffineTransform transform];
    [matrix scaleBy: 2.0];
    NSFontDescriptor *namelessMatrix =
            [NSFontDescriptor fontDescriptorWithName: nil matrix: matrix];
    CHECK(namelessMatrix != nil);
    CHECK([namelessMatrix objectForKey: NSFontNameAttribute] == nil);
    CHECK([namelessMatrix matrix] != nil);
    CHECK([[namelessMatrix objectForKey: NSFontMatrixAttribute]
            isEqual: matrix]);

    CTFontRef ctNamed = CTFontCreateWithFontDescriptor(
            (CTFontDescriptorRef) named, 0.0, NULL);
    CHECK(ctNamed != NULL);
    if (ctNamed != NULL) {
        CHECK(fabs((double) CTFontGetSize(ctNamed) - 17.3) < eps);
        CFRelease(ctNamed);
    }

    CTFontRef ctNameless = CTFontCreateWithFontDescriptor(
            (CTFontDescriptorRef) nameless, 0.0, NULL);
    CHECK(ctNameless != NULL);
    if (ctNameless != NULL) {
        CHECK(fabs((double) CTFontGetSize(ctNameless) - 17.3) < eps);
        CFRelease(ctNameless);
    }

    [pool release];

    if (failures) {
        fprintf(stderr, "FAILED %d\n", failures);
        return 1;
    }
    printf("PASS: font descriptor size attribute is NSNumber\n");
    return 0;
}
