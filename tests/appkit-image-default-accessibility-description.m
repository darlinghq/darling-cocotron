// Copyright (C) 2026 Lubos Dolezel
//
// -[NSImage _defaultAccessibilityDescription] (private; SwiftUI's resolvedAccessibilityDescription sends it):
// the image responds, a plain image has no default description, and setting accessibilityDescription does
// not change it.
// Build: clang -framework AppKit appkit-image-default-accessibility-description.m (no ARC)
// Exit codes: 134 unrecognized selector before the fix, 1 a check failed, 0 pass.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSImage (DefaultA11yProbe)
- (NSString *) _defaultAccessibilityDescription;
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSImage *plain = [[[NSImage alloc] initWithSize: NSMakeSize(4, 4)] autorelease];
    CHECK([plain respondsToSelector: @selector(_defaultAccessibilityDescription)]);
    CHECK([plain _defaultAccessibilityDescription] == nil);

    [plain setAccessibilityDescription: @"user text"];
    CHECK([[plain accessibilityDescription] isEqualToString: @"user text"]);
    CHECK([plain _defaultAccessibilityDescription] == nil);

    NSImage *symbol = [NSImage imageWithSystemSymbolName: @"gear" accessibilityDescription: @"x"];
    CHECK(symbol != nil);
    CHECK([[symbol accessibilityDescription] isEqualToString: @"x"]);
    CHECK([symbol _defaultAccessibilityDescription] == nil);

    [pool drain];
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
