// NSTextPreview keeps its image, frame and candidate rectangles. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 4, 3, 8, 16, space, kCGImageAlphaPremultipliedLast);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    CHECK(image != NULL, "the test image exists");

    NSRect frame = NSMakeRect(1, 2, 4, 3);
    NSMutableArray *rects = [NSMutableArray arrayWithObject: [NSValue valueWithRect: NSMakeRect(1, 2, 2, 3)]];
    CFIndex before = CFGetRetainCount(image);
    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
    NSTextPreview *preview = [[NSTextPreview alloc] initWithSnapshotImage: image
                                                        presentationFrame: frame
                                                           candidateRects: rects];
    NSTextPreview *plain = [[NSTextPreview alloc] initWithSnapshotImage: image presentationFrame: frame];
    [inner drain];
    [rects removeAllObjects];

    CHECK([preview previewImage] == image && CGImageGetWidth([preview previewImage]) == 4, "the image is kept");
    CHECK(NSEqualRects([preview presentationFrame], frame), "the frame is kept");
    CHECK([[preview candidateRects] count] == 1 &&
                  NSEqualRects([[[preview candidateRects] lastObject] rectValue], NSMakeRect(1, 2, 2, 3)),
          "the rectangles are copied");
    CHECK([plain previewImage] == image && NSEqualRects([plain presentationFrame], frame), "the short initializer");
    CHECK([plain candidateRects] != nil && [[plain candidateRects] count] == 0, "GUESS: no rectangles by default");

    CHECK(CFGetRetainCount(image) == before + 2, "each preview retains the image");
    [preview release];
    [plain release];
    CHECK(CFGetRetainCount(image) == before, "and releases it");
    CGImageRelease(image);
    [pool drain];
    printf(failures ? "FAILED\n" : "OK\n");
    return failures ? 1 : 0;
}
