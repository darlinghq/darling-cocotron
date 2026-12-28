// NSPopoverTouchBarItem (macOS 10.12.2): defaults, the collapsed representation that the image and label setters
// fill, and the standard activation gesture recognizer. QUIRK (black-box observation on macOS 26.7.3): what the
// documentation leaves open.
#import <AppKit/AppKit.h>
#include <stdio.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(4, 4)] autorelease];
        NSPopoverTouchBarItem *item = [[[NSPopoverTouchBarItem alloc] initWithIdentifier:@"one"] autorelease];

        CHECK([item isKindOfClass:[NSTouchBarItem class]] && [item.identifier isEqualToString:@"one"]);
        CHECK(item.popoverTouchBar != nil && item.popoverTouchBar.itemIdentifiers.count == 0);
        CHECK(item.pressAndHoldTouchBar == nil && item.showsCloseButton);
        CHECK(item.collapsedRepresentationImage == nil && item.collapsedRepresentationLabel == nil);
        CHECK([item.customizationLabel isEqualToString:@""]);

        NSButton *button = (NSButton *)item.collapsedRepresentation;
        CHECK([button isKindOfClass:[NSButton class]] && item.view == button && item.collapsedRepresentation == button);
        CHECK(button.title.length == 0 && button.image == nil);
        CHECK(button.target == item && button.action == @selector(showPopover:));

        item.collapsedRepresentationLabel = @"Label";
        item.collapsedRepresentationImage = image;
        CHECK(item.collapsedRepresentation == button && [button.title isEqualToString:@"Label"] && button.image == image);
        item.collapsedRepresentation = button;
        CHECK(item.collapsedRepresentation == button && button.target == item);
        item.collapsedRepresentationLabel = @"Same";
        CHECK([button.title isEqualToString:@"Same"]);
        item.collapsedRepresentationLabel = @"Label";
        button.title = @"Direct";
        button.image = nil;
        CHECK([item.collapsedRepresentationLabel isEqualToString:@"Label"] && item.collapsedRepresentationImage == image);

        NSView *custom = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
        item.collapsedRepresentation = custom;
        CHECK(item.collapsedRepresentation == custom && item.view == custom);
        CHECK([item.collapsedRepresentationLabel isEqualToString:@"Label"] && item.collapsedRepresentationImage == image);
        item.collapsedRepresentationLabel = @"After";
        CHECK([item.collapsedRepresentationLabel isEqualToString:@"After"]);
        item.collapsedRepresentation = nil;
        NSButton *again = (NSButton *)item.collapsedRepresentation;
        CHECK([again isKindOfClass:[NSButton class]] && again != button);
        CHECK([again.title isEqualToString:@"After"] && again.image == image);

        item.customizationLabel = @"Custom";
        CHECK([item.customizationLabel isEqualToString:@"Custom"]);
        item.customizationLabel = nil;
        CHECK(item.customizationLabel == nil);
        item.showsCloseButton = NO;
        CHECK(!item.showsCloseButton);
        NSTouchBar *bar = [[[NSTouchBar alloc] init] autorelease];
        item.popoverTouchBar = bar;
        item.pressAndHoldTouchBar = bar;
        CHECK(item.popoverTouchBar == bar && item.pressAndHoldTouchBar == bar);
        item.pressAndHoldTouchBar = nil;
        CHECK(item.pressAndHoldTouchBar == nil);
        [item showPopover:nil];
        [item dismissPopover:nil];

        NSGestureRecognizer *first = [item makeStandardActivatePopoverGestureRecognizer];
        NSGestureRecognizer *second = [item makeStandardActivatePopoverGestureRecognizer];
        CHECK([first isKindOfClass:[NSPressGestureRecognizer class]] && first != second);
        CHECK(first.target == item && first.action != NULL && first.action != @selector(showPopover:));
        CHECK([item respondsToSelector:first.action] && first.view == nil && first.enabled);
    }
    if (failures == 0)
        printf("PASS: NSPopoverTouchBarItem\n");
    return failures ? 1 : 0;
}
