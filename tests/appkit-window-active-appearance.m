// Copyright (C) 2026 Darling Developers
//
// Xcode sends the private -[NSWindow _hasActiveAppearanceIgnoringKeyFocus] to its windows (seen as an
// unrecognized selector, darlinghq/darling#1733). The meaning is inferred from the name: the window draws
// as active when the application is active and the window is main, or a sheet or child of the main window,
// whether or not it is key. -hasMainAppearance (same source) is true for the main window of an active application. Needs no window server: the application and the window relations are stubbed.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL appActive;

@interface FakeApp : NSApplication
@end
@implementation FakeApp
- (BOOL) isActive { return appActive; }
@end

@interface FakeWindow : NSWindow {
@public
    BOOL main, key;
    NSWindow *parent, *sheetOwner;
}
@end
@implementation FakeWindow
- (BOOL) isMainWindow { return main; }
- (BOOL) isKeyWindow { return key; }
- (NSWindow *) parentWindow { return parent; }
- (NSWindow *) sheetParent { return sheetOwner; }
@end

int main(void) {
    @autoreleasepool {
        NSApp = [FakeApp alloc];
        FakeWindow *w = [FakeWindow alloc], *child = [FakeWindow alloc], *sheet = [FakeWindow alloc];
        child->parent = w;
        sheet->sheetOwner = w;
        FakeWindow *grandchild = [FakeWindow alloc], *both = [FakeWindow alloc], *orphan = [FakeWindow alloc];
        grandchild->parent = sheet;           // child of a sheet of the main window
        both->parent = orphan;                // parent chain never reaches the main window ...
        both->sheetOwner = w;                 // ... but its sheet owner does
        SEL sel = NSSelectorFromString(@"_hasActiveAppearanceIgnoringKeyFocus");
        CHECK([w respondsToSelector: sel]);
        BOOL (*has)(id, SEL) = (BOOL (*)(id, SEL)) [w methodForSelector: sel];
        if (has == NULL) return 1;

        SEL mainSel = NSSelectorFromString(@"hasMainAppearance");
        CHECK([w respondsToSelector: mainSel]);
        BOOL (*hasMain)(id, SEL) = (BOOL (*)(id, SEL)) [w methodForSelector: mainSel];

        appActive = YES;
        w->main = YES; w->key = NO;
        CHECK(has(w, sel));       // main, not key: still active
        CHECK(hasMain(w, mainSel));
        CHECK(!hasMain(child, mainSel));   // only the main window itself
        CHECK(has(child, sel));   // child of the main window
        CHECK(has(sheet, sel));   // sheet of the main window
        CHECK(has(grandchild, sel));
        CHECK(has(both, sel));
        CHECK(!has(orphan, sel));
        w->main = NO; w->key = YES;
        CHECK(!has(w, sel));      // key but not main
        CHECK(!has(child, sel));
        CHECK(!has(sheet, sel));
        CHECK(!has(grandchild, sel));
        CHECK(!has(both, sel));
        appActive = NO;
        w->main = YES;
        CHECK(!has(w, sel));      // inactive application
        CHECK(!hasMain(w, mainSel));
        CHECK(!has(child, sel));
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
