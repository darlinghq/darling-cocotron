// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework OpenGL
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window of an ordinary level, whose contents were drawn once with CoreGraphics (_CGSWindowDrawImage, blue here) and are
// not drawn again, gets a GL context that draws into the whole window (CGLSetSurface on a surface of the window). On
// Wayland the GL surface is a subsurface of the window's surface, which the compositor only shows once the window's surface
// has been committed after the subsurface was made; a program that draws nothing more into its window (a game that draws
// all of its window with GL) must still see what GL swapped. The program prints "STAGE 1" when the GL context has swapped
// red; the harness takes a screenshot and checks that the window is red and has no blue pixel
// (cgl-window-subsurface-shown-wayland.sh). Usage: cgl-window-subsurface-shown (no arguments); needs a compositor.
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
            CGSNewWindow(cid, 0, 0, 0, region, &wid) != kCGErrorSuccess || CGSOrderWindow(cid, wid, 1, 0) != kCGErrorSuccess) {
            printf("FAIL no window\n");
            return 1;
        }
        if (fillBlue(cid, wid) != kCGErrorSuccess) {
            printf("FAIL no window contents\n");
            return 1;
        }
        // The window is shown with its blue contents, and nothing draws into it any more.
        spin(1.5);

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
        printf("DONE\n");
        return 0;
    }
}
