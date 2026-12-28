// Private AppKit messages that an application sends. Also passes on macOS 26.
// Prints PASS, or the failures with a non-zero exit status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface NSFont (Probed)
+ (CGFloat) toolbarLabelFontSizeForToolbarSize: (NSUInteger) sizeMode;
+ (NSFont *) toolbarLabelFontOfSize: (CGFloat) size;
@end
@interface NSToolbarItem (Probed)
- (NSArray *) _allPossibleLabelsToFit;
- (void) _setAllPossibleLabelsToFit: (NSArray *) labels;
@end
@interface NSView (Probed)
+ (void) setMaskReferenceClassNames: (id) names;
@end

static void spin(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

static void testFonts(void) {
    CHECK([NSFont toolbarLabelFontSizeForToolbarSize: NSToolbarSizeModeDefault] == 11);
    CHECK([NSFont toolbarLabelFontSizeForToolbarSize: NSToolbarSizeModeRegular] == 11);
    CHECK([NSFont toolbarLabelFontSizeForToolbarSize: NSToolbarSizeModeSmall] == 10);
    CHECK([[NSFont toolbarLabelFontOfSize: 0] pointSize] == 11);
    CHECK([[NSFont toolbarLabelFontOfSize: 13] isEqual: [NSFont systemFontOfSize: 13]]);
}

@interface Items : NSObject <NSToolbarDelegate> { @public NSToolbarItem *item; }
@end
@implementation Items
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar { return [NSArray arrayWithObject: @"a"]; }
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar { return [NSArray arrayWithObject: @"a"]; }
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier willBeInsertedIntoToolbar: (BOOL) flag {
    return item;
}
@end

static void testLabels(void) {
    NSString *wide = @"WWWWWWWWWWWWWWWWWWWW";
    Items *items = [Items new];
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier: @"a"];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    [[[view widthAnchor] constraintEqualToConstant: 20] setActive: YES];
    [[[view heightAnchor] constraintEqualToConstant: 20] setActive: YES];
    [item setLabel: @"x"];
    [item setView: view];
    items->item = item;

    CHECK([[item _allPossibleLabelsToFit] isEqual: [NSArray array]]);
    NSArray *both = [NSArray arrayWithObjects: @"y", wide, nil];
    [item _setAllPossibleLabelsToFit: both];
    CHECK([[item _allPossibleLabelsToFit] isEqual: both]);
    CHECK([[item possibleLabels] isEqual: [NSSet setWithArray: both]]);
    CHECK([[[[item copy] autorelease] _allPossibleLabelsToFit] isEqual: both]);
    [item setPossibleLabels: [NSSet setWithObject: @"y"]];
    CHECK([[item _allPossibleLabelsToFit] isEqual: [NSArray arrayWithObject: @"y"]]);

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 900, 300) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setToolbarStyle: NSWindowToolbarStyleExpanded];
    NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier: @"labels"] autorelease];
    [toolbar setDelegate: items];
    [toolbar setDisplayMode: NSToolbarDisplayModeIconAndLabel];
    [window setToolbar: toolbar];
    [window makeKeyAndOrderFront: nil];
    spin();
    CGFloat narrow = NSWidth([[view superview] frame]);
    [item _setAllPossibleLabelsToFit: both];
    spin();
    CHECK(narrow < 100 && NSWidth([[view superview] frame]) > 150);
    [item _setAllPossibleLabelsToFit: [NSArray array]];
    spin();
    CHECK(NSWidth([[view superview] frame]) == narrow);
    [window close];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testFonts();
        testLabels();
        // Nothing shows the names afterwards; it must take them.
        Class overlay = NSClassFromString(@"NSTextIndicatorOverlay");
        [overlay setMaskReferenceClassNames: [NSArray arrayWithObject: @"NSView"]];
        [overlay setMaskReferenceClassNames: nil];
    }
    puts(failures ? "FAILED" : "PASS");
    return failures != 0;
}
