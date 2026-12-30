// CFLAGS: -framework Foundation -framework AppKit -framework QuartzCore
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The UIKit text style names resolve to fonts, and a replicator layer starts with the documented values.
#import <AppKit/AppKit.h>
#import <AppKit/UIFont.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;

static void check(int good, const char *what) {
    printf("%s %s\n", good ? "PASS" : "FAIL", what);
    failures += !good;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    // The sizes of a Mac Catalyst program with the Pad idiom on macOS 26.7.3.
    struct {
        NSString *style;
        CGFloat size;
    } styles[] = {
        { UIFontTextStyleLargeTitle, 34 }, { UIFontTextStyleTitle1, 28 },      { UIFontTextStyleTitle2, 22 },
        { UIFontTextStyleTitle3, 20 },     { UIFontTextStyleHeadline, 17 },    { UIFontTextStyleSubheadline, 15 },
        { UIFontTextStyleBody, 17 },       { UIFontTextStyleCallout, 16 },     { UIFontTextStyleFootnote, 13 },
        { UIFontTextStyleCaption1, 12 },   { UIFontTextStyleCaption2, 11 },
    };
    for (size_t i = 0; i < sizeof(styles) / sizeof(styles[0]); i++) {
        const char *name = [styles[i].style UTF8String];
        check([[UIFont preferredFontForTextStyle: styles[i].style] pointSize] == styles[i].size, name);
        check([[UIFontDescriptor preferredFontDescriptorWithTextStyle: styles[i].style] pointSize] == styles[i].size, name);
    }
    check([[NSFont preferredFontForTextStyle: UIFontTextStyleBody options: @{}] pointSize] == 13, "NSFont keeps the Mac's size");
    CAReplicatorLayer *layer = [CAReplicatorLayer layer];
    check([layer instanceCount] == 1, "one instance");
    check(CATransform3DIsIdentity([layer instanceTransform]), "no transform");
    check([layer instanceColor] != NULL, "a color");
    [layer setInstanceColor: [layer instanceColor]];
    check([layer instanceColor] != NULL, "the same color set again");
    [pool release];
    return failures != 0;
}
