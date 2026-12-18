/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The public CoreGraphics, CoreText and ImageIO reference types are pointers
// to structures with fixed tags (CGColor, CGPath, CGImage, ...). Those tags
// show up in Objective-C type encodings, which language bridges read from
// method signatures, so a method taking a CGColorRef has to encode it as
// ^{CGColor=} whatever the implementation behind the type is called. The
// expected encodings are those of the public headers' tags.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreGraphics/CGDirectDisplay.h>
#import <ImageIO/ImageIO.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <string.h>

// CGFloat is a double in a 64-bit process and a float in a 32-bit one.
#if __LP64__
#define F2 "dd"
#else
#define F2 "ff"
#endif

static int failures;

// Offsets and sizes in an encoding depend on the pointer width; compare the
// types only.
static void stripDigits(const char *in, char *out, size_t size) {
    size_t n = 0;
    for (; *in && n + 1 < size; in++) {
        if (*in < '0' || *in > '9') {
            out[n++] = *in;
        }
    }
    out[n] = 0;
}

static void method(Class c, SEL s, BOOL classMethod, const char *expected) {
    Method m = classMethod ? class_getClassMethod(c, s) : class_getInstanceMethod(c, s);
    const char *got = m ? method_getTypeEncoding(m) : "(missing)";
    char gotTypes[256], expectedTypes[256];
    stripDigits(got, gotTypes, sizeof gotTypes);
    stripDigits(expected, expectedTypes, sizeof expectedTypes);
    BOOL ok = m && strcmp(gotTypes, expectedTypes) == 0;
    printf("%s %c[%s %s] %s\n", ok ? "PASS" : "FAIL", classMethod ? '+' : '-', class_getName(c), sel_getName(s), got);
    if (!ok) {
        printf("     expected %s\n", expected);
        failures++;
    }
}

static void type(const char *name, const char *got, const char *expected) {
    BOOL ok = strcmp(got, expected) == 0;
    printf("%s @encode(%s) %s\n", ok ? "PASS" : "FAIL", name, got);
    if (!ok) {
        printf("     expected %s\n", expected);
        failures++;
    }
}

#define TYPE(T, expected) type(#T, @encode(T), expected)

int main(void) {
    @autoreleasepool {
        method([CALayer class], @selector(setBackgroundColor:), NO, "v24@0:8^{CGColor=}16");
        method([CALayer class], @selector(backgroundColor), NO, "^{CGColor=}16@0:8");
        method([CALayer class], @selector(setShadowPath:), NO, "v24@0:8^{CGPath=}16");
        method([CALayer class], @selector(drawInContext:), NO, "v24@0:8^{CGContext=}16");
        method([CAShapeLayer class], @selector(setPath:), NO, "v24@0:8^{CGPath=}16");
        method([CAShapeLayer class], @selector(path), NO, "^{CGPath=}16@0:8");
        method([CAShapeLayer class], @selector(setFillColor:), NO, "v24@0:8^{CGColor=}16");
        method([CATextLayer class], @selector(setForegroundColor:), NO, "v24@0:8^{CGColor=}16");
        method([NSColor class], @selector(CGColor), NO, "^{CGColor=}16@0:8");
        method([NSColor class], @selector(colorWithCGColor:), YES, "@24@0:8^{CGColor=}16");
        method([NSImage class], @selector(initWithCGImage:size:), NO, "@40@0:8^{CGImage=}16{CGSize=" F2 "}24");
        method([NSImage class], @selector(CGImageForProposedRect:context:hints:), NO, "^{CGImage=}40@0:8^{CGRect={CGPoint=" F2 "}{CGSize=" F2 "}}16@24@32");
        method([NSBitmapImageRep class], @selector(initWithCGImage:), NO, "@24@0:8^{CGImage=}16");
        method([NSBitmapImageRep class], @selector(CGImage), NO, "^{CGImage=}16@0:8");
        method([NSGraphicsContext class], @selector(CGContext), NO, "^{CGContext=}16@0:8");
        method([NSGraphicsContext class], @selector(graphicsContextWithCGContext:flipped:), YES, "@28@0:8^{CGContext=}16c24");
        method([NSBezierPath class], @selector(bezierPathWithCGPath:), YES, "@24@0:8^{CGPath=}16");

        // The reference types themselves, as the public headers declare them.
        TYPE(CGColorRef, "^{CGColor=}");
        TYPE(CGColorSpaceRef, "^{CGColorSpace=}");
        TYPE(CGContextRef, "^{CGContext=}");
        TYPE(CGDataConsumerRef, "^{CGDataConsumer=}");
        TYPE(CGDataProviderRef, "^{CGDataProvider=}");
        TYPE(CGDisplayModeRef, "^{CGDisplayMode=}");
        TYPE(CGFontRef, "^{CGFont=}");
        TYPE(CGFunctionRef, "^{CGFunction=}");
        TYPE(CGGradientRef, "^{CGGradient=}");
        TYPE(CGImageRef, "^{CGImage=}");
        TYPE(CGLayerRef, "^{CGLayer=}");
        TYPE(CGMutablePathRef, "^{CGPath=}");
        TYPE(CGPathRef, "^{CGPath=}");
        TYPE(CGPatternRef, "^{CGPattern=}");
        TYPE(CGPDFDocumentRef, "^{CGPDFDocument=}");
        TYPE(CGPDFPageRef, "^{CGPDFPage=}");
        TYPE(CGShadingRef, "^{CGShading=}");
        TYPE(CGImageSourceRef, "^{CGImageSource=}");
        TYPE(CGImageDestinationRef, "^{CGImageDestination=}");
        TYPE(CGImageMetadataRef, "^{CGImageMetadata=}");
        TYPE(CGMutableImageMetadataRef, "^{CGImageMetadata=}");
        TYPE(CGImageMetadataTagRef, "^{CGImageMetadataTag=}");
        TYPE(CTFontRef, "^{__CTFont=}");
        TYPE(CTFontDescriptorRef, "^{__CTFontDescriptor=}");
        TYPE(CTLineRef, "^{__CTLine=}");
        TYPE(CTRunRef, "^{__CTRun=}");
        TYPE(CTFramesetterRef, "^{__CTFramesetter=}");
        TYPE(CTFrameRef, "^{__CTFrame=}");
        TYPE(CTTypesetterRef, "^{__CTTypesetter=}");
        TYPE(CTFontCollectionRef, "^{__CTFontCollection=}");
    }
    printf(failures ? "FAIL: %d mismatches\n" : "PASS: all encodings match\n", failures);
    return failures ? 1 : 0;
}
