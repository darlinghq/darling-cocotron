// Copyright (C) 2026 Lubos Dolezel
// NSMenu is documented to adopt NSAccessibility: -setAccessibilityIdentifier:
// and the other setters of the protocol are accepted and read back. The documentation gives no defaults for a
// menu; the defaults checked below are those of a new menu on macOS 10.14.4 (x86_64, black box). macOS 26.7.3
// answers more for some of them (a role, enabled, the items as children, a parent); the older answers are pinned.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...) do { if (!(cond)) { printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static BOOL same(id a, id b) {
    return a == b || [a isEqual: b];
}

static const char *str(id o) {
    return o ? [[o description] UTF8String] : "nil";
}

#define CHECK_EQ(a, b) do { id _a = (a), _b = (b); CHECK(same(_a, _b), "%s is %s, expected %s", #a, str(_a), str(_b)); } while (0)

// Runs one setter call and reports whether it raised.
#define CHECK_NO_RAISE(call) do { @try { call; } @catch (NSException *e) { CHECK(NO, "%s raised %s", #call, str([e reason])); } } while (0)

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Menu"] autorelease];
        NSObject *other = [[[NSObject alloc] init] autorelease];
        NSRect frame = NSMakeRect(1, 2, 3, 4);

        CHECK([menu conformsToProtocol: @protocol(NSAccessibility)], "NSMenu conforms to NSAccessibility");
        CHECK([menu conformsToProtocol: @protocol(NSAccessibilityElement)], "NSMenu conforms to NSAccessibilityElement");

        // defaults of a new menu, as observed on macOS 10.14.4 (26.7.3 answers a role, enabled, children and a parent)
        CHECK_EQ([menu accessibilityIdentifier], nil);
        CHECK([menu isAccessibilityElement], "a new menu is an accessibility element");
        CHECK_EQ([menu accessibilityRole], nil);
        CHECK(![menu isAccessibilityEnabled], "a new menu is not enabled");
        CHECK([[menu accessibilityChildren] count] == 0, "a new menu has no children");
        CHECK_EQ([menu accessibilityParent], nil);
        CHECK_EQ([menu accessibilityLabel], nil);
        CHECK_EQ([menu accessibilityTitle], nil);
        CHECK(NSEqualRects([menu accessibilityFrame], NSZeroRect), "a new menu has a zero frame");

        // the identifier round-trips, a later one replaces it, and nil clears it
        CHECK_NO_RAISE([menu setAccessibilityIdentifier: @"main-menu"]);
        CHECK_EQ([menu accessibilityIdentifier], @"main-menu");
        [menu setAccessibilityIdentifier: @"other"];
        CHECK_EQ([menu accessibilityIdentifier], @"other");
        [menu setAccessibilityIdentifier: nil];
        CHECK_EQ([menu accessibilityIdentifier], nil);

        // the identifier belongs to the object that was given it
        NSMenu *second = [[[NSMenu alloc] initWithTitle: @"Second"] autorelease];
        [menu setAccessibilityIdentifier: @"first"];
        CHECK_EQ([second accessibilityIdentifier], nil);

        // the other documented setters are accepted and read back
        CHECK_NO_RAISE([menu setAccessibilityLabel: @"Label"]);
        CHECK_NO_RAISE([menu setAccessibilityTitle: @"Title"]);
        CHECK_NO_RAISE([menu setAccessibilityHelp: @"Help"]);
        CHECK_NO_RAISE([menu setAccessibilityValue: @"Value"]);
        CHECK_NO_RAISE([menu setAccessibilityRole: NSAccessibilityButtonRole]);
        CHECK_NO_RAISE([menu setAccessibilitySubrole: NSAccessibilityUnknownSubrole]);
        CHECK_NO_RAISE([menu setAccessibilityElement: NO]);
        CHECK_NO_RAISE([menu setAccessibilityFrame: frame]);
        CHECK_NO_RAISE([menu setAccessibilityParent: other]);
        CHECK_NO_RAISE([menu setAccessibilityChildren: @[other]]);
        CHECK_NO_RAISE([menu setAccessibilityEnabled: YES]);
        CHECK_NO_RAISE([menu setAccessibilityFocused: YES]);
        CHECK_NO_RAISE([menu setAccessibilityWindow: other]);
        CHECK_NO_RAISE([menu setAccessibilityTopLevelUIElement: other]);

        CHECK_EQ([menu accessibilityLabel], @"Label");
        CHECK_EQ([menu accessibilityTitle], @"Title");
        CHECK_EQ([menu accessibilityHelp], @"Help");
        CHECK_EQ([menu accessibilityValue], @"Value");
        CHECK_EQ([menu accessibilityRole], NSAccessibilityButtonRole);
        CHECK_EQ([menu accessibilitySubrole], NSAccessibilityUnknownSubrole);
        CHECK(![menu isAccessibilityElement], "the element flag was cleared");
        CHECK(NSEqualRects([menu accessibilityFrame], frame), "the frame was set");
        CHECK_EQ([menu accessibilityParent], other);
        CHECK_EQ([menu accessibilityChildren], @[other]);
        CHECK([menu isAccessibilityEnabled], "the enabled flag was set");
        CHECK([menu isAccessibilityFocused], "the focused flag was set");
        CHECK_EQ([menu accessibilityWindow], other);
        CHECK_EQ([menu accessibilityTopLevelUIElement], other);
    }
    if (failures) {
        printf("%d failures\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
