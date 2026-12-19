/*
 * Copyright (C) 2026 Darling Developers
 *
 * Regression test verifying that NSToolbarView is layer-backed so overlapping
 * toolbar item views composite in separate backing layers and an
 * NSCompositingOperationCopy draw in an upper view leaves a view behind it
 * intact.
 *
 * Needs a display.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface ToolbarBgView : NSView
@end
@implementation ToolbarBgView
- (void) drawRect: (NSRect) rect
{
    [[NSColor colorWithCalibratedWhite:0.93 alpha:1.0] setFill];
    NSRectFill(rect);
}
@end

@interface ToolbarCopyView : NSView {
    NSImage *_glyph;
}
@property (nonatomic, retain) NSImage *glyph;
@end
@implementation ToolbarCopyView
@synthesize glyph = _glyph;
- (void) dealloc
{
    [_glyph release];
    [super dealloc];
}
- (void) drawRect: (NSRect) rect
{
    (void)rect;
    [_glyph drawInRect:NSMakeRect(20, 5, 14, 14)
              fromRect:NSZeroRect
             operation:NSCompositingOperationCopy
              fraction:1.0];
}
@end

@interface ToolbarTestDelegate : NSObject <NSToolbarDelegate> {
    NSToolbarItem *_item;
}
@property (nonatomic, retain) NSToolbarItem *item;
@end
@implementation ToolbarTestDelegate
@synthesize item = _item;
- (void) dealloc
{
    [_item release];
    [super dealloc];
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar
{
    (void)toolbar;
    return [NSArray arrayWithObject:@"CopyProbe"];
}
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar
{
    (void)toolbar;
    return [NSArray arrayWithObject:@"CopyProbe"];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar
      itemForItemIdentifier: (NSToolbarItemIdentifier) itemIdentifier
  willBeInsertedIntoToolbar: (BOOL) flag
{
    (void)toolbar;
    (void)itemIdentifier;
    (void)flag;
    return _item;
}
@end

static NSImage *makeCenterGlyphImage(void)
{
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL
                          pixelsWide:14
                          pixelsHigh:14
                       bitsPerSample:8
                     samplesPerPixel:4
                            hasAlpha:YES
                            isPlanar:NO
                      colorSpaceName:NSCalibratedRGBColorSpace
                        bitmapFormat:0
                         bytesPerRow:14 * 4
                        bitsPerPixel:32] autorelease];
    unsigned char *buf = [rep bitmapData];
    memset(buf, 0, 14 * 14 * 4);
    for (int y = 5; y <= 8; y++) {
        for (int x = 5; x <= 8; x++) {
            unsigned char *p = buf + (y * 14 + x) * 4;
            p[0] = 0;
            p[1] = 0;
            p[2] = 0;
            p[3] = 128;
        }
    }
    NSImage *img = [[[NSImage alloc] initWithSize:NSMakeSize(14, 14)] autorelease];
    [img addRepresentation:rep];
    return img;
}

static BOOL sampleLayerPixel(CALayer *layer, int x, int y, unsigned char rgba[4])
{
    id contents = [layer contents];
    if (contents == nil || CFGetTypeID((CFTypeRef)contents) != CGImageGetTypeID())
        return NO;

    CGImageRef cgImg = (CGImageRef)contents;
    size_t w = CGImageGetWidth(cgImg);
    size_t h = CGImageGetHeight(cgImg);
    if (w == 0 || h == 0 || w * 24 != h * 100)
        return NO;

    unsigned char px[100 * 24 * 4];
    memset(px, 0, sizeof px);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, 100, 24, 8, 100 * 4, cs,
                                             kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (ctx == NULL)
        return NO;

    CGContextSetBlendMode(ctx, kCGBlendModeCopy);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 100, 24), cgImg);
    CGContextRelease(ctx);

    unsigned char *p = px + (y * 100 + x) * 4;
    memcpy(rgba, p, 4);
    return YES;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *window = [[NSWindow alloc]
                initWithContentRect:NSMakeRect(100, 100, 300, 200)
                          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                            backing:NSBackingStoreBuffered
                              defer:NO];

        NSView *container = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 24)] autorelease];
        ToolbarBgView *bg = [[[ToolbarBgView alloc] initWithFrame:NSMakeRect(0, 0, 100, 24)] autorelease];
        ToolbarCopyView *fg = [[[ToolbarCopyView alloc] initWithFrame:NSMakeRect(0, 0, 100, 24)] autorelease];
        [fg setGlyph:makeCenterGlyphImage()];
        [container addSubview:bg];
        [container addSubview:fg];

        NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:@"CopyProbe"] autorelease];
        [item setView:container];
        [item setMinSize:NSMakeSize(100, 24)];
        [item setMaxSize:NSMakeSize(100, 24)];

        ToolbarTestDelegate *delegate = [[[ToolbarTestDelegate alloc] init] autorelease];
        [delegate setItem:item];

        NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier:@"CopyProbeToolbar"] autorelease];
        [toolbar setDelegate:delegate];
        [window setToolbar:toolbar];

        [window orderFront:nil];
        [window displayIfNeeded];

        if ([(id)toolbar respondsToSelector:@selector(_view)]) {
            NSView *tbView = [(id)toolbar performSelector:@selector(_view)];
            expect(tbView != nil && [tbView wantsLayer] && [tbView layer] != nil,
                   "NSToolbarView is layer-backed");
        } else {
            NSView *tbView = [container superview];
            while (tbView != nil && ![tbView isKindOfClass:NSClassFromString(@"NSToolbarView")])
                tbView = [tbView superview];
            expect(tbView != nil && [tbView wantsLayer] && [tbView layer] != nil,
                   "NSToolbarView is layer-backed");
        }
        if ([window respondsToSelector:@selector(_restackSubWindows)])
            [window performSelector:@selector(_restackSubWindows)];

        expect([fg layer] != nil && [bg layer] != nil && [fg layer] != [bg layer],
               "toolbar item subviews have distinct backing layers");

        unsigned char fgEdge[4] = {255, 255, 255, 255};
        unsigned char fgCenter[4] = {255, 255, 255, 0};
        unsigned char bgUnderEdge[4] = {0, 0, 0, 0};

        BOOL readFgEdge = sampleLayerPixel([fg layer], 21, 6, fgEdge);
        BOOL readFgCenter = sampleLayerPixel([fg layer], 27, 12, fgCenter);
        BOOL readBgUnder = sampleLayerPixel([bg layer], 21, 6, bgUnderEdge);

        expect(readFgEdge && fgEdge[3] == 0,
               "fg backing layer keeps copy-mode transparent margin (alpha=0)");
        expect(readFgCenter && fgCenter[3] >= 100 && fgCenter[0] < 20 && fgCenter[1] < 20 && fgCenter[2] < 20,
               "fg backing layer draws center glyph pixel");
        expect(readBgUnder && bgUnderEdge[0] >= 220 && bgUnderEdge[1] >= 220 &&
                   bgUnderEdge[2] >= 220 && bgUnderEdge[3] == 255,
               "bg backing layer stays opaque light gray under fg copy rect");

        [window close];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
