// Copyright (C) 2026 Lubos Dolezel
//
// The MakeWithDictionaryRepresentation functions return false for a dictionary that lacks a geometry key.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

int main(void) {
    int failures = 0;
    CFDictionaryRef empty = (CFDictionaryRef) [NSDictionary dictionary];
    CFDictionaryRef half = (CFDictionaryRef) [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 1] forKey: @"X"];
    CGPoint point;
    CGSize size;
    CGRect rect;

    if (CGPointMakeWithDictionaryRepresentation(empty, &point) || CGPointMakeWithDictionaryRepresentation(half, &point))
        failures++;
    if (CGSizeMakeWithDictionaryRepresentation(empty, &size))
        failures++;
    if (CGRectMakeWithDictionaryRepresentation(empty, &rect) || CGRectMakeWithDictionaryRepresentation(half, &rect))
        failures++;

    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
