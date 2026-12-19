// Copyright (C) 2026 Lubos Dolezel
// The state the processes of the container share through a mapped file (two 32-bit words: the window id counter
// and the cursor scale), or NULL when the file cannot be used. Internal to CoreGraphics.
#if defined(__clang__) /* the ppc slice has the atomic operations from its compat header */
#include <stdatomic.h>
#endif
#include <stdint.h>

__attribute__((visibility("hidden"))) atomic_uint *_CGSSharedState(void);
