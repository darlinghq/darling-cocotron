// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
//
// A copy of an NSMenuItemCell (-copy, NSCopying) holds its own reference to the menu item, as it does for the
// other objects the cell owns: the menu item stays alive until both the original and the copy are gone.
// Not run on macOS (Darling guest only). The expected behaviour follows from -setMenuItem: retaining the item and
// the cell releasing it when it goes away, so that a copy that does not retain it over-releases it.
// Build: clang -fno-objc-arc -framework Foundation -framework AppKit appkit-menu-item-cell-copy-retains-menu-item.m
// No display needed. Prints PASS/FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

int main(void)
{
    @autoreleasepool {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"Item" action:NULL keyEquivalent:@""];
        NSMenuItemCell *original = [[NSMenuItemCell alloc] init];
        [original setMenuItem:item];
        [item release];
        NSUInteger heldByOriginal = [item retainCount];
        NSMenuItemCell *copy = [original copy];
        // read before any getter call, which autoreleases an extra reference
        expect([item retainCount] == heldByOriginal + 1, "the copy takes its own reference to the menu item");
        expect([copy menuItem] == item, "a copy has the same menu item");
        [copy release];
        [original release];
        expect(YES, "releasing the copy of a cell with a menu item survives");
    }

    if (failures) {
        printf("FAILED %d\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
