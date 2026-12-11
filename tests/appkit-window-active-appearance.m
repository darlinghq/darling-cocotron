// Copyright (C) 2026 Darling Developers
//
// Xcode sends the private -[NSWindow _hasActiveAppearanceIgnoringKeyFocus] to its windows (seen as an
// unrecognized selector, darlinghq/darling#1733). The meaning is inferred from the name: the window draws
// as active when the application is active and the window is main, or a sheet or child of the main window,
// whether or not it is key. -hasMainAppearance (same source) answers the same for the main window and its
// sheets and children, -hasKeyAppearance is true for the key window of an active application and for the
// owner of a key sheet or child window. Parent and sheet cycles must terminate.
// Needs no window server: the application and the window relations are stubbed.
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
    NSWindow *parent, *sheetOwner, *sheet;
    NSArray *children;
}
@end
@implementation FakeWindow
- (BOOL) isMainWindow { return main; }
- (BOOL) isKeyWindow { return key; }
- (NSWindow *) parentWindow { return parent; }
- (NSWindow *) sheetParent { return sheetOwner; }
- (NSWindow *) attachedSheet { return sheet; }
- (NSArray *) childWindows { return children; }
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

        SEL keySel = NSSelectorFromString(@"hasKeyAppearance");
        CHECK([w respondsToSelector: keySel]);
        BOOL (*hasKey)(id, SEL) = (BOOL (*)(id, SEL)) [w methodForSelector: keySel];

        SEL anySel = NSSelectorFromString(@"_allowsAnyValidResponder");
        CHECK([w respondsToSelector: anySel]);
        BOOL (*allowsAny)(id, SEL) = (BOOL (*)(id, SEL)) [w methodForSelector: anySel];
        CHECK(allowsAny != NULL && !allowsAny(w, anySel));   // default: -acceptsFirstResponder decides

        appActive = YES;
        w->main = YES; w->key = NO;
        CHECK(has(w, sel));       // main, not key: still active
        CHECK(hasMain(w, mainSel));
        CHECK(hasMain(child, mainSel));    // child, sheet and descendants of the main window
        CHECK(hasMain(sheet, mainSel));
        CHECK(hasMain(grandchild, mainSel));
        CHECK(!hasMain(orphan, mainSel));
        CHECK(!hasKey(w, keySel));         // main but not key
        CHECK(has(child, sel));   // child of the main window
        CHECK(has(sheet, sel));   // sheet of the main window
        CHECK(has(grandchild, sel));
        CHECK(has(both, sel));
        CHECK(!has(orphan, sel));
        w->main = NO; w->key = YES;
        CHECK(hasKey(w, keySel));
        CHECK(!hasKey(child, keySel));
        w->key = NO; sheet->key = YES; w->sheet = sheet;
        CHECK(hasKey(w, keySel));          // owner of a key sheet
        CHECK(hasKey(sheet, keySel));
        sheet->key = NO; child->key = YES; w->children = @[child];
        CHECK(hasKey(w, keySel));          // owner of a key child window
        child->key = NO; w->sheet = nil; child->sheet = sheet; sheet->key = YES;
        CHECK(hasKey(w, keySel));          // key sheet of a child window: transitive
        child->sheet = nil; sheet->key = NO;
        w->sheet = nil; w->children = nil; w->key = YES;
        CHECK(!has(w, sel));      // key but not main
        CHECK(!has(child, sel));
        CHECK(!has(sheet, sel));
        CHECK(!has(grandchild, sel));
        CHECK(!has(both, sel));
        FakeWindow *loopA = [FakeWindow alloc], *loopB = [FakeWindow alloc];
        loopA->parent = loopB; loopB->parent = loopA; loopA->sheetOwner = loopB;
        loopA->sheet = loopB; loopB->children = @[loopA];
        CHECK(!hasKey(loopA, keySel));     // downward cycle terminates too
        CHECK(!has(loopA, sel));           // cycle terminates and finds no main window
        loopB->main = YES;
        CHECK(has(loopA, sel));
        appActive = NO;
        w->main = YES;
        CHECK(!has(w, sel));      // inactive application
        CHECK(!hasMain(w, mainSel));
        w->key = YES;
        CHECK(!hasKey(w, keySel));         // inactive application
        CHECK(!has(child, sel));
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
