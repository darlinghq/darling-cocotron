/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// The guest side of coregraphics.py: toplevel windows of the UI layer (CGSWindow.h) of the kind kCGSToplevelKindPlaced,
// without AppKit, that do what the lines on the standard input say:
//   show RRGGBB X Y W H             shows the window, which has that color, at the frame (y up)
//   frame RRGGBB X Y W H            gives it the frame
//   move-to-output RRGGBB X Y W H   the same, for a frame on another display: once the window was told that its surface
//                                   cannot follow, it is hidden and shown
//   keys RRGGBB X Y W H             shows it as a window that takes keyboard input
//   held                            answers "HELD 1" when the process sees the A key held down, "HELD 0" when not
//   hide RRGGBB
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>

// See CGSWindow.h.
enum { KindPlaced = 8, EventDisplayLeft = 26, OrderIn = 1, OrderOut = 0 };
typedef struct {
    int kind;
    bool acceptsKeyboardInput, takesFocusWhenShown, skipsTaskList, nonactivating, aboveFullscreen;
    id transientFor;
    bool owned;
    CGRect ownedRect;
} ToplevelHints;
typedef struct {
    CGRect frame;
    bool unmanaged, translucent;
} ToplevelAttributes;
typedef struct {
    int kind; // and more
} ToplevelEvent;

@protocol ToplevelWindow
- (void) setToplevelEventProc: (void (*)(id, const ToplevelEvent *, void *)) proc info: (void *) info;
- (CGError) setToplevelHints: (const ToplevelHints *) hints;
- (CGError) setToplevelFrame: (CGRect) frame;
- (CGError) orderWindow: (int) place relativeTo: (id) other;
- (CGError) drawImage: (CGImageRef) image atPoint: (CGPoint) origin;
@end

static id<ToplevelWindow> window;
static BOOL displayLeft;

static void event(id sender, const ToplevelEvent *event, void *info) {
    if (event->kind == EventDisplayLeft)
        displayLeft = YES;
}

static void draw(unsigned color, CGSize size) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, size.width, size.height, 8, 0, space,
                                                 kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGContextSetRGBFillColor(context, (color >> 16) / 255.0, (color >> 8 & 255) / 255.0, (color & 255) / 255.0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, size.width, size.height));
    CGImageRef image = CGBitmapContextCreateImage(context);
    [window drawImage: image atPoint: CGPointZero];
    CGImageRelease(image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    puts("READY");
    fflush(stdout);
    for (char line[200]; fgets(line, sizeof(line), stdin) != NULL;) {
        char command[20];
        unsigned color;
        double x = 0, y = 0, width = 0, height = 0;
        sscanf(line, "%19s %x %lf %lf %lf %lf", command, &color, &x, &y, &width, &height);
        CGRect frame = CGRectMake(x, y, width, height);
        if (strcmp(command, "held") == 0) {
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.5, false);
            bool (*held)(int, unsigned short) = dlsym(RTLD_DEFAULT, "CGEventSourceKeyState");
            printf("HELD %d\nDONE\n", held(0 /* combined session state */, 0 /* kVK_ANSI_A */));
            fflush(stdout);
            continue;
        }
        BOOL keys = strcmp(command, "keys") == 0;
        if (window == nil) {
            id<ToplevelWindow> (*make)(const ToplevelAttributes *) = dlsym(RTLD_DEFAULT, "_CGSNewToplevelWindow");
            ToplevelAttributes attributes = {frame, false, true};
            window = make(&attributes);
            [window setToplevelEventProc: event info: NULL];
        }
        displayLeft = NO;
        if (strcmp(command, "hide") != 0)
            [window setToplevelFrame: frame];
        if (strcmp(command, "hide") == 0 || displayLeft)
            [window orderWindow: OrderOut relativeTo: nil];
        if (strcmp(command, "show") == 0 || keys || displayLeft) {
            ToplevelHints hints = {.kind = KindPlaced, .acceptsKeyboardInput = keys, .ownedRect = CGRectNull};
            [window setToplevelHints: &hints];
            [window orderWindow: OrderIn relativeTo: nil];
        }
        if (strcmp(command, "hide") != 0)
            draw(color, frame.size);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.5, false);
        puts("DONE");
        fflush(stdout);
    }
    [pool release];
    return 0;
}
