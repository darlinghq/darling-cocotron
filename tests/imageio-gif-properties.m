// Copyright (C) 2026 Lubos Dolezel
//
// The properties of a GIF frame: the colour model and depth, the delay and its clamping, and whether it has
// transparency. Values observed on macOS 26.7.3.
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#include <math.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d (%s): %s\n", __LINE__, name, #c); failures++; } } while (0)

// Made with ImageMagick: 4x3 pixels, delays of 0, 1, 2 and 10 hundredths of a second, and one transparent frame
static const char *d0 = "R0lGODlhBAADAPAAAP8AAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQAAAAAACwAAAAABAADAAACA4SPVgAh+QQAAAAAACwAAAAABAADAIAAAP8AAAACA4SPVgA7";
static const char *d1 = "R0lGODlhBAADAPAAAP8AAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQAAQAAACwAAAAABAADAAACA4SPVgAh+QQAAQAAACwAAAAABAADAIAAAP8AAAACA4SPVgA7";
static const char *d2 = "R0lGODlhBAADAPAAAP8AAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQAAgAAACwAAAAABAADAAACA4SPVgAh+QQAAgAAACwAAAAABAADAIAAAP8AAAACA4SPVgA7";
static const char *d10 = "R0lGODlhBAADAPAAAP8AAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAABAADAAACA4SPVgAh+QQACgAAACwAAAAABAADAIAAAP8AAAACA4SPVgA7";
static const char *t = "R0lGODlhBAADAPAAAAAAAP8AACH5BAEAAAAALAAAAAAEAAMAAAIEhB13BQA7";

static void expectFrame(const char *name, const char *base64, double delay, double unclamped, BOOL alpha)
{
    NSData *data = [[[NSData alloc] initWithBase64EncodedString: [NSString stringWithUTF8String: base64] options: 0]
        autorelease];
    CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef) data, NULL);
    CHECK(source != NULL);
    if (source == NULL)
        return;
    NSDictionary *properties = [(NSDictionary *) CGImageSourceCopyPropertiesAtIndex(source, 0, NULL) autorelease];
    CHECK([[properties objectForKey: @"PixelWidth"] intValue] == 4);
    CHECK([[properties objectForKey: @"PixelHeight"] intValue] == 3);
    CHECK([[properties objectForKey: @"ColorModel"] isEqual: @"RGB"]);
    CHECK([[properties objectForKey: @"Depth"] intValue] == 8);
    CHECK([[properties objectForKey: @"HasAlpha"] boolValue] == alpha);
    NSDictionary *gif = [properties objectForKey: @"{GIF}"];
    CHECK(fabs([[gif objectForKey: @"DelayTime"] doubleValue] - delay) < 1e-6);
    CHECK(fabs([[gif objectForKey: @"UnclampedDelayTime"] doubleValue] - unclamped) < 1e-6);
    CFRelease(source);
}

int main(void)
{
    @autoreleasepool {
        expectFrame("d0", d0, 0.1, 0, NO);
        expectFrame("d1", d1, 0.1, 0.01, NO);
        expectFrame("d2", d2, 0.02, 0.02, NO);
        expectFrame("d10", d10, 0.1, 0.1, NO);
        expectFrame("t", t, 0.1, 0, YES);
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
