// Copyright (C) 2026 Darling Developers
//
// QUIRK test. SwiftUI's NSHostingView sends the private window queries -_hasActiveAppearanceIgnoringKeyFocus,
// -hasMainAppearance, -hasKeyAppearance and -_allowsAnyValidResponder. Their answers are the ones read from macOS
// 26.7.3 over these window states (darlinghq/darling#1733):
//   key and main window:        active YES, main-appearance NO,  key-appearance YES
//   key, not main (panel, sheet): active YES, main-appearance NO,  key-appearance YES
//   main, not key (sheet owner): active YES, main-appearance YES, key-appearance NO
//   neither (also parents of a key child window, children of a key parent, owners of a key sheet's other windows):
//                                active NO,  main-appearance NO,  key-appearance NO
//   -_allowsAnyValidResponder is NO in every state.
// Relations (sheets, child windows) give no appearance to the related windows. Needs no window server: the window
// state is stubbed.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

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

static BOOL ask(id w, const char *name) {
    SEL sel = NSSelectorFromString([NSString stringWithUTF8String: name]);
    if (![w respondsToSelector: sel]) { fprintf(stderr, "FAIL %s: unrecognized selector\n", name); failures++; return NO; }
    return ((BOOL (*)(id, SEL)) [w methodForSelector: sel])(w, sel);
}

static void state(FakeWindow *w, BOOL main, BOOL key, BOOL active, BOOL mainAppearance, BOOL keyAppearance, int line) {
    w->main = main; w->key = key;
    if (ask(w, "_hasActiveAppearanceIgnoringKeyFocus") != active) { fprintf(stderr, "FAIL line %d: active\n", line); failures++; }
    if (ask(w, "hasMainAppearance") != mainAppearance) { fprintf(stderr, "FAIL line %d: main appearance\n", line); failures++; }
    if (ask(w, "hasKeyAppearance") != keyAppearance) { fprintf(stderr, "FAIL line %d: key appearance\n", line); failures++; }
    if (ask(w, "_allowsAnyValidResponder")) { fprintf(stderr, "FAIL line %d: allows any responder\n", line); failures++; }
}

int main(void) {
    @autoreleasepool {
        FakeWindow *w = [FakeWindow alloc], *child = [FakeWindow alloc], *sheet = [FakeWindow alloc];
        child->parent = w;
        sheet->sheetOwner = w;
        w->sheet = sheet;
        w->children = @[child];
        state(w, YES, YES, YES, NO, YES, __LINE__);      // the ordinary key and main window
        state(w, NO, YES, YES, NO, YES, __LINE__);       // key only
        state(w, YES, NO, YES, YES, NO, __LINE__);       // main only
        state(w, NO, NO, NO, NO, NO, __LINE__);          // neither
        // relatives do not lend their state
        w->main = YES; w->key = NO;
        state(sheet, NO, YES, YES, NO, YES, __LINE__);   // key sheet of the main window
        state(child, NO, NO, NO, NO, NO, __LINE__);      // child window of the main window
        state(sheet, NO, NO, NO, NO, NO, __LINE__);      // sheet of the main window, not key
        w->main = NO; w->key = NO; child->key = YES;
        state(w, NO, NO, NO, NO, NO, __LINE__);          // parent of a key child window
        state(child, NO, YES, YES, NO, YES, __LINE__);
        // a cycle of relations is harmless: the answers do not look at relations
        FakeWindow *a = [FakeWindow alloc], *b = [FakeWindow alloc];
        a->parent = b; b->parent = a; a->sheetOwner = b; a->sheet = b; b->children = @[a];
        state(a, NO, NO, NO, NO, NO, __LINE__);
        CHECK(!ask([NSWindow alloc], "showsWindowSharingTitlebarButton"));
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
