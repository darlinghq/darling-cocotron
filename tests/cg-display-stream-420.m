// Copyright (C) 2026 Darling contributors
//
// Frames of a display stream in the formats 420v and 420f: two planes, with the matrix that the properties name. A window
// shows six colours; Y, Cb and Cr are those of ITU-R BT.601, BT.709 and SMPTE 240M (E'Y = Kr R + Kg G + Kb B, in 8 bits 16 to 235 and
// 16 to 240, or the whole range). A chroma sample on the edge of two colours is their average. An unknown matrix makes no stream. Needs a window system that lets the screen be read.

#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CGDisplayStream.h>
#import <IOSurface/IOSurfaceRef.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static const double colours[6][3] = { {1, 0, 0}, {0, 1, 0}, {0, 0, 1}, {1, 1, 1}, {0, 0, 0}, {0.2, 0.4, 0.6} };

@interface Colours : NSView
@end
@implementation Colours
- (void) drawRect: (NSRect) rect {
    for (int i = 0; i < 6; i++) {
        [[NSColor colorWithDeviceRed: colours[i][0] green: colours[i][1] blue: colours[i][2] alpha: 1] set];
        NSRectFill(NSMakeRect(20 * i, 0, 20, 40));
    }
}
@end

// Y, Cb and Cr of a colour, not rounded
static void convert(const double *c, BOOL full, double kr, double kb, double result[3]) {
    double e = kr * c[0] + (1 - kr - kb) * c[1] + kb * c[2];
    result[0] = full ? 255 * e : 16 + 219 * e;
    result[1] = 128 + (full ? 255 : 224) * (c[2] - e) / (2 * (1 - kb));
    result[2] = 128 + (full ? 255 : 224) * (c[0] - e) / (2 * (1 - kr));
}

static void run(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while (end.timeIntervalSinceNow > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event) [NSApp sendEvent: event];
    }
}

static void look(CGRect area, int32_t format, CFStringRef matrix, double kr, double kb) {
    BOOL full = format == '420f';
    NSMutableDictionary *properties = [NSMutableDictionary dictionary];
    properties[(id) kCGDisplayStreamSourceRect] = [(id) CGRectCreateDictionaryRepresentation(area) autorelease];
    if (matrix != NULL)
        properties[(id) kCGDisplayStreamYCbCrMatrix] = (id) matrix;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_queue_t queue = dispatch_queue_create("frames", NULL);
    __block BOOL seen = NO;
    // An odd size: the chroma of the last column and row is there too.
    CGDisplayStreamRef stream = CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), 119, 39, format,
        (CFDictionaryRef) properties, queue,
        ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {
            if (status != kCGDisplayStreamFrameStatusFrameComplete || seen) return;
            seen = YES;
            CHECK(IOSurfaceGetPixelFormat(surface) == (OSType) format && IOSurfaceGetPlaneCount(surface) == 2);
            CHECK(IOSurfaceGetWidthOfPlane(surface, 0) == 119 && IOSurfaceGetHeightOfPlane(surface, 0) == 39);
            CHECK(IOSurfaceGetWidthOfPlane(surface, 1) == 60 && IOSurfaceGetHeightOfPlane(surface, 1) == 20);
            IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
            for (int i = 0; i < 6; i++) {
                size_t x = 20 * i + 10, y = 38;
                const uint8_t *luma = (uint8_t *) IOSurfaceGetBaseAddressOfPlane(surface, 0)
                    + y * IOSurfaceGetBytesPerRowOfPlane(surface, 0) + x;
                const uint8_t *chroma = (uint8_t *) IOSurfaceGetBaseAddressOfPlane(surface, 1)
                    + y / 2 * IOSurfaceGetBytesPerRowOfPlane(surface, 1) + x / 2 * 2;
                double expected[3], next[3];
                convert(colours[i], full, kr, kb, expected);
                printf("%s %s colour %d: %d %d %d, expected %.1f %.1f %.1f\n", full ? "420f" : "420v",
                    matrix != NULL ? ((NSString *) matrix).UTF8String : "no matrix", i, luma[0], chroma[0], chroma[1],
                    expected[0], expected[1], expected[2]);
                CHECK(fabs(luma[0] - expected[0]) <= 1 && fabs(chroma[0] - MIN(expected[1], 255)) <= 1 &&
                      fabs(chroma[1] - MIN(expected[2], 255)) <= 1);
                if (i == 5) continue;
                // The last column of this colour and the first of the next one
                convert(colours[i + 1], full, kr, kb, next);
                chroma += 8;
                CHECK(fabs(chroma[0] - (expected[1] + next[1]) / 2) <= 1 && fabs(chroma[1] - (expected[2] + next[2]) / 2) <= 1);
            }
            IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
            dispatch_semaphore_signal(done);
        });
    CHECK(stream != NULL);
    if (stream == NULL) return;
    CHECK(CGDisplayStreamStart(stream) == kCGErrorSuccess);
    CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
    CGDisplayStreamStop(stream);
    dispatch_sync(queue, ^{});
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 120, 40)
            styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
        window.contentView = [[[Colours alloc] initWithFrame: NSZeroRect] autorelease];
        window.level = NSScreenSaverWindowLevel;
        [window makeKeyAndOrderFront: nil];
        run(1.5);
        // The colours change at odd columns of the frame.
        CGRect area = CGRectMake(101, CGDisplayBounds(CGMainDisplayID()).size.height - 140, 119, 39);
        int32_t formats[] = { '420v', '420f' };
        for (int i = 0; i < 2; i++) {
            look(area, formats[i], kCGDisplayStreamYCbCrMatrix_ITU_R_601_4, 0.299, 0.114);
            look(area, formats[i], kCGDisplayStreamYCbCrMatrix_ITU_R_709_2, 0.2126, 0.0722);
            look(area, formats[i], kCGDisplayStreamYCbCrMatrix_SMPTE_240M_1995, 0.212, 0.087);
        }
        const void *key = kCGDisplayStreamYCbCrMatrix, *value = CFSTR("unknown");
        CFDictionaryRef unknown = CFDictionaryCreate(NULL, &key, &value, 1, &kCFTypeDictionaryKeyCallBacks,
                                                     &kCFTypeDictionaryValueCallBacks);
        CHECK(CGDisplayStreamCreateWithDispatchQueue(CGMainDisplayID(), 16, 16, '420v', unknown, dispatch_get_main_queue(),
            ^(CGDisplayStreamFrameStatus status, uint64_t time, IOSurfaceRef surface, CGDisplayStreamUpdateRef update) {}) == NULL);
        printf(failures ? "FAILED\n" : "PASSED\n");
    }
    return failures != 0;
}
