// An image with a PDF representation is drawn through a window-backed cache. Drawing it again must
// reuse that cache: making a window per draw bumps the process-wide layout generation (the window's
// content view is built and resized), so every window lays out again, and the image keeps a new
// unused cached representation for each draw. Prints PASS, or FAIL lines and exit status 1.
#import <AppKit/AppKit.h>
#include <stdint.h>
#include <stdio.h>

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

// A one page 16 x 16 PDF filled with one colour.
static NSData *pdfFilledWith(const char *color) {
    NSMutableData *pdf = [NSMutableData data];
    NSUInteger offsets[5] = {0};
    char content[64];
    snprintf(content, sizeof content, "%s rg 0 0 16 16 re f", color);
    const char *header = "%PDF-1.4\n";
    [pdf appendBytes: header length: strlen(header)];
    char object[256];
    int n;
    const char *bodies[3] = {
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 16 16] /Contents 4 0 R >>",
    };
    for (int i = 0; i < 3; i++) {
        offsets[i + 1] = [pdf length];
        n = snprintf(object, sizeof object, "%d 0 obj\n%s\nendobj\n", i + 1, bodies[i]);
        [pdf appendBytes: object length: n];
    }
    offsets[4] = [pdf length];
    n = snprintf(object, sizeof object, "4 0 obj\n<< /Length %zu >>\nstream\n%s\nendstream\nendobj\n", strlen(content),
                 content);
    [pdf appendBytes: object length: n];
    NSUInteger xref = [pdf length];
    n = snprintf(object, sizeof object, "xref\n0 5\n0000000000 65535 f \n");
    [pdf appendBytes: object length: n];
    for (int i = 1; i <= 4; i++) {
        n = snprintf(object, sizeof object, "%010lu 00000 n \n", (unsigned long) offsets[i]);
        [pdf appendBytes: object length: n];
    }
    n = snprintf(object, sizeof object, "trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n%lu\n%%%%EOF\n",
                 (unsigned long) xref);
    [pdf appendBytes: object length: n];
    return pdf;
}

static NSImage *imageOfPDF(const char *color) {
    NSPDFImageRep *rep = [NSPDFImageRep imageRepWithData: pdfFilledWith(color)];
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

static BOOL isColor(NSBitmapImageRep *bitmap, CGFloat red, CGFloat green) {
    NSColor *c = [[bitmap colorAtX: 4 y: 4] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    return [c alphaComponent] > 0.9 && ABS([c redComponent] - red) < 0.2 && ABS([c greenComponent] - green) < 0.2 &&
           [c blueComponent] < 0.15;
}

// Draws the image again and again; after the first draw none of them may change the layout generation
// or give the image another representation.
static void checkRepeatedDraws(const char *label, NSImage *image, NSRect from, CGFloat red, CGFloat green) {
    CHECK(isColor(draw(image, from), red, green), "%s: first draw has the wrong pixels", label);
    uint64_t generation = DarlingLayoutGeneration();
    NSUInteger reps = [[image representations] count];
    for (int i = 0; i < 10; i++)
        CHECK(isColor(draw(image, from), red, green), "%s: draw %d has the wrong pixels", label, i);
    CHECK(DarlingLayoutGeneration() == generation, "%s: ten more draws bumped the layout generation %llu times", label,
          (unsigned long long) (DarlingLayoutGeneration() - generation));
    CHECK([[image representations] count] == reps, "%s: ten more draws added %lu representations", label,
          (unsigned long) ([[image representations] count] - reps));
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSImage *image = imageOfPDF("1 0 0");
        checkRepeatedDraws("pdf", image, NSZeroRect, 1, 0);

        // What the cache holds follows the image: another representation shows up in the next draw.
        NSPDFImageRep *old = [[image representations] objectAtIndex: 0];
        [image removeRepresentation: old];
        [image addRepresentation: [NSPDFImageRep imageRepWithData: pdfFilledWith("0 1 0")]];
        checkRepeatedDraws("replaced pdf", image, NSZeroRect, 0, 1);

        NSImage *flipped = imageOfPDF("1 0 0");
        [flipped setFlipped: YES];
        checkRepeatedDraws("flipped pdf", flipped, NSZeroRect, 1, 0);

        checkRepeatedDraws("pdf part", imageOfPDF("1 0 0"), NSMakeRect(0, 0, 8, 8), 1, 0);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
