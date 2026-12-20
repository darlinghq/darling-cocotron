// Copyright (C) 2026 Lubos Dolezel
//
// The C view of CGBitmapInfo keeps its documented constant values and works as a plain bit mask.
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

int main(void)
{
    CGBitmapInfo info = kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst;
    if (info != 0x2002 || (info & kCGBitmapAlphaInfoMask) != kCGImageAlphaPremultipliedFirst
        || (info & kCGBitmapByteOrderMask) != kCGBitmapByteOrder32Little
        || kCGBitmapFloatComponents != 0x100 || kCGBitmapFloatInfoMask != 0xF00
        || kCGBitmapByteOrder16Big != 0x3000 || kCGBitmapByteOrder32Big != 0x4000
        || kCGBitmapByteOrder32Host != kCGBitmapByteOrder32Little || sizeof(CGBitmapInfo) != 4) {
        fputs("FAIL: CGBitmapInfo values\n", stderr);
        return 1;
    }
    puts("PASS");
    return 0;
}
