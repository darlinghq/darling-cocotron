// Copyright (C) 2026 Darling contributors
//
// The image files of a bundle for the scales of displays: "name@2x.png" and "name@3x.png" beside "name.png" belong to one image, and
// each has the size in points of its pixels divided by the scale. +[NSImage imageNamed:] finds them the same way.
//
// What the names mean is documented in Apple's "High Resolution Guidelines for OS X". The order of the representations, the files of
// different types and the names with an extension were observed on macOS 26.7.3 (tier 2), where this test passes.
// It writes two image files beside the program for +imageNamed: and removes them.
// Build: clang -framework AppKit appkit-image-files-for-scales.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;

static void report(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

static BOOL writeImage(NSString *folder, NSString *file, size_t pixels) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, pixels, pixels, 8, pixels * 4, space,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    CGImageRef image = CGBitmapContextCreateImage(context);
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage: image] autorelease];
    CGImageRelease(image);
    CGContextRelease(context);
    NSBitmapImageFileType type = [[file pathExtension] isEqualToString: @"tiff"] ? NSBitmapImageFileTypeTIFF
                                                                                : NSBitmapImageFileTypePNG;
    NSData *data = [rep representationUsingType: type properties: [NSDictionary dictionary]];
    return [data writeToFile: [folder stringByAppendingPathComponent: file] atomically: NO];
}

// The size in points and the pixels of each representation: "20: 40 20".
static NSString *describe(NSImage *image) {
    if (image == nil)
        return @"none";
    NSMutableString *result = [NSMutableString stringWithFormat: @"%g:", [image size].width];
    for (NSImageRep *rep in [image representations]) {
        [result appendFormat: @" %ld", (long) [rep pixelsWide]];
        if ([rep size].width != 20)
            [result appendFormat: @" (%g points)", [rep size].width];
    }
    return result;
}

static void expect(NSString *what, NSImage *image, NSString *expected) {
    NSString *found = describe(image);
    report([found isEqualToString: expected], [NSString stringWithFormat: @"%@ is %@ (%@)", what, expected, found]);
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    // A bundle can keep the list of its files, so those of the main bundle are there before the program starts.
    NSString *resources = [[NSBundle mainBundle] resourcePath];
    NSString *name = [NSString stringWithFormat: @"image-files-%d", getpid()];
    NSString *plain = [name stringByAppendingString: @".png"], *doubled = [name stringByAppendingString: @"@2x.png"];
    if (argc == 1) {
        if (writeImage(resources, plain, 20) && writeImage(resources, doubled, 40))
            execl(argv[0], argv[0], "written", NULL);
        printf("FAIL: the files of the main bundle are not written\n");
        return 1;
    }

    const char *temporary = getenv("TMPDIR");
    NSString *folder = [[NSString stringWithUTF8String: temporary != NULL ? temporary : "/tmp"]
            stringByAppendingPathComponent: [NSString stringWithFormat: @"image-files-%d.bundle", getpid()]];
    NSFileManager *manager = [NSFileManager defaultManager];
    BOOL written = [manager createDirectoryAtPath: [folder stringByAppendingPathComponent: @"en.lproj"] withIntermediateDirectories: YES attributes: nil error: NULL] &&
                   writeImage(folder, @"pair.png", 20) && writeImage(folder, @"pair@2x.png", 40) &&
                   writeImage(folder, @"three.png", 20) && writeImage(folder, @"three@2x.png", 40) &&
                   writeImage(folder, @"three@3x.png", 60) && writeImage(folder, @"two@2x.png", 40) &&
                   writeImage(folder, @"mixed.png", 20) && writeImage(folder, @"mixed@2x.tiff", 40) &&
                   writeImage(folder, @"single.png", 20) &&
                   writeImage(folder, @"en.lproj/local.png", 20) && writeImage(folder, @"en.lproj/local@2x.png", 40);
    report(written, @"the files are written");
    NSBundle *bundle = [NSBundle bundleWithPath: folder];

    expect(@"an image with two files", [bundle imageForResource: @"pair"], @"20: 40 20");
    expect(@"an image with three files", [bundle imageForResource: @"three"], @"20: 60 40 20");
    expect(@"an image with only a file for 2x", [bundle imageForResource: @"two"], @"20: 40");
    expect(@"an image with files of two types", [bundle imageForResource: @"mixed"], @"20: 40 20");
    expect(@"an image with one file", [bundle imageForResource: @"single"], @"20: 20");
    expect(@"a localized image with two files", [bundle imageForResource: @"local"], @"20: 40 20");
    expect(@"a name with an extension", [bundle imageForResource: @"pair.png"], @"20: 20");
    expect(@"a name with a scale", [bundle imageForResource: @"pair@2x"], @"20: 40");
    expect(@"a name with an extension that only the 2x file has", [bundle imageForResource: @"two.png"], @"none");
    expect(@"a missing name", [bundle imageForResource: @"missing"], @"none");

    report([[[bundle pathForImageResource: @"two"] lastPathComponent] isEqualToString: @"two@2x.png"],
          @"the path of an image with only a file for 2x");
    report([[[bundle URLForImageResource: @"single"] lastPathComponent] isEqualToString: @"single.png"],
          @"the URL of an image with one file");

    expect(@"a file for 2x", [[[NSImage alloc] initWithContentsOfFile: [folder stringByAppendingPathComponent: @"pair@2x.png"]] autorelease], @"20: 40");
    expect(@"a file beside one for 2x", [[[NSImage alloc] initWithContentsOfFile: [folder stringByAppendingPathComponent: @"pair.png"]] autorelease], @"20: 20");

    expect(@"+imageNamed: of an image with two files", [NSImage imageNamed: name], @"20: 40 20");
    [manager removeItemAtPath: [resources stringByAppendingPathComponent: plain] error: NULL];
    [manager removeItemAtPath: [resources stringByAppendingPathComponent: doubled] error: NULL];

    [manager removeItemAtPath: folder error: NULL];
    printf(failures == 0 ? "PASS\n" : "FAIL: %d\n", failures);
    [pool drain];
    return failures != 0;
}
