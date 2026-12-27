// Standalone AppKit regression for the private classes _NSServiceEntry and _NSServicesMenuUpdater, which applications look up by name
// to filter the Services menu. Checks what macOS 26.7.3 shows through the Objective-C runtime and on instances: the superclasses, the
// methods and their types, that a new entry has no bundle identifier, that populating a menu with no entries empties it, and that a
// caller can exchange the implementation and still call the original.
//   clang -fno-objc-arc -framework Foundation -framework AppKit -o /tmp/appkit-services-menu-updater tests/appkit-services-menu-updater.m
//   (run inside Darling or on macOS; opens no window and shows no menu)
// Exits non-zero on failure.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <string.h>

@protocol MenuUpdater
- (void) populateMenu: (NSMenu *) menu withServiceEntries: (NSArray *) entries forDisplay: (BOOL) forDisplay;
@end

static int failures, calls;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

@interface Replacement : NSObject <MenuUpdater>
- (NSString *) bundleIdentifier;
@end

@implementation Replacement
- (NSString *) bundleIdentifier {
    return nil;
}
- (void) populateMenu: (NSMenu *) menu withServiceEntries: (NSArray *) entries forDisplay: (BOOL) forDisplay {
    calls++;
    // The implementations are exchanged, so this one is the original.
    IMP original = class_getMethodImplementation([Replacement class], _cmd);
    ((void (*)(id, SEL, NSMenu *, NSArray *, BOOL)) original)(self, _cmd, menu, entries, forDisplay);
}
@end

static BOOL sameTypes(Class cls, SEL selector) {
    Method ours = class_getInstanceMethod([Replacement class], selector), theirs = class_getInstanceMethod(cls, selector);
    return theirs != NULL && !strcmp(method_getTypeEncoding(ours), method_getTypeEncoding(theirs));
}

static NSMenu *menuWithItem(void) {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Services"] autorelease];
    [menu addItemWithTitle: @"Old" action: NULL keyEquivalent: @""];
    return menu;
}

int main(void) {
    @autoreleasepool {
        SEL populate = @selector(populateMenu:withServiceEntries:forDisplay:);
        Class entryClass = NSClassFromString(@"_NSServiceEntry");
        Class updaterClass = NSClassFromString(@"_NSServicesMenuUpdater");

        expect(entryClass != Nil && class_getSuperclass(entryClass) == [NSObject class], "_NSServiceEntry is an NSObject");
        expect(updaterClass != Nil && class_getSuperclass(updaterClass) == [NSObject class],
               "_NSServicesMenuUpdater is an NSObject");
        expect(sameTypes(entryClass, @selector(bundleIdentifier)), "-bundleIdentifier exists with the expected types");
        expect(sameTypes(updaterClass, populate),
               "-populateMenu:withServiceEntries:forDisplay: exists with the expected types");
        if (failures)
            return 1;

        expect([[[[entryClass alloc] init] autorelease] bundleIdentifier] == nil, "a new entry has no bundle identifier");

        id<MenuUpdater> updater = [[[updaterClass alloc] init] autorelease];
        NSMenu *menu = menuWithItem();
        [updater populateMenu: menu withServiceEntries: [NSArray array] forDisplay: YES];
        expect([menu numberOfItems] == 0, "no entries, for display: the menu is emptied");
        menu = menuWithItem();
        [updater populateMenu: menu withServiceEntries: [NSArray array] forDisplay: NO];
        expect([menu numberOfItems] == 0, "no entries, not for display: the menu is emptied");

        method_exchangeImplementations(class_getInstanceMethod(updaterClass, populate),
                                       class_getInstanceMethod([Replacement class], populate));
        menu = menuWithItem();
        [updater populateMenu: menu withServiceEntries: [NSArray array] forDisplay: YES];
        expect(calls == 1 && [menu numberOfItems] == 0, "an exchanged implementation runs and reaches the original");
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
