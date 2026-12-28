// Copyright (C) 2026 Darling contributors
//
// Values of new objects that are not 0: a menu item has no mnemonic location (NSNotFound), a search field keeps the default
// number of recent searches (-1, and at most 254), and a bitmap has the bytes per plane that its rows take. The methods are
// called with the types of the public SDK.
// Shows no window, but needs a display in Darling. Passes on macOS 26.7.3.
// Build: clang -framework Foundation -framework AppKit appkit-initial-values.m (no ARC)
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); ++failures; } printf(__VA_ARGS__); printf("\n"); } while (0)

static void expect(id object, SEL selector, NSInteger expected, const char *what) {
    NSInteger value = ((NSInteger (*)(id, SEL)) objc_msgSend)(object, selector);
    CHECK(value == expected, "%s: %ld, expected %ld", what, (long) value, (long) expected);
}

static id makeBitmap(NSInteger samples, BOOL planar, NSInteger bytesPerRow) {
    typedef id (*Init)(id, SEL, unsigned char **, NSInteger, NSInteger, NSInteger, NSInteger, BOOL, BOOL, NSString *, NSInteger,
                       NSInteger);
    return [((Init) objc_msgSend)([NSBitmapImageRep alloc],
        @selector(initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bytesPerRow:bitsPerPixel:),
        NULL, 40, 20, 8, samples, samples == 4, planar, NSDeviceRGBColorSpace, bytesPerRow, 0) autorelease];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    SEL location = @selector(mnemonicLocation);
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"Open" action: NULL keyEquivalent: @""] autorelease];
    expect(item, location, NSNotFound, "mnemonic location of a new menu item");
    expect([NSMenuItem separatorItem], location, NSNotFound, "of a separator item");
    expect([[item copy] autorelease], location, NSNotFound, "of a copy");
    expect([NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: item]], location, NSNotFound,
          "of an unarchived item");

    SEL maximum = @selector(maximumRecents);
    NSSearchField *field = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)] autorelease];
    NSSearchFieldCell *cell = [[[NSSearchFieldCell alloc] initTextCell: @""] autorelease];
    expect(field, maximum, -1, "maximum recents of a new search field");
    expect(cell, maximum, -1, "of a new cell");
    expect([NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: cell]], maximum, -1,
          "of an unarchived cell");
    static const NSInteger values[][2] = {{0, 0}, {5, 5}, {-1, -1}, {-7, -1}, {254, 254}, {255, 254}, {1000, 254}};
    for (int i = 0; i < 7; i++) {
        ((void (*)(id, SEL, NSInteger)) objc_msgSend)(field, @selector(setMaximumRecents:), values[i][0]);
        expect(field, maximum, values[i][1], [[NSString stringWithFormat: @"set to %ld", (long) values[i][0]] UTF8String]);
    }

    SEL plane = @selector(bytesPerPlane), row = @selector(bytesPerRow);
    id bitmaps[] = {makeBitmap(4, NO, 0), makeBitmap(4, YES, 0), makeBitmap(3, YES, 64), makeBitmap(4, NO, 256)};
    const char *names[] = {"bytes per plane, mixed samples", "planar", "planar with rows of 64 bytes", "with rows of 256 bytes"};
    for (int i = 0; i < 4; i++)
        expect(bitmaps[i], plane, 20 * ((NSInteger (*)(id, SEL)) objc_msgSend)(bitmaps[i], row), names[i]);
    expect(bitmaps[2], plane, 1280, "planar with rows of 64 bytes, again");

    printf("%d failure(s)\n", failures);
    [pool drain];
    return failures != 0;
}
