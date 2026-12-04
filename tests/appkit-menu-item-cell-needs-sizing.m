// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
//
// NSMenuItemCell's public needsSizing and needsDisplay properties (setNeedsSizing:, setNeedsDisplay:) and
// -calcSize, inherited by NSPopUpButtonCell: both flags read back what was set, on a menu item cell, a pop-up
// button cell and an instance observed through KVO (the observer's subclass receives the setter); a copy owns
// its flags, so setting one cell's flag leaves the other's alone and releasing both is safe.
// Not run on macOS (Darling guest only). The names, types and read/write access come from the public
// documentation of NSMenuItemCell. Not documented, so not pinned to macOS behaviour: both flags start as NO, and
// -calcSize clears needsSizing (the "defaults" and "calcSize" checks below).
// Build: clang -fno-objc-arc -framework Foundation -framework AppKit appkit-menu-item-cell-needs-sizing.m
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

@interface Watcher : NSObject {
  @public
    int sizingChanges;
    int displayChanges;
}
@end

@implementation Watcher
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
    if ([keyPath isEqual:@"needsSizing"])
        sizingChanges++;
    else if ([keyPath isEqual:@"needsDisplay"])
        displayChanges++;
}
@end

// Sets each flag both ways on cell and reads it back; label names the kind of cell.
static void checkReadBack(NSMenuItemCell *cell, const char *label)
{
    expect(![cell needsSizing] && ![cell needsDisplay], "defaults: %s starts with both flags NO", label);
    [cell setNeedsSizing:YES];
    expect([cell needsSizing] && ![cell needsDisplay], "%s: needsSizing reads back YES, needsDisplay untouched", label);
    [cell setNeedsDisplay:YES];
    expect([cell needsSizing] && [cell needsDisplay], "%s: needsDisplay reads back YES", label);
    [cell setNeedsSizing:NO];
    expect(![cell needsSizing] && [cell needsDisplay], "%s: needsSizing reads back NO, needsDisplay untouched", label);
    [cell setNeedsDisplay:NO];
    expect(![cell needsSizing] && ![cell needsDisplay], "%s: needsDisplay reads back NO", label);
}

int main(void)
{
    @autoreleasepool {
        expect([NSMenuItemCell instancesRespondToSelector:@selector(setNeedsSizing:)] &&
                   [NSMenuItemCell instancesRespondToSelector:@selector(needsSizing)] &&
                   [NSMenuItemCell instancesRespondToSelector:@selector(setNeedsDisplay:)] &&
                   [NSMenuItemCell instancesRespondToSelector:@selector(needsDisplay)] &&
                   [NSMenuItemCell instancesRespondToSelector:@selector(calcSize)],
               "NSMenuItemCell responds to the needsSizing, needsDisplay and calcSize selectors");
        expect([NSPopUpButtonCell instancesRespondToSelector:@selector(setNeedsSizing:)] &&
                   [NSPopUpButtonCell instancesRespondToSelector:@selector(setNeedsDisplay:)],
               "NSPopUpButtonCell inherits the setters");

        NSMenuItemCell *plain = [[[NSMenuItemCell alloc] init] autorelease];
        checkReadBack(plain, "menu item cell");
        NSPopUpButtonCell *popUp = [[[NSPopUpButtonCell alloc] initTextCell:@"x" pullsDown:NO] autorelease];
        checkReadBack(popUp, "pop-up cell");

        [plain setNeedsSizing:YES];
        [plain calcSize];
        expect(![plain needsSizing], "calcSize clears needsSizing");

        // The shape of the setter call that came from an application observing a pop-up cell: the receiver is
        // the KVO subclass, which has to find the inherited setter.
        Watcher *watcher = [[[Watcher alloc] init] autorelease];
        NSPopUpButtonCell *observed = [[[NSPopUpButtonCell alloc] initTextCell:@"x" pullsDown:NO] autorelease];
        [observed addObserver:watcher forKeyPath:@"needsSizing" options:0 context:NULL];
        [observed addObserver:watcher forKeyPath:@"needsDisplay" options:0 context:NULL];
        expect(object_getClass(observed) != [NSPopUpButtonCell class], "an observed cell is an instance of a subclass");
        [observed setNeedsSizing:YES];
        [observed setNeedsDisplay:YES];
        expect([observed needsSizing] && [observed needsDisplay], "observed pop-up cell reads the flags back");
        expect(watcher->sizingChanges == 1 && watcher->displayChanges == 1, "the observer is told once about each flag");
        [observed removeObserver:watcher forKeyPath:@"needsSizing"];
        [observed removeObserver:watcher forKeyPath:@"needsDisplay"];

        // A copy has its own storage for the flags; sharing it would also free it twice.
        NSMenuItemCell *original = [[NSMenuItemCell alloc] init];
        [original setNeedsSizing:YES];
        [original setNeedsDisplay:YES];
        NSMenuItemCell *copy = [original copy];
        expect([copy needsSizing] && [copy needsDisplay], "a copy carries the flags");
        [copy setNeedsSizing:NO];
        [original setNeedsDisplay:NO];
        expect(![copy needsSizing] && [copy needsDisplay], "setting the original's flag does not change the copy's");
        expect([original needsSizing] && ![original needsDisplay], "setting the copy's flag does not change the original's");
        [copy release];
        [original release];
        expect(YES, "releasing a cell and its copy survives");

        NSPopUpButtonCell *popUpOriginal = [[NSPopUpButtonCell alloc] initTextCell:@"x" pullsDown:NO];
        [popUpOriginal setNeedsSizing:YES];
        NSPopUpButtonCell *popUpCopy = [popUpOriginal copy];
        [popUpCopy setNeedsSizing:NO];
        expect([popUpOriginal needsSizing] && ![popUpCopy needsSizing], "a pop-up cell's copy has its own flags");
        [popUpCopy release];
        [popUpOriginal release];
        expect(YES, "releasing a pop-up cell and its copy survives");
    }

    if (failures) {
        printf("FAILED %d\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
