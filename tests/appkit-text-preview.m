// NSTextPreview keeps its image, frame and candidate rectangles. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 4, 3, 8, 16, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    CHECK(image != NULL, "the test image exists");

    NSRect frame = NSMakeRect(1, 2, 4, 3);
    NSMutableArray *rects = [NSMutableArray arrayWithObject: [NSValue valueWithRect: NSMakeRect(1, 2, 2, 3)]];
    NSTextPreview *preview = [[NSTextPreview alloc] initWithSnapshotImage: image
                                                        presentationFrame: frame
                                                           candidateRects: rects];
    NSTextPreview *plain = [[NSTextPreview alloc] initWithSnapshotImage: image presentationFrame: frame];
    NSTextPreview *empty = [[NSTextPreview alloc] initWithSnapshotImage: image
                                                      presentationFrame: frame
                                                         candidateRects: [NSArray array]];
    [rects addObject: [NSValue valueWithRect: NSMakeRect(7, 8, 9, 10)]];

    CHECK([preview previewImage] == image && CGImageGetWidth([preview previewImage]) == 4, "the image is kept");
    CHECK(NSEqualRects([preview presentationFrame], frame), "the frame is kept");
    CHECK([[preview candidateRects] count] == 2 &&
                  NSEqualRects([[[preview candidateRects] lastObject] rectValue], NSMakeRect(7, 8, 9, 10)),
          "QUIRK: the caller's array is kept, not copied");
    [rects removeAllObjects];
    CHECK([preview candidateRects] != nil && [[preview candidateRects] count] == 0, "QUIRK: also when emptied");
    CHECK([plain previewImage] == image && NSEqualRects([plain presentationFrame], frame), "the short initializer");
    CHECK([plain candidateRects] == nil, "QUIRK: nil without rectangles");
    CHECK([empty candidateRects] == nil, "QUIRK: nil for an empty array");
    [preview release];
    [plain release];
    [empty release];
    CGImageRelease(image);
    [pool drain];
    printf(failures ? "FAILED\n" : "OK\n");
    return failures ? 1 : 0;
}
