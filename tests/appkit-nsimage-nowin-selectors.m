// Clean-room regression test for:
//   -[NSImage _imageWithConfiguration:]
//   +[NSImage imageWithSize:drawHandler:]
// Build: clang -framework AppKit -fblocks tests/appkit-nsimage-nowin-selectors.m (no ARC)
// Exit codes: 0 pass, 1 check failed.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSImage (NoWinSelectors)
+ (instancetype) imageWithSize: (NSSize) size drawHandler: (BOOL (^)(NSRect destinationRect)) handler;
- (nullable NSImage *) _imageWithConfiguration: (nullable NSImageSymbolConfiguration *) configuration;
@end

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSImage *plain = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
    CHECK([plain respondsToSelector: @selector(_imageWithConfiguration:)]);
    if ([plain respondsToSelector: @selector(_imageWithConfiguration:)]) {
        NSImageSymbolConfiguration *pt20 =
            [NSImageSymbolConfiguration configurationWithPointSize: 20 weight: NSFontWeightRegular];
        NSImage *plainOut = [plain _imageWithConfiguration: pt20];
        CHECK(plainOut == plain);
        CHECK(NSEqualSizes([plainOut size], NSMakeSize(16, 16)));
        CHECK([plain _imageWithConfiguration: nil] == plain);
        CHECK([plain _imageWithConfiguration: (id)@"unexpected"] == plain);

        NSImage *sym = [NSImage imageWithSystemSymbolName: @"globe" accessibilityDescription: nil];
        CHECK(sym != nil);
        if (sym != nil) {
            NSImage *symOut = [sym _imageWithConfiguration: pt20];
            CHECK(symOut != nil && symOut != sym);
            CHECK([symOut symbolConfiguration] != nil);
            CHECK([sym _imageWithConfiguration: nil] != nil);
            CHECK([sym _imageWithConfiguration: (id)@"unexpected"] == sym);
        }
    }

    CHECK([NSImage respondsToSelector: @selector(imageWithSize:drawHandler:)]);
    if ([NSImage respondsToSelector: @selector(imageWithSize:drawHandler:)]) {
        __block int called = 0;
        __block NSRect seenRect = NSZeroRect;
        __block BOOL seenFlipped = YES;
        NSImage *drawn = [NSImage imageWithSize: NSMakeSize(24, 12)
                                    drawHandler: ^BOOL(NSRect rect) {
            called++;
            seenRect = rect;
            seenFlipped = [[NSGraphicsContext currentContext] isFlipped];
            [[NSColor redColor] setFill];
            NSRectFill(rect);
            return YES;
        }];
        CHECK(drawn != nil);
        CHECK(NSEqualSizes([drawn size], NSMakeSize(24, 12)));
        CHECK([[drawn representations] count] == 1);
        NSImageRep *rep = [[drawn representations] firstObject];
        CHECK([rep isKindOfClass: [NSCustomImageRep class]]);
        CHECK(NSEqualSizes([rep size], NSMakeSize(24, 12)));
        CHECK(called == 0);

        NSBitmapImageRep *bm = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: 24
                          pixelsHigh: 12
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSCalibratedRGBColorSpace
                         bytesPerRow: 0
                        bitsPerPixel: 0] autorelease];
        NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: bm];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: ctx];
        [drawn drawInRect: NSMakeRect(0, 0, 24, 12)];
        [NSGraphicsContext restoreGraphicsState];

        CHECK(called == 1);
        CHECK(NSEqualRects(seenRect, NSMakeRect(0, 0, 24, 12)));
        CHECK(!seenFlipped);
    }

    [pool release];
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
