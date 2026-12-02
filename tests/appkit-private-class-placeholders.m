// Copyright (C) 2026 fr4nck
//
// NSToolbarItemViewer, NSSymbolImageRep and NSCGImageRep, three AppKit class names outside the public documentation that applications
// look up with NSClassFromString to test what a view or an image representation is. They exist on macOS (NSSymbolImageRep from macOS 11,
// seen on 26.7.3; the others also on Mac OS X 10.14.4) as subclasses of NSView and NSImageRep. NSToolbarItemViewer and NSSymbolImageRep
// are placeholders that nothing in Darling creates, so a membership test of an ordinary view or image representation answers NO.
// NSCGImageRep wraps a CGImage; its behaviour (sizes, the image, copying, drawing) is checked as observed on macOS 26.7.3 and 10.14.4.
// Build: clang -fobjc-arc -framework AppKit -framework QuartzCore appkit-private-class-placeholders.m
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// objc_msgSend is called with each method's own prototype: on arm64 a variadic call passes its arguments on the stack, where the
// method does not look for them.
#define SEND0(T, o, s) ((T (*)(id, SEL))objc_msgSend)((o), NSSelectorFromString(s))
#define SEND1(T, A, o, s, a) ((T (*)(id, SEL, A))objc_msgSend)((o), NSSelectorFromString(s), (a))
#define SEND2(T, A, B, o, s, a, b) ((T (*)(id, SEL, A, B))objc_msgSend)((o), NSSelectorFromString(s), (a), (b))

static CGImageRef makeImage(size_t w, size_t h) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, w, h));
    CGImageRef image = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    CGColorSpaceRelease(cs);
    return image;
}

int main(void) {
    @autoreleasepool {
        Class viewer = NSClassFromString(@"NSToolbarItemViewer");
        Class symbol = NSClassFromString(@"NSSymbolImageRep");
        Class cg = NSClassFromString(@"NSCGImageRep");

        CHECK(viewer != Nil);
        CHECK(symbol != Nil);
        CHECK(cg != Nil);
        CHECK([viewer isSubclassOfClass:[NSView class]]);
        CHECK([symbol isSubclassOfClass:[NSImageRep class]]);
        CHECK([cg isSubclassOfClass:[NSImageRep class]]);
        CHECK(class_getSuperclass(viewer) == [NSView class]);
        CHECK(class_getSuperclass(symbol) == [NSImageRep class]);
        CHECK(class_getSuperclass(cg) == [NSImageRep class]);

        NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:2 pixelsHigh:2
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0
            bitsPerPixel:0];
        CHECK(![view isKindOfClass:viewer]);
        CHECK(![bitmap isKindOfClass:symbol]);
        CHECK(![bitmap isKindOfClass:cg]);
        NSImage *made = [[NSImage alloc] initWithCGImage:makeImage(2, 2) size:NSMakeSize(2, 2)];
        for (NSImageRep *rep in [made representations]) {
            CHECK(![rep isKindOfClass:symbol]);
            CHECK(![rep isKindOfClass:cg]);
        }
        CHECK([[viewer alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] != nil);
        CHECK(![viewer instancesRespondToSelector:NSSelectorFromString(@"initWithItem:forToolbarView:")]);

        // NSCGImageRep
        CGImageRef image = makeImage(4, 3);
        NSImageRep *rep = SEND1(id, CGImageRef, [cg alloc], @"initWithCGImage:", image);
        CHECK(rep != nil);
        CHECK([rep size].width == 4 && [rep size].height == 3);
        CHECK([rep pixelsWide] == 4 && [rep pixelsHigh] == 3);
        CHECK(SEND0(CGImageRef, rep, @"CGImage") == image);
        CHECK(SEND0(BOOL, rep, @"_isValid"));
        NSRect proposed = NSMakeRect(0, 0, 4, 3);
        CHECK([rep CGImageForProposedRect:&proposed context:nil hints:nil] == image);

        NSImageRep *sized = SEND2(id, CGImageRef, NSSize, [cg alloc], @"initWithCGImage:size:", image, NSMakeSize(8, 6));
        CHECK([sized size].width == 8 && [sized size].height == 6);
        CHECK([sized pixelsWide] == 4 && [sized pixelsHigh] == 3);
        CHECK(SEND0(CGImageRef, sized, @"CGImage") == image);

        NSImageRep *copy = [rep copy];
        CHECK([copy isKindOfClass:cg] && copy != rep);
        CHECK(SEND0(CGImageRef, copy, @"CGImage") == image);
        CHECK([copy size].width == 4 && [copy size].height == 3);

        NSBitmapImageRep *canvas = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:3
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0
            bitsPerPixel:0];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:canvas]];
        BOOL drawn = [rep draw];
        [NSGraphicsContext restoreGraphicsState];
        NSColor *pixel = [[canvas colorAtX:1 y:1] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
        CHECK(drawn);
        CHECK([pixel redComponent] > 0.95 && [pixel greenComponent] < 0.05 && [pixel blueComponent] < 0.05 && [pixel alphaComponent] > 0.95);
        CGImageRelease(image);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
