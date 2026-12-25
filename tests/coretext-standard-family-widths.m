// CFLAGS: -framework Foundation -framework CoreText -framework CoreFoundation
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A family of macOS that is not installed is stood in for by a free family with its advance widths, when one is installed,
// not by the default face of its generic class: text laid out for Times, Helvetica or Courier then fits where it does on
// macOS. SKIP for a family whose clones are all missing.
// Usage: coretext-standard-family-widths
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

int main(void) {
    int failures = 0;
    @autoreleasepool {
        NSArray *installed = [(NSArray *) CTFontManagerCopyAvailableFontFamilyNames() autorelease];
        NSDictionary *clones = @{
            @"Times" : @[ @"Times", @"TeX Gyre Termes", @"Nimbus Roman", @"Liberation Serif", @"Tinos" ],
            @"Helvetica" : @[ @"Helvetica", @"TeX Gyre Heros", @"Nimbus Sans", @"Liberation Sans", @"Arimo" ],
            @"Courier" : @[ @"Courier", @"TeX Gyre Cursor", @"Nimbus Mono PS", @"Liberation Mono", @"Cousine" ],
        };
        for (NSString *family in clones) {
            BOOL any = NO;
            for (NSString *clone in [clones objectForKey: family])
                any = any || [installed containsObject: clone];
            CTFontRef font = CTFontCreateWithName((CFStringRef) family, 18, NULL);
            NSString *got = [(NSString *) CTFontCopyFamilyName(font) autorelease];
            CFRelease(font);
            if (!any)
                printf("SKIP: no family with the widths of %s is installed\n", [family UTF8String]);
            else if ([[clones objectForKey: family] containsObject: got])
                printf("PASS: %s is %s\n", [family UTF8String], [got UTF8String]);
            else {
                printf("FAIL: %s is %s\n", [family UTF8String], [got UTF8String]);
                failures++;
            }
        }
    }
    printf("RESULT failures=%d\n", failures);
    return failures != 0;
}
