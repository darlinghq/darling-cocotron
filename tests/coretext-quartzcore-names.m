// Undocumented constants of CoreText and QuartzCore that Books imports. The values were printed on macOS 26.7.3.
// clang -framework Foundation -framework CoreText -framework QuartzCore coretext-quartzcore-names.m

#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

extern const CFStringRef kCTFontAllowCellularDownloadAttribute;
extern const CFStringRef kCTFontMarketingNameKey;
extern NSString *const kCAAnimationRelative;
extern NSString *const kCAFilterPageCurl;

static int failures;

static void expect(const char *name, BOOL ok) {
    if (!ok) {
        printf("FAIL %s\n", name);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        expect("kCTFontAllowCellularDownloadAttribute", [(id) kCTFontAllowCellularDownloadAttribute isEqual: @"CTFontAllowCellularDownloadAttribute"]);
        expect("kCTFontMarketingNameKey", [(id) kCTFontMarketingNameKey isEqual: @"CTFontMarketingName"]);
        expect("kCAAnimationRelative", [kCAAnimationRelative isEqual: @"relative"]);
        expect("kCAFilterPageCurl", [kCAFilterPageCurl isEqual: @"pageCurl"]);

        CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        expect("Helvetica has no marketing name", font != NULL && CTFontCopyName(font, kCTFontMarketingNameKey) == NULL);
        if (font != NULL)
            CFRelease(font);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
