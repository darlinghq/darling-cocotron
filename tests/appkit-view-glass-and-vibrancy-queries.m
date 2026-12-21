// Copyright (C) 2026 Darling Developers
//
// SwiftUI's NSHostingView sends the private -[NSView _effectiveGlassMaterialContext],
// -effectiveContentStyle, -_vibrantBlendingStyleForSubtree and -_hasSolariumAppearance while inferring its
// environment (seen as unrecognized selectors, darlinghq/darling#1733). Darling has no glass or vibrancy
// styles: each answers the neutral value 0 or NO. Needs no window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSView *v = [[NSView alloc] initWithFrame: NSZeroRect];
        const char *names[] = { "_effectiveGlassMaterialContext", "effectiveContentStyle",
                                "_vibrantBlendingStyleForSubtree", "_hasSolariumAppearance" };
        for (int i = 0; i < 4; i++) {
            SEL sel = sel_registerName(names[i]);
            if (![v respondsToSelector: sel]) {
                fprintf(stderr, "FAIL: unrecognized selector %s\n", names[i]);
                failures++;
                continue;
            }
            NSInteger (*get)(id, SEL) = (NSInteger (*)(id, SEL)) [v methodForSelector: sel];
            CHECK((get(v, sel) & 0xff) == 0);   // BOOL answers use only the low byte
        }
    }
    if (failures == 0) fprintf(stderr, "PASS\n");
    return failures != 0;
}
