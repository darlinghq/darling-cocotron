// Copyright (C) 2026 Lubos Dolezel
//
// The old -[NSMenu menuRepresentation] / -setMenuRepresentation:. Observed on macOS 10.14.4 and 26.7.3 (identical): the
// getter answers nil for a fresh menu, for the menu of a pop-up button and after a representation was set; the setter
// sends -setMenu: with nil to the representation it replaces (also the same one), then -setMenu: with the menu to the new one. See the QUIRK
// comment in AppKit/NSMenu.subproj/NSMenu.m.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface Rep : NSObject {
@public
    NSMenu *menu;
    int sets;
}
- (void) setMenu: (NSMenu *) value;
@end

@implementation Rep
- (void) setMenu: (NSMenu *) value { menu = value; sets++; }
@end

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"T"];
        CHECK([menu respondsToSelector: @selector(menuRepresentation)], "responds to menuRepresentation");
        CHECK([menu respondsToSelector: @selector(setMenuRepresentation:)], "responds to setMenuRepresentation:");
        CHECK([menu menuRepresentation] == nil, "fresh menu has no representation");

        Rep *rep = [[Rep alloc] init];
        [menu setMenuRepresentation: rep];
        CHECK(rep->menu == menu && rep->sets == 1, "the representation is told its menu");
        CHECK([menu menuRepresentation] == nil, "the getter still answers nil");
        [menu setMenuRepresentation: rep];
        CHECK(rep->menu == menu && rep->sets == 3, "setting the same one again tells it nil, then the menu");

        Rep *other = [[Rep alloc] init];
        [menu setMenuRepresentation: other];
        CHECK(rep->menu == nil && rep->sets == 4, "the replaced one is told nil");
        CHECK(other->menu == menu, "the new one is told the menu");
        [menu setMenuRepresentation: nil];
        CHECK(other->menu == nil && other->sets == 2, "setting nil tells the previous one nil");

        NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 24) pullsDown: NO];
        CHECK([[popUp menu] menuRepresentation] == nil, "pop-up button menu has no representation");
        // a nil horizontal-edge-padding style message to the answer is harmless
        [[[popUp menu] menuRepresentation] setHorizontalEdgePadding: 0.0];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
