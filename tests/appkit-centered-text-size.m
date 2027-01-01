// Copyright (C) 2026 Lubos Dolezel
//
// The size of one line of text does not depend on its alignment, also where CGFloat is a float (i386).
//
// Build: clang -framework AppKit appkit-centered-text-size.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

int main(void) {
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextAlignment alignments[] = {NSCenterTextAlignment, NSRightTextAlignment};
        NSArray *titles = @[@"A", @"Stop", @"Apply to All", @"Show the advanced options now"];
        for (int size = 9; size <= 13; size++) {
            NSFont *font = [NSFont systemFontOfSize: size];
            for (NSString *title in titles) {
                NSSize left = [title sizeWithAttributes: @{NSFontAttributeName: font}];
                for (int i = 0; i < 2; i++) {
                    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
                    [style setAlignment: alignments[i]];
                    NSDictionary *attributes = @{NSFontAttributeName: font, NSParagraphStyleAttributeName: style};
                    NSAttributedString *string = [[[NSAttributedString alloc] initWithString: title
                                                                                 attributes: attributes] autorelease];
                    NSSize aligned = [string size];
                    if (fabs(aligned.width - left.width) > 0.001 || aligned.height != left.height) {
                        printf("FAIL: '%s' at %d points, alignment %d: %.6f x %.6f, at the left %.6f x %.6f\n", [title UTF8String],
                               size, i, aligned.width, aligned.height, left.width, left.height);
                        failures++;
                    }
                }
            }
        }
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
