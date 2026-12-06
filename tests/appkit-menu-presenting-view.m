// Copyright (C) 2026 Lubos Dolezel
//
// -[NSMenu _presentingView] (private) answers the view a menu is being presented from while a pop-up presentation
// is active, and nil otherwise: before any presentation, for a menu that is validated as part of the menu bar or a
// key-equivalent walk, for a pop-up without a view, and after the presentation ended. Contract inferred from the
// public API of -popUpMenuPositioningItem:atLocation:inView: (the view is the coordinate space of the location).
// The selector name was observed at run time by our own hook in a guest app; the behaviour is not Apple-observed.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSMenu (TestPrivate)
- (NSView *) _presentingView;
@end

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

@interface Watcher : NSObject <NSMenuDelegate> {
@public
    NSView *seen, *validatedFrom;
    int opens, validations;
}
@end
@implementation Watcher
- (BOOL) validateMenuItem: (NSMenuItem *) item {
    validations++;
    validatedFrom = [[item menu] _presentingView];
    return YES;
}
- (void) cut: (id) sender {}
- (void) menuWillOpen: (NSMenu *) menu {
    opens++;
    seen = [menu _presentingView];
    // Ends the presentation before anything is shown, so that no window server is needed.
    [menu cancelTracking];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: YES];
        NSView *view = [[NSView alloc] initWithFrame: [[window contentView] bounds]];
        [[window contentView] addSubview: view];

        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Context"];
        Watcher *watcher = [[Watcher alloc] init];
        [[menu addItemWithTitle: @"Cut" action: @selector(cut:) keyEquivalent: @""] setTarget: watcher];
        [menu setDelegate: watcher];

        CHECK([menu _presentingView] == nil, "a menu that was never presented has a presenting view");

        // A menu in the menu bar and its items: validating them is no presentation.
        NSMenu *bar = [[NSMenu alloc] initWithTitle: @"Main"];
        NSMenuItem *top = [bar addItemWithTitle: @"Edit" action: NULL keyEquivalent: @""];
        [top setSubmenu: menu];
        watcher->validatedFrom = view;
        [menu update];
        CHECK(watcher->validations > 0, "the item was not validated by -update");
        CHECK(watcher->validatedFrom == nil, "validation outside a presentation saw a presenting view");
        [bar update];
        CHECK([menu _presentingView] == nil, "updating a submenu gave it a presenting view");
        [top setSubmenu: nil];
        watcher->validations = 0;

        BOOL chosen = [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(5, 5) inView: view];
        CHECK(watcher->opens == 1, "menuWillOpen: ran %d times", watcher->opens);
        CHECK(watcher->seen == view, "during the presentation the presenting view is not the view passed in");
        CHECK(watcher->validations > 0 && watcher->validatedFrom == view, "validation at the start of the presentation did not see the view");
        CHECK(chosen == NO, "a cancelled presentation reported a chosen item");
        CHECK([menu _presentingView] == nil, "the presenting view outlived the presentation");

        // Without a view (screen coordinates) there is no presenting view.
        watcher->seen = view;
        [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(5, 5) inView: nil];
        CHECK(watcher->opens == 2, "second presentation did not open");
        CHECK(watcher->seen == nil, "a presentation without a view has a presenting view");
        CHECK([menu _presentingView] == nil, "the presenting view outlived the second presentation");
    }
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
