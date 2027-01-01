/* Copyright (C) 2026 Lubos Dolezel */
/* The private AppKit classes and function Xcode imports. On macOS 26.1 (probe X83b) NSToolTipPanel is an NSPanel,
 * NSViewTextAttachmentCell is an NSTextAttachmentCell, and _NSNameFromKeyEquivalentString names key equivalents as
 * the menu key display does. */
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString *name(NSString *(*f)(NSString *), NSString *s) { return f(s); }

int main(void) {
    @autoreleasepool {
        Class panel = NSClassFromString(@"NSToolTipPanel");
        Class cell = NSClassFromString(@"NSViewTextAttachmentCell");
        CHECK(panel != Nil && [panel superclass] == [NSPanel class]);
        CHECK(cell != Nil && [cell superclass] == [NSTextAttachmentCell class]);
        CHECK(cell != Nil && [[[cell alloc] init] autorelease] != nil);

        NSString *(*f)(NSString *) = dlsym(RTLD_DEFAULT, "_NSNameFromKeyEquivalentString");
        CHECK(f != NULL);
        if (f != NULL) {
            CHECK([name(f, @"a") isEqualToString: @"A"]);
            CHECK([name(f, @"\r") isEqualToString: @"↩"]);
            CHECK([name(f, @"\t") isEqualToString: @"⇥"]);
            CHECK([name(f, @" ") isEqualToString: @"Space"]);
            CHECK([name(f, @"\x1b") isEqualToString: @"⎋"]);
            CHECK([name(f, @"\x7f") isEqualToString: @"⌦"]);
            CHECK([name(f, @"\x08") isEqualToString: @"⌫"]);
            CHECK([name(f, @"ab") isEqualToString: @"ab"]);
            CHECK([name(f, @"") isEqualToString: @""]);
            CHECK([name(f, @"") isEqualToString: @"↑"]);
            CHECK([name(f, @"") isEqualToString: @"F1"]);
            CHECK([name(f, @"") isEqualToString: @"Ins"]);
            CHECK([name(f, @"") isEqualToString: @"↖"]);
        }
    }
    printf(failures ? "FAILED cgak-appkit-private\n" : "PASS cgak-appkit-private\n");
    return failures != 0;
}
