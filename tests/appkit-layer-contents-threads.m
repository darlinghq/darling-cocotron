// Copyright (C) 2026 Darling contributors
//
// Core Animation lets any thread set the contents of a layer (+[CATransaction lock]). Here a second thread replaces the
// contents of the layers of views, again and again, while the main thread draws the views from them: locking the focus on a
// view starts with what its layer shows, and -cacheDisplayInRect:toBitmapImageRep: draws a view without drawing of its own
// as its layer's contents. The old contents have to stay until they are drawn.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

enum { SIDE = 64, SECONDS = 4 };

// Its contents are its own, so unlocking the focus does not set them.
@interface UpdatingView : NSView
@end

@implementation UpdatingView
- (BOOL) wantsUpdateLayer {
    return YES;
}
- (void) updateLayer {
}
@end

static CALayer *layer;
static int stop;

// One colour all over; the memory of a released picture has other values.
static CGImageRef createPicture(CGFloat red) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, SIDE, SIDE, 8, 0, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGContextSetRGBFillColor(context, red, 0, 0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, SIDE, SIDE));
    CGImageRef picture = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return picture;
}

static void *setContents(void *ignored) {
    for (int i = 0; !__atomic_load_n(&stop, __ATOMIC_ACQUIRE); i++) {
        @autoreleasepool {
            CGImageRef picture = createPicture(i & 1);
            [layer setContents: (id) picture];
            CGImageRelease(picture);
        }
    }
    return NULL;
}

static void run(NSView *view, const char *what, void (^draw)(void)) {
    layer = [view layer];
    stop = 0;
    // The view has something to show from the start.
    CGImageRef picture = createPicture(0);
    [layer setContents: (id) picture];
    CGImageRelease(picture);
    pthread_t thread;
    pthread_create(&thread, NULL, setContents, NULL);
    int rounds = 0;
    for (NSDate *end = [NSDate dateWithTimeIntervalSinceNow: SECONDS]; [end timeIntervalSinceNow] > 0; rounds++) {
        @autoreleasepool {
            draw();
        }
    }
    __atomic_store_n(&stop, 1, __ATOMIC_RELEASE);
    pthread_join(thread, NULL);
    printf("ok: %s, drawn %d times\n", what, rounds);
    fflush(stdout);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        int only = argc > 1 ? atoi(argv[1]) : 0; // 1 or 2: that part only
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, SIDE, SIDE);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, SIDE, SIDE)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];

        if (only == 0 || only == 1) {
            UpdatingView *updating = [[UpdatingView alloc] initWithFrame: frame];
            [updating setWantsLayer: YES];
            [[window contentView] addSubview: updating];
            run(updating, "the focus locked on a view", ^{
                [updating lockFocus];
                [updating unlockFocus];
            });
            [updating removeFromSuperview];
        }

        NSView *plain = [[NSView alloc] initWithFrame: frame];
        [plain setWantsLayer: YES];
        [[window contentView] addSubview: plain];
        if (only == 0 || only == 2) {
            NSBitmapImageRep *cache = [plain bitmapImageRepForCachingDisplayInRect: frame];
            run(plain, "a view without drawing of its own, into a bitmap", ^{
                [plain cacheDisplayInRect: frame toBitmapImageRep: cache];
            });
        }
        printf("ALL PASSED\n");
        return 0;
    }
}
