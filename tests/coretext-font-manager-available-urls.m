// Copyright (C) 2026 Lubos Dolezel
// guest test: CTFontManagerCopyAvailableFontURLs returns a distinct file URL of
// an existing font file for each installed face, with the face's PostScript
// name in the fragment; kCTBaselineOffsetAttributeName has macOS's string.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int g_failures;

static void expect(const char *name, BOOL ok) {
    if (!ok) {
        printf("FAIL: %s\n", name);
        g_failures++;
    }
}

int main(void) {
    @autoreleasepool {
        NSArray *urls = [(NSArray *)CTFontManagerCopyAvailableFontURLs() autorelease];
        expect("some fonts", [urls count] > 0);
        expect("distinct", [[NSSet setWithArray:urls] count] == [urls count]);
        for (NSURL *url in urls) {
            expect("file URL", [url isKindOfClass:[NSURL class]] && [url isFileURL]);
            expect("file exists", [[NSFileManager defaultManager] fileExistsAtPath:[url path]]);
            expect("face fragment", [[url fragment] hasPrefix:@"postscript-name="]);
        }
        expect("baseline offset string",
               [(NSString *)kCTBaselineOffsetAttributeName isEqualToString:@"NSBaselineOffset"]);
    }
    if (g_failures == 0)
        printf("OK\n");
    return g_failures != 0;
}
