// Copyright (C) 2026 Lubos Dolezel
//
// <CoreGraphics/CGBase.h> declares IOSurfaceRef as an opaque pointer, as the macOS SDK does, so a translation
// unit that includes only CGBase.h (or a CoreGraphics header built on it) can name a surface.
// <IOSurface/IOSurfaceRef.h> declares the same type; both headers together must compile in either include
// order, also under -std=c99, where a repeated typedef is not allowed.
// Build each variant with -std=c99 -Werror -Wtypedef-redefinition; each must compile and print PASS:
//   -DCGBASE_ONLY        CGBase.h alone
//   (no define)          <CoreGraphics/CoreGraphics.h>, then <IOSurface/IOSurfaceRef.h>
//   -DIOSURFACE_FIRST    <IOSurface/IOSurfaceRef.h>, then CGBase.h and <CoreGraphics/CoreGraphics.h>
#if defined(CGBASE_ONLY)
#include <CoreGraphics/CGBase.h>
#elif defined(IOSURFACE_FIRST)
#include <IOSurface/IOSurfaceRef.h>
#include <CoreGraphics/CGBase.h>
#include <CoreGraphics/CoreGraphics.h>
#else
#include <CoreGraphics/CoreGraphics.h>
// CoreGraphics must not include IOSurface: as modules the two would import each other.
#ifdef IOSURFACE_REF_H
#error "CoreGraphics.h includes IOSurface"
#endif
#include <IOSurface/IOSurfaceRef.h>
#endif
#include <stddef.h>
#include <stdio.h>

static IOSurfaceRef passThrough(IOSurfaceRef surface) {
    return surface;
}

int main(void) {
    IOSurfaceRef surface = passThrough(NULL);

    if (surface != NULL || sizeof(IOSurfaceRef) != sizeof(void *)) {
        printf("FAIL: IOSurfaceRef is not an opaque pointer\n");
        return 1;
    }
    printf("PASS: IOSurfaceRef declared for CoreGraphics\n");
    return 0;
}
