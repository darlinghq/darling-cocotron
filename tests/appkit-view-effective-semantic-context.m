// Copyright (C) 2026 Darling Developers
//
// SwiftUI's NSHostingView sends the private -[NSView _effectiveSemanticContext] (seen as an unrecognized
// selector, darlinghq/darling#1733). -_semanticContext does not inherit, so the effective value is inferred
// from macOS 26.7.3: the view's own value when set, else the nearest ancestor's, else 1. Needs no window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSView (SemanticContextSPI)
@property (setter=_setSemanticContext:) NSInteger _semanticContext;
@end

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSView *top = [[NSView alloc] initWithFrame: NSZeroRect];
        NSView *mid = [[NSView alloc] initWithFrame: NSZeroRect];
        NSView *leaf = [[NSView alloc] initWithFrame: NSZeroRect];
        [top addSubview: mid];
        [mid addSubview: leaf];
        SEL sel = NSSelectorFromString(@"_effectiveSemanticContext");
        CHECK([leaf respondsToSelector: sel]);
        NSInteger (*eff)(id, SEL) = (NSInteger (*)(id, SEL)) [leaf methodForSelector: sel];
        if (eff == NULL) return 1;

        CHECK(eff(leaf, sel) == 1);     // nothing set anywhere: 1 on macOS 26.7.3
        top._semanticContext = 8;
        CHECK(eff(top, sel) == 8);
        CHECK(eff(leaf, sel) == 8);     // inherited from the grandparent
        CHECK(leaf._semanticContext == 0);
        mid._semanticContext = 3;
        CHECK(eff(leaf, sel) == 3);     // nearest ancestor wins
        leaf._semanticContext = 5;
        CHECK(eff(leaf, sel) == 5);     // own value wins
        CHECK(eff(mid, sel) == 3);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
