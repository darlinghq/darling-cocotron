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
    UIFont *body = [UIFont preferredFontForTextStyle: UIFontTextStyleBody];
    UIFont *headline = [UIFont preferredFontForTextStyle: UIFontTextStyleHeadline];
    check(body != nil && [body pointSize] > 0, "a font for the body style");
    check(headline != nil && [headline pointSize] > 0, "a font for the headline style");
    check([[UIFontDescriptor preferredFontDescriptorWithTextStyle: UIFontTextStyleBody] pointSize] == [body pointSize],
          "the descriptor of the style has the size of its font");
    CAReplicatorLayer *layer = [CAReplicatorLayer layer];
    check([layer instanceCount] == 1, "one instance");
    check(CATransform3DIsIdentity([layer instanceTransform]), "no transform");
    check([layer instanceColor] != NULL, "a color");
    [layer setInstanceColor: [layer instanceColor]];
    check([layer instanceColor] != NULL, "the same color set again");
    [pool release];
    return failures != 0;
}
