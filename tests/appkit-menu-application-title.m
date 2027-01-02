// The first menu is shown with the application name by the strip inside windows, by the bar at the top of the screen
// and by the exported menu, whatever the item's title is: a nib's title, an empty one, or that of a menu made in code.
// The exported menu is checked when a session bus is there.
//
// argv[1]: the directory of appkit-nib-main-menu-title.nib (a host path is accepted)

#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d (%s): %s\n", __LINE__, what, #cond); failures++; } } while (0)

static NSString *appName(void) {
    return ((id (*)(id, SEL)) objc_msgSend)(NSClassFromString(@"NSMenuBarController"), @selector(applicationName));
}

static void checkView(NSView *view, NSMenu *menu, const char *what) {
    NSMenuItem *first = [menu itemAtIndex: 0];
    EXPECT(view != nil);
    if (view == nil)
        return;
    EXPECT(((BOOL (*)(id, SEL, id)) objc_msgSend)(view, @selector(isApplicationMenuItem:), first));
    EXPECT([((id (*)(id, SEL, id)) objc_msgSend)(view, @selector(displayTitleForItem:), first) isEqualToString: appName()]);
    EXPECT(!((BOOL (*)(id, SEL, id)) objc_msgSend)(view, @selector(isApplicationMenuItem:), [menu itemAtIndex: 1]));
}

static NSView *barViewIn(NSView *view) {
    for (NSView *child in [view subviews])
        if ([child isKindOfClass: NSClassFromString(@"NSMainMenuView")])
            return child;
    return nil;
}

static void check(NSMenu *menu, const char *what) {
    NSString *archived = [[menu itemAtIndex: 0] title];
    [NSApp setMainMenu: menu];

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
    checkView(barViewIn([[window contentView] superview]), menu, what);

    NSWindow *bar = ((id (*)(id, SEL, id, id)) objc_msgSend)([NSClassFromString(@"NSMenuBarWindow") alloc],
            @selector(initWithMenu:applicationName:), menu, appName());
    checkView(barViewIn([bar contentView]), menu, what);

    id exported = ((id (*)(id, SEL)) objc_msgSend)([NSClassFromString(@"NSDBusMenu") alloc], @selector(initWithSessionBus));
    if (exported != nil) {
        ((void (*)(id, SEL, id)) objc_msgSend)(exported, @selector(setApplicationName:), appName());
        ((void (*)(id, SEL, id)) objc_msgSend)(exported, @selector(setMenu:), menu);
        NSDictionary *layout = ((id (*)(id, SEL)) objc_msgSend)(exported, @selector(buildLayout));
        NSString *label = [[[[layout objectForKey: @"children"] firstObject] objectForKey: @"props"] objectForKey: @"label"];
        // dbusmenu takes an underscore as the mark of a mnemonic, so one in the name is doubled
        EXPECT([label isEqualToString: [appName() stringByReplacingOccurrencesOfString: @"_" withString: @"__"]]);
        ((void (*)(id, SEL)) objc_msgSend)(exported, @selector(invalidate));
        printf("%s: exported menu checked\n", what);
    } else {
        printf("%s: no session bus, exported menu not checked\n", what);
    }

    // The program still sees the title it gave.
    EXPECT([[[menu itemAtIndex: 0] title] isEqualToString: archived]);
}

static NSMenu *menuWithFirstTitle(NSString *title) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
    for (NSString *name in [NSArray arrayWithObjects: title, @"File", nil]) {
        NSMenuItem *item = [menu addItemWithTitle: name action: NULL keyEquivalent: @""];
        NSMenu *submenu = [[NSMenu alloc] initWithTitle: name];
        [submenu addItemWithTitle: @"Entry" action: NULL keyEquivalent: @""];
        [item setSubmenu: submenu];
    }
    return menu;
}

int main(int argc, const char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IONBF, 0);
    [NSApplication sharedApplication];
    const char *what = "setup";
    if (NSClassFromString(@"NSMenuBarController") == Nil) {
        puts("SKIP: not Darling's AppKit");
        return 0;
    }
    EXPECT([appName() length] > 0);

    check(menuWithFirstTitle(@"Another Title"), "menu made in code");
    check(menuWithFirstTitle(@""), "empty title");

    NSString *directory = argc > 1 ? [NSString stringWithUTF8String: argv[1]]
                                   : [[NSString stringWithUTF8String: __FILE__] stringByDeletingLastPathComponent];
    if (access([directory fileSystemRepresentation], R_OK) != 0)
        directory = [@"/Volumes/SystemRoot" stringByAppendingString: directory];
    NSString *path = [directory stringByAppendingPathComponent: @"appkit-nib-main-menu-title.nib"];
    NSNib *nib = [[NSNib alloc] initWithNibData: [NSData dataWithContentsOfFile: path] bundle: nil];
    NSArray *objects = nil;
    [NSApp setMainMenu: nil];
    EXPECT([nib instantiateWithOwner: NSApp topLevelObjects: &objects]);
    check([NSApp mainMenu], "nib");

    if (failures == 0)
        puts("PASS");
    [pool drain];
    return failures != 0;
}
