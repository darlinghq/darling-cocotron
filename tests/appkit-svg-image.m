// Copyright (C) 2026 Darling contributors
//
// NSImage opens SVG documents: which data it takes, the size it gives, and that it draws sharp at any size.
//
// Usage: appkit-svg-image [noview]
// With noview it needs no view; that part was checked on macOS 26.7.3. The rest tints a template image in an NSImageView.
//
// Build: clang -framework AppKit -framework CoreGraphics appkit-svg-image.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "ok" : "FAIL", what);
    failures += !ok;
}

#define SVG "<svg xmlns=\"http://www.w3.org/2000/svg\" "
#define BOX "width=\"40\" height=\"20\">"
#define RECT "<rect width=\"80\" height=\"40\" fill=\"#ff0000\"/></svg>"
// A square with a square hole, around the origin.
#define FRAME SVG "width=\"40\" height=\"40\" viewBox=\"-10 -20 20 20\"><path fill=\"currentColor\" fill-rule=\"evenodd\" " \
    "d=\"M-10 -20L10 -20L10 0L-10 0ZM-5 -15L5 -15L5 -5L-5 -5Z\"/></svg>"

static NSData *dataOf(const char *text) {
    return [NSData dataWithBytes: text length: strlen(text)];
}

static NSImage *imageOf(const char *text) {
    return [[[NSImage alloc] initWithData: dataOf(text)] autorelease];
}

static void checkSize(const char *what, const char *text, CGFloat width, CGFloat height) {
    NSImage *image = imageOf(text);
    NSSize size = [image size];
    if (image == nil || size.width != width || size.height != height)
        printf("  %s: %g x %g\n", image == nil ? "nil" : "size", size.width, size.height);
    expect(image != nil && size.width == width && size.height == height, what);
}

static void checkNil(const char *what, NSData *data) {
    expect([[[NSImage alloc] initWithData: data] autorelease] == nil && [NSImageRep imageRepClassForData: data] == Nil, what);
}

static unsigned char pixels[200 * 200 * 4];
static int pixelsWide;

// Makes an empty bitmap the current context.
static void begin(int width, int height, BOOL flipped) {
    memset(pixels, 0, sizeof pixels);
    pixelsWide = width;
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, colorSpace,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (flipped) {
        CGContextTranslateCTM(context, 0, height);
        CGContextScaleCTM(context, 1, -1);
    }
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithGraphicsPort: context flipped: flipped]];
    CGContextRelease(context);
}

// The pixel, from the top left, as RRGGBBAA.
static unsigned pixel(int x, int y) {
    unsigned char *p = pixels + (y * pixelsWide + x) * 4;
    return (unsigned) p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3];
}

// Whether the frame fills the bitmap, black, without one partly covered pixel in the middle row.
static BOOL showsFrame(int side) {
    for (int x = 0; x < side; x++) {
        BOOL hole = x >= side / 4 && x < side * 3 / 4;
        if (pixel(x, side / 2) != (hole ? 0 : 0xff))
            return NO;
    }
    return pixel(side / 2, 1) == 0xff && pixel(side / 2, side - 2) == 0xff;
}

static void checkData(void) {
    checkSize("width and height", SVG "width=\"40\" height=\"20\" viewBox=\"0 0 80 40\">" RECT, 40, 20);
    checkSize("the size of the view box", SVG "viewBox=\"3 5 30 20\">" RECT, 30, 20);
    checkSize("a width and a view box", SVG "width=\"60\" viewBox=\"0 0 30 20\">" RECT, 60, 20);
    checkSize("percentages", SVG "width=\"100%\" height=\"50%\" viewBox=\"0 0 30 20\">" RECT, 30, 10);
    checkSize("fractions", SVG "width=\"16.5\" height=\"9.25\">" RECT, 16.5, 9.25);

    checkSize("an XML declaration", "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" SVG BOX RECT, 40, 20);
    checkSize("a comment", "<!-- a comment -->\n" SVG BOX RECT, 40, 20);
    checkSize("white space", "\n\n  " SVG BOX RECT, 40, 20);
    checkSize("a byte order mark", "\xef\xbb\xbf<?xml version=\"1.0\" encoding=\"UTF-8\"?>" SVG BOX RECT, 40, 20);
    checkSize("a document type", "<!DOCTYPE svg PUBLIC \"-//W3C//DTD SVG 1.1//EN\" "
              "\"http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd\">" SVG BOX RECT, 40, 20);
    NSImage *wide = [[[NSImage alloc]
        initWithData: [@SVG BOX RECT dataUsingEncoding: NSUTF16StringEncoding]] autorelease];
    expect([wide size].width == 40, "UTF-16");

    checkNil("no data", [NSData data]);
    checkNil("text", dataOf("svg"));
    checkNil("text with a tag", dataOf("this is about <svg> only"));
    checkNil("another XML document", dataOf("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict/></plist>"));
    checkNil("an SVG element in another document", dataOf("<html><body>" SVG BOX RECT "</body></html>"));
    checkNil("a document that ends early", dataOf(SVG BOX "<rect width=\"4\" height=\"4\"/>"));
    checkNil("a wrong end tag", dataOf(SVG BOX "<g></svg>"));
    checkNil("white space before the declaration", dataOf("\n<?xml version=\"1.0\"?>" SVG BOX RECT));
}

