// The part of CoreFoundation's CFString that Onyx2D/O2ColorICC.m uses, for tests/o2coloricc-host.c.
#pragma once
#include <CoreFoundation/CFData.h>

typedef const struct __CFString *CFStringRef;
typedef unsigned int CFStringEncoding;
enum { kCFStringEncodingASCII = 0x0600, kCFStringEncodingUTF16BE = 0x10000100 };

CFStringRef CFStringCreateWithBytes(const void *allocator, const UInt8 *bytes, CFIndex length,
                                    CFStringEncoding encoding, unsigned char isExternal);
