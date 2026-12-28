// +[NSFont _lightSystemFontOfSize:] is the system font of the light weight.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond);            \
            failures++;                                                        \
        }                                                                      \
    } while (0)

@interface NSFont (PrivateTestAPI)
+ (NSFont *) _lightSystemFontOfSize: (CGFloat) size;
@end

static double weightOf(NSFont *font) {
    NSDictionary *traits = [(NSDictionary *) CTFontCopyTraits((CTFontRef) font) autorelease];
    return [[traits objectForKey: (id) kCTFontWeightTrait] doubleValue];
}

static CGFloat widthOf(NSFont *font) {
    return [@"Hamburg 0123" sizeWithAttributes: @{NSFontAttributeName : font}].width;
}

int main(void) {
    @autoreleasepool {
        CGFloat sizes[] = {0, -1, 9, 13, 24.5};

        for (int i = 0; i < 5; i++) {
            NSFont *font = [NSFont _lightSystemFontOfSize: sizes[i]];
            NSFont *light = [NSFont systemFontOfSize: sizes[i] weight: NSFontWeightLight];

            CHECK(font != nil);
            CHECK([font pointSize] == (sizes[i] > 0 ? sizes[i] : [NSFont systemFontSize]));
            CHECK([[font familyName] isEqual: [light familyName]]);
            CHECK(weightOf(font) == weightOf(light));
            CHECK(weightOf(font) < weightOf([NSFont systemFontOfSize: sizes[i]]));
            CHECK([font ascender] == [light ascender] && [font descender] == [light descender]);
            CHECK(widthOf(font) == widthOf(light));
        }
    }
    if (failures == 0)
        printf("PASS: appkit-light-system-font\n");
    return failures ? 1 : 0;
}
