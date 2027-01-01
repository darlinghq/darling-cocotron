/* Where -drawInRect: and -drawWithRect:options: put text, in flipped and
 * unflipped contexts. The expectations are the behaviour of macOS 26.7.3,
 * stated in lines of the font used, so they hold for any font.
 *
 * Build: clang -fno-objc-arc appkit-string-draw-in-rect.m -framework Cocoa
 */
#import <Cocoa/Cocoa.h>

#define W 100
#define H 300
#define Y 120

static unsigned char px[W * H * 4];
static int failures;

/* top and bottom of the ink, as distances in context units from the bottom of
 * the bitmap; NO when nothing was drawn */
static BOOL draw(BOOL flipped, void (^block)(void), int* low, int* high, int* right)
{
    memset(px, 0, sizeof(px));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, W, H, 8, W * 4, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (flipped) {
        CGContextTranslateCTM(c, 0, H);
        CGContextScaleCTM(c, 1, -1);
    }
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithCGContext: c flipped: flipped]];
    block();
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(c);

    int top = H, bottom = -1;
    *right = -1;
    for (int row = 0; row < H; row++)
        for (int x = 0; x < W; x++)
            if (px[(row * W + x) * 4 + 3] >= 96) {
                if (row < top) top = row;
                if (row > bottom) bottom = row;
                if (x > *right) *right = x;
            }
    if (bottom < 0)
        return NO;
    /* in the coordinates the rect was given in */
    *low = flipped ? top : H - 1 - bottom;
    *high = flipped ? bottom + 1 : H - top;
    return YES;
}

#define CHECK(cond) do { \
    if (!(cond)) { \
        printf("FAIL %s line %d (low %d high %d right %d, line %g): %s\n", flipped ? "flipped" : "unflipped", \
               __LINE__, low, high, right, line, #cond); \
        failures++; \
    } \
} while (0)

int main(void)
{
    @autoreleasepool {
        NSDictionary* a = @{NSFontAttributeName: [NSFont systemFontOfSize: 13],
                            NSForegroundColorAttributeName: [NSColor blackColor]};
        CGFloat line = [@"x" sizeWithAttributes: a].height;
        NSString* three = @"x\nx\nx";
        NSAttributedString* attributed = [[[NSAttributedString alloc] initWithString: three attributes: a] autorelease];

        for (int flipped = 0; flipped < 2; flipped++) {
            int low = 0, high = 0, right = 0;
            CGFloat tall = ceil(line * 5);
            NSRect r = NSMakeRect(10, Y, 80, tall);

            /* the lines start at the top of the rect */
            void (^inRect[4])(void) = {
                ^{ [three drawInRect: r withAttributes: a]; },
                ^{ [attributed drawInRect: r]; },
                ^{ [three drawWithRect: r options: NSStringDrawingUsesLineFragmentOrigin attributes: a]; },
                ^{ [attributed drawWithRect: r options: NSStringDrawingUsesLineFragmentOrigin]; },
            };
            for (int i = 0; i < 4; i++) {
                CHECK(draw(flipped, inRect[i], &low, &high, &right));
                if (flipped)
                    CHECK(low >= Y && low < Y + line && high > Y + 2 * line && high <= Y + 3 * line);
                else
                    CHECK(high <= Y + tall && high > Y + tall - line && low < Y + tall - 2 * line &&
                          low >= Y + tall - 3 * line);
            }

            /* a line that does not fit entirely is left out (macOS shows its upper
             * part in unflipped contexts, so only the flipped case is pinned) */
            r.size.height = ceil(line * 2.5);
            if (flipped) {
                CHECK(draw(flipped, ^{ [three drawInRect: r withAttributes: a]; }, &low, &high, &right));
                CHECK(high - low > line && high - low < 2 * line);
            }

            /* a line taller than the rect is clipped to it */
            r.size.height = floor(line * 0.6);
            CHECK(draw(flipped, ^{ [@"x" drawInRect: r withAttributes: a]; }, &low, &high, &right));
            CHECK(low >= Y && high <= Y + r.size.height);

            /* clipped to the width, too */
            if (flipped) {
                r = NSMakeRect(10, Y, 3, tall);
                CHECK(draw(flipped, ^{ [@"xxx" drawInRect: r withAttributes: a]; }, &low, &high, &right));
                CHECK(right < 13);
            }

            /* drawInRect: draws nothing into an empty rect */
            r = NSMakeRect(10, Y, 80, 0);
            CHECK(!draw(flipped, ^{ [three drawInRect: r withAttributes: a]; }, &low, &high, &right));
            r = NSMakeRect(10, Y, 0, tall);
            CHECK(!draw(flipped, ^{ [attributed drawInRect: r]; }, &low, &high, &right));

            /* -drawWithRect: takes a zero height as no limit: the text ends at the origin of an
             * unflipped context and starts there in a flipped one */
            r = NSMakeRect(10, Y, 80, 0);
            CHECK(draw(flipped, ^{ [three drawWithRect: r options: NSStringDrawingUsesLineFragmentOrigin
                                             attributes: a]; }, &low, &high, &right));
            if (flipped)
                CHECK(low >= Y && high > Y + 2 * line);
            else
                CHECK(low >= Y && low < Y + line && high > Y + 2 * line);

            /* without the line fragment origin: the first line only, its baseline on the origin */
            r = NSMakeRect(10, Y, 80, 0);
            CHECK(draw(flipped, ^{ [three drawWithRect: r options: 0 attributes: a]; }, &low, &high, &right));
            if (flipped)
                CHECK(high >= Y - 1 && high <= Y + 1 && low > Y - line);
            else
                CHECK(low >= Y - 1 && low <= Y + 1 && high < Y + line);
        }
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