static void checkClasses(void) {
    NSImage *image = imageOf(SVG BOX RECT);
    expect([[image representations] count] == 1, "one representation");
    NSImageRep *rep = [[image representations] count] > 0 ? [[image representations] objectAtIndex: 0] : nil;
    expect([rep superclass] == [NSImageRep class] && [rep pixelsWide] == 0 && [rep pixelsHigh] == 0 && ![rep hasAlpha] &&
          ![rep isOpaque] && [rep bitsPerSample] == 0 && [[rep colorSpaceName] isEqual: NSCalibratedRGBColorSpace],
          "its properties");
    expect(image != nil && ![image isTemplate], "not a template");
    expect([[NSImage imageTypes] containsObject: @"public.svg-image"] &&
          [[NSImage imageUnfilteredTypes] containsObject: @"public.svg-image"], "the type");
    expect(rep != nil && [NSImageRep imageRepClassForData: dataOf(SVG BOX RECT)] == [rep class], "the class for the data");

    begin(4, 4, NO);
    CGImageRef pixelsImage = CGBitmapContextCreateImage([[NSGraphicsContext currentContext] graphicsPort]);
    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithCGImage: pixelsImage] autorelease];
    CGImageRelease(pixelsImage);
    expect([NSImageRep imageRepClassForData: [bitmap TIFFRepresentation]] == [NSBitmapImageRep class] &&
          [NSImageRep imageRepClassForData: dataOf("%PDF-1.4\n")] == [NSPDFImageRep class], "the classes of other formats");
}

static void checkFiles(void) {
    NSString *path = [[NSString stringWithUTF8String: getenv("TMPDIR") ?: "/tmp"]
        stringByAppendingPathComponent: [NSString stringWithFormat: @"appkit-svg-image-%d.svg", getpid()]];
    [dataOf(SVG BOX RECT) writeToFile: path atomically: NO];
    expect([[[[NSImage alloc] initWithContentsOfFile: path] autorelease] size].width == 40, "a file");
    expect([[[[NSImage alloc] initWithContentsOfURL: [NSURL fileURLWithPath: path]] autorelease] size].width == 40, "a URL");
    [dataOf("not an image") writeToFile: path atomically: NO];
    expect([[[NSImage alloc] initWithContentsOfFile: path] autorelease] == nil, "a file with something else");
    unlink([path fileSystemRepresentation]);
}

