// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -lobjc
// Regression test for -[NSColorPanel attachColorList:] and -detachColorList:
// forwarding to NSColorPickerColorList, including custom in-memory color lists,
// duplicate/nil handling, detaching all lists, re-attaching, and same-title replacement.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

@interface NSObject (TestColorPickerColorList)
- (void) colorListPopUpClicked: (id) sender;
- (NSInteger) browser: (NSBrowser *) sender numberOfRowsInColumn: (NSInteger) column;
@end

static int failures;
#define CHECK(expr) do { \
    if (!(expr)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #expr); \
        failures++; \
    } \
} while (0)

static id getIvarObj(id obj, const char *name) {
    Ivar ivar;

    if (obj == nil)
        return nil;
    ivar = class_getInstanceVariable([obj class], name);
    if (ivar == NULL)
        return nil;
    return object_getIvar(obj, ivar);
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSColorPanel *panel;
    NSArray *pickers;
    Class pickerClass;
    id picker = nil;
    NSPopUpButton *popup;
    NSColorList *custom;
    NSColorList *replacement;
    NSColorList *listA;
    NSColorList *listA2;
    NSColorList *listA3;
    NSColorList *listB;
    NSColorList *unnamed1;
    NSColorList *unnamed2;
    NSMutableArray *existingLists;
    NSArray *items;
    NSUInteger i, count;
    NSInteger initialCount;
    NSMenuItem *customItem;

    (void) argc;
    (void) argv;

    [NSApplication sharedApplication];
    panel = [NSColorPanel sharedColorPanel];
    CHECK(panel != nil);

    pickerClass = NSClassFromString(@"NSColorPickerColorList");
    CHECK(pickerClass != Nil);

    pickers = getIvarObj(panel, "_colorPickers");
    CHECK(pickers != nil);
    count = [pickers count];
    for (i = 0; i < count; i++) {
        id candidate = [pickers objectAtIndex: i];

        if (pickerClass != Nil && [candidate isKindOfClass: pickerClass]) {
            picker = candidate;
            break;
        }
    }
    CHECK(picker != nil);

    popup = getIvarObj(picker, "colorListPopUp");
    CHECK(popup != nil);

    initialCount = [popup numberOfItems];

    // Test 1: attach a custom in-memory NSColorList (not in availableColorLists).
    custom = [[NSColorList alloc] initWithName: @"TestCustomPalette"];
    [custom setColor: [NSColor colorWithCalibratedRed: 0.9 green: 0.1 blue: 0.1 alpha: 1.0]
              forKey: @"WarmRed"];
    [custom setColor: [NSColor colorWithCalibratedRed: 0.1 green: 0.2 blue: 0.9 alpha: 1.0]
              forKey: @"CoolBlue"];

    [panel attachColorList: custom];
    customItem = [popup itemWithTitle: @"TestCustomPalette"];
    CHECK(customItem != nil);
    CHECK([popup numberOfItems] == initialCount + 1);
    CHECK([customItem representedObject] == custom);

    [popup selectItem: customItem];
    [picker colorListPopUpClicked: popup];
    CHECK([picker browser: nil numberOfRowsInColumn: 0] == 2);

    // Test 2: duplicate attach and nil attach/detach are safe no-ops.
    [panel attachColorList: custom];
    CHECK([popup numberOfItems] == initialCount + 1);
    [panel attachColorList: nil];
    [panel detachColorList: nil];
    CHECK([popup numberOfItems] == initialCount + 1);

    // Test 3: detach selected last custom list selects a remaining list cleanly.
    [panel detachColorList: custom];
    CHECK([popup itemWithTitle: @"TestCustomPalette"] == nil);
    CHECK([popup numberOfItems] == initialCount);
    if (initialCount > 0) {
        CHECK([popup selectedItem] != nil);
        CHECK([popup indexOfSelectedItem] >= 0);
        CHECK([picker browser: nil numberOfRowsInColumn: 0] > 0);
    }
    [panel detachColorList: custom];
    CHECK([popup numberOfItems] == initialCount);

    // Test 4: detach every remaining list (empty state), then re-attach custom.
    existingLists = [NSMutableArray array];
    items = [popup itemArray];
    count = [items count];
    for (i = 0; i < count; i++) {
        NSColorList *list = [[items objectAtIndex: i] representedObject];

        if (list != nil)
            [existingLists addObject: list];
    }
    count = [existingLists count];
    for (i = 0; i < count; i++)
        [panel detachColorList: [existingLists objectAtIndex: i]];

    CHECK([popup numberOfItems] == 0);
    CHECK([picker browser: nil numberOfRowsInColumn: 0] == 0);

    [panel attachColorList: custom];
    CHECK([popup numberOfItems] == 1);
    CHECK([[popup lastItem] representedObject] == custom);
    CHECK([picker browser: nil numberOfRowsInColumn: 0] == 2);

    // Test 5: same-title replacement updates the popup item and browser count.
    replacement = [[NSColorList alloc] initWithName: @"TestCustomPalette"];
    [replacement setColor: [NSColor colorWithCalibratedRed: 0.2 green: 0.8 blue: 0.2 alpha: 1.0]
                   forKey: @"LeafGreen"];

    [panel attachColorList: replacement];
    CHECK([popup numberOfItems] == 1);
    CHECK([[popup itemWithTitle: @"TestCustomPalette"] representedObject] == replacement);
    CHECK([picker browser: nil numberOfRowsInColumn: 0] == 1);

    // Test 6: non-last in-place replacement and detach before selected item.
    [panel detachColorList: replacement];
    CHECK([popup numberOfItems] == 0);

    listA = [[NSColorList alloc] initWithName: @"Alpha"];
    [listA setColor: [NSColor redColor] forKey: @"R"];
    [listA setColor: [NSColor greenColor] forKey: @"G"];

    listA2 = [[NSColorList alloc] initWithName: @"Alpha"];
    [listA2 setColor: [NSColor redColor] forKey: @"R"];
    [listA2 setColor: [NSColor greenColor] forKey: @"G"];
    [listA2 setColor: [NSColor blueColor] forKey: @"B"];

    listA3 = [[NSColorList alloc] initWithName: @"Alpha"];
    [listA3 setColor: [NSColor redColor] forKey: @"R"];
    [listA3 setColor: [NSColor greenColor] forKey: @"G"];
    [listA3 setColor: [NSColor blueColor] forKey: @"B"];
    [listA3 setColor: [NSColor blackColor] forKey: @"K"];

    listB = [[NSColorList alloc] initWithName: @"Beta"];
    [listB setColor: [NSColor whiteColor] forKey: @"W"];

    [panel attachColorList: listA];
    [panel attachColorList: listB];
    CHECK([popup numberOfItems] == 2);
    CHECK([popup indexOfSelectedItem] == 0);
    CHECK([picker browser: nil numberOfRowsInColumn: 0] == 2);

    // Replace selected non-last item: keeps index 0, selection on Alpha, updates rows to 3.
    [panel attachColorList: listA2];
    CHECK([popup numberOfItems] == 2);
    CHECK([popup indexOfItemWithTitle: @"Alpha"] == 0);
    CHECK([popup indexOfSelectedItem] == 0);
    CHECK([[popup itemAtIndex: 0] representedObject] == listA2);
    CHECK([picker browser: nil numberOfRowsInColumn: 0] == 3);

    // Select Beta (index 1) and replace unselected Alpha (index 0): selection stays on Beta.
    [popup selectItemAtIndex: 1];
    [picker colorListPopUpClicked: popup];
    CHECK([picker browser: nil numberOfRowsInColumn: 0] == 1);
    [panel attachColorList: listA3];
    CHECK([popup numberOfItems] == 2);
    CHECK([popup indexOfSelectedItem] == 1);
    CHECK([[[popup selectedItem] title] isEqualToString: @"Beta"]);
    CHECK([[popup itemAtIndex: 0] representedObject] == listA3);
    CHECK([picker browser: nil numberOfRowsInColumn: 0] == 1);

    // Detach item before selected Beta: selection stays on Beta.
    [panel detachColorList: listA3];
    CHECK([popup numberOfItems] == 1);
    CHECK([popup indexOfSelectedItem] == 0);
    CHECK([[[popup selectedItem] title] isEqualToString: @"Beta"]);
    CHECK([picker browser: nil numberOfRowsInColumn: 0] == 1);

    // Test 7: detaching an unattached empty-named list does not detach another unnamed list.
    unnamed1 = [[NSColorList alloc] initWithName: @""];
    [unnamed1 setColor: [NSColor redColor] forKey: @"U1"];
    unnamed2 = [[NSColorList alloc] initWithName: @""];
    [panel attachColorList: unnamed1];
    CHECK([popup numberOfItems] == 2);
    [panel detachColorList: unnamed2];
    CHECK([popup numberOfItems] == 2);
    [panel detachColorList: unnamed1];
    CHECK([popup numberOfItems] == 1);

    [unnamed2 release];
    [unnamed1 release];
    [listB release];
    [listA3 release];
    [listA2 release];
    [listA release];
    [replacement release];
    [custom release];
    [pool drain];

    if (!failures)
        puts("PASS");
    return failures ? 1 : 0;
}
