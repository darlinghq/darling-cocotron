// NSTextAttachmentCell resolves images from self.image, attachment.image,
// and attachment.contents, honors attachment.bounds, tints template images
// with the run foreground color, and respects flipped drawing contexts.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static NSBitmapImageRep *makeBitmap(NSInteger w, NSInteger h)
{
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h bitsPerSample: 8
                     samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0] autorelease];
    memset([rep bitmapData], 0, [rep bytesPerRow] * h);
    return rep;
}

static NSImage *makeSolidImage(NSInteger w, NSInteger h,
                               unsigned char r, unsigned char g, unsigned char b, unsigned char a,
                               BOOL isTemplate)
{
    NSBitmapImageRep *rep = makeBitmap(w, h);
    unsigned char *px = [rep bitmapData];
    NSInteger bpr = [rep bytesPerRow];
    for (NSInteger row = 0; row < h; row++) {
        for (NSInteger col = 0; col < w; col++) {
            unsigned char *p = px + row * bpr + col * 4;
            p[0] = r;
            p[1] = g;
            p[2] = b;
            p[3] = a;
        }
    }
    NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(w, h)] autorelease];
    [img addRepresentation: rep];
    [img setTemplate: isTemplate];
    return img;
}

static NSImage *makeTopRedBottomGreenImage(NSInteger w, NSInteger h)
{
    NSBitmapImageRep *rep = makeBitmap(w, h);
    unsigned char *px = [rep bitmapData];
    NSInteger bpr = [rep bytesPerRow];
    for (NSInteger row = 0; row < h; row++) {
        BOOL topHalf = row < h / 2;
        for (NSInteger col = 0; col < w; col++) {
            unsigned char *p = px + row * bpr + col * 4;
            p[0] = topHalf ? 255 : 0;
            p[1] = topHalf ? 0 : 255;
            p[2] = 0;
            p[3] = 255;
        }
    }
    NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(w, h)] autorelease];
    [img addRepresentation: rep];
    return img;
}

static NSImage *makeTopOpaqueTemplateImage(NSInteger w, NSInteger h)
{
    NSBitmapImageRep *rep = makeBitmap(w, h);
    unsigned char *px = [rep bitmapData];
    NSInteger bpr = [rep bytesPerRow];
    for (NSInteger row = 0; row < h / 2; row++) {
        for (NSInteger col = 0; col < w; col++) {
            unsigned char *p = px + row * bpr + col * 4;
            p[0] = 0;
            p[1] = 0;
            p[2] = 0;
            p[3] = 255;
        }
    }
    NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(w, h)] autorelease];
    [img addRepresentation: rep];
    [img setTemplate: YES];
    return img;
}

static NSData *makeSolidPNGData(NSInteger w, NSInteger h,
                                unsigned char r, unsigned char g, unsigned char b, unsigned char a)
{
    NSBitmapImageRep *rep = makeBitmap(w, h);
    unsigned char *px = [rep bitmapData];
    NSInteger bpr = [rep bytesPerRow];
    for (NSInteger row = 0; row < h; row++) {
        for (NSInteger col = 0; col < w; col++) {
            unsigned char *p = px + row * bpr + col * 4;
            p[0] = r;
            p[1] = g;
            p[2] = b;
            p[3] = a;
        }
    }
    return [rep representationUsingType: NSPNGFileType properties: @{}];
}

