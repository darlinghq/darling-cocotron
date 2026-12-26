// CFLAGS: -framework AppKit -framework CoreText
// -[NSFont lineHeight], which AppKit does not declare: the rounded ascent plus the rounded descent, without the leading.
// Fonts made by CoreText answer it as well. Read on macOS 26.7.3 with this program.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

@interface NSObject (LineHeight)
- (CGFloat) lineHeight;
@end

int main(void)
{
    int failures = 0;
    @autoreleasepool {
        double sizes[] = {9, 10.5, 11, 11.5, 12, 13.5, 17, 36};
        for (NSString *name in @[@"Helvetica", @"Times-Roman", @"Menlo-Regular", @"HiraginoSans-W3", @"DejaVuSans", @"NotoSansCJKjp-Regular"]) {
            for (int i = 0; i < 8; i++) {
                CTFontRef font = CTFontCreateWithName((CFStringRef) name, sizes[i], NULL);
                CGFloat expected = floor(CTFontGetAscent(font) + 0.5) + floor(CTFontGetDescent(font) + 0.5);
                id objects[] = {(id) font, [NSFont fontWithName: name size: sizes[i]]};
                for (int j = 0; j < 2; j++) {
                    if (objects[j] == nil)
                        continue; // a font the system does not have
                    CGFloat height = [objects[j] respondsToSelector: @selector(lineHeight)] ? [objects[j] lineHeight] : -1;
                    if (height != expected) {
                        printf("FAIL: %s %g, %s: got %g, expected %g\n", [name UTF8String], sizes[i], j ? "NSFont" : "CTFont", height, expected);
                        failures++;
                    }
                }
                CFRelease(font);
            }
        }
    }
    if (failures == 0)
        printf("PASS: appkit-font-line-height\n");
    return failures != 0;
}
