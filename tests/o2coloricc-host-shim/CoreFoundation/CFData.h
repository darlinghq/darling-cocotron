// The part of CoreFoundation's CFData that Onyx2D/O2ColorICC.m uses, for tests/o2coloricc-host.c.
#pragma once
#include <stddef.h>

typedef unsigned char UInt8;
typedef long CFIndex;
typedef const struct __CFData *CFDataRef;

CFDataRef CFDataCreate(const void *allocator, const UInt8 *bytes, CFIndex length);
CFIndex CFDataGetLength(CFDataRef data);
const UInt8 *CFDataGetBytePtr(CFDataRef data);
