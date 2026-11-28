// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework OpenGL
/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window of a process that draws into it with CoreGraphics (_CGSWindowDrawImage) and has a GL context draw into the whole
// window (CGLSetSurface on the window's own surface) shows what the GL context swapped: a later flush of the window's CG
// contents (blue here) must not replace it with a buffer of those contents. The program prints "STAGE 1" when the GL context
// has swapped red, and "STAGE 2" after the CG contents were flushed again; the harness takes a screenshot at each and
// checks that the window is red (cgl-window-drawable-shown-wayland.sh). The window is at the main menu level, so it is a layer
// surface: the GL surface is the window's own, not a subsurface above it. Usage: cgl-window-drawable-shown (no arguments); needs a compositor.
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#include <OpenGL/OpenGL.h>
#include <OpenGL/CGLInternal.h>
#include <OpenGL/gl.h>
#include <stdio.h>


static void spin(double seconds) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}

// Shows blue contents: the whole window's image is drawn again.
static CGError fillBlue(CGSConnectionID cid, CGSWindowID wid) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 300, 200, 8, 0, space, kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(context, 0, 0, 1, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 300, 200));
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGError error = _CGSWindowDrawImage(cid, wid, image, CGPointZero);
    CGImageRelease(image);
    return error;
}

int main(void) {
    @autoreleasepool {
        // The OpenGL framework's window system setup comes with AppKit's.
        [NSApplication sharedApplication];
        CGSConnectionID cid = CGSMainConnectionID();
        CGRect frame = CGRectMake(100, 100, 300, 200);
        CGSRegionRef region = NULL;
        CGSWindowID wid = 0;
        if (cid == 0 || CGSNewRegionWithRect(&frame, &region) != kCGErrorSuccess ||
            CGSNewWindow(cid, 0, 0, 0, region, &wid) != kCGErrorSuccess || CGSSetWindowLevel(cid, wid, kCGMainMenuWindowLevel) != kCGErrorSuccess ||
            CGSOrderWindow(cid, wid, 1, 0) != kCGErrorSuccess) {
            printf("FAIL no window\n");
            return 1;
        }
        if (fillBlue(cid, wid) != kCGErrorSuccess) {
            printf("FAIL no window contents\n");
            return 1;
        }
        spin(1.0);

        CGLPixelFormatAttribute attributes[] = {kCGLPFADoubleBuffer, kCGLPFAColorSize, 24, 0};
        CGLPixelFormatObj format = NULL;
        GLint count = 0;
        CGLContextObj gl = NULL;
        if (CGLChoosePixelFormat(attributes, &format, &count) != kCGLNoError || format == NULL ||
            CGLCreateContext(format, NULL, &gl) != kCGLNoError || gl == NULL) {
            printf("FAIL no GL context\n");
            return 1;
        }
        CGSSurfaceID sid = 0;
        if (CGSAddSurface(cid, wid, &sid) != kCGErrorSuccess || sid == 0 ||
            CGSSetSurfaceBounds(cid, wid, sid, CGRectMake(0, 0, 300, 200)) != kCGErrorSuccess ||
            CGSOrderSurface(cid, wid, sid, 1, 0) != kCGErrorSuccess) {
            printf("FAIL no surface for the window\n");
            return 1;
        }
        if (CGLSetSurface(gl, cid, wid, sid) != kCGLNoError || CGLSetCurrentContext(gl) != kCGLNoError) {
            printf("FAIL no GL surface for the window\n");
            return 1;
        }
        glViewport(0, 0, 300, 200);
        glClearColor(1, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        CGLFlushDrawable(gl);
        spin(1.5);
        printf("STAGE 1\n");
        fflush(stdout);
        spin(2.0);

        // The window's own contents are drawn again.
        fillBlue(cid, wid);
        spin(1.5);
        printf("STAGE 2\n");
        fflush(stdout);
        spin(2.0);
        printf("DONE\n");
        return 0;
    }
}