static void pixelAt(NSBitmapImageRep *rep, NSInteger row, NSInteger col,
                    unsigned char *r, unsigned char *g, unsigned char *b, unsigned char *a)
{
    const unsigned char *p = [rep bitmapData] + row * [rep bytesPerRow] + col * 4;
    *r = p[0];
    *g = p[1];
    *b = p[2];
    *a = p[3];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        // Case 1: NSTextAttachment.image with contents == nil
        {
            NSImage *img = makeSolidImage(16, 16, 0, 255, 0, 255, NO);
            NSTextAttachment *att = [[[NSTextAttachment alloc] initWithData: nil ofType: nil] autorelease];
            [att setImage: img];
            NSTextAttachmentCell *cell = (NSTextAttachmentCell *) [att attachmentCell];
            expect(cell != nil, "case 1: attachmentCell exists");
            NSSize sz = [cell cellSize];
            expect(fabs(sz.width - 16) < 0.5 && fabs(sz.height - 16) < 0.5,
                   "case 1: cellSize uses attachment.image when contents is nil");

            NSBitmapImageRep *target = makeBitmap(32, 32);
            [NSGraphicsContext saveGraphicsState];
            [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: target]];
            [cell drawWithFrame: NSMakeRect(4, 4, 16, 16) inView: nil];
            [NSGraphicsContext restoreGraphicsState];

            unsigned char r = 0, g = 0, b = 0, a = 0;
            // In unflipped 32x32 bitmap, frame (4,4,16,16) covers CG y=4..20 -> bitmap rows 12..27.
            pixelAt(target, 20, 12, &r, &g, &b, &a);
            expect(g > 200 && r < 40 && b < 40 && a > 200, "case 1: draws green inside frame");
            pixelAt(target, 2, 2, &r, &g, &b, &a);
            expect(a == 0, "case 1: outside frame stays transparent");
        }

        // Case 2: [[NSTextAttachmentCell alloc] initImageCell:img] without attachment
        {
            NSImage *img = makeSolidImage(16, 16, 255, 0, 0, 255, NO);
            NSTextAttachmentCell *cell = [[[NSTextAttachmentCell alloc] initImageCell: img] autorelease];
            NSSize sz = [cell cellSize];
            expect(fabs(sz.width - 16) < 0.5 && fabs(sz.height - 16) < 0.5,
                   "case 2: initImageCell reports image cellSize");

            NSBitmapImageRep *target = makeBitmap(32, 32);
            [NSGraphicsContext saveGraphicsState];
            [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: target]];
            [cell drawWithFrame: NSMakeRect(4, 4, 16, 16) inView: nil];
            [NSGraphicsContext restoreGraphicsState];

            unsigned char r = 0, g = 0, b = 0, a = 0;
            pixelAt(target, 20, 12, &r, &g, &b, &a);
            expect(r > 200 && g < 40 && b < 40 && a > 200, "case 2: draws red inside frame");
            pixelAt(target, 2, 2, &r, &g, &b, &a);
            expect(a == 0, "case 2: outside frame stays transparent");
        }

        // Case 3: explicit attachment.bounds size and origin (baseline offset)
        {
            NSImage *img = makeSolidImage(16, 16, 0, 0, 255, 255, NO);
            NSTextAttachment *att = [[[NSTextAttachment alloc] initWithData: nil ofType: nil] autorelease];
            [att setImage: img];
            [att setBounds: CGRectMake(0, -3, 12, 10)];
            NSTextAttachmentCell *cell = (NSTextAttachmentCell *) [att attachmentCell];
            NSSize sz = [cell cellSize];
            NSPoint bo = [cell cellBaselineOffset];
            expect(fabs(sz.width - 12) < 0.5 && fabs(sz.height - 10) < 0.5,
                   "case 3: cellSize uses explicit attachment.bounds.size");
            expect(fabs(bo.x - 0) < 0.5 && fabs(bo.y - (-3)) < 0.5,
                   "case 3: cellBaselineOffset uses attachment.bounds.origin");

            [att setBounds: CGRectMake(0, -2, 0, 0)];
            sz = [cell cellSize];
            bo = [cell cellBaselineOffset];
            expect(fabs(sz.width - 16) < 0.5 && fabs(sz.height - 16) < 0.5,
                   "case 3b: zero bounds size falls back to image size");
            expect(fabs(bo.y - (-2)) < 0.5,
                   "case 3b: zero bounds size keeps attachment.bounds.origin baseline offset");

            [att setBounds: CGRectMake(0, 0, 16, -5)];
            sz = [cell cellSize];
            expect(fabs(sz.width - 16) < 0.5 && fabs(sz.height - 16) < 0.5,
                   "case 3c: partially negative bounds falls back to image size");

            [att setBounds: CGRectMake(0, 0, 16, 0)];
            sz = [cell cellSize];
            expect(fabs(sz.width - 16) < 0.5 && fabs(sz.height - 16) < 0.5,
                   "case 3d: zero-height bounds falls back to image size");
        }

        // Case 4: template image tinted by NSForegroundColorAttributeName (unflipped and flipped)
        {
            NSImage *img = makeSolidImage(16, 16, 0, 0, 0, 255, YES);
            NSTextAttachment *att = [[[NSTextAttachment alloc] initWithData: nil ofType: nil] autorelease];
            [att setImage: img];
            NSTextAttachmentCell *cell = (NSTextAttachmentCell *) [att attachmentCell];

            NSColor *blue = [NSColor colorWithCalibratedRed: 0.0 green: 0.0 blue: 1.0 alpha: 1.0];
            NSMutableAttributedString *str =
                    [[[NSAttributedString attributedStringWithAttachment: att] mutableCopy] autorelease];
            [str addAttribute: NSForegroundColorAttributeName value: blue range: NSMakeRange(0, 1)];
            NSTextStorage *storage = [[[NSTextStorage alloc] initWithAttributedString: str] autorelease];
            NSLayoutManager *lm = [[[NSLayoutManager alloc] init] autorelease];
            [storage addLayoutManager: lm];

            // Unflipped
            NSBitmapImageRep *targetUnflipped = makeBitmap(16, 16);
            [NSGraphicsContext saveGraphicsState];
            [NSGraphicsContext setCurrentContext:
                    [NSGraphicsContext graphicsContextWithBitmapImageRep: targetUnflipped]];
            [cell drawWithFrame: NSMakeRect(0, 0, 16, 16)
                         inView: nil
                 characterIndex: 0
                  layoutManager: lm];
            [NSGraphicsContext restoreGraphicsState];

            unsigned char r = 0, g = 0, b = 0, a = 0;
            pixelAt(targetUnflipped, 8, 8, &r, &g, &b, &a);
            expect(b > 200 && r < 40 && g < 40 && a > 200,
                   "case 4a: template attachment tints to blue foreground color (unflipped)");

            // Flipped context at non-zero frame origin with top-half template mask
            NSImage *topHalfImg = makeTopOpaqueTemplateImage(16, 16);
            NSTextAttachment *topAtt = [[[NSTextAttachment alloc] initWithData: nil ofType: nil] autorelease];
            [topAtt setImage: topHalfImg];
            NSTextAttachmentCell *topCell = (NSTextAttachmentCell *) [topAtt attachmentCell];
            NSMutableAttributedString *topStr =
                    [[[NSAttributedString attributedStringWithAttachment: topAtt] mutableCopy] autorelease];
            [topStr addAttribute: NSForegroundColorAttributeName value: blue range: NSMakeRange(0, 1)];
            NSTextStorage *topStorage = [[[NSTextStorage alloc] initWithAttributedString: topStr] autorelease];
            NSLayoutManager *topLM = [[[NSLayoutManager alloc] init] autorelease];
            [topStorage addLayoutManager: topLM];

            NSBitmapImageRep *targetFlipped = makeBitmap(32, 32);
            CGContextRef rawCtx = [[NSGraphicsContext graphicsContextWithBitmapImageRep: targetFlipped] graphicsPort];
            CGContextSaveGState(rawCtx);
            CGContextTranslateCTM(rawCtx, 0, 32);
            CGContextScaleCTM(rawCtx, 1, -1);
            [NSGraphicsContext saveGraphicsState];
            [NSGraphicsContext setCurrentContext:
                    [NSGraphicsContext graphicsContextWithCGContext: rawCtx flipped: YES]];
            [topCell drawWithFrame: NSMakeRect(4, 4, 16, 16)
                            inView: nil
                    characterIndex: 0
                     layoutManager: topLM];
            [NSGraphicsContext restoreGraphicsState];
            CGContextRestoreGState(rawCtx);

            // Flipped y=4..20: top half y=4..12 (bitmap rows 4..11), bottom half y=12..20 (rows 12..19).
            pixelAt(targetFlipped, 7, 12, &r, &g, &b, &a);
            expect(b > 200 && r < 40 && g < 40 && a > 200,
                   "case 4b: template attachment tints blue and stays upright at non-zero origin (flipped)");
            pixelAt(targetFlipped, 16, 12, &r, &g, &b, &a);
            expect(a == 0, "case 4c: template transparent bottom half stays transparent (flipped)");
        }

        // Case 5: non-template image orientation in flipped context (respectFlipped: YES)
        {
            NSImage *img = makeTopRedBottomGreenImage(16, 16);
            NSTextAttachment *att = [[[NSTextAttachment alloc] initWithData: nil ofType: nil] autorelease];
            [att setImage: img];
            NSTextAttachmentCell *cell = (NSTextAttachmentCell *) [att attachmentCell];

            NSBitmapImageRep *target = makeBitmap(16, 16);
            CGContextRef rawCtx = [[NSGraphicsContext graphicsContextWithBitmapImageRep: target] graphicsPort];
            CGContextSaveGState(rawCtx);
            CGContextTranslateCTM(rawCtx, 0, 16);
            CGContextScaleCTM(rawCtx, 1, -1);
            [NSGraphicsContext saveGraphicsState];
            [NSGraphicsContext setCurrentContext:
                    [NSGraphicsContext graphicsContextWithCGContext: rawCtx flipped: YES]];
            [cell drawWithFrame: NSMakeRect(0, 0, 16, 16)
                         inView: nil
                 characterIndex: 0
                  layoutManager: nil];
            [NSGraphicsContext restoreGraphicsState];
            CGContextRestoreGState(rawCtx);

            unsigned char r = 0, g = 0, b = 0, a = 0;
            pixelAt(target, 3, 8, &r, &g, &b, &a);
            expect(r > 200 && g < 40 && a > 200, "case 5: visual top half stays red in flipped context");
            pixelAt(target, 12, 8, &r, &g, &b, &a);
            expect(g > 200 && r < 40 && a > 200, "case 5: visual bottom half stays green in flipped context");
        }

        // Case 6: mutating or clearing attachment.contents invalidates cached _attachmentImage
        {
            NSData *blueData = makeSolidPNGData(16, 16, 0, 0, 255, 255);
            NSData *greenData = makeSolidPNGData(16, 16, 0, 255, 0, 255);
            NSTextAttachment *att = [[[NSTextAttachment alloc] initWithData: blueData ofType: @"public.png"] autorelease];
            NSTextAttachmentCell *cell = (NSTextAttachmentCell *) [att attachmentCell];
            NSSize sz1 = [cell cellSize];
            expect(fabs(sz1.width - 16) < 0.5 && fabs(sz1.height - 16) < 0.5,
                   "case 6: initial contents reports 16x16");

            [att setContents: greenData];
            NSBitmapImageRep *target = makeBitmap(16, 16);
            [NSGraphicsContext saveGraphicsState];
            [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: target]];
            [cell drawWithFrame: NSMakeRect(0, 0, 16, 16) inView: nil];
            [NSGraphicsContext restoreGraphicsState];
            unsigned char r = 0, g = 0, b = 0, a = 0;
            pixelAt(target, 8, 8, &r, &g, &b, &a);
            expect(g > 200 && b < 40 && a > 200,
                   "case 6: updated attachment.contents redraws green instead of stale blue");

            [att setContents: nil];
            NSSize sz2 = [cell cellSize];
            expect(fabs(sz2.width) < 0.5 && fabs(sz2.height) < 0.5,
                   "case 6: clearing attachment.contents clears cached image");
        }
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
