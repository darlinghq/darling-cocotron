// Copyright (C) 2026 Lubos Dolezel
//
// https://developer.apple.com/documentation/appkit/nspathcontrolitem
// NSPathControlItem has title, attributedTitle, image and a read-only URL. Title and attributed
// title track each other. Built without ARC.
#import <AppKit/AppKit.h>
#import <AppKit/NSPathControlItem-Private.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

int main(void) {
    @autoreleasepool {
        Class cls = NSClassFromString(@"NSPathControlItem");
        CHECK(cls != Nil);
        if (cls == Nil) { printf("FAIL\n"); return 1; }
        NSPathControlItem *item = [[[cls alloc] init] autorelease];
        // test_quirk_default_title_is_field: a new item answers "Field" (macOS 26.7.3 and Mojave 10.14.4)
        CHECK([[item title] isEqualToString: @"Field"] && [[[item attributedTitle] string] isEqualToString: @"Field"]);
        CHECK([item image] == nil);
        CHECK([item URL] == nil);
        CHECK(![item respondsToSelector: @selector(setURL:)]);

        [item setTitle: @"Documents"];
        CHECK([[item title] isEqualToString: @"Documents"]);
        CHECK([[[item attributedTitle] string] isEqualToString: @"Documents"]);

        NSAttributedString *attr = [[[NSAttributedString alloc] initWithString: @"Bold"
                                           attributes: @{NSForegroundColorAttributeName: [NSColor redColor]}] autorelease];
        [item setAttributedTitle: attr];
        CHECK([[item title] isEqualToString: @"Bold"]);
        CHECK([[item attributedTitle] isEqualToAttributedString: attr]);

        NSMutableString *mutable = [NSMutableString stringWithString: @"abc"];
        [item setTitle: mutable];
        [mutable appendString: @"def"];
        CHECK([[item title] isEqualToString: @"abc"]);

        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(4, 4)] autorelease];
        [item setImage: image];
        CHECK([item image] == image);
        [item setImage: nil];
        CHECK([item image] == nil);

        NSURL *url = [NSURL fileURLWithPath: @"/tmp"];
        NSPathControlItem *withURL = [[[cls alloc] _initWithURL: url] autorelease];
        CHECK([[withURL URL] isEqual: url]);
    }
    printf(g_failures ? "FAIL\n" : "PASS\n");
    return g_failures ? 1 : 0;
}
