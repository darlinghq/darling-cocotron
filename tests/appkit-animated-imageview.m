// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <math.h>
#import <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// Synthesizes a 2x2 2-frame animated GIF89a in memory: frame 0 solid red, frame 1 solid blue.
// loopCount < 0 omits the NETSCAPE2.0/ANIMEXTS1.0 block.
static NSData *makeTwoFrameGIF(int loopCount, const char *appID, uint16_t delay0, uint16_t delay1) {
    NSMutableData *d = [NSMutableData data];
    const uint8_t hdr[] = {
        'G','I','F','8','9','a',
        2, 0, 2, 0, 0x80, 0, 0,
        255, 0, 0,  0, 0, 255
    };
    [d appendBytes: hdr length: sizeof(hdr)];
    if (loopCount >= 0) {
        const uint8_t extHdr[] = { 0x21, 0xFF, 0x0B };
        [d appendBytes: extHdr length: 3];
        [d appendBytes: appID length: 11];
        const uint8_t extSub[] = {
            0x03, 0x01, (uint8_t) (loopCount & 0xFF), (uint8_t) ((loopCount >> 8) & 0xFF), 0x00
        };
        [d appendBytes: extSub length: sizeof(extSub)];
    }
    const uint8_t f0[] = {
        0x21, 0xF9, 0x04, 0x00, (uint8_t) (delay0 & 0xFF), (uint8_t) ((delay0 >> 8) & 0xFF), 0x00, 0x00,
        0x2C, 0, 0, 0, 0, 2, 0, 2, 0, 0,
        0x02, 0x02, 0x84, 0x51, 0x00
    };
    const uint8_t f1[] = {
        0x21, 0xF9, 0x04, 0x00, (uint8_t) (delay1 & 0xFF), (uint8_t) ((delay1 >> 8) & 0xFF), 0x00, 0x00,
        0x2C, 0, 0, 0, 0, 2, 0, 2, 0, 0,
        0x02, 0x02, 0x8C, 0x53, 0x00,
        0x3B
    };
    [d appendBytes: f0 length: sizeof(f0)];
    [d appendBytes: f1 length: sizeof(f1)];
    return d;
}

static void renderViewCenterRGB(NSView *view, uint8_t rgb[3]) {
    NSBitmapImageRep *bm = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: bm];
    NSColor *c = [[bm colorAtX: [bm pixelsWide] / 2 y: [bm pixelsHigh] / 2]
            colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    rgb[0] = (uint8_t) lround([c redComponent] * 255.0);
    rgb[1] = (uint8_t) lround([c greenComponent] * 255.0);
    rgb[2] = (uint8_t) lround([c blueComponent] * 255.0);
}

