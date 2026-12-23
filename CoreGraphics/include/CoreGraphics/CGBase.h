#ifndef __CGBase_H__
#define __CGBase_H__

// As in the macOS SDK, CoreFoundation owns CGFloat and the geometry structs.
#include <CoreFoundation/CFBase.h>
#include <CoreFoundation/CFCGTypes.h>

#if CGFLOAT_IS_DOUBLE
#define CGFLOAT_SCAN "%lg"
#else
#define CGFLOAT_SCAN "%g"
#endif


// Headers written against a recent macOS SDK annotate CoreGraphics pointer parameters with
// cg_nullable. Without it they do not parse. The qualifier goes after the '*'
// (float * cg_nullable p); before it, clang rejects it as applying to the pointee.
// The declaration macros of the macOS SDK's CGBase.h: CG_EXTERN declares a
// function or variable of CoreGraphics with C linkage, CG_LOCAL one that is not
// exported.
#ifdef __cplusplus
#define CG_EXTERN_C_BEGIN extern "C" {
#define CG_EXTERN_C_END }
#define CG_EXTERN extern "C" __attribute__((visibility("default")))
#else
#define CG_EXTERN_C_BEGIN
#define CG_EXTERN_C_END
#define CG_EXTERN extern __attribute__((visibility("default")))
#endif
#define CG_LOCAL __attribute__((visibility("hidden")))

#if __has_feature(nullability)
#define cg_nullable __nullable
#else
#define cg_nullable
#endif

// As in the macOS SDK, CGBase.h declares IOSurfaceRef as an opaque pointer, so that
// CoreGraphics headers can mention a surface without pulling in the IOSurface framework;
// the functions over it stay in IOSurface. The guard is shared with
// <IOSurface/IOSurfaceRef.h> so that either include order works: an unguarded second
// typedef is an error under -std=c99, where redefining one is not yet allowed.
// No CF_SWIFT_NAME(IOSurfaceRef) as in the macOS SDK: Darling has no IOSurface module
// with the Objective-C IOSurface class, so Swift code (OpenSwiftUI) finds that name
// only as this type, which Swift imports as IOSurface without the rename.
#ifndef __IOSURFACE_REF_DECLARED
#define __IOSURFACE_REF_DECLARED
typedef struct CF_BRIDGED_TYPE(id) CF_BRIDGED_MUTABLE_TYPE(IOSurface) __IOSurface *IOSurfaceRef;
#endif

#endif
