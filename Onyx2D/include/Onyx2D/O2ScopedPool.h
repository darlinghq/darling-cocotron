// Copyright (C) 2027 Lubos Dolezel
#import <Foundation/NSAutoreleasePool.h>

// At the start of a function: a pool that is drained when the function is left. For the functions that the C interfaces of
// Core Graphics and Core Text lead to. Their callers need not have an autorelease pool that is ever drained, so what such a
// function makes on the way is released when it returns; what it returns has a reference of its own, or is a plain value.
// Not @autoreleasepool: the PowerPC slice is built with GCC, which lacks it.
static inline void O2DrainScopedPool(NSAutoreleasePool **pool) {
    [*pool drain];
}

#define O2_SCOPED_POOL \
    NSAutoreleasePool *scopedPool __attribute__((cleanup(O2DrainScopedPool), unused)) = [[NSAutoreleasePool alloc] init]
