// CFLAGS: -framework Foundation -framework CoreGraphics -framework CoreFoundation
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A modal window stays in front of the program's other windows when the user clicks one of them (raw windows, no
// AppKit): a document window (blue) at the normal level and a smaller window (red) at kCGModalPanelWindowLevel, which the
// compositor places. Prints "READY" once both are shown and stays for DURATION seconds (default 20), while
// coregraphics-modal-click.sh clicks the document window and looks at the screen.
// With BLOCKED, the program handles no events for that many seconds after "READY", for coregraphics-modal-focus.sh.
// Usage: coregraphics-modal-click [DURATION [BLOCKED]]
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreGraphics/CGSConnection.h>
#import <CoreGraphics/CGSWindow.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdio.h>
#include <stdlib.h>


extern CGError _CGSWindowDrawImage(CGSConnectionID connection, CGSWindowID window, CGImageRef image, CGPoint origin);

static void spin(NSTimeInterval seconds) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}

static CGSWindowID show(CGSize size, CGWindowLevel level, CGFloat red, CGFloat blue) {
    CGSConnectionID connection = CGSMainConnectionID();
    CGRect rect = CGRectMake(100, 100, size.width, size.height);
    CGSRegionRef region = NULL;
    CGSWindowID window = 0;
    if (CGSNewRegionWithRect(&rect, &region) != kCGErrorSuccess ||
        CGSNewWindow(connection, 2, 0, 0, region, &window) != kCGErrorSuccess)
        return 0;
    CGSSetWindowLevel(connection, window, level);
    CGSOrderWindow(connection, window, kCGSOrderAbove, 0);
    spin(0.5);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, size.width, size.height, 8, 0, space,
                                                 kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(context, red, 0, blue, 1);
    CGContextFillRect(context, CGRectMake(0, 0, size.width, size.height));
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    _CGSWindowDrawImage(connection, window, image, CGPointZero);
    CGImageRelease(image);
    spin(0.5);
    return window;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (CGSMainConnectionID() == 0) {
            printf("FAIL: no connection to the window system\n");
            return 1;
        }
        if (show(CGSizeMake(640, 480), kCGNormalWindowLevel, 0, 1) == 0 ||
            show(CGSizeMake(300, 150), kCGModalPanelWindowLevel, 1, 0) == 0) {
            printf("FAIL: no windows\n");
            return 1;
        }
        printf("READY\n");
        fflush(stdout);
        if (argc > 2)
            [NSThread sleepForTimeInterval: atof(argv[2])];
        spin(argc > 1 ? atof(argv[1]) : 20);
    }
    return 0;
}
