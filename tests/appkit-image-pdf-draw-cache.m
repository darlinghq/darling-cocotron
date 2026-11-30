// An image with a PDF representation is drawn through a window-backed cache. Drawing it again must
// reuse that cache: making a window per draw bumps the process-wide layout generation (the window's
// content view is built and resized), so every window lays out again, and the image keeps a new
// unused cached representation for each draw. What a draw shows must still follow the source rectangle,
// the page and the representation's size. Prints PASS, or FAIL lines and exit status 1.
#import <AppKit/AppKit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern uint64_t DarlingLayoutGeneration(void);

static int failures;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            printf("FAIL line %d: ", __LINE__); \
            printf(__VA_ARGS__); \
            printf("\n"); \
            failures++; \
        } \
    } while (0)

enum Color { Red, Green };

// A 16 x 16 PDF with one page for each content stream, each page drawing in PDF operators.
static NSData *pdfOfPages(NSArray *contents) {
    NSMutableData *pdf = [NSMutableData data];
    NSUInteger count = [contents count];
    NSUInteger *offsets = calloc(3 + 2 * count, sizeof *offsets);
    char object[512];
    int n;
    const char *header = "%PDF-1.4\n";
    [pdf appendBytes: header length: strlen(header)];
    NSMutableString *kids = [NSMutableString string];
    for (NSUInteger i = 0; i < count; i++)
        [kids appendFormat: @"%lu 0 R ", (unsigned long) (3 + 2 * i)];
    offsets[1] = [pdf length];
    n = snprintf(object, sizeof object, "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n");
    [pdf appendBytes: object length: n];
    offsets[2] = [pdf length];
    n = snprintf(object, sizeof object, "2 0 obj\n<< /Type /Pages /Kids [%s] /Count %lu >>\nendobj\n", [kids UTF8String],
                 (unsigned long) count);
    [pdf appendBytes: object length: n];
    for (NSUInteger i = 0; i < count; i++) {
        const char *content = [[contents objectAtIndex: i] UTF8String];
        offsets[3 + 2 * i] = [pdf length];
        n = snprintf(object, sizeof object,
                     "%lu 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 16 16] /Contents %lu 0 R >>\nendobj\n",
                     (unsigned long) (3 + 2 * i), (unsigned long) (4 + 2 * i));
        [pdf appendBytes: object length: n];
        offsets[4 + 2 * i] = [pdf length];
        n = snprintf(object, sizeof object, "%lu 0 obj\n<< /Length %zu >>\nstream\n%s\nendstream\nendobj\n",
                     (unsigned long) (4 + 2 * i), strlen(content), content);
        [pdf appendBytes: object length: n];
    }
    NSUInteger xref = [pdf length];
    n = snprintf(object, sizeof object, "xref\n0 %lu\n0000000000 65535 f \n", (unsigned long) (3 + 2 * count));
    [pdf appendBytes: object length: n];
    for (NSUInteger i = 1; i < 3 + 2 * count; i++) {
        n = snprintf(object, sizeof object, "%010lu 00000 n \n", (unsigned long) offsets[i]);
        [pdf appendBytes: object length: n];
    }
    n = snprintf(object, sizeof object, "trailer\n<< /Size %lu /Root 1 0 R >>\nstartxref\n%lu\n%%%%EOF\n",
                 (unsigned long) (3 + 2 * count), (unsigned long) xref);
    [pdf appendBytes: object length: n];
    free(offsets);
    return pdf;
}

#define LEFT_RED_RIGHT_GREEN @"1 0 0 rg 0 0 8 16 re f 0 1 0 rg 8 0 8 16 re f"

static NSPDFImageRep *repOf(NSArray *contents) {
    return [NSPDFImageRep imageRepWithData: pdfOfPages(contents)];
}

static NSImage *imageOfRep(NSImageRep *rep) {
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
    [image addRepresentation: rep];
    return image;
}

static NSBitmapImageRep *draw(NSImage *image, NSRect from) {
    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                        pixelsWide: 16
                                                                        pixelsHigh: 16
                                                                     bitsPerSample: 8
                                                                   samplesPerPixel: 4
                                                                          hasAlpha: YES
                                                                          isPlanar: NO
                                                                    colorSpaceName: NSCalibratedRGBColorSpace
                                                                       bytesPerRow: 0
                                                                      bitsPerPixel: 0] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: bitmap]];
    [image drawInRect: NSMakeRect(0, 0, 16, 16) fromRect: from operation: NSCompositeSourceOver fraction: 1.0];
    [NSGraphicsContext restoreGraphicsState];
    return bitmap;
}