static int trackedDeallocs;
@interface TrackedImageView : NSImageView
@end
@implementation TrackedImageView
- (void) dealloc { trackedDeallocs++; [super dealloc]; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. Loop count parsing & 1-rep NSImage
        NSImage *imgLoop0 = [[[NSImage alloc] initWithData: makeTwoFrameGIF(0, "NETSCAPE2.0", 2, 4)] autorelease];
        CHECK([[imgLoop0 representations] count] == 1);
        NSBitmapImageRep *rep = (NSBitmapImageRep *) [[imgLoop0 representations] objectAtIndex: 0];
        CHECK([rep isKindOfClass: [NSBitmapImageRep class]]);
        CHECK([[rep valueForProperty: NSImageFrameCount] integerValue] == 2);
        CHECK([[rep valueForProperty: NSImageCurrentFrame] integerValue] == 0);
        CHECK(fabs([[rep valueForProperty: NSImageCurrentFrameDuration] doubleValue] - 0.02) < 1e-6);
        CHECK([[rep valueForProperty: NSImageLoopCount] integerValue] == 0);

        NSImage *imgAnimExts = [[[NSImage alloc] initWithData: makeTwoFrameGIF(3, "ANIMEXTS1.0", 2, 2)] autorelease];
        NSBitmapImageRep *repAE = (NSBitmapImageRep *) [[imgAnimExts representations] objectAtIndex: 0];
        CHECK([[repAE valueForProperty: NSImageLoopCount] integerValue] == 3);

        NSImage *imgNoLoop = [[[NSImage alloc] initWithData: makeTwoFrameGIF(-1, "NETSCAPE2.0", 2, 2)] autorelease];
        NSBitmapImageRep *repNL = (NSBitmapImageRep *) [[imgNoLoop representations] objectAtIndex: 0];
        CHECK([[repNL valueForProperty: NSImageLoopCount] integerValue] == 1);

        // 2. Frame switching, clamping, CGImage safety & copyWithZone: independence
        NSColor *c0 = [[rep colorAtX: 0 y: 0] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        CHECK([c0 redComponent] > 0.9 && [c0 blueComponent] < 0.1);
        CGImageRef savedCG = [rep CGImage];
        CHECK(savedCG != NULL);

        NSBitmapImageRep *copy = [[rep copy] autorelease];
        [rep setProperty: NSImageCurrentFrame withValue: [NSNumber numberWithInteger: 99]];
        CHECK([[rep valueForProperty: NSImageCurrentFrame] integerValue] == 1);
        CHECK(fabs([[rep valueForProperty: NSImageCurrentFrameDuration] doubleValue] - 0.04) < 1e-6);
        CHECK(CGImageGetWidth(savedCG) == 2);
        NSColor *c1 = [[rep colorAtX: 0 y: 0] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        CHECK([c1 blueComponent] > 0.9 && [c1 redComponent] < 0.1);

        // Copy remains independent on frame 0 (red)
        CHECK([[copy valueForProperty: NSImageCurrentFrame] integerValue] == 0);
        NSColor *cc0 = [[copy colorAtX: 0 y: 0] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        CHECK([cc0 redComponent] > 0.9 && [cc0 blueComponent] < 0.1);

        [rep setProperty: NSImageCurrentFrame withValue: [NSNumber numberWithInteger: -5]];
        CHECK([[rep valueForProperty: NSImageCurrentFrame] integerValue] == 0);

        // 3. NSImageView animates default, setter, and keyed archive coding
        NSImageView *v = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
        CHECK([v animates] == YES);
        [v setAnimates: NO];
        CHECK([v animates] == NO);
        NSData *archived = [NSKeyedArchiver archivedDataWithRootObject: v];
        NSImageView *unarchived = [NSKeyedUnarchiver unarchiveObjectWithData: archived];
        CHECK([unarchived animates] == NO);
        [v setAnimates: YES];
        CHECK([v animates] == YES);

        // 4. Animation advances frames and stops on last frame for loop count 1
        NSWindow *win = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 40, 40)
                                                     styleMask: NSWindowStyleMaskBorderless
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO] autorelease];
        NSImage *imgLoop1 = [[[NSImage alloc] initWithData: makeTwoFrameGIF(1, "NETSCAPE2.0", 2, 2)] autorelease];
        NSBitmapImageRep *repL1 = (NSBitmapImageRep *) [[imgLoop1 representations] objectAtIndex: 0];
        [v setImage: imgLoop1];
        [[win contentView] addSubview: v];
        [win orderFront: nil];

        uint8_t rgb[3] = {0, 0, 0};
        renderViewCenterRGB(v, rgb);
        CHECK(rgb[0] > 200 && rgb[2] < 50);

        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.15]];
        renderViewCenterRGB(v, rgb);
        CHECK(rgb[2] > 200 && rgb[0] < 50);
        // Rep's own frame property stays 0 while view renders frame 1
        CHECK([[repL1 valueForProperty: NSImageCurrentFrame] integerValue] == 0);

        // Stays on frame 1 after loop 1 finishes (does not wrap back to red)
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.10]];
        renderViewCenterRGB(v, rgb);
        CHECK(rgb[2] > 200 && rgb[0] < 50);

        // animates == NO holds frame 0
        [v setAnimates: NO];
        renderViewCenterRGB(v, rgb);
        CHECK(rgb[0] > 200 && rgb[2] < 50);

        // 5. Removal from window stops timer and allows deallocation (no retain cycle)
        @autoreleasepool {
            TrackedImageView *tv = [[TrackedImageView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)];
            [tv setImage: imgLoop0];
            [[win contentView] addSubview: tv];
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]];
            [tv removeFromSuperview];
            [tv release];
        }
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        CHECK(trackedDeallocs == 1);
        [win orderOut: nil];
    }
    printf(failures ? "FAILED (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