static void checkDrawing(void) {
    NSImage *frame = imageOf(FRAME);
    int sides[] = {40, 80, 200, 40};
    for (int i = 0; i < 4; i++) {
        begin(sides[i], sides[i], NO);
        [frame drawInRect: NSMakeRect(0, 0, sides[i], sides[i])];
        char what[80];
        snprintf(what, sizeof what, "sharp at %d pixels", sides[i]);
        expect(showsFrame(sides[i]), what);
    }
    begin(80, 80, NO);
    CGContextScaleCTM([[NSGraphicsContext currentContext] graphicsPort], 2, 2);
    [frame drawInRect: NSMakeRect(0, 0, 40, 40)];
    expect(showsFrame(80), "sharp at two pixels for a point");

    NSImage *top = imageOf(SVG BOX "<rect width=\"40\" height=\"10\" fill=\"#00ff00\"/></svg>");
    begin(40, 20, NO);
    [top drawInRect: NSMakeRect(0, 0, 40, 20)];
    expect(pixel(20, 3) == 0x00ff00ff && pixel(20, 16) == 0, "upright");
    begin(40, 20, YES);
    [top drawInRect: NSMakeRect(0, 0, 40, 20) fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1
        respectFlipped: YES hints: nil];
    expect(pixel(20, 3) == 0x00ff00ff && pixel(20, 16) == 0, "upright in a flipped context");
    begin(40, 40, NO);
    [top drawInRect: NSMakeRect(10, 10, 20, 20) fromRect: NSMakeRect(0, 10, 10, 10) operation: NSCompositeSourceOver
           fraction: 1];
    expect(pixel(20, 12) == 0x00ff00ff && pixel(20, 28) == 0x00ff00ff && pixel(5, 20) == 0 && pixel(35, 20) == 0 &&
          pixel(20, 5) == 0 && pixel(20, 35) == 0, "a part of it");
    begin(40, 20, NO);
    [top drawInRect: NSMakeRect(0, 0, 40, 20) fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 0.5];
    expect(abs((int) (pixel(20, 3) & 0xff) - 128) <= 1, "half transparent");

    NSImage *letterbox = imageOf(SVG "width=\"40\" height=\"40\" viewBox=\"0 0 80 40\">" RECT);
    begin(40, 40, NO);
    [letterbox drawInRect: NSMakeRect(0, 0, 40, 40)];
    expect(pixel(20, 5) == 0 && pixel(20, 20) == 0xff0000ff && pixel(20, 35) == 0, "the proportions of the view box");

    const char *big[] = {SVG "width=\"40000\" height=\"100\" viewBox=\"0 0 40 20\" preserveAspectRatio=\"none\">" RECT,
                         SVG "width=\"100\" height=\"40000\" viewBox=\"0 0 40 20\" preserveAspectRatio=\"none\">" RECT};
    for (int i = 0; i < 2; i++) {
        NSImage *image = imageOf(big[i]);
        begin(40, 40, NO);
        [image drawInRect: NSMakeRect(0, 0, i ? 100 : 40000, i ? 40000 : 100)];
        expect(pixel(20, 20) == 0xff0000ff, i ? "40000 pixels high" : "40000 pixels wide");
    }

    NSImage *copy = nil;
    @autoreleasepool {
        copy = [imageOf(FRAME) copy];
    }
    begin(40, 40, NO);
    [copy drawInRect: NSMakeRect(0, 0, 40, 40)];
    expect(showsFrame(40), "a copy, without the image it was made from");
    [copy release];
    [NSGraphicsContext setCurrentContext: nil];
}

static void checkTint(void) {
    [NSApplication sharedApplication];
    NSImage *frame = imageOf(FRAME);
    [frame setTemplate: YES];
    NSImageView *view = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];
    [view setImage: frame];
    [view setContentTintColor: [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1]];
    for (int scale = 1; scale <= 2; scale++) {
        NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL pixelsWide: 40 * scale pixelsHigh: 40 * scale bitsPerSample: 8 samplesPerPixel: 4
            hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0] autorelease];
        [bitmap setSize: NSMakeSize(40, 40)];
        [view cacheDisplayInRect: [view bounds] toBitmapImageRep: bitmap];
        NSColor *edge = [bitmap colorAtX: 2 * scale y: 20 * scale];
        expect([edge redComponent] > 0.9 && [edge greenComponent] < 0.1 && [edge alphaComponent] > 0.9 &&
              [[bitmap colorAtX: 20 * scale y: 20 * scale] alphaComponent] == 0 &&
              [[bitmap colorAtX: 10 * scale - 1 y: 20 * scale] alphaComponent] == 1 &&
              [[bitmap colorAtX: 10 * scale y: 20 * scale] alphaComponent] == 0,
              scale == 1 ? "a tinted template" : "a tinted template at two pixels for a point");
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        checkData();
        checkClasses();
        checkFiles();
        checkDrawing();
        if (argc < 2 || strcmp(argv[1], "noview") != 0)
            checkTint();
    }
    printf(failures == 0 ? "PASS\n" : "FAILED: %d\n", failures);
    return failures != 0;
}