// The colour at a pixel (colour management moves the channels a little).
static BOOL isColor(NSBitmapImageRep *bitmap, int x, enum Color color) {
    NSColor *c = [[bitmap colorAtX: x y: 8] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    CGFloat red = color == Red ? 1 : 0, green = color == Green ? 1 : 0;
    return [c alphaComponent] > 0.9 && ABS([c redComponent] - red) < 0.2 && ABS([c greenComponent] - green) < 0.2 &&
           [c blueComponent] < 0.15;
}

// What a draw shows: the colours at x = 2 and x = 13.
static BOOL shows(NSImage *image, NSRect from, enum Color left, enum Color right) {
    NSBitmapImageRep *bitmap = draw(image, from);
    return isColor(bitmap, 2, left) && isColor(bitmap, 13, right);
}

static uint64_t generation;
static void markGeneration(void) {
    generation = DarlingLayoutGeneration();
}
static void checkNoBump(const char *label) {
    CHECK(DarlingLayoutGeneration() == generation, "%s: the draws bumped the layout generation %llu times", label,
          (unsigned long long) (DarlingLayoutGeneration() - generation));
}

static NSRect leftHalf = {{0, 0}, {8, 16}};
static NSRect rightHalf = {{8, 0}, {8, 16}};

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // Whole image: two colours, so a flipped or wrongly scaled cache shows.
        NSImage *image = imageOfRep(repOf(@[ LEFT_RED_RIGHT_GREEN ]));
        CHECK(shows(image, NSZeroRect, Red, Green), "pdf: first draw");
        markGeneration();
        for (int i = 0; i < 10; i++)
            CHECK(shows(image, NSZeroRect, Red, Green), "pdf: draw %d", i);
        checkNoBump("pdf");
        CHECK([[image representations] count] == 1, "pdf: draws left %lu representations on the image",
              (unsigned long) [[image representations] count]);

        // Two source rectangles of one size at different origins are two cache entries.
        CHECK(shows(image, leftHalf, Red, Red), "parts: left");
        CHECK(shows(image, rightHalf, Green, Green), "parts: right");
        markGeneration();
        for (int i = 0; i < 4; i++) {
            CHECK(shows(image, leftHalf, Red, Red), "parts: left again %d", i);
            CHECK(shows(image, rightHalf, Green, Green), "parts: right again %d", i);
        }
        checkNoBump("parts");

        // A page of the representation is a cache entry too, and changing it needs no call on the image.
        NSPDFImageRep *pages = repOf(@[ @"1 0 0 rg 0 0 16 16 re f", @"0 1 0 rg 0 0 16 16 re f" ]);
        NSImage *paged = imageOfRep(pages);
        CHECK(shows(paged, NSZeroRect, Red, Red), "page 0");
        [pages setCurrentPage: 1];
        CHECK(shows(paged, NSZeroRect, Green, Green), "page 1 after page 0");
        markGeneration();
        for (int i = 0; i < 4; i++) {
            [pages setCurrentPage: 0];
            CHECK(shows(paged, NSZeroRect, Red, Red), "page 0 again %d", i);
            [pages setCurrentPage: 1];
            CHECK(shows(paged, NSZeroRect, Green, Green), "page 1 again %d", i);
        }
        checkNoBump("pages");

        // The representation's own size changes what the same source rectangle shows.
        NSPDFImageRep *sized = repOf(@[ LEFT_RED_RIGHT_GREEN ]);
        NSImage *resized = imageOfRep(sized);
        NSRect whole = NSMakeRect(0, 0, 16, 16);
        CHECK(shows(resized, whole, Red, Green), "rep size: before");
        [sized setSize: NSMakeSize(32, 32)];
        CHECK(shows(resized, whole, Red, Red), "rep size: after setSize: shows the lower left of the page");

        // Another representation replaces the PDF.
        NSImage *replaced = imageOfRep(repOf(@[ LEFT_RED_RIGHT_GREEN ]));
        CHECK(shows(replaced, NSZeroRect, Red, Green), "replaced: before");
        [replaced removeRepresentation: [[replaced representations] objectAtIndex: 0]];
        [replaced addRepresentation: repOf(@[ @"0 1 0 rg 0 0 16 16 re f" ])];
        CHECK(shows(replaced, NSZeroRect, Green, Green), "replaced: after");

        // A nine-part image draws nine source rectangles for each draw: all of them stay cached.
        NSImage *nine = imageOfRep(repOf(@[ LEFT_RED_RIGHT_GREEN ]));
        [nine setCapInsets: NSEdgeInsetsMake(4, 4, 4, 4)];
        CHECK(shows(nine, NSZeroRect, Red, Green), "nine part: first draw");
        markGeneration();
        for (int i = 0; i < 4; i++)
            CHECK(shows(nine, NSZeroRect, Red, Green), "nine part: draw %d", i);
        checkNoBump("nine part");
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
